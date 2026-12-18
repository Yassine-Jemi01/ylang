# Types and Explicit Conversions

YLang is statically typed. A declaration states the type explicitly, and the compiler does not silently convert unrelated values. The examples in this chapter use the recommended YLang 2.4.0 syntax.

## Built-in types

| Type | Meaning |
|---|---|
| `int` | Signed 64-bit integer |
| `float` | 64-bit floating-point value |
| `bool` | Boolean value: `true` or `false` |
| `char` | One-byte, ASCII-oriented character |
| `chr` | One Unicode scalar value |
| `byte` / `u8` | Unsigned 8-bit integer |
| `string` | Non-owning C-string-style text value |
| `owned_string` | Tracked, owning text value in the C-backend subset |
| `void` | Function return type; not a variable type |

YLang 2.4 also provides `i8`, `i16`, `i32`, `i64`, `u16`, `u32`, and `u64`. Their ranges are checked; values do not silently wrap or narrow.

## Declare values

The variable name comes before its type. `let` creates an immutable local, while `mut` creates a local that may be reassigned. `const` declares a compile-time constant.

```ylang
const MAX_USERS: int = 100;

fn int main() {
    let count: int = 12;
    let ratio: float = 0.5;
    let enabled: bool = true;
    let title: string = "Learning YLang";
    mut score: int = 10;

    score = score + count;
    print(title, score, ratio, enabled, MAX_USERS);
    return 0;
}
```

Local declarations require an explicit type; local type inference is not part of this release. A value must be initialized on every path before it is read.

### Fixed-size array declaration exception

Fixed-size arrays retain their element-type-before-name declarator:

```ylang
let int scores[] = [10, 20, 30];
mut int samples[] = [4, 8, 12];
print(scores[0]);
samples[1] = 9;
```

The array size is inferred from the initializer. Array indices are checked at runtime. This syntax is intentionally different from scalar declarations such as `let score: int`.

## Explicit conversions

YLang does not implicitly convert between numeric types. Use the documented conversions:

- `to_float(integer)` converts an `int` to `float`.
- `to_int(value)` truncates a `float` toward zero. Non-finite or out-of-range values cause a runtime error.
- `to_string(value)` formats supported scalar values as text.
- `string.is_int(text)` checks whether the entire string is a valid signed decimal integer.
- `string.parse_int(text)` parses a valid signed decimal integer; invalid or out-of-range input causes a runtime error.

For fixed-width integers, use checked constructors such as `i16(value)`, `u32(value)`, or `byte(value)`. A negative value converted to an unsigned type, or a value outside the destination range, causes a runtime error rather than wrapping.

```ylang
fn int main() {
    let price: float = 12.9;
    let whole: int = to_int(price);
    let small: i16 = i16(whole);
    print(whole, small);
    return 0;
}
```

The value of `whole` is `12`: conversion truncates toward zero; it does not round to the nearest integer.

## Unicode: `char` and `chr`

`char` stores one byte and is ASCII-oriented. `chr` represents one Unicode scalar value from U+0000 through U+10FFFF, excluding surrogate code points.

- `std::chr(code)` validates an integer code point and returns a `chr`.
- `std::ord(value)` returns the integer code point for a `chr`.
- Printing a `chr` encodes it as UTF-8.
- String literals and f-string text support `\uNNNN` and `\UNNNNNNNN` escapes.

These conversions are compiler/runtime built-ins; they are not imported from a source module.

## Tuples

Tuples are positional, non-owning aggregates with 2–64 elements. They may be nested, passed to and returned from functions, stored in fixed-size arrays, and compared structurally when their elements are comparable.

```ylang
fn int sum_pair(pair: (int, int)) {
    return pair.0 + pair.1;
}

fn int main() {
    mut pair: (int, int) = (10, 20);
    pair.0 = 12;
    print(sum_pair(pair));
    return 0;
}
```

Access elements with numeric members such as `.0` and `.1`. An element may be changed only when the tuple is rooted in a mutable binding. Tuples containing borrowed values or owning storage (including `owned_string` and `Array<int>`) are rejected. Destructuring and aggregate drop glue are not supported.

## Ownership, references, and raw pointers

The C backend supports `owned_string` and deterministic cleanup. `string.own(text)` creates an owned copy; `move(value)` transfers ownership and makes the source binding unavailable until it is reinitialized.

```ylang
fn int main() {
    let original: string = "YLang";
    let first: owned_string = string.own(original);
    let second: owned_string = owned_string.concat(first, " 2.4");
    let transferred: owned_string = move(second);
    print(first, transferred);
    return 0;
}
```

The lexical reference subset supports `&T` shared references and `&mut T` exclusive references. It uses conservative lexical lifetimes: references cannot be returned or stored in globals or aggregates, and non-lexical lifetime inference is not implemented. See [Ownership and Borrowing](reference/OWNERSHIP-AND-BORROWING.md).

Typed raw pointers use `*T` and `*mut T`. The pointer API includes `ptr.address_of`, `ptr.address_of_mut`, `ptr.deref`, `ptr.write`, and `ptr.offset`. Dereference, write, and offset operations require an `unsafe { ... }` block. Raw pointers do not own storage and receive no automatic lifetime, bounds, alignment, provenance, or alias analysis. See [Typed Raw Pointers](reference/POINTERS-AND-COMPOSITION.md).

## Owned dynamic arrays

The dynamic array API in this release is limited to `Array<int>`; it is not generic `Array<T>` support.

```ylang
fn int main() {
    mut values: Array<int> = array.new(4);
    array.push(values, 12);
    array.push(values, 24);
    print(array.length(values));
    print(array.get(values, 1));
    array.free(values);
    return 0;
}
```

The available operations are `array.new`, `array.push`, `array.get`, `array.set`, `array.resize`, `array.length`, and `array.free`. The array is move-only; use `move(values)` to transfer it. Content-changing operations require a mutable owner. Invalid handles and out-of-range reads/writes are checked. Newly added elements from `resize` are zero-initialized. `Array<float>`, slices, nested dynamic arrays, aggregate fields, and `values[index]` indexing are not supported.

## Not implemented

`Option<T>`, `Result<T, E>`, general generics, traits, `impl` blocks, and a general-purpose dynamic collection system are not language features in YLang 2.4.0. See the [complete language specification](reference/language-spec.md) for the exact release contract.

## Practice

1. Declare an immutable integer and a mutable integer; reassign only the mutable one.
2. Convert a `float` to `int` and observe truncation toward zero.
3. Check a text value with `string.is_int` before calling `string.parse_int`.
4. Read a line with `terminal.read_line` and compare its `owned_string` type with a regular `string`.
