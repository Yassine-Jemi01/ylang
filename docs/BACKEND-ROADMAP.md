# Backend strategy and roadmap

## Current state

- YLang's compiler front end, semantic analysis, and C code generator are written in C17.
- The only supported code-generation backend emits C and invokes GCC or Clang to produce a native executable.
- The generated C path is the reference implementation for language behavior, runtime integration, diagnostics, and platform support.

YLang currently requires a compatible C toolchain for native builds. No second backend or compiler-independent machine-code path is part of the supported toolchain.

## Design principles

1. **One front end.** Parsing, name resolution, type checking, and diagnostics stay shared.
2. **Typed intermediate representation first.** Any future backend must consume a documented, backend-neutral representation that preserves resolved types, control flow, imports, and source locations.
3. **Declare capabilities.** A future backend must have a tested capability matrix. Unsupported language constructs must cause explicit diagnostics before emission.
4. **C remains the reference path.** The C backend stays authoritative until an alternative covers the required language subset and passes the same behavior tests.
5. **Differential testing is mandatory.** For every construct supported by more than one backend, compile the same source with each backend and compare stdout, stderr/runtime-error classification, and exit status.
6. **Fuzz the shared front end.** Keep lexer/parser unit tests and run the libFuzzer harness under AddressSanitizer and UndefinedBehaviorSanitizer in CI where toolchain support is available.

## Future evaluation

A future proposal may evaluate LLVM IR/object output or direct machine-code generation. The decision must account for executable correctness, portability, debug information, compile time, binary size, maintenance cost, and cross-backend test coverage. Neither option is currently implemented or promised for a release.

## Release policy

Do not advertise a new backend based on a prototype, generated assembly sample, or isolated benchmark. Require clean-checkout builds, executable feature coverage, sanitizer testing, platform CI, and documentation of its exact supported language subset before treating it as supported.
