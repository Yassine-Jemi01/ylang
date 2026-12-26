# YLang 2.4.0 — Complete Language Specification

This is the language reference for **YLang 2.4 Mango (2.4.0)**, the current stable release. It describes the implemented language and compiler contract, including bounded features that are explicitly limited to the C17 backend. The older 2.3 declaration and function spellings remain accepted for source migration, but new code should use the 2.4 syntax shown below. A proposal, RFC, or roadmap item is not implemented merely because it appears in the repository.

## Version baseline and modern syntax

YLang 2.4 uses return-type-first function declarations, name-first parameter annotations, immutable-by-default bindings, and explicit mutability:

```ylang
const LIMIT: int = 100;

fn int add(left: int, right: int) {
    return left + right;
}

fn int main() {
    let start: int = 40;
    mut answer: int = add(start, 2);
    answer = answer + 1;

    if (answer < LIMIT) {
        print("YLang 2.4:", answer);
    }
    return 0;
}
```

- `fn ReturnType name(parameter: Type, ...)` declares a function. Use `void` for a function with no return value.
- `let name: Type = value;` declares an immutable local. `mut name: Type = value;` and `let mut name: Type = value;` declare mutable locals.
- `const NAME: Type = constant_expression;` declares an immutable compile-time constant.
- Local declarations require explicit types; local type inference is not provided.
- The legacy `function name(Type value) -> Type`, `let Type name`, and `let const Type NAME` spellings remain accepted for migration compatibility. They are legacy forms, not the recommended 2.4 style.
- Statements end with semicolons; blocks use braces; comments use `//` or non-nested `/* ... */`.

## YLang 2.4 feature map

The release includes the following implemented feature families. Each has a deliberately bounded contract; the linked reference chapters document the restrictions.

- **Types and expressions:** `int`, `float`, `bool`, `char`, Unicode-scalar `chr`, `string`, `byte`, fixed-width `i8/i16/i32/i64/u8/u16/u32/u64`, explicit checked conversions, f-strings, Unicode escapes, short-circuit logic, bitwise operators and shifts.
- **Control flow:** `if/else`, `loop()`, `while`, C-style `for`, `break`, `continue`, C-like `switch`, unit enums and exhaustive `match`.
- **Aggregates:** fixed-size arrays, non-owning structs, owning structs with bounded `owned_string` fields, non-owning tuples, and the move-only C-backend `Array<int>` subset.
- **Memory:** `owned_string` move/cleanup, conservative lexical `&T` / `&mut T` borrowing, and typed raw `*T` / `*mut T` pointers whose dereference/write/offset operations require `unsafe`.
- **Modules and native integration:** local and `std.*` imports, partial import-only C ABI FFI, explicit linker flags, and a source-level standard library.
- **Runtime libraries:** math, random, strings, files, JSON, HTTP requests/tasks/streaming, binary I/O and buffers, terminal/ANSI/TUI, optional SDL2 GUI/Game2D, and optional SDL2_mixer Voice.
- **Tooling:** C17 code generation through GCC/Clang, source-aware GDB/LLDB debugger wrapper, compiler diagnostics and limited automatic typo fix, editor integrations, YLanglings, and YSPM Linux packaging.

The C17 backend is the only supported code-generation backend. Optional native dependencies and platform-specific support are not implied by syntax acceptance. YLang is not a sandbox and does not claim Rust-level memory safety.

For exact feature boundaries, see [the 2.4.0 changelog](CHANGELOG-2.4.0.md), [release scope](ROADMAP-2.4.0.md), [ownership contract](OWNERSHIP-AND-BORROWING.md), [module-system reference](MODULE-SYSTEM-SPEC.md), [FFI reference](FFI-SPEC.md), [binary I/O guide](../binary-io.md), [HTTP reference](HTTP.md), [JSON reference](JSON.md), and [YSPM guide](YSPM.md).

## Explicit conversions

YLang does not implicitly convert values between types. Use explicit conversion functions:

- `to_float(integer)` converts a signed 64-bit integer to a double-precision float.
- `to_int(float)` truncates toward zero and terminates with a runtime error if the input is non-finite or outside the signed 64-bit range.
- `to_string(value)` supports `int`, `float`, `bool`, `char`, and `string`. A string input is returned unchanged.
- `string.is_int(text)` returns whether the entire string is a valid base-10 signed 64-bit integer.
- `string.parse_int(text)` converts a valid integer string; invalid or out-of-range input produces a runtime error. Check with `string.is_int` first when parsing untrusted input.

## 1. Compilation model

YLang is a compiled language. `ylang check` parses and performs semantic checks. `ylang build` generates C and invokes GCC or Clang to produce a native executable. `ylang emit-c` writes C for inspection. There is no interpreter in this release.

## 2. Source form and statements

Statements end with `;`, blocks use `{` and `}`, and comments use `//` through the end of a line or `/* ... */` across lines. Block comments cannot be nested and must be closed. Keywords are lowercase and case-sensitive. Source files are text and embedded NUL bytes are rejected before lexing. Each source file passed to the CLI is compiled as one program. A program must define a parameterless entry point: `fn int main()` or `fn void main()`. The legacy `function main() -> int` and `function main() -> void` forms remain accepted.

