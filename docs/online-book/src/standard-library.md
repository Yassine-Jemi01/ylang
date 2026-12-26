# The Standard Library

YLang's standard library provides built-in namespaces for common tasks. The available surface is defined by the implementation and its reference documents; do not assume that a similarly named function from C, Python, Rust, or another language exists in YLang or behaves the same way.

This chapter is an orientation guide. For exact function signatures, accepted argument types, error behavior, and backend support, consult the [Complete Language Specification](reference/language-spec.md) and the feature-specific references linked below.

## Available namespaces

The current documentation covers namespaces such as:

- `math` for supported mathematical operations.
- `random` for seeded pseudo-random integers, floats, and booleans. It is not suitable for cryptographic secrets; see the [random module reference](reference/random.md).
- `string` for string inspection and explicit parsing/conversion helpers.
- `io` for console and file-related operations.
- `path` for path-related checks.
- `image` for supported image-related operations.
- `json` for parsing, validation, typed field access, escaping, and formatting. YLang 2.4.0 includes immutable raw-text builders; see [JSON support](reference/JSON.md).
- `fs` for text-file helpers layered over `io`, owned reads, atomic writes, and the 2.4.0.1 directory listing, creation, move/rename, removal, and type-inspection APIs.
- `env.get(name)` for reading a process environment variable without launching a shell.
- `process` for direct synchronous program execution, stdout capture, and explicit shell invocation; see [Process Execution](process.md).
- `http` for optional synchronous requests and bounded pull-based streaming through libcurl; see [HTTP and API Requests](reference/HTTP.md) and [HTTP Streaming](reference/HTTP-STREAMING.md).
- `terminal` for line-oriented console input/output, and `tui` for raw-key terminal applications; see [Terminal UI](tui.md).
- `ansi` for composable ANSI styles, colors, cursor movement, and screen sequences without initializing `tui`; see the [ANSI reference](reference/ANSI.md).
- `voice` for local audio playback and callback-backed HTTP stream playback through SDL2_mixer; see [Voice and Audio Playback](voice-audio.md).

The namespaces do not all have the same dependency requirements. Core source modules ship with YLang; GUI, Game2D, Voice, and some HTTP functionality depend on optional native libraries. Check the feature reference and platform guide before relying on a native integration.

## Random values

Import `std.random` to use `random.integer(minimum, maximum)`, `random.decimal()`, `random.boolean()`, and `random.seed(value)`. Integer bounds are inclusive; decimal values are in `[0.0, 1.0)`. Seeding makes sequences reproducible for tests and simulations. The xorshift64* generator is not cryptographically secure and must not be used for passwords, tokens, or keys. See the [random module reference](reference/random.md).

## Strings and parsing

Text values often arrive from files, console input, or network responses. Do not treat text as a number simply because it contains digits. Use the documented parsing and validation helpers when converting text into a numeric value.

The documented helpers include `string.is_int(text)`, which checks whether the full text is a valid signed integer representation, and `string.parse_int(text)`, which parses integer text with failure handling. Consult the specification for exact accepted formats and failure behavior.

When handling untrusted or user-provided text, validate the result before using it in arithmetic or as an index, path, or other control value. For JSON, use `json.parse`, typed getters, and `json.last_error`; use `json.escape` when inserting user-provided text into a JSON string. The immutable `json.object`, `json.array`, `json.set`, `json.remove`, and `json.push` helpers build raw JSON text without introducing a dynamic JSON value tree.

## Files, paths, and environment

Use the documented `io` and `path` operations for file-related work instead of relying on the current working directory or hand-built path assumptions. Paths can be interpreted differently across platforms, so test the same operation on every platform your application claims to support.

The `env.get(name)` helper reads a process environment variable without launching a shell. Environment variables may contain missing, empty, or unexpected values; check the documented return behavior and validate the value before depending on it. Avoid storing secrets in source code or printing sensitive environment values to logs.

See [Binary I/O](binary-io.md) for byte-oriented file access and its current limits. HTTP streaming can copy raw response chunks into reusable byte buffers with `http.stream_read_buffer`; do not use the text-only `http.stream_read` API for binary payloads. If a text chunk contains an embedded NUL byte, `http.stream_read` records a stream error, terminates that stream, and discards queued text bytes.

## JSON documents
## Building JSON text (included in 2.4.0)

