# Functions: Defining, Calling, and Returning Values

A function gives a name to a piece of work. Instead of repeating the same calculation or sequence of statements, you define it once and call it whenever the program needs it.

This chapter teaches the function model used by **YLang 2.4.0.1**. It does not assume that YLang has every feature found in another language. The syntax and limitations below describe the shipped YLang release.

## What problem do functions solve?

Imagine that a program calculates the total price of several items. Without a function, the multiplication is written wherever it is needed:

```ylang
fn int main() {
    let first_total: int = 8 * 3;
    let second_total: int = 5 * 4;
    print(first_total);
    print(second_total);
    return 0;
}
```

The two calculations follow the same rule: unit price multiplied by quantity. If that rule changes, every copy must be found and updated. A function gives the rule one home:

```ylang
fn int line_total(unit_price: int, quantity: int) {
    return unit_price * quantity;
}

fn int main() {
    let first_total: int = line_total(8, 3);
    let second_total: int = line_total(5, 4);
    print(first_total);
    print(second_total);
    return 0;
}
```

The calculation now has one implementation. The caller supplies the values; the function performs the calculation and returns the result.

## Read a function declaration from left to right

Consider this declaration:

```ylang
fn int add(left: int, right: int) {
    return left + right;
}
```

Every part has a separate job:

| Part | Meaning |
| --- | --- |
| `fn` | Starts a function declaration. |
| `int` | The return type: the function promises an integer result. |
| `add` | The function's name. Callers use this name to invoke it. |
| `left` | The name of the first parameter. |
| `: int` | The declared type of the first parameter. |
| `right: int` | The second parameter and its type. |
| `{ ... }` | The function body: the statements executed when it is called. |
| `return left + right;` | Calculates a value and sends it back to the caller. |

The general shape is:

```text
fn ReturnType function_name(parameter_name: ParameterType, ...) {
    statements
}
```

The order matters. YLang writes the return type **before** the function name, and writes each parameter's type **after** its name.

For example, this is the modern YLang form:

```ylang
fn float average(total: float, count: float) {
    return total / count;
}
```

Do not copy the declaration style of a different language. YLang 2.4 also accepts some older 2.3 function syntax for migration, but new code and this book use the form shown above.

## Defining a function is not the same as calling it

A declaration describes the function. It does not run the body.

```ylang
fn int get_answer() {
    return 42;
}
```

The body runs only when code calls the function:

```ylang
fn int main() {
    let answer: int = get_answer();
    print(answer);
    return 0;
}
```

Read the call `get_answer()` as: call the function named `get_answer`, pass it no arguments, and use the value it returns.

The parentheses are part of the call syntax. Empty parentheses mean that the call supplies no arguments. A function that accepts parameters needs corresponding argument values in the call.

## Parameters and arguments

A **parameter** is a named input declared by the function. An **argument** is the value supplied at a particular call.

```ylang
fn int multiply(left: int, right: int) {
    return left * right;
}

fn int main() {
    let result: int = multiply(6, 7);
    print(result);
    return 0;
}
```

In the declaration, `left` and `right` are parameters. In the call, `6` and `7` are arguments.

The first argument is matched with the first parameter; the second argument is matched with the second parameter. The declared types tell the compiler what kind of value each parameter accepts.

A function with one parameter has one input:

```ylang
fn int square(value: int) {
    return value * value;
}
```

A function with several parameters lists them between the same pair of parentheses, separated by commas:

```ylang
fn int rectangle_area(width: int, height: int) {
    return width * height;
}
```

A function with no parameters still writes the parentheses:

```ylang
fn int answer() {
    return 42;
}
```

### Why declare parameter types?

YLang is statically typed. The compiler checks the types used by a call instead of guessing that a value should be converted.

This declaration says that `multiply` accepts two `int` values:

```ylang
fn int multiply(left: int, right: int) {
    return left * right;
}
```

This call supplies an integer and a string, so it violates the declared parameter types:

```ylang
fn int multiply(left: int, right: int) {
    return left * right;
}

fn int main() {
    // Intentionally invalid: the second argument is a string.
    let result: int = multiply(6, "seven");
    return 0;
}
```

The compiler rejects this call as an argument type mismatch, using diagnostic `E2042`. Do not assume that YLang silently converts text to a number. Read the diagnostic, then explicitly parse or convert the value using the appropriate documented API. See [Types and Explicit Conversions](types.md) and the [error-code reference](reference/error-codes.md).

## Return types: what comes back?

The return type appears immediately after `fn`. It describes the result the caller receives.

```ylang
fn int get_count() {
    return 12;
}

fn float get_ratio() {
    return 0.5;
}

fn bool is_ready() {
    return true;
}
```

These declarations make three different promises:

- `get_count` returns an `int`.
- `get_ratio` returns a `float`.
- `is_ready` returns a `bool`.

The value provided to `return` must agree with the declared return type. A mismatch uses diagnostic `E2055` (function return type mismatch). For example:

```ylang
fn int invalid_result() {
    return "twelve";
}

fn int main() {
    return invalid_result();
}
```

A non-`void` function must return a value on every supported control-flow path. This function is incomplete because the condition can be false, leaving the function without an integer result. The compiler reports diagnostic `E2062` for this missing return path:

```ylang
fn int classify(score: int) {
    if (score >= 50) {
        return 1;
    }
}

fn int main() {
    return classify(60);
}
```

Give the function a result for every path:

