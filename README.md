<p align="center">
  <img src="https://raw.githubusercontent.com/Yassine-Jemi01/ylang/main/website-app/public/ylang-icon.svg" alt="YLang" width="220">
</p>

<p align="center"><strong>A small, statically typed language for native applications.</strong></p>

<p align="center">
  <a href="https://github.com/Yassine-Jemi01/ylang/actions">CI</a> ·
  <a href="https://yassine-jemi01.github.io/ylang/learn/">The Book</a> ·
  <a href="https://yassine-jemi01.github.io/ylang/docs.html">Documentation</a> ·
  <a href="https://github.com/Yassine-Jemi01/ylang/releases/latest">Latest Release</a> ·
  <a href="https://github.com/Yassine-Jemi01/ylang">Source</a>
</p>

YLang is a compiled programming language with explicit types, readable syntax, ownership-aware values, and a practical standard library. The compiler is written in C17 and currently translates .yl source files to C, then uses GCC or Clang to produce native executables.

## Current release: YLang 2.4.0.1 Mango

**2.4.0.1 is the latest maintenance release in the stable 2.4 Mango series.** It keeps the 2.4 language baseline and C backend while improving the standard library, developer tools, diagnostics, and platform reliability.

### Language and compiler

- Return-type-first function declarations, explicit let/mut, fixed-width integer types, and checked conversions.
- Structs, unit enums, exhaustive match, integer switch, tuples, and bounded owned arrays.
- Explicit ownership and move checking, a conservative lexical borrowing subset, and typed raw pointers with unsafe operations.
- A partial, import-only C ABI path for supported declarations and compatible native libraries.
- Compiler commands for checking, building, debugging, emitting C, and applying a narrow set of safe fixes.

### Standard library additions

- std.fs: directory listing, directory creation, moving/renaming and removing paths, and file/directory inspection.
- std.string: zero-based line counting and line extraction for newline-delimited text.
- std.process: synchronous direct executable launch, stdout capture, and explicitly opt-in shell execution. The initial API accepts no extra arguments; captured output is capped at 64 MiB.
- input.int(), input.float(), input.string(), and input.bool() for typed terminal input with optional prompts.
- std.http: synchronous GET/POST/custom requests, bounded async task handles (`request_async`/`await`), response status/headers/error inspection, and bounded pull-based streaming (including a binary-safe buffer API). The C backend uses libcurl; buffered responses are limited to 8 MiB, and streaming uses fixed-size per-stream buffers.
- Other modules cover strings, JSON, binary I/O, terminal/TUI, random values, and other common tasks.

HTTP build requirement: install libcurl development files and `pkg-config` only when building a program that calls `http.*`. The compiler and non-HTTP programs do not require libcurl, and `ylang check` can validate HTTP calls without linking the HTTP runtime. See the [HTTP and API Requests guide](docs/HTTP.md) for platform-specific packages, API contracts, timeouts, TLS behavior, and streaming limits.

### Developer experience

- YLanglings exercises, including ylanglings -v and ylanglings --version.
- Debugger preflight checks with actionable GDB/LLDB guidance.
- More precise parser diagnostics and CI validation that compiler diagnostic codes are represented in the public catalog.
- VS Code 0.8.2, Vim, Neovim, and Zed editor support. The VS Code extension provides completion and signature help for I/O, terminal, typed-input, and all seven filesystem APIs.
- Optional SDL2-based GUI, Game2D, and Voice runtimes; these require their documented native dependencies.

See the [2.4.0.1 release](https://github.com/Yassine-Jemi01/ylang/releases/tag/v2.4.0.1), [maintenance changelog](docs/CHANGELOG-2.4.0.1.md), [2.4 language changelog](docs/CHANGELOG-2.4.0.md), and [platform support guide](docs/online-book/src/platform-support.md).

## Example

```yl
const LIMIT: int = 100;

fn int main() {
    let start: int = 40;
    mut answer: int = start + 2;

    if (answer < LIMIT) {
        print("Hello from YLang:", answer);
    }

    return 0;
}
```

## Build from source

Requirements: a C17 compiler (GCC or Clang) and GNU Make.

```sh
git clone https://github.com/Yassine-Jemi01/ylang.git
cd ylang
make
make test
```

The compiler is created at build/ylang. Check and build a program:

```sh
./build/ylang check hello.yl
./build/ylang build hello.yl -o hello
./hello
```

Useful CLI commands include ylang help, ylang version, ylang emit-c FILE.yl, and ylang debug FILE.yl. On macOS, use Homebrew GNU Make (gmake) instead of the system BSD Make.

## Install

The Bash installer supports **Linux and macOS**. It detects installed editor command-line tools and can configure VS Code, VSCodium/Code - OSS, Vim, and Neovim. The `curl` command below is only used to download the installer script; YLang's HTTP standard-library API is a separate feature backed by libcurl.

```sh
curl -fsSL https://raw.githubusercontent.com/Yassine-Jemi01/ylang/main/install.sh | bash
```

On Linux, the shared installation uses /usr/local and requires sudo. On macOS, it uses the Homebrew prefix and GNU Make. See the [installation guide](docs/INSTALL.md) for prerequisites and custom prefixes.

**Platform note:** Windows native compiler/runtime checks target 64-bit MSYS2 UCRT64; the Bash installer does not currently provide Windows installation. FreeBSD has tested native compiler/runtime coverage, but that does not imply a packaged installer or full feature parity. See the [platform support guide](docs/online-book/src/platform-support.md) before choosing a target.

## Tools

- **[YSPM](https://github.com/Yassine-Jemi01/yspm)** — YLang's native Linux package manager. A Linux x86-64 .yspkg for YLang 2.4.0.1 is available for compatible YSPM systems; see [packaging](docs/YSPM.md).
- **[YLanglings](tools/ylanglings/README.md)** — compiler-backed exercises for learning and practicing YLang. Install with make install-ylanglings PREFIX="$HOME/.local".
- **[Standard library](stdlib/)** — modules shipped with the compiler.
- **[Editor integrations](editors/)** — setup and support for VS Code, Vim, Neovim, and Zed.

## Documentation

- [Getting started and language book](https://yassine-jemi01.github.io/ylang/learn/)
- [Language specification](docs/language-spec.md)
- [CLI reference](docs/CLI.md)
- [Platform support](docs/online-book/src/platform-support.md)
- [Security model](docs/SECURITY.md)
- [YSPM packaging guide](docs/YSPM.md)

## Project status and scope

The supported code-generation path in 2.4 is **C17 → GCC/Clang**. LLVM, a self-hosted compiler, general-purpose generics, traits, a complete borrow checker/lifetime system, async process handles, and broader FFI are not part of this release. Ownership and borrowing checks are useful but deliberately limited; YLang does not claim Rust-level memory safety and is not a security sandbox.

The project targets a practical, portable language with clearly documented feature and platform boundaries. Experimental or deferred work should not be treated as supported until it is documented and covered by the release checks.

## License

YLang is released under the [MIT License](LICENSE).
