# YLanglings — Practice by fixing code

YLanglings is YLang's offline, compiler-backed learning tool, inspired by
Rustlings. Instead of only reading examples, you receive a small YLang program
with an intentional mistake. Read the compiler diagnostic, edit the source,
and verify your fix with the real YLang compiler.

YLanglings is part of the YLang 2.4 Mango development scope. It is a
companion tool rather than a compiler dependency.

## Start locally

Check the installed YLanglings tool version at any time with:

```sh
ylanglings -v
# or
ylanglings --version
```


From the YLang repository root, install the local command:

```sh
make install-ylanglings PREFIX="$HOME/.local"
```

Then use it from any directory:

```sh
ylanglings list
ylanglings next
# After finishing the core track:
ylanglings next --optional
ylanglings run 01
ylanglings edit 01
```

Edit the displayed source file directly, or use `ylanglings edit 01` to open it in your configured editor; then verify it:

```sh
ylanglings verify 01
```

If the compiler is not on PATH, pass its location:

```sh
ylanglings --compiler ./build/ylang verify 01
```

Use `ylanglings hint NUMBER` for a hint and `ylanglings reset NUMBER` to
restore an exercise's original broken starter. The `list` command shows
progress, while `next` shows the first incomplete core exercise. Use `next --optional` to move through optional challenges. Use `edit NUMBER` to open it in your configured editor.

## Learning path

The core track contains 16 exercises. It starts with program structure,
variables and types, and mutability, then moves through conditions (including
`&&`, `||`, and `!`), loops, functions, arrays, structs, enums, strings and
Unicode scalar characters (`chr`), modules, f-string interpolation, explicit
conversions, loop control, and text file I/O.

The optional track contains 12 challenges for nested loops, enum logic,
struct functions, JSON parsing, Binary I/O, HTTP Streaming, terminal UI,
Voice, JSON builders, owned strings, raw pointers with unsafe, and a filesystem directory workflow. Optional challenges are separate from core
completion and are never required to finish the core track.

## How verification works

For runnable exercises, YLanglings invokes the compiler's `check` and
`build` commands, runs the resulting program with a ten-second limit, and
compares its output with the expected result. Progress is saved locally using
an atomic file replacement. The tool does not need an internet connection,
does not install third-party Python packages, and sends no telemetry.

Compiler check/build subprocesses have a 60-second timeout. Exercise programs are native executables and run with the current user's permissions; YLanglings is not a sandbox, so review source before running it.

Some native API exercises are intentionally marked compile-only. They verify
that the compiler accepts the documented API signatures; they do not pretend
to exercise a native audio, GUI, or terminal device. Runtime behavior for
those integrations belongs to the compiler's dedicated integration tests.

`ylanglings verify-all` is a maintainer-only command available from the source checkout, where the private `solutions/` directory is present. It checks all 28 reference solutions, collects failures, and never writes learner progress. The repository's `make test` target runs both the CLI contract tests and this full curriculum verification. The normal user installation deliberately omits reference solutions.

YLanglings is a learning aid, not a replacement for the compiler regression
suite, security review, or sanitizer tests. It verifies only the behavior
specified by each exercise.


## 2.4 syntax used by the exercises

The core and optional tracks use the 2.4 declaration and function forms:

```ylang
fn int double(value: int) {
    let result: int = value * 2;
    return result;
}

fn int main() {
    mut score: int = 10;
    score = double(score);
    print(score);
    return 0;
}
```

Use `let name: Type` for immutable bindings and `mut name: Type` when a binding is reassigned. Function return types precede function names, and parameter names precede their types. The stable 2.3 syntax is documented separately; do not mix the two forms in one 2.4 exercise.
