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

## Last completed evidence snapshot (superseded; not the final release candidate)

The earlier documentation/source head `1a26dbc8abd947b032a02fd4e171cf7514253df2` passed GitHub Actions CI run [49806173097](https://github.com/Yassine-Jemi01/ylang/actions/runs/49806173097), Nix Flake run [49806173239](https://github.com/Yassine-Jemi01/ylang/actions/runs/49806173239), and CircleCI build-and-test plus sanitizer statuses. Those results validate that exact SHA only and do not validate the later stabilization fixes, regression tests, or documentation updates.

The current stabilization head before this checklist refresh is `6f0c8ba164b16a4397ec2bc9638aac7cefd81ec5`. Its GitHub Actions CI run [50139622127](https://github.com/Yassine-Jemi01/ylang/actions/runs/50139622127), Nix Flake run [50139621894](https://github.com/Yassine-Jemi01/ylang/actions/runs/50139621894), and CircleCI statuses are being re-run. This checklist refresh is itself a documentation change and requires fresh same-head verification after commit. Keep the corresponding validation boxes unchecked until those runs complete successfully.

The integration attempt is tracked in [PR #149](https://github.com/Yassine-Jemi01/ylang/pull/149). It is Draft and currently has merge conflicts; do not merge it until those conflicts are resolved and the complete validation matrix passes.

**Publication rule:** YLang 2.4.0 is not released until every required gate above is checked on the final exact candidate commit and the owner explicitly authorizes publication.
