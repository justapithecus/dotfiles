#!/usr/bin/env bash
# shell/ssh/install.sh — install managed SSH host entries into ~/.ssh/config.d
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SSH_DIR="$HOME/.ssh"
CONF_D="$SSH_DIR/config.d"
CONFIG="$SSH_DIR/config"
INCLUDE_LINE='Include ~/.ssh/config.d/*.conf'

echo "  → Installing SSH host entries"
mkdir -p "$CONF_D"
chmod 700 "$SSH_DIR" "$CONF_D"

for src in "$SCRIPT_DIR"/config.d/*.conf; do
  dest="$CONF_D/$(basename "$src")"
  cp -f "$src" "$dest"
  chmod 600 "$dest"
done

# An Include before the first Host block applies to every host, so it goes first.
if [[ ! -f "$CONFIG" ]]; then
  printf '%s\n' "$INCLUDE_LINE" > "$CONFIG"
  chmod 600 "$CONFIG"
  echo "  → Created $CONFIG with the config.d include"
elif ! grep -qxF "$INCLUDE_LINE" "$CONFIG"; then
  backup="$CONFIG.bak.$(date +%Y%m%d_%H%M%S)"
  cp -p "$CONFIG" "$backup"
  { printf '%s\n\n' "$INCLUDE_LINE"; cat "$backup"; } > "$CONFIG"
  chmod 600 "$CONFIG"
  echo "  → Added the config.d include to $CONFIG (backup at $backup)"
fi

echo "  ✔ SSH host entries installed"
