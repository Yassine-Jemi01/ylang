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

## Quick install (Linux — all users)

The unified installer detects supported editors and asks which ones to configure. It builds the current VSIX from the checked-out source and installs it through each user's editor CLI, then verifies the registered extension version. The compiler and editor runtime files are shared under `/usr/local`.

```sh
curl -fsSL https://raw.githubusercontent.com/Yassine-Jemi01/ylang/main/install.sh | bash
```

Supported integrations: Visual Studio Code, VSCodium/Code - OSS, Vim, and Neovim. Choose one detected editor or install into all detected editors.

The installer requires sudo to install the shared compiler and configure existing local accounts. Vim and Neovim runtime packages are also prepared for new accounts through `/etc/skel`. It installs the stable YLang 2.4.0 release. Restart your editor after installation.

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

The extension defaults to `ylang`. The unified installer installs it at `/usr/local/bin/ylang`, which is available to all users. If you use a custom compiler build, set `ylang.compilerPath` to its absolute path in your editor settings.

## Debugging

On Linux with GDB or macOS with LLDB, use **YLang: Debug Current File** from the Command Palette. This is the terminal-based debugger integration for the documented 2.4 subset, not a complete Debug Adapter Protocol implementation.

## Tests

Run the extension regression tests:

```sh
cd editors/vscode
npm test
```