## 3. Variables and constants

YLang 2.4 local declarations put the name before the type. Bindings are immutable unless declared with `mut`; compile-time constants use `const`.

```ylang
let age: int = 16;
mut score: int = 100;
let name: string = "YLang";
let enabled: bool = true;
const LIMIT: int = 100;
```

- `let name: Type = expression;` declares an immutable local.
- `mut name: Type = expression;` declares a mutable local. `let mut name: Type = expression;` is also accepted.
- `const NAME: Type = expression;` declares an immutable compile-time constant and must be initialized.
- Local declarations require explicit types; local type inference is not provided.
- A local must be initialized on every path before it is read.
- Global variables without explicit initializers receive a type-appropriate zero/empty default. Explicit initialization is preferred.
- A declaration can shadow a name in an outer block, but duplicate names within one scope are errors.
- Assignment is a statement, not a general nested expression.
- The legacy `let Type name` and `let const Type NAME` spellings remain accepted for source migration, but new code should use the 2.4 forms above.

## 4. Types

| Type | Meaning |
| --- | --- |
| `int` | Signed 64-bit integer |
| `float` | 64-bit floating-point value |
| `bool` | `true` or `false` |
| `char` | One byte; ASCII-oriented character value |
| `chr` | Unicode scalar value (0–0x10FFFF, excluding surrogate code points); stored as `uint32_t` |
| `byte` | Unsigned 8-bit integer (0–255); existing Binary I/O alias included in the 2.4 fixed-width type set |
| `i8` | Signed 8-bit integer (-128–127) |
| `i16` | Signed 16-bit integer (-32768–32767) |
| `i32` | Signed 32-bit integer (-2147483648–2147483647) |
| `i64` | Signed 64-bit integer (-9223372036854775808–9223372036854775807) |
| `u8` | Unsigned 8-bit integer (0–255); `byte` remains an equivalent Binary I/O alias |
| `u16` | Unsigned 16-bit integer (0–65535) |
| `u32` | Unsigned 32-bit integer (0–4294967295) |
| `u64` | Unsigned 64-bit integer (0–18446744073709551615) |
| `string` | Immutable string data represented as a C string by the current backend |
| `void` | Function return type only; cannot be used as a variable type |

No implicit numeric conversions are performed. Arithmetic operands must have compatible matching types. `%` is available only for `int`. Conditions must have type `bool`. Strings support equality and lexicographic ordering comparisons. String values are immutable.

### User-defined enums — YLang 2.4 subset

Unit enums are supported as named, distinct types:

```yl
enum Direction { North, East, South, West }

fn bool is_east(direction: Direction) {
    return direction == Direction.East;
}

fn int main() {
    let facing: Direction = Direction.North;
    if (is_east(Direction.East)) { print("east"); }
    if (facing == Direction.North) { print("north"); }
    return 0;
}
```

Declare an enum before using its type. Refer to variants with `EnumName.Variant`. Values of different enum types cannot be mixed, and a variant can be passed to or returned from a function with the same enum type. Variants currently have no payloads. A statement `match (value) { EnumName.Variant -> { ... } }` must contain exactly one arm for every variant; missing and duplicate arms are errors. For this milestone, the matched expression must not contain calls or assignments. Enum formatting with `print`, importing enum types across module boundaries, payload variants, and explicit numeric discriminants are not implemented yet. The C backend represents these unit variants as integer values while semantic analysis preserves their distinct YLang types.

The C-like `switch (value) { case CONSTANT: ... break; default: ... }` statement supports `int`, `byte`, `i8`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32`, and declared unit-enum selectors. `u64`, `bool`, floating-point, `char`, and `chr` selectors are not supported. Integer case labels must be compile-time integer constant expressions representable by the selector type; enum case labels must be variants of exactly the selector's enum. Duplicate values and duplicate `default` labels are errors. The selector expression is evaluated exactly once. Every arm is an independent scope and the compiler inserts an exit after each arm, so there is no implicit fallthrough. `break;` exits the nearest loop or switch; `continue;` still requires and targets the nearest enclosing loop. `default` is optional, so an unmatched value simply executes no arm. Unlike exhaustive enum `match`, `switch` does not prove that every value is covered.`

## Additional YLang 2.4.0 syntax and type features

The following syntax is part of YLang 2.4.0. It extends the previous 2.3 compatibility contract; legacy 2.3 syntax remains accepted during migration.

### Function declaration syntax

The 2.4 parser accepts a return-type-first function form with name-first typed parameters:

```yl
fn int add(left: int, right: int) {
    return left + right;
}
```

The existing `function name(Type value) -> Type` spelling remains accepted for migration compatibility.

### Explicit mutability

Bindings are immutable by default. Use `mut name: Type` or `let mut name: Type` when reassignment is required. `let name: Type` creates an immutable binding. The legacy `let const Type NAME` spelling remains accepted during the migration window.

```yl
let limit: int = 10;
let mut score: int = 0;
score = score + 1;
```

### Fixed-width integer types

