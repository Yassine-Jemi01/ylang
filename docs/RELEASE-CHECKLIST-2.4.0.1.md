# YLang 2.4.0.1 — Release Candidate Checklist

This file tracks the 2.4.0.1 maintenance candidate. It is intentionally incomplete until all gates pass on one exact commit. This checklist is not publication authorization.

## Scope and version

- [ ] Candidate branch is based on the published `v2.4.0` line plus reviewed maintenance fixes.
- [ ] `VERSION`, package metadata, CLI version output, release notes, and book references agree on `2.4.0.1`.
- [ ] No 3.0-only work or breaking language changes are included.
- [ ] Every behavior change has a regression fixture and documented platform contract.

## Compiler and runtime

- [ ] Linux GCC full regression suite passes.
- [ ] Linux Clang full regression suite passes.
- [ ] AddressSanitizer and UndefinedBehaviorSanitizer suites pass.
- [ ] macOS Clang build and regression suite pass.
- [ ] Native Windows UCRT64 build and smoke suite pass.
- [ ] Runtime template generation is reproducible and clean.
- [ ] Import, CLI, error-path, ownership, and cleanup regression tests pass.

## Standard library and tools

- [ ] Filesystem API tests pass on each supported platform.
- [ ] `std.process.output` overflow regression proves the child can finish writing beyond 64 MiB and that excess bytes are drained.
- [ ] Direct process execution, output capture, shell opt-in, and documented failure/exit-code behavior pass on each supported platform.
- [ ] Windows `process.run` preserves redirected stdin/stdout/stderr; `process.output` captures stdout and inherits stderr; both APIs pass the unrelated-parent-handle sentinel probe.
- [ ] I/O failure and atomic-write tests pass.
- [ ] YLanglings unit, install, verify, and uninstall tests pass.
- [ ] YSPM package build, archive inspection, install, and lifecycle smoke pass.
- [ ] VS Code, Neovim, Vim, and Zed diagnostics/grammar checks pass.
- [ ] English and Arabic documentation builds and integrity checks pass.
- [ ] English and Arabic online-book chapters, navigation, and API reference for `std.process` are present and synchronized.

## Release engineering

- [ ] Package contains the exact version-matched changelog, roadmap, and checklist.
- [ ] Release workflow accepts the four-component patch version and checks the exact candidate SHA.
- [ ] No required job is failed, cancelled, skipped, or still running.
- [ ] CircleCI required statuses pass on the exact candidate SHA.
- [ ] Release notes are final and accurately state platform limitations.
- [ ] Explicit owner authorization for publication is recorded.
- [ ] Tag `v2.4.0.1` and GitHub release do not already exist.

Do not publish while any checkbox remains unchecked.
