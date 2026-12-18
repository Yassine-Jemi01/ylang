# YLang support for Neovim

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/ylang-logo-dark.svg"><img src="assets/ylang-logo-light.svg" alt="YLang" width="300"></picture></p>

<p align="center"><img src="assets/ylang-mark.svg" alt="YLang official mark" width="96"></p>

This lightweight Neovim integration adds native syntax highlighting and uses YLang's real `ylang check` command with Neovim's built-in diagnostic UI. It does not require an LSP client, null-ls, or another plugin.

## Features

- Supports YLang 2.4 source files and highlights declarations, `struct`/`enum`/`match`, imports, fields and enum variants, built-in namespaces, strings/f-strings, comments, numbers, and operators.
- Marks syntax and semantic errors in the buffer with underlines, signs, and virtual text.
- Preserves YLang diagnostic codes and compiler hints.
- Checks the current unsaved buffer while typing, when opening a .yl file, and after saving.
- Provides :YLangCheck to check immediately and :YLangDiagnostics to show the current line's full message and hint.
- Runs the compiler without a shell and checks a temporary copy so unsaved text can be validated without touching the source file. For named files, the scratch file is placed beside the source so relative imports resolve during checks.

## Quick install (Linux and macOS)\n\nRun the unified installer and choose Neovim from the detected editor list. On Linux it registers existing local accounts; on macOS it registers the current user:\n\n~~~sh\ncurl -fsSL https://raw.githubusercontent.com/Yassine-Jemi01/ylang/main/install.sh | bash\n~~~\n\nSee the [cross-platform installation guide](../../docs/INSTALL.md) for platform prerequisites and installation-prefix details.

## Install from a YLang checkout

Add the plugin folder to Neovim's runtime path in ~/.config/nvim/init.lua:

~~~lua
vim.opt.rtp:prepend(vim.fn.expand("~/ylang/editors/nvim"))

vim.g.ylang_compiler_path = "ylang"
-- Optional settings:
vim.g.ylang_check_on_change = true
vim.g.ylang_check_on_save = true
vim.g.ylang_check_debounce_ms = 400
vim.g.ylang_check_timeout_ms = 10000
~~~

Adjust the checkout path if yours is somewhere else. Restart Neovim and open a `.yl` file. The extension is loaded automatically for the ylang filetype.

If you use lazy.nvim, the plugin directory can also be loaded directly:

~~~lua
{
  dir = vim.fn.expand("~/ylang/editors/nvim"),
  name = "ylang-diagnostics",
  config = function()
    vim.g.ylang_compiler_path = "ylang"
  end,
}
~~~

## Use it

- :YLangCheck — run the compiler on the current buffer now.
- :YLangDiagnostics — open a floating diagnostic for the current line, including any compiler hint.
- :lopen after running :lua vim.diagnostic.setloclist() — inspect diagnostics in the location list.

You can also open Neovim's message area with :messages if the compiler cannot start or the check times out.

## Requirements

- Neovim 0.8 or newer.
- YLang 2.4 compiler available in PATH (or set `vim.g.ylang_compiler_path` to its executable path).
- GCC or Clang available for building YLang itself.

## Smoke test

Open a temporary file with intentionally invalid YLang, for example:

~~~yl
fn main() -> int {
    let answer: int = "not an integer";
    return 0;
}
~~~

The declaration should receive a diagnostic. Correct the type and the diagnostic should disappear after the next check.

Run the diagnostic parser and syntax-highlighting regression tests from the repository root with:

~~~sh
nvim --headless -u NONE +'luafile editors/nvim/tests/diagnostics.lua'
nvim --headless -u NONE +'luafile editors/nvim/tests/syntax.lua'
~~~

## Branding note

Neovim's core filetype system has no built-in per-language logo slot. The official full light/dark wordmarks, transparent mark, and square icon are included in `assets/`. The Neovim integration does not require an icon plugin.
