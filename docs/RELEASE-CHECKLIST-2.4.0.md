# YLang 2.4.0 — Release Candidate Checklist

This checklist governs the first stable YLang 2.4.0 release. It does not authorize merging, tagging, publishing, or changing the stable 2.3.0 version. Every gate must be verified against one exact release-candidate commit.

## Scope and compatibility

- [x] C17 with GCC/Clang is the only supported code-generation backend; NASM/assembly backend support is removed.
- [x] The 2.4 language scope and explicit deferred/partial features are recorded in [ROADMAP-2.4.0.md](ROADMAP-2.4.0.md).
- [x] Tuples are bounded to the documented 2–64 element value subset; destructuring and aggregate drop glue are excluded.
- [x] Array support is limited to the documented move-only `Array<int>` API; generic arrays, slices, nested arrays, indexing syntax, globals, and aggregate fields are excluded.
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

The current integration candidate is tracked in [draft PR #154](https://github.com/Yassine-Jemi01/ylang/pull/154), targeting `main`. The branch is `release/2.4-integration-candidate`; its current source head before this checklist update is `97919b720a575595f4243f8871d3a18885147a65`. This checklist update itself must be included in the next candidate SHA and all required workflows must be rerun for that exact SHA.

Evidence from the preceding source snapshot `f8dcc0af39b6dba2ac9f11d68d84bee52eb5e0a2` (not the current candidate):
- GitHub Actions Nix Flake run [50141411512](https://github.com/Yassine-Jemi01/ylang/actions/runs/50141411512) succeeded, including the flake build/tests, packaged CLI, Nix profile entry point, and optional runtime checks.
- CircleCI `build-and-test` and `sanitizer-tests` commit statuses were successful.
- GitHub Actions CI run [50141411474](https://github.com/Yassine-Jemi01/ylang/actions/runs/50141411474) was still running when superseded. Zed Tree-sitter, website integrity, editor diagnostics, and YSPM package-artifact jobs had succeeded; Linux GCC/Clang, macOS, Windows, and FreeBSD validation had not all completed on that snapshot.
- YSPM draft PR #11 head `bf99d69aaad9afba8b25b7d83148f804b5576764` passed its Go 1.23, Go 1.25, and staticcheck workflows. It remains unmerged and still requires clean-system installation/upgrade smoke testing.

The integration candidate now pins the YLang package smoke workflow to that hardened YSPM PR head and includes the version-matched release checklist in the YSPM package. The candidate's latest GitHub Actions CI and Nix Flake runs are [50143129245](https://github.com/Yassine-Jemi01/ylang/actions/runs/50143129245) and [50143129222](https://github.com/Yassine-Jemi01/ylang/actions/runs/50143129222); both are pending/running and are not evidence of success yet.

The older [PR #149](https://github.com/Yassine-Jemi01/ylang/pull/149) is a stale draft integration attempt based on an older development head and has merge conflicts. PR #154 is the current integration candidate; neither PR is authorized to merge or publish.

**Publication rule:** keep all validation boxes unchecked until every required gate passes on the exact final candidate SHA, the resulting diff has independent review, and the owner explicitly authorizes publication.
