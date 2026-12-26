# Choosing Between Cases: switch and match

A program often needs to choose one action from several alternatives. A chain of `if / else if` statements can do that, but when one value is compared against a list of fixed alternatives, a selection statement is easier to scan.

YLang 2.4 has two related tools:

- `switch` selects among supported integer values or unit-enum variants. It is a C-like statement with `case` labels.
- `match` handles unit enums and requires every declared variant to be covered.

They are not interchangeable. This chapter explains the choice and the exact limits of each construct.

## Start with the problem

Imagine a small menu. The user has already selected an integer option, and the program must print the matching action.

With conditions, the comparisons repeat the name of the variable:

```ylang
if (choice == 1) {
    print("New game");
} else if (choice == 2) {
    print("Load game");
} else if (choice == 3) {
    print("Settings");
} else {
    print("Unknown option");
}
```

This is valid when each condition expresses a useful test. But every branch here asks the same question in a different way: which fixed value does `choice` contain? `switch` expresses that structure directly.

## The shape of a switch

```ylang
switch (choice) {
    case 1:
        print("New game");
        break;
    case 2:
        print("Load game");
        break;
    case 3:
        print("Settings");
        break;
    default:
        print("Unknown option");
}
```

Read the structure from the outside in:

- `switch` begins the selection statement.
- The expression in parentheses is the **selector**. Here, it is `choice`.
- `case 1:` introduces an arm for the value `1`. The colon ends the label.
- The statements below the label belong to that arm.
- `break;` exits the nearest enclosing loop or switch.
- `default:` introduces the arm used when no case matches. It is optional.

The braces delimit the switch body. Each arm is its own scope, so declarations inside one arm do not become declarations in another arm.

## A complete program

Save this as `menu.yl`:

```ylang
fn int main() {
    let choice: int = 2;

    switch (choice) {
        case 1:
            print("New game");
            break;
        case 2:
            print("Load game");
            break;
        case 3:
            print("Settings");
            break;
        default:
            print("Unknown option");
    }

    return 0;
}
```

Expected output:

```text
Load game
```

Trace the execution:

1. `choice` is initialized with the integer value `2`.
2. The selector expression is evaluated once.
3. The compiler compares that value with the case labels.
4. `case 2` matches, so its statements execute.
5. The switch finishes; the other arms do not run.
6. `return 0;` returns from `main`.

Changing `choice` to `3` selects the settings arm. Changing it to `9` selects `default`.

## What happens after an arm?

YLang does **not** fall through from one arm into the next. Each arm is independent, and the compiler inserts an exit after an arm. You do not need to add a `break;` merely to prevent execution from continuing into the next case.

The examples keep `break;` because it makes the intended exit explicit and is familiar in C-like code. It exits the nearest enclosing loop or switch. In nested code, that means the nearest one—not every surrounding construct.

`continue;` is different: it targets the nearest enclosing loop. It does not mean “continue with the next switch arm.”

## Which selector types are supported?

The YLang 2.4 `switch` selector supports:

- `int`
- `byte`
- `i8`, `i16`, `i32`, `i64`
- `u8`

It also supports declared **unit enums**. A unit enum has named variants without attached data.

The selector does not support `u64`, `bool`, `float`, `char`, or `chr`. Do not assume that every type that can be compared with `==` can also be used in `switch`.

## Case labels are constants

An integer case label must be a compile-time integer constant expression that fits the selector's type. A variable whose value happens to be known at runtime is not a case label.

```ylang
const FIRST: int = 1;
const SECOND: int = 2;

fn int main() {
    let choice: int = 2;
    switch (choice) {
        case FIRST:
            print("first");
            break;
        case SECOND:
            print("second");
            break;
    }
    return 0;
}
```

The compiler rejects duplicate case values and more than one `default` label. It also checks that labels are compatible with the selector: an integer selector needs integer constant labels, while an enum selector needs variants of that exact enum type.

Because `default` is optional, a switch may have no matching arm. In that situation, no arm executes and control continues after the switch. A switch is not required to cover every possible integer value.

## Using switch with a unit enum

