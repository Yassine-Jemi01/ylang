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
        self.blobs.mkdir(parents=True, exist_ok=True)
        self.actions.mkdir(parents=True, exist_ok=True)

    def load_manifest(self, path: Path) -> list[dict[str, Any]]:
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as exc:
            raise YBEError("cannot read manifest: " + str(exc)) from exc
        if data.get("version") != 1 or not isinstance(data.get("actions"), list):
            raise YBEError("manifest requires version=1 and an actions array")
        seen: set[str] = set()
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
            if not action.get("outputs"):
                raise YBEError("action " + name + " must declare at least one output")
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
        for relative in sorted(set(action.get("inputs", []))):
            path = inside(self.root, relative)
            if not path.is_file():
                raise YBEError("missing input for " + action["id"] + ": " + relative)
            inputs[relative.replace(os.sep, "/")] = digest_file(path)
        dependencies = {}
        for name in sorted(action.get("depends_on", [])):
            dependencies[name] = completed[name]["outputs"]
        command = action["command"]
        effective_environment = os.environ.copy()
        effective_environment.update({str(k): str(v) for k, v in action.get("env", {}).items()})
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

    def cache_paths(self, key: str) -> tuple[Path, Path]:
        return self.actions / (key + ".json"), self.actions / (key + ".lock")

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

    def run(self, actions: list[dict[str, Any]]) -> int:
        completed: dict[str, dict[str, Any]] = {}
        hits = 0
        misses = 0
        for action in self.order(actions):
            key, descriptor = self.action_key(action, completed)
            outputs = action["outputs"]
            if self.use_cache and self.restore(key, outputs):
                hits += 1
                completed[action["id"]] = {"key": key, "outputs": {p: digest_file(inside(self.root, p)) for p in outputs}}
                print("CACHE", action["id"], key[:12])
                continue
            misses += 1
            reason = "cache disabled" if not self.use_cache else "missing or invalid cache entry"
            print("RUN  ", action["id"], key[:12], "(" + reason + ")")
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
            digests = self.store(key, outputs)
            completed[action["id"]] = {"key": key, "outputs": digests}
        print("YBE summary: " + str(hits) + " cache hit(s), " + str(misses) + " action(s) executed")
        return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path, help="JSON action-graph manifest")
    parser.add_argument("--root", type=Path, default=Path.cwd(), help="workspace root (default: current directory)")
    parser.add_argument("--cache-dir", type=Path, default=Path(".ybe/cache"), help="local cache directory")
    parser.add_argument("--no-cache", action="store_true", help="execute every action without cache reuse")
    args = parser.parse_args()
    root = args.root.resolve()
    cache = args.cache_dir if args.cache_dir.is_absolute() else root / args.cache_dir
    manifest = args.manifest if args.manifest.is_absolute() else root / args.manifest
    try:
        engine = Engine(root, cache, use_cache=not args.no_cache)
        return engine.run(engine.load_manifest(manifest))
    except (YBEError, OSError) as exc:
        print("ybe: error:", exc, file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
