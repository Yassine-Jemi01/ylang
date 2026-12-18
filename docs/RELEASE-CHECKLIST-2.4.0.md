# YLang 2.4.0 — Stable Release Checklist

This checklist records the release state for the 2.4.0 candidate on `main`. Automated validation is evaluated by the stable-release workflow against one exact commit; earlier SHA results are not substituted.

## Scope and integration

- [x] The frozen 2.4 development line was integrated into `main` by PR [#154](https://github.com/Yassine-Jemi01/ylang/pull/154) (merge commit `ce3bb3ad21f4f16d3f744a299b7dfb8a7031f810`).
- [x] The integration target was `main`; the superseded PRs #137 and #149 and stale overlapping PR #152 were not merged.
- [x] The 2.4 scope, promoted subsets, limitations, and deferred work are recorded in [ROADMAP-2.4.0.md](ROADMAP-2.4.0.md).
- [x] The release notes describe the bounded implementation and explicit deferrals rather than promising the broader proposals.
- [x] `VERSION` and `.github/PUBLISH_STABLE` both identify `2.4.0`.
- [x] The package build derives the version-matched changelog, roadmap, and release checklist from `VERSION`; the release workflow checks those same version-matched files.
- [x] The owner explicitly authorized preparation of the 2.4.0 stable publication in this conversation.

## Automated release gates

The stable-release workflow is the source of truth for these gates. It runs compiler/regression and sanitizer jobs on Linux GCC, Linux Clang, and macOS Clang; native Windows smoke tests; YSPM package build and isolated install/lifecycle checks; editor diagnostics; website integrity; Zed Tree-sitter; and CircleCI status checks. The publish job depends on every required job and cannot run unless all of them succeed on the exact commit being published.

The workflow run for the authorization commit is not sufficient evidence for later commits. The final run must be inspected after the final documentation/workflow changes. A failed, cancelled, skipped-required, or still-running gate blocks publication.

## Independent review

- [ ] **BLOCKER:** An independent reviewer (not the author) has reviewed the final integration/release diff and confirmed that blocking findings are resolved. PR #154 records no independent review. Do not publish a stable release until this review is recorded, or until the project owner explicitly changes this release policy.

## Publication verification

The workflow refuses to overwrite an existing `v2.4.0` tag or GitHub release. It creates the tag and release only from the exact commit whose required jobs passed, and attaches the YSPM package artifact from that same workflow run.

No manual checkbox can substitute for the workflow result or independent review.
