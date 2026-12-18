# Modern Imports and Module System

**Status in YLang 2.4.0:** selective imports, selective aliases, whole-module imports, module aliases, and source standard-library modules are implemented and shipped. The C17 backend is the supported compilation path; platform-specific native dependencies remain subject to the platform guide.

## 1. Import syntax

Selective imports:

```yl
from "./text.yl" import trim, split;
from std.math import sqrt, clamp;
from std.string import length as text_length;
```

Whole-module imports:

```yl
import std.math;
import std.math as maths;
import "./utils/math.yl" as local_math;

fn int main() {
    let float a = math.sqrt(25.0);
    let float b = maths.sqrt(81.0);
    let float c = local_math.sqrt(16.0);
    let text_size: int = text_length("YLang");
    print(a, b, c, text_size);
    return 0;
}
```

With no explicit alias, `import std.math;` binds the local name `math`. A quoted file path defaults to its basename without `.yl`. An `as` clause overrides either default.

In selective imports, source and local names are distinct. Importing `sqrt as root` exposes `root`, not both names. The word `as` is contextual within import declarations and is not a generally reserved keyword.

## 2. Initial standard library

The initial standard-library source modules wrap APIs already present in YLang's compiler/runtime:

| Module | Initial API coverage |
|---|---|
| `std.math` | Trigonometry, exponentials, rounding, min/max, hypot, clamp |
| `std.random` | Seeded pseudo-random integers, floats, and booleans |
| `std.string` | Length, ownership conversion, search, concatenation, replacement, case conversion, integer parsing |
| `std.io` | Text input/output, file read/write, atomic writes, error access |
| `std.path` | Existence, basename, extension |
| `std.fs` | File existence and text read/write convenience functions |
| `std.json` | Parse, stringify, pretty, object/array builders, accessors, validation |
| `std.http` | Synchronous and asynchronous HTTP helpers |
| `std.env` | Environment variable lookup |
| `std.terminal` | Prompted input and terminal output helpers |
| `std.binary` | Byte I/O, endian helpers, synchronous streams, dynamic byte buffers |
| `std.image` | Open a path with the operating system's default application |
| `std.gui`, `std.game2d` | Optional SDL2 window, input, drawing, and Game2D helpers |
| `std.voice` | Optional SDL2_mixer playback and stream lifecycle helpers |
| `std.ansi` | String-returning ANSI styles, colors, cursor, and screen sequences; no TUI initialization |

These modules are source-level façades. Operations requiring OS or library integration may still be implemented by C runtime functions internally. The public YLang interface does not expose C symbols.

## 3. Resolution

1. A source file is a module, identified by its canonical resolved path.
2. `std.<module>` maps to `stdlib/<module>.yl` in a source checkout, or `share/ylang/stdlib/<module>.yl` in an installed distribution.
3. Standard-library lookup does not depend on `YLANG_PATH`.
4. Quoted relative imports resolve relative to the importing file.
5. `YLANG_PATH` remains the search path for external source modules, using the platform's conventional path-list separator.
6. A canonical module is loaded once per compilation. Existing module depth, module count, and total-source limits remain.
7. Circular imports are rejected.

## 4. Visibility and binding

- Every declaration belongs to exactly one module.
- Selective imports expose only the selected declarations.
- A module import binds one namespace; qualified function calls resolve only within the selected module.
- Aliases do not rename declarations in their defining module.
- Transitive imports are not re-exported automatically.
- Duplicate aliases and collisions with local functions or globals are errors.
- Imported modules cannot define the program entry point `main()`.

The compiler may continue to emit one generated C translation unit. Module identity and visibility are resolved before code generation; generated C names remain implementation details.

## 5. Installation

`make install` installs the compiler and all top-level `.yl` standard-library modules to `$(PREFIX)/share/ylang/stdlib`. Source checkouts resolve modules from their repository `stdlib/` directory. Optional native GUI and Voice runtimes keep their separate installation requirements.

## 6. Compatibility and boundaries

Existing intrinsic operations remain available for compatibility. They are not removed merely because a source-level wrapper exists. The new modules create a consistent import interface while implementations can migrate incrementally.

YLang 2.4.0 does not include a package registry, dependency version solver, dynamic module loading, cyclic module initialization, stable binary module ABI, general re-export semantics, or automatic C/C++ header import.
