#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE="${GOBLIN_BANK_IMAGE:-goblin-bank-test}"

cd "$ROOT_DIR"

TARGETS=()
if [ "$#" -gt 0 ]; then
  TARGETS=("$@")
else
  for dir in Core Collectors UI tests; do
    if [ -d "$dir" ]; then
      TARGETS+=("$dir")
    fi
  done
fi

if [ "${#TARGETS[@]}" -eq 0 ]; then
  echo "No Lua source directories found to lint." >&2
  exit 1
fi

if command -v luacheck >/dev/null 2>&1 && [ "${GOBLIN_BANK_USE_DOCKER:-0}" != "1" ]; then
  exec luacheck --config .luacheckrc "${TARGETS[@]}"
fi

exec docker run --rm \
  -v "$ROOT_DIR:/workspace" \
  -w /workspace \
  "$IMAGE" \
  luacheck --config .luacheckrc "${TARGETS[@]}"
