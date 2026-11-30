# Shell

Zsh configuration with ZDOTDIR-based layout and Starship prompt.

## Contents

- `install.sh`: Installs zsh config files to `~/.config/zsh`.
- `starship.toml`: Starship prompt configuration.
- `ssh/`: Managed SSH host entries. `ssh/install.sh` (run by the root installer) copies `ssh/dotfiles.conf` to
  `~/.ssh/dotfiles.conf`. When `ssh -G` shows that the entries do not yet apply, it puts
  `Include ~/.ssh/dotfiles.conf` at the top of `~/.ssh/config`, after a backup, and keeps the change only if
  `ssh -G` then applies the entries and resolves an unrelated host as before. A failed check or an interruption
  rolls the change back, except a file that someone edited meanwhile, which stays with its backup. Before it
  reads or changes anything, it requires:
  - `~/.ssh`, when present: a directory, not a link, that you can read, write, and search, owned by you and not
    writable by group or others.
  - `~/.ssh/config`, when present: a readable regular file, not a link, owned by you and not writable by group
    or others.
  - `~/.ssh/dotfiles.conf`, when present: a readable regular file, not a link. One that group or others can
    write is replaced only when it matches the repository copy byte for byte.

  The `kierkegaard` entry needs Tailscale with MagicDNS and Tailscale SSH on that host.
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

```sh
tmux-session save [SNAPSHOT]
tmux-session restore [SNAPSHOT] [--stagger SECONDS]
```

## Prompt

Uses [Starship](https://starship.rs/) with a minimal format:
```
user@host ~/path branch status ❯
```