YLang 2.4.0 includes immutable raw-text builders. The [JSON reference](reference/JSON.md) contains a complete example in which `json.object` and `json.array` create containers, `json.escape` encodes user text, and `json.set`, `json.push`, and `json.remove` return new owned strings. The original values are never modified in place. These builder functions are part of the 2.4.0 stable release.


The JSON API represents a document and extracted values as JSON text held in owned strings; it does not create a dynamic object tree. For input containing duplicate object keys, getters return the first value; `json.set` replaces that key and removes later duplicates, while `json.remove` removes all copies. Use `json.parse` or `json.valid` before trusting input, check optional keys with `json.has`, and inspect `json.last_error()` after a failed lookup or typed conversion.

YLang 2.2.0 introduced parsing, accessors, escaping, and pretty-printing. YLang 2.3.0 adds the immutable builders `json.object`, `json.array`, `json.set`, `json.remove`, and `json.push`. Builder values must be valid raw JSON fragments; use `json.escape` to construct a JSON string literal. Each builder returns a new owned string rather than mutating the original. See the [JSON reference](reference/JSON.md) for limits and exact behavior.

## Owned dynamic arrays (2.4 C-backend subset)

YLang 2.4.0 includes an initial, bounded `Array<int>` API:

- array.new(capacity) creates an empty owned array.
- array.push(values, value) appends an integer.
- array.get(values, index) reads an element with a runtime bounds check.
- array.set(values, index, value) updates an existing element.
- array.resize(values, length) changes the logical length and zero-initializes new elements.
- array.length(values) returns the number of elements.
- array.free(values) releases the array and consumes its owner.

The array is move-only. Declare a binding with mut before calling push, set, or resize, and use move(values) to transfer ownership to another binding, a function, or a return value. Local owners are cleaned up when their scope exits. This API currently stores int values only and is supported only by the C backend. It is not the general `Array<T>` / slice system proposed by the broader roadmap; `Array<float>`, dynamic slices, nested arrays, and arrays in globals or aggregate fields remain unsupported.
## HTTP requests

The HTTP namespace is an experimental integration and may require libcurl at build or runtime. Network access introduces failures that ordinary local calculations do not have: a server can be unreachable, return an error status, send unexpected content, or redirect a request.

Read [HTTP and API Requests](reference/HTTP.md) and the [Security Model](reference/SECURITY.md) before using these APIs. Do not assume that HTTP requests are asynchronous or that they provide a sandbox. Apply timeouts, validate responses, and avoid sending credentials to an untrusted destination.

## Backend and platform support

The C backend is the only supported code-generation backend. A source file that checks successfully may still encounter native compiler or platform-specific build restrictions.

For a library feature that matters to your project:

1. Find its exact reference page.
2. Confirm required native libraries and build dependencies.
3. Check whether your selected backend and platform support it.
4. Build a minimal example and test its success and failure paths.
5. Keep the example in your project's tests so regressions are easy to detect.

The [Compiler Error Codes](reference/error-codes.md) page includes diagnostics for unknown standard-library namespaces.

## Optional graphical helpers

GUI, Game2D, and Voice are optional and have their own SDL2 requirements. Voice additionally requires SDL2_mixer. See [Voice and Audio Playback](voice-audio.md) for setup and the current playback API. They are not required for ordinary command-line programs. Start with [GUI and Game2D](gui-game2d.md) if you need windows, input, or simple 2D drawing.

## Practice

Write a small program that converts a string containing an integer into a numeric value using the documented helper. Test both valid and invalid text. Then choose one path or environment operation and document what happens when its input is missing or unexpected.

## Writing standard-library modules in 2.4.0

The 2.4.0 syntax uses the same function form in application code and standard-library source modules. Put the return type before the function name, and put each parameter name before its type:

```ylang
fn bool path_exists(path: string) {
    return io.file_exists(path);
}

fn void print_message(message: string) {
    terminal.write_line(message);
}
```

Bindings are explicit: use `let name: Type` for immutable locals, `mut name: Type` for reassigned locals, and `const LIMIT: int` for compile-time constants. Legacy 2.3 declarations (`function name(Type value) -> Type`) remain accepted for migration, but new modules should use the 2.4 form. See the 2.4 language specification and release roadmap for the stable contract.

## Unicode scalar helpers

YLang 2.4 adds the built-in `chr` type for Unicode scalar values. `char` remains a one-byte ASCII-oriented type.

- `std::chr(code: int): chr` validates and converts a Unicode code point. Valid values are 0 through U+10FFFF, excluding U+D800–U+DFFF.
- `std::ord(value: chr): int` returns the code point.