YLang 2.4 provides exact C-backed fixed-width integer types: `i8`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32`, `u64`, plus `byte` as the existing unsigned 8-bit Binary I/O type.

- Fixed-width values use `int8_t`, `int16_t`, `int32_t`, `int64_t`, `uint8_t`, `uint16_t`, `uint32_t`, or `uint64_t` in generated C.
- Integer literals are fitted to a fixed-width target when initialized, assigned, passed, or returned. Values outside the target range are compile-time errors.
- Variables of different fixed-width types do not implicitly convert. Arithmetic and comparisons require matching types.
- Signed fixed-width arithmetic, division, modulo, unary negation, and shifts are checked and exit with status 70 on overflow or invalid shifts. Unsigned fixed-width arithmetic follows the same overflow/trap policy.
- Shift counts must be in the range 0–63 for fixed-width values. Fixed-width bitwise complement, AND, OR, and XOR use matching types.
- Use explicit constructors for checked conversion from `int` or another fixed-width integer: `i8(value)`, `i16(value)`, `i32(value)`, `i64(value)`, `u8(value)`, `u16(value)`, `u32(value)`, `u64(value)`, and `byte(value)`. Conversions check the complete source range at runtime: negative-to-unsigned and values too large for the destination trap instead of wrapping or truncating. Direct `u64` literals and initializers support the full unsigned 64-bit range, including `18446744073709551615`.
- Fixed-width integer types are supported by the C backend.

### Bitwise integer operators

The C backend supports integer bitwise AND (`&`), OR (`|`), XOR (`^`), complement (`~`), left shift (`<<`), and right shift (`>>`). The `int` form requires `int` operands. Fixed-width forms require operands of the same fixed-width type; complement requires one integer operand and preserves its type. Mixing integer types, floats, booleans, or other types is a compile-time error. Bitwise AND binds more tightly than XOR, which binds more tightly than OR. Equality comparisons bind more tightly than all three binary bitwise operators. Shifts bind more tightly than comparisons and less tightly than addition/subtraction. Shift counts must be in the range 0–63; a negative count or count greater than 63 triggers a runtime error. Right shift is arithmetic and preserves the sign of negative values. 

```yl
let flags: int = 6 | 1 & 3; // 7
let masked: int = flags & 3; // 3
let changed: int = flags ^ 1;
let inverted: int = ~0; // -1
let shifted: int = flags << 2;
```

### Null raw pointers

The `null` literal represents an empty raw pointer. It is valid when a typed raw-pointer context supplies the pointee type; it can be compared with a pointer using `==` or `!=`. A `*mut T` may be implicitly viewed as `*T` only for the exact same pointee type; the reverse conversion and conversions between different pointee types are rejected. Pointers may be passed to and returned from functions, but their lifetime and validity remain the programmer's responsibility. `null` is not a general nullable value and cannot initialize non-pointer types. Dereferencing, writing through, or offsetting a null pointer is trapped at runtime, including inside `unsafe`.

```yl
fn int main() {
    let mut pointer: *int = null;
    if (pointer == null) {
        print("empty");
    }
    return 0;
}
```

### Tuple values — bounded C-backend subset

Tuple values group two or more values in a positional, value-type aggregate:

```yl
fn int sum_pair(pair: (int, int)) {
    return pair.0 + pair.1;
}

fn (int, bool) make_result() {
    return (42, true);
}

fn int main() {
    let pair: (int, int) = (10, 20);
    let nested: ((int, int), bool) = ((1, 2), true);
    mut editable: (int, int) = (3, 4);
    editable.0 = 8;
    editable.1 = editable.1 + 1;

    print(sum_pair(pair));
    print(nested.0.1, nested.1);
    print(editable == (8, 5));
    return 0;
}
```

- Tuple type annotations and literals support nested tuples. A tuple has 2–64 elements; tuple type nesting is bounded to prevent excessive parser recursion.
- Access elements with numeric members such as `.0` and `.1`. Invalid indices and mismatched element types are compile-time errors.
- Tuples can be passed to and returned from functions, stored in fixed-size arrays, and passed through fixed-size array parameters.
- Element assignment is allowed only when the tuple is rooted in a named mutable binding. A tuple rooted in an immutable binding cannot be modified.
- Tuple literals evaluate side-effecting elements from left to right, exactly once. Structural equality is supported when all elements are comparable: scalar values, strings, enums, raw pointers, or nested comparable tuples.
- Ownership is deliberately bounded: tuples containing borrowed values or values with owned storage (including `owned_string` and `Array<int>`) are rejected before code generation. This avoids pretending aggregate move/drop glue exists. Use tuples only with non-owning elements; destructuring and aggregate ownership are not implemented.
- Tuples use the C backend and are not part of the stable 2.3 compatibility contract.

## 5. Literals and strings

```ylang
let int n = 42;
let ratio: float = 1.25;
let ready: bool = true;
let initial: char = 'Y';
let message: string = "Hello
";
let greeting: string = f"Hello {message}";
```

`char` is one byte, not a Unicode scalar. Integer literals support decimal notation and hexadecimal notation such as `0xFF`; floating-point literals support decimal notation and scientific notation such as `1e3` or `2.5e-4`. A string literal must be terminated. F-strings begin with `f"` and interpolate expressions inside `{}`. Supported interpolations include variables and operators. Function calls and assignments are not allowed inside interpolation expressions; compute the value in a preceding statement. Quoted string and character literals decode `
Character literals must decode to exactly one byte and may contain zero. String literals and f-string text reject zero bytes (`\0` or `\x00`) because YLang strings are NUL-terminated; use the byte-buffer API for binary data. Supported escapes include `\a`, `\b`, `\f`, `\n`, `\r`, `\t`, `\v`, `\e` (ESC), `\0`, escaped quotes, backslash, braces, slash, two-digit hexadecimal `\xNN`, and one-to-three-digit octal escapes. Unicode scalar escapes `\uNNNN` (four hexadecimal digits) and `\UNNNNNNNN` (eight hexadecimal digits) are also supported in quoted text and f-string literal segments; they are encoded as UTF-8. Surrogate values and values above U+10FFFF are rejected. Unknown escapes retain the existing compatibility behavior. F-strings apply the same escape decoding to literal text. Literal braces can also be escaped with doubled braces (`{{` and `}}`).

