# EMTB Dev Environment

> Last updated: November 2026

## Stack overview

```
Rex  →  zsh + Starship
```

| Layer      | Tool                     | Notes                                      |
| ---------- | ------------------------ | ------------------------------------------ |
| Terminal   | **Rex**                  | Terminal, tabs, panes and agent sessions in one app. Replaced Ghostty + herdr |
| Shell      | **zsh** (no OMZ)         | Plugins loaded directly via Homebrew       |
| Prompt     | **Starship**             | Embark palette, Nerd Font icons            |
| Font       | **Monaspace Neon NF**    | Texture healing + `ss01`–`ss08`, Nerd Font built-in |

---

## Theme

Each tool sets its own theme, and they don't all match right now:

| Tool          | Theme                                                                       |
| ------------- | --------------------------------------------------------------------------- |
| Rex           | Set in the Rex app                                                          |
| Claude Code   | `"theme": "custom:rex"`, follows Rex                                        |
| Starship      | Embark: `palette = "embark"` + ANSI names (`fg:purple`), hex only in `[palettes.embark]` |
| CC statusline | Embark, its own truecolor palette in `~/.claude/aurora-palette.json`        |
| bat, delta    | Catppuccin Mocha (`BAT_THEME` in `zshrc`, `syntax-theme` in `gitconfig`)  |
| VS Code       | Catppuccin Macchiato (`workbench.colorTheme`)                               |

---

## Terminal: Rex

Config: `~/.config/rex/init.lua` (copy in `rex/init.lua`). Reload with `rex config reload`.

It loads two Lua files from other repos:
- `~/Developer/orchestrator/rex/agents.lua`: cmd+shift+j jumps to the next agent waiting for you, cmd+shift+o goes back to the orchestrator
- `~/Developer/prism/rex/tracks.lua`: cmd+shift+h floats the tracks pane, cmd+shift+k jumps to the track that needs you most

The Ghostty and herdr configs that used to live here are in git history (last at `54aa5ac`).

---

## Shell: zsh

Config: `~/.zshrc`

No Oh My Zsh. Plugins sourced directly from Homebrew:

| Plugin                   | Source                                               | Purpose                              |
| ------------------------ | ---------------------------------------------------- | ------------------------------------ |
| zsh-autosuggestions      | `/opt/homebrew/share/zsh-autosuggestions/`           | Fish-style inline suggestions        |
| zsh-syntax-highlighting  | `/opt/homebrew/share/zsh-syntax-highlighting/`       | Real-time command colouring          |
| zsh-you-should-use       | `/opt/homebrew/share/zsh-you-should-use/`            | Reminds you to use existing aliases  |

Git aliases (160+) live in `~/.config/zsh/git-aliases.zsh` — ported from the OMZ git plugin, no OMZ dependency.

Secrets (e.g. `NPM_TOKEN`) stored in `~/.secrets` (chmod 600, gitignored), sourced at shell start.

---

## Prompt: Starship

Config: `~/.config/starship.toml`

Segments shown: OS icon → directory → git branch/status → Node/Bun/Python/Rust/Docker → command duration

---

## CLI tools

### Navigation & search

| Tool      | Replaces  | Usage                                                      |
| --------- | --------- | ---------------------------------------------------------- |
| **zoxide**  | `cd`        | `z <query>` — jump to frecent dir; `zi` — interactive picker |
| **fzf**     | —           | `Ctrl+T` file picker, `Alt+C` fuzzy cd. Used by zoxide `zi` |
| **fd**      | `find`      | Backing fzf's file search (`FZF_DEFAULT_COMMAND`)           |
| **ripgrep** | `grep`      | Fast recursive search                                       |

### File viewing

| Tool   | Replaces | Usage                                                       |
| ------ | -------- | ----------------------------------------------------------- |
| **bat**  | `cat`    | Syntax-highlighted output. Also renders `man` pages         |
| **eza**  | `ls`     | Icons, git status, relative timestamps                      |

`ls` aliases:
```
ls   — icons + dirs first
la   — same + hidden files
ll   — long format + git status + relative timestamps
lt   — tree, 2 levels
ltt  — tree, 3 levels
```

### Git

| Tool      | Purpose                                                       |
| --------- | ------------------------------------------------------------- |
| **delta**   | Git diff pager: syntax highlighted, line numbers, Catppuccin Mocha |
| **lazygit** | TUI git client                                                |
| **gh**      | GitHub CLI                                                    |

delta config in `~/.gitconfig` — hooks in automatically via `core.pager`.

### History

| Tool      | Binding    | Purpose                                                   |
| --------- | ---------- | --------------------------------------------------------- |
| **atuin**   | `Ctrl+R`   | SQLite history across all sessions — timestamps, exit codes, cwd context |

---

## Version management

- **nvm** — Node.js (installed, lazy-loaded)
- **bun** — JS runtime + package manager (`~/.bun/bin` on PATH)

---

## Other tools

- **Colima** — Docker Desktop replacement. `DOCKER_HOST` set in `.zshrc`
- **JetBrains Toolbox** — IDE launcher scripts on PATH
- **Aikido Security** — endpoint protection, injects CA certs into `.zshrc` (do not remove)
- **hatch** — Python project manager (`~/.local/bin`)
- **sonarqube-cli** — static analysis (`~/.local/share/sonarqube-cli/bin`)

---

## Claude Code

Config: `~/.claude/settings.json`

