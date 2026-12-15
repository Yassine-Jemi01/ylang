# YLang 2.4 experimental-feature completion gate

YLang 2.4 is not ready for a stable release while repository features are still described as experimental, partial, unsupported on promised targets, or dependent on unverified backend behavior.

Each area must end in one of two states: **Promoted** (implementation, semantics, tests, documentation, packaging, and supported-platform behavior are complete and reviewed) or **Removed/deferred** (removed from the 2.4 release surface, claims corrected, and scheduled for a later release). Deleting the word experimental is not completion.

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
- [ ] **Borrowing (borrowed_string) — DEFERRED** — parameter-only immutable views, transfer restrictions, and compile-fail tests exist, but general `&T` / `&mut T`, returned borrows, alias analysis, and a lifetime checker are explicitly excluded from 2.4. Documentation must describe this as a narrow parameter view, not a borrow checker.
- [x] **Fixed-width integers and byte types — PROMOTED** — C-backed `i8`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32`, `u64`, and the `byte` alias have exact representations, checked initialization/assignment/construction, matching-type arithmetic/comparison rules, array/function/return support, runtime overflow traps, and NASM rejection diagnostics covered by GCC/Clang regression fixtures.

### Runtime and standard library
- [x] **Binary I/O and dynamic buffers — PROMOTED** — allocation/growth, bounds, integer conversion, file read/write, streamed binary reads, endian helpers, stale/slice handling, and resource cleanup fixtures pass under GCC and Clang. Large-input and 9 MiB HTTP coverage is retained.
- [x] **HTTP client — PROMOTED** — loopback client, redirects, headers, status/error paths, binary streaming, and optional-libcurl feature gating are exercised by the Linux GCC/Clang suite. TLS policy and external-network verification remain platform/test-infrastructure claims, not ad hoc promotions.
- [x] **HTTP async tasks — PROMOTED** — pull-based HTTP task handles include status, await-once, cancellation/close, concurrent handles, 404/EOF/error behavior, and bounded 9 MiB coverage in the integration suite. This is task/stream HTTP support, not general language-level async/await.
- [x] **HTTP streaming — PROMOTED** — bounded pull reads, binary buffer reads, EOF/error distinction, cancellation, concurrent streams, 404/empty/large responses, and transport failure fixtures pass under GCC and Clang. The API remains blocking/pull-based.
- [x] **JSON builders — PROMOTED** — bounded parser/builders, nested object/array operations, escaping, invalid fragments, depth/output limits, and round-trip fixtures pass in both native compiler suites.
- [x] **GUI and Game2D — PROMOTED for SDL2 Linux smoke/headless lifecycle** — SDL2 C runtime and YLang examples build, generated-C flags are tested, and GUI/Game2D programs run with dummy SDL2 video drivers on Linux. Physical display, macOS/Windows, and device-specific lifecycle evidence remain platform follow-ups.
- [x] **Voice/stream integration — PROMOTED for available mock/headless runtime** — SDL2_mixer builds and the Voice runtime test passes under the dummy audio driver; stream ownership, close/error paths, and missing-dependency behavior are covered locally. Real physical playback and codec-specific HTTP-stream bridges remain platform/device evidence, not pretend coverage.

### Toolchain and developer experience
- [x] **NASM backend — PROMOTED within documented subset** — Linux x86-64 scalar/branch/loop/function/print subset, generated assembly markers, executable smoke, unsupported float/GUI/struct rejection, and atomic build/link paths are tested. The backend is not full C-language parity and must remain explicitly subset-only.
- [ ] **Native Windows — DEFERRED** — UCRT64 dependencies and a native smoke job exist in CI, but this Linux session could not execute Windows binaries or validate installation, HTTP, GUI, Voice, and TUI behavior natively. It is not a stable platform claim and MSVC support is excluded.
- [ ] **Nix Flake — DEFERRED** — a locked `x86_64-linux` flake exists, but actual Nix/NixOS package, development shell, install/run, and optional-dependency behavior was not executable in this session.
- [x] **Debugger — PROMOTED for CLI wrapper only** — source-line directives, imported source locations, GDB/LLDB launch/fallback tests, executable exit behavior, and Windows unsupported-diagnostic coverage exist. This is not a Debug Adapter Protocol implementation and editor breakpoint/Variables UI remain future work.
- [ ] **Full YSPM package-manager lifecycle — DEFERRED pending CI evidence and broader coverage** — CI pins the external YSPM source, builds `.yspkg`, checks archive/metadata and compiler-binary integrity, and runs isolated install/remove smoke tests. A second isolated local-repository scenario now exercises repository refresh, dependency resolution/install, upgrade detection, upgrade execution, removal, and autoremove. These are test definitions, not passing evidence yet: the newest branch CI run is queued. Signature enforcement, release migration, background transactions, and rollback behavior are not covered by the YLang integration smoke.
- [x] **VS Code, Neovim, and Tree-sitter integrations — PROMOTED within tested surfaces** — VS Code parser/syntax/metadata tests, Neovim diagnostics/syntax tests, and the pinned Tree-sitter 0.27.2 isolated corpus are reported passing in the implementation record. This does not promote Zed runtime packaging.
- [ ] **Zed runtime integration — DEFERRED** — the language-server source scanner now recognizes both legacy and 2.4 declarations, and focused Python tests cover function syntax, annotated/mutable bindings, keywords, fixed-width types, structs, and enums. These tests are wired into the native CI matrix, but they have not yet produced a passing run. Zed extension packaging, installation, language-server startup, diagnostics, and interactive editor behavior still need a real Zed runtime verification.

## Release exit criteria
- [ ] Every inventory item is marked Promoted or Removed/deferred with evidence and a follow-up issue/PR where deferred.
- [ ] No feature marked experimental is shipped as a stable 2.4 promise.
- [ ] All mandatory CI jobs are green on the final release candidate.
- [ ] Full compiler regression suite passes under GCC and Clang.
- [ ] Sanitizer runs cover ownership, buffers, HTTP, GUI lifecycle, and generated runtime cleanup where available.
- [ ] Examples compile and run from a clean checkout; optional examples list dependencies.
- [ ] Documentation and website claims match tested reality.
- [ ] No stable 2.3 behavior or release artifacts are changed.
- [ ] Release notes distinguish supported features, platform limits, and deferred work.

## Current CI gate

- [ ] **PR #137 CI — PENDING fresh execution** — earlier runs for older commits were cancelled or ended with `action_required`; they are not evidence for the current branch head. The latest observed CI run for head `befced9542d7c857529b2fe053bc40dddce46748` is [run 49527612593](https://github.com/Yassine-Jemi01/ylang/actions/runs/49527612593), with jobs queued. The corresponding Nix Flake run is [run 49527613233](https://github.com/Yassine-Jemi01/ylang/actions/runs/49527613233), also queued. Queued is not passing evidence; all release gates remain open until the runs finish successfully.
- [ ] **Cross-platform and optional-feature claims** — retain DEFERRED status until the corresponding native Windows, Nix, and editor/package workflows actually execute and pass. A workflow file existing is not test evidence.

## Tracking
This is a strict checklist, not a claim that these features are already complete. Check an item only when implementation and test evidence exist.
