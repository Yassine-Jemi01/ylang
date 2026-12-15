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

### Language type features
- [ ] **Structs** — validate declaration/type rules, construction, nested field access and assignment, parameter/return ABI, initialization, and invalid recursive layouts. Decide and test backend parity.
- [ ] **Enums and match** — complete exhaustiveness, duplicate/missing-arm diagnostics, value semantics, and control-flow behavior. Include payload variants only if they are part of the 2.4 promise; otherwise explicitly defer them.
- [ ] **Ownership (owned_string)** — complete move analysis across branches, loops, returns, imports, and all exits; ensure exactly-once cleanup and no leaks/use-after-move.
- [ ] **Borrowing (borrowed_string)** — implement a sound documented borrow contract with compile-fail tests, or explicitly defer general references. Do not imply a Rust-like borrow checker while only parameter views exist.
- [ ] **Fixed-width integers and byte types** — define signed/unsigned widths, conversions, overflow behavior, literals, ABI, and backend representation consistently.

### Runtime and standard library
- [ ] **Binary I/O and dynamic buffers** — validate bounds, growth/overflow, stale handles, slice invalidation, cleanup, file errors, endian helpers, and resource limits.
- [ ] **HTTP client** — test TLS verification, redirects, headers, timeouts, response limits, binary responses, errors, optional libcurl builds, and supported OSes.
- [ ] **HTTP async tasks** — test scheduling, await-once, cancellation, handle lifetime, concurrency limits, failure cleanup, and stress behavior. Clarify this is task-based HTTP async, not general async/await.
- [ ] **HTTP streaming** — verify bounded buffering, backpressure, EOF/error distinction, cancellation/close, binary-safe reads, redirect/TLS behavior, and long-running cleanup.
- [ ] **JSON builders** — define immutable builder semantics; test nested object/array updates, escaping, invalid fragments, size/depth limits, and round trips.
- [ ] **GUI and Game2D** — test lifecycle, events, input, timing, drawing, invalid dimensions/colors, repeated open/close, and optional SDL2 behavior. Add headless tests for deterministic helpers.
- [ ] **Voice/stream integration** — verify ownership transfer, close/error paths, cancellation, and missing audio/runtime dependency behavior.

### Toolchain and developer experience
- [ ] **NASM backend** — define the supported subset, reject unsupported features before emitting incomplete output, test generated assembly/runtime behavior, and document Linux x86-64 limits. Reach the 2.4 parity target or explicitly defer it.
- [ ] **Native Windows** — expand beyond smoke tests: clean build, CLI, generated C, imports, standard library, file/path behavior, optional GUI/HTTP dependencies, install/package workflow, and regression suite. State MinGW-w64 support precisely; do not imply MSVC support unless tested.
- [ ] **Nix Flake** — test on actual NixOS, clean build, tests, development shell, package install/run, optional dependencies, and reproducibility.
- [ ] **Debugger** — verify source locations, breakpoints, stepping, locals, imported files, exit codes, and GDB/LLDB. Distinguish a CLI wrapper from a real editor Debug Adapter Protocol.
- [ ] **YSPM/package distribution** — test clean install, upgrade, uninstall, dependency resolution, package integrity, and supported operating systems.
- [ ] **Editor integrations** — synchronize Tree-sitter, Zed, VS Code, and Neovim grammar/diagnostics with final 2.4 grammar; run each integration's validation.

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

## Tracking
This is a strict checklist, not a claim that these features are already complete. Check an item only when implementation and test evidence exist.
