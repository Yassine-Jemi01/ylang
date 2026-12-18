#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

if [[ ! -x "$REPO_ROOT/install.sh" ]]; then
  printf '[YLang] Run the unified installer from the repository root: %s/install.sh\n' "$REPO_ROOT" >&2
  exit 1
fi

exec bash "$REPO_ROOT/install.sh" "$@"
