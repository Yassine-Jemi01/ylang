# Unit Enums: Representing a Fixed Set of Choices

Some values come from a fixed set: a direction, a connection state, or a selected mode. An enum gives those alternatives a dedicated type so unrelated categories cannot be mixed accidentally.

YLang 2.4 supports unit enums: named variants without attached data. This chapter explains declarations, values, comparisons, and exhaustive match.

## 1. Declare a distinct type

~~~ylang
enum Direction { North, East, South, West }
~~~

The enum keyword begins the declaration. Direction is the new type. North, East, South, and West are its variants.

Each enum declaration creates a distinct type, even if another enum uses the same variant names. Declare an enum before using it. Qualify a variant with its enum name: Direction.North.

## 2. Store, pass, return, and compare values

~~~ylang
enum Direction { North, East, South, West }

fn bool is_east(direction: Direction) {
    return direction == Direction.East;
}

fn int main() {
    let facing: Direction = Direction.North;
    print(is_east(facing));
    return 0;
}
~~~

Expected output:

~~~text
false
~~~

The function receives a Direction, compares it with a variant of the same enum, and returns a bool. Values from different enum types cannot be assigned or compared as though they were the same type. Enum values can be stored, passed to functions, returned, and compared with == and !=.

## 3. Match every variant

~~~ylang
enum Direction { North, East, South, West }

fn int main() {
    let facing: Direction = Direction.East;

    match (facing) {
        Direction.North -> { print("north"); }
        Direction.East -> { print("east"); }
        Direction.South -> { print("south"); }
        Direction.West -> { print("west"); }
    }

    return 0;
}
~~~

Expected output:

~~~text
east
~~~

Read the statement from the outside in:

1. match (facing) selects the value to inspect.
2. Each arm names one variant of the enum.
3. The arrow separates the variant from its statement.
4. The block contains the work for that variant.

Every declared variant must appear exactly once. A missing variant or duplicate arm is a compile-time error. A block is recommended, especially when an arm needs multiple statements.

## 4. Why exhaustive matching matters

Suppose a new variant is added:

~~~ylang
enum Direction { North, East, South, West, Center }
~~~

Every match over Direction must now include Direction.Center. The compiler can identify a match that has not been updated. This makes the complete set of cases visible in the code.

Unlike integer switch, enum match requires complete coverage. Use switch for fixed cases without exhaustive enum checking; use match when every variant must be handled.

## 5. Limits of the 2.4 subset

- Variants do not carry payload data.
- Match arms do not bind extracted values.
- The matched expression must be a simple side-effect-free expression; store a computed value in a local variable first.
- Do not depend on the integer tag used internally by the C backend.
- Generic enums and other backend representations are not part of this subset.

For clarity and to stay within the contract, match a local variable rather than placing a function call directly inside the match expression.

## Common mistakes

- Writing North instead of Direction.North. The enum name identifies the variant's type.
- Mixing two enum types. Identical variant spelling does not make two enum types interchangeable.
- Leaving out a variant. A match must cover every declared variant exactly once.
- Expecting payload bindings. This release supports unit variants only.

## One integrated exercise: download state

Create download_state.yl.

1. Declare DownloadState with exactly three variants: Queued, Running, and Complete.
2. Declare state with type DownloadState and initialize it to DownloadState.Running.
3. Use one exhaustive match statement.
4. Print exactly Queued, Running, or Complete for the matching variant.
5. Return 0 from main.

Expected output:

~~~text
Running
~~~

Acceptance criteria: all three variants appear exactly once; each is qualified with DownloadState.; the program uses match rather than a chain of comparisons; changing the initial value changes the output accordingly.

## Summary

- An enum gives a fixed set of named alternatives its own type.
- Write variants as EnumName.Variant.
- Enum values can be stored, passed, returned, and compared with == and !=.
- match requires every unit variant exactly once.
- YLang 2.4 does not include payload variants or matching bindings.

Next, compare [switch and match](switch-and-match.md), or read the [Enums reference](reference/ENUMS.md).
