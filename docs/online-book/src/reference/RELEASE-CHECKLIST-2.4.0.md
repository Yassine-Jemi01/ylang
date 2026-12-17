# YLang 2.4.0 — Release Candidate Checklist

This checklist governs the first stable YLang 2.4.0 release. It does not authorize merging, tagging, publishing, or changing the stable 2.3.0 version. Every gate must be verified against one exact release-candidate commit.

## Scope and compatibility

- [x] C17 with GCC/Clang is the only supported code-generation backend; NASM/assembly backend support is removed.
- [x] The 2.4 language scope and explicit deferred/partial features are recorded in [ROADMAP-2.4.0.md](ROADMAP-2.4.0.md).
- [x] Tuples are bounded to the documented 2–64 element value subset; destructuring and aggregate drop glue are excluded.
- [x] Fixed-size arrays support inferred length, indexed access, bounds checks, and local/global storage for documented non-owning element types; fixed-size local `owned_string` arrays have bounded move/cleanup support. The separate dynamic `Array<int>` API is move-only and uses named `array.*` operations without indexing syntax. Generic `Array<T>`, dynamic slices/nested arrays, dynamic-array globals/aggregate fields, fixed-size nested/const/returned arrays, and arrays of owning structs remain excluded.
- [x] C ABI FFI is import-only within the documented supported types; exports, generated headers, aggregate ABI, callbacks, variadics, and project linker metadata are excluded.
- [x] Typed raw pointers (`*T` / `*mut T`) are a separate unsafe facility from safe references, tested for scalar/fixed-width, enum, non-owning struct/tuple, string-view, handle, and nested-pointer targets. Pointers to owned storage and dynamic arrays are rejected; no automatic provenance/alignment/bounds/alias/lifetime analysis is claimed.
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

The exact candidate SHA and current GitHub Actions, Nix Flake, and CircleCI run IDs are maintained in [draft PR #154](https://github.com/Yassine-Jemi01/ylang/pull/154). Do not treat results from superseded commits as release evidence. Every required validation box above remains unchecked until all required workflows pass on one exact final candidate SHA.

The candidate pins YSPM draft PR #11 at `8ccc55013122d12b9f1d9176e7b9a62a93d7d06d`; that revision passed Go 1.23, Go 1.25, and Staticcheck. The YLang package workflow builds this exact YSPM revision and exercises package install/remove, dependency resolution, upgrade, and autoremove in an isolated root. YSPM's Go integration tests additionally cover release/ABI migration, explicit-install state, user config preservation, repository persistence across restart, and rollback after a failing postinstall hook. PR #11 remains Draft pending independent review and the remaining release gates.

PR #149 is superseded and marked do-not-merge. The current candidate contains typed raw pointers and their regression coverage; PR #152 is a stale overlapping draft and must not be merged into the candidate.

**Publication rule:** keep all validation boxes unchecked until every required gate passes on the exact final candidate SHA, the resulting diff has independent review, and the owner explicitly authorizes publication.
