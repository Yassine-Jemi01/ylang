# Program Structure

A YLang source file uses the `.yl` extension. The language makes types visible in declarations and function signatures, and most command-line programs define a `main` function that returns an integer status.

This chapter introduces the pieces that appear in many programs: functions, local variables, constants, expressions, control flow, and user-defined data. For exact grammar and compiler-specific restrictions, use the [Complete Language Specification](reference/language-spec.md).

## A complete small program

```ylang
fn int add(left: int, right: int) {
    return left + right;
}

fn int main() {
    let total: int = add(20, 22);
    print(total);
    return 0;
}
```

The first function accepts two integer parameters and returns their sum. The `main` function calls it, stores the returned value, prints it, and returns a status code. Breaking behavior into small functions makes it easier to name the purpose of each operation and test it separately.

## Functions and signatures

A function declaration includes its name, parameter list, return type, and body:

```ylang
fn bool is_positive(value: int) {
    return value > 0;
}
```

The parameter's type describes what the function expects. The return type after `->` describes the value callers receive. When changing a function signature, check every call site: callers must pass compatible arguments and use the returned value correctly.

Use the compiler to confirm the exact syntax accepted by your version. Do not assume that a feature from C, Python, Rust, or another language is available merely because its syntax looks familiar.

## Local variables

A mutable local uses an explicit `mut` declaration:

```ylang
mut score: int = 10;
score = score + 1;
```

The declared type is `int`; the next statement reads the current value, adds one, and assigns the result back to the same binding. A plain `let` binding is immutable; use `mut` only when reassignment is required.

A compile-time constant uses `const`:

```ylang
const language: string = "YLang";
```

Initialize a local before reading it. A constant cannot be reassigned after its declaration. Prefer constants when a value should not change, because this communicates intent to readers and prevents accidental reassignment.

## Expressions and statements

An expression computes a value. Examples include an integer literal such as `42`, a variable name such as `score`, and an arithmetic expression such as `score + 1`. A statement performs an action, such as declaring a variable, assigning a value, calling a function, or returning from a function.

Keep expressions small while learning. If a diagnostic points to a long expression, split the calculation into named intermediate values; that makes the types and the source of a mismatch easier to see.

## Control flow

Conditional statements and loops let a function choose and repeat work. A condition should have the type required by the language, and expressions in the body must obey the same type and initialization rules as expressions elsewhere.

When learning a control-flow construct:

1. Start with the smallest program that uses it.
2. Check the program before adding more behavior.
3. Try a boundary case, such as a condition that is false immediately.
4. Inspect the output and any diagnostic rather than guessing what the construct means.

Consult the [Complete Language Specification](reference/language-spec.md) for the supported grammar and exact restrictions.

## Switch statements

Use `switch` when one integer or unit-enum value selects one independent branch:

```ylang
fn int describe(choice: int) {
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
    return 0;
}
```

The selector is evaluated once. Integer labels must be compile-time constant expressions that fit the selector type; enum labels must belong to the selector's enum. Duplicate case values and duplicate `default` labels are errors. The compiler ends each arm automatically, so there is no implicit fallthrough. `default` is optional; an unmatched value executes no arm. `break` exits the nearest loop or switch, while `continue` still requires and targets the nearest enclosing loop. Unlike `match`, `switch` does not require exhaustive coverage. Supported selectors are `int`, `byte`, `i8`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32`, and declared unit enums; `u64`, `bool`, floats, `char`, and `chr` are rejected.

Consult the [Complete Language Specification](reference/language-spec.md) for the complete contract and compiler diagnostics.

## User-defined data

YLang 2.x includes experimental structs and unit enums. Structs group named fields into a single value; enums represent one of a declared set of variants. These features are useful for modeling small domains, but their limits and backend support are not the same as Rust's.

Continue to [Structs](reference/STRUCTS.md) and [Enums and Matching](reference/ENUMS.md) for the actual contracts. In particular, verify support for a feature in the backend and platform you plan to use instead of assuming every accepted construct is portable.

