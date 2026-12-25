# YLang 3.0 Core Roadmap

**Status:** Planning baseline  
**Branch:** `ylang-3.0-core`  
**Base:** `dev/3.0`  
**Release target:** YLang 3.0.0

YLang 3.0 has exactly two release goals. Work outside these goals is deferred to 3.1 unless it is strictly required to deliver or validate one of them.

## The two goals

1. **Self-hosting compiler:** implement the YLang compiler in YLang. The shipped compiler implementation must no longer depend on a C implementation of the lexer, parser, semantic analysis, compiler driver, or language-level code generation.
2. **LLVM native backend:** use LLVM as the production native code-generation backend, including verified IR, target-aware object emission, linking, and runtime integration.

These goals are coupled: the self-hosted compiler must be able to target LLVM. The LLVM implementation must not become a permanent C compiler hidden behind a YLang command.

## Explicitly deferred to 3.1

Do not expand 3.0 into a general language redesign. New standard-library modules, package-manager GUI, broad editor/LSP work, formatter, debugger, new syntax, additional backends, and unrelated platform expansion are deferred unless a concrete dependency blocks one of the two goals above.

Existing YLang language semantics should be preserved during the compiler rewrite. Any unavoidable semantic change requires a separate proposal and compatibility tests.

## Audited starting point

The active 2.4 development line is based on `dev/3.0`. Its compiler is still implemented in C17:

- `src/lexer.c`, `src/parser.c`, and `src/sema.c` implement the front end and semantic checks.
- `src/codegen.c` generates C.
- `src/driver.c` coordinates compilation and invokes the host C compiler.
- `src/internal.h` and `include/ylang/compiler.h` define a C-oriented AST, compiler state, and semantic metadata.
- The branch Makefile compiles `src/*.c`; its current version is `3.0.0-dev`.

A separate branch, `roadmap/ylang-2.3-llvm-3.0`, contains an earlier LLVM prototype:
- backend-neutral scalar SSA IR and a verifier;
- scalar AST-to-IR lowering;
- textual LLVM IR emission;
- experimental `emit-llvm`, `build-llvm`, and `emit-obj` flows that use Clang to compile textual IR.

That prototype is useful prior art, not a production backend. It is not present in the audited `dev/3.0` branch. Its branch history must not be merged wholesale. Port only reviewed components after checking API compatibility, semantics, and tests against the current 2.4 compiler.

The repository has not been built or tested as part of this audit. The statements above describe inspected source files, not a passing test result.

## Architecture constraints

- Preserve one language specification and one semantic contract.
- Keep parsing, semantic analysis, typed IR, LLVM lowering, and target emission as explicit stages.
- LLVM must consume typed, verified YLang IR; do not generate C as an intermediate representation for the LLVM path.
- Do not silently fall back from LLVM to C.
- Keep the existing C compiler as a temporary bootstrap/reference tool only. It is not the final compiler implementation or the LLVM backend.
- Isolate LLVM API usage behind a narrow boundary. Prefer the LLVM C API or a small, documented ABI bridge; do not spread LLVM-specific types through compiler modules.
- The self-hosted compiler must be able to compile its own source and produce a compiler that can compile the same source again (stage0 → stage1 → stage2).
- A successful self-hosting check requires reproducible stage1/stage2 behavior and test-suite parity, not merely compiling a small compiler demo.

## Milestones

### 0. Establish a trustworthy baseline
- Pin the exact starting commit and record current build/test results.
- Inventory the language grammar, AST nodes, type rules, diagnostics, runtime contracts, module loading, and current backend behavior.
- Build a compiler conformance suite from existing tests and representative real programs.
- Define a feature/capability matrix for the existing compiler and LLVM path.

**Exit gate:** clean build, baseline tests recorded, and every current language construct classified as supported, unsupported, or experimental.

### 1. Complete the LLVM foundation
- Review and port the existing typed IR/verifier prototype onto the current branch.
- Extend IR types and operations to cover the stable language subset incrementally.
- Add LLVM module verification and a real target-machine object-emission path.
- Link generated objects with the YLang runtime.
- Add differential tests against the existing C backend for output, exit status, and runtime failure behavior.
- Reject unsupported constructs before emission with source-located diagnostics.

**Exit gate:** LLVM can compile and run the explicitly declared supported subset without generating C; CI verifies the IR and executable behavior.

### 2. Build the YLang compiler frontend in YLang
- Define the minimum standard/runtime APIs needed by a compiler (file input, buffers, collections, diagnostics, process arguments, and filesystem output).
- Port the lexer, parser, AST representation, and diagnostics in small independently tested stages.
- Port name resolution and semantic analysis while preserving existing behavior.
- Compile the self-hosted frontend through the LLVM backend as soon as the required subset is available.

**Exit gate:** YLang sources can be parsed and semantically checked by a compiler implementation written in YLang, with conformance tests matching the C reference.

### 3. Self-host code generation and compiler driver
- Implement typed IR construction and verification in YLang.
- Implement LLVM lowering and target/object orchestration in YLang, using only a narrow LLVM ABI boundary where necessary.
- Port module loading, command-line handling, diagnostics, and build orchestration.
- Retain a temporary C stage0 compiler only to bootstrap the YLang implementation.

**Exit gate:** the YLang-written compiler builds real YLang programs to native executables through LLVM, including the agreed 3.0 language subset.

### 4. Bootstrap and release qualification
- Stage0 (existing C compiler) builds stage1 (YLang compiler).
- Stage1 builds stage2 from the same source.
- Compare stage1/stage2 behavior and compiler test results; investigate all unexplained differences.
- Run the full conformance, differential, sanitizer, and supported-platform CI suites.
- Document exact target/toolchain support and known limitations.
- Make the self-hosted LLVM compiler the normal 3.0 distribution path only after all gates pass.

**Exit gate:** reproducible bootstrap, passing conformance and backend tests, clean-checkout release builds, and no silent C-backend fallback.

## Release policy

Do not call 3.0 complete because LLVM can emit a hello-world module or because a YLang-written compiler can parse a small example. Both release goals must pass their exit gates. Keep the 3.0 scope frozen to self-hosting and LLVM; move unrelated improvements to 3.1.
