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
- [ ] **Lexical references and borrowing (`&T` / `&mut T`) — CANDIDATE 2.4 ADDITION, NOT YET PROMOTED** — the compiler implements local reference bindings, direct synchronous call-site borrows, shared/exclusive conflict checks, owner access/move restrictions, conservative lexical scopes, independent `match`-arm scopes, and local reborrowing from `&mut T` to shared or exclusive child references. Parent mutable references are suspended until child reborrows end. It still rejects returned/escaping references, global or aggregate reference storage, temporary-place borrows, reference rebinding, nested reference aggregates, and non-lexical last-use analysis. Field/index borrows lock the whole root owner. This candidate originated in the 2.5 ownership work; it must pass same-head GCC/Clang tests, branch/loop/early-exit tests, ASan/UBSan, and supported-platform checks before promotion. Full path-sensitive lifetime analysis, partial-field moves, and drop glue for tuples and general containers remain out of scope. Follow-up: [#138](https://github.com/Yassine-Jemi01/ylang/issues/138).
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
- [x] **Native Windows UCRT64 smoke — PROMOTED within declared scope** — CI rerun 49537587813 passes the UCRT64 native compiler, imports, HTTP, TUI, GUI/Voice dependency setup, and debugger rejection smoke. MSVC and full Windows platform parity remain excluded; follow-up: [#139](https://github.com/Yassine-Jemi01/ylang/issues/139).
- [x] **Nix Flake — PROMOTED for locked x86_64-linux CI** — Nix rerun 49537587907 passes the locked flake, compiler build/test suite, `nix run`, profile installation, development shell, and optional-runtime checks available in CI. Full NixOS hardware validation remains outside 2.4; follow-up: [#140](https://github.com/Yassine-Jemi01/ylang/issues/140).
- [x] **Debugger — PROMOTED for CLI wrapper only** — source-line directives, imported source locations, GDB/LLDB launch/fallback tests, executable exit behavior, and Windows unsupported-diagnostic coverage exist. This is not a Debug Adapter Protocol implementation and editor breakpoint/Variables UI remain future work.
- [x] **YSPM Linux package lifecycle — PROMOTED within CI scope** — CI rerun 49537587813 passes package build/metadata/compiler integrity, isolated install/remove, repository dependency resolution, upgrade, and autoremove. Signature enforcement, release migration, background transactions, and rollback remain outside 2.4; follow-up: [#141](https://github.com/Yassine-Jemi01/ylang/issues/141).
- [x] **VS Code, Neovim, and Tree-sitter integrations — PROMOTED within tested surfaces** — VS Code parser/syntax/metadata tests, Neovim diagnostics/syntax tests, and the pinned Tree-sitter 0.27.2 isolated corpus are reported passing in the implementation record. This does not promote Zed runtime packaging.
- [x] **Zed runtime integration — DEFERRED FROM 2.4** — the lightweight current-file scanner and focused Python tests cover legacy/2.4 declarations, typed constants, mutability, completion, fixed-width types, structs, enums, zero-based positions, and document symbols. The unit tests are wired into CI; extension packaging, installation, server startup, and interactive editor behavior are not claimed without a real Zed runtime. Follow-up: [#142](https://github.com/Yassine-Jemi01/ylang/issues/142).

### Remaining implementation work and explicit deferrals

- [ ] **C-like `switch` statement — implementation in progress** — integer and unit-enum selectors, compile-time case values, exactly-once evaluation, no implicit fallthrough, and nearest-control-flow `break`/`continue` behavior have been added to the compiler path; keep this item unchecked until same-head GCC, Clang, sanitizer, Tree-sitter, and negative semantic tests pass.

- [x] **C ABI FFI v1 imports — PARTIAL / import-only C-backend subset** — extern C declarations, ABI validation, generated C prototypes/direct calls, and safe argument-vector --link-dir/--link-lib linking are implemented. Both the C static-library fixture and Rust cdylib fixture are in tests/run.sh; the Rust fixture returns 42 under Linux GCC and Clang on current head 452df6bb8b3812aa08fbf057747743d4f3496471. C exports, generated headers, aggregates, callbacks, variadics, and project-level linker metadata remain excluded; follow-up: [#144](https://github.com/Yassine-Jemi01/ylang/issues/144).
- [ ] **General raw pointers — ACTIVE 2.4 implementation gap** — the current compiler supports only `*int` / `*mut int`; the 2.4 target is interned `*T` / `*mut T` for supported copyable scalar, enum, struct, tuple, and nested-pointer pointees. Address creation remains limited to named variables initially; dereference, write, and offset require `unsafe`; contextual `null` and runtime null traps must remain. Pointer writes must not copy owned storage or bypass binding mutability. No borrow-checker, lifetime, provenance, alignment, or bounds-safety guarantee is claimed. The FFI boundary continues to reject raw-pointer values until a separate ABI design is approved. Follow-up: [#145](https://github.com/Yassine-Jemi01/ylang/issues/145).
- [ ] **Generics, traits, and impl — ACTIVE 2.4 implementation gap** — implement generic functions, structs, and enums with multiple type parameters; compile-time constraints and trait-implementation validation; inherent `impl Type` methods; `impl Trait for Type`; static dispatch; and controlled `Add`, `Sub`, `Mul`, `Div`, `Mod`, `Eq`, `Ord`, `Index`, and `IndexMut` traits. Preserve ownership and bounds checks, and do not introduce vtables or implicit heap allocation. Follow-up: [#146](https://github.com/Yassine-Jemi01/ylang/issues/146).
- [x] **Option/Result and `?` — DEFERRED FROM 2.4** — these are not required by the current approved 2.4 scope; the language specification must continue to reject them until a separate design is approved.
- [x] **Tuples — PROMOTED for the bounded C-backend value subset** — 2–64 element tuple types/literals, nested tuples, numeric member access, mutable element assignment through mutable bindings, function parameters/returns, fixed-size array storage, structural equality, and left-to-right single evaluation are covered by positive, negative, boundary, and evaluation-order fixtures. Tuples containing owned/borrowed aggregate values are rejected before code generation; destructuring and aggregate drop glue are not included. GCC/Clang and same-head CI passed on 452df6bb8b3812aa08fbf057747743d4f3496471.
- [ ] **Owned dynamic arrays and slices — PARTIAL C-backend Array<int> subset** — array.new/push/get/set/resize/length/free, move-only ownership, explicit transfers, bounds/capacity checks, zero-initialized growth, unsupported-element rejection, and immutable-mutation rejection have focused regression fixtures. The previous GCC/Clang CI and sanitizer runs passed on 452df6bb8b3812aa08fbf057747743d4f3496471. New regression fixtures now exercise nested-scope exit and early-return cleanup, and memory statistics report live array handles before shutdown; same-head CI is pending on the current 2.4 development head. This narrow vertical slice is not promoted as general collection support: loop-exit stress, allocation-failure injection, Array<T>, slices, indexing syntax, nested arrays, globals, and aggregate fields remain incomplete. Follow-up: [#147](https://github.com/Yassine-Jemi01/ylang/issues/147).
- [x] **General async runtime, concurrency, and TCP/UDP/DNS — DEFERRED FROM 2.4** — current asynchronous handles are specific to HTTP tasks; they do not provide general `async` functions, a Future/executor model, threads/channels, or socket APIs. Follow-up: [#148](https://github.com/Yassine-Jemi01/ylang/issues/148).

## Release exit criteria

The checks below apply to one exact release-candidate commit. Passing an earlier SHA is evidence for that SHA only; it does not automatically validate later source or documentation commits.

- [x] Every inventory item is explicitly marked Promoted, Partial, or Deferred from 2.4.
- [x] Stable VERSION remains 2.3.0; this PR does not modify stable package metadata or publish a release.
- [x] Bounded tuple positive, negative, nested, mutation, array-storage, and evaluation-order fixtures pass on the current PR head.
- [x] C and Rust extern-C import fixtures pass under Linux GCC and Clang; the Rust fixture returns 42.
- [x] Linux GCC and Clang full regression suites pass on current head 452df6bb8b3812aa08fbf057747743d4f3496471.
- [x] CircleCI GCC build/test and GCC ASan/UBSan jobs pass on the same current head.
- [x] macOS Clang/SDL2_mixer discovery and Voice build pass on the same current head.
- [x] Windows UCRT64, YSPM package lifecycle, editor diagnostics, Zed Tree-sitter, homepage, and online-book/website integrity jobs pass on the same current head.
- [x] Nix Flake build/test/package/profile/development-shell workflow passes on the same current head.
- [x] The canonical roadmap/changelog and generated book copies in the documentation refresh passed post-refresh CI on `1a26dbc8abd947b032a02fd4e171cf7514253df2` (GitHub Actions run `49806173097`; Nix run `49806173239`).
- [ ] C-like `switch` passes integer/enum selector, constant-label, duplicate/default, no-fallthrough, evaluation-order, nested break/continue, owned-resource cleanup, Tree-sitter, GCC/Clang, and sanitizer tests on the exact final head.
- [ ] General `*T` / `*mut T` pointers pass positive/negative semantic fixtures, generated-C inspection, GCC/Clang execution, null traps, and ASan/UBSan.
- [ ] Generic functions/types, `impl`, trait constraints, operator traits, and `Index`/`IndexMut` pass compile-time diagnostics and monomorphized C-backend tests.
- [ ] PR review is complete; no independent review is recorded yet. Keep this PR Draft and do not merge or publish until a separate release authorization.
- [ ] Latest-main integration and the new release-checklist/book-navigation commit pass review and same-head CI. Integration tracking: [PR #149](https://github.com/Yassine-Jemi01/ylang/pull/149); it is Draft and currently has merge conflicts. See [RELEASE-CHECKLIST-2.4.0.md](RELEASE-CHECKLIST-2.4.0.md).

## Current verification snapshot

Current source/test head before this documentation-only synchronization: 452df6bb8b3812aa08fbf057747743d4f3496471.

- GitHub Actions CI run 49794555237: all 9 jobs passed, including Linux GCC, Linux Clang, macOS Clang, Windows UCRT64, YSPM packaging, editor diagnostics, Zed Tree-sitter, homepage assets, and online-book/website integrity.
- Nix Flake run 49794555222: x86_64-linux build/test job passed.
- CircleCI: both build-and-test and sanitizer-tests statuses passed on the same SHA.
- Tuple and Array<int> tests: both fixture groups are wired into tests/run.sh; their GCC/Clang regression execution is included in the successful CI jobs. The Array<int> feature remains partial by design despite these checks passing.
- FFI: C static-library and Rust cdylib imports are covered by the Linux GCC/Clang suite; this does not promote C exports, generated headers, aggregate ABI, callbacks, or variadics.
- NASM removal: no NASM/assembly backend paths remain in the PR-head Git tree. The Makefile has no NASM build/test targets or dependency, and the project uses the C17 backend with GCC/Clang only.
- Stable version: VERSION is still 2.3.0.

The successful runs above validate the exact source/test SHA `452df6bb8b3812aa08fbf057747743d4f3496471` and the documentation synchronization SHA `1a26dbc8abd947b032a02fd4e171cf7514253df2`. Subsequent release-checklist and navigation commits create a newer candidate and require fresh same-head CI before the release gate can be considered complete.
## Tracking

This is a strict release checklist. Do not convert an unchecked item to checked until its result is visible for the exact current PR head. Physical multimedia/device verification, MSVC/full Windows parity, full NixOS hardware validation, Zed runtime packaging, and the broader deferred language proposals remain outside the 2.4 release claim.