## Common mistakes

- **Missing a declaration:** declare a local before using its name.
- **Wrong type:** compare the declared type with the expression's type and use only documented explicit conversions.
- **Reassigning a constant:** use a mutable declaration if the value genuinely needs to change.
- **Assuming familiar syntax:** check the language specification for the exact form accepted by YLang.
- **Treating a design proposal as shipped:** proposals and roadmaps describe intent; the implementation and release documentation define current support.

## Practice

1. Change the example so that `add` adds different integer values, then check and run it.
2. Add a constant string describing the result and print it alongside the total.
3. Deliberately assign a value of the wrong type, read the complete compiler diagnostic, and then correct the declaration or expression.

After these exercises, continue to [Types and Explicit Conversions](types.md).

## The 2.4 declaration and function syntax

New YLang code should use the return type before the function name and put each parameter's type after its name:

```ylang
fn int multiply(left: int, right: int) {
    return left * right;
}

fn void greet(name: string) {
    print("Hello", name);
}
```

Use `let name: Type` for an immutable local, `mut name: Type` (or `let mut name: Type`) for a mutable local, and `const NAME: Type` for a compile-time constant. Local variables require explicit type annotations; the compiler does not infer local types. The older `function name(Type value) -> Type` and `let Type name` forms remain accepted for migration compatibility, but are not the recommended 2.4 style.

## Fixed-width integers, Unicode, and bitwise operations

In addition to `int`, YLang 2.4 provides `i8`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32`, `u64`, and the `byte` alias. Conversions between integer types are explicit and checked; they trap rather than silently wrap or narrow. `char` remains one byte, while `chr` represents one Unicode scalar value and prints as UTF-8.

The integer operators `&`, `|`, `^`, `~`, `<<`, and `>>` are supported by the C backend. Operands must have compatible integer types; shift counts are checked. See [Types and Explicit Conversions](types.md) and the [complete specification](reference/language-spec.md).

## Enums, match, and switch

YLang 2.4 supports unit enums and exhaustive `match`. Every enum variant must appear exactly once in a match. Payload variants are not part of this release.

```ylang
enum Direction { North, East, South, West }

fn void describe(direction: Direction) {
    match (direction) {
        Direction.North -> { print("north"); }
        Direction.East -> { print("east"); }
        Direction.South -> { print("south"); }
        Direction.West -> { print("west"); }
    }
}
```

Use `switch` for supported integer and unit-enum selectors when exhaustive coverage is not required. Its arms do not fall through, and `break` exits the nearest loop or switch. See [Enums and Matching](reference/ENUMS.md).

## Aggregates and memory

The release supports fixed-size arrays, structs, non-owning tuples, and a narrow move-only `Array<int>` API. `owned_string` and owning structs use explicit `move(value)` transfers and deterministic C-backend cleanup. Local `&T` and `&mut T` references are checked conservatively with lexical scopes; returned or stored references and non-lexical lifetime inference are not supported.

Typed raw pointers use `*T` and `*mut T`. Pointer dereference, write, and offset operations must be inside `unsafe { ... }`. Raw pointers do not keep their source alive and receive no automatic bounds, provenance, alignment, aliasing, or lifetime analysis. Read the [ownership contract](reference/OWNERSHIP-AND-BORROWING.md) and [pointer reference](reference/POINTERS-AND-COMPOSITION.md) before using them.

## Imports and native libraries

Use `import std.math;`, `import std.math as maths;`, or `from std.string import trim;` for standard-library imports; quoted relative paths import project modules. Imports are resolved by the compiler and are not a package registry. The partial `extern "C" fn ...;` boundary allows supported C ABI imports with explicit `--link-dir` and `--link-lib` build options; it does not export YLang functions to C. See the [module reference](reference/MODULE-SYSTEM-SPEC.md) and [FFI contract](reference/FFI-SPEC.md).
