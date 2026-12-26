# Random Values: Understanding `std.random`

Random values are useful when a program needs variation: a game chooses a starting position, a simulation samples a value, or a quiz selects a question. Randomness is not a substitute for a design decision. You should know which range you need, whether the result must be repeatable, and whether the use is security-sensitive.

This chapter teaches the four public functions in `std.random` as they are implemented in YLang 2.4.0.1:

- `random.integer(minimum, maximum)`
- `random.decimal()`
- `random.boolean()`
- `random.seed(value)`

It also explains the generator's shared state, its limits, and how to test code whose output changes between runs.

## 1. What does “random” mean in a program?

A computer program follows instructions. A pseudo-random generator produces a sequence of values that looks irregular for ordinary uses, but is actually calculated from an internal state.

The YLang implementation uses a **xorshift64\*** pseudo-random generator. The star is part of the algorithm's name. Each generated value is derived from the previous internal state. Calling `random.seed` chooses the starting state; calling the other random functions advances it.

This has three important consequences:

1. Two runs that start from the same seed produce the same sequence with the same YLang implementation.
2. Without an explicit seed, the runtime initializes its state using the current time and the address of its internal state.
3. The generator is **not cryptographically secure**. It must not be used to create passwords, authentication tokens, encryption keys, session secrets, or security-sensitive identifiers.

A pseudo-random generator is suitable for games, demonstrations, repeatable simulations, and tests. It is not a security primitive.

## 2. Import the module

The random functions are provided by the standard-library source module `std.random`. Import it as a namespace:

```ylang
import std.random;

fn int main() {
    let value: int = random.integer(1, 6);
    print(value);
    return 0;
}
```

Read the two parts of the import carefully:

- `std.random` identifies the standard-library module.
- `random.integer(1, 6)` calls the `integer` function through the local namespace `random`.

The module is a thin wrapper around compiler/runtime built-ins. The public names are `integer`, `decimal`, `boolean`, and `seed`. The lower-level implementation names `random.float` and `random.bool` are not the public names to use in application code.

## 3. Function one: `random.integer(minimum, maximum)`

### Purpose

Use `random.integer` when the answer must be a whole number inside a specified range. A common example is a six-sided die:

```ylang
import std.random;

fn int main() {
    let die: int = random.integer(1, 6);
    print("Die:", die);
    return 0;
}
```

The result is an `int`. It can be stored in an integer variable, compared with another integer, used in an `if` condition, or passed to a function that accepts an `int`.

### Exact signature

```text
random.integer(minimum: int, maximum: int) -> int
```

| Parameter | Type | Meaning |
| --- | --- | --- |
| `minimum` | `int` | The smallest permitted result. This value is included. |
| `maximum` | `int` | The largest permitted result. This value is included. |

The return value is an `int` in the inclusive interval:

[
minimum \le result \le maximum
]

“Inclusive” means both endpoints are possible results. For example, `random.integer(3, 5)` can return `3`, `4`, or `5`. It does not mean “from 3 up to, but not including, 5”.

### Walk through the arguments

In this call:

```ylang
let die: int = random.integer(1, 6);
```

- The first argument, `1`, becomes `minimum`.
- The second argument, `6`, becomes `maximum`.
- The function produces one integer in that inclusive range.
- The returned integer initializes `die`.

The argument order matters. Reversing the values changes the request:

```ylang
// This requests the range 6 through 1, which is invalid.
let die: int = random.integer(6, 1);
```

### Negative and single-value ranges

The endpoints do not have to be positive:

```ylang
let temperature: int = random.integer(-5, 5);
```

A range can contain exactly one possible value:

```ylang
let fixed: int = random.integer(4, 4);
```

In the second example, the only possible result is `4`. The function is still a valid call; there is no requirement that the range contain two or more values.

### What happens when the range is invalid?

The minimum must not be greater than the maximum. If it is, the generated program stops with a runtime error:

```ylang
fn int main() {
    let value: int = random.integer(20, 10);
    print(value);
    return 0;
}
```

The runtime reports:

```text
random.integer minimum exceeds maximum
```

The process exits with runtime status `70`. This is not an ordinary result such as `0` or `-1`; the function does not return a fallback integer.

When the limits come from user input or a calculation, validate their order before making the call:

```ylang
fn int main() {
    let low: int = 10;
    let high: int = 20;

    if (low > high) {
        print("Invalid range");
        return 1;
    }

    let value: int = random.integer(low, high);
    print(value);
    return 0;
}
```

### Type and argument-count errors

Both parameters must be `int` values. The compiler rejects a call with a decimal argument:

```ylang
fn int main() {
    let value: int = random.integer(1.0, 6);
    return 0;
}
```

A random function with the wrong number of arguments is reported with diagnostic `E2100`. Supplying a non-integer argument to an integer-only random function is reported with `E2101`.

These are compile-time errors: the program is rejected before it runs. They are different from the invalid-range runtime error described above.

### How the integer is selected

