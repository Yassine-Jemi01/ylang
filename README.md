<p align="center">
  <img src="https://raw.githubusercontent.com/Yassine-Jemi01/ylang/main/website-app/public/ylang-logo-light.svg" alt="YLang" width="240">
</p>

<p align="center"><strong>A small, compiled programming language for native applications.</strong></p>

<p align="center">
  <a href="https://github.com/Yassine-Jemi01/ylang/actions">CI</a> ·
  <a href="https://yassine-jemi01.github.io/ylang/learn/">The Book</a> ·
  <a href="https://yassine-jemi01.github.io/ylang/docs.html">Documentation</a> ·
  <a href="https://github.com/Yassine-Jemi01/ylang">Source</a>
</p>

YLang is written in C17. It compiles `.yl` source files to C and uses GCC or Clang to produce native executables. The project focuses on readable syntax, explicit types, useful compiler diagnostics, and a practical standard library.

## YLang 2.4

YLang 2.4 is the current development milestone, and its planned feature scope is now frozen. Work is focused on bug fixing, edge-case testing, platform reliability, YSPM, and YLanglings. Future additions will be small, independently tested improvements rather than large language redesigns. The milestone is in stabilization; this announcement does not itself publish a stable release.

The 2.4 milestone includes:

- A redesigned declaration syntax with explicit mutability and fixed-width integers.
- Structs, unit enums, exhaustive `match`, tuples, and bounded arrays.
- Explicit ownership/move checks, a conservative local lexical `&T` / `&mut T` subset, and the documented bounded unsafe `*int` / `*mut int` subset. General lifetime analysis and composite pointers are deferred. See the roadmap for exact limits.
- Standard-library modules for strings, files, JSON, HTTP, binary I/O, terminal UI, and more.
- Optional GUI, game, and voice runtimes.
- VS Code, Neovim, and Zed editor integrations.
- Native build and test workflows for Linux, macOS, and Windows, with platform-specific limitations documented.

See the [2.4 roadmap](docs/ROADMAP-2.4.0.md) and [2.4 changelog](docs/CHANGELOG-2.4.0.md) for the exact scope and known limitations. A feature being part of the milestone does not imply that every platform supports every optional runtime.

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

## Tools

- **[YSPM](https://github.com/Yassine-Jemi01/yspm)** — native Linux system package manager. YLang can be built as a `.yspkg` package; see the [packaging guide](docs/YSPM.md).
- **[YLanglings](tools/ylanglings/README.md)** — offline, compiler-backed exercises for learning YLang. Install with `make install-ylanglings PREFIX="$HOME/.local"`.
- **[Standard library](stdlib/)** — source modules shipped with the compiler.
- **[Editor support](editors/)** — integrations for VS Code, Neovim, and Zed.

## Documentation

- [Getting started and language book](https://yassine-jemi01.github.io/ylang/learn/)
- [Language reference](docs/language-spec.md)
- [CLI reference](docs/CLI.md)
- [Platform support](docs/online-book/src/platform-support.md)
- [Security model](docs/SECURITY.md)
- [YSPM packaging](docs/YSPM.md)

## Project status

YLang 2.4 is in its stabilization phase. Its feature scope is frozen; the current focus is correctness, regression coverage, packaging, learning materials, and documentation. General-purpose generics, traits, and a complete lifetime system are not part of the current 2.4 scope.

YLang does not claim Rust-level memory safety and is not a security sandbox. Programs run with the permissions of the user who launches them.

## License

YLang is released under the [MIT License](LICENSE).
