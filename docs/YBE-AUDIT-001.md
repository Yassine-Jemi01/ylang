# YBE Audit 001: Existing Build Pipeline

- **Status:** Static audit complete; runtime measurements pending.
- **Branch:** `dev/3.0`
- **Scope:** Current compiler build, user-program build, module loading, and CI workflow.
- **Purpose:** Record evidence and constraints before implementing the YLang Build Engine (YBE).

## Executive summary

The current repository has two distinct build paths:

1. The repository's Make-based build compiles the compiler itself from C source files.
2. The YLang driver compiles a user program by parsing and analyzing YLang sources, generating C, and invoking a native C compiler.

These paths must not be conflated. The first YBE prototype should target user-project builds and their action graph. The existing Make bootstrap remains in place until a separate migration is justified.

## Findings

### 1. Compiler build: Make

The current Make workflow compiles `src/*.c` into object files and links the compiler executable.

Audit observations:

- Header dependency tracking is not comprehensively generated for every object, so a header change may not reliably invalidate all affected objects.
- Changes to compiler selection or build flags are not inherently represented in existing object-file identities; switching toolchains or flags may require a clean build to avoid stale object reuse.
- Optional native dependencies and feature flags influence build behavior and must be part of any future action identity.
- There is no content-addressed action cache in this path.

This does not make Make unusable. It means the current Make workflow is a baseline to measure, not a correctness model to copy blindly.

### 2. User-program build: YLang driver

The current driver pipeline is:

`YLang source -> lexer/parser -> semantic analysis -> generated C -> GCC/Clang -> executable`

The compiler version, generated runtime content, selected C compiler, compiler flags, linker flags, and external libraries can all affect the final artifact. A cache key that omits any relevant value risks stale or incorrect reuse.

### 3. Module loading

The current module loader resolves imported source files, parses them, and combines their declarations into a single program representation before C generation.

Consequences for the prototype:

- There are not yet independent compiled module artifacts or stable module-interface artifacts to cache.
- Editing one imported module can cause broad project-level work to repeat.
- The first prototype should model a project compilation as a safe coarse-grained action, while tracking all imported source contents as inputs.
- Finer module-level caching must wait for explicit module boundaries/interfaces and dependency correctness tests.

### 4. CI workflow

The existing CI workflow already exercises multiple operating systems, compilers, runtime features, packaging, editor integrations, and other project checks.

The push trigger originally covered `main` and `ylang-2.4-dev`, but not `dev/3.0`. The workflow has now been updated on `dev/3.0` to include that branch. Pull-request and manual triggers remain unchanged.

## Inputs that must influence build identity

At minimum, the YBE prototype must account for:

- All root and imported YLang source contents.
- Compiler executable identity and version.
- Compiler/runtime source or runtime artifact identity.
- Selected native compiler and its version.
- C compiler, linker, and relevant flags while the C backend exists.
- Optional runtime feature selections.
- External library identities and relevant `pkg-config` results.
- Declared environment values that can affect compilation or linking.
- Normalized input paths where paths are semantically relevant.

The exact canonical encoding and hashing algorithm remain design decisions for the prototype.

## Prototype boundary

The first implementation should be deliberately small:

1. Discover the root source and its transitive imports.
2. Construct one deterministic project action with explicit inputs.
3. Hash the action description and input contents.
4. Store output artifacts in a local content-addressed cache.
5. Verify cached artifact integrity before reuse.
6. Rebuild on any uncertainty, missing dependency, metadata mismatch, or corrupted artifact.
7. Explain cache hit/miss and invalidation reasons.

Do not begin with remote execution, a general build scripting language, or mandatory OS sandboxing.

## Required validation

Before claiming YBE correctness, add tests for:

- First build, unchanged second build, and cache hit.
- Root source modification.
- Imported source modification.
- Added and removed imports.
- Compiler identity/version change.
- Relevant flag or environment change.
- Deleted cache entry and corrupted artifact.
- Same project built from two different checkout directories.
- A deliberately omitted dependency, proving the engine fails safely rather than silently reusing stale output.

## Benchmark plan

No benchmark numbers are recorded in this audit. They must be measured on the same machine and toolchain for:

- Clean build.
- No-change rebuild.
- One-file root-source change.
- One imported-file change.

Record wall-clock time, action count, cache hit/miss count, artifact size, and correctness result. Compare against the current build path. Use repeated runs and report the measurement method; do not compare unrelated machines or toolchains.

## Next implementation gate

Proceed to the standalone prototype only after the baseline fixture and measurement script are committed. Keep the prototype isolated from the stable 2.4 release path and do not replace Make or the production driver until correctness and performance evidence justify integration.


## Prototype update — recursive import discovery

The standalone engine now accepts ylang_sources on an action. It scans YLang import declarations, recursively resolves local and std.* modules, and includes discovered source contents in the action key. A missing or out-of-workspace import fails closed rather than silently producing an incomplete cache key.

This is intentionally conservative: external imports, installed stdlib lookup, generated imports, and per-module artifacts remain out of scope. The scanner is not the compiler parser; compiler diagnostics remain authoritative. Tests were added for transitive invalidation, ignored comments, and missing imports. CI results must be checked before treating the tests as passing.


## Import discovery audit follow-up

A comparison against the production module loader confirmed that YBE must mirror the compiler's two supported import forms: `import <dotted-module>;` / `import "<path>" as alias;` and `from "<path>" import name;`. The compiler resolves `std.*` from the repository stdlib first and then its installed stdlib, and resolves local imports relative to the importing file before consulting `YLANG_PATH`.

The prototype intentionally still rejects dependencies outside the workspace, so installed stdlib files and external `YLANG_PATH` directories remain unsupported. A correctness fix now ensures an action-level `env.YLANG_PATH` override is used during dependency discovery, matching the environment passed to the action. Regression tests cover workspace stdlib invalidation, action-level search paths, and cycle-safe graph traversal. These tests require CI confirmation.
