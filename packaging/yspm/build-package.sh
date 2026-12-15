#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
VERSION="$(tr -d '\r\n' < "$ROOT/VERSION")"
YSPM_BIN="${YSPM_BIN:-yspm}"
YSPM_ABI="${YSPM_ABI:-yspm-abi-1}"
YSPM_ARCH="${YSPM_ARCH:-x86_64}"
CC="${CC:-gcc}"
OUTPUT_DIR="${YSPM_OUTPUT_DIR:-$ROOT/build/ylang-yspm}"
OUTPUT="$OUTPUT_DIR/ylang-$VERSION-$YSPM_ARCH.yspkg"

if ! command -v "$YSPM_BIN" >/dev/null 2>&1; then
    echo "build-yspm-package: cannot find yspm; set YSPM_BIN to its executable" >&2
    exit 127
fi
if [[ ! "$VERSION" =~ ^[A-Za-z0-9][A-Za-z0-9.+_-]*$ ]]; then
    echo "build-yspm-package: VERSION contains unsupported characters: $VERSION" >&2
    exit 2
fi

STAGE="$(mktemp -d)"
cleanup() {
    rm -rf -- "$STAGE"
}
trap cleanup EXIT

CFLAGS="${YLANG_PACKAGE_CFLAGS:--std=c17 -Wall -Wextra -Wpedantic -Wconversion -Wshadow -Wstrict-prototypes -O2}"
LDFLAGS="${YLANG_PACKAGE_LDFLAGS:--static}"
make -C "$ROOT" clean all CC="$CC" CFLAGS="$CFLAGS" LDFLAGS="$LDFLAGS" PREFIX=/usr
make -C "$ROOT" DESTDIR="$STAGE" PREFIX=/usr install

install -d \
    "$STAGE/usr/share/ylang/stdlib" \
    "$STAGE/usr/share/doc/ylang" \
    "$STAGE/usr/share/licenses/ylang" \
    "$STAGE/usr/include/ylang"

# Ship the source-level standard library and optional SDL2 runtime sources.
cp -a "$ROOT/stdlib/." "$STAGE/usr/share/ylang/stdlib/"
install -m 644 "$ROOT/include/ylang/gui.h" "$STAGE/usr/include/ylang/gui.h"
install -m 644 "$ROOT/LICENSE" "$STAGE/usr/share/licenses/ylang/LICENSE"

doc_files=(
    README.md
    docs/language-spec.md
    CHANGELOG.md
    "docs/CHANGELOG-${VERSION}.md"
    docs/JSON.md
    docs/HTTP-STREAMING.md
    docs/error-codes.md
    docs/CLI.md
    docs/ACCEPTANCE-2.2.0.md
    docs/CHANGELOG-2.1.0.md
    docs/CHANGELOG-2.0.0.md
    docs/CHANGELOG-2.0-BETA.md
    docs/MEMORY-MODEL.md
    docs/GAME2D.md
    docs/HTTP.md
    docs/PERFORMANCE.md
    docs/SECURITY.md
    docs/DEBUGGER.md
    docs/DEBUGGER-SPEC.md
    docs/ROADMAP-2.2.0.md
    docs/NIX.md
    docs/WINDOWS.md
    docs/GUI-API-SPEC.md
    docs/RELEASE-CHECKLIST-2.3.0.md
    docs/POST-RELEASE-CHECKLIST-2.3.0.md
)

# Keep the current version's changelog from the dynamic entry above, and ship
# both the stable 2.2 notes and the 2.3 development notes exactly once.
if [[ "$VERSION" != "2.2.0" ]]; then
    doc_files+=(docs/CHANGELOG-2.2.0.md)
fi
if [[ "$VERSION" != "2.3.0" ]]; then
    doc_files+=(docs/CHANGELOG-2.3.0.md)
fi

# Include the roadmap that matches the package version. The roadmap must be
# copied before invoking YSPM; appending it after package creation omits it.
roadmap="docs/ROADMAP-$VERSION.md"
if [[ -f "$ROOT/$roadmap" ]]; then
    doc_files+=("$roadmap")
else
    echo "build-yspm-package: missing version-matched roadmap: $roadmap" >&2
    exit 1
fi

for file in "${doc_files[@]}"; do
    if [[ -f "$ROOT/$file" ]]; then
        install -m 644 "$ROOT/$file" "$STAGE/usr/share/doc/ylang/$(basename "$file")"
    fi
done

mkdir -p "$OUTPUT_DIR"
"$YSPM_BIN" build \
    --root "$STAGE" \
    --output "$OUTPUT" \
    --name ylang \
    --version "$VERSION" \
    --description "YLang compiler and standard library" \
    --abi "$YSPM_ABI" \
    --arch "$YSPM_ARCH" \
    --license MIT \
    --maintainer "YLang project"

test -s "$OUTPUT"
printf 'Built YSPM package: %s\n' "$OUTPUT"

