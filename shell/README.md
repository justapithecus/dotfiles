# Shell

Zsh configuration with ZDOTDIR-based layout and Starship prompt.

## Contents

- `install.sh`: Installs zsh config files to `~/.config/zsh`.
- `starship.toml`: Starship prompt configuration.
- `ssh/`: Managed SSH host entries. `ssh/install.sh` (run by the root installer) owns one file,
  `~/.ssh/dotfiles.conf`, and replaces it when it differs from `ssh/dotfiles.conf` or OpenSSH would refuse it,
  keeping the copy it read as `dotfiles.conf.bak.*` when that differs. It requires `~/.ssh` to be a real
  directory (not a link), owned by you, not writable by group or others, and on macOS without an ACL, and
  `~/.ssh/dotfiles.conf`, if present, to be a readable regular file (not a link). It creates `~/.ssh/config`
  with `Include ~/.ssh/dotfiles.conf` only when no config exists, and never edits an existing one. When
  `ssh -G` shows that the entries do not apply, it prints that line to add above the config's first `Host` or
  `Match` line; when the config is a link or a file OpenSSH would refuse, it says that it did not evaluate it.
  The `kierkegaard` entry needs Tailscale with MagicDNS and Tailscale SSH on that host.
- `tmux/`: tmux config, installed to `~/.config/tmux/tmux.conf` (local overrides go in `tmux.local.conf`).
  On Linux with a reachable user systemd manager, `tmux/install.sh` also installs `tmux-session` and enables
  `tmux-session.service`, which saves tmux sessions and their agent conversations and restores them after a
  reboot.
- `zsh/`: Zsh configuration modules.

## Install

```sh
./shell/install.sh
```

This sets up:
- `ZDOTDIR` pointing to `~/.config/zsh` (via `~/.zshenv`).
- Modular zsh config sourced from `.zshrc`.
- Starship prompt config at `~/.config/starship.toml`.

## Zsh modules

| File              | Purpose                              |
|-------------------|--------------------------------------|
| `.zshrc`          | Main entrypoint, sources all modules |
| `env.zsh`         | Environment variables and PATH       |
| `aliases.zsh`     | Shell aliases                        |
| `completions.zsh` | Completion system setup              |
| `compdefs.zsh`    | Command-specific completion defs     |
| `keybindings.zsh` | Key bindings (emacs mode, etc.)      |
| `word-jump.zsh`   | Word navigation tweaks               |

## tmux-session (Linux)

Keeps tmux sessions, and the Claude Code and Codex conversations in them, across reboots, so a machine reached
over SSH can be updated and restarted without losing them. `shell/tmux/install.sh` copies `tmux-session` to
`~/.local/bin/` and enables `tmux-session.service`; with lingering (`loginctl enable-linger $USER`) the unit
starts at boot without a login.

At startup the unit restores the last snapshot (if any) and otherwise opens an empty `main` session, so a tmux
server is always up for `tmux attach`. At shutdown it runs `tmux-session save` before its processes are
stopped, so `sudo zypper dup && sudo reboot` brings everything back.

| Saved | Restored as |
| --- | --- |
| Session name, window order, name, working directory, active window | Same, detached |
| Claude Code window | `claude … --resume <id> --name <window name>` in the directory the session was in |
| Codex window | `codex resume <id>` of the rollout file it was writing |
| Viewer or editor on the replay allowlist (`nvim`, `less`, `htop`, …; extend with `TMUX_SESSION_REPLAY`) | Same command line |
| Anything else, including `sudo` | Plain shell that prints the command it was running — never replayed unattended |
| Split window | Its active pane only |

Restored commands start one every 20 seconds (`--stagger`), most recently active conversation first; Ctrl-C
during a window's countdown skips it. A conversation already running elsewhere is not resumed twice. Each
restore archives its snapshot under `~/.local/state/tmux-session/restored-*`, so a power cut (no shutdown
save) leaves nothing to restore at the next boot.

`tmux.conf` keeps tmux out of the way so that a terminal tab attached to a session (locally or over SSH) behaves
like the terminal itself: no status bar, no mouse capture or alternate screen (the terminal's own selection,
scrolling, and scrollback work), tab titles follow the session name, and copies (OSC 52), notifications, and
modified keys such as Shift+Enter pass through. The prefix is F12, leaving Ctrl-b to Claude Code; closing the
tab detaches. Ghostty tabs per session: see `terminal/ghostty/README.md`.

Closing a tab leaves its session running, so a session nobody returns to would hold its agent and memory
indefinitely. `tmux-session-autopark.timer` checks every 15 minutes and **parks** a session that has no client
attached, has printed nothing for 2 hours, and whose processes used under 1 CPU-second per minute since the
previous check (an agent's silent background job still counts as busy). Parking records the session in
`~/.local/state/tmux-session/parked.json`, as a shutdown save would, and closes it; `tmux-session unpark NAME`
(or `ghostty-tabs NAME`) reopens it with its conversation resumed. A session with nothing to resume, only idle
shells, is closed without being recorded. Parked sessions stay parked across reboots.

```sh
tmux-session save [SNAPSHOT]
tmux-session restore [SNAPSHOT] [--stagger SECONDS]
tmux-session park [SESSION...]          # default: the current session
tmux-session unpark [SESSION...] [--stagger SECONDS]   # default: all parked sessions
tmux-session parked
tmux-session attach SESSION              # unpark if needed, fill the tab's scrollback, attach
tmux-session autopark [--idle HOURS]    # what the timer runs; HOURS defaults to 2
```

## Prompt

Uses [Starship](https://starship.rs/) with a minimal format:
```
user@host ~/path branch status ❯
```
