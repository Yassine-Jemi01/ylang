# YBE Import Discovery Contract

**Status:** Prototype contract for `dev/3.0`; not a production compiler interface.

## Accepted source forms

The scanner mirrors the module forms currently accepted by the compiler:

```yl
import std.math;
import "./helpers.yl" as helpers;
from "./helpers.yl" import helper;
from helpers.yl import helper;
```

The scanner extracts dependency paths only. It does not validate imported symbol names, aliases, declaration visibility, or complete syntax. The production lexer/parser/module loader remains authoritative for those checks.

## Resolution order

- `std.<dotted-name>` maps to `<workspace>/stdlib/<dotted-name>.yl`.
- A quoted or dotted local path is checked relative to the importing source file first.
- If it is not found there, directories from the configured search-path environment variable are checked in order. The default variable is `YLANG_PATH`.
- An action-level `env.YLANG_PATH` override is used both for dependency discovery and for the action process.

## Safety boundary

Every discovered source must resolve inside the workspace root. Absolute imports and search-path entries that resolve outside the workspace are rejected. This is stricter than the production compiler, which can resolve installed standard-library files and external `YLANG_PATH` entries. Those external inputs are not yet part of the prototype cache model and must not be silently omitted.

The scanner recursively visits each canonical source path once. This makes discovery terminate for cycles; it does not make cyclic imports valid. The compiler currently diagnoses circular module imports, so compilation remains responsible for rejecting them.

## Validation matrix

The standalone tests cover transitive source invalidation, ignored comments/string literals, missing imports, workspace standard-library invalidation, action-level search paths, cycle-safe traversal, cache corruption, missing outputs, and action dependency cycles.

CI must pass on the commit containing these tests before the prototype can be called validated. Installed stdlib lookup, external dependency hashing, generated imports, and per-module artifacts remain open work.


## Graph and cache diagnostics

The standalone CLI now exposes two inspection modes:

- `python3 tools/ybe.py ybe.json --root . --graph` prints action-to-action edges and the declared/transitively discovered file inputs without executing actions.
- `python3 tools/ybe.py ybe.json --root . --explain` executes normally and reports whether each action was reused or why its cache entry was rejected.

The explanation path distinguishes a missing entry, invalid metadata/schema, output declaration mismatch, missing artifact, malformed digest, and failed SHA-256 verification. Cache digests are restricted to lowercase hexadecimal SHA-256 strings before constructing artifact paths. These are diagnostics for the prototype, not yet a stable CLI compatibility promise.


## Synthetic benchmark harness

Run `python3 tools/ybe_bench.py --runs 5 --modules 100` to measure the direct action baseline, YBE cold execution, YBE cache restoration, and YBE execution with caching disabled. Each trial verifies that all four paths produce the same output digest.

This harness measures prototype overhead and cache behavior on a synthetic file graph. It is not a production compiler benchmark and must not be used to claim that YBE outperforms Make, Cargo, Bazel, or a real YLang compilation. A separate end-to-end compiler benchmark is still required.