Printing a `chr` writes its UTF-8 encoding. These helpers are built into the compiler/runtime and do not require a TUI import.

## Source-module inventory

The shipped source modules are resolved through `std.<module>` imports. The module names and main API families are:

| Module | Main operations |
| --- | --- |
| `std.math` | `sqrt`, trigonometry, exponentials/logarithms, rounding, `pow`, `atan2`, `min`, `max`, `hypot`, `clamp` |
| `std.random` | `integer`, `decimal`, `boolean`, `seed` |
| `std.string` | `length`, `own`, `contains`, prefix/suffix checks, `concat`, `replace`, case conversion, `parse_int`, `is_int`, `line_count`, `line_at` |
| `std.io` | line/file reads, owned reads, try-read, writes, atomic writes, existence and last-error access |
| `std.path` | `exists`, `basename`, `extension` |
| `std.fs` | text-file helpers, owned reads, atomic writes, directory listing/creation, move/rename, removal, file/directory inspection |
| `std.json` | parse/validate/stringify/pretty, immutable object/array builders, set/remove/push, typed getters and array access |
| `std.http` | GET/POST/request helpers, async task request, status, response headers, error access; see the HTTP references for task/stream APIs |
| `std.env` | `get` |
| `std.process` | synchronous direct launch, stdout capture, explicit shell execution |
| `std.binary` | byte and endian-aware I/O, streams, dynamic byte buffers |
| `std.terminal` | line and typed input, writes, clear, interactive check |
| `std.ansi` | composable styles, foreground/background colors, cursor and screen sequences |
| `std.tui` | raw-key input, terminal dimensions, cursor, clear, sleep, error access |
| `std.image` | open a path with the operating system's default application |
| `std.gui`, `std.game2d` | optional SDL2 window, input, drawing, frame and collision helpers |
| `std.voice` | optional SDL2_mixer playback, stream playback, state, volume and lifecycle |

The `chr` conversions `std::chr(int)` and `std::ord(chr)` are compiler/runtime built-ins rather than functions from the `std.chr` source module. The exact binary-buffer and HTTP streaming operations are documented in [Binary I/O](binary-io.md) and [HTTP Streaming](reference/HTTP-STREAMING.md).

## Optional dependency and portability notes

- The compiler's only supported code-generation backend is C17, invoked through GCC or Clang.
- HTTP functionality depends on the libcurl support available to the selected build.
- GUI and Game2D require SDL2 development/runtime support. The promoted headless lifecycle tests use Linux dummy video; they do not prove physical display support on every platform.
- Voice requires SDL2_mixer. Mock/headless lifecycle coverage does not prove every physical device or codec path.
- TUI uses terminal capabilities and is intended for interactive terminals; it is not required for ordinary console I/O.
- `std.random` uses xorshift64* and is not cryptographically secure.


## Terminal input and output

For typed user input, prefer the concise synchronous `input.*` namespace: `input.int()`, `input.float()`, `input.string()`, and `input.bool()` each accept an optional prompt. The legacy `terminal.read_*` functions remain supported. The dedicated [Terminal Input and Output](terminal-input.md) chapter explains return types, validation, output, and the difference between line input and raw-key TUI input.


## Filesystem helpers (`std.fs`)

The 2.4.0.1 maintenance line adds directory operations:

- `fs.list_dir(path)` returns an owned, newline-separated list of entry names. It is non-recursive and does not guarantee ordering.
- `fs.create_dir(path)` creates one directory level.
- `fs.move_path(source, destination)` and `fs.rename(source, destination)` move or rename files and directories.
- `fs.remove(path)` removes a file or an empty directory; it never recursively deletes a tree.
- `fs.is_file(path)` and `fs.is_dir(path)` inspect filesystem entry types.

The listing format cannot unambiguously represent filenames containing newline characters. Invalid or unreadable directories produce an empty listing. Move operations may fail across volumes, and checking that a destination is absent is not an atomic no-replace guarantee when another process changes it concurrently.


### Working with newline-delimited text

- `string.line_count(value)` counts newline-delimited lines. Empty text has zero lines, and a trailing newline does not add an extra final line.
- `string.line_at(value, index)` returns an owned line by zero-based index and preserves CR bytes before LF (including CRLF input). Out-of-range indexes return an empty owned string.

These helpers make the newline-delimited result from `fs.list_dir` practical to iterate without requiring a generic string array. For the full walkthrough of all seven filesystem operations and a complete directory workflow, continue to [Filesystem Work](filesystem.md).
