# YLang 2.4.0.1 — Final Release Checklist

YLang 2.4.0.1 Mango is published. Candidate validation and post-merge main-branch validation are recorded separately below; the final CI run completed successfully on the documentation merge commit.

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
- [ ] Post-release YLanglings curriculum extension: 16 core + 12 optional exercises (28 total), including the filesystem directory workflow; verify all reference solutions and CLI/install contracts on the merged maintenance update.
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
- [x] Tag `v2.4.0.1` and the GitHub release were published by the successful stable-release workflow.

## Validation record

- Candidate source SHA: `28aa88f468683fbfae53e300219c3b385717102f`.
- GitHub Actions CI run #6836: all 9 jobs succeeded, including Linux GCC/Clang, macOS Clang, Windows UCRT64, FreeBSD, website, editor diagnostics, Zed, and YSPM.
- Nix Flake run #1964: succeeded.
- CircleCI contexts on the same candidate SHA: `ci/circleci: build-and-test` and `ci/circleci: sanitizer-tests` both succeeded.
- Main-branch post-release validation: commit `a7fb73b356b749d4af6f757d4f227a7df21a638a` (PR #165 merge). GitHub Actions CI run #6842, attempt 2, completed with `success`; all jobs passed, including macOS Clang, Linux GCC/Clang, Windows native, FreeBSD native, editor diagnostics, Zed, YSPM package lifecycle, and bilingual website integrity.
- Nix Flake run #1970 succeeded on the same main-branch commit. GitHub Pages deployment #572 succeeded. CircleCI `build-and-test` and `sanitizer-tests` statuses also succeeded on the same commit.
- The published release is available at https://github.com/Yassine-Jemi01/ylang/releases/tag/v2.4.0.1.

The candidate SHA and run IDs above are historical candidate evidence; the post-merge record is the final validation for the current `main` documentation state.

Do not bypass the main-branch publication workflow or publish from an unverified commit.
