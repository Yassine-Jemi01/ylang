# YLang 2.4.0 — Release Candidate Checklist

This checklist governs the first stable YLang 2.4.0 release. It does not authorize merging, tagging, publishing, or changing the stable 2.3.0 version. Every gate must be verified against one exact release-candidate commit.

## Scope and compatibility

- [x] C17 with GCC/Clang is the only supported code-generation backend; NASM/assembly backend support is removed.
- [x] The 2.4 language scope and explicit deferred/partial features are recorded in [ROADMAP-2.4.0.md](ROADMAP-2.4.0.md).
- [x] Tuples are bounded to the documented 2–64 element value subset; destructuring and aggregate drop glue are excluded.
- [x] Fixed-size arrays support inferred length, indexed access, bounds checks, and local/global storage for documented non-owning element types; fixed-size local `owned_string` arrays have bounded move/cleanup support. The separate dynamic `Array<int>` API is move-only and uses named `array.*` operations without indexing syntax. Generic `Array<T>`, dynamic slices/nested arrays, dynamic-array globals/aggregate fields, fixed-size nested/const/returned arrays, and arrays of owning structs remain excluded.
- [x] C ABI FFI is import-only within the documented supported types; exports, generated headers, aggregate ABI, callbacks, variadics, and project linker metadata are excluded.
- [x] Raw pointers are a separate unsafe facility from safe references; their documented subset has no automatic provenance/alignment/bounds/alias/lifetime analysis.
- [x] The bounded local lexical `&T` / `&mut T` subset is promoted for 2.4: local bindings, parameters, synchronous call-site borrows, reborrowing, and tracked field/index places are covered. Returning or storing references, global/aggregate references, non-lexical lifetimes, disjoint-field analysis, and FFI references remain excluded; this is not a complete borrow checker.
- [x] Stable compatibility is preserved: `VERSION` remains `2.3.0` until a separately authorized release.

## Integration and review

- [ ] Reconcile the 2.4 development line with the latest `main` without dropping either side's changes.
- [ ] Resolve all integration conflicts and review the resulting merge diff.
- [ ] Ensure the final release PR targets `main`, not an intermediate feature branch.
- [ ] Complete an independent code review and address all blocking comments.
- [ ] Confirm the final scope, release notes, examples, CLI help, package metadata, and book agree.

## Required validation on one exact candidate commit

- [ ] Clean Linux GCC build and full regression suite.
- [ ] Clean Linux Clang build and full regression suite.
- [ ] Linux AddressSanitizer and UndefinedBehaviorSanitizer suite.
- [ ] macOS Clang build and supported runtime/regression checks.
- [ ] Native Windows MinGW-w64/UCRT64 smoke suite; do not claim MSVC or full Windows parity.
- [ ] Nix Flake build, tests, package/profile entry point, and development-shell checks.
- [ ] YSPM package build, metadata, install/remove, dependency, and upgrade smoke checks.
- [ ] VS Code/Neovim diagnostics, Zed Tree-sitter, homepage, online-book, and website integrity checks.
- [ ] CircleCI build-and-test and sanitizer jobs.
- [ ] Review the exact run results and confirm every required job is successful for the same candidate SHA.

## Release metadata and publication

- [ ] Update `VERSION` and package metadata to `2.4.0` only after the candidate is accepted.
- [ ] Finalize `CHANGELOG-2.4.0.md` and remove the Unreleased label only at release time.
- [ ] Verify clean install/use instructions and release artifacts from a clean checkout.
- [ ] Confirm no existing `v2.4.0` tag or release will be overwritten.
- [ ] Obtain explicit release authorization.
- [ ] Merge the approved release PR to `main`, then tag and publish the exact tested commit.

## Current evidence snapshot (not a completed release gate)

The current integration candidate is tracked in [draft PR #154](https://github.com/Yassine-Jemi01/ylang/pull/154), targeting `main`. The branch is `release/2.4-integration-candidate`; its current head before this evidence update is `66ef79e3038985a632964366c68ec6c42afbd81e`. This checklist update and the YSPM pin update must be included in the next candidate SHA, and all required workflows must pass on that exact SHA.

Evidence from the preceding source snapshot `66ef79e3038985a632964366c68ec6c42afbd81e` (not the next candidate):
- GitHub Actions CI run [50144537786](https://github.com/Yassine-Jemi01/ylang/actions/runs/50144537786) was still running. Website integrity, Zed Tree-sitter, editor diagnostics, and the YSPM package build/install/remove smoke job had succeeded; Linux GCC/Clang sanitizers, macOS, Windows, and FreeBSD were still running.
- GitHub Actions Nix Flake run [50144538041](https://github.com/Yassine-Jemi01/ylang/actions/runs/50144538041) was still running.
- CircleCI `build-and-test` had succeeded; `sanitizer-tests` was still running.
- YSPM draft PR #11 head `cc2b6d6aa61b37269d040ef6be0a4c7f80a09926` passed Go 1.23, Go 1.25, and Staticcheck on both push and pull-request workflows ([50144685090](https://github.com/Yassine-Jemi01/yspm/actions/runs/50144685090), [50144697596](https://github.com/Yassine-Jemi01/yspm/actions/runs/50144697596)). The YLang package CI is now pinned to this exact YSPM head. PR #11 remains unmerged and still requires clean-system install/upgrade smoke testing and independent review.

The YLang package workflow also checks that the built archive contains the version-matched release checklist and roadmap, plus the ownership, pointer, FFI, struct, enum, and ANSI references. Its package install smoke test verifies the version-matched checklist after installation.

The older [PR #149](https://github.com/Yassine-Jemi01/ylang/pull/149) is a stale draft integration attempt based on an older development head and has merge conflicts. PR #154 is the current integration candidate; neither PR is authorized to merge or publish.

**Publication rule:** keep all validation boxes unchecked until every required gate passes on the exact final candidate SHA, the resulting diff has independent review, and the owner explicitly authorizes publication.