Logical operators accept both the symbolic forms `&&`, `||`, and `!` and the word aliases `and`, `or`, and `not`. The symbolic forms are preferred in new code. `&&` binds more tightly than `||`; `!` is a unary operator. Both binary operators short-circuit.

## 6. Output

`print(expression, ...)` writes values separated by one space and appends a newline:

```ylang
print("answer:", 42);
print(f"Count: {n}");
```

Supported printable values include `int`, the fixed-width integer types, `float`, `bool`, `char`, Unicode scalar `chr`, and `string`. `print` is a statement in this release.

## 7. Expressions and operators

- Unary: `-`, `not`
- Arithmetic: `+`, `-`, `*`, `/`, `%`
- Comparison: `==`, `!=`, `<`, `<=`, `>`, `>=`
- Boolean: `and`, `or`
- Assignment: `=` and `+=` as statements; postfix `++` increments a mutable numeric variable by one
- Grouping: `(expression)`
- Calls: `name(argument, ...)`

Operator precedence is conventional: unary operators, multiplication/division/modulo, addition/subtraction, comparisons/equality, `and`, then `or`. Parentheses may be used to make grouping explicit. Evaluations with observable side effects are sequenced from left to right: function-call arguments, eager binary operands, struct initializer fields, and array initializer elements. For assignment, the target location is evaluated before the right-hand side. Boolean `and` and `or` short-circuit from left to right.

Signed integer overflow, integer division/modulo by zero, and floating-point division by zero are handled by generated runtime helpers and terminate the program with a runtime-error message and status 70. This does not mean every possible C-level issue is guarded or that the language is memory-safe.

## Loops

Three loop forms are supported:

```ylang
loop() {
    // Repeat until break.
    break;
}

while (count < limit) {
    count += 1; or count++;
}

for (let int i = 0; i < limit; i = i + 1) {
    print(i);
}
```

- `loop()` is an unconditional loop.
- `while (condition)` repeats while a boolean condition is true.
- `for (initializer; condition; increment)` uses C-style clauses. The initializer may be a `let` declaration or expression; condition and increment may be omitted.
- `break;` exits the innermost loop or `switch`; `continue;` starts the next iteration of the innermost loop.
- A `for` initializer declaration is scoped to the loop and its body.

## Fixed-size arrays

YLang supports fixed-size arrays with an explicit element type and an initializer. The length is inferred from the initializer. The current array declaration grammar retains the element-type-before-name form (for example, `let mut byte data[] = [...]`); the name-first `name: Type` form applies to scalar and supported aggregate local declarations, not to fixed-array declarators. Arrays may be local or global, must contain at least one element, and all elements must have the same type.

```ylang
let int scores[] = [10, 20, 30];

fn int main() {
    scores[1] = 42;
    print(scores[0], scores[1], scores[2]);
    return 0;
}
```

- Indexing starts at zero.
- Array indices must be `int`; every access performs a runtime bounds check and exits with status 70 on an invalid index.
- Element assignment is supported, such as `scores[1] = 42;`.
- Whole-array assignment, returning arrays, nested arrays, and `const` arrays are not supported yet. Array parameters use `type name[]`; the generated native ABI passes a pointer and a separate length value.
- Arrays must be initialized at declaration; their size cannot change at runtime.

## Owned dynamic arrays — initial C-backend subset

YLang 2.4.0 includes an initial owned `Array<int>` type. This is a deliberately narrow subset; it is not generic array support and does not replace the fixed-size array syntax above.

    fn Array<int> make_values() {
        mut values: Array<int> = array.new(2);
        array.push(values, 10);
        array.push(values, 20);
        return move(values);
    }

    fn int sum_values(values: Array<int>) {
        return array.get(values, 0) + array.get(values, 1);
    }

    fn int main() {
        mut values: Array<int> = make_values();
        print(array.length(values));
        print(array.get(values, 0));
        print(array.set(values, 1, 25));
        print(array.resize(values, 4));
        print(array.get(values, 2)); // newly grown elements are zero
        print(sum_values(move(values)));
        return 0;
    }

The current operations are:

