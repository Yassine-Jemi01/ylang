#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
YSPM_BIN="${YSPM_BIN:-$ROOT/tools/yspm-source/build/yspm}"
WORK="$(mktemp -d)"
TARGET="$WORK/target"
REPO_V1="$WORK/repo-v1"
REPO_V2="$WORK/repo-v2"

cleanup() { rm -rf -- "$WORK"; }
trap cleanup EXIT

if [[ ! -x "$YSPM_BIN" ]]; then
    echo "yspm-lifecycle: cannot execute YSPM at $YSPM_BIN" >&2
    exit 127
fi
mkdir -p "$TARGET" "$REPO_V1" "$REPO_V2"

build_package() {
    local repo_dir="$1" name="$2" version="$3" file_content="$4" dependency="${5:-}"
    local package_root="$WORK/root-$name-$version"
    mkdir -p "$package_root/usr/share/yspm-lifecycle"
    printf '%s\n' "$file_content" > "$package_root/usr/share/yspm-lifecycle/$name.txt"
    local output="$repo_dir/$name-$version-x86_64.yspkg"
    local args=(
        build
        --root "$package_root"
        --output "$output"
        --name "$name"
        --version "$version"
        --description "YLang YSPM lifecycle test package"
        --abi yspm-abi-1
        --arch x86_64
        --license MIT
        --maintainer "YLang CI"
    )
    if [[ -n "$dependency" ]]; then args+=(--depends "$dependency"); fi
    "$YSPM_BIN" "${args[@]}"
}

build_index() {
    local repo_dir="$1"
    "$YSPM_BIN" repo index \
        --dir "$repo_dir" \
        --output "$repo_dir/index.json" \
        --base-url "file://$repo_dir" \
        --release 1 \
        --abi yspm-abi-1
}

build_package "$REPO_V1" ylang-smoke-lib 1.0.0 "library version 1"
build_package "$REPO_V1" ylang-smoke-app 1.0.0 "application version 1" "ylang-smoke-lib>=1.0.0"
build_index "$REPO_V1"

export YSPM_ROOT="$TARGET"
export YSPM_ARCH=x86_64
export YSPM_REPOSITORY="file://$REPO_V1/index.json"

"$YSPM_BIN" update
"$YSPM_BIN" install --yes ylang-smoke-app
APP_FILE="$TARGET/usr/share/yspm-lifecycle/ylang-smoke-app.txt"
LIB_FILE="$TARGET/usr/share/yspm-lifecycle/ylang-smoke-lib.txt"
test "$(cat "$APP_FILE")" = "application version 1"
test "$(cat "$LIB_FILE")" = "library version 1"
"$YSPM_BIN" depends ylang-smoke-app > "$WORK/dependencies.txt"
grep -Fq "ylang-smoke-lib" "$WORK/dependencies.txt"
"$YSPM_BIN" why ylang-smoke-lib > "$WORK/why.txt"
grep -Fq "ylang-smoke-app" "$WORK/why.txt"
"$YSPM_BIN" check

# Publish a newer library version in the next local repository snapshot.
build_package "$REPO_V2" ylang-smoke-lib 1.1.0 "library version 2"
build_package "$REPO_V2" ylang-smoke-app 1.0.0 "application version 1" "ylang-smoke-lib>=1.0.0"
build_index "$REPO_V2"
export YSPM_REPOSITORY="file://$REPO_V2/index.json"
"$YSPM_BIN" update
"$YSPM_BIN" list --upgradable > "$WORK/upgradable.txt"
grep -Fq "ylang-smoke-lib" "$WORK/upgradable.txt"
"$YSPM_BIN" upgrade --yes
test "$(cat "$LIB_FILE")" = "library version 2"
"$YSPM_BIN" check

# Removing the explicitly requested application should leave its automatic
# dependency eligible for autoremove, without touching the isolated host.
"$YSPM_BIN" remove --yes ylang-smoke-app
test ! -e "$APP_FILE"
"$YSPM_BIN" autoremove --yes
test ! -e "$LIB_FILE"
"$YSPM_BIN" check

echo "PASS: YSPM repository update, dependency install, upgrade, remove, and autoremove lifecycle."
