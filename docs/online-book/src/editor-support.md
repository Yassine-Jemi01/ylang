# Editor Support

YLang source files use the `.yl` extension. Editor integrations are maintained
in the project repository under `editors/`. The compiler remains the source
of truth: syntax coloring alone does not validate a program.

## Unified installer

The repository's `install.sh` supports Linux and macOS. It detects installed
editor command-line tools and lets you select one or all detected integrations.

~~~sh
curl -fsSL https://raw.githubusercontent.com/Yassine-Jemi01/ylang/main/install.sh | bash
~~~

The installer supports Visual Studio Code, VSCodium/Code - OSS, Vim, and
Neovim. On Linux it configures existing local accounts and prepares Vim/Neovim
support for new accounts through `/etc/skel`. On macOS it configures the
current user and uses the Homebrew prefix by default. Node.js/npm is required
only when packaging the VS Code-family extension. Vim and Neovim integrations
do not require Node.js.

The installer does not configure Zed; its development extension has a separate
manual setup described below. See the
[installation guide](https://github.com/Yassine-Jemi01/ylang/blob/main/docs/INSTALL.md)
for prerequisites, custom prefixes, and troubleshooting.

## Visual Studio Code and Code - OSS

The official VS Code extension provides:

- `.yl` file recognition, syntax highlighting, bracket matching, and indentation.
- Compiler diagnostics from `ylang check` when opening, editing, and saving a
  file. Unsaved editor contents are checked without overwriting the source.
- Short inline diagnostic messages with the compiler's full explanation and
  repair hint available in diagnostic details.
- Autocomplete and signature help for the built-in `io.*`, `terminal.*`,
  `input.*`, and `fs.*` APIs. This includes all seven filesystem operations
  (`list_dir`, `create_dir`, `move_path`, `rename`, `remove`, `is_file`, and
  `is_dir`), typed input helpers, and optional terminal prompts.
- Commands to check the current file, show the YLang output channel, and start
  the supported terminal debugger workflow.
- A default Code Runner executor for `.yl` files when the Code Runner extension
  is installed.

The extension searches the editor process `PATH` and common compiler locations
such as `~/.local/bin`, `/usr/local/bin`, and Homebrew's
`/opt/homebrew/bin`. Set `ylang.compilerPath` only when using a custom
compiler location or when automatic discovery cannot find it.

[VS Code extension guide](https://github.com/Yassine-Jemi01/ylang/tree/main/editors/vscode)

### Error Lens

Error Lens is an optional third-party presentation extension. YLang itself
publishes compiler diagnostics through VS Code's diagnostic API; Error Lens
can display those diagnostics inline. It is not required for checking files
and does not replace the YLang extension.

## Neovim

The native Neovim integration uses Neovim's built-in diagnostic API and does
not require an LSP client or another plugin. It provides:

- YLang syntax highlighting and `.yl` filetype detection.
- Diagnostics from `ylang check` while editing, on open, and after saving.
- Checks of unsaved buffer contents using a temporary source file.
- Diagnostic codes, concise messages, and compiler hints.
- `:YLangCheck` and `:YLangDiagnostics` commands.

It searches Neovim's `PATH` and common installation locations automatically.
Set `vim.g.ylang_compiler_path` when using a custom compiler path.

[Neovim guide](https://github.com/Yassine-Jemi01/ylang/tree/main/editors/nvim)

## Vim

The Vim runtime package provides `.yl` filetype detection, YLang 2.4 syntax
highlighting, and four-space indentation defaults. It does not currently
provide compiler diagnostics or autocomplete.

[Vim guide](https://github.com/Yassine-Jemi01/ylang/tree/main/editors/vim)

## Zed

Zed support is available as a development extension in `editors/zed`. It uses
Tree-sitter for syntax highlighting and a lightweight Python LSP for current
file diagnostics, completion, hover, go-to-definition, and document symbols.

The language server's symbol features are based on source scanning and are
limited to the current file; they are not backed by the compiler's full
semantic symbol table. Formatting, rename, references, cross-file navigation,
code actions, and debugging are not implemented. The extension is not installed
by the unified installer and is not published in Zed's extension gallery.

To try it, clone the repository, build the compiler, run
`sh ./editors/zed/install-lsp.sh`, then use Zed's **Install Dev Extension**
command and select the local `editors/zed` directory. See the
[Zed guide](https://github.com/Yassine-Jemi01/ylang/tree/main/editors/zed)
for the full setup and limitations.

## Verify the language

Editor coloring is not a compiler check. Use the compiler itself to verify a
program:

~~~sh
ylang check hello.yl
ylang build hello.yl -o hello
./hello
~~~

A file can be highlighted by an editor even when it contains invalid YLang.
The compiler remains the source of truth for accepted syntax and semantics.

## Integration tests

From the repository root, run the relevant editor checks:

~~~sh
cd editors/vscode && npm test
cd ../..
nvim --headless -u NONE +'luafile editors/nvim/tests/diagnostics.lua'
nvim --headless -u NONE +'luafile editors/nvim/tests/syntax.lua'
vim -Nu NONE -n -es -S editors/vim/tests/smoke.vim
~~~