- array.new(initial_capacity) creates an empty `Array<int>`. Capacity must be between zero and 16,777,216; invalid capacity or initial allocation failure terminates with runtime status 70.
- array.push(owner, value) appends one int. It returns false if the maximum length is reached or growth allocation fails.
- array.get(owner, index) returns an element. It accepts either an owning `Array<int>` binding or a named `&Array<int>` / `&mut Array<int>` parameter. Invalid handles and negative or out-of-range indices terminate with status 70.
- array.set(owner, index, value) replaces an existing element and returns true; invalid handles or indices terminate with status 70.
- array.resize(owner, new_length) changes the logical length and returns false if the requested size is invalid or allocation fails. Newly added elements are initialized to zero.
- array.length(owner) returns the current element count and accepts the same owning or borrowed array forms as `array.get`.
- array.free(owner) releases the array and consumes the named owner.

`Array<int>` is supported by the C backend. The runtime currently permits at most 64 simultaneously live arrays and at most 16,777,216 elements per array.

Dynamic arrays are move-only. Do not copy an owner with an ordinary initializer, pass it by value from a named binding, or return a named binding directly. Use move(values) to transfer ownership into another binding, a function parameter, or a function return. A function parameter owns the received handle and releases it when the function exits unless ownership is moved onward. Local owners are released at lexical-scope exit; array.free releases early and makes the binding unavailable.

Operations that change array contents (push, set, and resize) require the owning mutable binding declared with `mut`; they cannot be called through `&Array<int>` or `&mut Array<int>`. Read-only `array.get` and `array.length` calls may use either reference type without copying or transferring ownership. Reading and querying length do not require a mutable binding. Dynamic-array globals, struct fields, tuple elements, non-int elements such as `Array<float>`, general slices, nested dynamic arrays, and indexing syntax such as values[index] are not implemented in this subset. Use the named array.* operations shown above.

This is a deliberately partial 2.4 C-backend feature, not generic array support. Its GCC, Clang, sanitizer, ownership, and backend tests must pass on the exact release-candidate commit.

## Standard string and input library

YLang includes byte-oriented string helpers and a line reader for simple command-line programs:

```ylang
fn int main() {
    let name: owned_string = terminal.read_line("Name: ");
    print("Hello", name);
    print(string.length(name));
    return 0;
}

For prompted command-line input, prefer the typed `terminal.read_line`, `terminal.read_int`, `terminal.read_float`, and `terminal.read_bool` functions described in [TERMINAL.md](TERMINAL.md). The lower-level `io.read_line()` function remains available when a prompt is not needed.
```

- `string.length(value)` returns the number of bytes, not Unicode characters.
- `string.line_count(value)` counts newline-delimited lines. An empty string has zero lines; a trailing newline does not add an extra final empty line.
- `string.line_at(value, index)` returns an `owned_string` for the zero-based line index, preserves any carriage return before LF, so CRLF input retains the CR byte, and returns an empty owned string for an out-of-range index. Use `line_count` to validate the index; a valid blank line is also an empty string.
- `string.contains(value, needle)`, `string.starts_with(value, prefix)`, and `string.ends_with(value, suffix)` return `bool`.
- `string.concat(left, right)` returns a new string.
- `string.replace(value, needle, replacement)` returns a new string with every non-overlapping occurrence of `needle` replaced. An empty `needle` leaves the original string unchanged.
- `string.upper(value)` and `string.lower(value)` return case-converted copies using the C locale's byte-oriented character mapping; they are not Unicode-aware.
- Strings support lexicographic ordering with `<`, `<=`, `>`, and `>=`, using bytewise C-string ordering. Equality remains case-sensitive.
- The generated runtime tracks allocated strings until process exit, so repeated concatenation or case conversion in a long-running loop can increase memory use.
- `io.read_line()` reads one line from standard input and removes its trailing newline. At end-of-file it returns an empty string.
- `io.read_file(path)` reads an entire UTF-8/ASCII-compatible text file into a string. Only regular files are accepted; directories and other non-regular paths terminate the program with a runtime error. A file-open/read failure or embedded NUL byte also terminates the program; binary files are not supported by the string API.
- `io.try_read_file(path)` returns an `owned_string`. On success it contains the complete text (including an empty string for an empty file) and clears `io.last_error()`. On failure, including a directory or other non-regular path, it returns an empty owned string and records the cause in `io.last_error()`; check the error accessor to distinguish a failed read from a successfully read empty file. Embedded NUL bytes are rejected.
- `io.write_file_atomic(path, content)` writes to a uniquely created temporary file in the target directory, flushes it, then atomically replaces the target. It returns `true` on success or `false` on failure; a failure before replacement leaves the existing target untouched. It does not create missing parent directories.
- `io.last_error()` returns the latest text-I/O diagnostic, or `"No error"` after a successful operation. A later successful `try_read_file` or `write_file_atomic` clears the previous diagnostic.
- `io.write_file(path, content)` overwrites or creates a text file and returns `true` on success or `false` if it cannot open/write the file. It does not create missing parent directories.
- `fs.list_dir(path)` returns an `owned_string` with one entry name per line, excluding `.` and `..`. It is non-recursive and uses platform-dependent ordering. Newline-containing names are ambiguous; invalid/unreadable directories return an empty string.
- `fs.create_dir(path)` creates exactly one directory level and returns false if the target already exists, its parent is missing, or creation fails.
- `fs.move_path(source, destination)` and `fs.rename(source, destination)` move/rename files or directories and refuse destinations that already exist when checked. Cross-volume moves may fail; the pre-check is not an atomic no-replace guarantee against concurrent processes.
- `fs.remove(path)` removes a file or an empty directory; it is not recursive.
- `fs.is_file(path)` and `fs.is_dir(path)` identify regular files and directories, following symbolic links where supported.
- File paths are interpreted relative to the process working directory. File I/O is synchronous and currently has no structured error/exception type.
- `path.exists(path)` returns whether a path can be inspected with `stat`; it may return true for files, directories, or other filesystem objects.
- `path.basename(path)` returns the final path component, and `path.extension(path)` returns the suffix after the final dot (without the dot); a leading dot alone is not treated as an extension. These helpers use POSIX path separators.
- `image.open(path)` launches the platform default opener (`xdg-open` on Linux, `open` on macOS) without invoking a shell and returns whether the launcher exits successfully. It requires a desktop session and a registered handler; it opens the file in an external application and does not decode or draw the image in a YLang window.

