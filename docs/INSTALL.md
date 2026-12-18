# Installing YLang

The unified Bash installer supports **Linux and macOS**. It installs the YLang compiler and standard library, then configures editor integrations selected from the detected editor command-line tools.

## Quick install

```sh
curl -fsSL https://raw.githubusercontent.com/Yassine-Jemi01/ylang/main/install.sh | bash
```

Run it from an interactive terminal: the installer presents the detected editors and accepts one number or `a` for all detected editors.

## Linux

Requirements:

- Bash
- Git
- GNU Make
- A C17 compiler: GCC or Clang
- `sudo` only when the selected installation prefix is not writable by the installing user
- Node.js/npm only if installing the VS Code, VSCodium, or Code - OSS extension

The default installation locations are:

- Compiler: `/usr/local/bin/ylang`
- Standard library: `/usr/local/share/ylang/stdlib`
- Shared source and editor files: `/usr/local/src/ylang-2.4.0`

The installer configures detected editor integrations for existing local accounts. Vim and Neovim runtime packages are also added to `/etc/skel` for newly created accounts.

## macOS

Requirements:

- macOS with Bash
- Xcode Command Line Tools (provides Apple Clang and Git)
- Homebrew
- Homebrew GNU Make (`gmake`)
- Node.js/npm only if installing the VS Code, VSCodium, or Code - OSS extension

Install the command-line tools and prerequisites:

```sh
xcode-select --install
brew install make
```

If you do not already have Homebrew, install it from [brew.sh](https://brew.sh). If you want the VS Code-family integration, install Node.js as well (for example, `brew install node`).

On macOS, the installer uses `brew --prefix` as its default prefix. This normally means `/opt/homebrew` on Apple Silicon and `/usr/local` on Intel Macs. It uses `gmake` rather than Apple's BSD Make and configures editor integrations for the **current user only**; it does not modify other user accounts or system skeleton directories.

## Custom installation prefix

Set `YLANG_PREFIX` before running the installer to choose another prefix:

```sh
YLANG_PREFIX="$HOME/.local" bash install.sh
```

For a custom prefix, ensure that the prefix is writable by the installing user or that `sudo` is available for privileged writes. Add the prefix's `bin` directory to your `PATH` if it is not already present.

## Supported editor integrations

The installer detects command-line tools for:

- Visual Studio Code (`code`)
- VSCodium (`codium`) or Code - OSS (`code-oss`)
- Neovim (`nvim`)
- Vim (`vim`)

The VS Code-family extension is packaged from the checked-out repository and installed through the editor CLI. Node.js/npm is required for this step. Vim and Neovim integrations are linked from the shared source checkout and do not require Node.js.

Zed is not installed or configured by this script. See the [editor support guide](online-book/src/editor-support.md) for its current development-extension status.

## Troubleshooting

- **No supported editor CLI found:** install an editor and make its CLI available on `PATH`, then rerun the installer.
- **GNU Make missing on macOS:** run `brew install make` and confirm that `gmake` is on `PATH`.
- **VS Code extension packaging fails:** install Node.js/npm and retry. The compiler itself does not require Node.js.
- **Permission denied:** use a writable prefix or allow the installer to use `sudo` for shared installation files.
- **Compiler not found after installation:** the VS Code extension searches `PATH` and common install locations automatically. For a custom prefix, add `$YLANG_PREFIX/bin` to `PATH` or set `ylang.compilerPath` to the absolute compiler path, then reload the editor.

For platform-specific compiler and runtime limitations, see [Platform Support](online-book/src/platform-support.md).