The runtime uses the generator's next pseudo-random value and maps it into the requested range. It uses rejection sampling when necessary to avoid the bias that a simple remainder operation can introduce for ranges that do not divide the generator's output space evenly.

You normally do not need to implement this algorithm yourself. The useful contract for application code is the inclusive range, the `int` result, and the invalid-range failure.

## 4. Function two: `random.decimal()`

### Purpose

Use `random.decimal` when a whole number is too coarse and you need a fractional value between zero and one. For example, a simulation may use it to decide whether an event occurs with a chosen threshold.

```ylang
import std.random;

fn int main() {
    let chance: float = random.decimal();

    if (chance < 0.25) {
        print("The event was selected");
    } else {
        print("The event was not selected");
    }

    return 0;
}
```

### Exact signature

```text
random.decimal() -> float
```

This function accepts no arguments and returns a `float` in the half-open interval:

[
0.0 \le result < 1.0
]

The lower endpoint is included; the upper endpoint is excluded. A returned value can be exactly `0.0`, but it is always less than `1.0`.

### Why is the upper endpoint excluded?

Imagine converting a decimal fraction into one of four equally sized buckets. Multiplying by four gives a value from zero up to, but not including, four:

```ylang
let sample: float = random.decimal();
let bucket: int = to_int(sample * 4.0);
```

For a valid `sample` in `[0.0, 1.0)`, the integer result is one of `0`, `1`, `2`, or `3`. It cannot become `4`.

This is a useful pattern for mapping a normalized fraction into a count of buckets. For a direct integer range, prefer `random.integer`; it handles inclusive endpoints and range mapping for you.

### Precision

The current runtime builds the result from 53 high bits of its generated 64-bit value. Consequently, the result is a floating-point sample with finite discrete precision, not every mathematically possible real number in the interval.

Do not compare a decimal sample to a threshold as though it represented physical or cryptographic certainty. For ordinary simulations and game logic, compare it to a clearly documented threshold:

```ylang
if (random.decimal() < 0.1) {
    print("Selected");
}
```

### No parameters means no parentheses can be omitted

The call is `random.decimal()`, not `random.decimal`. The parentheses indicate a function call, even when the parameter list is empty.

Passing an argument is invalid because the function takes none:

```ylang
fn int main() {
    let value: float = random.decimal(10);
    return 0;
}
```

The compiler reports the wrong argument count with `E2100`.

## 5. Function three: `random.boolean()`

### Purpose

Use `random.boolean` when the next decision has two possible outcomes. The result is a YLang `bool`: either `true` or `false`.

```ylang
import std.random;

fn int main() {
    let heads: bool = random.boolean();

    if (heads) {
        print("Heads");
    } else {
        print("Tails");
    }

    return 0;
}
```

### Exact signature

```text
random.boolean() -> bool
```

There are no parameters. The return value can be used directly as an `if` condition or stored in a `bool` variable.

### Do not treat a boolean as an integer

A boolean answers a yes/no question. Keep that type in your program:

```ylang
let accepted: bool = random.boolean();

if (accepted) {
    print("Accepted");
}
```

Do not assume that `true` means integer `1` and `false` means integer `0` in a place where the language expects an `int`. Use a boolean condition for a boolean result.

### Does it guarantee an exact 50/50 physical coin?

No. The API promises a pseudo-random boolean from the generator; it does not promise cryptographic quality or a physically unbiased coin. It is appropriate for ordinary program choices, not for gambling systems, security decisions, or applications that need certified randomness.

Like `random.decimal`, it takes no arguments. A call with extra arguments is rejected by the compiler with `E2100`.

## 6. Function four: `random.seed(value)`

### Purpose

A seed selects the starting state of the pseudo-random generator. It makes a sequence repeatable, which is valuable when writing tests or reproducing a simulation.

Without an explicit seed, the runtime initializes the generator from the current time and the address of its internal state. That default is not a promise of unique values, unpredictability, or security.

### Exact signature

```text
random.seed(value: int) -> void
```

| Parameter | Type | Meaning |
| --- | --- | --- |
| `value` | `int` | The seed used to reset the generator state. |

The function returns `void`: it changes the generator state and does not produce a value to store.

Call it as a statement:

```ylang
random.seed(12345);
```

Do not try to assign its result:

```ylang
// Invalid: seed returns void, not an int.
let result: int = random.seed(12345);
```

### Prove repeatability

A seed is useful when you can repeat the same sequence. This complete program generates one number, resets the same seed, then checks that the first number is reproduced:

```ylang
import std.random;

fn int main() {
    random.seed(12345);
    let first: int = random.integer(10, 20);

    random.seed(12345);
    let second: int = random.integer(10, 20);

    if (first != second) {
        print("The sequence did not repeat");
        return 1;
    }

    print("The sequence repeated");
    return 0;
}
```

The expected output is:

```text
The sequence repeated
```

The program does not need to know the exact integer selected. It checks the property that matters: resetting the same seed and making the same first call reproduces the same first result.

### The seed is shared state

The module does not create a separate generator object each time you call `random.seed`. There is one generator state for the process.

For example:

