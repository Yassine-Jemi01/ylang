# YLang 2.4 Mango (2.4.0) — Unreleased

> Development changelog. YLang 2.3.0 remains the latest stable release.
> This document records the intended 2.4 scope; entries are not release claims
> until the corresponding acceptance gates in [ROADMAP-2.4.0.md](ROADMAP-2.4.0.md)
> have passing implementation and CI evidence.

## Language and compiler

- Add the return-type-first `fn ReturnType name(...)` declaration form with
  name-first typed parameters, while retaining the legacy `function name(...)`
  form during migration.
- Make `let name: Type` immutable by default and require `mut` or
  `let mut` for reassignment. Keep the legacy declaration spelling available
  for source migration.
- Add fixed-width signed and unsigned integer types and the `byte` alias with
  checked literal/assignment/argument/return ranges, plus explicit checked
  conversions between fixed-width integer types (including the full `u64`
  range, with no silent wrap or narrowing).
- Add integer bitwise operators (`&`, `|`, `^`, `~`) and shifts
  (`<<`, `>>`) to the C backend, with integer operand checks and checked
  shift counts.
- Expand struct, unit-enum, exhaustive-match, and `owned_string` regression
  coverage and document their exact limitations.
- Add a C-like `switch` statement for supported integer and unit-enum selectors,
  compile-time case labels, duplicate/default diagnostics, exactly-once selector
  evaluation, independent non-fallthrough arms, and nearest-switch `break` semantics.
  This entry remains unreleased until the switch acceptance tests pass on the final head.
- Improve source fixtures and diagnostics for uninitialized values, ownership
  moves, branch/loop flow, and fixed-width values.
- Add partial C ABI FFI import support: `extern "C"` declarations, ABI-type
  validation, C prototypes and direct calls, and explicit `--link-dir` /
  `--link-lib` linker options. C static-library and Rust `cdylib` import
  fixtures pass under Linux GCC and Clang; C exports, generated headers,
  aggregate ABI, callbacks, variadics, and project linker metadata remain deferred.
- Add bounded C-backend tuple values: nested tuple types/literals, numeric
  member access, mutable element assignment, function parameters/returns,
  fixed-size array storage, structural equality, and left-to-right evaluation.
  Tuples containing owned/borrowed aggregate elements are rejected; destructuring
  and aggregate drop glue remain unsupported.
- Add typed C-backend raw pointers (`*T` / `*mut T`) for the tested scalar/fixed-width,
  enum, non-owning struct/tuple, string-view, handle, and nested-pointer subset.
  `ptr.address_of`, `ptr.address_of_mut`, `ptr.deref`, `ptr.write`, and `ptr.offset`
  preserve pointee types; dereference/write/offset require `unsafe { ... }`.
- Add contextual `null`, null-operation runtime traps,
  function parameter/return support, and safe `*mut int` to `*int` coercion.
  The subset is non-owning and performs no automatic null, bounds, provenance,
  aliasing, or lifetime analysis; it is not a general borrow checker.
- Add macOS SDL2_mixer pkg-config fallback coverage for both `SDL2_mixer` and
  `sdl2_mixer` names and broaden Homebrew pkg-config search paths.

## Runtime and standard library

- Add the `chr` Unicode scalar type and checked `std::chr(int)` / `std::ord(chr)` conversions; `char` remains a one-byte ASCII-oriented type. Printing and string conversion encode `chr` values as UTF-8.
- Add fixed-width `\uNNNN` and `\UNNNNNNNN` Unicode escapes for quoted text and f-string literal segments, with scalar validation and UTF-8 encoding.

- Migrate all source modules under `stdlib/` to the 2.4 return-type-first `fn` syntax and name-first parameter annotations; retain the existing runtime builtin contracts.
- Migrate the 16 core and 11 optional YLanglings exercises, starters, and reference solutions to 2.4 declaration/function syntax; keep starter/reset pairs byte-identical. Add an optional raw-pointer exercise introducing `*int` / `*mut int` and `unsafe` operations.
- Document the 2.4 standard-library source syntax in the English and Arabic online-book chapters.

