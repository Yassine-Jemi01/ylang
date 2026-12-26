# The YLang Book

**YLang 2.4.0.1** is the latest maintenance release in the stable **YLang 2.4 Mango** line documented by this book.

Welcome to the official learning guide and technical reference. This book covers the language syntax, compiler workflow, standard-library modules, developer tools, and the exact boundaries of the features shipped in 2.4.0. The 2.4.0.1 compiler release is published; this book documents the stable 2.4.0 language and its maintenance update.

- **New to YLang?** Start with the [Introduction](introduction.md), [install the compiler](getting-started.md), and build [your first program](hello-world.md).
- **Already using YLang?** Jump to the [complete language specification](reference/language-spec.md), [standard library](standard-library.md), or [2.4.0.1 maintenance release notes](reference/CHANGELOG-2.4.0.1.md).
- **Prefer Arabic?** Open the [Arabic edition](ar/index.html).

## YLang 2.4 syntax at a glance

YLang is statically typed. The recommended 2.4 syntax puts the return type before the function name, writes parameter types after parameter names, and makes local bindings immutable unless `mut` is used.

~~~ylang
const LIMIT: int = 100;

fn int add(left: int, right: int) {
    let result: int = left + right;
    return result;
}

fn int main() {
    mut score: int = 0;
    score = add(score, 42);
    if (score < LIMIT) {
        print("Score is below the limit");
    }
    return 0;
}
~~~

| Form | Meaning |
| --- | --- |
| `fn int add(left: int, right: int)` | Function returning `int` |
| `let count: int = 1;` | Immutable local binding |
| `mut count: int = 1;` | Reassignable local binding |
| `const LIMIT: int = 100;` | Compile-time constant |
| `name: Type` | Parameter or supported declaration annotation |

Legacy 2.3 declaration spellings remain accepted for migration. New code and examples should use the 2.4 syntax.

## What is included in 2.4.0?

### Language

