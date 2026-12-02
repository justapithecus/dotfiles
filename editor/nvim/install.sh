#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
STAMP="$(date +%Y%m%d_%H%M%S)"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
SRC_DIR="$ROOT/overlay"
STARTER_URL="https://github.com/LazyVim/starter"

NATIVE=0
MODE="abort" # abort|backup|overwrite

usage() {
  cat <<'USAGE'
Usage: nvim/install.sh [--native] [--backup|--overwrite] [--yes]

  --native     Install native build deps (gcc/make/cmake/ninja/pkg-config + rust/cargo)
  --backup     Move existing ~/.config/nvim to ~/.config/nvim.bak.<timestamp>
  --overwrite  Remove existing ~/.config/nvim before installing
  --yes        Has no effect (kept for existing callers). An existing config is
               refused, never replaced interactively, unless --backup/--overwrite is given
USAGE
}

while [ $# -gt 0 ]; do
  case "$1" in
    --native) NATIVE=1 ;;
    --backup) MODE="backup" ;;
    --overwrite) MODE="overwrite" ;;
    --yes) ;; # no effect; kept for existing callers
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown arg: $1" >&2; usage; exit 2 ;;
  esac
  shift
done

# --- Bash 3.2-compatible package-file reader ---
read_pkg_file() {
  local _file="$1"
  while IFS= read -r line; do
    [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
    echo "$line"
  done < "$_file"
}

OS="$(uname -s)"
case "$OS" in
  Linux)  PLATFORM="linux" ;;
  Darwin) PLATFORM="darwin" ;;
  *) echo "✖ Unsupported OS: $OS" >&2; exit 1 ;;
esac

PKGS=()
while IFS= read -r pkg; do
  PKGS+=("$pkg")
done < <(read_pkg_file "$ROOT/pkgs/base-${PLATFORM}.txt")

if [ $NATIVE -eq 1 ]; then
  while IFS= read -r pkg; do
    PKGS+=("$pkg")
  done < <(read_pkg_file "$ROOT/pkgs/native-build-${PLATFORM}.txt")
fi

case "$PLATFORM" in
  linux)
    sudo zypper -n refresh
    sudo zypper -n in "${PKGS[@]}"
    ;;
  darwin)
    # No Homebrew or Xcode Command Line Tools on macOS: every tool comes
    # from mise (git is installed by the top-level install.sh).
    export PATH="$HOME/.local/bin:$PATH"
    if ! command -v mise >/dev/null 2>&1; then
      echo "✖ mise not found; run the top-level install.sh first" >&2
      exit 1
    fi
    mise use -g -y "${PKGS[@]}"
    eval "$(mise activate bash --shims)"
    ;;
esac

if [ -e "$CONFIG_DIR" ] || [ -L "$CONFIG_DIR" ]; then
  if [ "$MODE" = "backup" ]; then
    mv "$CONFIG_DIR" "${CONFIG_DIR}.bak.${STAMP}"
  elif [ "$MODE" = "overwrite" ]; then
    rm -rf "$CONFIG_DIR"
  else
    echo "Refusing: $CONFIG_DIR exists; use --backup or --overwrite." >&2
    exit 1
  fi
fi

mkdir -p "$(dirname "$CONFIG_DIR")"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

git clone --depth 1 "$STARTER_URL" "$TMP/nvim"
rm -rf "$TMP/nvim/.git"

rsync -a --delete "$TMP/nvim/" "$CONFIG_DIR/"
rsync -a "$SRC_DIR/" "$CONFIG_DIR/"

nvim --headless "+Lazy! sync" +qa
