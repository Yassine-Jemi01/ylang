#!/usr/bin/env bash
set -Eeuo pipefail

REPO_URL="https://github.com/Yassine-Jemi01/ylang.git"
RELEASE_TAG="v2.4.0"
SHARED_DIR="/usr/local/src/ylang-2.4.0"
PREFIX="/usr/local"

say() { printf '\n[YLang] %s\n' "$*"; }
die() { printf '\n[YLang] ERROR: %s\n' "$*" >&2; exit 1; }

for cmd in git make sudo; do
  command -v "$cmd" >/dev/null 2>&1 || die "Required command not found: $cmd"
done

declare -a EDITOR_LABELS=()
declare -a EDITOR_KEYS=()
declare -a EDITOR_CLIS=()

add_editor() {
  EDITOR_LABELS+=("$1")
  EDITOR_KEYS+=("$2")
  EDITOR_CLIS+=("$3")
}

if command -v code >/dev/null 2>&1; then
  add_editor "Visual Studio Code" "vscode" "code"
fi
if command -v codium >/dev/null 2>&1; then
  add_editor "VSCodium" "vscodium" "codium"
elif command -v code-oss >/dev/null 2>&1; then
  add_editor "Code - OSS" "vscodium" "code-oss"
fi
if command -v nvim >/dev/null 2>&1; then
  add_editor "Neovim" "nvim" "nvim"
fi

(( ${#EDITOR_LABELS[@]} > 0 )) || die "No supported editor CLI found. Install VS Code, VSCodium, or Neovim, then rerun."

say "YLang 2.4.0 Mango — editor setup"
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

say "Installing the shared YLang 2.4.0 compiler and editor files for all local users."
sudo install -d -m 0755 /usr/local/src

if sudo test -d "$SHARED_DIR/.git"; then
  say "Updating existing YLang checkout"
  sudo git -C "$SHARED_DIR" fetch --tags --quiet
  sudo git -C "$SHARED_DIR" checkout --quiet "$RELEASE_TAG"
else
  if sudo test -e "$SHARED_DIR"; then
    die "$SHARED_DIR already exists and is not a Git checkout. Move it aside before installing."
  fi
  sudo git clone --depth 1 --branch "$RELEASE_TAG" "$REPO_URL" "$SHARED_DIR"
fi

say "Building and installing YLang compiler plus standard library"
sudo make -C "$SHARED_DIR" install PREFIX="$PREFIX"

EXT_VERSION="$(sed -n 's/^[[:space:]]*"version":[[:space:]]*"\([^"]*\)".*/\1/p' "$SHARED_DIR/editors/vscode/package.json" | head -n 1)"
[[ -n "$EXT_VERSION" ]] || die "Could not read the VS Code extension version from package.json."
EXT_ID="yassine-jemi01.ylang-language-support-$EXT_VERSION"

register_vscode_user() {
  local home="$1" ext_root="$2"
  sudo install -d -m 0755 "$home/$ext_root"
  sudo find "$home/$ext_root" -mindepth 1 -maxdepth 1 -name 'yassine-jemi01.ylang-language-support-*' ! -name "$EXT_ID" -exec rm -rf -- {} +
  sudo ln -sfn "$SHARED_DIR/editors/vscode" "$home/$ext_root/$EXT_ID"
}

register_nvim_user() {
  local home="$1"
  sudo install -d -m 0755 "$home/.local/share/nvim/site/pack/ylang/start"
  sudo ln -sfn "$SHARED_DIR/editors/nvim" "$home/.local/share/nvim/site/pack/ylang/start/ylang"
}

install_for_home() {
  local home="$1"
  case "$editor_key" in
    vscode) register_vscode_user "$home" ".vscode/extensions" ;;
    vscodium) register_vscode_user "$home" ".vscode-oss/extensions" ;;
    nvim) register_nvim_user "$home" ;;
  esac
}

declare -a TARGET_EDITORS=()
if [[ "$selected" == "all" ]]; then
  TARGET_EDITORS=("${EDITOR_KEYS[@]}")
else
  TARGET_EDITORS=("${EDITOR_KEYS[$selected]}")
fi

for editor_key in "${TARGET_EDITORS[@]}"; do
  say "Registering YLang support for $editor_key"
  while IFS=: read -r username _ uid gid _ home _; do
    [[ -n "$home" && "$home" == /* && -d "$home" ]] || continue
    (( uid >= 1000 )) || continue
    [[ "$home" == /root ]] && continue
    install_for_home "$home"
  done < <(getent passwd)
  install_for_home "$HOME"

  # New accounts inherit the shared extension/plugin link from /etc/skel.
  if [[ "$editor_key" == "vscode" ]]; then
    sudo install -d -m 0755 /etc/skel/.vscode/extensions
    sudo ln -sfn "$SHARED_DIR/editors/vscode" "/etc/skel/.vscode/extensions/$EXT_ID"
  elif [[ "$editor_key" == "vscodium" ]]; then
    sudo install -d -m 0755 /etc/skel/.vscode-oss/extensions
    sudo ln -sfn "$SHARED_DIR/editors/vscode" "/etc/skel/.vscode-oss/extensions/$EXT_ID"
  elif [[ "$editor_key" == "nvim" ]]; then
    sudo install -d -m 0755 /etc/skel/.local/share/nvim/site/pack/ylang/start
    sudo ln -sfn "$SHARED_DIR/editors/nvim" /etc/skel/.local/share/nvim/site/pack/ylang/start/ylang
  fi
done

say "Installation complete."
printf 'Compiler: %s/bin/ylang (shared by all users)\n' "$PREFIX"
printf 'Shared files: %s\n' "$SHARED_DIR"
printf 'VS Code extension version: %s\n' "$EXT_VERSION"
printf 'Restart the selected editor. Existing users and new accounts using /etc/skel have been registered.\n'
