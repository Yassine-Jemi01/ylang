# Native Windows support

YLang 2.4 supports a defined native Windows surface on 64-bit Windows using MinGW-w64 from the MSYS2 UCRT64 environment. CI exercises the compiler and native executables, relative imports, standard input, the synchronous process API, HTTP request/task and redirect behavior, TUI console restoration, YLanglings, and optional SDL2 GUI/Voice builds. This is scoped platform support, not a claim of complete feature parity.

MSVC is not a supported build toolchain. Features not covered by the UCRT64 tests are not implied to be portable to Windows.

## 1. Install MSYS2 and the toolchain

Install MSYS2 from https://www.msys2.org/, then open the **MSYS2 UCRT64** terminal (not the plain MSYS terminal).

Update the package database and install the tools:

    pacman -Syu
    pacman -S mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-SDL2 mingw-w64-ucrt-x86_64-SDL2_mixer mingw-w64-ucrt-x86_64-curl mingw-w64-ucrt-x86_64-pkgconf make python

Ensure the UCRT64 bin directory is on PATH when using YLang from a Windows terminal:

    C:\msys64\ucrt64\bin

The exact directory can differ if MSYS2 was installed somewhere other than C:\msys64.

## 2. Build the compiler

Clone the repository from the UCRT64 terminal and build:

    git clone https://github.com/Yassine-Jemi01/ylang.git
    cd ylang
    make clean all CC=gcc
    ./build/ylang.exe --version

Run the regression suite where the command dependencies are available:

    make test CC=gcc

Windows CI currently runs a focused native smoke suite rather than claiming that every POSIX-only shell integration test has been ported.

## 3. Compile a native Windows program

Create hello.yl:

    function main() -> int {
        print("Hello, Windows");
        print("Answer:", 40 + 2);
        return 0;
    }

Then:

    ./build/ylang.exe check hello.yl
    ./build/ylang.exe build hello.yl -o hello.exe
    ./hello.exe

The default C backend generates C and invokes GCC or Clang. Use a compiler executable that is available in the environment's PATH.

## 4. Multi-file imports

Relative imports work from the importing source file:

    from "./math.yl" import answer;

YLang treats Windows paths case-insensitively when deduplicating resolved modules. The module search environment variable uses Windows' semicolon-separated path-list convention:

In the MSYS2 UCRT64 shell, use forward slashes in drive paths:

    export YLANG_PATH='C:/dev/ylang-libs;D:/shared/ylang'

In PowerShell, use:

    $env:YLANG_PATH = "C:/dev/ylang-libs;D:/shared/ylang"

## 5. Optional GUI and Game2D

The compiler can validate GUI calls without SDL2 or libcurl, but GUI builds require SDL2 development files and pkg-config. Programs using the documented HTTP namespace additionally require the UCRT64 libcurl package and pkg-config; see [HTTP and API Requests](HTTP.md). The UCRT64 package command above installs both.

The Windows CI job also verifies the YLang 2.4 syntax/mutability surface, portable standard input, native `std.process`, HTTP task/redirect behavior, TUI console restoration, YLanglings lifecycle/curriculum, and optional SDL2 GUI/Voice builds. These are focused UCRT64 smoke tests, not a claim that every POSIX test or optional device path is supported.

The initial GUI runtime supports one active window, event polling, keyboard/mouse state, timing, background clearing, and filled rectangles. Game2D is intended for simple 2D prototypes and examples. Sprites, audio, in-window text rendering, scene management, and a full physics engine are not part of this milestone.

## Current limitations

- The supported Windows contract is limited to the native UCRT64 surface exercised by CI; untested POSIX-specific integrations are not promised.
- MSVC is not supported by this build recipe; use MinGW-w64 GCC.
- Some developer tests and installation scripts still need platform-specific follow-up.
- Installing YLang system-wide and packaging all optional runtime dependencies on Windows is still future work.

When reporting a Windows issue, include the Windows version, UCRT64 package/toolchain versions, exact command, source files, full output, and whether the problem affects check, generated C compilation, or execution.
