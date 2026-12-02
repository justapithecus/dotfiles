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
# Needs a reachable user manager: WSL, containers, and SSH sessions without a user bus have systemctl but no manager.
if [[ "$(uname -s)" == "Linux" ]] && systemctl --user show-environment >/dev/null 2>&1; then
  UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
  mkdir -p "$HOME/.local/bin" "$UNIT_DIR"
  install -m 0755 "$SCRIPT_DIR/tmux-session" "$HOME/.local/bin/tmux-session"
  for unit in tmux-session.service tmux-session-autopark.service tmux-session-autopark.timer; do
    install -m 0644 "$SCRIPT_DIR/$unit" "$UNIT_DIR/$unit"
  done
  systemctl --user daemon-reload
  # Start it now too: its shutdown save covers only a running unit, so sessions already open would otherwise be
  # lost at the next reboot. A tmux server that is already up is kept as is.
  systemctl --user enable --now tmux-session.service
  systemctl --user enable --now tmux-session-autopark.timer
  echo "  ✔ tmux-session installed; tmux-session.service and tmux-session-autopark.timer enabled and started"
  if [[ "$(loginctl show-user "$USER" -p Linger --value 2>/dev/null)" != "yes" ]]; then
    echo "  → tmux-session.service starts at boot only with lingering: loginctl enable-linger $USER"
  fi
fi
