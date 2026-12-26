# YLang Language Support for VS Code

Official branding: [light logo](assets/ylang-logo-light.svg) · [dark logo](assets/ylang-logo-dark.svg)

This extension registers the `.yl` file extension as YLang and provides syntax highlighting, compiler diagnostics, a language icon, and Code Runner integration.

## Included

- YLang syntax highlighting for declarations, structs, enums, match arms, imports, functions, operators, arrays, strings, f-strings, and comments.
- Matching brackets, automatic closing pairs, comment toggling, and basic indentation.
- Official light and dark YLang wordmarks.
- A default Code Runner executor for `.yl` files.
- Syntax and semantic diagnostics from `ylang check`, including diagnostic codes and compiler hints.
- Checks on open, while editing, and on save.

## Quick install (Linux and macOS)

The unified installer supports Linux and macOS. It detects supported editors and asks which ones to configure. It builds the current VSIX from the checked-out source and installs it through the editor CLI. Linux configures existing local accounts; macOS configures the current user and uses the Homebrew prefix by default.

```sh
curl -fsSL https://raw.githubusercontent.com/Yassine-Jemi01/ylang/main/install.sh | bash
```

Supported integrations: Visual Studio Code, VSCodium/Code - OSS, Vim, and Neovim. Choose one detected editor or install into all detected editors.

Linux uses sudo for the shared compiler installation and can prepare Vim/Neovim runtime packages for new accounts through `/etc/skel`. macOS uses Homebrew GNU Make (`gmake`) and configures only the current user. Node.js/npm is required to package the VS Code-family extension. See the [cross-platform installation guide](../../docs/INSTALL.md). Restart your editor after installation.

## Manual install

Build from source:

```sh
git clone https://github.com/Yassine-Jemi01/ylang.git
cd ylang
make
make test
```

From the repository root, run `bash install.sh` and choose your editor in the menu.

## Configure the compiler path

The extension searches the editor process `PATH` and common installation locations (`~/.local/bin`, `/usr/local/bin`, and Homebrew's `/opt/homebrew/bin`) when `ylang.compilerPath` is left as `ylang`. The unified installer installs the compiler at `/usr/local/bin/ylang`, which is discovered automatically even when VS Code was launched without the expected shell `PATH`. If you use a custom compiler location, set `ylang.compilerPath` to its absolute path in your editor settings. The 0.8.2 extension also provides autocomplete and signature help for the built-in `io.*`, `terminal.*`, `input.*`, and `fs.*` APIs, including typed input and all seven filesystem directory operations.

## Debugging

On Linux with GDB or macOS with LLDB, use **YLang: Debug Current File** from the Command Palette. This is the terminal-based debugger integration for the documented 2.4 subset, not a complete Debug Adapter Protocol implementation.

## Tests

Run the extension regression tests:

```sh
cd editors/vscode
npm test
```
