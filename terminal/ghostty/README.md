# Ghostty

`install.sh` copies `config.ghostty` to `$XDG_CONFIG_HOME/ghostty/` and, on macOS, `ghostty-tabs` to
`~/.local/bin/`.

## ghostty-tabs (macOS)

Work on a remote machine over SSH as if it were local Ghostty: one native Ghostty tab per tmux session on the
remote host. tmux on the host only keeps the sessions alive across disconnects and reboots
(`shell/tmux/`, `tmux-session`); its `tmux.conf` stays out of the way, so Ghostty keeps its own keys, scrollback,
selection, clipboard, and tab titles.

### Configuration

The host is never stored in this repository. Set it in an untracked file, such as `$ZDOTDIR/.zshrc_custom`:

```sh
export GHOSTTY_TABS_HOST=user@host   # anything `ssh` accepts: a Host alias from ~/.ssh/config, user@host, …
```

`ghostty-tabs` exits with a message when it is unset.

The host needs `tmux` with sessions running (`shell/tmux/install.sh` and `tmux-session` set that up), and SSH
access from the Mac (keys, or Tailscale SSH).

### Use

```sh
ghostty-tabs              # a tab for every session no client is attached to yet
ghostty-tabs SESSION      # attach to one session in the current tab, unparking it if needed
ghostty-tabs --list       # sessions on the host, marking attached and parked ones
```

Closing a tab only detaches; the session keeps running. Run `ghostty-tabs` again after a disconnect or a reboot
to reopen what's missing; sessions that already have a tab are skipped. On a Linux host with `tmux-session`, a
session left without a tab and idle for 2 hours is parked (see `shell/README.md`): `ghostty-tabs SESSION`
reopens it, with its conversation resumed. Plain `ghostty-tabs` opens live sessions only.

Attaching goes through `tmux-session attach` on the host when it is installed: it clears the tab and fills its
scrollback with the session's history (up to tmux's `history-limit`) before tmux takes over, so scrolling up in
the tab shows everything the session printed, not just what arrived since the attach.

On first use, macOS asks once to allow the terminal to control Ghostty. `config.ghostty` sets
`term = xterm-256color`, which every host knows; a host reached with `TERM=xterm-ghostty` instead needs Ghostty's
terminfo installed there, or tmux refuses to attach.

### Limits

- Needs Ghostty 1.3.0 or newer (AppleScript); check with `osascript -e 'tell application "Ghostty" to get version'`.
- Clipboard images can't be pasted into a remote program, which reads the remote clipboard.
- Session names other than letters, digits, `_`, and `-` (not leading) are skipped; tmux itself can't target a
  name containing `.`.