- Add the dependency-free `std.random` source module with inclusive integer ranges, `[0.0, 1.0)` floats, booleans, and deterministic seeding. The xorshift64* generator is not cryptographically secure.

- Add a partial C-backend-only owned Array<int> subset with explicit move
  transfers, array.new/push/get/set/resize/length/free, bounds/capacity checks,
  zero-initialized growth, and local/function-parameter cleanup. Focused GCC,
  Clang, and sanitizer fixtures pass on the current development head. This is
  not generic Array<T>, general slice, nested-array, or aggregate-field support.
- Promote the documented SDL2 GUI/Game2D Linux headless lifecycle subset, with a dummy-video smoke covering both the C runtime and a compiled YLang GUI program.
- Promote the documented SDL2_mixer Voice playback and pull-stream lifecycle
  subset for mock/headless testing.
- Clarify optional dependency behavior and the limits of physical-device,
  platform-specific, and codec-specific coverage.

## Developer tooling

- Promote the source-aware native debugger CLI wrapper for Linux GDB and macOS LLDB. The command builds with `-O0`, debug symbols, frame pointers, and YLang source-line directives; the VS Code **YLang: Debug Current File** command launches the same workflow in the integrated terminal. This is not a Debug Adapter Protocol implementation, and Windows interactive debugging remains unsupported.
- Extend the Zed language server's lightweight current-file scanner to
  recognize 2.4 declarations, keywords, and fixed-width types.
- Add focused Python tests for Zed symbols and wire them into the native CI
  matrix. The LSP is not yet compiler-semantic and does not provide cross-file
  navigation, rename, formatting, or a published extension.
- Update platform, language, runtime, and Arabic learning documentation to
  distinguish 2.4 development syntax from the stable 2.3 contract.
- Make YSPM package the roadmap matching the compiler package version and
  verify that the installed package contains that roadmap.

## Deferred / not claimed complete

- Beyond the promoted conservative local lexical `&T` / `&mut T` subset (shared/exclusive borrow checks, reborrowing, synchronous reference parameters, and branch/loop/early-exit scope handling), generalized borrowing remains deferred: returned/stored/global/aggregate references, non-lexical lifetimes, disjoint-field analysis, and FFI references are not supported ([#138](https://github.com/Yassine-Jemi01/ylang/issues/138)).
- Full Windows platform parity and MSVC support ([#139](https://github.com/Yassine-Jemi01/ylang/issues/139)).
- Verified Nix/NixOS build, install, and runtime behavior ([#140](https://github.com/Yassine-Jemi01/ylang/issues/140)).
- Full YSPM dependency-resolution, repository, and upgrade lifecycle, including signing and rollback verification ([#141](https://github.com/Yassine-Jemi01/ylang/issues/141)).
- Zed extension packaging, installation, and full runtime integration ([#142](https://github.com/Yassine-Jemi01/ylang/issues/142)).
- Alternate native backends; the C17 backend with GCC/Clang is the only supported code-generation path.
- Full C ABI FFI export/header/security work ([#144](https://github.com/Yassine-Jemi01/ylang/issues/144)), Option/Result and `?` ([#146](https://github.com/Yassine-Jemi01/ylang/issues/146)), general Array<T>/slices/nested arrays and aggregate storage ([#147](https://github.com/Yassine-Jemi01/ylang/issues/147)), and a general async/concurrency/socket runtime ([#148](https://github.com/Yassine-Jemi01/ylang/issues/148)). Further pointer-safety analysis, generic functions/types, traits, and `impl` remain deferred from the frozen 2.4 scope. Raw pointers remain explicitly unsafe and do not provide automatic lifetime, provenance, alignment, bounds, or alias analysis.
- Physical SDL display/audio, HTTPS/codec streaming verification ([#143](https://github.com/Yassine-Jemi01/ylang/issues/143)).
- Stable 2.4 release readiness until the release checklist and all CI gates pass.

See the [2.4 completion roadmap](ROADMAP-2.4.0.md) for the authoritative
promotion/defer decisions and evidence requirements.

- Remove the legacy experimental assembly backend, its CLI commands, tests, benchmarks, build dependencies, and documentation. YLang now uses the C17 backend with GCC or Clang as its only supported code-generation path.
