# std.terminal — Terminal input and output

YLang provides synchronous, line-oriented terminal input and output through the built-in `terminal.*` namespace. It is the standard way to read user input in a command-line program. There is no Python-style `input(...)` expression or C++-style `cin` stream in the language.

## Complete example

```ylang
fn int main() {
    let name: owned_string = terminal.read_line("Name: ");
    terminal.write_line(f"Hello, {name}");

    let age: int = terminal.read_int("Age: ");
    let score: float = terminal.read_float("Score: ");
    let confirmed: bool = terminal.read_bool("Continue? (yes/no): ");

    print(age, score, confirmed);
    return 0;
}
```

The prompt is optional for all four input functions. When supplied, it is printed and flushed before the program waits for a line; when omitted, input is read without displaying a prompt. Each read is synchronous: the program waits until the user enters a line or input reaches EOF.

## Input functions

| Function | Return type | Behavior |
|---|---|---|
| `terminal.read_line()` / `terminal.read_line(prompt)` | `owned_string` | Read one line of text and remove its line ending. |
| `terminal.read_int()` / `terminal.read_int(prompt)` | `int` | Parse a signed 64-bit decimal integer. |
| `terminal.read_float()` / `terminal.read_float(prompt)` | `float` | Parse a finite floating-point value. |
| `terminal.read_bool()` / `terminal.read_bool(prompt)` | `bool` | Accept `true`, `false`, `yes`, `no`, `1`, or `0`. |

Use `read_line` when the answer is text. Use a typed reader when the answer must be numeric or boolean. Invalid numeric or boolean input terminates the program with a descriptive runtime error (status 70); integer overflow and non-finite floats are rejected. EOF in `read_line` returns an empty owned string, so check for an empty value if EOF matters to your program.

## Output and terminal state

| Function | Return type | Behavior |
|---|---|---|
| `terminal.write(text)` | `bool` | Write text without a newline and flush stdout. |
| `terminal.write_line(text)` | `bool` | Write text followed by a newline and flush stdout. |
| `terminal.clear()` | `bool` | Emit the ANSI clear-screen and home-cursor sequence. |
| `terminal.is_interactive()` | `bool` | Check whether stdin is attached to a terminal. |

`terminal.*` is line-oriented. It does not read individual key presses, switch the terminal to raw mode, or provide password-masked input. Use [std.ansi](ANSI.md) to compose ANSI sequences, or the separate [std.tui runtime](https://github.com/Yassine-Jemi01/ylang/blob/main/stdlib/tui/README.md) for raw-key input, terminal dimensions, and interactive screen control.

The C backend is supported. No external YLang package is required for these terminal functions.


The shorter built-in `input.*` namespace exposes the same readers as `input.int()`, `input.float()`, `input.string()`, and `input.bool()`, each with an optional prompt. Existing `terminal.read_*` calls remain supported.
