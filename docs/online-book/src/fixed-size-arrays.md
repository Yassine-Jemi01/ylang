# Fixed-Size Arrays: Working with Groups of Values

A single variable stores one value. Many programs need a related group of values: the scores from several rounds, temperatures recorded during a day, or the names in a small table. A fixed-size array stores that group under one name and lets the program access each element by its position.

YLang 2.4 has two different array facilities. This chapter teaches **fixed-size arrays** first. They are declared with an initializer, their length does not change, and their elements are accessed with square brackets. The separate owned `Array<int>` API is dynamic and move-only; it is not the same feature.

## Why use an array?

Without an array, three scores might need three unrelated variables:

```ylang
let first_score: int = 12;
let second_score: int = 18;
let third_score: int = 15;

print(first_score);
print(second_score);
print(third_score);
```

The values belong together, but the program has no single name for the collection. An array groups them:

```ylang
let int scores[] = [12, 18, 15];
```

Now `scores` names the whole group, while an index selects one element.

## The declaration form

Fixed-size arrays use a special declaration form:

```ylang
let int scores[] = [12, 18, 15];
```

Read each part:

- `let` declares the array binding.
- `int` is the element type: every element must be an integer.
- `scores` is the array name.
- `[]` marks an array declarator.
- `=` introduces the initializer.
- `[12, 18, 15]` is the array literal containing the initial elements.
- `; ` ends the declaration.

Unlike a scalar declaration such as `let score: int = 12;`, the fixed-array form puts the element type before the name. Keep this difference in mind; it is intentional.

The initializer determines the array length. This declaration creates an array of three integers:

```ylang
let int values[] = [4, 8, 12];
```

The declaration must have an array-literal initializer. A scalar initializer is not valid, and the array cannot be left uninitialized.

## Read an element: indexes start at zero

An array index is the position of an element. YLang starts indexing at **zero**:

```ylang
let int values[] = [4, 8, 12];

print(values[0]); // 4
print(values[1]); // 8
print(values[2]); // 12
```

For an array with three elements, the valid indexes are `0`, `1`, and `2`. In general, an array of length `n` has valid indexes from `0` through `n - 1`.

The expression `values[1]` means “the element at index 1.” It does not mean “the first element.” The first element is `values[0]`.

## A complete program

Save this as `scores.yl`:

```ylang
fn int main() {
    let int scores[] = [12, 18, 15];

    print("First:", scores[0]);
    print("Second:", scores[1]);
    print("Third:", scores[2]);

    return 0;
}
```

Expected output:

```text
First: 12
Second: 18
Third: 15
```

Trace the program:

1. The array literal contains three integer values.
2. The declaration creates `scores` with those three elements.
3. `scores[0]` reads the first element, which is `12`.
4. `scores[1]` reads the second element, which is `18`.
5. `scores[2]` reads the third element, which is `15`.
6. The program returns `0`.

## Change an element

An array binding that is declared mutable can have one of its elements reassigned:

```ylang
fn int main() {
    let mut int scores[] = [12, 18, 15];

    scores[1] = 20;
    print(scores[1]);

    return 0;
}
```

Expected output:

```text
20
```

The `mut` belongs in the declaration. It allows the program to change an element through this binding. Without a mutable declaration, attempting to change an element is rejected.

Changing an element is not the same as changing the array's length. The array remains three elements long.

## Every element must have the same type

A fixed-size array is homogeneous: all elements must have the same type.

```ylang
let int valid[] = [10, 20, 30];
let float measurements[] = [1.5, 2.0, 3.25];
```

The following kind of initializer is invalid because it mixes an integer and a float:

```ylang
// Invalid: the elements do not all have one type.
let int mixed[] = [10, 2.5, 30];
```

YLang does not silently convert an element to make a mixed array fit. Convert values explicitly before constructing an array, and make sure the declared element type matches every value.

## The length is fixed

The length comes from the initializer and cannot be changed while the program runs. You can update an existing element, but you cannot append another element or remove one from a fixed-size array.

YLang also supports an explicit length in an array type annotation:

```ylang
fn int main() {
    let values: int[3] = [10, 20, 30];
    print(values[0], values[2]);
    return 0;
}
```

When an explicit length is written, it must agree with the initializer. A mismatch is rejected by the compiler.

## Bounds checking

