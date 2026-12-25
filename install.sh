#!/usr/bin/env bash
set -Eeuo pipefail

REPO_URL="https://github.com/Yassine-Jemi01/ylang.git"
RELEASE_REF="main"
OS="$(uname -s)"
PREFIX="${YLANG_PREFIX:-/usr/local}"
MAKE_CMD=""

say() { printf '\n[YLang] %s\n' "$*"; }
die() { printf '\n[YLang] ERROR: %s\n' "$*" >&2; exit 1; }

case "$OS" in
  Linux)
    SHARED_DIR="$PREFIX/src/ylang-2.4.0.1"
    for cmd in git make getent install; do
      command -v "$cmd" >/dev/null 2>&1 || die "Required command not found: $cmd"
    done
    MAKE_CMD="$(command -v make)"
    ;;
  Darwin)
    command -v brew >/dev/null 2>&1 || die "Homebrew is required on macOS. Install it from https://brew.sh, then rerun."
    command -v git >/dev/null 2>&1 || die "Git is required. Install the Xcode Command Line Tools with: xcode-select --install"
    PREFIX="${YLANG_PREFIX:-$(brew --prefix)}"
    SHARED_DIR="$PREFIX/src/ylang-2.4.0.1"
    if command -v gmake >/dev/null 2>&1; then
      MAKE_CMD="$(command -v gmake)"
    elif command -v make >/dev/null 2>&1 && make --version 2>/dev/null | grep -q 'GNU Make'; then
      MAKE_CMD="$(command -v make)"
    else
      die "GNU Make is required. Install it with: brew install make"
    fi
    ;;
  *)
    die "Unsupported operating system: $OS (supported: Linux and macOS)."
    ;;
esac

run_privileged() {
  if [[ "$EUID" -eq 0 ]] || { [[ "$OS" == "Darwin" ]] && [[ -w "$PREFIX" ]]; }; then
    "$@"
  else
    command -v sudo >/dev/null 2>&1 || die "sudo is required to write under $PREFIX."
    sudo "$@"
  fi
}

declare -a EDITOR_LABELS=()
declare -a EDITOR_KEYS=()
declare -a EDITOR_CLIS=()

add_editor() {
  EDITOR_LABELS+=("$1")
  EDITOR_KEYS+=("$2")
  EDITOR_CLIS+=("$3")
}

if command -v code >/dev/null 2>&1; then
  add_editor "Visual Studio Code" "vscode" "$(command -v code)"
fi
if command -v codium >/dev/null 2>&1; then
  add_editor "VSCodium" "vscodium" "$(command -v codium)"
elif command -v code-oss >/dev/null 2>&1; then
  add_editor "Code - OSS" "vscodium" "$(command -v code-oss)"
fi
if command -v nvim >/dev/null 2>&1; then
  add_editor "Neovim" "nvim" "$(command -v nvim)"
fi
if command -v vim >/dev/null 2>&1; then
  add_editor "Vim" "vim" "$(command -v vim)"
fi

