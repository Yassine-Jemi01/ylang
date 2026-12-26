# Program Structure

A YLang source file uses the `.yl` extension. YLang 2.4.0 uses explicit types, return-type-first function declarations, and immutable local bindings by default. This chapter introduces the syntax used in new programs.

## A complete program

```ylang
const LIMIT: int = 100;

fn int add(left: int, right: int) {
    return left + right;
}

fn int main() {
    let start: int = 40;
    mut answer: int = add(start, 2);

    if (answer < LIMIT) {
        print("YLang 2.4:", answer);
    }
    return 0;
}
```

A function is declared as `fn ReturnType name(...)`. Parameter types follow parameter names. The entry point is normally `fn int main()` or `fn void main()`.

## Variables, mutability, and constants

```ylang
let name: string = "YLang";  // immutable binding
mut score: int = 10;         // reassignable binding
const MAX_SCORE: int = 100;  // compile-time constant

score = score + 1;
```

- `let name: Type = value;` declares an immutable local.
- `mut name: Type = value;` declares a mutable local.
- `let mut name: Type = value;` is an equivalent mutable-local spelling.
- `const NAME: Type = value;` declares a compile-time constant.
- Local variables require explicit types; local type inference is not provided.
- A local must be initialized on every path before it is read.

The older 2.3 forms such as `let int score = 10;` remain accepted for migration, but are not the syntax to use in new examples or programs.

## Functions

```ylang
fn bool is_positive(value: int) {
    return value > 0;
}

fn void greet(name: string) {
    print("Hello", name);
}
```

The return type appears immediately after `fn`, before the function name. Use `void` when a function does not return a value. Function overloading is not supported.

## Conditions

```ylang
if (score >= 90) {
    print("Excellent");
} else if (score >= 50) {
    print("Passed");
} else {
    print("Try again");
}
```

Conditions must evaluate to `bool`. Use `&&` and `||` for short-circuit boolean operations, or their word aliases `and` and `or`.

For a detailed explanation of boolean expressions, comparisons, and branch selection, continue to [Conditions and Boolean Logic](conditions.md).

## Loops

YLang supports `while`, C-style `for`, and unconditional `loop()`:

```ylang
fn int main() {
    mut count: int = 0;
    while (count < 3) {
        print(count);
        count++;
    }

    for (mut index: int = 0; index < 3; index++) {
        print(index);
    }

    loop() {
        break;
    }
    return 0;
}
```

Use `break` to leave the nearest loop or `switch`. Use `continue` to skip to the next iteration of the nearest enclosing loop.

## Switch and match

For a full walkthrough of selector types, case labels, arm behavior, and the difference between `switch` and exhaustive `match`, continue to [Choosing Between Cases: switch and match](switch-and-match.md).

Use `switch` for supported integer or unit-enum selectors. Each arm is independent and does not fall through automatically:

```ylang
switch (choice) {
    case 1:
        print("first");
        break;
    case 2:
        print("second");
        break;
    default:
        print("other");
}
```

The selector is evaluated once. Case labels must be compile-time constants of the selector type. Duplicate cases are rejected. `default` is optional. `switch` does not require exhaustive coverage.

Unit enums can also be handled with exhaustive `match`; every declared variant must appear exactly once. See [Enums and Matching](reference/ENUMS.md) for the full contract.

## Arrays and user-defined data

For a detailed guide to declaration, indexing, mutation, bounds checks, and the difference from owned dynamic arrays, continue to [Fixed-Size Arrays](fixed-size-arrays.md).

Fixed-size arrays use the element-type-before-name syntax and infer their length from the initializer:

```ylang
let int scores[] = [10, 20, 30];
mut int samples[] = [4, 8, 12];
samples[1] = 9;
print(scores[0], samples[1]);
```

This array declaration form is an intentional exception to the name-first scalar syntax. Array indexing is bounds-checked at runtime.

YLang 2.4.0 also includes structs, unit enums, tuples, `owned_string`, lexical references, typed raw pointers, and a limited `Array<int>` API. These features have specific backend and ownership restrictions. Continue to [Structs](reference/STRUCTS.md), [Enums and Matching](reference/ENUMS.md), [Ownership and Borrowing](reference/OWNERSHIP-AND-BORROWING.md), and [Typed Raw Pointers](reference/POINTERS-AND-COMPOSITION.md).

## Continue learning

- [Types and Explicit Conversions](types.md)
- [Functions: Defining, Calling, and Returning Values](functions.md)
- [Modules and Imports](modules.md)
- [Terminal Input and Output](terminal-input.md)
- [Complete Language Specification](reference/language-spec.md)
