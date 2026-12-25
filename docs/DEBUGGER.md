# YLang Debugger

**Status: promoted for YLang 2.4 on Linux and macOS as a native CLI wrapper subset.** The command builds the C-backend program with source-line directives and debug symbols, then launches GDB on Linux or LLDB on macOS. The VS Code extension exposes the same workflow through **YLang: Debug Current File** in the integrated terminal. This is not a YLang Debug Adapter Protocol implementation.

## Requirements

- Linux: GCC or Clang, plus GDB (LLDB is accepted as a fallback).
- macOS: Clang and LLDB from Xcode Command Line Tools.
- Windows: interactive debugging is not implemented; the CLI reports this explicitly.

## Command-line session

From the repository root:

```sh
make
./build/ylang debug examples/hello.yl -o build/hello-debug
```

The command first checks that the platform debugger is available, then runs normal parsing and semantic checks, emits C with YLang source-line directives, compiles with `-O0`, full debug symbols (`-g3`), and frame pointers, then starts the native debugger. If GDB/LLDB is missing, it exits before compiling and does not leave a debug executable behind. The normal `ylang build` optimization settings are unchanged. The optional `--cc gcc|clang` selects the C compiler.

## VS Code workflow

1. Open and save a `.yl` file.
2. Open the Command Palette.
3. Run **YLang: Debug Current File**.
4. The extension invokes `ylang debug` and opens GDB/LLDB in the integrated terminal.

The extension does not provide breakpoint-gutter integration or a custom Variables/Call Stack interface. Use the native debugger commands in that terminal.

## GDB commands

```text
break examples/hello.yl:3
run
next
step
backtrace
info locals
continue
quit
```

## LLDB commands

```text
breakpoint set --file hello.yl --line 3
run
next
step
bt
frame variable
continue
quit
```

Use source paths matching those passed to the build command. Imported-module statements retain their source path when the compiler can identify the originating module.

## Current limitations

- The native debugger operates on generated C with YLang source-line markers; it is not a dedicated YLang debugger engine.
- Local names and scopes may reflect generated C. Some values may be unavailable or optimized out.
- The workflow uses the C backend only.
- VS Code starts the native debugger in its integrated terminal. There is no Debug Adapter Protocol, breakpoint gutter integration, or custom Variables/Call Stack UI.
- Windows interactive debugging is unsupported. Linux test results do not establish Windows support.
- Debugging runs the target with the current user's permissions; it is not a sandbox.

Report failures with the platform, GDB/LLDB version, exact command, a small `.yl` reproducer, and the output.
