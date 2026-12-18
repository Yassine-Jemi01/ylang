# Functions and Modules

Functions divide a program into named operations. Imports let one source file use declarations from another `.yl` file. The examples here use the recommended YLang 2.4.0 syntax.

## Function declarations

```ylang
fn int answer() {
    return 42;
}

fn int main() {
    print(answer());
    return 0;
}
```

The general form is `fn ReturnType name(parameter: Type, ...)`. The return type comes before the function name; each parameter's type follows its name. Use `void` for a function with no return value.

## Import a local module

Given a sibling file named `math_tools.yl`:

```ylang
fn int answer() {
    return 42;
}
```

A second file can import and call that function:

```ylang
from "./math_tools.yl" import answer;

fn int main() {
    print(answer());
    return 0;
}
```

Relative paths are resolved from the file containing the import, not from the terminal's current working directory.

## Import forms

YLang 2.4.0 supports selective imports, aliases, and whole-module namespaces:

```ylang
from "./text.yl" import trim, split;
from std.math import sqrt, clamp;
from std.string import length as text_length;

import std.math;
import std.math as maths;
import "./utils/math.yl" as local_math;

fn int main() {
    let a: float = math.sqrt(25.0);
    let b: float = maths.sqrt(81.0);
    let c: float = local_math.sqrt(16.0);
    let cleaned: int = text_length("  hello  ");
    print(a, b, c, cleaned);
    return 0;
}
```

Without an explicit alias, `import std.math;` binds the namespace name `math`. A quoted path defaults to its basename without `.yl`; `as` changes that local name. In a selective import, `trim as trim_text` exposes only `trim_text`. The word `as` is contextual to import declarations.

## Module resolution and visibility

- `std.<name>` resolves to the shipped `stdlib/<name>.yl` module or its installed equivalent. Standard-library lookup does not depend on `YLANG_PATH`.
- Quoted relative paths resolve from the importing file.
- `YLANG_PATH` adds external source-module directories and uses the platform's path-list separator.
- Each canonical module is loaded once. Circular imports, missing files or names, duplicate aliases, and collisions with local declarations are rejected.
- Selective imports expose only selected declarations; whole-module imports expose a namespace. Transitive imports are not automatically re-exported.
- Imported modules cannot define the program entry point `main()`.

The module system is not a package manager: it does not download dependencies or resolve package versions.

## Native C functions (FFI)

The current FFI declaration is a deliberately retained legacy grammar:

```ylang
extern "C" function native_add(int left, int right) -> int;

fn int main() {
    let result: int = native_add(20, 22);
    return result;
}
```

Do not rewrite the external declaration as an ordinary `fn` declaration: the `extern "C" function ... -> ...;` form is the documented FFI syntax in 2.4.0. It supports a restricted import-only C ABI. Link native libraries explicitly with `--link-dir PATH` and `--link-lib NAME`. C exports, generated headers, structs, callbacks, variadic functions, and Rust-native types are not supported. See the [FFI contract](reference/FFI-SPEC.md).

## Troubleshooting

- **The imported file cannot be found:** verify the relative path from the importing source file.
- **The imported function is unknown:** check the function name and selective import list.
- **A cycle is reported:** restructure the modules so the dependency graph is not circular.
- **An alias conflicts with a local declaration:** rename the alias or local binding.
- **A module form is rejected:** read the [Module System reference](reference/MODULE-SYSTEM-SPEC.md).

## Practice

Create a second `.yl` file containing one small function. Import it from your entry-point file, run `ylang check`, then build and run the program. Change the imported function's name deliberately and inspect the diagnostic.
