# Terminal Input and Output

YLang uses the built-in `terminal.*` namespace for synchronous command-line input. It does not use a standalone `input(...)` expression like Python or a `cin` stream like C++.

## Read a line of text

```ylang
fn int main() {
    let name: owned_string = terminal.read_line("What is your name? ");
    print("Hello", name);
    return 0;
}
```

`terminal.read_line(prompt)` prints and flushes the prompt, waits for one line from standard input, removes the line ending, and returns an `owned_string`. Because it returns an owned value, bind it with the explicit type shown above. The owner is released automatically when its scope ends.

At end-of-file, `read_line` returns an empty owned string. If an empty answer is valid input in your program, decide separately how you want to distinguish it from EOF.

## Read a number or boolean

Use a typed reader when the value must have a particular type:

```ylang
fn int main() {
    let age: int = terminal.read_int("Age: ");
    let temperature: float = terminal.read_float("Temperature: ");
    let confirmed: bool = terminal.read_bool("Continue? (yes/no): ");

    print(age, temperature, confirmed);
    return 0;
}
```

- `terminal.read_int(prompt)` parses a signed 64-bit decimal integer.
- `terminal.read_float(prompt)` parses a finite floating-point value.
- `terminal.read_bool(prompt)` accepts `true`, `false`, `yes`, `no`, `1`, or `0`.

Invalid numeric or boolean input, integer overflow, and non-finite floating-point input cause a descriptive runtime error (exit status 70). These functions do not return an optional value or a separate error object.

## Write output

```ylang
fn int main() {
    terminal.write("Loading...");
    terminal.write_line(" done");
    return 0;
}
```

`terminal.write` writes without a newline; `terminal.write_line` appends one. Both flush stdout and return a boolean status. `terminal.clear()` emits an ANSI clear-screen sequence, and `terminal.is_interactive()` checks whether stdin is connected to a terminal.

## Line input versus key input

The `terminal.*` functions are synchronous and line-oriented. They do not read individual key presses, mask password input, or enable raw terminal mode. For ANSI styling use [std.ansi](reference/ANSI.md). For raw-key input, terminal dimensions, and interactive terminal lifecycle use [std.tui](tui.md).

## API summary

| Function | Result |
|---|---|
| `terminal.read_line(prompt)` | `owned_string` |
| `terminal.read_int(prompt)` | `int` |
| `terminal.read_float(prompt)` | `float` |
| `terminal.read_bool(prompt)` | `bool` |
| `terminal.write(text)` | `bool` |
| `terminal.write_line(text)` | `bool` |
| `terminal.clear()` | `bool` |
| `terminal.is_interactive()` | `bool` |

The API is provided by the YLang runtime and requires no external YLang package. See the [terminal reference](reference/TERMINAL.md) for behavior details.


## Short typed-input namespace

YLang also exposes the built-in `input.*` namespace as a concise, Python-inspired spelling over the same terminal reader:

- `input.int()` or `input.int(prompt)` returns `int`.
- `input.float()` or `input.float(prompt)` returns `float`.
- `input.string()` or `input.string(prompt)` returns `owned_string`.
- `input.bool()` or `input.bool(prompt)` returns `bool`.

The prompt is optional for every function. For example, use `let age: int = input.int();` or `let age: int = input.int("How old are you? ");`. Existing `terminal.read_*` calls remain supported for compatibility.
