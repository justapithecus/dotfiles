#!/usr/bin/env bash
# shell/ssh/install.sh — install the managed SSH host entries as ~/.ssh/dotfiles.conf
#
# OpenSSH itself (`ssh -G`) decides whether the entries take effect, so the installer never parses ssh_config.
# A final check runs on the finished files, backups included, and rolls every change back if it fails.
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

# Resolves a host under a config; fails when OpenSSH cannot resolve it.
resolve() {
  ssh -F "$1" -G "$2" 2>/dev/null
}

# Prints the resolved settings that show whether the kierkegaard entry applies.
kierkegaard_settings() {
  local out
  out="$(resolve "$1" kierkegaard)" || return 1
  printf '%s\n' "$out" | grep -E '^(user|serveraliveinterval|serveralivecountmax) ' | sort
}

# OpenSSH refuses a user config that another user owns or that group or others can write.
safe_for_ssh() {
  local owner mode
  owner="$(stat -c %u "$1" 2>/dev/null || stat -f %u "$1")"
  mode="$(stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1")"
  [[ "$owner" == "$(id -u)" || "$owner" == 0 ]] && (( (8#$mode & 8#022) == 0 ))
}

echo "  → Installing SSH host entries"
command -v ssh >/dev/null 2>&1 || refuse "ssh is not installed"

# 1. Validate before changing anything.
if [[ -L "$SSH_DIR" || ( -e "$SSH_DIR" && ! -d "$SSH_DIR" ) ]]; then
  refuse "$SSH_DIR exists but is not a directory"
fi
if [[ -d "$SSH_DIR" && ! ( -r "$SSH_DIR" && -w "$SSH_DIR" && -x "$SSH_DIR" ) ]]; then
  refuse "$SSH_DIR must be a readable, writable, and searchable directory"
fi
if [[ -L "$CONFIG" ]]; then
  refuse "$CONFIG is a link; add '$INCLUDE_LINE' to the top of the file it names by hand"
elif [[ -e "$CONFIG" ]]; then
  [[ -f "$CONFIG" && -r "$CONFIG" ]] || refuse "$CONFIG must be a readable regular file"
  safe_for_ssh "$CONFIG" || refuse "$CONFIG is owned by another user or writable by group or others; OpenSSH would refuse it"
fi
if [[ -L "$MANAGED" || ( -e "$MANAGED" && ! -f "$MANAGED" ) ]]; then
  refuse "$MANAGED must be a regular file"
fi

# OpenSSH refuses an included file with loose permissions, so the managed file's mode is repaired before any check.
[[ -f "$MANAGED" ]] && chmod 600 "$MANAGED"

current_config="$CONFIG"
[[ -f "$CONFIG" ]] || current_config=/dev/null
baseline="$(resolve "$current_config" "$PROBE_HOST")" ||
  refuse "OpenSSH cannot resolve an unrelated host under $CONFIG; fix it before installing"
expected="$(kierkegaard_settings "$SOURCE")" || refuse "OpenSSH cannot read $SOURCE"

mkdir -p "$SSH_DIR"
chmod 700 "$SSH_DIR"

managed_backup=""
managed_created=0
config_backup=""
config_created=0

rollback() {
  if [[ -n "$config_backup" ]]; then
    cp -p "$config_backup" "$CONFIG"
  elif [[ "$config_created" == 1 ]]; then
    rm -f "$CONFIG"
  fi
  if [[ -n "$managed_backup" ]]; then
    cp -p "$managed_backup" "$MANAGED"
  elif [[ "$managed_created" == 1 ]]; then
    rm -f "$MANAGED"
  fi
  # A backup may match an include of the restored config, so the restored state holds no new file.
  rm -f "${config_backup:-/nonexistent}" "${managed_backup:-/nonexistent}"
  refuse "$1; every change was rolled back"
}

# 2. Stage the managed file beside its destination, keep a differing copy, then rename it into place.
if ! cmp -s "$SOURCE" "$MANAGED"; then
  if [[ -f "$MANAGED" ]]; then
    backup="$(mktemp "$SSH_DIR/dotfiles.conf.bak.XXXXXX")"
    unfinished+=("$backup")
    cp -p "$MANAGED" "$backup"
    unfinished=()
    managed_backup="$backup"
    echo "  → Backed up the existing dotfiles.conf to $backup"
  else
    managed_created=1
  fi
  staged="$(mktemp "$SSH_DIR/dotfiles.conf.new.XXXXXX")"
  unfinished+=("$staged")
  cp "$SOURCE" "$staged"
  chmod 600 "$staged"
  mv -f "$staged" "$MANAGED"
  unfinished=()
fi
chmod 600 "$MANAGED"

# 3. Add the include at the top of the config only when OpenSSH does not already apply the entries.
if [[ "$(kierkegaard_settings "$current_config" || true)" != "$expected" ]]; then
  staged="$(mktemp "$SSH_DIR/config.new.XXXXXX")"
  unfinished+=("$staged")
  if [[ -f "$CONFIG" ]]; then
    { printf '%s\n\n' "$INCLUDE_LINE"; cat "$CONFIG"; } > "$staged"
  else
    printf '%s\n' "$INCLUDE_LINE" > "$staged"
  fi
  chmod 600 "$staged"
  if [[ -f "$CONFIG" ]]; then
    backup="$(mktemp "$SSH_DIR/config.bak.XXXXXX")"
    unfinished+=("$backup")
    cp -p "$CONFIG" "$backup"
    unfinished=("$staged")
    config_backup="$backup"
  else
    config_created=1
  fi
  mv -f "$staged" "$CONFIG"
  unfinished=()
  [[ -n "$config_backup" ]] && echo "  → Added the dotfiles include to $CONFIG (backup at $config_backup)"
  [[ "$config_created" == 1 ]] && echo "  → Created $CONFIG with the dotfiles include"
fi

# 4. Verify the finished files, backups included, and roll back on any difference.
final_config="$CONFIG"
[[ -f "$CONFIG" ]] || final_config=/dev/null
actual="$(kierkegaard_settings "$final_config")" || rollback "OpenSSH cannot resolve kierkegaard under $CONFIG"
[[ "$actual" == "$expected" ]] || rollback "$CONFIG keeps the kierkegaard entry from applying; add '$INCLUDE_LINE' to its top by hand"
after="$(resolve "$final_config" "$PROBE_HOST")" || rollback "OpenSSH cannot resolve an unrelated host after the change"
[[ "$after" == "$baseline" ]] || rollback "the change would alter settings for other hosts"

echo "  ✔ SSH host entries installed"