- Fixed-width signed and unsigned integers: `i8`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32`, and `u64`; `byte` is the `u8` alias.
- Checked explicit conversions, bitwise operators, and checked shift operations.
- Unicode scalar values through `chr`, with `std::chr`, `std::ord`, UTF-8 output, and Unicode string escapes.
- Control flow with `if`, loops, `switch`, unit enums, and exhaustive `match`.
- Fixed-size arrays, named-field structs, non-owning tuples, and the bounded owned `Array<int>` API.
- `owned_string`, explicit `move(...)`, deterministic owner cleanup, conservative lexical `&T` / `&mut T` references, and typed raw pointers with explicit `unsafe` operations.
- Selective imports, import aliases, whole-module namespaces, and relative source-module imports.

### Standard library and tools

- Source modules for math, random, strings, I/O, paths/files, JSON, HTTP, environment access, binary I/O, terminal input/output, ANSI styling, and TUI.
- Optional SDL2-based GUI and Game2D helpers, plus optional SDL2_mixer Voice/audio functionality.
- Partial import-only C ABI FFI, with explicit native linker options.
- Compiler diagnostics, a GDB/LLDB debugger wrapper, editor integrations, YLanglings exercises, and Linux YSPM packaging.

## Platform validation

The current CI matrix passes for Linux (GCC and Clang), macOS (Clang), Windows 64-bit MSYS2 UCRT64/MinGW-w64, and the tested FreeBSD native compiler/runtime surface. FreeBSD CI coverage is not a claim of complete platform parity, a supported installer, or a YSPM package. Windows remains scoped to UCRT64; MSVC is not supported.

## Important limits

The feature set is intentionally bounded:

- C17, using GCC or Clang, is the only supported code-generation path.
- Dynamic collections are limited to `Array<int>`; this is not general `Array<T>` support.
- FFI is import-only and supports a restricted C ABI type set; YLang-to-C exports, callbacks, and variadic functions are not included.
- References use conservative lexical rules. There is no general lifetime inference or complete Rust-style borrow checker.
- Raw pointers do not receive automatic lifetime, bounds, alignment, provenance, or alias analysis. Dereference, write, and offset operations require `unsafe`.
- General generics, traits, `impl`, `Option<T>`, `Result<T, E>`, and general async/await are not part of 2.4.0.
- GUI, Game2D, HTTP, and Voice may require optional native libraries. Their platform and device limitations are documented in their chapters.
- YLang is not a sandbox and does not claim Rust-level memory safety.

Read the [2.4.0.1 maintenance release notes](reference/CHANGELOG-2.4.0.1.md), [2.4.0 language release notes](reference/CHANGELOG-2.4.0.md), and [release scope](reference/ROADMAP-2.4.0.md) for the shipped feature record. A design draft or aspirational roadmap is not proof that a feature is implemented.

## How the learning chapters teach a subject

The learning book is organized around one main concept at a time. A deep-dive chapter motivates the feature, explains its syntax and mental model, walks through complete examples, examines verified compiler errors and edge cases, and ends with one integrated exercise. Reference pages remain available for exact contracts and quick lookup.

Standard-library chapters are being expanded function by function. Each public API entry should explain its purpose, exact signature, each parameter, return value, behavior, failure conditions, side effects, resource ownership, platform requirements, and a working example wherever those details apply.

## Recommended learning path

1. [Introduction](introduction.md) — what YLang is and how compilation works.
2. [Install YLang](getting-started.md) — set up Git, Make, and a C17 compiler.
3. [Your first program](hello-world.md) — compile and run a small `.yl` file.
4. [Program structure](language-basics.md) and [types](types.md) — declarations, values, and conversions.
5. [Conditions](conditions.md) and [loops](loops.md) — make decisions and repeat work.
6. [switch and match](switch-and-match.md) — select cases and exhaustively handle enum variants.
7. [Fixed-size arrays](fixed-size-arrays.md), [structs](structs.md), and [unit enums](enums.md) — model collections and domain data.
8. [Functions](functions.md) — define, call, and return values from reusable operations.
9. [Modules and imports](modules.md) — organize code across source files.
10. [The standard library](standard-library.md) and [filesystem operations](filesystem.md) — explore APIs and directory workflows.
11. Continue to [GUI and Game2D](gui-game2d.md), [platform support](platform-support.md), and the [language reference](reference/language-spec.md).

## Reference map

| If you need… | Read… |
| --- | --- |
| Exact grammar and supported syntax | [Language specification](reference/language-spec.md) |
| Ownership, references, and pointers | [Ownership and Borrowing](reference/OWNERSHIP-AND-BORROWING.md) · [Typed Raw Pointers](reference/POINTERS-AND-COMPOSITION.md) |
| Structs and enums | [Structs](reference/STRUCTS.md) · [Enums and Matching](reference/ENUMS.md) |
| Imports and module resolution | [Module System](reference/MODULE-SYSTEM-SPEC.md) |
| C interoperability | [FFI contract](reference/FFI-SPEC.md) |
| JSON, HTTP, and binary data | [JSON](reference/JSON.md) · [HTTP](reference/HTTP.md) · [HTTP Streaming](reference/HTTP-STREAMING.md) · [Binary I/O](binary-io.md) |
| Commands and diagnostics | [CLI reference](reference/CLI.md) · [Error codes](reference/error-codes.md) |
| Platform setup | [Platform support](platform-support.md) · [Windows setup](reference/WINDOWS.md) |
| Package management | [YSPM](reference/YSPM.md) |

## Examples and compatibility

Examples in this edition target YLang 2.4.0. Shell commands are separate from YLang source code, and optional native dependencies are called out in the relevant chapters. If an example conflicts with the compiler, use the [complete language specification](reference/language-spec.md) as the canonical syntax reference and report a minimal reproducible example in the [YLang repository](https://github.com/Yassine-Jemi01/ylang).

The Arabic edition translates the learning material. Language keywords, API identifiers, command names, and compiler diagnostics remain in English so examples match the actual toolchain.
