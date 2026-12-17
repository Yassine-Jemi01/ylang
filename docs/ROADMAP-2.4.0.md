# YLang 2.4.0 — Stabilization and release gate

**Feature scope frozen:** 17 December 2026. YLang 2.4 is now in its stabilization phase. Work is focused on bug fixes, edge-case coverage, platform reliability, YSPM, YLanglings, and documentation. This checklist tracks the remaining implementation, validation, and publication gates; freezing the feature scope does not itself make 2.4 a stable release.

YLang 2.4 must not be published as stable while any required feature is partial, unsupported on a promised target, or dependent on unverified backend behavior.

Each area must end in one of two states: **Promoted** (implementation, semantics, tests, documentation, packaging, and supported-platform behavior are complete and reviewed) or **Removed/deferred** (removed from the 2.4 release surface, claims corrected, and scheduled for a later release). Deleting the word experimental is not completion.

The broader [capability roadmap](ROADMAP-2.4.md), [design decisions](YLANG-2.4-DECISIONS.md), [syntax RFC](SYNTAX-2.4-RFC.md), and [FFI proposal](FFI-SPEC.md) contain aspirational design work. They are not additional 2.4.0 release commitments. The inventory below explicitly records which of those designs are deferred.

## Completion rules
- Define the exact language/API contract and failure behavior before promoting a feature.
- Add positive, negative, boundary, resource-lifetime, and regression tests.
- Run GCC and Clang on Linux and macOS where supported; run native Windows tests for every Windows claim.
- Keep backend support honest: implement parity or reject unsupported constructs with actionable diagnostics.
- Test optional dependencies both present and absent, clean builds, installation, and real execution—not only syntax checking.
- Update the specification, feature guide, CLI/help, README, website/book, examples, package metadata, and changelog together.
- Remove stale experimental/partial/not-implemented claims only after acceptance tests pass.
- Preserve stable 2.3 compatibility.

## Inventory and acceptance gates

## Core language and compiler behavior

- [x] **Immutable-by-default bindings and explicit mutability — PROMOTED** — declarations using `let` are immutable by default; `mut` and `let mut` declarations permit reassignment. Assignment to immutable bindings is rejected, and mutable declarations are migrated through the 2.4 fixtures/examples covered by the GCC and Clang regression suites. This does not claim Rust-style deep immutability or a general borrow checker.
- [x] **Integer bitwise and shift operators — PROMOTED for the C backend** — `&`, `|`, `^`, `~`, `<<`, and `>>` are lexed, parsed, type-checked, and emitted by the C backend with C-like precedence and integer-only operands: `int` operands must both be `int`, while fixed-width operands must have the same fixed-width type. Complement preserves its integer type. Shifts use checked counts (0–63) and arithmetic right shift for negative signed values. Invalid operand types produce E2155.
- [x] **2.4 syntax compatibility fixtures — PROMOTED for the syntax represented in the checked regression suite** — current function/type annotation, mutability, ownership-transfer, and operator fixtures are included in the compiler regression coverage. This is not a claim that every syntax idea or proposal in the repository is part of 2.4.