## Terminal input and output

The C runtime exposes synchronous command-line helpers through `terminal.*`. `terminal.read_line(prompt)` returns an `owned_string`; `terminal.read_int(prompt)`, `terminal.read_float(prompt)`, and `terminal.read_bool(prompt)` parse one line and terminate with a runtime error on invalid input. Boolean input accepts `true/false`, `yes/no`, and `1/0`. `terminal.write(text)` and `terminal.write_line(text)` return a boolean write status and flush stdout. `terminal.clear()` emits ANSI clear-screen sequences, while `terminal.is_interactive()` checks whether stdin is attached to a terminal. EOF in line input returns an empty string. Raw key events and password input are not supported. See [std.terminal](TERMINAL.md).

## Owned strings — YLang 2.4 C-backend subset

The C backend supports the documented `owned_string` subset in YLang 2.4. Unlike legacy `string`, an `owned_string` local owns its tracked heap allocation and is released automatically when its scope ends. This addition is outside the stable 2.3.0 core compatibility contract and does not provide full Rust-style borrowing or lifetime checking.

```yl
fn int main() {
    let text: string = "YLang";
    let owner: owned_string = string.own(text);
    let next: owned_string = owned_string.concat(owner, "!");
    let transferred: owned_string = move(next);
    print(owner, transferred);
    return 0;
}
```

Use `string.own(value)` to clone borrowed text into owned storage. `owned_string.concat`, `owned_string.replace`, `owned_string.upper`, `owned_string.lower`, `io.read_line_owned()`, and `io.read_file_owned(path)` produce owned strings. Use `move(name)` to transfer an owned string or an owning struct into another local, an owning function parameter, or an owned return value. A struct with owned fields transfers as one unit; copying it or moving an owned field out is rejected. A function that returns an owned value should return `move(name)` for a local binding. Implicit copying of an owned binding is rejected; use `string.own(value)` when a separate owned copy is required.

The compiler emits releases on normal scope exit and before `return`, `break`, and `continue`. Reassigning an owned variable releases its previous value. For allocation diagnostics, run the resulting program with `YLANG_MEMORY_STATS=1`; if all owned values have been released and the program created no other retained legacy strings, live tracked allocations and bytes should be zero at process exit.

The unpromoted, narrow `borrowed_string` view can be used for function parameters that read text without taking ownership:

```yl
fn int report(text: borrowed_string) {
    print(text);
    print(string.length(text));
    return 0;
}

fn int main() {
    let message: owned_string = string.own("hello");
    report(message); // message remains owned by main
    return 0;
}
```

A `borrowed_string` parameter is read-only. The type is rejected for local/global variables, struct fields, array parameters, and function return values. It does not free the passed value; the caller must keep the owner alive for the duration of the call. Passing an unbound `owned_string` temporary to a borrowed parameter is rejected. This legacy parameter-only view is separate from the promoted local lexical `&T` / `&mut T` reference subset documented in [OWNERSHIP-AND-BORROWING.md](OWNERSHIP-AND-BORROWING.md).

Current limits: owned strings and owning structs require the C backend. Global owning storage, dynamic-array struct fields, and arrays of owning structs are rejected until their initialization and element cleanup rules are implemented. Direct `owned_string` struct fields and nested owning structs use generated recursive move/drop helpers; field reads are borrowed, whole owning-struct reassignment and moving fields out are rejected. Fixed-size local arrays of `owned_string` remain supported with explicit transfers and automatic reverse-order cleanup. The C backend also supports a conservative lexical `&T` / `&mut T` subset for local bindings, synchronous reference parameters, and tracked struct/tuple fields and indexed fixed-array elements. Shared borrows may read owned-array elements, but mutable borrows of owning array elements remain rejected until element-level drop glue exists. References cannot be returned, stored in globals or aggregates, or used across FFI; non-lexical lifetime inference and disjoint-field analysis are not implemented. Legacy `string` remains a borrowed C-string representation, and allocations produced by legacy string helpers may live until process exit. Do not treat these memory features as a security boundary or a claim of complete Rust-level memory safety.

## Path and desktop integration

```ylang
let file: string = io.read_line();
if (path.exists(file)) {
    print(path.basename(file), path.extension(file));
    let opened: bool = image.open(file);
    if (not opened) { print("Could not launch the default image/file viewer."); }
}
```

