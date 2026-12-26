<p align="center">
  <img src="https://raw.githubusercontent.com/Yassine-Jemi01/ylang/main/website-app/public/ylang-icon.svg" alt="YLang" width="240">
</p>

<p align="center"><strong>A small, compiled programming language for native applications.</strong></p>

<p align="center">
  <a href="https://github.com/Yassine-Jemi01/ylang/actions">CI</a> ·
  <a href="https://yassine-jemi01.github.io/ylang/learn/">The Book</a> ·
  <a href="https://yassine-jemi01.github.io/ylang/docs.html">Documentation</a> ·
  <a href="https://github.com/Yassine-Jemi01/ylang/releases/latest">Latest Release</a> ·
  <a href="https://github.com/Yassine-Jemi01/ylang">Source</a>
</p>

YLang is a statically typed, compiled programming language written in C17. It compiles `.yl` source files to C, then uses GCC or Clang to produce native executables. The project focuses on readable syntax, explicit types, predictable behavior, useful compiler diagnostics, and a practical standard library.

## YLang 2.4 Mango

**YLang 2.4.0.1 is the latest maintenance release in the stable YLang 2.4 Mango line.** It expands the language and compiler while keeping the C17 backend and GCC/Clang toolchain as the supported native compilation path.

The release includes:

- Return-type-first `fn` declarations, explicit mutability, and fixed-width signed and unsigned integer types.
- Structs, unit enums, exhaustive `match`, integer `switch`, tuples, and bounded arrays.
- Explicit ownership and move checks, a conservative local lexical borrowing subset, and typed raw pointers that require `unsafe` operations.
- A partial C ABI import path for supported C declarations and compatible libraries.
- Standard-library modules for strings, files, JSON, HTTP, binary I/O, terminal UI, random values, and more.
- Optional SDL2-based GUI, Game2D, and Voice runtimes.
- VS Code, Vim, Neovim, and Zed editor integrations, plus YLanglings learning exercises.
- Native build and test workflows for Linux, macOS, Windows UCRT64, and the tested FreeBSD compiler/runtime surface, with platform-specific limitations documented.

Some language and runtime features are deliberately limited subsets. In particular, YLang does not provide a complete borrow checker, general-purpose generics, traits, a complete lifetime system, or full platform parity. Optional runtimes may require platform-specific dependencies.

See the [2.4.0.1 maintenance release notes](https://github.com/Yassine-Jemi01/ylang/releases/tag/v2.4.0.1), [2.4 language roadmap](docs/ROADMAP-2.4.0.md), and [2.4.0 language changelog](docs/CHANGELOG-2.4.0.md) for the exact supported scope and known limitations.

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

The compiler is created at `build/ylang`.

Compile and run a program:

```sh
./build/ylang check hello.yl
./build/ylang build hello.yl -o hello
./hello
```

On macOS, use Homebrew GNU Make (`gmake`) instead of the system BSD Make.

## Install

The Bash installer supports **Linux and macOS**. It detects installed editor command-line tools and lets you choose VS Code, VSCodium/Code - OSS, Vim, Neovim, or all detected editors. On Linux it configures existing local users and prepares Vim/Neovim support for new accounts through `/etc/skel`. On macOS it configures the current user.

```sh
curl -fsSL https://raw.githubusercontent.com/Yassine-Jemi01/ylang/main/install.sh | bash
```

On Linux, the shared installation uses `/usr/local` and requires sudo. On macOS, the installer uses the Homebrew prefix (for example, `/opt/homebrew` on Apple Silicon) and GNU Make; it only requests elevated permissions if that prefix is not writable. Install the Xcode Command Line Tools, Homebrew, and Node.js/npm first if you want the VS Code extension installed.

See the [installation guide](docs/INSTALL.md) for prerequisites, custom prefixes, and platform details.

## Tools

- **[YSPM](https://github.com/Yassine-Jemi01/yspm)** — native Linux system package manager. YLang 2.4.0.1 is also published as a Linux x86-64 `.yspkg` package for compatible YSPM systems; see the [packaging guide](docs/YSPM.md).
- **[YLanglings](tools/ylanglings/README.md)** — compiler-backed exercises for learning YLang. Install with `make install-ylanglings PREFIX="$HOME/.local"`.
- **[Standard library](stdlib/)** — source modules shipped with the compiler.
- **[Editor support](editors/)** — integrations and setup instructions for VS Code, Vim, Neovim, and Zed.

## Documentation

- [Getting started and language book](https://yassine-jemi01.github.io/ylang/learn/)
- [Language reference](docs/language-spec.md)
- [CLI reference](docs/CLI.md)
- [Platform support](docs/online-book/src/platform-support.md)
- [Security model](docs/SECURITY.md)
- [YSPM packaging](docs/YSPM.md)

## Project status

YLang 2.4.0.1 is the latest maintenance release in the stable 2.4 Mango series. The C17 backend with GCC or Clang is the supported code-generation path. CI passes on Linux, macOS, Windows UCRT64, and the tested FreeBSD native compiler/runtime surface; this does not imply complete feature parity or identical packaging on every OS. The release documentation defines the supported feature subsets and platform-specific limitations; experimental or deferred capabilities should not be assumed to work beyond those documented boundaries.

YLang does not claim Rust-level memory safety and is not a security sandbox. Programs run with the permissions of the user who launches them.

## License

YLang is released under the [MIT License](LICENSE).
