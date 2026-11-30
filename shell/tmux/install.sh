#!/usr/bin/env bash
# shell/tmux/install.sh — install tmux config (XDG layout)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMUX_DEST="$HOME/.config/tmux"

echo "  → Installing tmux config"
mkdir -p "$TMUX_DEST"

# Keep a backup of any existing config that isn't already the managed one.
if [[ -f "$TMUX_DEST/tmux.conf" ]] && ! cmp -s "$SCRIPT_DIR/tmux.conf" "$TMUX_DEST/tmux.conf"; then
  backup="$TMUX_DEST/tmux.conf.bak.$(date +%Y%m%d_%H%M%S)"
  mv "$TMUX_DEST/tmux.conf" "$backup"
  echo "  → Backed up existing tmux.conf to $backup (move custom settings to tmux.local.conf)"
fi
rm -f "$TMUX_DEST/tmux.conf"
cp -f "$SCRIPT_DIR/tmux.conf" "$TMUX_DEST/tmux.conf"

# Create local overrides placeholder if missing
if [[ ! -f "$TMUX_DEST/tmux.local.conf" ]]; then
  printf '# Local tmux overrides (not managed by dotfiles)\n' > "$TMUX_DEST/tmux.local.conf"
  echo "  → Created tmux.local.conf placeholder"
fi

echo "  ✔ tmux config installed"

# tmux-session: sessions and agent conversations that survive a reboot (Linux with systemd only).
if [[ "$(uname -s)" == "Linux" ]] && command -v systemctl >/dev/null 2>&1; then
  UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
  mkdir -p "$HOME/.local/bin" "$UNIT_DIR"
  install -m 0755 "$SCRIPT_DIR/tmux-session" "$HOME/.local/bin/tmux-session"
  install -m 0644 "$SCRIPT_DIR/tmux-session.service" "$UNIT_DIR/tmux-session.service"
  systemctl --user daemon-reload
  systemctl --user enable tmux-session.service
  echo "  ✔ tmux-session installed and tmux-session.service enabled"
  if [[ "$(loginctl show-user "$USER" -p Linger --value 2>/dev/null)" != "yes" ]]; then
    echo "  → tmux-session.service starts at boot only with lingering: loginctl enable-linger $USER"
  fi
fi