(( ${#EDITOR_LABELS[@]} > 0 )) || die "No supported editor CLI found. Install VS Code, VSCodium, Neovim, or Vim, then rerun."

say "YLang 2.4.0.1 Mango — $OS installer"
printf 'Install prefix: %s\n' "$PREFIX"
printf 'Detected editors:\n'
for i in "${!EDITOR_LABELS[@]}"; do
  printf '  %d) %s (%s)\n' "$((i + 1))" "${EDITOR_LABELS[$i]}" "${EDITOR_CLIS[$i]}"
done
printf '  a) All detected editors\n'

while true; do
  [[ -r /dev/tty ]] || die "Run this installer from an interactive terminal so you can choose an editor."
  read -r -p "Choose your editor [1-${#EDITOR_LABELS[@]}/a]: " choice </dev/tty
  [[ "$choice" == "a" || "$choice" == "A" ]] && { selected="all"; break; }
  if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#EDITOR_LABELS[@]} )); then
    selected="$((choice - 1))"
    break
  fi
  printf 'Please enter a listed number or a.\n'
done

declare -a TARGET_EDITORS=()
if [[ "$selected" == "all" ]]; then
  TARGET_EDITORS=("${EDITOR_KEYS[@]}")
else
  TARGET_EDITORS=("${EDITOR_KEYS[$selected]}")
fi

NEEDS_VSCODE=0
for key in "${TARGET_EDITORS[@]}"; do
  [[ "$key" == "vscode" || "$key" == "vscodium" ]] && NEEDS_VSCODE=1
done

if (( NEEDS_VSCODE )) && ! command -v npx >/dev/null 2>&1; then
  die "Node.js/npm (npx) is required to package the VS Code extension."
fi

say "Installing the shared YLang compiler and editor files."
run_privileged install -d -m 0755 "$PREFIX/src"

if [[ -d "$SHARED_DIR/.git" ]]; then
  say "Updating existing YLang checkout"
  run_privileged git -C "$SHARED_DIR" fetch --quiet origin "$RELEASE_REF"
  run_privileged git -C "$SHARED_DIR" checkout --quiet --detach FETCH_HEAD
else
  [[ ! -e "$SHARED_DIR" ]] || die "$SHARED_DIR exists and is not a Git checkout. Move it aside before installing."
  run_privileged git clone --depth 1 --branch "$RELEASE_REF" "$REPO_URL" "$SHARED_DIR"
fi

say "Building and installing YLang compiler plus standard library"
run_privileged "$MAKE_CMD" -C "$SHARED_DIR" install PREFIX="$PREFIX"

EXT_VERSION=""
VSIX_PATH=""
if (( NEEDS_VSCODE )); then
  EXT_VERSION="$(sed -n 's/^[[:space:]]*"version":[[:space:]]*"\([^"]*\)".*/\1/p' "$SHARED_DIR/editors/vscode/package.json" | head -n 1)"
  [[ -n "$EXT_VERSION" ]] || die "Could not read the VS Code extension version from package.json."
  VSIX_PATH="$(mktemp "${TMPDIR:-/tmp}/ylang-language-support-${EXT_VERSION}.XXXXXX.vsix")"
  rm -f "$VSIX_PATH"
  say "Packaging VS Code extension $EXT_VERSION"
  (cd "$SHARED_DIR/editors/vscode" && npx --yes @vscode/vsce package --out "$VSIX_PATH")
  [[ -s "$VSIX_PATH" ]] || die "VSIX packaging did not create the expected file."
fi

register_vscode_user() {
  local home="$1" cli="$2" ext_root="$3"
  local extension_dir="$home/$ext_root"
  mkdir -p "$extension_dir"
  "$cli" --extensions-dir "$extension_dir" --install-extension "$VSIX_PATH" --force
  "$cli" --extensions-dir "$extension_dir" --list-extensions --show-versions |
    grep -Fqi "yassine-jemi01.ylang-language-support@$EXT_VERSION" ||
    die "VS Code did not register YLang extension $EXT_VERSION for $home."
}

register_nvim_user() {
  local home="$1"
  mkdir -p "$home/.local/share/nvim/site/pack/ylang/start"
  ln -sfn "$SHARED_DIR/editors/nvim" "$home/.local/share/nvim/site/pack/ylang/start/ylang"
}

register_vim_user() {
  local home="$1"
  mkdir -p "$home/.vim/pack/ylang/start"
  ln -sfn "$SHARED_DIR/editors/vim" "$home/.vim/pack/ylang/start/ylang"
}

install_for_current_user() {
  local home="$HOME" cli="$1"
  case "$editor_key" in
    vscode) register_vscode_user "$home" "$cli" ".vscode/extensions" ;;
    vscodium) register_vscode_user "$home" "$cli" ".vscode-oss/extensions" ;;
    nvim) register_nvim_user "$home" ;;
    vim) register_vim_user "$home" ;;
  esac
}

for editor_key in "${TARGET_EDITORS[@]}"; do
  editor_cli=""
  for i in "${!EDITOR_KEYS[@]}"; do
    if [[ "${EDITOR_KEYS[$i]}" == "$editor_key" ]]; then
      editor_cli="${EDITOR_CLIS[$i]}"
      break
    fi
  done
  say "Registering YLang support for $editor_key"

  if [[ "$OS" == "Linux" ]]; then
    while IFS=: read -r username _ uid _ _ home shell; do
      [[ -n "$home" && "$home" == /* && "$home" != "/" && "$home" != "/nonexistent" && -d "$home" ]] || continue
      (( uid >= 1000 )) || continue
      [[ "$home" == /root ]] && continue
      case "$shell" in */nologin|*/false) continue ;; esac

      if [[ "$username" == "$(id -un)" ]]; then
        install_for_current_user "$editor_cli"
      else
        case "$editor_key" in
          vscode) sudo -u "$username" env HOME="$home" "$editor_cli" --extensions-dir "$home/.vscode/extensions" --install-extension "$VSIX_PATH" --force ;;
          vscodium) sudo -u "$username" env HOME="$home" "$editor_cli" --extensions-dir "$home/.vscode-oss/extensions" --install-extension "$VSIX_PATH" --force ;;
          nvim) sudo install -d -m 0755 "$home/.local/share/nvim/site/pack/ylang/start"; sudo ln -sfn "$SHARED_DIR/editors/nvim" "$home/.local/share/nvim/site/pack/ylang/start/ylang" ;;
          vim) sudo install -d -m 0755 "$home/.vim/pack/ylang/start"; sudo ln -sfn "$SHARED_DIR/editors/vim" "$home/.vim/pack/ylang/start/ylang" ;;
        esac
      fi
    done < <(getent passwd)
    if [[ "$editor_key" == "nvim" ]]; then
      sudo install -d -m 0755 /etc/skel/.local/share/nvim/site/pack/ylang/start
      sudo ln -sfn "$SHARED_DIR/editors/nvim" /etc/skel/.local/share/nvim/site/pack/ylang/start/ylang
    elif [[ "$editor_key" == "vim" ]]; then
      sudo install -d -m 0755 /etc/skel/.vim/pack/ylang/start
      sudo ln -sfn "$SHARED_DIR/editors/vim" /etc/skel/.vim/pack/ylang/start/ylang
    fi
  else
    install_for_current_user "$editor_cli"
  fi
done

[[ -z "$VSIX_PATH" ]] || rm -f "$VSIX_PATH"

say "Installation complete."
printf 'Compiler: %s/bin/ylang\n' "$PREFIX"
printf 'Shared files: %s\n' "$SHARED_DIR"
if (( NEEDS_VSCODE )); then
  printf 'VS Code extension version: %s (installed and verified)\n' "$EXT_VERSION"
fi
if [[ "$OS" == "Darwin" ]]; then
  printf 'macOS: configured editor support for the current user.\n'
else
  printf 'Linux: Vim and Neovim support is linked for existing users and new accounts using /etc/skel.\n'
fi
printf 'Restart the selected editor.\n'
