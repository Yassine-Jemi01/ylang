# The YLang Book

Welcome to **The YLang Book**, the official guide to YLang 2.4 Mango, its compiler, runtime libraries, and developer tools.

This book combines a guided course with a technical reference. Tutorial chapters teach the language progressively; reference chapters define exact syntax, supported behavior, backend restrictions, and platform requirements. The reference is maintained with the compiler and release documentation.

## Version covered

This edition documents **YLang 2.4.0**, the current stable release. Start with the [2.4 language specification](reference/language-spec.md), then read the [2.4.0 release notes](reference/CHANGELOG-2.4.0.md) and [release scope](reference/ROADMAP-2.4.0.md) for the exact promoted features and explicit exclusions.

The recommended 2.4 syntax uses `fn ReturnType name(...)`, `name: Type` parameters, `let name: Type` immutable bindings, `mut name: Type` mutable bindings, and `const NAME: Type` compile-time constants. Legacy 2.3 function and declaration spellings remain accepted for migration, but new examples use the 2.4 form.

## What YLang 2.4 includes

- Statically typed functions, explicit conversions, fixed-width integers, Unicode scalar `chr`, f-strings, and checked bitwise/shift operations.
- Control flow including loops, `switch`, unit enums, and exhaustive `match`.
- Fixed arrays, structs, non-owning tuples, bounded `Array<int>`, and explicit move/cleanup rules.
- Conservative lexical `&T` / `&mut T` references and typed raw pointers with explicit `unsafe` operations.
- Local and standard-library module imports, plus partial import-only C ABI FFI.
- Standard-library modules for math, random, strings, files, JSON, HTTP, binary I/O, terminal/ANSI/TUI, and optional GUI/Game2D/Voice.
- C17 code generation using GCC or Clang, a GDB/LLDB debugger wrapper, editor integrations, YLanglings, and Linux YSPM packaging.

These features are not unlimited. YLang does not provide general generics, traits, `impl`, `Option<T>`/`Result<T, E>`, general async/await, full lifetime inference, or a complete borrow checker. The dynamic collection feature is only `Array<int>`; FFI is import-only and supports a small C ABI type set. Raw pointers do not receive automatic lifetime, provenance, alignment, bounds, or alias analysis. Optional GUI and audio runtimes need native dependencies; physical-device and platform coverage is documented separately.

The C17 backend is the only supported code-generation backend. YLang programs run with the launching user's operating-system permissions; YLang is not a sandbox and does not claim Rust-level memory safety.

## Arabic edition

Read the [Arabic learning path](ar/start-here.md) or open the [Arabic documentation portal](https://yassine-jemi01.github.io/ylang/docs-ar.html). The Arabic edition has its own right-to-left navigation. Language keywords, API identifiers, compiler diagnostics, and code examples remain in English.

## Recommended reading path

1. Read the [Introduction](introduction.md).
2. [Install YLang](getting-started.md) and verify the C toolchain.
3. Build and run [your first program](hello-world.md).
4. Learn the [compiler workflow](compiler-workflow.md).
5. Practice with [YLanglings](ylanglings.md).
6. Study [program structure](language-basics.md), [types](types.md), and [functions/modules](modules.md).
7. Explore the [standard library](standard-library.md), then consult the feature-specific reference pages.
8. Continue with [GUI and Game2D](gui-game2d.md) or the platform-specific guides when your project needs them.

## Using the reference

- **Language specification:** grammar, types, operators, control flow, arrays, strings, and implementation boundaries.
- **Feature references:** exact contracts for structs, enums, ownership, pointers, FFI, JSON, HTTP, binary I/O, and tools.
- **Release notes and roadmap:** what shipped in 2.4.0 and what remains deferred. A design proposal is not proof that a feature shipped.
- **Compiler diagnostics:** use the full diagnostic and its code; see [Compiler Error Codes](reference/error-codes.md).

If an example appears to disagree with the compiler, prefer the canonical [language specification](reference/language-spec.md) and report a minimal reproducible example at the [GitHub repository](https://github.com/Yassine-Jemi01/ylang).
