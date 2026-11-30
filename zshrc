# ── PATH ────────────────────────────────────────────────────────────────────
export PATH="$HOME/.local/bin:$PATH"
export PATH="$HOME/.local/share/sonarqube-cli/bin:$PATH"
export PATH="$HOME/.cargo/bin:$PATH"
export PATH="$PATH:$HOME/Library/Application Support/JetBrains/Toolbox/scripts"

# ── TOOLS ───────────────────────────────────────────────────────────────────
export BUN_INSTALL="$HOME/.bun"
export PATH="$BUN_INSTALL/bin:$PATH"

# Colima (Docker Desktop replacement)
export DOCKER_HOST="unix://$HOME/.colima/default/docker.sock"
export TESTCONTAINERS_DOCKER_SOCKET_OVERRIDE="/var/run/docker.sock"

# ── SECRETS ─────────────────────────────────────────────────────────────────
# Secrets are stored in ~/.secrets (not committed to version control)
[[ -f "$HOME/.secrets" ]] && source "$HOME/.secrets"

# ── HISTORY ─────────────────────────────────────────────────────────────────
HISTSIZE=10000
SAVEHIST=10000
HISTFILE="$HOME/.zsh_history"
setopt HIST_IGNORE_DUPS
setopt HIST_IGNORE_SPACE
setopt SHARE_HISTORY
setopt APPEND_HISTORY

# ── COMPLETION ──────────────────────────────────────────────────────────────
autoload -Uz compinit
compinit -i
zstyle ':completion:*' menu select
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' # case-insensitive

# ── PLUGINS (via Homebrew) ───────────────────────────────────────────────────
# zsh-autosuggestions
source /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh

# zsh-syntax-highlighting (must be last plugin sourced)
source /opt/homebrew/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh

# zsh-you-should-use
source /opt/homebrew/share/zsh-you-should-use/you-should-use.plugin.zsh

# ── KEYBINDINGS ─────────────────────────────────────────────────────────────
bindkey '^[^[[D' backward-word   # alt+left  — word jump
bindkey '^[^[[C' forward-word    # alt+right — word jump
# up/down: walk history matching what's typed so far ("hatch " + ↑ → hatch commands only)
autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
zle -N up-line-or-beginning-search
zle -N down-line-or-beginning-search
bindkey '^[[A' up-line-or-beginning-search   # normal mode
bindkey '^[OA' up-line-or-beginning-search   # application mode
bindkey '^[[B' down-line-or-beginning-search
bindkey '^[OB' down-line-or-beginning-search

# ── BUN COMPLETIONS ─────────────────────────────────────────────────────────
[ -s "$HOME/.bun/_bun" ] && source "$HOME/.bun/_bun"

# ── ZOXIDE (smart cd) ───────────────────────────────────────────────────────
# z <query> to jump to frecent dirs; zi for interactive picker (uses fzf)
eval "$(zoxide init zsh)"

# ── FZF ─────────────────────────────────────────────────────────────────────
# Ctrl+T: fuzzy file picker  Ctrl+R: fuzzy history  Alt+C: fuzzy cd
source <(fzf --zsh)
export FZF_DEFAULT_OPTS="
  --color=bg+:#313244,bg:#1e1e2e,spinner:#f5e0dc,hl:#f38ba8
  --color=fg:#cdd6f4,header:#f38ba8,info:#cba6f7,pointer:#f5e0dc
  --color=marker:#b4befe,fg+:#cdd6f4,prompt:#cba6f7,hl+:#f38ba8
  --color=selected-bg:#45475a
  --height 40% --border rounded --layout reverse
"
# Use fd for fzf file finding (respects .gitignore, faster)
export FZF_DEFAULT_COMMAND='fd --type f --hidden --follow --exclude .git'
export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
export FZF_ALT_C_COMMAND='fd --type d --hidden --follow --exclude .git'

# ── ATUIN (shell history) ────────────────────────────────────────────────────
# Ctrl+R: fuzzy search across all sessions with context (replaces default history search)
eval "$(atuin init zsh --disable-up-arrow)"

# ── BAT (better cat) ────────────────────────────────────────────────────────
export BAT_THEME="Catppuccin Mocha"
# Use bat for man pages
export MANPAGER="sh -c 'col -bx | bat -l man -p'"
export MANROFFOPT="-c"

# ── EZA + LS ALIASES ────────────────────────────────────────────────────────
alias ls='eza --icons --group-directories-first'
alias la='eza --icons --group-directories-first -a'
alias ll='eza --icons --group-directories-first -la --git --time-style=relative'
alias lt='eza --icons --tree --level=2 --group-directories-first'
alias ltt='eza --icons --tree --level=3 --group-directories-first'

# ── PROMPT: STARSHIP ────────────────────────────────────────────────────────
eval "$(starship init zsh)"

# ── GIT ALIASES ─────────────────────────────────────────────────────────────
source "$HOME/.config/zsh/git-aliases.zsh"

# ── AIKIDO ENDPOINT PROTECTION ──────────────────────────────────────────────
# (Managed by Aikido Security — do not edit manually)
# aikido-endpoint-cert-config-start
# Allow Node.js tooling to trust the SafeChain MITM CA while preserving public roots.
export NODE_EXTRA_CA_CERTS="/Library/Application Support/AikidoSecurity/EndpointProtection/run/endpoint-protection-node-combined-ca.pem"
case "${NODE_OPTIONS:-}" in
  *--use-openssl-ca*) unset NODE_USE_SYSTEM_CA ;;
  *) export NODE_USE_SYSTEM_CA=1 ;;
esac
# aikido-endpoint-cert-config-end
# aikido-endpoint-pip-cert-config-start
# Allow Python package managers to trust the SafeChain MITM CA while preserving user-provided roots.
export PIP_CERT="/Library/Application Support/AikidoSecurity/EndpointProtection/run/endpoint-protection-pip-combined-ca.pem"
export REQUESTS_CA_BUNDLE="/Library/Application Support/AikidoSecurity/EndpointProtection/run/endpoint-protection-pip-combined-ca.pem"
export POETRY_CERTIFICATES_PYPI_CERT="/Library/Application Support/AikidoSecurity/EndpointProtection/run/endpoint-protection-pip-combined-ca.pem"
export UV_SYSTEM_CERTS=true
# aikido-endpoint-pip-cert-config-end
# aikido-endpoint-ruby-cert-config-start
# Allow Ruby Bundler to trust the SafeChain MITM CA while preserving public roots.
export BUNDLE_SSL_CA_CERT="/Library/Application Support/AikidoSecurity/EndpointProtection/run/endpoint-protection-ruby-combined-ca.pem"
# aikido-endpoint-ruby-cert-config-end
# aikido-endpoint-curl-cert-config-v2-start
# Allow curl and other OpenSSL-linked tools to trust the SafeChain MITM CA while preserving the system roots.
export SSL_CERT_FILE="/Library/Application Support/AikidoSecurity/EndpointProtection/run/endpoint-protection-openssl-combined-ca.pem"
export CURL_CA_BUNDLE="/Library/Application Support/AikidoSecurity/EndpointProtection/run/endpoint-protection-openssl-combined-ca.pem"
# aikido-endpoint-curl-cert-config-v2-end
# Source AWS shell functions
source /Users/emtb/.aws/wag-aws-shell-functions.sh

# opencode

# bun completions
[ -s "/Users/emtb/.bun/_bun" ] && source "/Users/emtb/.bun/_bun"
