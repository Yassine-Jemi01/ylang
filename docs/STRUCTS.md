# Structs — YLang 2.4 C-backend subset

YLang supports named fields with explicit types, positional construction, nested field access, function parameters and returns, and assignment for structs that do not contain owned storage.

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

## Owning structs

A struct may contain direct `owned_string` fields or fields of another owning struct. The compiler generates recursive move and drop helpers for these types.

```yl
struct User {
    owned_string name;
    int id;
}

function make_user() -> User {
    let owned_string name = string.own("Ada");
    return User(move(name), 42);
}

function main() -> int {
    let User user = make_user();
    print(user.id, user.name);
    return 0;
}
```

An owning struct has one owner. Construct its owning fields from fresh owned expressions or transfer named owners with `move(name)`. Passing an owning struct by value transfers ownership; returning a named local also requires `return move(name)`. Fields are released recursively in reverse declaration order at scope exit and on `return`, `break`, and `continue`. Reading an owning field is a borrowed view. Replacing a direct `owned_string` field releases its previous value before installing the new owner.

## Current limits

- Declare a struct before using it; its fields must have valid non-void types.
- Construct with positional arguments in declaration order, for example `Point(2, 7)`.
- Field reads and assignments are supported for named mutable struct variables, including chained access through nested structs. The root variable must be mutable.
- Owning structs cannot be shallow-copied, assigned wholesale, or partially moved by extracting an owned field. Use `move(name)` to transfer the whole struct.
- Fixed-size arrays of owning structs, tuples containing owned values, global owning structs, dynamic-array fields, and arrays of owning struct parameters remain unsupported.
- Non-owning structs retain ordinary value assignment. Recursive by-value fields, methods, inheritance, generic structs, field defaults, and named constructor arguments are not part of this subset.
- Ownership and cleanup for structs are supported by the C backend; other backends are not claimed.
- This feature is part of the YLang 2.4 development scope and remains outside the stable 2.3 compatibility contract. See the [2.4 completion roadmap](ROADMAP-2.4.0.md).

See [YLang 2.0 design](YLANG-2.0-DESIGN.md).
