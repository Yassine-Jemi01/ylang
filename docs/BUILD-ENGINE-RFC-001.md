# RFC 001: YLang Build Engine (YBE)

- **Status:** Draft
- **Target:** YLang 3.0
- **Owners:** YLang maintainers
- **Last updated:** 2026-12-24

## Summary

YLang Build Engine (YBE) is the proposed defining capability of YLang 3.0: a build engine that makes builds both correct and reproducible while avoiding unnecessary work.

YBE is one integrated system, not a collection of unrelated build flags. It models builds as actions with declared inputs and outputs, tracks dependencies, caches action results by content, and re-executes only actions whose effective inputs changed.

## Problem statement

Build systems commonly make developers choose between convenience, speed, and confidence:

- Incomplete dependency declarations can produce stale or incorrect incremental results.
- Overly broad dependency declarations cause unnecessary rebuilds.
- Hidden environment variables, tool versions, filesystem state, timestamps, and network access can make builds differ between machines.
- Cache keys that omit relevant inputs can reuse invalid artifacts.
- Debugging why an action ran—or did not run—can be difficult.

YBE should make the build graph inspectable and make cache reuse depend on verified inputs rather than guesswork.

## Goals

1. **Correct incremental execution:** a changed input invalidates every dependent action and no unrelated action.
2. **Reproducibility:** identical declared inputs and toolchain identities produce equivalent outputs under a documented definition.
3. **Content-addressed caching:** action results are keyed by a stable digest of all semantically relevant inputs.
4. **Dependency transparency:** developers can inspect why an action depends on an input and why it was rebuilt or reused.
5. **Useful defaults:** ordinary YLang projects should require little build-system boilerplate.
6. **Fail closed on uncertainty:** if dependency completeness or cache validity cannot be established, rebuild rather than risk using a stale artifact.

## Non-goals for the first release

- Distributed/remote execution.
- A general-purpose workflow orchestrator.
- A mandatory OS-level sandbox on every supported platform.
- A new programming language for build scripts.
- Replacing YSPM's dependency resolver or lockfile.
- Guaranteeing bit-for-bit identical binaries across different architectures, linkers, or toolchains. The initial contract must define the exact equivalence boundary.

## Proposed model

A build is a directed acyclic graph (DAG) of actions. Each action has:

- A stable action identity.
- A tool identity (compiler/linker/tool version or digest).
- Declared input files and dependency action outputs.
- Declared environment values that affect execution.
- Declared output paths.
- A command or typed action implementation.

The engine computes an action key from the normalized action description and the content digests of all declared inputs. A cache entry is reusable only when its key matches and the stored outputs pass integrity checks.

### Dependency discovery

The prototype must compare two approaches:

1. **Declared dependencies:** explicit inputs supplied by the project or tool.
2. **Observed dependencies:** dependencies discovered by compiler depfiles, filesystem tracing, or a controlled execution environment.

The design must explain how dynamically discovered inputs become part of the action key and how missing dependencies are detected. It must not silently assume that a successful build proves dependency completeness.

### Incremental invalidation

When a file, tool identity, declared environment value, or upstream action output changes, only downstream actions in the dependency graph should be invalidated.

The prototype must test:
- Changed source file.
- Changed included/imported file.
- Changed compiler flags.
- Changed compiler/tool version.
- Added and removed dependencies.
- Deleted or corrupted cached output.
- File rename and path normalization cases.

### Reproducibility contract

The RFC must distinguish:
- **Action reproducibility:** same action inputs produce equivalent action outputs.
- **Build reproducibility:** the full build graph produces equivalent final artifacts.
- **Bit-for-bit reproducibility:** output bytes are identical.

The first prototype should measure byte-identical outputs where feasible and explicitly document known nondeterministic fields (timestamps, absolute paths, build IDs, archive ordering, linker metadata). It must not call outputs reproducible if relevant inputs are undeclared.

### Cache integrity

- Store artifacts under content-derived identities.
- Verify artifact digests before reuse.
- Never trust a cache entry whose metadata or outputs are incomplete.
- Treat cache corruption as a cache miss plus a diagnostic, not as a successful build.
- Keep local cache eviction separate from correctness.

### Hermeticity and environment

Start with an explicit environment allowlist and declared toolchain identity. Investigate sandboxing and network isolation as optional stronger guarantees. If a build action reads undeclared environment or filesystem state, the engine should report the violation when detectable and must not claim a fully hermetic build.

## User experience (illustrative, not final CLI)

```sh
ylang build
ylang build --explain
ylang build --verify-reproducible
ylang build --clean
```

The final command names and output format require a separate CLI review. The `--explain` concept should answer: why did this action run, why was it cached, and which input changed?

## Prototype plan

Build a standalone prototype before integrating it into the compiler:

1. A small manifest or generated action graph for a multi-module YLang sample.
2. A local content-addressed artifact store.
3. Dependency tracking for source imports and compiler invocations.
4. Correct invalidation tests.
5. A reproducibility verifier that builds the same graph in two clean directories and compares outputs.
6. Benchmarks against the current Make-based build flow on clean and incremental builds.

The prototype should include negative tests that intentionally omit a dependency or mutate a cached artifact.

## Acceptance criteria

YBE can be promoted from RFC to committed 3.0 feature only when:

- Repeated builds with unchanged inputs reuse valid cached actions.
- Changing any relevant input invalidates all and only affected downstream actions.
- Missing or corrupted cache artifacts are detected and never silently accepted.
- Clean builds in different checkout directories produce equivalent outputs under the documented contract.
- The engine explains cache hits, misses, and invalidation causes.
- Benchmarks report clean-build time, incremental-build time, cache size, and correctness results against a baseline.
- The design works on the project's supported platforms or documents precise platform limitations.
- The implementation has unit, integration, corruption, and regression tests.

## Open questions

1. Should the initial graph be generated by the YLang compiler, a manifest, or both?
2. Which dependency discovery mechanisms are portable across Linux, macOS, and Windows?
3. What path normalization rules preserve correctness across operating systems?
4. Which environment variables are built-in inputs, and how are additional values declared?
5. How should compiler plugins, code generators, and generated source files participate in the graph?
6. What is the initial definition of output equivalence: byte-identical files or normalized artifacts?
7. How should YBE integrate with YSPM lockfiles without duplicating package resolution?
8. What is the minimum safe cache format and versioning strategy?

## Prior art to evaluate

The design review must compare YBE with established systems rather than claim novelty by default:

- Bazel: action graphs, remote/local caching, hermetic build practices.
- Nix: content-addressed derivations and reproducible environments.
- Guix: functional package/build model and reproducibility.
- Buck2: incremental build engine and action caching.
- Ninja: dependency-driven incremental execution.
- Cargo: language-integrated package/build workflow.

YBE's differentiator must be demonstrated through a concrete usability or correctness advantage, not branding alone.