### Language type features
- [x] **Structs — PROMOTED for the tested C-backend subset** — declaration/type rules, positional construction, nested field reads/writes, parameters/returns, and direct/nested `owned_string` fields with recursive move/drop helpers are covered by positive and negative GCC/Clang tests. Owning structs are move-only, field reads borrow, and whole-struct reassignment/field move-out are rejected. Recursive by-value layouts, arrays of owning structs, named constructor arguments, defaults, methods, and generic structs remain outside 2.4.
- [x] **Enums and match — PROMOTED** — unit enums, exhaustive match arms, duplicate/missing-arm diagnostics, enum type mismatches, unknown variants, control-flow behavior, C output, and executable regression fixtures pass under GCC and Clang. Payload variants and explicit numeric discriminants are not implemented and are excluded from 2.4.
- [x] **Ownership (`owned_string`, owning structs, and local fixed arrays) — PROMOTED for the bounded C-backend subset** — explicit moves, use-after-move/copy rejection, path-sensitive branches, loops/matches, return/break/continue/void-return cleanup, direct and nested `owned_string` struct fields, fixed-size local `owned_string` arrays, borrowed field/element reads, and zero-live-allocation checks pass on the validated GCC/Clang suites. Global owners, whole-owning-struct replacement, field move-out, tuples/arrays of owning structs, and general `Array<T>` ownership remain excluded. Cleanup is C-backend-specific.
- [x] **Conservative lexical references (`&T` / `&mut T`) — PROMOTED for the documented local subset** — local bindings, parameters, synchronous call-site borrows, reborrowing, struct/tuple fields and indexed elements are covered. Shared borrows may read owned array elements; mutable borrows of owning array elements remain rejected until element-level drop glue exists. Shared/exclusive conflicts, moves while borrowed, mutable array operations, branch/loop scopes, break/continue/early-return cleanup, and rejected escape cases have regression coverage. Lifetimes remain conservative and lexical; this is not a complete borrow checker. Returned/stored/global/aggregate references, NLL, disjoint-field analysis, and FFI references remain excluded. Follow-up: [#138](https://github.com/Yassine-Jemi01/ylang/issues/138).
- [x] **Fixed-width integers and byte types — PROMOTED for the C backend** — C-backed `i8`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32`, `u64`, and `byte` have exact representations, checked initialization/assignment, explicit checked conversions between integer types, matching-type arithmetic/comparison rules, array/function/return support, runtime overflow traps, Full-range `u64` values are preserved; narrowing or negative-to-unsigned conversions trap rather than wrap. The new constructor boundary cases are part of `tests/run.sh` and must pass the final same-head gate.

### Runtime and standard library
- [x] **Binary I/O and dynamic buffers — PROMOTED** — allocation/growth, bounds, integer conversion, file read/write, streamed binary reads, endian helpers, stale/slice handling, and resource cleanup fixtures pass under GCC and Clang. Large-input and 9 MiB HTTP coverage is retained.
- [x] **HTTP client — PROMOTED** — loopback client, redirects, headers, status/error paths, binary streaming, and optional-libcurl feature gating are exercised by the Linux GCC/Clang suite. TLS policy and external-network verification remain platform/test-infrastructure claims, not ad hoc promotions.
- [x] **HTTP async tasks — PROMOTED** — pull-based HTTP task handles include status, await-once, cancellation/close, concurrent handles, 404/EOF/error behavior, and bounded 9 MiB coverage in the integration suite. This is task/stream HTTP support, not general language-level async/await.
- [x] **HTTP streaming — PROMOTED** — bounded pull reads, binary buffer reads, EOF/error distinction, cancellation, concurrent streams, 404/empty/large responses, and transport failure fixtures pass under GCC and Clang. The API remains blocking/pull-based.
- [x] **JSON builders — PROMOTED** — bounded parser/builders, nested object/array operations, escaping, invalid fragments, depth/output limits, and round-trip fixtures pass in both native compiler suites.
- [x] **GUI and Game2D — PROMOTED for SDL2 Linux smoke/headless lifecycle** — SDL2 C runtime and YLang examples build, generated-C flags are tested, and GUI/Game2D programs run with dummy SDL2 video drivers on Linux. Physical display, macOS/Windows, and device-specific lifecycle evidence remain platform follow-ups tracked in [#143](https://github.com/Yassine-Jemi01/ylang/issues/143).
- [x] **Voice/stream integration — PROMOTED for available mock/headless runtime** — SDL2_mixer builds and the Voice runtime test passes under the dummy audio driver; stream ownership, close/error paths, and missing-dependency behavior are covered locally. Real physical playback and codec-specific HTTP-stream bridges remain platform/device evidence tracked in [#143](https://github.com/Yassine-Jemi01/ylang/issues/143).

### Toolchain and developer experience
- [x] **Single C backend — retained as the only supported backend** — the compiler emits C17 and invokes GCC or Clang; alternate assembly backends are not part of the 2.4 toolchain.
- [x] **Native Windows UCRT64 support — PROMOTED within declared scope** — UCRT64 MinGW-w64 smoke coverage exists for the native compiler, imports, HTTP, TUI, GUI/Voice dependency setup, and debugger rejection. MSVC and full Windows platform parity remain excluded. The final candidate must pass its Windows workflow before release; follow-up: [#139](https://github.com/Yassine-Jemi01/ylang/issues/139).
- [x] **Nix Flake — PROMOTED for locked x86_64-linux CI** — the locked flake, compiler build/test suite, `nix run`, profile installation, development shell, and available optional-runtime checks are covered. The final candidate must pass a fresh same-head Nix workflow. Full NixOS hardware validation remains outside 2.4; follow-up: [#140](https://github.com/Yassine-Jemi01/ylang/issues/140).
- [x] **Debugger — PROMOTED for CLI wrapper only** — source-line directives, imported source locations, GDB/LLDB launch/fallback tests, executable exit behavior, and Windows unsupported-diagnostic coverage exist. This is not a Debug Adapter Protocol implementation and editor breakpoint/Variables UI remain future work.
- [x] **YSPM Linux package lifecycle — PROMOTED within CI scope** — YLang CI exercises package build/metadata/compiler integrity, isolated install/remove, repository dependency resolution, upgrade, and autoremove. The current integration candidate tests against hardened YSPM draft PR #11 head `cc2b6d6aa61b37269d040ef6be0a4c7f80a09926`. YSPM release migration/rollback work remains a separate YSPM change, not a YLang 2.4 language/API promise; signature enforcement remains outside 2.4. Follow-up: [#141](https://github.com/Yassine-Jemi01/ylang/issues/141).
- [x] **VS Code, Neovim, and Tree-sitter integrations — PROMOTED within tested surfaces** — VS Code parser/syntax/metadata tests, Neovim diagnostics/syntax tests, and the pinned Tree-sitter 0.27.2 isolated corpus are reported passing in the implementation record. This does not promote Zed runtime packaging.
- [x] **Zed runtime integration — DEFERRED FROM 2.4** — the lightweight current-file scanner and focused Python tests cover legacy/2.4 declarations, typed constants, mutability, completion, fixed-width types, structs, enums, zero-based positions, and document symbols. The unit tests are wired into CI; extension packaging, installation, server startup, and interactive editor behavior are not claimed without a real Zed runtime. Follow-up: [#142](https://github.com/Yassine-Jemi01/ylang/issues/142).

### Remaining implementation work and explicit deferrals

- [x] **C-like `switch` statement — PROMOTED for the documented integer and unit-enum subset** — parser, semantic diagnostics, constant labels, duplicate/default rejection, exactly-once selector evaluation, no fallthrough, nested break/continue, return-flow, ownership cleanup, fixed-width range checks, and negative cases are covered in `tests/run.sh`. The current edge-case review also rejects unreachable returns after `break`; final same-head CI is required after that regression fix.

- [x] **C ABI FFI v1 imports — PARTIAL / import-only C-backend subset** — extern C declarations, ABI validation, generated C prototypes/direct calls, and safe argument-vector `--link-dir` / `--link-lib` linking are implemented. Both the C static-library fixture and Rust cdylib fixture are in `tests/run.sh`; the Rust fixture returns 42 under Linux GCC and Clang. C exports, generated headers, aggregates, callbacks, variadics, and project-level linker metadata remain excluded; the exact release candidate must rerun these fixtures. Follow-up: [#144](https://github.com/Yassine-Jemi01/ylang/issues/144).
- [x] **Typed raw pointers — PROMOTED for the tested C-backend subset** — `*T` / `*mut T` are supported for scalar and fixed-width values, enums, non-owning structs and tuples, string views, handle types, and nested raw pointers. `ptr.address_of`, `ptr.address_of_mut`, `ptr.deref`, `ptr.write`, and `ptr.offset` preserve pointee types; mutable pointers may be viewed as immutable only for the same pointee type. Address creation is limited to named places and struct/tuple fields; dereference/write/offset require `unsafe`. Contextual `null` and runtime null-operation traps are covered. Pointers to `owned_string`, owning aggregates, and dynamic arrays are rejected. This remains an unsafe facility with no automatic lifetime, provenance, alignment, aliasing, or bounds analysis. Further pointer safety/design work remains tracked in [#145](https://github.com/Yassine-Jemi01/ylang/issues/145).
- [x] **Generics, traits, and `impl` — DEFERRED FROM FROZEN 2.4 SCOPE** — generic functions/types, trait constraints, operator traits, and `Index`/`IndexMut` are not 2.4 release commitments. Keep the current compiler diagnostics honest and schedule the broader design for a later milestone. Follow-up: [#146](https://github.com/Yassine-Jemi01/ylang/issues/146).
- [x] **Option/Result and `?` — DEFERRED FROM 2.4** — these are not required by the current approved 2.4 scope; the language specification must continue to reject them until a separate design is approved.
- [x] **Tuples — PROMOTED for the bounded C-backend value subset** — 2–64 element tuple types/literals, nested tuples, numeric member access, mutable element assignment through mutable bindings, function parameters/returns, fixed-size array storage, structural equality, and left-to-right single evaluation are covered by positive, negative, boundary, and evaluation-order fixtures. Tuples containing owned/borrowed aggregate values are rejected before code generation; destructuring and aggregate drop glue are not included. GCC/Clang fixtures are wired into `tests/run.sh`; the exact release candidate must rerun them.
- [x] **Owned dynamic arrays — PROMOTED for the bounded C-backend `Array<int>` subset** — explicit move transfers, `array.new/push/get/set/resize/length/free`, bounds/capacity checks, zero-initialized growth, and tested local cleanup are covered by the GCC/Clang and sanitizer suites. Generic `Array<T>`, slices, nested arrays, indexing syntax, globals, aggregate fields, and general owning-container support remain excluded from 2.4. Follow-up: [#147](https://github.com/Yassine-Jemi01/ylang/issues/147).
- [x] **General async runtime, concurrency, and TCP/UDP/DNS — DEFERRED FROM 2.4** — current asynchronous handles are specific to HTTP tasks; they do not provide general `async` functions, a Future/executor model, threads/channels, or socket APIs. Follow-up: [#148](https://github.com/Yassine-Jemi01/ylang/issues/148).

## Release exit criteria

The checks below apply to one exact release-candidate commit. Passing an earlier SHA is evidence for that SHA only; it does not automatically validate later source or documentation commits.

- [x] Every inventory item is explicitly marked Promoted, Partial, or Deferred from 2.4.
- [x] Stable VERSION remains 2.3.0; this PR does not modify stable package metadata or publish a release.
- [x] Bounded tuple positive, negative, nested, mutation, array-storage, and evaluation-order fixtures pass on the current PR head.
- [x] C and Rust extern-C import fixtures pass under Linux GCC and Clang; the Rust fixture returns 42.
- [ ] Linux GCC and Clang full regression suites pass on the exact final release-candidate SHA.
- [ ] CircleCI build-and-test and sanitizer jobs pass on the exact final release-candidate SHA.
- [ ] macOS Clang and supported SDL2/Voice checks pass on the exact final release-candidate SHA.
- [ ] Windows UCRT64, YSPM package lifecycle, editor diagnostics, Zed Tree-sitter, homepage, and online-book/website integrity jobs pass on the exact final release-candidate SHA.
- [ ] Nix Flake build/test/package/profile/development-shell workflow passes on the exact final release-candidate SHA.
- [ ] The canonical roadmap/changelog and generated book copies pass website integrity and Nix/book checks on the exact final release-candidate SHA.
- [ ] C-like `switch` passes integer/enum selector, constant-label, duplicate/default, no-fallthrough, evaluation-order, nested break/continue, owned-resource cleanup, Tree-sitter, GCC/Clang, and sanitizer tests on the exact final release-candidate SHA.
- [ ] The documented typed `*T` / `*mut T` subset passes positive/negative semantic fixtures for scalar, enum, struct, tuple, nested-pointer, and field places; generated-C/runtime checks; null traps; ownership rejection; GCC/Clang; and sanitizer coverage on the exact final release-candidate SHA.
- [x] Generic functions/types, `impl`, trait constraints, operator traits, and `Index`/`IndexMut` are explicitly deferred from the frozen 2.4 scope; they are not release gates.
- [ ] PR review is complete; no independent review is recorded yet. Keep this PR Draft and do not merge or publish until a separate release authorization.
- [ ] Latest-main integration and the release-checklist/book updates pass review and same-head CI. Current integration tracking: [draft PR #154](https://github.com/Yassine-Jemi01/ylang/pull/154), targeting `main`. The older [PR #149](https://github.com/Yassine-Jemi01/ylang/pull/149) is superseded and marked do-not-merge. See [RELEASE-CHECKLIST-2.4.0.md](RELEASE-CHECKLIST-2.4.0.md).

## Current verification snapshot

Previous candidate evidence only; none of these results completes the release gate for a later commit.

The previous integration candidate was `f66f5267e9177cf2756a5cc71ebe813ad34ab5a5` (PR #154). The current documentation/roadmap update creates a newer candidate and requires fresh same-head CI.

- GitHub Actions CI run [50145897101](https://github.com/Yassine-Jemi01/ylang/actions/runs/50145897101): website integrity, Zed Tree-sitter, editor diagnostics, and YLang package build/inspection/install/remove/dependency-upgrade lifecycle jobs succeeded. Linux GCC/Clang, Windows, FreeBSD, and macOS jobs were still running or queued when this snapshot was taken.
- GitHub Actions Nix Flake run [50145897127](https://github.com/Yassine-Jemi01/ylang/actions/runs/50145897127): still running its optional-runtime build checks.
- CircleCI `build-and-test` succeeded on the previous candidate; `sanitizer-tests` was still pending.
- YSPM draft PR #11 head `cc2b6d6aa61b37269d040ef6be0a4c7f80a09926` passed Go 1.23, Go 1.25, and Staticcheck. YSPM now includes local-repository release-upgrade success/rollback tests. The YLang package CI above used that exact YSPM head.
- Stable `VERSION` remains `2.3.0`; no `v2.4.0` tag or GitHub release exists yet.
- PR #154 is a Draft targeting `main` and is mergeable. PR #149 is superseded. The candidate already contains generalized typed raw-pointer implementation and regression coverage; PR #152 is a stale, separate draft and must not be merged into this candidate.

## Tracking

This is a strict release checklist. Do not convert an unchecked item to checked until its result is visible for the exact current PR head. Physical multimedia/device verification, MSVC/full Windows parity, full NixOS hardware validation, Zed runtime packaging, and the broader deferred language proposals remain outside the 2.4 release claim.
