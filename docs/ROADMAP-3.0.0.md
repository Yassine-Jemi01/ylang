# YLang 3.0 — Roadmap

**Status:** Planning / architecture
**Development branch:** `dev/3.0`
**Baseline:** YLang 2.4.0
**Codename:** TBD

YLang 3.0 is a toolchain and compiler-generation milestone. It is not a feature-count release. The goal is to make the compiler independent of a C code-generation pipeline, make the compiler capable of building itself, and deliver one coherent build-system capability that improves the reliability and speed of everyday development.

## Release principles

1. Preserve the simplicity and explicitness of YLang's existing language model.
2. Prefer completing, hardening, or removing existing experimental surfaces over adding unrelated language features.
3. Treat compatibility, diagnostics, correctness, reproducibility, and maintainability as release requirements.
4. Keep YLang 2.4.0 stable. All 3.0 work happens on `dev/3.0` and topic branches until individually reviewed.
5. Do not claim a capability is complete based on a demo; require tests, documentation, supported-platform validation, and measured results.

## 3.0 pillars

### 1. LLVM-native backend

- Generate LLVM IR directly from YLang's compiler representation; do not route through generated C.
- Establish a documented mapping from YLang types, control flow, ownership cleanup, and runtime calls to LLVM IR.
- Validate behavior against the 2.4 compiler using shared positive, negative, runtime, and diagnostic fixtures.
- Make LLVM the only supported code-generation backend in the 3.0 release.
- Keep the 2.4 C compiler available as a bootstrap/reference tool during migration only; do not make the legacy C backend a permanent 3.0 option.
- Define supported LLVM versions, target triples, linking, debug information, and sanitizer strategy before implementation is considered release-ready.

### 2. Self-hosting compiler

- Implement the compiler in YLang, using the 2.4 compiler as the initial bootstrap compiler.
- Build a documented stage-0 / stage-1 / stage-2 bootstrap chain.
- Require stage-1 and stage-2 compiler outputs to agree under a defined reproducibility check.
- Keep a small, auditable bootstrap path and document how a clean machine can rebuild the compiler from source.
- Self-hosting is complete only when the compiler can build itself from a clean checkout using the documented toolchain.

### 3. Signature capability: YLang Build Engine (YBE)

YBE is the candidate defining capability for 3.0: a unified build engine designed around correct incremental builds and reproducible outputs.

The engine should combine, as one coherent model:

- An explicit build-action graph.
- Reliable dependency discovery and tracking.
- Content-addressed action and artifact caching.
- Hermetic or explicitly declared build inputs.
- Incremental execution that rebuilds only actions invalidated by changed inputs.
- Reproducibility checks that detect undeclared environmental inputs and inconsistent outputs.

The core promise is not merely "fast builds". It is: **given the same declared inputs and toolchain, YBE can explain, cache, and reproduce the build result; when inputs change, it rebuilds only what is affected.**

The exact UX, graph model, sandbox boundaries, cache format, remote-cache protocol, and cross-platform implementation are not yet frozen. These require RFC review and a working prototype. Remote caching and strong OS-level sandboxing are not release requirements unless the prototype proves they are feasible and maintainable.

### 4. Complete existing experimental surfaces

- Inventory every experimental or partial feature in 2.4.
- For each item, choose one outcome: promote with a complete contract and tests, or explicitly defer/remove it from the 3.0 supported surface.
- Add missing standard-library completeness where it belongs to an existing API, including collection operations such as `.sort()` where the collection semantics and ownership behavior are specified.
- Do not add unrelated syntax or broad new language subsystems merely to make 3.0 look larger.

### 5. YSPM GUI

- Add an optional graphical interface to YSPM.
- Preserve the CLI as the primary automation and scripting interface.
- Reuse YSPM's existing package metadata, resolver, lockfile, and transaction behavior; the GUI must not implement a second package-management engine.
- Define the GUI as a client of a stable YSPM command/API boundary.
- Keep the GUI optional so headless systems and servers do not acquire a GUI dependency.

## Proposed work sequence

1. **Foundation:** freeze the 3.0 scope, map the 2.4 compiler architecture, record current tests and benchmarks, and publish the YBE RFC.
2. **LLVM vertical slice:** compile a small representative YLang program directly to LLVM IR and execute it; add type/control-flow/runtime coverage incrementally.
3. **YBE prototype:** prove dependency correctness, content-addressed caching, invalidation, and reproducibility on representative YLang projects before committing to a full design.
4. **Compiler migration:** expand LLVM parity, migrate runtime and build tooling, and retire C code generation from the 3.0 release path.
5. **Self-hosting:** implement the compiler in YLang and establish the stage-0/1/2 bootstrap process.
6. **Completion and packaging:** finish or defer experimental features, complete YSPM GUI, update docs/editor tooling/installers, and validate supported platforms.
7. **Release gate:** clean builds, regression suites, sanitizer tests, bootstrap verification, reproducibility tests, performance comparisons, packaging, and independent review.

The order may be adjusted when dependency analysis or prototype evidence requires it. Do not start a large implementation before its interface and acceptance tests are documented.

## Non-goals

- No wholesale syntax redesign.
- No automatic adoption of every proposed language feature.
- No claim that YLang is the first or only language with reproducible builds.
- No replacement of YSPM's CLI.
- No removal of the 2.4 stable release or force-push/rewrite of its history.
- No promise of remote builds, distributed execution, or full OS sandboxing without evidence and a separate acceptance decision.

## Definition of done

YLang 3.0 is ready only when:

- LLVM is the supported direct backend and the old C backend is no longer required to build user programs.
- The YLang compiler builds itself through a documented, repeatable bootstrap chain.
- YBE passes correctness, invalidation, cache-integrity, and reproducibility tests, with measured performance on representative projects.
- Every experimental feature is either fully accepted or clearly deferred/removed.
- YSPM GUI works without weakening or duplicating the CLI/package engine.
- Documentation, examples, editor integrations, installation, and platform claims match the shipped implementation.
