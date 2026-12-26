# Platform Support

YLang has different support levels on each platform. Installation instructions do not imply the same backend coverage everywhere. The default C-backend workflow depends on GCC or Clang, while optional libraries and documented backend subsets add their own requirements.

Use this chapter as an overview, then read the linked platform guide and test the features your project actually uses.

## Linux

Linux is a primary development platform for the C backend. GCC and Clang are supported C compiler choices. A compatible Linux x86-64 system can also install the optional YSPM package; see [YSPM Linux Packages](reference/YSPM.md).

For ordinary command-line programs, a C toolchain and Make are the main requirements. GUI/Game2D needs SDL2 development files and `pkg-config`.

## macOS

macOS is tested with Clang and GNU Make. Install Apple's command-line developer tools and use Homebrew for GNU Make and optional SDL2 dependencies. Use `gmake` rather than the system BSD `make` when following repository build commands.

The unified `install.sh` also supports macOS. It uses the Homebrew prefix by default (including `/opt/homebrew` on Apple Silicon), installs the compiler and standard library there, and configures editor support for the current user only. It detects VS Code, VSCodium/Code - OSS, Vim, and Neovim when their command-line tools are available. Node.js/npm is required only when installing the VS Code-family extension. Set `YLANG_PREFIX` to choose a different installation prefix.

GUI/Game2D programs need SDL2 development files and `pkg-config`. Verify the native toolchain and run the project's tests in the environment where you intend to build your application.

## Windows

YLang 2.4 supports a defined native Windows surface on 64-bit Windows with MinGW-w64 from MSYS2 UCRT64. CI exercises compiler builds, native executables, relative imports, standard input, process execution/output capture, HTTP request/task and redirect behavior, TUI console restoration, YLanglings, and optional SDL2 GUI/Voice builds. This is scoped support, not full feature parity. MSVC is not supported.

Read the [Windows Setup](reference/WINDOWS.md) guide for toolchain commands and current restrictions. A program that builds on Linux may depend on an unsupported feature or library on Windows, so validate the subset your project uses rather than assuming complete portability.

## FreeBSD

The CI matrix includes a native FreeBSD job that builds the compiler and runs the platform's compiler/runtime tests. Treat this as a tested native compiler/runtime surface, not a promise of complete feature parity, a supported installer, or an available YSPM package. Validate optional libraries and application-specific behavior on the target FreeBSD system.

## Backend coverage is separate from OS support

The C17 backend is the only supported code-generation backend. A platform having a working compiler does not mean that every backend is available there.

Similarly, a source file passing `check` does not guarantee that it can be built by every backend. Use `build` for the default C route and use the C backend after checking the [Backend Roadmap](reference/BACKEND-ROADMAP.md).

## A practical portability checklist

Before claiming that an application supports a platform:

1. Build it with the supported toolchain on that platform.
2. Run the relevant unit and regression tests.
3. Verify native dependencies and linking.
4. Test runtime behavior, including file paths, console input, and failure cases.
5. If it uses GUI/Game2D, run it in a real graphical session.
6. Record known unsupported features instead of describing the application as fully portable.

## Report a platform issue

Include the operating system and architecture, compiler version, selected backend, exact build command, full diagnostic output, and a minimal source file that reproduces the problem. This information helps distinguish a language issue from a platform dependency or backend limitation.