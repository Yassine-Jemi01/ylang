#!/usr/bin/env python3
"""Microbenchmark the standalone YBE engine overhead and cache behavior.

This synthetic benchmark is a correctness/overhead harness, not a comparison
against the production YLang compiler or Make build.
"""
from __future__ import annotations

import argparse
import json
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

YBE = Path(__file__).with_name("ybe.py").resolve()

ACTION_CODE = (
    "import hashlib; from pathlib import Path; "
    "files=sorted(Path('src').rglob('*.yl')); "
    "h=hashlib.sha256(); "
    "[h.update(p.as_posix().encode()+b'\\0'+p.read_bytes()) for p in files]; "
    "Path('build/result.sha256').parent.mkdir(parents=True, exist_ok=True); "
    "Path('build/result.sha256').write_text(h.hexdigest())"
)


def timed(command: list[str], cwd: Path) -> tuple[float, subprocess.CompletedProcess[str]]:
    started = time.perf_counter()
    result = subprocess.run(command, cwd=cwd, text=True, capture_output=True, check=False)
    return time.perf_counter() - started, result


def prepare(root: Path, modules: int) -> tuple[Path, list[str]]:
    source_dir = root / "src"
    source_dir.mkdir(parents=True)
    source_names = []
    for index in range(modules):
        name = f"module_{index:04d}.yl"
        source_names.append(name)
        import_line = (
            f'import "module_{index - 1:04d}.yl" as previous;\\n'
            if index else ""
        )
        (source_dir / name).write_text(
            import_line + f"// deterministic benchmark input {index}\\n",
            encoding="utf-8",
        )
    manifest = {
        "version": 1,
        "actions": [{
            "id": "compile",
            "command": [sys.executable, "-c", ACTION_CODE],
            "ylang_sources": ["src/" + source_names[-1]],
            "outputs": ["build/result.sha256"],
        }],
    }
    manifest_path = root / "ybe.json"
    manifest_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    return manifest_path, source_names


def run_trial(modules: int) -> dict[str, float]:
    with tempfile.TemporaryDirectory(prefix="ybe-bench-") as temporary:
        root = Path(temporary)
        manifest, _ = prepare(root, modules)
        direct = [sys.executable, "-c", ACTION_CODE]

        baseline_time, baseline = timed(direct, root)
        if baseline.returncode:
            raise RuntimeError("baseline failed: " + baseline.stderr)
        expected = (root / "build/result.sha256").read_text(encoding="utf-8")

        cache = root / ".ybe" / "cache"
        ybe_command = [sys.executable, str(YBE), str(manifest), "--root", str(root),
                       "--cache-dir", str(cache)]

        (root / "build/result.sha256").unlink()
        cold_time, cold = timed(ybe_command, root)
        if cold.returncode:
            raise RuntimeError("YBE cold run failed: " + cold.stderr)
        if (root / "build/result.sha256").read_text(encoding="utf-8") != expected:
            raise RuntimeError("YBE cold output differs from baseline")

        (root / "build/result.sha256").unlink()
        warm_time, warm = timed(ybe_command, root)
        if warm.returncode:
            raise RuntimeError("YBE warm run failed: " + warm.stderr)
        if "CACHE compile" not in warm.stdout:
            raise RuntimeError("warm run did not restore the cached action")
        if (root / "build/result.sha256").read_text(encoding="utf-8") != expected:
            raise RuntimeError("YBE cached output differs from baseline")

        (root / "build/result.sha256").unlink()
        uncached_time, uncached = timed(ybe_command + ["--no-cache"], root)
        if uncached.returncode:
            raise RuntimeError("YBE --no-cache run failed: " + uncached.stderr)
        if (root / "build/result.sha256").read_text(encoding="utf-8") != expected:
            raise RuntimeError("YBE uncached output differs from baseline")

        return {
            "baseline_direct_s": baseline_time,
            "ybe_cold_s": cold_time,
            "ybe_warm_restore_s": warm_time,
            "ybe_no_cache_s": uncached_time,
        }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runs", type=int, default=5)
    parser.add_argument("--modules", type=int, default=100)
    args = parser.parse_args()
    if args.runs < 1 or args.modules < 1:
        parser.error("--runs and --modules must be positive")

    samples = [run_trial(args.modules) for _ in range(args.runs)]
    medians = {
        key: statistics.median(sample[key] for sample in samples)
        for key in samples[0]
    }
    print(json.dumps({
        "benchmark": "synthetic-ybe-engine-overhead",
        "runs": args.runs,
        "modules": args.modules,
        "medians_seconds": medians,
        "samples_seconds": samples,
        "note": "Not a production YLang compiler or Make performance comparison.",
    }, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
