#!/usr/bin/env python3
"""Ensure every stable diagnostic code emitted by the compiler is documented."""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE_DIR = ROOT / "src"
CATALOGS = (
    ROOT / "docs/error-codes.md",
    ROOT / "docs/online-book/src/reference/error-codes.md",
)
EMITTED_CODE = re.compile(r'"(E[0-9]{4})"\\s*,')
DOCUMENTED_CODE = re.compile(r"\\bE[0-9]{4}\\b")


def main() -> int:
    emitted: set[str] = set()
    for path in sorted(SOURCE_DIR.rglob("*")):
        if path.is_file() and path.suffix.lower() in {".c", ".h"}:
            try:
                source = path.read_text(encoding="utf-8")
            except UnicodeDecodeError as error:
                print(f"FAIL: {path.relative_to(ROOT)} is not UTF-8: {error}", file=sys.stderr)
                return 1
            emitted.update(EMITTED_CODE.findall(source))

    if not emitted:
        print("FAIL: no diagnostic codes found in compiler sources", file=sys.stderr)
        return 1

    failures: list[str] = []
    for catalog in CATALOGS:
        try:
            content = catalog.read_text(encoding="utf-8")
        except OSError as error:
            failures.append(f"{catalog.relative_to(ROOT)}: {error}")
            continue
        documented = set(DOCUMENTED_CODE.findall(content))
        missing = sorted(emitted - documented)
        if missing:
            failures.append(
                f"{catalog.relative_to(ROOT)}: undocumented diagnostic codes: {', '.join(missing)}"
            )

    if failures:
        print("\n".join(failures), file=sys.stderr)
        return 1

    print(f"PASS: all {len(emitted)} emitted diagnostic codes are documented in both catalogs")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
