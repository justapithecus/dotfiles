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

# Files that exist only until the step that needs them completes.
staged=""
pending_backup=""
trap 'rm -f ${staged:+"$staged"} ${pending_backup:+"$pending_backup"}' EXIT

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

# A directory whose entries only its owner can change: owned by the user, not group- or world-writable, and on
# macOS without an ACL, since an ACL can let another account replace entries whatever the mode says.
owner_only_dir() {
  local owner mode
  owner="$(stat -c %u "$1" 2>/dev/null || stat -f %u "$1")"
  mode="$(stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1")"
  [[ "$owner" == "$(id -u)" ]] && (( (8#$mode & 8#022) == 0 )) || return 1
  if [[ "$(uname -s)" == Darwin ]]; then
    local listing
    # macOS's own ls lists ACL entries after the first line; a failed listing proves nothing, so it refuses.
    listing="$(/bin/ls -led "$1")" || return 1
    [[ "$(printf '%s\n' "$listing" | wc -l | tr -d ' ')" == 1 ]]
  fi
}

# Prints the settings that show whether the kierkegaard entry applies; fails when OpenSSH cannot resolve the host.
kierkegaard_settings() {
  local out
  out="$(ssh -F "$1" -G kierkegaard 2>/dev/null)" || return 1
  printf '%s\n' "$out" | grep -E '^(user|serveraliveinterval|serveralivecountmax) ' | sort
}

# Writes standard input to a staged file beside $1, whose path the global $staged holds.
stage() {
  staged="$(mktemp "$(dirname "$1")/.$(basename "$1").new.XXXXXX")"
  cat > "$staged"
  chmod 600 "$staged"
}

echo "  → Installing SSH host entries"
command -v ssh >/dev/null 2>&1 || refuse "ssh is not installed"

if [[ -L "$SSH_DIR" || ( -e "$SSH_DIR" && ! -d "$SSH_DIR" ) ]]; then
  refuse "$SSH_DIR must be a directory, not a link or a file"
fi
[[ -e "$SSH_DIR" ]] || mkdir -m 700 "$SSH_DIR"
# Checked after creation too: on macOS a new directory can inherit an ACL from $HOME.
if ! owner_only_dir "$SSH_DIR"; then
  refuse "$SSH_DIR must be owned by you, not writable by group or others, and on macOS without an ACL"
fi
if [[ -L "$MANAGED" || ( -e "$MANAGED" && ! ( -f "$MANAGED" && -r "$MANAGED" ) ) ]]; then
  refuse "$MANAGED must be a readable regular file, not a link"
fi

# The managed file: replaced when it differs or when OpenSSH would refuse to include it. The copy that was read is
# kept as a backup when it differs; the backup counts only once the replacement is in place.
if ! cmp -s "$SOURCE" "$MANAGED" || ! safe_for_ssh "$MANAGED"; then
  stage "$MANAGED" < "$SOURCE"
  if [[ -f "$MANAGED" ]] && ! cmp -s "$staged" "$MANAGED"; then
    pending_backup="$(mktemp "$MANAGED.bak.XXXXXX")"
    cp -p "$MANAGED" "$pending_backup"
  fi
  mv -f "$staged" "$MANAGED"
  staged=""
  # The replacement is in place, so the backup is now the only copy of the previous file: release it first.
  kept="$pending_backup"
  pending_backup=""
  [[ -z "$kept" ]] || echo "  → Kept the previous dotfiles.conf at $kept"
fi

# The config: created only when absent. `link` names its destination exactly and fails if anything holds that
# name, so another writer's new config, directory, or link wins.
if [[ ! -e "$CONFIG" && ! -L "$CONFIG" ]]; then
  stage "$CONFIG" < <(printf '%s\n' "$INCLUDE_LINE")
  if link "$staged" "$CONFIG" 2>/dev/null; then
    rm -f "$staged"
    staged=""
    echo "  → Created $CONFIG with the dotfiles include"
    echo "  ✔ SSH host entries installed"
    exit 0
  fi
  rm -f "$staged"
  staged=""
  if [[ ! -e "$CONFIG" && ! -L "$CONFIG" ]]; then
    refuse "could not create $CONFIG; add this line to a new $CONFIG by hand: $INCLUDE_LINE"
  fi
fi

if [[ -L "$CONFIG" || ! -f "$CONFIG" ]] || ! safe_for_ssh "$CONFIG"; then
  echo "  ! Did not evaluate $CONFIG: it is a link, not a regular file, or a file OpenSSH would refuse."
  echo "    Check it, and if it lacks the include, add this line above its first Host or Match line:"
  echo "      $INCLUDE_LINE"
elif ! expected="$(kierkegaard_settings "$SOURCE")" || ! actual="$(kierkegaard_settings "$CONFIG")"; then
  echo "  ! OpenSSH could not resolve kierkegaard, so the installer could not check $CONFIG."
  echo "    If it lacks the include, add this line above its first Host or Match line:"
  echo "      $INCLUDE_LINE"
elif [[ "$actual" != "$expected" ]]; then
  echo "  ! The entries in $MANAGED do not apply yet. Add this line above the first Host or Match line of $CONFIG:"
  echo "      $INCLUDE_LINE"
fi

echo "  ✔ SSH host entries installed"