Enums are useful when a value represents one choice from a named set. They also prevent unrelated categories from being mixed accidentally.

```ylang
enum Direction { North, East, South, West }

fn int main() {
    let facing: Direction = Direction.East;

    switch (facing) {
        case Direction.North:
            print("Move north");
            break;
        case Direction.East:
            print("Move east");
            break;
        case Direction.South:
            print("Move south");
            break;
        case Direction.West:
            print("Move west");
            break;
    }

    return 0;
}
```

Every enum case label must name a variant of the selector's enum. A variant from another enum is not interchangeable, even if it has the same spelling.

Notice that this switch has no `default`. That is allowed: `switch` does not enforce exhaustive coverage. If you want the compiler to require every variant, use `match`.

## When match is the better tool

For a unit enum, `match` makes completeness part of the language check:

```ylang
enum Direction { North, East, South, West }

fn int main() {
    let facing: Direction = Direction.East;

    match (facing) {
        Direction.North -> { print("Move north"); }
        Direction.East -> { print("Move east"); }
        Direction.South -> { print("Move south"); }
        Direction.West -> { print("Move west"); }
    }

    return 0;
}
```

Every declared variant must appear exactly once. If a variant is missing or repeated, the compiler reports an error. Each arm uses `Variant -> statement`; a block is recommended when the arm contains multiple statements.

For this YLang 2.4 subset, the matched expression must be a simple side-effect-free expression. Store a computed value in a local variable before matching it. Payload variants and matching bindings are not part of this subset.

Use this decision rule:

| Situation | Choose |
|---|---|
| Compare an integer against fixed constant values | `switch` |
| Select among unit-enum variants, without requiring complete coverage | `switch` |
| Select among unit-enum variants and require every variant | `match` |
| Test ranges or unrelated boolean conditions | `if / else if` |

## Common mistakes

**Using an unsupported selector type**

A boolean or floating-point value cannot be used as a switch selector in this release. Use `if / else` for boolean conditions, or convert the program's design to a supported integer or enum where that makes sense.

**Using a runtime variable as a case label**

Case labels are compile-time constants. Compare a runtime value in an `if` condition instead.

**Forgetting the enum type in a case**

Write `Direction.North`, not just `North`. The enum name makes the variant's type explicit.

**Assuming switch checks every enum variant**

It does not. Use exhaustive `match` when omissions should be compile-time errors.

**Expecting fallthrough**

YLang exits an arm automatically. Do not write a switch that relies on C-style fallthrough.

**Confusing break and continue**

`break` exits the nearest loop or switch. `continue` requires an enclosing loop and advances that loop.

## One integrated exercise: command dispatcher

Write a program called `command_dispatcher.yl`. It receives a command number in an integer variable and prints the action associated with it.

Requirements:

1. Declare an immutable integer named `command` and initialize it to `2`.
2. Use one `switch` statement to handle the commands below.
3. Use `case 1` to print exactly `"Create"`.
4. Use `case 2` to print exactly `"Update"`.
5. Use `case 3` to print exactly `"Delete"`.
6. Use `default` to print exactly `"Invalid command"`.
7. Return `0` from `main`.

Test your program with `command` set to `1`, `2`, `3`, and `8`. Each run must print exactly one matching line.

For the required initial value `2`, the expected output is:

```text
Update
```

Acceptance checklist:

- The program compiles with the YLang 2.4 syntax.
- It uses one `switch`, not a chain of `if` statements.
- All three command labels are integer constants.
- An unknown command reaches `default`.
- Exactly one output line is printed per run.

## Summary

- Use `switch` when one supported selector value chooses among constant cases.
- Case labels must be compile-time constants compatible with the selector type.
- YLang evaluates the selector once, rejects duplicate labels, and does not fall through between arms.
- `default` is optional; switch does not guarantee exhaustive coverage.
- Use `match` for unit enums when every variant must be handled.
- Use `if / else if` for ranges and general boolean conditions.

Next, continue with [Types and Explicit Conversions](types.md), or consult [Enums and Matching](reference/ENUMS.md) for the precise enum contract.
