#!/usr/bin/env bash
# shell/ssh/install.sh — install the managed SSH host entries as ~/.ssh/dotfiles.conf
#
# The installer owns ~/.ssh/dotfiles.conf alone. It creates ~/.ssh/config only when none exists and never edits an
# existing one: when `ssh -G` shows that the entries do not apply, it prints the include line to add.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE="$SCRIPT_DIR/dotfiles.conf"
SSH_DIR="$HOME/.ssh"
MANAGED="$SSH_DIR/dotfiles.conf"
CONFIG="$SSH_DIR/config"
INCLUDE_LINE='Include ~/.ssh/dotfiles.conf'

staged=""
trap '[[ -z "$staged" ]] || rm -f "$staged"' EXIT

refuse() {
  echo "  ✗ $1" >&2
  exit 1
}

# OpenSSH refuses a file that another user owns or that group or others can write.
safe_for_ssh() {
  local owner mode
  owner="$(stat -c %u "$1" 2>/dev/null || stat -f %u "$1")"
  mode="$(stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1")"
  [[ "$owner" == "$(id -u)" || "$owner" == 0 ]] && (( (8#$mode & 8#022) == 0 ))
}

# Prints the resolved settings that show whether the kierkegaard entry applies.
kierkegaard_settings() {
  ssh -F "$1" -G kierkegaard 2>/dev/null | grep -E '^(user|serveraliveinterval|serveralivecountmax) ' | sort
}

# Writes standard input to $1 through a staged file beside it, so $1 is either the old file or the complete new one.
# With $2 set to "keep", a differing existing file is copied to a backup once the staged file is complete.
publish() {
  local backup
  staged="$(mktemp "$(dirname "$1")/.$(basename "$1").new.XXXXXX")"
  cat > "$staged"
  chmod 600 "$staged"
  if [[ "${2:-}" == keep && -f "$1" ]] && ! cmp -s "$staged" "$1"; then
    backup="$(mktemp "$1.bak.XXXXXX")"
    cp -p "$1" "$backup"
    echo "  → Kept the previous $(basename "$1") at $backup"
  fi
  mv -f "$staged" "$1"
  staged=""
}

echo "  → Installing SSH host entries"

if [[ -L "$SSH_DIR" || ( -e "$SSH_DIR" && ! -d "$SSH_DIR" ) ]]; then
  refuse "$SSH_DIR exists but is not a directory"
fi
if [[ -L "$MANAGED" || ( -e "$MANAGED" && ! -f "$MANAGED" ) ]]; then
  refuse "$MANAGED exists but is not a regular file"
fi
[[ -e "$SSH_DIR" ]] || mkdir -m 700 "$SSH_DIR"

# A copy that OpenSSH would refuse to include is republished even when its content already matches.
if ! cmp -s "$SOURCE" "$MANAGED" || ! safe_for_ssh "$MANAGED"; then
  publish "$MANAGED" keep < "$SOURCE"
fi

if [[ ! -e "$CONFIG" && ! -L "$CONFIG" ]]; then
  publish "$CONFIG" < <(printf '%s\n' "$INCLUDE_LINE")
  echo "  → Created $CONFIG with the dotfiles include"
elif [[ -f "$CONFIG" && ! -L "$CONFIG" ]] && safe_for_ssh "$CONFIG" &&
  [[ "$(kierkegaard_settings "$CONFIG")" == "$(kierkegaard_settings "$SOURCE")" ]]; then
  : # the entries already apply
else
  echo "  ! The entries in $MANAGED do not apply yet. Add this line at the top of $CONFIG, above any Host or Match line:"
  echo "      $INCLUDE_LINE"
fi

echo "  ✔ SSH host entries installed"
