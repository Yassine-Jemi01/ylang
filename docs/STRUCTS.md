# Structs — YLang 2.4 C-backend subset

YLang's current struct milestone supports named fields with explicit types, positional construction, field reads, passing structs to functions, returning structs, and assignment between values of the same struct type.

```yl
struct Point {
    int x;
    int y;
}

function shift(Point p, int dx) -> Point {
    return Point(p.x + dx, p.y);
}

function main() -> int {
    let Point p = shift(Point(2, 7), 3);
    print(p.x, ",", p.y);
    return 0;
}
```

## Current limits

- Declare a struct before using it; its fields must have valid non-void types.
- Construct with positional arguments in declaration order: `Point(2, 7)`.
- Field reads and assignments are supported for named mutable struct variables, including chained access through nested structs, for example `p.x = 10;` or `hero.pos.x = 10;`. The final field type is checked, and the root variable must be mutable.
- No recursive by-value fields, methods, inheritance, generic structs, field defaults, or named constructor arguments.
- The C backend supports structs; NASM parity has not been established.
- The documented C-backend struct subset is promoted for the YLang 2.4 development scope, with its exact limits listed above. It remains outside the stable 2.3 compatibility contract; NASM parity and unsupported struct features are not implied. See the [2.4 completion roadmap](ROADMAP-2.4.0.md) for the release gate.

See [YLang 2.0 design](YLANG-2.0-DESIGN.md).
