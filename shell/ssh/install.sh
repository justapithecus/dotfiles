#!/usr/bin/env bash
# shell/ssh/install.sh — install the managed SSH host entries as ~/.ssh/dotfiles.conf
#
# OpenSSH itself (`ssh -G`) decides whether the entries take effect, so the installer never parses ssh_config.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE="$SCRIPT_DIR/dotfiles.conf"
SSH_DIR="$HOME/.ssh"
MANAGED="$SSH_DIR/dotfiles.conf"
CONFIG="$SSH_DIR/config"
INCLUDE_LINE='Include ~/.ssh/dotfiles.conf'
# A host that the managed entries never name; its resolved settings must not change.
PROBE_HOST='dotfiles-unrelated-probe.invalid'

unfinished=()
cleanup() {
  local f
  for f in "${unfinished[@]+"${unfinished[@]}"}"; do rm -f "$f"; done
}
trap cleanup EXIT

refuse() {
  echo "  ✗ $1" >&2
  exit 1
}

# Prints the resolved settings that show whether the kierkegaard entry applies.
kierkegaard_settings() {
  ssh -F "$1" -G kierkegaard 2>/dev/null | grep -E '^(user|serveraliveinterval|serveralivecountmax) ' | sort
}

echo "  → Installing SSH host entries"
command -v ssh >/dev/null 2>&1 || refuse "ssh is not installed"

# 1. Validate before changing anything.
if [[ -L "$SSH_DIR" || ( -e "$SSH_DIR" && ! -d "$SSH_DIR" ) ]]; then
  refuse "$SSH_DIR exists but is not a directory"
fi
if [[ -d "$SSH_DIR" && ! ( -r "$SSH_DIR" && -w "$SSH_DIR" && -x "$SSH_DIR" ) ]]; then
  refuse "$SSH_DIR is not readable, writable, and searchable"
fi
if [[ -L "$CONFIG" ]]; then
  refuse "$CONFIG is a link; add '$INCLUDE_LINE' above its first Host or Match line by hand"
elif [[ -e "$CONFIG" && ! ( -f "$CONFIG" && -r "$CONFIG" ) ]]; then
  refuse "$CONFIG exists but is not a readable regular file"
fi
if [[ -L "$MANAGED" || ( -e "$MANAGED" && ! -f "$MANAGED" ) ]]; then
  refuse "$MANAGED exists but is not a regular file"
fi

mkdir -p "$SSH_DIR"
chmod 700 "$SSH_DIR"

# 2. Stage the managed file beside its destination, keep a differing copy, then rename it into place.
if ! cmp -s "$SOURCE" "$MANAGED"; then
  if [[ -f "$MANAGED" ]]; then
    backup="$(mktemp "$SSH_DIR/dotfiles.conf.bak.XXXXXX")"
    unfinished+=("$backup")
    cp -p "$MANAGED" "$backup"
    unfinished=("${unfinished[@]:0:${#unfinished[@]}-1}")
    echo "  → Backed up the existing dotfiles.conf to $backup"
  fi
  staged="$(mktemp "$SSH_DIR/dotfiles.conf.new.XXXXXX")"
  unfinished+=("$staged")
  cp "$SOURCE" "$staged"
  chmod 600 "$staged"
  mv -f "$staged" "$MANAGED"
  unfinished=()
fi
chmod 600 "$MANAGED"

# 3. Add the include only when OpenSSH does not already apply the entries, and verify the result before using it.
expected="$(kierkegaard_settings "$MANAGED")"
current_config="$CONFIG"
[[ -f "$CONFIG" ]] || current_config=/dev/null
if [[ "$(kierkegaard_settings "$current_config")" != "$expected" ]]; then
  staged="$(mktemp "$SSH_DIR/config.new.XXXXXX")"
  unfinished+=("$staged")
  if [[ -f "$CONFIG" ]]; then
    { printf '%s\n\n' "$INCLUDE_LINE"; cat "$CONFIG"; } > "$staged"
  else
    printf '%s\n' "$INCLUDE_LINE" > "$staged"
  fi
  chmod 600 "$staged"
  if [[ "$(kierkegaard_settings "$staged")" != "$expected" ]]; then
    refuse "$CONFIG keeps the kierkegaard entry from applying; add '$INCLUDE_LINE' above its first Host or Match line by hand"
  fi
  if [[ "$(ssh -F "$staged" -G "$PROBE_HOST" 2>/dev/null)" != "$(ssh -F "$current_config" -G "$PROBE_HOST" 2>/dev/null)" ]]; then
    refuse "adding the include to $CONFIG would change settings for other hosts; add it by hand"
  fi
  if [[ -f "$CONFIG" ]]; then
    backup="$(mktemp "$SSH_DIR/config.bak.XXXXXX")"
    unfinished+=("$backup")
    cp -p "$CONFIG" "$backup"
    unfinished=("$staged")
    mv -f "$staged" "$CONFIG"
    echo "  → Added the dotfiles include to $CONFIG (backup at $backup)"
  else
    mv -f "$staged" "$CONFIG"
    echo "  → Created $CONFIG with the dotfiles include"
  fi
  unfinished=()
fi

echo "  ✔ SSH host entries installed"
