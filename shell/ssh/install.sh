#!/usr/bin/env bash
# shell/ssh/install.sh — install the managed SSH host entries as ~/.ssh/dotfiles.conf
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SSH_DIR="$HOME/.ssh"
MANAGED="$SSH_DIR/dotfiles.conf"
CONFIG="$SSH_DIR/config"
INCLUDE_LINE='Include ~/.ssh/dotfiles.conf'

refuse() {
  echo "  ✗ $1" >&2
  exit 1
}

echo "  → Installing SSH host entries"

# 1. Validate before changing anything.
if [[ -L "$CONFIG" ]]; then
  refuse "$CONFIG is a link; add '$INCLUDE_LINE' above its first Host or Match line by hand"
elif [[ -e "$CONFIG" && ! -f "$CONFIG" ]]; then
  refuse "$CONFIG exists but is not a regular file"
fi
if [[ -e "$MANAGED" && ! -L "$MANAGED" && ! -f "$MANAGED" ]]; then
  refuse "$MANAGED exists but is not a regular file"
fi

needs_include=1
if [[ -f "$CONFIG" ]]; then
  # OpenSSH keywords are case-insensitive and take either whitespace or '=' before their value.
  block_at="$(grep -niE '^[[:space:]]*(host|match)([[:space:]]|=)' "$CONFIG" | head -1 | cut -d: -f1 || true)"
  while IFS=: read -r at line; do
    [[ -n "$at" ]] || continue
    if [[ "$line" == "$INCLUDE_LINE" && ( -z "$block_at" || "$at" -lt "$block_at" ) ]]; then
      needs_include=0
    else
      refuse "$CONFIG line $at includes dotfiles.conf in another form or inside a Host or Match block; leave one '$INCLUDE_LINE' above line ${block_at:-1}"
    fi
  done < <(grep -niE '^[[:space:]]*include([[:space:]]|=).*dotfiles\.conf' "$CONFIG" || true)
fi

mkdir -p "$SSH_DIR"
chmod 700 "$SSH_DIR"

# 2. Stage the managed file beside its destination, keep a differing copy, then rename it into place.
if [[ -L "$MANAGED" ]] || ! cmp -s "$SCRIPT_DIR/dotfiles.conf" "$MANAGED"; then
  if [[ -f "$MANAGED" && ! -L "$MANAGED" ]]; then
    backup="$(mktemp "$SSH_DIR/dotfiles.conf.bak.XXXXXX")"
    cp -p "$MANAGED" "$backup"
    echo "  → Backed up the existing dotfiles.conf to $backup"
  fi
  staged="$(mktemp "$SSH_DIR/dotfiles.conf.new.XXXXXX")"
  cp "$SCRIPT_DIR/dotfiles.conf" "$staged"
  chmod 600 "$staged"
  mv -f "$staged" "$MANAGED"
fi

# 3. Put the include above the first Host or Match line, where it applies to every host.
if [[ ! -e "$CONFIG" ]]; then
  staged="$(mktemp "$SSH_DIR/config.new.XXXXXX")"
  printf '%s\n' "$INCLUDE_LINE" > "$staged"
  chmod 600 "$staged"
  mv -f "$staged" "$CONFIG"
  echo "  → Created $CONFIG with the dotfiles include"
elif [[ "$needs_include" == 1 ]]; then
  backup="$(mktemp "$SSH_DIR/config.bak.XXXXXX")"
  cp -p "$CONFIG" "$backup"
  staged="$(mktemp "$SSH_DIR/config.new.XXXXXX")"
  { printf '%s\n\n' "$INCLUDE_LINE"; cat "$CONFIG"; } > "$staged"
  chmod 600 "$staged"
  mv -f "$staged" "$CONFIG"
  echo "  → Added the dotfiles include to $CONFIG (backup at $backup)"
fi

echo "  ✔ SSH host entries installed"
