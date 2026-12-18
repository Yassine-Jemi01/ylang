# Types and Explicit Conversions

YLang declarations make types visible. The language does **not** silently convert arbitrary values between types. This makes the intended representation visible in the source and helps the compiler identify incompatible operations before the program runs.

The exact type grammar and supported operations are documented in the [Complete Language Specification](reference/language-spec.md). This chapter explains how to think about types and how to make conversions intentionally.

## Common built-in types

The common built-in types include:

- `int` for integer values.
- `float` for floating-point values.
- `bool` for boolean values.
- `char` for character values.
- `string` for text.

Choose a type based on the value's meaning, not only on what makes an assignment compile. For example, text that happens to contain digits is still text until you parse it into a numeric value. Similarly, a numeric result should not be treated as a string until it has been formatted.

## Declare values with their types

A declaration states the type at the point where a value is introduced:

```ylang
let int count = 12;
let float ratio = 0.5;
let bool enabled = true;
let const string label = "items";
```

These examples illustrate the purpose of typed declarations; use the specification and compiler to confirm the exact forms supported by the version you are using.

A type mismatch is not necessarily a compiler obstacle to work around. It may reveal that the program is mixing two different concepts. Before converting a value, ask whether the operation makes sense for the domain.

## Convert intentionally

Use explicit conversion functions when you need a different representation:

- `to_float(integer)` converts an integer to a floating-point value.
- `to_int(float)` truncates toward zero and reports a runtime error for non-finite or out-of-range values.
- `to_string(value)` formats supported scalar values as a string.
- `string.is_int(text)` checks whether the full text is a valid signed integer representation.
- `string.parse_int(text)` parses integer text with failure handling.

These functions make a conversion visible at the call site instead of hiding it inside an assignment or expression. Refer to the [Complete Language Specification](reference/language-spec.md) for the precise behavior and supported cases.

For example, when a program receives a string from a file or user input, do not assume it is a valid integer simply because it looks numeric. Validate or parse it using the documented API, and handle the failure path before using the result.

## Truncation and numeric boundaries

Converting a floating-point value to an integer can discard the fractional part. The documented `to_int` behavior truncates toward zero, so it is not the same as rounding to the nearest integer. A conversion can also fail for values that are non-finite or outside the supported integer range.

When a calculation depends on a boundary, test values around that boundary and handle runtime errors as specified. Avoid relying on accidental behavior from a particular C compiler or platform.

## Type errors are useful

When a value has the wrong type, use this process:

1. Read the entire compiler diagnostic, including its error code and source location.
2. Check the declared type of each value involved in the expression.
3. Decide whether the declaration is wrong or whether the expression is combining unrelated types.
4. If a conversion is semantically appropriate, use a documented conversion function explicitly.
5. Run `check` again, then build and test the corrected program.

Avoid adding a conversion merely to silence an error if it changes the meaning of the calculation.

## Owned dynamic arrays in the 2.4 development branch

YLang 2.4.0 includes a bounded C-backend `Array<int>` implementation. It is move-only and intentionally supports only integer elements.

    mut values: `Array<int>` = array.new(4);
    array.push(values, 12);
    array.push(values, 24);
    print(array.length(values));
    print(array.get(values, 1));
    array.free(values);

Use move(values) when transferring ownership to another binding, function parameter, or return value. Local arrays are released at scope exit. push, set, and resize require a mut binding. get checks bounds and terminates with status 70 for an invalid index; resize zero-initializes newly added elements. See the Complete Language Specification for the exact operations and current limits.

This is not generic `Array<T>` support. `Array<float>`, dynamic slices, nested dynamic arrays, array values in structs/tuples/globals, and array indexing with values[index] are not implemented. Use the C backend. This is a promoted but deliberately narrow release subset; it is not general `Array<T>` support.
## Not implemented in this release

`Option<T>` and `Result<T, E>` have design notes but are not implemented language constructs in the release documented here. Refer to [Option and Result Design](reference/OPTION-RESULT-DESIGN.md) for the proposal; do not use them as current syntax or assume that their proposed behavior is available.

## Practice

1. Declare an integer and convert it to a floating-point value using the documented function.
2. Convert a numeric value to a string for display.
3. Try parsing a valid integer string and an invalid one; observe how the documented API reports failure.
4. Test a floating-point value with a fractional part to understand truncation toward zero.

Use the compiler and specification together: the specification explains the intended contract, while a minimal test confirms how the current build behaves.

## YLang 2.4.0: fixed-width integers

The exact-width integer types are `i8`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32`, and `u64`. The existing `byte` type is an unsigned 8-bit alias. Values are range-checked when initialized, assigned, passed, or returned. Use explicit constructors such as `i16(value)`, `u32(value)`, or `byte(value)` for checked conversions. A negative value converted to an unsigned type, or a value too large for the destination, traps at runtime; conversions never silently wrap or narrow. Direct `u64` literals support the full unsigned 64-bit range.

The C backend also supports `&`, `|`, `^`, `~`, `<<`, and `>>`. Integer operands must match the documented type rules. Shift counts outside 0–63 trap; right shift of signed negative values is arithmetic. See the [complete language specification](reference/language-spec.md).

## Unicode scalar values

`char` remains a one-byte ASCII-oriented value. The distinct `chr` type represents a Unicode scalar value from U+0000 through U+10FFFF, excluding surrogate code points. Use `std::chr(code)` to validate and create a scalar, and `std::ord(value)` to retrieve its integer code point. Printing a `chr` emits UTF-8. Quoted strings and f-string literal segments support `\uNNNN` and `\UNNNNNNNN` escapes; invalid scalar values are rejected.

## Tuples

Tuples are non-owning positional aggregates. A tuple contains 2–64 elements, can be nested, passed to and returned from functions, stored in fixed arrays, and compared structurally when its elements are comparable. Access members with numeric positions such as `.0` and `.1`; update an element only when the tuple is rooted in a mutable binding. Tuples containing borrowed values or owning storage (including `owned_string` and `Array<int>`) are rejected. Destructuring and aggregate drop glue are not supported. See [the tuple section of the language specification](reference/language-spec.md).

## Ownership and references

The C backend supports `owned_string` values, explicit `move(value)` transfers, owning structs with direct or nested `owned_string` fields, and fixed-size local arrays of `owned_string`. Owners are released deterministically on scope exit and control-flow exits. The separate lexical reference subset supports `&T` shared references and `&mut T` exclusive references for local bindings, function parameters, synchronous calls, and tracked fields/elements. Lifetimes are lexical and conservative: references cannot be returned or stored in globals/aggregates, and non-lexical lifetime inference is not implemented. See [Ownership and Borrowing](reference/OWNERSHIP-AND-BORROWING.md).

Typed raw pointers use `*T` and `*mut T`. Address creation is restricted to named places and supported fields. `ptr.deref`, `ptr.write`, and `ptr.offset` require an `unsafe` block. Raw pointers do not own storage and do not receive automatic lifetime, bounds, alignment, provenance, or alias analysis. See [Typed Raw Pointers](reference/POINTERS-AND-COMPOSITION.md).

## Dynamic array limits

The owned dynamic array API is exactly `Array<int>` in this release: `array.new`, `array.push`, `array.get`, `array.set`, `array.resize`, `array.length`, and `array.free`. It is move-only, requires `mut` for content-changing operations, checks indices/capacity, and zero-initializes elements added by resize. It does not provide `Array<T>`, slices, nested dynamic arrays, aggregate fields, or indexing syntax such as `values[index]`.
