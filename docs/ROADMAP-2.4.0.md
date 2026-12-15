# YLang 2.4 experimental-feature completion gate

YLang 2.4 is not ready for a stable release while repository features are still described as experimental, partial, unsupported on promised targets, or dependent on unverified backend behavior.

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
- [x] **Integer bitwise and shift operators — PROMOTED for the C backend** — `&`, `|`, `^`, `~`, `<<`, and `>>` are lexed, parsed, type-checked, and emitted by the C backend with C-like precedence and integer-only operands: `int` operands must both be `int`, while fixed-width operands must have the same fixed-width type. Complement preserves its integer type. Shifts use checked counts (0–63) and arithmetic right shift for negative signed values. Invalid operand types produce E2155. NASM parity is not claimed; unsupported operations remain outside its advertised subset.
- [x] **2.4 syntax compatibility fixtures — PROMOTED for the syntax represented in the checked regression suite** — current function/type annotation, mutability, ownership-transfer, and operator fixtures are included in the compiler regression coverage. This is not a claim that every syntax idea or proposal in the repository is part of 2.4.

### Language type features
- [x] **Structs — PROMOTED** — declaration/type rules, positional construction, nested field reads/writes, parameters/returns, initialization, and negative field/type/arity diagnostics are covered by the GCC and Clang regression suites. Recursive by-value layouts remain rejected; named constructor arguments, defaults, methods, and recursive layouts are not part of the 2.4 surface.
- [x] **Enums and match — PROMOTED** — unit enums, exhaustive match arms, duplicate/missing-arm diagnostics, enum type mismatches, unknown variants, control-flow behavior, C output, and executable regression fixtures pass under GCC and Clang. Payload variants and explicit numeric discriminants are not implemented and are excluded from 2.4.
- [x] **Ownership (owned_string) — PROMOTED** — move-only bindings, branches, loops, matches, returns, imports, exactly-once cleanup, use-after-move, copy rejection, and memory-stats sanity checks pass in the GCC and Clang suites. Cleanup remains C-backend-specific.
- [x] **Borrowing (borrowed_string) — DEFERRED FROM 2.4** — parameter-only immutable views, transfer restrictions, and compile-fail tests exist; general `&T` / `&mut T`, returned borrows, alias analysis, and a lifetime checker are excluded from the 2.4 release surface. The documentation explicitly avoids claiming a general borrow checker. Follow-up: [#138](https://github.com/Yassine-Jemi01/ylang/issues/138).
- [x] **Fixed-width integers and byte types — PROMOTED for the C backend** — C-backed `i8`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32`, `u64`, and `byte` have exact representations, checked initialization/assignment, explicit checked conversions between integer types, matching-type arithmetic/comparison rules, array/function/return support, runtime overflow traps, and NASM rejection diagnostics. Full-range `u64` values are preserved; narrowing or negative-to-unsigned conversions trap rather than wrap. The new constructor boundary cases are part of `tests/run.sh` and must pass the final same-head gate.

### Runtime and standard library
- [x] **Binary I/O and dynamic buffers — PROMOTED** — allocation/growth, bounds, integer conversion, file read/write, streamed binary reads, endian helpers, stale/slice handling, and resource cleanup fixtures pass under GCC and Clang. Large-input and 9 MiB HTTP coverage is retained.
- [x] **HTTP client — PROMOTED** — loopback client, redirects, headers, status/error paths, binary streaming, and optional-libcurl feature gating are exercised by the Linux GCC/Clang suite. TLS policy and external-network verification remain platform/test-infrastructure claims, not ad hoc promotions.
- [x] **HTTP async tasks — PROMOTED** — pull-based HTTP task handles include status, await-once, cancellation/close, concurrent handles, 404/EOF/error behavior, and bounded 9 MiB coverage in the integration suite. This is task/stream HTTP support, not general language-level async/await.
- [x] **HTTP streaming — PROMOTED** — bounded pull reads, binary buffer reads, EOF/error distinction, cancellation, concurrent streams, 404/empty/large responses, and transport failure fixtures pass under GCC and Clang. The API remains blocking/pull-based.
- [x] **JSON builders — PROMOTED** — bounded parser/builders, nested object/array operations, escaping, invalid fragments, depth/output limits, and round-trip fixtures pass in both native compiler suites.
- [x] **GUI and Game2D — PROMOTED for SDL2 Linux smoke/headless lifecycle** — SDL2 C runtime and YLang examples build, generated-C flags are tested, and GUI/Game2D programs run with dummy SDL2 video drivers on Linux. Physical display, macOS/Windows, and device-specific lifecycle evidence remain platform follow-ups tracked in [#143](https://github.com/Yassine-Jemi01/ylang/issues/143).
- [x] **Voice/stream integration — PROMOTED for available mock/headless runtime** — SDL2_mixer builds and the Voice runtime test passes under the dummy audio driver; stream ownership, close/error paths, and missing-dependency behavior are covered locally. Real physical playback and codec-specific HTTP-stream bridges remain platform/device evidence tracked in [#143](https://github.com/Yassine-Jemi01/ylang/issues/143).

### Toolchain and developer experience
- [x] **NASM backend — PROMOTED within documented subset** — Linux x86-64 scalar/branch/loop/function/print subset, generated assembly markers, executable smoke, unsupported float/GUI/struct rejection, and atomic build/link paths are tested. The backend is not full C-language parity and must remain explicitly subset-only.
- [x] **Native Windows UCRT64 smoke — PROMOTED within declared scope** — CI rerun 49537587813 passes the UCRT64 native compiler, imports, HTTP, TUI, GUI/Voice dependency setup, and debugger rejection smoke. MSVC and full Windows platform parity remain excluded; follow-up: [#139](https://github.com/Yassine-Jemi01/ylang/issues/139).
- [x] **Nix Flake — PROMOTED for locked x86_64-linux CI** — Nix rerun 49537587907 passes the locked flake, compiler build/test suite, `nix run`, profile installation, development shell, and optional-runtime checks available in CI. Full NixOS hardware validation remains outside 2.4; follow-up: [#140](https://github.com/Yassine-Jemi01/ylang/issues/140).
- [x] **Debugger — PROMOTED for CLI wrapper only** — source-line directives, imported source locations, GDB/LLDB launch/fallback tests, executable exit behavior, and Windows unsupported-diagnostic coverage exist. This is not a Debug Adapter Protocol implementation and editor breakpoint/Variables UI remain future work.
- [x] **YSPM Linux package lifecycle — PROMOTED within CI scope** — CI rerun 49537587813 passes package build/metadata/compiler integrity, isolated install/remove, repository dependency resolution, upgrade, and autoremove. Signature enforcement, release migration, background transactions, and rollback remain outside 2.4; follow-up: [#141](https://github.com/Yassine-Jemi01/ylang/issues/141).
- [x] **VS Code, Neovim, and Tree-sitter integrations — PROMOTED within tested surfaces** — VS Code parser/syntax/metadata tests, Neovim diagnostics/syntax tests, and the pinned Tree-sitter 0.27.2 isolated corpus are reported passing in the implementation record. This does not promote Zed runtime packaging.
- [x] **Zed runtime integration — DEFERRED FROM 2.4** — the lightweight current-file scanner and focused Python tests cover legacy/2.4 declarations, typed constants, mutability, completion, fixed-width types, structs, enums, zero-based positions, and document symbols. The unit tests are wired into CI; extension packaging, installation, server startup, and interactive editor behavior are not claimed without a real Zed runtime. Follow-up: [#142](https://github.com/Yassine-Jemi01/ylang/issues/142).

### Broader design proposals — explicitly deferred from 2.4

- [x] **C ABI FFI v1 imports — PARTIAL / not stable in 2.4** — implemented `extern "C"` parsing, ABI type validation, C prototypes/direct calls, NASM rejection, safe `--link-dir/--link-lib` argument-vector linking, and a C static-library fixture. Added a minimal Rust `cdylib` fixture and Linux CI invocation; this new Rust proof is pending execution on the current PR head and is not yet counted as passing. Keep FFI partial until both integrations pass on the same head. C export, headers, struct/callback/variadic support, and project linker configuration remain deferred; follow-up: [#144](https://github.com/Yassine-Jemi01/ylang/issues/144).
- [x] **Raw pointers and unsafe operations — PARTIAL C-BACKEND SUBSET** — `*int`/`*mut int` address-of, dereference, writes, and offsets are limited to named `int` variables. Dereference, write, and offset require `unsafe`; an offset outside `unsafe` is rejected with `E2170`. Pointers are non-owning, with no null, provenance, alignment, bounds, aliasing, or lifetime analysis; a pointer offset must stay within one object or one-past it. The NASM backend and FFI boundary reject raw-pointer values. This is not a borrow checker; follow-ups: [#145](https://github.com/Yassine-Jemi01/ylang/issues/145) and [#138](https://github.com/Yassine-Jemi01/ylang/issues/138).
- [x] **Generics, traits, Option/Result, and `?` — DEFERRED FROM 2.4** — these remain design targets in the decision log; the language specification excludes generic types and these constructs. Follow-up: [#146](https://github.com/Yassine-Jemi01/ylang/issues/146).
- [ ] **Tuples — IN PROGRESS (not yet promoted)** — tuple type annotations, tuple literals, numeric member access (including nested tuples), mutable element assignment, function parameters, and structural equality have an initial implementation. The new `tuple-core` positive and negative regression fixtures are wired into `tests/run.sh`; they must pass on the same PR head under GCC and Clang before promotion. Owned/borrowed aggregate elements remain rejected until aggregate ownership and drop glue are implemented.
- [ ] **Owned dynamic arrays and slices — PARTIAL C-backend subset** — the current branch implements an initial move-only `Array<int>` with `array.new/push/get/set/resize/length/free`, bounds checks, zero-initialized growth, local/parameter cleanup, and explicit `move(name)` transfers. The C backend is the only supported backend; NASM rejects the type. Same-head GCC/Clang/sanitizer acceptance is still pending. Generic `Array<T>`, non-int elements, `values[index]` syntax, dynamic slices, nested dynamic arrays, globals, and aggregate fields remain unsupported. Follow-up: [#147](https://github.com/Yassine-Jemi01/ylang/issues/147).
- [x] **General async runtime, concurrency, and TCP/UDP/DNS — DEFERRED FROM 2.4** — current asynchronous handles are specific to HTTP tasks; they do not provide general `async` functions, a Future/executor model, threads/channels, or socket APIs. Follow-up: [#148](https://github.com/Yassine-Jemi01/ylang/issues/148).

## Release exit criteria

The checks below apply to one exact release-candidate commit. Passing an earlier SHA is evidence for that SHA only; it does not automatically validate later source or documentation commits.

- [x] Every inventory item is explicitly marked Promoted, Partial, or Deferred from 2.4.
- [x] Stable 2.3.0 version metadata and release artifacts are not changed by this PR.
- [x] C and Rust extern-C import fixtures both execute successfully; Rust fixture output is 42 under Linux GCC and Clang.
- [x] Linux GCC and Clang compiler regression suites and ASan/UBSan pass on SHA `153ceb514b3239ef709543cd18f97c75c5d0c37c`.
- [ ] macOS Clang/SDL2_mixer discovery and Voice build pass on the final release-candidate SHA.
- [x] Nix Flake package, test, profile, and development-shell checks pass on SHA `153ceb514b3239ef709543cd18f97c75c5d0c37c`.
- [x] Windows UCRT64, YSPM, editor, Tree-sitter, homepage, and online-book checks pass on SHA `153ceb514b3239ef709543cd18f97c75c5d0c37c`.
- [ ] Canonical docs, generated mdBook, website claims, package metadata, and examples match the final documentation/code SHA after this verification-snapshot update.
- [ ] The PR review is complete and all mandatory checks are green before the PR is marked ready or merged.

## Current verification snapshot

Latest fully completed CI evidence before this documentation refresh: commit `153ceb514b3239ef709543cd18f97c75c5d0c37c`.

- **Linux GCC:** complete job passed, including compiler build, generated runtime template, GUI/TUI/Voice builds, regression tests, YLanglings, Rust FFI fixture, pointer safety diagnostics, fixed-width conversion boundary tests, and ASan/UBSan.
- **Linux Clang:** complete job passed, including compiler build, GUI/TUI/Voice builds, regression tests, Rust FFI fixture, pointer safety diagnostics, fixed-width conversion boundary tests, fuzz smoke, and ASan/UBSan.
- **Nix Flake:** complete job passed, including package build, compiler/test suite, packaged CLI, installed profile entry point, and optional runtime builds in the development shell. `rustc` is supplied as a build-time tool for the Rust ABI fixture.
- **Windows native UCRT64:** native smoke job passed, including 2.4 syntax/fixed-width operators, multi-file import, HTTP/task/redirect safety, TUI, and debugger rejection.
- **Also passed:** YSPM package lifecycle, homepage build/assets, online book and website integrity, editor diagnostics, and Zed Tree-sitter.
- **macOS:** Clang job `152620613844` in CI run `49566621223` was still queued when inspected. No macOS success is claimed. In particular, Homebrew SDL2_mixer discovery/Voice must still pass on macOS before the release gate is clear.
- The test logs on this SHA show the new `ptr.offset`-outside-`unsafe` rejection (`E2170`), Rust FFI output `42`, `u64 → u32` overflow trap, and `u64 → byte` overflow trap under both GCC and Clang.

This snapshot records evidence for the exact SHA above. The mandatory release checks remain open until macOS completes and all checks are re-run against the final documentation/code head.

## Tracking

This is a strict release checklist. Do not convert an unchecked item to checked until its result is visible for the exact current PR head. Physical multimedia/device verification, MSVC/full Windows parity, full NixOS hardware validation, Zed runtime packaging, and the broader deferred language proposals remain outside the 2.4 release claim.
