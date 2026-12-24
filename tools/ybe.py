#!/usr/bin/env python3
"""Standalone YBE prototype: deterministic action keys and a local CAS."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any

CACHE_SCHEMA = 1


def tokenize_imports(source: str) -> list[tuple[str, str]]:
    """Tokenize enough YLang syntax to find imports without matching comments/strings."""
    tokens: list[tuple[str, str]] = []
    i = 0
    n = len(source)
    while i < n:
        ch = source[i]
        if ch.isspace():
            i += 1
            continue
        if source.startswith("//", i):
            end = source.find("\n", i + 2)
            i = n if end < 0 else end + 1
            continue
        if source.startswith("/*", i):
            depth = 1
            i += 2
            while i < n and depth:
                if source.startswith("/*", i):
                    depth += 1
                    i += 2
                elif source.startswith("*/", i):
                    depth -= 1
                    i += 2
                else:
                    i += 1
            continue
        if ch == '"':
            i += 1
            value: list[str] = []
            while i < n and source[i] != '"':
                if source[i] == "\\" and i + 1 < n:
                    escaped = source[i + 1]
                    if escaped in ('\\', '"', '/'):
                        value.append(escaped)
                    else:
                        value.extend(("\\", escaped))
                    i += 2
                else:
                    value.append(source[i])
                    i += 1
            if i < n:
                i += 1
            tokens.append(("string", "".join(value)))
            continue
        if ch.isalpha() or ch == "_":
            start = i
            i += 1
            while i < n and (source[i].isalnum() or source[i] == "_"):
                i += 1
            tokens.append(("ident", source[start:i]))
            continue
        tokens.append(("punct", ch))
        i += 1
    return tokens


def import_paths(source: str) -> list[str]:
    """Extract module paths from import and from-import declarations."""
    tokens = tokenize_imports(source)
    found: list[str] = []
    i = 0

    def parse_path(index: int) -> tuple[str | None, int]:
        if index >= len(tokens):
            return None, index
        kind, value = tokens[index]
        if kind == "string":
            return value, index + 1
        if kind != "ident":
            return None, index
        parts = [value]
        index += 1
        while index + 1 < len(tokens) and tokens[index] == ("punct", ".") and tokens[index + 1][0] == "ident":
            parts.append(tokens[index + 1][1])
            index += 2
        return ".".join(parts), index

    while i < len(tokens):
        kind, value = tokens[i]
        if kind == "ident" and value == "import":
            path, next_index = parse_path(i + 1)
            if path:
                found.append(path)
                i = next_index
                continue
        elif kind == "ident" and value == "from":
            path, next_index = parse_path(i + 1)
            if path and next_index < len(tokens) and tokens[next_index] == ("ident", "import"):
                found.append(path)
                i = next_index + 1
                continue
        i += 1
    return found


def resolve_yilang_import(root: Path, source_file: Path, requested: str,
                          search_paths: list[Path]) -> Path:
    candidates: list[Path] = []
    if requested.startswith("std."):
        relative = Path(*requested[4:].split(".")).with_suffix(".yl")
        candidates.append(root / "stdlib" / relative)
    else:
        requested_path = Path(requested)
        if requested_path.is_absolute():
            candidates.append(requested_path)
        else:
            candidates.append(source_file.parent / requested_path)
            candidates.extend(directory / requested_path for directory in search_paths)
    for candidate in candidates:
        if candidate.is_file():
            resolved = candidate.resolve()
            try:
                resolved.relative_to(root.resolve())
            except ValueError as exc:
                raise YBEError(
                    "import resolves outside the workspace; external dependency hashing "
                    "is not supported by this prototype: " + str(resolved)
                ) from exc
            return resolved
    raise YBEError("cannot resolve YLang import " + repr(requested) + " from " + str(source_file))


def discover_yilang_inputs(root: Path, source_roots: list[str],
                           search_path_value: str) -> list[str]:
    """Recursively discover local and stdlib YLang imports for an action."""
    search_paths = [Path(item).resolve() for item in search_path_value.split(os.pathsep) if item]
    pending = [inside(root, item) for item in source_roots]
    visited: set[Path] = set()
    discovered: set[str] = set()
    while pending:
        source_file = pending.pop().resolve()
        try:
            relative = source_file.relative_to(root.resolve()).as_posix()
        except ValueError as exc:
            raise YBEError("YLang source is outside the workspace: " + str(source_file)) from exc
        if source_file in visited:
            continue
        if not source_file.is_file():
            raise YBEError("YLang source file does not exist: " + relative)
        visited.add(source_file)
        discovered.add(relative)
        try:
            source = source_file.read_text(encoding="utf-8")
        except (OSError, UnicodeError) as exc:
            raise YBEError("cannot read YLang source " + relative + ": " + str(exc)) from exc
        for requested in import_paths(source):
            dependency = resolve_yilang_import(root, source_file, requested, search_paths)
            if dependency not in visited:
                pending.append(dependency)
    return sorted(discovered)


class YBEError(Exception):
    pass


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def canonical_json(value: Any) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")


def digest_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def inside(root: Path, relative: str) -> Path:
    candidate = Path(relative)
    if candidate.is_absolute() or any(part == ".." for part in candidate.parts):
        raise YBEError("paths must be relative and may not contain '..': " + relative)
    result = (root / candidate).resolve()
    try:
        result.relative_to(root.resolve())
    except ValueError as exc:
        raise YBEError("path escapes workspace: " + relative) from exc
    return result


def tool_identity(command: list[str], root: Path) -> dict[str, str]:
    executable = shutil.which(command[0])
    if executable is None:
        candidate = inside(root, command[0])
        if candidate.is_file():
            executable = str(candidate)
    if executable is None:
        raise YBEError("cannot resolve action executable: " + command[0])
    path = Path(executable).resolve()
    if not path.is_file():
        raise YBEError("action executable is not a file: " + executable)
    return {"path": str(path), "sha256": digest_file(path)}


class Engine:
    def __init__(self, root: Path, cache: Path, use_cache: bool = True):
        self.root = root.resolve()
        self.cache = cache.resolve()
        self.use_cache = use_cache
        self.blobs = self.cache / "blobs"
        self.actions = self.cache / "actions"

    def load_manifest(self, path: Path) -> list[dict[str, Any]]:
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as exc:
            raise YBEError("cannot read manifest: " + str(exc)) from exc
        if not isinstance(data, dict):
            raise YBEError("manifest root must be a JSON object")
        if data.get("version") != 1 or not isinstance(data.get("actions"), list):
            raise YBEError("manifest requires version=1 and an actions array")
        seen: set[str] = set()
        output_owners: dict[str, str] = {}
        for action in data["actions"]:
            if not isinstance(action, dict):
                raise YBEError("each action must be an object")
            name = action.get("id")
            if not isinstance(name, str) or not name or name in seen:
                raise YBEError("action ids must be unique non-empty strings")
            seen.add(name)
            if not isinstance(action.get("command"), list) or not action["command"] or not all(isinstance(x, str) for x in action["command"]):
                raise YBEError("action " + name + " requires a non-empty string command array")
            for field in ("inputs", "outputs", "depends_on"):
                if not isinstance(action.get(field, []), list) or not all(isinstance(x, str) for x in action.get(field, [])):
                    raise YBEError("action " + name + " has invalid " + field)
            if not isinstance(action.get("ylang_sources", []), list) or not all(isinstance(x, str) for x in action.get("ylang_sources", [])):
                raise YBEError("action " + name + " has invalid ylang_sources")
            if not isinstance(action.get("search_path_env", "YLANG_PATH"), str):
                raise YBEError("action " + name + " search_path_env must be a string")
            if not action.get("outputs"):
                raise YBEError("action " + name + " must declare at least one output")
            action_inputs = set(action.get("inputs", [])) | set(action.get("ylang_sources", []))
            normalized_inputs = {
                inside(self.root, item).relative_to(self.root).as_posix()
                for item in action_inputs
            }
            for output in action["outputs"]:
                normalized_output = inside(self.root, output).relative_to(self.root).as_posix()
                if normalized_output in ("", "."):
                    raise YBEError("action " + name + " has an invalid output path: " + repr(output))
                if normalized_output in output_owners:
                    raise YBEError(
                        "output " + normalized_output + " is declared by both " +
                        output_owners[normalized_output] + " and " + name
                    )
                if normalized_output in normalized_inputs:
                    raise YBEError(
                        "action " + name + " declares the same path as input and output: " + output
                    )
                output_owners[normalized_output] = name
            if not isinstance(action.get("env", {}), dict):
                raise YBEError("action " + name + " env must be an object")
        return data["actions"]

    def order(self, actions: list[dict[str, Any]]) -> list[dict[str, Any]]:
        by_id = {item["id"]: item for item in actions}
        ordered: list[dict[str, Any]] = []
        temporary: set[str] = set()
        permanent: set[str] = set()

        def visit(name: str) -> None:
            if name not in by_id:
                raise YBEError("unknown dependency action: " + name)
            if name in permanent:
                return
            if name in temporary:
                raise YBEError("dependency cycle involving action: " + name)
            temporary.add(name)
            for dependency in by_id[name].get("depends_on", []):
                visit(dependency)
            temporary.remove(name)
            permanent.add(name)
            ordered.append(by_id[name])

        for action in actions:
            visit(action["id"])
        return ordered

    def action_key(self, action: dict[str, Any], completed: dict[str, dict[str, Any]]) -> tuple[str, dict[str, Any]]:
        inputs = {}
        declared_inputs = set(action.get("inputs", []))
        effective_environment = os.environ.copy()
        effective_environment.update({str(k): str(v) for k, v in action.get("env", {}).items()})
        source_roots = action.get("ylang_sources", [])
        if source_roots:
            search_env = str(action.get("search_path_env", "YLANG_PATH"))
            declared_inputs.update(discover_yilang_inputs(
                self.root, source_roots, effective_environment.get(search_env, "")
            ))
        for relative in sorted(declared_inputs):
            path = inside(self.root, relative)
            if not path.is_file():
                raise YBEError("missing input for " + action["id"] + ": " + relative)
            inputs[relative.replace(os.sep, "/")] = digest_file(path)
        dependencies = {}
        for name in sorted(action.get("depends_on", [])):
            dependencies[name] = completed[name]["outputs"]
        command = action["command"]
        descriptor = {
            "schema": CACHE_SCHEMA,
            "id": action["id"],
            "command": command,
            "tool": tool_identity(command, self.root),
            "inputs": inputs,
            "dependencies": dependencies,
            # Hash the complete inherited environment: it is not hermetic, but it
            # prevents reuse when an undeclared environment value changes.
            "env": dict(sorted(effective_environment.items())),
            "platform": {"system": platform.system(), "machine": platform.machine()},
            "outputs": sorted(action["outputs"]),
        }
        return sha256_bytes(canonical_json(descriptor)), descriptor

    def action_state_path(self, action_id: str) -> Path:
        identity = sha256_bytes(action_id.encode("utf-8"))
        return self.actions / "state" / (identity + ".json")

    def previous_descriptor(self, action_id: str) -> dict[str, Any] | None:
        path = self.action_state_path(action_id)
        try:
            payload = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            return None
        if (not isinstance(payload, dict) or payload.get("schema") != CACHE_SCHEMA
                or not isinstance(payload.get("descriptor"), dict)):
            return None
        return payload["descriptor"]

    def descriptor_changes(self, previous: dict[str, Any] | None,
                           current: dict[str, Any]) -> list[str]:
        if previous is None:
            return ["no previous successful action record"]
        changes: list[str] = []
        current_command = sha256_bytes(canonical_json(current.get("command", [])))
        if previous.get("command_digest") != current_command:
            changes.append("command changed")
        if previous.get("tool") != current.get("tool"):
            changes.append("tool identity changed")
        old_inputs = previous.get("inputs", {})
        new_inputs = current.get("inputs", {})
        if isinstance(old_inputs, dict) and isinstance(new_inputs, dict):
            for name in sorted(set(old_inputs) | set(new_inputs)):
                if old_inputs.get(name) != new_inputs.get(name):
                    changes.append("input changed: " + name)
        old_env = previous.get("env_digests", {})
        current_env = current.get("env", {})
        new_env = ({name: sha256_bytes(str(value).encode("utf-8"))
                    for name, value in current_env.items()}
                   if isinstance(current_env, dict) else {})
        if isinstance(old_env, dict):
            for name in sorted(set(old_env) | set(new_env)):
                if old_env.get(name) != new_env.get(name):
                    # Persist only hashes and print names, never secret values.
                    changes.append("environment variable changed: " + name)
        if previous.get("dependencies") != current.get("dependencies"):
            changes.append("dependency outputs changed")
        if previous.get("platform") != current.get("platform"):
            changes.append("platform identity changed")
        if previous.get("outputs") != current.get("outputs"):
            changes.append("declared outputs changed")
        return changes or ["action descriptor changed (unclassified field)"]

    def store_action_state(self, action_id: str, descriptor: dict[str, Any]) -> None:
        state_dir = self.actions / "state"
        state_dir.mkdir(parents=True, exist_ok=True)
        destination = self.action_state_path(action_id)
        safe_descriptor = {
            "command_digest": sha256_bytes(canonical_json(descriptor.get("command", []))),
            "tool": descriptor.get("tool"),
            "inputs": descriptor.get("inputs", {}),
            "dependencies": descriptor.get("dependencies", {}),
            "env_digests": {
                name: sha256_bytes(str(value).encode("utf-8"))
                for name, value in descriptor.get("env", {}).items()
            },
            "platform": descriptor.get("platform"),
            "outputs": descriptor.get("outputs", []),
        }
        payload = {"schema": CACHE_SCHEMA, "descriptor": safe_descriptor}
        with tempfile.NamedTemporaryFile(mode="wb", dir=state_dir, delete=False) as stream:
            temporary = Path(stream.name)
            stream.write(canonical_json(payload))
        try:
            os.replace(temporary, destination)
        finally:
            temporary.unlink(missing_ok=True)

    def cache_paths(self, key: str) -> tuple[Path, Path]:
        return self.actions / (key + ".json"), self.actions / (key + ".lock")

    def cache_miss_reason(self, key: str, outputs: list[str]) -> str | None:
        metadata_path, _ = self.cache_paths(key)
        if not metadata_path.is_file():
            return "no cache entry exists for this action key"
        try:
            metadata = json.loads(metadata_path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            return "cache metadata is unreadable or invalid JSON"
        if not isinstance(metadata, dict):
            return "cache metadata is not an object"
        if metadata.get("schema") != CACHE_SCHEMA:
            return "cache schema version differs"
        cached_outputs = metadata.get("outputs")
        if not isinstance(cached_outputs, dict) or set(cached_outputs) != set(outputs):
            return "cached output list differs from the action declaration"
        for relative, digest in cached_outputs.items():
            if (not isinstance(digest, str) or len(digest) != 64 or
                    any(character not in "0123456789abcdef" for character in digest)):
                return "cached output digest is malformed: " + str(relative)
            blob = self.blobs / digest
            if not blob.is_file():
                return "cached artifact is missing: " + str(relative)
            try:
                if digest_file(blob) != digest:
                    return "cached artifact failed SHA-256 verification: " + str(relative)
            except OSError:
                return "cached artifact cannot be read: " + str(relative)
        return None

    def print_graph(self, actions: list[dict[str, Any]]) -> None:
        print("YBE dependency graph")
        ordered = self.order(actions)
        if not ordered:
            print("  (no actions)")
            return
        for action in ordered:
            print("action " + action["id"])
            for dependency in sorted(action.get("depends_on", [])):
                print("  <- action:" + dependency)
            for relative in sorted(set(action.get("inputs", []))):
                print("  <- file:" + relative)
            for relative in sorted(set(action.get("outputs", []))):
                print("  -> output:" + relative)
            source_roots = action.get("ylang_sources", [])
            if source_roots:
                search_env = str(action.get("search_path_env", "YLANG_PATH"))
                effective = os.environ.copy()
                effective.update({str(k): str(v) for k, v in action.get("env", {}).items()})
                for relative in discover_yilang_inputs(
                    self.root, source_roots, effective.get(search_env, "")
                ):
                    print("  <- ylang:" + relative)

    def restore(self, key: str, outputs: list[str]) -> bool:
        metadata_path, _ = self.cache_paths(key)
        if not metadata_path.is_file():
            return False
        try:
            metadata = json.loads(metadata_path.read_text(encoding="utf-8"))
            if metadata.get("schema") != CACHE_SCHEMA or set(metadata.get("outputs", {})) != set(outputs):
                return False
            verified: dict[str, Path] = {}
            for relative, digest in metadata["outputs"].items():
                blob = self.blobs / digest
                if not blob.is_file() or digest_file(blob) != digest:
                    return False
                verified[relative] = blob
            for relative, blob in verified.items():
                destination = inside(self.root, relative)
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(blob, destination)
            return True
        except (OSError, ValueError, KeyError, TypeError, YBEError):
            return False

    def store(self, key: str, outputs: list[str]) -> dict[str, str]:
        self.blobs.mkdir(parents=True, exist_ok=True)
        self.actions.mkdir(parents=True, exist_ok=True)
        digests: dict[str, str] = {}
        for relative in outputs:
            path = inside(self.root, relative)
            if not path.is_file():
                raise YBEError("action did not produce declared output: " + relative)
            digest = digest_file(path)
            blob = self.blobs / digest
            if not blob.exists() or digest_file(blob) != digest:
                with tempfile.NamedTemporaryFile(dir=self.blobs, delete=False) as stream:
                    temporary = Path(stream.name)
                try:
                    shutil.copyfile(path, temporary)
                    os.replace(temporary, blob)
                finally:
                    temporary.unlink(missing_ok=True)
            if digest_file(blob) != digest:
                raise YBEError("cache blob failed integrity verification: " + digest)
            digests[relative] = digest
        metadata_path, _ = self.cache_paths(key)
        payload = {"schema": CACHE_SCHEMA, "outputs": digests}
        with tempfile.NamedTemporaryFile(mode="wb", dir=self.actions, delete=False) as stream:
            temporary = Path(stream.name)
            stream.write(canonical_json(payload))
        try:
            os.replace(temporary, metadata_path)
        finally:
            temporary.unlink(missing_ok=True)
        return digests

    def run(self, actions: list[dict[str, Any]], explain: bool = False) -> int:
        completed: dict[str, dict[str, Any]] = {}
        hits = 0
        misses = 0
        for action in self.order(actions):
            key, descriptor = self.action_key(action, completed)
            outputs = action["outputs"]
            reason = "cache disabled" if not self.use_cache else self.cache_miss_reason(key, outputs)
            previous = self.previous_descriptor(action["id"]) if self.use_cache else None
            changes = self.descriptor_changes(previous, descriptor) if self.use_cache else []
            if self.use_cache and reason is None and self.restore(key, outputs):
                hits += 1
                completed[action["id"]] = {"key": key, "outputs": {p: digest_file(inside(self.root, p)) for p in outputs}}
                self.store_action_state(action["id"], descriptor)
                print("CACHE", action["id"], key[:12])
                if explain:
                    print("EXPLAIN", action["id"] + ": cache hit; action key and all cached artifacts verified")
                continue
            misses += 1
            if reason is None:
                reason = "cache restoration failed validation"
            print("RUN  ", action["id"], key[:12], "(" + reason + ")")
            if explain:
                print("EXPLAIN", action["id"] + ": cache miss; " + reason)
                for change in changes:
                    print("  CHANGE", change)
            environment = os.environ.copy()
            environment.update({str(k): str(v) for k, v in action.get("env", {}).items()})
            # A cache miss must not let an old output masquerade as a fresh result.
            for relative in outputs:
                stale_output = inside(self.root, relative)
                if stale_output.exists():
                    if not stale_output.is_file():
                        raise YBEError("declared output is not a regular file: " + relative)
                    stale_output.unlink()
            command = [descriptor["tool"]["path"], *action["command"][1:]]
            result = subprocess.run(command, cwd=self.root, env=environment, check=False)
            if result.returncode != 0:
                raise YBEError("action " + action["id"] + " failed with exit code " + str(result.returncode))
            if self.use_cache:
                digests = self.store(key, outputs)
            else:
                digests = {relative: digest_file(inside(self.root, relative)) for relative in outputs}
            completed[action["id"]] = {"key": key, "outputs": digests}
            if self.use_cache:
                self.store_action_state(action["id"], descriptor)
        print("YBE summary: " + str(hits) + " cache hit(s), " + str(misses) + " action(s) executed")
        return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path, help="JSON action-graph manifest")
    parser.add_argument("--root", type=Path, default=Path.cwd(), help="workspace root (default: current directory)")
    parser.add_argument("--cache-dir", type=Path, default=Path(".ybe/cache"), help="local cache directory")
    parser.add_argument("--no-cache", action="store_true", help="execute every action without cache reuse")
    parser.add_argument("--graph", action="store_true", help="print the resolved dependency graph without executing actions")
    parser.add_argument("--explain", action="store_true", help="explain cache hits and misses while executing")
    args = parser.parse_args()
    root = args.root.resolve()
    cache = args.cache_dir if args.cache_dir.is_absolute() else root / args.cache_dir
    manifest = args.manifest if args.manifest.is_absolute() else root / args.manifest
    try:
        engine = Engine(root, cache, use_cache=not args.no_cache)
        actions = engine.load_manifest(manifest)
        if args.graph:
            engine.print_graph(actions)
            return 0
        return engine.run(actions, explain=args.explain)
    except (YBEError, OSError) as exc:
        print("ybe: error:", exc, file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