```ylang
fn int classify(score: int) {
    if (score >= 50) {
        return 1;
    } else {
        return 0;
    }
}
```

The compiler checks this contract. A return type is not a comment or a hint; it is part of the function's checked interface.

## Functions that return no value: `void`

Some functions perform an action instead of calculating a result. For example, a function may print a message:

```ylang
fn void greet(name: string) {
    print("Hello", name);
}
```

The return type is `void`, which means the function does not produce a value for the caller to store.

Call it as a statement:

```ylang
fn int main() {
    greet("Mina");
    return 0;
}
```

Do not try to store the result of a `void` function in a variable. There is no returned value to assign.

A useful design question is: **does the caller need a value, or does it only need an action to happen?** Use a value-returning function for the first case and a `void` function for the second.

## Using a returned value

A returned value can initialize a variable:

```ylang
let area: int = rectangle_area(7, 4);
```

It can also be passed directly to another function:

```ylang
print(rectangle_area(7, 4));
```

Or it can become part of a larger expression:

```ylang
let total: int = rectangle_area(7, 4) + rectangle_area(2, 3);
```

In each case, the called function calculates its result before the surrounding statement can use that result.

## Build a program from small functions

A program becomes easier to read when each function has one clear responsibility. Here is a complete example that separates calculating a result from displaying it:

```ylang
fn bool passed(score: int) {
    return score >= 50;
}

fn void print_result(name: string, score: int) {
    if (passed(score)) {
        print(name, "passed with", score);
    } else {
        print(name, "did not pass:", score);
    }
}

fn int main() {
    let student_name: string = "Mina";
    let student_score: int = 73;

    print_result(student_name, student_score);
    return 0;
}
```

Follow the calls:

1. `main` stores the student's name and score.
2. `main` calls `print_result` and supplies both values.
3. `print_result` calls `passed` with the score.
4. `passed` returns either `true` or `false`.
5. `print_result` uses that Boolean result to choose what to print.
6. Control returns to `main`, which then finishes.

Notice that `passed` answers a question, while `print_result` performs an output action. Splitting those responsibilities makes each function easier to understand and reuse.

Expected output:

```text
Mina passed with 73
```

`print` separates values with one space and appends a newline, so the name, message, and score appear on one line.

## The special entry point: `main`

A normal program needs an entry point. In YLang 2.4, the root source file defines a parameterless `main` function that returns either `int` or `void`.

Common forms are:

```ylang
fn int main() {
    return 0;
}
```

and:

```ylang
fn void main() {
    print("Program started");
}
```

The compiler treats `main` as the program entry point. An imported module cannot define the entry point. Keep ordinary reusable work in functions with descriptive names, and keep `main` focused on coordinating the program.

## Common mistakes and how to reason about them

### 1. Writing the return type after the name

The recommended YLang 2.4 form is:

```ylang
fn int add(left: int, right: int) {
    return left + right;
}
```

Do not copy a signature such as `fn add(...) -> int` from another language. The older YLang 2.3 spelling may still be accepted for migration, but this book teaches the 2.4 form.

### 2. Forgetting to call the function

Writing a declaration does not execute it. Look for a call such as `add(2, 3)` in the code that should use the function.

### 3. Confusing a parameter with an argument

The parameter is written in the declaration; the argument is written in the call. Check the order and types at both locations.

### 4. Returning the wrong type

Compare the declared return type after `fn` with the expression after `return`. If the types differ, use a documented explicit conversion where one is appropriate.

### 5. Forgetting a return path

For a non-`void` function, inspect every branch. Ask: what value does this function return when the condition is true? What happens when it is false?

### 6. Trying to overload a function name

YLang 2.4 does not support function overloading. You cannot define several functions with the same name and expect the compiler to select one based on the argument types. Give the operations distinct names, such as `format_integer` and `format_text`.

## A practical checklist for designing a function

Before writing a function, answer these questions:

- What single job should the function perform?
- What information must the caller provide?
- What types should those inputs have?
- Does the caller need a result? If so, what type should it be?
- Does the function perform an observable action, such as printing or file/network access?
- Can every path in a non-`void` function return the promised type?
- Is the name clear enough that a reader can understand the call without opening the body?

These are design questions, not extra YLang syntax rules. They help keep functions small and their behavior understandable.

## One guided exercise: rectangle calculator

Create a file named `rectangle.yl`. Your task is to write a small program that calculates the area of a rectangle using a reusable function.

Requirements:

1. Define `rectangle_area` with two `int` parameters: `width` and `height`.
2. Give the function an `int` return type and return the product of the two parameters.
3. In `main`, declare a width of `7` and a height of `4`.
4. Call `rectangle_area`, store the returned value in a variable, and print it.
5. Check the result with another pair of dimensions without changing the function body.

**Expected first result:** `28`.

When the program works, explain in your own words which names are parameters, which numbers are arguments, where the return type is declared, and where the returned value is used. Run `ylang check rectangle.yl` before building and running the program.

This is one integrated exercise: the goal is not to write five unrelated snippets, but to use the complete function cycle—declare, call, calculate, return, and consume the result.

## Chapter summary

A YLang function has a name, a return type, zero or more typed parameters, and a body. A caller invokes it by name and supplies arguments. A value-returning function sends a correctly typed result back with `return`; a `void` function performs its work without returning a value. The compiler checks parameter types, return types, and the required return paths. Function overloading is not part of YLang 2.4.

Next, read [Modules and Imports](modules.md) to learn how to place related functions in separate files and use them from another source file.