- Model `opus`, effort `medium`; permissions default to `auto` mode; output style `Proactive`; theme `custom:rex`
- Statusline: custom script showing user@host, cwd, git branch/dirty count/ahead-behind, model, context-remaining bar, session cost/duration/lines changed, and 5h/7d rate-limit bars. Colors come from `~/.claude/aurora-palette.json` (gradient `stops` + named colors). It also writes the rate limits to `~/.local/state/tracks/usage.json` (at most once a minute) for Prism's status bar
- Hooks:
  - `SessionStart` → `rex __internal session-start --agent claude`, which tells Rex about the session
  - Most other events (`PreToolUse`, `PostToolUse`, `Stop`, `Notification`, subagents, …) → `~/.local/bin/tracks hook`, which keeps Prism's track cards current; `PermissionRequest` and `Elicitation` also go to `tracks` so they can be answered from Prism
- Plugins beyond the defaults: the WhiteAway work plugins (`whiteaway`, `core`, `hatch`, `ops`, `workflows`, `architecture`, from the `whiteaway` git marketplace) and `datadog`. Local plugin dirs from `~/Developer/claude-plugins` (`readable`, `gh-account`) are loaded through `CLAUDE_CODE_PLUGIN_DIRS`
- Global instructions live in `~/.claude/CLAUDE.md` (`AGENTS.md` symlinks to it)

`claude/settings.json` in this repo hardcodes `/Users/emtb/...` for the statusline command. Update the username if restoring onto a different account. The `autoMode` block (work-specific allow/deny rules and environment description) is left out of the copy here because this repo is public.

---

## Disk cleanup job

`scripts/dev-cleanup.sh`, run every hour by a launchd agent
(`launchd/com.emtb.dev-cleanup.plist`). Written because the disk kept filling up
with agent worktrees and Docker build cache.

What it removes:
- **Docker (Colima):** containers stopped for 24h+, images and build cache older
  than 3 days, build cache above 15 GB, unused networks, and dangling anonymous
  volumes 7+ days old; then `fstrim` in the VM. Named volumes are **never** touched
- **Git worktrees** under `~/Developer` (repo search depth 4), only when
  all of these hold:
  - the branch's PR is merged, or was closed 7+ days ago and the worktree has been idle for 24h (uses the work `gh` account for `wag/`, personal elsewhere)
  - no uncommitted or untracked changes
  - HEAD is on a remote branch
  - ignored files are only regenerable build output (`node_modules`, `dist`, `.yarn/cache`, …)
  - no process has its cwd inside it
  - it isn't referenced in `~/.claude/settings.json` (e.g. a plugin marketplace)
- **Dependencies in kept worktrees:** `node_modules` and Rust `target` dirs, once
  the worktree has been idle for 3+ days. Nothing tracked by git is touched

Branches are never deleted, so committed work always survives.

| | |
| --- | --- |
| Script | `~/.local/bin/dev-cleanup.sh` |
| Log | `~/Library/Logs/dev-cleanup.log` (each kept worktree is logged with the reason) |
| Preview | `DRY_RUN=1 ~/.local/bin/dev-cleanup.sh` |
| Run now | `launchctl kickstart gui/$(id -u)/com.emtb.dev-cleanup` |
| Disable | `launchctl bootout gui/$(id -u)/com.emtb.dev-cleanup` |

Test: `zsh tests/dev-cleanup.test.zsh` builds fixture repos in a temp dir with
stubbed `gh`, `docker` and `colima`, runs the script dry and for real, and checks
what was removed.

---

## Config files in this repo

| File                              | Description                        |
| --------------------------------- | ---------------------------------- |
| `zshrc`                           | Main shell config                  |
| `zprofile`                        | Login shell (brew shellenv only)   |
| `config/zsh/git-aliases.zsh`      | Git aliases (160+), no OMZ needed  |
| `config/starship.toml`            | Starship prompt config             |
| `rex/init.lua`                    | Rex config                         |
| `gitconfig`                       | Git config (delta, user, etc.)     |
| `claude/settings.json`            | Claude Code settings (statusline, hooks, permissions) |
| `claude/statusline-command.sh`    | Claude Code statusline script      |
| `claude/aurora-palette.json`      | Statusline palette (Embark)        |
| `settings.json`                   | VS Code user settings              |
| `scripts/dev-cleanup.sh`          | Hourly disk cleanup (worktrees, idle deps, Docker) |
| `tests/dev-cleanup.test.zsh`      | Fixture test for the cleanup script |
| `launchd/com.emtb.dev-cleanup.plist` | launchd agent that runs it every hour |

---

## Installation (fresh machine)

```sh
# 1. Install Homebrew
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

# 2. Install tools
brew install starship zsh-autosuggestions zsh-syntax-highlighting zsh-you-should-use \
             zoxide fzf atuin eza bat git-delta fd ripgrep lazygit gh

brew install --cask font-monaspace   # official Monaspace, includes the NF variants
# Install Rex, then copy rex/init.lua to ~/.config/rex/init.lua

# 3. Copy config files from this repo (see table above)

# 4. Set up ~/.secrets with NPM_TOKEN (and any other secrets)
echo 'export NPM_TOKEN="..."' > ~/.secrets && chmod 600 ~/.secrets

# 5. Build bat theme cache
bat cache --build

# 6. Copy Claude Code config (fix the /Users/emtb path inside settings.json first)
cp claude/settings.json ~/.claude/settings.json
cp claude/statusline-command.sh ~/.claude/statusline-command.sh
cp claude/aurora-palette.json ~/.claude/aurora-palette.json

# 7. Install the hourly disk cleanup job
mkdir -p ~/.local/bin && cp scripts/dev-cleanup.sh ~/.local/bin/ && chmod +x ~/.local/bin/dev-cleanup.sh
cp launchd/com.emtb.dev-cleanup.plist ~/Library/LaunchAgents/
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.emtb.dev-cleanup.plist

# 8. Restart terminal
```
