#!/usr/bin/env bash
# shell/ssh/install.sh — install the managed SSH host entries as ~/.ssh/dotfiles.conf
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SSH_DIR="$HOME/.ssh"
MANAGED="$SSH_DIR/dotfiles.conf"
CONFIG="$SSH_DIR/config"
INCLUDE_LINE='Include ~/.ssh/dotfiles.conf'
stamp="$(date +%Y%m%d_%H%M%S)"

echo "  → Installing SSH host entries"
mkdir -p "$SSH_DIR"
chmod 700 "$SSH_DIR"

# Keep a differing managed file before replacing it; a link is removed, never written through.
if [[ -L "$MANAGED" ]]; then
  rm -f "$MANAGED"
elif [[ -f "$MANAGED" ]] && ! cmp -s "$SCRIPT_DIR/dotfiles.conf" "$MANAGED"; then
  mv "$MANAGED" "$MANAGED.bak.$stamp"
  echo "  → Backed up the existing dotfiles.conf to $MANAGED.bak.$stamp"
fi
if [[ ! -f "$MANAGED" ]]; then
  cp "$SCRIPT_DIR/dotfiles.conf" "$MANAGED"
fi
chmod 600 "$MANAGED"

# The include applies to every host only above the first Host or Match line, so it must sit there.
if [[ -L "$CONFIG" ]]; then
  echo "  ✗ $CONFIG is a link; add '$INCLUDE_LINE' above its first Host line by hand" >&2
  exit 1
fi
if [[ ! -f "$CONFIG" ]]; then
  tmp="$(mktemp "$SSH_DIR/config.XXXXXX")"
  printf '%s\n' "$INCLUDE_LINE" > "$tmp"
  chmod 600 "$tmp"
  mv "$tmp" "$CONFIG"
  echo "  → Created $CONFIG with the dotfiles include"
else
  include_at="$(grep -nxF "$INCLUDE_LINE" "$CONFIG" | head -1 | cut -d: -f1 || true)"
  block_at="$(grep -niE '^[[:space:]]*(Host|Match)[[:space:]]' "$CONFIG" | head -1 | cut -d: -f1 || true)"
  if [[ -n "$include_at" ]]; then
    if [[ -n "$block_at" && "$include_at" -gt "$block_at" ]]; then
      echo "  ✗ $CONFIG includes dotfiles.conf inside a Host or Match block (line $include_at); move it above line $block_at" >&2
      exit 1
    fi
  else
    cp -p "$CONFIG" "$CONFIG.bak.$stamp"
    tmp="$(mktemp "$SSH_DIR/config.XXXXXX")"
    { printf '%s\n\n' "$INCLUDE_LINE"; cat "$CONFIG"; } > "$tmp"
    chmod 600 "$tmp"
    mv "$tmp" "$CONFIG"
    echo "  → Added the dotfiles include to $CONFIG (backup at $CONFIG.bak.$stamp)"
  fi
fi

echo "  ✔ SSH host entries installed"
