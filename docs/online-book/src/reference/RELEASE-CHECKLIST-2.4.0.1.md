# YLang 2.4.0.1 — Release Candidate Checklist

All candidate acceptance gates below were verified on the release candidate source tree. The main-branch publication workflow must still repeat its release checks against the exact commit it publishes.

## Scope and version

- [x] Candidate branch is based on the published `v2.4.0` line plus reviewed maintenance fixes.
- [x] `VERSION`, package metadata, CLI version output, release notes, and book references agree on `2.4.0.1`.
- [x] No 3.0-only work or breaking language changes are included.
- [x] Every behavior change has a regression fixture and documented platform contract.

## Compiler and runtime

- [x] Linux GCC full regression suite passes.
- [x] Linux Clang full regression suite passes.
- [x] AddressSanitizer and UndefinedBehaviorSanitizer suites pass.
- [x] macOS Clang build and regression suite pass.
- [x] Native Windows UCRT64 build and smoke suite pass.
- [x] Runtime template generation is reproducible and clean.
- [x] Import, CLI, error-path, ownership, and cleanup regression tests pass.

## Standard library and tools

- [x] Filesystem API tests pass on each supported platform.
- [x] `std.process.output` overflow regression proves the child can finish writing beyond 64 MiB and that excess bytes are drained.
- [x] Direct process execution, output capture, shell opt-in, and documented failure/exit-code behavior pass on each supported platform.
- [x] Windows `process.run` preserves redirected stdin/stdout/stderr; `process.output` captures stdout and inherits stderr; both APIs pass the unrelated-parent-handle sentinel probe.
- [x] I/O failure and atomic-write tests pass.
- [x] YLanglings unit, install, verify, and uninstall tests pass.
- [x] YSPM package build, archive inspection, install, and lifecycle smoke pass.
- [x] VS Code, Neovim, Vim, and Zed diagnostics/grammar checks pass.
- [x] English and Arabic documentation builds and integrity checks pass.
- [x] English and Arabic online-book chapters, navigation, and API reference for `std.process` are present and synchronized.

## Release engineering

- [x] Package contains the exact version-matched changelog, roadmap, and checklist.
- [x] Release workflow accepts the four-component patch version and checks the exact candidate SHA.
- [x] No required job is failed, cancelled, skipped, or still running on the validated candidate.
- [x] CircleCI required statuses pass on the exact candidate SHA.
- [x] Release notes are final and accurately state platform limitations.
- [x] Explicit owner authorization for publication was given on 2026-12-26 in this conversation.
- [x] Tag `v2.4.0.1` and GitHub release did not exist at the pre-publication verification.

## Validation record

- Candidate source SHA: `28aa88f468683fbfae53e300219c3b385717102f`.
- GitHub Actions CI run #6836: all 9 jobs succeeded, including Linux GCC/Clang, macOS Clang, Windows UCRT64, FreeBSD, website, editor diagnostics, Zed, and YSPM.
- Nix Flake run #1964: succeeded.
- CircleCI contexts on the same candidate SHA: `ci/circleci: build-and-test` and `ci/circleci: sanitizer-tests` both succeeded.
- The publication workflow is required to rerun its release matrix, Windows, package, editor, website, Zed, and CircleCI checks on the exact main-branch commit before it creates the tag and GitHub release.

Do not bypass the main-branch publication workflow or publish from an unverified commit.
