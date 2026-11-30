#!/usr/bin/env bash
# shell/ssh/install.sh — install the managed SSH host entries as ~/.ssh/dotfiles.conf
#
# OpenSSH itself (`ssh -G`) decides whether the entries take effect, so the installer never parses ssh_config.
# Every change stays pending until a final check on the finished files passes; any failure or interruption
# before then rolls the change back, unless the user edited the file in the meantime.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE="$SCRIPT_DIR/dotfiles.conf"
SSH_DIR="$HOME/.ssh"
MANAGED="$SSH_DIR/dotfiles.conf"
CONFIG="$SSH_DIR/config"
INCLUDE_LINE='Include ~/.ssh/dotfiles.conf'
# A host that the managed entries never name; its resolved settings must not change.
PROBE_HOST='dotfiles-unrelated-probe.invalid'

say() { echo "  → $1"; }
fail() { echo "  ✗ $1" >&2; }

# OpenSSH refuses a file that another user owns or that group or others can write.
safe_for_ssh() {
  local owner mode
  owner="$(stat -c %u "$1" 2>/dev/null || stat -f %u "$1")"
  mode="$(stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1")"
  [[ "$owner" == "$(id -u)" || "$owner" == 0 ]] && (( (8#$mode & 8#022) == 0 ))
}

digest() { cksum < "$1"; }

# Resolves a host under a config; fails when OpenSSH cannot resolve it.
resolve() { ssh -F "$1" -G "$2" 2>/dev/null; }

# Prints the resolved settings that show whether the kierkegaard entry applies.
kierkegaard_settings() {
  local out
  out="$(resolve "$1" kierkegaard)" || return 1
  printf '%s\n' "$out" | grep -E '^(user|serveraliveinterval|serveralivecountmax) ' | sort
}

# State of the pending change.
pending=0
unfinished=()
managed_backup="" managed_created=0 managed_digest=""
config_backup="" config_created=0 config_digest=""

# Restores one destination only when it still holds what the installer wrote.
restore() {
  local dest="$1" backup="$2" created="$3" written="$4"
  [[ -n "$written" ]] || return 0
  if [[ ! -f "$dest" || "$(digest "$dest")" != "$written" ]]; then
    fail "$dest changed during the install; left it in place${backup:+ with the backup at $backup}"
    return 0
  fi
  if [[ -n "$backup" ]]; then
    cp -p "$backup" "$dest"
    rm -f "$backup"
  elif [[ "$created" == 1 ]]; then
    rm -f "$dest"
  fi
}

finish() {
  local status=$?
  local f
  for f in "${unfinished[@]+"${unfinished[@]}"}"; do rm -f "$f"; done
  if [[ "$pending" == 1 ]]; then
    restore "$CONFIG" "$config_backup" "$config_created" "$config_digest"
    restore "$MANAGED" "$managed_backup" "$managed_created" "$managed_digest"
    fail "the install did not finish; its changes were rolled back"
    (( status != 0 )) || status=1
  fi
  exit "$status"
}
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

refuse() {
  fail "$1"
  exit 1
}

echo "  → Installing SSH host entries"
command -v ssh >/dev/null 2>&1 || refuse "ssh is not installed"

# 1. Validate before reading or changing anything inside ~/.ssh.
if [[ -L "$SSH_DIR" ]]; then
  refuse "$SSH_DIR is a link"
elif [[ -e "$SSH_DIR" ]]; then
  [[ -d "$SSH_DIR" && -r "$SSH_DIR" && -w "$SSH_DIR" && -x "$SSH_DIR" ]] ||
    refuse "$SSH_DIR must be a readable, writable, and searchable directory"
  safe_for_ssh "$SSH_DIR" || refuse "$SSH_DIR is owned by another user or writable by group or others"
fi
if [[ -L "$CONFIG" ]]; then
  refuse "$CONFIG is a link; add '$INCLUDE_LINE' to the top of the file it names by hand"
elif [[ -e "$CONFIG" ]]; then
  [[ -f "$CONFIG" && -r "$CONFIG" ]] || refuse "$CONFIG must be a readable regular file"
  safe_for_ssh "$CONFIG" || refuse "$CONFIG is owned by another user or writable by group or others"
fi
replace_unsafe_managed=0
if [[ -L "$MANAGED" ]]; then
  refuse "$MANAGED is a link"
elif [[ -e "$MANAGED" ]]; then
  [[ -f "$MANAGED" && -r "$MANAGED" ]] || refuse "$MANAGED must be a readable regular file"
  if ! safe_for_ssh "$MANAGED"; then
    # An unsafe file is never evaluated; only a byte-identical one is replaced with the repository copy.
    cmp -s "$SOURCE" "$MANAGED" ||
      refuse "$MANAGED differs from the repository copy and is owned by another user or writable by others"
    replace_unsafe_managed=1
  fi
fi

expected="$(kierkegaard_settings "$SOURCE")" || refuse "OpenSSH cannot read $SOURCE"
current_config="$CONFIG"
[[ -f "$CONFIG" ]] || current_config=/dev/null
if [[ "$replace_unsafe_managed" == 0 ]]; then
  baseline="$(resolve "$current_config" "$PROBE_HOST")" ||
    refuse "OpenSSH cannot resolve an unrelated host under $CONFIG; fix it before installing"
fi

if [[ ! -e "$SSH_DIR" ]]; then
  mkdir -m 700 "$SSH_DIR"
fi

# 2. Stage the managed file beside its destination, keep a differing copy, then rename it into place.
if [[ "$replace_unsafe_managed" == 1 ]] || ! cmp -s "$SOURCE" "$MANAGED"; then
  pending=1
  if [[ "$replace_unsafe_managed" == 1 ]]; then
    : # identical content: nothing to keep
  elif [[ -f "$MANAGED" ]]; then
    backup="$(mktemp "$SSH_DIR/dotfiles.conf.bak.XXXXXX")"
    unfinished+=("$backup")
    cp -p "$MANAGED" "$backup"
    unfinished=()
    managed_backup="$backup"
  else
    managed_created=1
  fi
  staged="$(mktemp "$SSH_DIR/dotfiles.conf.new.XXXXXX")"
  unfinished+=("$staged")
  cp "$SOURCE" "$staged"
  chmod 600 "$staged"
  managed_digest="$(digest "$staged")"
  mv -f "$staged" "$MANAGED"
  unfinished=()
fi
if [[ "$replace_unsafe_managed" == 1 ]]; then
  # The identical content now sits in an SSH-safe file, so the baseline can be read without trusting the old one.
  baseline="$(resolve "$current_config" "$PROBE_HOST")" ||
    exit 1
fi

# 3. Add the include at the top of the config only when OpenSSH does not already apply the entries.
if [[ "$(kierkegaard_settings "$current_config" || true)" != "$expected" ]]; then
  pending=1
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
  config_digest="$(digest "$staged")"
  mv -f "$staged" "$CONFIG"
  unfinished=()
fi

# 4. Verify the finished files, backups included; a failure leaves the change pending, so it rolls back.
if [[ "$pending" == 1 ]]; then
  final_config="$CONFIG"
  [[ -f "$CONFIG" ]] || final_config=/dev/null
  actual="$(kierkegaard_settings "$final_config")" ||
    refuse "OpenSSH cannot resolve kierkegaard under $CONFIG"
  [[ "$actual" == "$expected" ]] ||
    refuse "$CONFIG keeps the kierkegaard entry from applying; add '$INCLUDE_LINE' to its top by hand"
  after="$(resolve "$final_config" "$PROBE_HOST")" ||
    refuse "OpenSSH cannot resolve an unrelated host after the change"
  [[ "$after" == "$baseline" ]] || refuse "the change would alter settings for other hosts"
  pending=0
  [[ -z "$managed_backup" ]] || say "Kept the previous dotfiles.conf at $managed_backup"
  [[ -z "$config_backup" ]] || say "Added the dotfiles include to $CONFIG (backup at $config_backup)"
  [[ "$config_created" == 0 ]] || say "Created $CONFIG with the dotfiles include"
fi

echo "  ✔ SSH host entries installed"
