#!/usr/bin/env python3
"""Verify that a YBE manifest produces identical declared outputs in clean workspaces.

This executes manifest commands. Only use it with trusted manifests; it is not a
sandbox and does not make commands hermetic.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from ybe import Engine, YBEError, digest_file, inside


def workspace_ignore(_directory: str, names: list[str]) -> set[str]:
    ignored = {".git", ".ybe", "__pycache__", ".pytest_cache"}
    return ignored.intersection(names)


def output_digests(root: Path, actions: list[dict]) -> dict[str, str]:
    outputs = sorted({item for action in actions for item in action.get("outputs", [])})
    result: dict[str, str] = {}
    for relative in outputs:
        path = inside(root, relative)
        if not path.is_file():
            raise YBEError("verification build did not produce declared output: " + relative)
        result[relative] = digest_file(path)
    return result


def run_verification(root: Path, manifest: Path, runs: int,
                     keep_workspaces: bool) -> int:
    root = root.resolve()
    manifest = manifest if manifest.is_absolute() else root / manifest
    manifest = manifest.resolve()
    try:
        manifest_relative = manifest.relative_to(root).as_posix()
    except ValueError as exc:
        raise YBEError("manifest must be inside the workspace") from exc
    if not manifest.is_file():
        raise YBEError("manifest does not exist: " + str(manifest))

    actions = Engine(root, root / ".ybe-verify-cache", use_cache=False).load_manifest(manifest)
    if not actions:
        raise YBEError("manifest contains no actions to verify")

    temp_context = tempfile.TemporaryDirectory(prefix="ybe-verify-")
    temp_root = Path(temp_context.name)
    reference: dict[str, str] | None = None
    reference_workspace: Path | None = None
    success = False
    try:
        for index in range(runs):
            workspace = temp_root / ("run-" + str(index + 1))
            shutil.copytree(root, workspace, ignore=workspace_ignore)
            command = [
                sys.executable, str(Path(__file__).resolve().with_name("ybe.py")),
                manifest_relative, "--root", str(workspace),
                "--cache-dir", ".ybe-verify-cache", "--no-cache",
            ]
            completed = subprocess.run(
                command, cwd=workspace, text=True, capture_output=True, check=False
            )
            print("=== verification run " + str(index + 1) + "/" + str(runs) + " ===")
            if completed.stdout:
                print(completed.stdout, end="" if completed.stdout.endswith("\n") else "\n")
            if completed.returncode != 0:
                if completed.stderr:
                    print(completed.stderr, file=sys.stderr, end="")
                raise YBEError("YBE execution failed in verification run " + str(index + 1)
                               + " (exit code " + str(completed.returncode) + ")")
            digests = output_digests(workspace, actions)
            if reference is None:
                reference = digests
                reference_workspace = workspace
                continue
            if digests != reference:
                assert reference_workspace is not None
                changed = sorted(set(reference) | set(digests))
                differences = [name for name in changed if reference.get(name) != digests.get(name)]
                print("NON-REPRODUCIBLE: output digests differ between clean runs.")
                for name in differences:
                    print("  " + name + ": " + str(reference.get(name)) + " != "
                          + str(digests.get(name)))
                return 2

        print("REPRODUCIBLE: " + str(len(reference or {})) + " declared output(s) matched "
              + "across " + str(runs) + " clean runs.")
        success = True
        return 0
    finally:
        if keep_workspaces:
            print("Verification workspaces retained at: " + str(temp_root))
        else:
            temp_context.cleanup()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path, help="YBE JSON manifest inside the workspace")
    parser.add_argument("--root", type=Path, default=Path.cwd(), help="source workspace root")
    parser.add_argument("--runs", type=int, default=2, help="number of clean builds to compare (minimum 2)")
    parser.add_argument("--keep-workspaces", action="store_true",
                        help="retain temporary verification workspaces for inspection")
    args = parser.parse_args()
    if args.runs < 2:
        parser.error("--runs must be at least 2")
    try:
        return run_verification(args.root, args.manifest, args.runs, args.keep_workspaces)
    except (YBEError, OSError, ValueError, json.JSONDecodeError) as exc:
        print("ybe-verify: error: " + str(exc), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