The `path` namespace exposes `exists`, `basename`, and `extension`. The `image.open(path)` convenience API starts the operating system's default file handler without passing the path through a shell, avoiding shell-metacharacter interpretation. This is OS integration rather than a built-in image decoder or a custom GUI image widget; native GUI bindings and in-process image decoding remain future work. These APIs currently target the POSIX systems supported by YLang.

## Standard math library

YLang provides a built-in `math` namespace for common floating-point operations. These calls are checked by the compiler and emitted as native C math-library calls.

```ylang
let root: float = math.sqrt(81.0);
let power: float = math.pow(2.0, 8.0);
let angle: float = math.sin(0.0);
let bounded: float = math.clamp(12.0, 0.0, 10.0);
```

Available functions (all arguments must be `float`, and all return `float`):

- Unary: `sqrt`, `sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `sinh`, `cosh`, `tanh`, `exp`, `log`, `log10`, `floor`, `ceil`, `round`, `abs`.
- Binary: `pow`, `atan2`, `min`, `max`, `hypot`.
- Three arguments: `clamp(value, low, high)`; a lower bound greater than the upper bound triggers a runtime error.

YLang does not implicitly convert integers to floats, so use float literals such as `9.0`. Domain errors and non-finite results follow the platform C math library behavior.

## 8. Conditions and loops

```ylang
if (age >= 18) {
    print("Adult");
} else if (age >= 13) {
    print("Teenager");
} else {
    print("Child");
}

loop() {
    if (done) {
        break;
    }
    continue;
}
```

Conditions must be boolean. `loop()` repeats indefinitely until `break` executes. `while` repeats while its condition is true, and `for` supports initializer, condition, and increment clauses. `continue` skips to the next iteration of the innermost loop. `break` is valid inside a loop or `switch`; `continue` is valid only inside a loop.

## 9. Functions

```ylang
fn int add(left: int, right: int) {
    return left + right;
}

fn int main() {
    print(add(20, 22));
    return 0;
}
```

Parameter and return types are explicit. Function overloading is not supported. A non-void function must return a value on supported control-flow paths. `main` has no parameters and returns `int` or `void`.

## 10. Modules and imports

A source file can import named functions or global variables from another `.yl` file:

```ylang
from "./system_data.yl" import system_data, system_prefix;

