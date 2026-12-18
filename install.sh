#!/usr/bin/env bash
set -Eeuo pipefail

REPO_URL="https://github.com/Yassine-Jemi01/ylang.git"
RELEASE_REF="main"
SHARED_DIR="/usr/local/src/ylang-2.4.0"
PREFIX="/usr/local"

say() { printf '\n[YLang] %s\n' "$*"; }
die() { printf '\n[YLang] ERROR: %s\n' "$*" >&2; exit 1; }

for cmd in git make sudo getent; do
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

say "Installing the shared YLang 2.4.0 compiler and editor files."
sudo install -d -m 0755 /usr/local/src

if sudo test -d "$SHARED_DIR/.git"; then
  say "Updating existing YLang checkout"
  sudo git -C "$SHARED_DIR" fetch --quiet origin "$RELEASE_REF"
  sudo git -C "$SHARED_DIR" checkout --quiet --detach FETCH_HEAD
else
  if sudo test -e "$SHARED_DIR"; then
    die "$SHARED_DIR already exists and is not a Git checkout. Move it aside before installing."
  fi
  sudo git clone --depth 1 --branch "$RELEASE_REF" "$REPO_URL" "$SHARED_DIR"
fi

say "Building and installing YLang compiler plus standard library"
sudo make -C "$SHARED_DIR" install PREFIX="$PREFIX"

EXT_VERSION=""
VSIX_PATH=""
if (( NEEDS_VSCODE )); then
  command -v npx >/dev/null 2>&1 || die "Node.js/npm (npx) is required to package the VS Code extension."
  EXT_VERSION="$(sed -n 's/^[[:space:]]*"version":[[:space:]]*"\([^"]*\)".*/\1/p' "$SHARED_DIR/editors/vscode/package.json" | head -n 1)"
  [[ -n "$EXT_VERSION" ]] || die "Could not read the VS Code extension version from package.json."
  VSIX_PATH="$(mktemp --suffix=.vsix "/tmp/ylang-language-support-${EXT_VERSION}.XXXXXX")"
  rm -f "$VSIX_PATH"
  say "Packaging VS Code extension $EXT_VERSION"
  (cd "$SHARED_DIR/editors/vscode" && npx --yes @vscode/vsce package --out "$VSIX_PATH")
  [[ -s "$VSIX_PATH" ]] || die "VSIX packaging did not create the expected file."
  chmod 0644 "$VSIX_PATH"
fi

register_vscode_user() {
  local home="$1" username="$2" cli="$3" ext_root="$4"
  local group
  group="$(id -gn "$username")"
  sudo install -d -o "$username" -g "$group" -m 0755 "$home/$ext_root"
  if sudo test -L "$home/$ext_root/yassine-jemi01.ylang-language-support-$EXT_VERSION"; then
    sudo rm -f -- "$home/$ext_root/yassine-jemi01.ylang-language-support-$EXT_VERSION"
  fi
  say "Installing VS Code extension for $username using $cli"
  sudo -u "$username" env HOME="$home" "$cli" --extensions-dir "$home/$ext_root" --install-extension "$VSIX_PATH" --force
  if ! sudo -u "$username" env HOME="$home" "$cli" --extensions-dir "$home/$ext_root" --list-extensions --show-versions | grep -Fqi "yassine-jemi01.ylang-language-support@$EXT_VERSION"; then
    die "VS Code did not register YLang extension $EXT_VERSION for $username."
  fi
  sudo find "$home/$ext_root" -mindepth 1 -maxdepth 1 \( -type d -o -type l \) -name 'yassine-jemi01.ylang-language-support-*' ! -name "yassine-jemi01.ylang-language-support-$EXT_VERSION" -exec rm -rf -- {} +
}

register_nvim_user() {
  local home="$1"
  sudo install -d -m 0755 "$home/.local/share/nvim/site/pack/ylang/start"
  sudo ln -sfn "$SHARED_DIR/editors/nvim" "$home/.local/share/nvim/site/pack/ylang/start/ylang"
}

register_vim_user() {
  local home="$1"
  sudo install -d -m 0755 "$home/.vim/pack/ylang/start"
  sudo ln -sfn "$SHARED_DIR/editors/vim" "$home/.vim/pack/ylang/start/ylang"
}

install_for_home() {
  local home="$1" username="$2"
  case "$editor_key" in
    vscode) register_vscode_user "$home" "$username" "$editor_cli" ".vscode/extensions" ;;
    vscodium) register_vscode_user "$home" "$username" "$editor_cli" ".vscode-oss/extensions" ;;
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
  while IFS=: read -r username _ uid gid _ home shell; do
    [[ -n "$home" && "$home" == /* && "$home" != "/" && "$home" != "/nonexistent" && -d "$home" ]] || continue
    (( uid >= 1000 )) || continue
    [[ "$home" == /root ]] && continue
    case "$shell" in */nologin|*/false) continue ;; esac
    install_for_home "$home" "$username"
  done < <(getent passwd)

  current_user="$(id -un)"
  install_for_home "$HOME" "$current_user"

  if [[ "$editor_key" == "nvim" ]]; then
    sudo install -d -m 0755 /etc/skel/.local/share/nvim/site/pack/ylang/start
    sudo ln -sfn "$SHARED_DIR/editors/nvim" /etc/skel/.local/share/nvim/site/pack/ylang/start/ylang
  elif [[ "$editor_key" == "vim" ]]; then
    sudo install -d -m 0755 /etc/skel/.vim/pack/ylang/start
    sudo ln -sfn "$SHARED_DIR/editors/vim" /etc/skel/.vim/pack/ylang/start/ylang
  fi
done

[[ -z "$VSIX_PATH" ]] || rm -f "$VSIX_PATH"

say "Installation complete."
printf 'Compiler: %s/bin/ylang (shared by all users)\n' "$PREFIX"
printf 'Shared files: %s\n' "$SHARED_DIR"
if (( NEEDS_VSCODE )); then
  printf 'VS Code extension version: %s (installed and verified per existing user)\n' "$EXT_VERSION"
fi
printf 'Restart the selected editor. Vim and Neovim support is linked for existing users and new accounts using /etc/skel.\n'
