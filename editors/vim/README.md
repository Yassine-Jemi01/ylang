# YLang support for Vim

This is a native Vim runtime package for YLang 2.4. It provides `.yl` filetype detection, syntax highlighting, and sensible indentation defaults without external plugins.

## Features

- Detects `.yl` files as the `ylang` filetype.
- Highlights YLang 2.4 keywords, declarations, types, built-ins, strings, f-strings, comments, numbers, and operators.
- Uses four-space indentation and `//` comments.
- Requires no plugin manager or language server.

## Install

The unified Bash installer supports Linux and macOS. On Linux it can configure existing local users; on macOS it configures the current user:

```sh
curl -fsSL https://raw.githubusercontent.com/Yassine-Jemi01/ylang/main/install.sh | bash
```

Choose **Vim** in the editor menu. The installer links the shared runtime package into `~/.vim/pack/ylang/start/ylang`. On Linux it also registers the package in `/etc/skel` for new accounts.

For a manual installation, clone the repository and add this line to `~/.vimrc`:

```vim
set runtimepath^=~/ylang/editors/vim
```

Adjust the path to your checkout, then restart Vim and open a `.yl` file.

See the [cross-platform installation guide](../../docs/INSTALL.md) for prerequisites and platform-specific behavior.

## Smoke test

Run the integration smoke test from the repository root:

```sh
vim -Nu NONE -n -es -S editors/vim/tests/smoke.vim
```

## Requirements and scope

- Vim 8.0 or newer with standard runtime package support.
- YLang compiler is not required for syntax highlighting.
- This integration currently provides filetype detection, highlighting, and indentation; compiler diagnostics are not yet included.