YLang checks every fixed-array access at runtime. An index outside the valid range does not silently read unrelated memory.

For example, this program has three elements, so index `3` is invalid:

```ylang
fn int main() {
    let int values[] = [1, 2, 3];
    print(values[3]);
    return 0;
}
```

The program terminates with runtime status `70` and reports an array-index-out-of-bounds failure. This is a runtime failure, not a compile-time error: the compiler can accept an index expression whose value is only known when the program runs.

Check the index before using it when its value comes from input or calculation:

```ylang
fn int main() {
    let int values[] = [10, 20, 30];
    let index: int = 1;

    if (index >= 0 and index < 3) {
        print(values[index]);
    } else {
        print("Index is outside the array");
    }

    return 0;
}
```

The condition checks both boundaries. The upper comparison is strict because index `3` is already outside a three-element array.

## Fixed-size arrays are not dynamic arrays

The word “array” can refer to two different YLang 2.4 features. Keep their rules separate:

| Feature | Fixed-size array | Owned dynamic array |
|---|---|---|
| Element types | Declared homogeneous element type | `int` only |
| Declaration | `let int values[] = [...];` | `mut values: Array<int> = array.new(...);` |
| Length | Determined by initializer | Can change with `push` or `resize` |
| Element access | `values[index]` | `array.get(values, index)` |
| Ownership | Ordinary fixed-array storage | Move-only owned handle |
| Backend | Standard array support | C-backend-only subset |

The dynamic API has its own rules: use `move(values)` to transfer its owner, call `array.free(values)` for early release, and do not use bracket indexing with `Array<int>`. See the [Types chapter](types.md) and the [complete language specification](reference/language-spec.md) before using that separate API.

## What fixed-size arrays do not support

The YLang 2.4 fixed-array subset has deliberate limits:

- Arrays must be initialized when declared and must contain at least one element.
- Every element must have the same type.
- The length cannot change at runtime.
- `const` arrays are not supported.
- Nested arrays are not supported.
- Whole-array assignment and returning arrays from functions are not supported.
- Use the documented array parameter form when passing an array to a function; an array is not an ordinary scalar value.

These limits are important. Do not assume that operations available on a dynamic collection or in another language are available on a fixed-size YLang array.

## Common mistakes

**Starting at index one**

The first element is `values[0]`, not `values[1]`. Index one is the second element.

**Using the length as an index**

For three elements, the length is `3`, but the final valid index is `2`. The length itself is not a valid index.

**Mixing element types**

An array literal must contain elements of one matching type. Convert explicitly rather than expecting implicit promotion.

**Trying to grow the array**

Fixed-size arrays cannot grow. If the number of elements must change, investigate the separate `Array<int>` API and its ownership rules.

**Using scalar declaration syntax**

The fixed-size declarator uses `let int values[]`, not the scalar form `let values: int`.

## One integrated exercise: weekly temperatures

Write a program named `weekly_temperatures.yl` that stores and reports seven daily temperatures.

Requirements:

1. Declare a mutable fixed-size integer array named `temperatures` with these initial values: `[18, 20, 19, 22, 21, 17, 16]`.
2. Change the value at index `3` to `23`.
3. Print the first day's temperature using index `0`.
4. Print the updated fourth day's temperature using index `3`.
5. Print the seventh day's temperature using index `6`.
6. Do not use a dynamic `Array<int>`, a loop, or a second array.
7. Return `0` from `main`.

Expected output:

```text
First day: 18
Fourth day: 23
Seventh day: 16
```

Acceptance checklist:

- The declaration contains exactly seven integer elements.
- The array binding is mutable.
- The program updates the fourth element through index `3`.
- The program reads the first and last elements with indexes `0` and `6`.
- It compiles and prints exactly the three required lines.

## Summary

- A fixed-size array groups multiple values of one element type under one name.
- Its declaration uses the element-type-before-name form and an array-literal initializer.
- The initializer determines the length; an explicit length must match it.
- Indexing starts at zero, and every access is checked at runtime.
- Use a mutable array declaration when an element must be changed.
- Fixed-size arrays do not grow. The owned `Array<int>` API is a separate, move-only C-backend feature.

Next, continue to [Functions](functions.md) to learn how reusable operations organize a program, or review the [complete language specification](reference/language-spec.md) for array parameter and ABI details.
