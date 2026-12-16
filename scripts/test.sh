#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE="${GOBLIN_BANK_IMAGE:-goblin-bank-test}"

if command -v lua5.1 >/dev/null 2>&1 && [ "${GOBLIN_BANK_USE_DOCKER:-0}" != "1" ]; then
  cd "$ROOT_DIR"
  exec lua5.1 tests/run_tests.lua "$@"
fi

exec docker run --rm \
  -v "$ROOT_DIR:/workspace" \
  -w /workspace \
  "$IMAGE" \
  lua5.1 tests/run_tests.lua "$@"