fn int main() {
    print(system_data(), system_prefix);
    return 0;
}
```

Import paths are resolved relative to the file containing the import, not the
process working directory. Imports are transitive: an imported module may import
names from another module. Every name used from another module must be imported
explicitly. Functions and globals declared in a module are visible inside that
module, but do not become visible to importers unless their names are imported.
Different modules may define private helpers with the same name.

The compiler rejects unknown imported names, conflicting or repeated imports,
imports of the program entry point, missing module files, and circular imports.
The root source file must define `main()`; an imported module cannot define it.
Imports are currently supported by the default C backend. The C backend
backend subset rejects multi-file imports explicitly until module-aware assembly
lowering is implemented.

## 11. Diagnostics and tooling

`check` reports parse and semantic/type diagnostics without invoking a native compiler. Diagnostics include an error code, file/line/column, source excerpt, caret, and a hint when one is available. `build` does not produce a successful executable if YLang diagnostics contain errors.

`fix input.yl -o output.yl` currently implements one high-confidence source transformation: changing a `pritn(...)` call typo to `print(...)` when no function named `pritn` is declared. It requires an output path and does not intentionally modify comment/string text. It is not a general repair engine. Always run `check` after applying a fix.

## JSON documents

The native `json.*` namespace parses and validates JSON without a third-party dependency. It supports nested objects and arrays, JSON escapes, and UTF-16 surrogate-pair decoding. Input is limited to 16 MiB and nesting to 128 levels.

- `json.parse(text)` validates and retains a JSON document as `owned_string`.
- `json.valid(text)` checks syntax and returns `bool`.
- `json.get(document, key)` returns a property as raw JSON; typed accessors include `json.get_string`, `json.get_int`, `json.get_float`, and `json.get_bool`.
- `json.has(document, key)` checks for an object property; `json.array_length` and `json.at` inspect arrays.
- `json.at` uses zero-based indices; a negative or out-of-range index returns an empty string and sets `json.last_error()`.
- `json.stringify(raw)` validates and copies an already-serialized JSON value. `json.pretty(raw)` formats one with two-space indentation.
- `json.escape(text)` encodes a YLang string as a JSON string literal; `json.last_error()` returns the latest diagnostic.

This remains a raw-document API, not a mutable JSON DOM: it does not construct typed objects or arrays from YLang values. YLang 2.3.0 added immutable raw-text builders (`json.object`, `json.array`, `json.set`, `json.remove`, and `json.push`); they accept validated JSON fragments and return new JSON strings, not a dynamic value tree. See [the JSON guide](JSON.md) for the current API and release boundary.

## Binary file I/O — YLang 2.4 C-backend subset

The optional `byte` scalar type is an unsigned 8-bit integer. `byte(value)` accepts an `int` or another fixed-width integer and checks that the source value is in the range 0..255; negative values and values above 255 terminate with a runtime error rather than wrapping or truncating. Fixed arrays can be declared as `let byte data[] = [byte(0), byte(255)];`; byte-array parameters also work with the block and stream APIs.

The binary file API includes `io.binary_size`, `io.read_u8`, `io.write_u8`, `io.read_bytes`, `io.write_bytes`, `io.read_binary_hex`, and `io.write_binary_hex`. Buffer functions accept a named byte array and return a byte count, or `-1` on error. Hex helpers remain limited to 16 MiB per call.

Dynamic byte buffers are available through opaque integer handles: `io.buffer_new`, `io.buffer_slice`, `io.buffer_length`, `io.buffer_capacity`, `io.buffer_get`, `io.buffer_set`, `io.buffer_push`, `io.buffer_resize`, `io.buffer_clear`, `io.buffer_free`, `io.buffer_load`, and `io.buffer_save`. Buffers grow automatically, are limited to 256 MiB each, and at most 64 may be live. Resizing to a larger length zero-fills new bytes. Invalid handles or indices return documented sentinel values/false. Slices are non-owning views that share parent storage and cannot be resized. Freeing a buffer invalidates that buffer and every nested descendant slice. Buffers not explicitly freed are released during normal runtime cleanup.

Endian-aware scalar helpers are available for unsigned 16-, 32-, and 64-bit values in both little- and big-endian forms: `io.read_u16_le/be`, `io.read_u32_le/be`, `io.read_u64_le/be` and matching `io.write_u16_le/be`, `io.write_u32_le/be`, `io.write_u64_le/be`. 64-bit reads return the raw bit pattern through signed `int`, so values with the high bit set appear negative; `-1` is also the failure sentinel.

Streaming uses `io.stream_open_read(path)`, `io.stream_open_write(path)`, `io.stream_read(handle, byte_array)`, `io.stream_write(handle, byte_array)`, and `io.stream_close(handle)`. Stream reads return zero at EOF and `-1` on error. The runtime supports up to 64 simultaneous streams and closes remaining handles during normal cleanup. Streaming is synchronous and currently has no seek or async operation.

The documented 2.4 binary I/O facilities are synchronous and supported by the C backend only. They do not provide memory-mapped files or asynchronous streams. Text file APIs remain separate.
 
## 12. Unsupported features and implementation limits

The following are not supported by the current language subset: classes, methods on structs, inheritance, payload enums, generic `Option<T>`/`Result<T, E>`, exception syntax (`try`/`catch`), generics, general-purpose borrowing beyond the bounded local lexical `&T` / `&mut T` subset, returning arrays, nested/const arrays, and a dedicated LLVM/native backend. Fixed-size arrays support indexed access; the separate move-only dynamic `Array<int>` API uses named `array.*` operations and does not support indexing syntax. The tested C-backend raw-pointer subset supports typed `*T` / `*mut T` for scalar/fixed-width, enum, non-owning struct/tuple, string-view, handle, and nested-pointer targets. Address creation is limited to named places and struct/tuple fields; pointers to owned storage and dynamic arrays are rejected. Dereference, write, and pointer offset require explicit `unsafe`; the compiler provides no automatic lifetime, provenance, bounds, alignment, or alias analysis. See [MEMORY-MODEL.md](MEMORY-MODEL.md) and [OWNERSHIP-AND-BORROWING.md](OWNERSHIP-AND-BORROWING.md) for exact limits. Typed structs and enums are documented as YLang 2.4 extensions in [the struct reference](STRUCTS.md) and [the enum reference](ENUMS.md); they remain outside the stable 2.3 core compatibility contract. `class`, `try`, and `catch` may be tokenized as reserved words but are not valid executable constructs.

The compiler generates C, so native code inherits ordinary process privileges and is not sandboxed. Some formatted string values are stored until process exit; creating many such values in a long-running loop can increase memory consumption. YLang 2.4 includes a limited `owned_string` move/cleanup model and conservative lexical `&T` / `&mut T` reference checks, but does not provide general lifetime inference, non-lexical lifetimes, a complete borrow checker, or a garbage collector. Do not assume Rust-like memory-safety guarantees.

## Unicode characters (`chr`)

`char` remains the existing one-byte, ASCII-oriented type. Use `chr` when a value represents a Unicode scalar value. A `chr` stores one Unicode code point, not a UTF-8 byte sequence. The valid range is U+0000 through U+10FFFF, excluding U+D800 through U+DFFF (the surrogate range).

The built-in `std` namespace provides:

- `std::chr(code: int): chr` converts a Unicode scalar value to `chr`. It raises a runtime error for a negative value, a value above U+10FFFF, or a surrogate.
- `std::ord(value: chr): int` returns the Unicode code point.

Printing a `chr` writes its UTF-8 encoding. For example:

```ylang
fn int main() {
    let smile: chr = std::chr(128512);
    print(smile);
    print(std::ord(smile));
    return 0;
}
```

This prints the character 😀 and then `128512`. `chr` is not implicitly interchangeable with `char`, `byte`, or integer types; use the conversion functions explicitly.


The same typed readers are also available through the shorter built-in `input.*` namespace: `input.int()`, `input.float()`, `input.string()`, and `input.bool()`. Each accepts zero arguments or one optional prompt. Existing `terminal.read_*` calls remain compatible.
