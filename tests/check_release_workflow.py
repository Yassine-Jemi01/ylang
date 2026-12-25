#!/usr/bin/env python3
"""Guard the stable-release workflow against maintenance-version regressions."""

from __future__ import annotations

from pathlib import Path
import re
import sys

WORKFLOW = Path(".github/workflows/publish-stable.yml")


def fail(message: str) -> None:
    print(f"FAIL: {message}", file=sys.stderr)
    raise SystemExit(1)


def main() -> int:
    if not WORKFLOW.is_file():
        fail(f"missing workflow: {WORKFLOW}")
    source = WORKFLOW.read_text(encoding="utf-8")

    version_pattern = r"^[0-9]+\\.[0-9]+\\.[0-9]+(\\.[0-9]+)?$"
    if version_pattern not in source:
        fail("stable publisher must accept three-part stable and four-part maintenance versions")

    accepted = ("2.4.0", "2.4.0.1")
    rejected = ("2.4", "2.4.0.1.1", "2.4.0-rc1", "v2.4.0.1")
    for value in accepted:
        if re.fullmatch(r"[0-9]+\\.[0-9]+\\.[0-9]+(?:\\.[0-9]+)?", value) is None:
            fail(f"test fixture unexpectedly rejects valid version {value}")
    for value in rejected:
        if re.fullmatch(r"[0-9]+\\.[0-9]+\\.[0-9]+(?:\\.[0-9]+)?", value) is not None:
            fail(f"test fixture unexpectedly accepts invalid version {value}")

    if 'default: "2.4.0"' in source:
        fail("manual release confirmation must not default to the previous stable version")

    stable_heading = '# YLang ${EXPECTED_VERSION} — Stable Release'
    maintenance_heading = '# YLang ${EXPECTED_VERSION} — Maintenance Release'
    if stable_heading not in source or maintenance_heading not in source:
        fail("release-note validation must accept both stable and maintenance headings")

    if "if: github.ref == 'refs/heads/main'" not in source:
        fail("stable publication must remain restricted to main")
    if 'gh release create "$TAG"' not in source or '--target "$GITHUB_SHA"' not in source:
        fail("release tag must point to the exact commit tested by the workflow")
    if '--notes-file "docs/CHANGELOG-${EXPECTED_VERSION}.md"' not in source:
        fail("release notes must be selected from the exact version being published")

    print("PASS: stable and four-part maintenance release workflow checks")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
