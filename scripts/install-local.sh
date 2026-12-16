#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ADDON_NAME="GoblinBank"
DRY_RUN=0
CUSTOM_PATH=""

usage() {
  cat <<'EOF'
Usage: ./scripts/install-local.sh [--dry-run] [ADDONS_DIR]

Symlinks this repository into WoW: Forever's _forever_/Interface/AddOns/GoblinBank.

Options:
  --dry-run   Print the resolved target path without modifying the filesystem.
  -h, --help  Show this help message.

Environment:
  WOW_FOREVER_ADDONS_DIR  Override auto-detection with a custom AddOns directory.
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
    *)
      if [ -n "$CUSTOM_PATH" ]; then
        echo "Unexpected extra argument: $1" >&2
        usage >&2
        exit 1
      fi
      CUSTOM_PATH="$1"
      shift
      ;;
  esac
done

normalize_addons_dir() {
  local raw="$1"
  while [ "$raw" != "/" ] && [[ "$raw" == */ ]]; do
    raw="${raw%/}"
  done
  case "$raw" in
    _forever_|*/_forever_)
      printf '%s/Interface/AddOns\n' "$raw"
      ;;
    _forever_/Interface|*/_forever_/Interface)
      printf '%s/AddOns\n' "$raw"
      ;;
    *)
      printf '%s\n' "$raw"
      ;;
  esac
}

detect_addons_dir() {
  local candidates=(
    "$HOME/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns"
    "$HOME/Games/world-of-warcraft/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns"
    "$HOME/.wine/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns"
    "$HOME/.local/share/Steam/steamapps/compatdata"/*/pfx/drive_c/"Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns"
    "/mnt/c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns"
    "/Applications/World of Warcraft/_forever_/Interface/AddOns"
  )

  local path
  for path in "${candidates[@]}"; do
    if [ -n "$path" ] && [ -d "$path" ]; then
      normalize_addons_dir "$path"
      return 0
    fi
  done

  return 1
}

ADDONS_DIR=""
if [ -n "$CUSTOM_PATH" ]; then
  ADDONS_DIR="$(normalize_addons_dir "$CUSTOM_PATH")"
elif [ -n "${WOW_FOREVER_ADDONS_DIR:-}" ]; then
  ADDONS_DIR="$(normalize_addons_dir "$WOW_FOREVER_ADDONS_DIR")"
elif ADDONS_DIR="$(detect_addons_dir)"; then
  :
else
  echo "Could not auto-detect _forever_/Interface/AddOns." >&2
  echo "Pass the path explicitly or set WOW_FOREVER_ADDONS_DIR." >&2
  exit 1
fi

TARGET="$ADDONS_DIR/$ADDON_NAME"

if [ "$DRY_RUN" -eq 1 ]; then
  echo "$TARGET"
  exit 0
fi

if [ ! -d "$ADDONS_DIR" ]; then
  echo "AddOns directory does not exist: $ADDONS_DIR" >&2
  exit 1
fi

if [ -e "$TARGET" ] && [ ! -L "$TARGET" ]; then
  echo "Refusing to overwrite non-symlink target: $TARGET" >&2
  echo "Move or back up that directory manually, then re-run this script." >&2
  exit 1
fi

ln -sfn "$ROOT_DIR" "$TARGET"
echo "Linked $TARGET -> $ROOT_DIR"
