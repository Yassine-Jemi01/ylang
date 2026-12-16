# Modern Imports and Module System

**Status:** implementation in progress on the YLang 2.4 development line. Selective imports from local source files are implemented. Selective import aliases are introduced by this change and require CI validation. Whole-module imports, `std.*` resolution, and namespace-qualified calls remain planned work; the syntax below is the target design, not a claim that every form is already accepted by the compiler.

## Goals

YLang should have one predictable source-level module system for local project modules and the standard library. Imports must be explicit, deterministic, portable, and resolved before semantic analysis. A module's private helper declarations must not become visible merely because the module is a transitive dependency.

The design does not introduce a package registry, dynamic loading, build scripts, or a stable binary module ABI.

## 1. Syntax

### Selective local imports

The existing syntax remains supported:

```yl
from "./text.yl" import trim, split;
```

Selective imports may bind an imported declaration under a local alias:

```yl
from "./text.yl" import trim as trim_text;

fn int main() {
    let string cleaned = trim_text("  hello  ");
    print(cleaned);
    return 0;
}
```

The source name and local name are separate identities. Aliasing `trim` to `trim_text` must not also make `trim` visible in the importing module. Duplicate local names, including alias collisions with other imports or declarations, are errors.

### Target standard-library syntax

The target interface is:

```yl
import std.math;
import std.string as text;

from std.math import sqrt, clamp;
from std.string import trim as trim_text;

fn int main() {
    let float root = sqrt(25.0);
    let string cleaned = trim_text("  YLang  ");
    print(root, cleaned);
    return 0;
}
```

A whole-module import binds one namespace. A selective import binds only the named declarations. The default namespace for `import std.math;` is `math`; an explicit `as` changes that local namespace. These forms are a design target until their resolver, AST, semantic analysis, and code generation support is merged and tested.

### Local whole-module imports

The target local-file form is:

```yl
import "./utils/math.yl" as math;
from "./utils/text.yl" import trim as trim_text;
```

The old `from "path" import name;` form remains valid during migration.

## 2. Resolution rules

1. A source file is a module, identified by its canonical resolved path.
2. Relative paths resolve against the importing file, not the process working directory.
3. `std.<module>` resolves through the compiler configured standard-library root and does not depend on `YLANG_PATH`.
4. `YLANG_PATH` remains the search path for additional source libraries. Its path-list separator is platform-specific.
5. A canonical module is loaded once per compilation. Existing depth, count, and total-source limits remain in force.
6. Circular imports are rejected until a separate declaration/signature pass and well-defined initialization model exist.
7. Missing or unreadable modules are diagnosed at the import site with the importing file and source location.

Resolution must not search the flattened set of all loaded declarations for a name. A reference resolves to a declaration in the current module, an explicit selective import, or an explicitly imported namespace.

## 3. Module visibility and binding

- Every declaration belongs to exactly one module.
- Existing local selective imports expose only the requested top-level functions and globals.
- An alias changes only the local binding; it does not rename the declaration in its source module.
- Whole-module imports create one local namespace binding. Member lookup must be restricted to the target module.
- Transitive imports are not re-exported automatically.
- Duplicate local bindings and local declaration/import collisions are compiler errors.
- Imported modules cannot declare the program entry point `main()`.

The initial source-level module milestone may continue to emit one generated C translation unit. Module identity and visibility must nevertheless be resolved before code generation; generated C names are an internal implementation detail.

## 4. Standard-library organization

The standard library should gradually move toward module-oriented source files:

- `stdlib/math/`
- `stdlib/string/`
- `stdlib/io/`
- `stdlib/json/`
- `stdlib/fs/`
- `stdlib/collections/`
- `stdlib/time/`
- `stdlib/net/`

This is a target organization, not a requirement to move all current built-ins in one commit. Existing intrinsic operations may remain compiler/runtime-backed where needed for performance or platform integration. Public source-level signatures should be consistent regardless of whether their implementation is written in YLang or backed by C.

Do not remove current built-ins until equivalent modules, diagnostics, runtime behavior, packaging, and compatibility tests are in place.

## 5. Migration sequence

1. Add source-name/local-name separation and selective-import aliases; test functions and globals, duplicate aliases, and alias visibility.
2. Introduce an explicit module-import AST representation without changing existing selective imports.
3. Add local whole-module aliases and semantic resolution for qualified function calls.
4. Add a standard-library resolver for `std.*`, with an installed standard-library root independent of `YLANG_PATH`.
5. Move existing public APIs into coherent standard-library modules incrementally; preserve runtime intrinsics behind those APIs as needed.
6. Update the language specification, online book, editor grammars, examples, installation layouts, and cross-platform CI together.

Each step should be reviewable and testable independently. Do not combine this work with generic types, cyclic imports, package downloads, dynamic linking, or a new binary ABI.

## 6. Acceptance tests

- Existing single-file and existing local-import programs remain unchanged.
- A selective import alias calls the original function and reads an aliased global.
- The original imported spelling is not visible after aliasing.
- Duplicate aliases and alias/local declaration collisions are rejected before backend compilation.
- Nested and repeated imports preserve canonical module identity.
- Whole-module imports resolve qualified calls only within the selected module.
- `std.*` imports work from both a source checkout and an installed compiler without `YLANG_PATH`.
- Unknown modules, missing symbols, cycles, and duplicate bindings have stable diagnostics with correct source locations.
- GCC, Clang, sanitizers, Windows smoke tests, Nix builds, editor grammar tests, and package-install tests pass on the exact candidate commit.

## 7. Non-goals

This design does not promise a package registry, dependency version solver, dynamic module loading, cyclic module initialization, binary ABI stability, general re-export semantics, or an automatic C/C++ header import mechanism.