1. `random.seed(42)` resets the process-wide generator.
2. `random.integer(1, 10)` consumes the next value in its sequence.
3. `random.boolean()` consumes another value from that same sequence.
4. Calling `random.seed(42)` again restarts the sequence from its beginning.

This means a helper function that uses `random` also advances the same generator state. Adding a new random call earlier in a program changes the later values, even if the later calls themselves have not changed.

### A note about the zero seed

The runtime maps a seed of `0` to its fixed non-zero internal fallback state, because the xorshift generator must not start from an all-zero state. Therefore, zero is accepted, but it does not create a special “all-zero” sequence.

### Reproducibility has a scope

A fixed seed is a debugging and testing tool. It is safe to rely on repeatability for the same implementation and execution path, but do not make a permanent file format or network protocol depend on undocumented generator internals. A future implementation may change the algorithm and therefore change the sequence while preserving the public range and type contracts.

## 7. The four functions together

This example calls every public function and checks the contracts without assuming a particular random result:

```ylang
import std.random;

fn int main() {
    random.seed(12345);

    let roll: int = random.integer(1, 6);
    let fraction: float = random.decimal();
    let answer: bool = random.boolean();

    if (roll < 1 || roll > 6) {
        print("Integer result outside its range");
        return 1;
    }

    if (fraction < 0.0 || fraction >= 1.0) {
        print("Decimal result outside its interval");
        return 2;
    }

    if (answer) {
        print("Boolean: true");
    } else {
        print("Boolean: false");
    }

    print("All random values satisfy their type and range contracts");
    return 0;
}
```

Walk through the sequence:

1. `random.seed(12345)` initializes the process-wide generator.
2. `random.integer(1, 6)` returns an inclusive-range integer.
3. `random.decimal()` returns a `float` in `[0.0, 1.0)`.
4. `random.boolean()` returns a Boolean value.
5. The two `if` statements check the guarantees made by the first two functions.
6. The final output is stable apart from the Boolean line, because the program deliberately displays that random result.

The example separates **what the API guarantees** from **which particular random value happens to appear**.

## 8. Common mistakes

### Using the wrong public name

Use `random.decimal()` and `random.boolean()` in application code. The implementation's lower-level built-ins are called `random.float()` and `random.bool()`; those names explain the wrapper implementation, not the public module API.

### Assuming the upper integer bound is excluded

`random.integer(1, 6)` includes six. Both integer endpoints are included.

### Assuming the decimal result can equal one

`random.decimal()` returns a value smaller than `1.0`. Its interval is `[0.0, 1.0)`.

### Re-seeding before every call

Calling the same seed before each draw restarts the same sequence each time. If you want a sequence of different values, seed once before the sequence, not immediately before every draw.

### Using randomness for secrets

The generator is xorshift64*, not cryptographically secure. Never use it for passwords, tokens, keys, reset links, session identifiers, or access-control decisions.

### Expecting a random program to print the same values on every run

Without an explicit seed, the generator uses a time/address-derived initial state. Even with a fixed seed, adding, removing, or reordering earlier random calls changes which value later calls receive from the sequence.

## 9. One integrated exercise: a reproducible dice-and-event simulator

Create a file named `random_lab.yl`. Write a program that simulates a six-sided die and a separate yes/no event.

Requirements:

1. Import `std.random`.
2. Call `random.seed(2026)` once at the beginning of `main`.
3. Generate a die value using `random.integer(1, 6)`.
4. Generate a decimal sample using `random.decimal()`.
5. Generate a Boolean result using `random.boolean()`.
6. Print the three results with labels.
7. Check that the die is between 1 and 6 and the decimal sample is greater than or equal to zero and less than one. Return a non-zero status if either check fails.
8. Run the program twice without changing the code. The output sequence should repeat for the same compiler/runtime and the same sequence of random calls.

**Acceptance criteria**

- The die result is always one of `1`, `2`, `3`, `4`, `5`, or `6`.
- The decimal result is always in `[0.0, 1.0)`.
- The Boolean output is either `true` or `false`.
- Both executions produce the same output after the same seed and same calls.
- The program does not reseed between the three draws.

Run `ylang check random_lab.yl`, then build and run it. Do not write a test that expects a particular die value unless you deliberately make the test depend on this exact generator implementation. Test the public contracts first: type, range, and repeatability.

## Chapter summary

`std.random` exposes four functions. `random.integer(minimum, maximum)` returns an `int` from an inclusive range and fails at runtime if the minimum exceeds the maximum. `random.decimal()` returns a `float` in `[0.0, 1.0)`. `random.boolean()` returns a `bool`. `random.seed(value)` resets the single process-wide pseudo-random state and returns `void`.

The implementation is xorshift64*. A fixed seed makes sequences repeatable for the same implementation and call order; it does not make the generator secure. Use this API for ordinary variation and reproducible tests, never for secrets.

For other standard-library modules, the [standard library overview](standard-library.md) identifies the available namespaces. Use each module's dedicated chapter for teaching and its reference page for exact technical lookup.
