# YLang Compiler Architecture

YLang uses a conventional multi-stage compiler pipeline. The compiler front end, semantic analysis, and C code generator form one pipeline; named imports, structs, enums, and GUI/Game2D are extensions with separately documented support limits.

1. **Lexer (`src/lexer.c`)** — turns source text into positioned tokens.
2. **Parser (`src/parser.c`)** — builds the program representation and calls shared diagnostics when syntax is invalid.
3. **Frontend utilities** — `src/arena.c` owns arena allocation and arena-backed vectors; `src/strbuf.c` owns generated-text buffers; `src/diagnostics.c` formats source-located errors and warnings.
4. **Semantic analysis (`src/sema.c`)** — resolves names, validates initialization and constant assignment, and checks types.
5. **Module loader (`src/module.c`)** — recursively loads imported files, detects cycles, resolves named imports, and merges module ASTs while retaining per-module visibility.
6. **C code generator (`src/codegen.c`)** — writes C for the checked program, including runtime helpers for supported checked arithmetic operations.
7. **Driver (`src/driver.c`)** — orchestrates module loading and checking, writes generated C, and invokes GCC or Clang without going through a shell.
8. **CLI (`src/main.c`)** — parses user commands and their options.

The internal compiler model is declared in `src/internal.h`; the public-facing compiler and token declarations are in `include/ylang/`.


## Diagnostic policy

Compiler errors are intended to be stable, user-facing output. Changes should preserve useful codes where practical and include regression tests for source locations and hints. A check failure must not be reported as a native build failure. Code generation is only entered after parsing and semantic analysis report no errors.

## Native backend

The v1.0 backend generates C17 and invokes the selected native compiler (`gcc` by default or `clang` when selected). Linux builds use GNU linker RELRO/NOW hardening and `_FORTIFY_SOURCE`; macOS builds omit GNU/Linux-specific flags and use the platform linker. Generated programs are ordinary native executables, not sandboxed. For native builds, generated C is placed in a private temporary directory and removed after the native compiler exits. This avoids clobbering a project file and avoids collisions between concurrent build invocations. `emit-c` writes to the requested path, or `build/ylang-generated.c` if no output path is given.

## Scope

This architecture documents the current implementation, not a promise of features outside `docs/language-spec.md`. Arrays, pointers/references, classes, exception syntax, and a finalized memory model are intentionally outside the original 1.0.0 feature set. The C17 backend is the only supported code-generation backend and invokes GCC or Clang for native compilation.
