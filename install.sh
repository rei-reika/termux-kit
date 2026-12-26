#!/usr/bin/env sh
# =============================================================================
# termux-kit Installer
# Installs:
#   1) Epic 24-bit TrueColor Cyber-HUD Welcome Animation (welcome + Termux MOTD)
#   2) Personalized Zsh Frecency & Next-Word Suggestion Engine (zsh-smart-suggest)
#   3) UTF-8 locale guard + optional zsh-syntax-highlighting
#
# One-line install:
#   curl -fsSL https://raw.githubusercontent.com/rei-reika/termux-kit/main/install.sh | sh
# =============================================================================

set -eu

REPO_URL="https://github.com/rei-reika/termux-kit.git"
KIT_DIR="${TERMUX_KIT_HOME:-$HOME/.local/share/termux-kit}"

INSTALL_WELCOME=1
INSTALL_SUGGEST=1
DO_CHSH=1
AUTO_YES=0
INIT_THEME=""

while [ $# -gt 0 ]; do
    case "$1" in
        --welcome-only) INSTALL_SUGGEST=0 ;;
        --suggest-only) INSTALL_WELCOME=0 ;;
        --no-chsh)      DO_CHSH=0 ;;
        -y|--yes)       AUTO_YES=1 ;;
        --theme)
            shift
            INIT_THEME="${1:-}"
            ;;
        -h|--help)
            cat <<EOF
termux-kit installer

Options:
  --welcome-only     Install only the Cyber-HUD welcome animation
  --suggest-only     Install only personalized Zsh smart suggestions
  --theme <name>     Set initial theme (cyber|matrix|aurora|ember|synth|random)
  --no-chsh          Do not switch default shell to Zsh
  -y, --yes          Non-interactive install
  -h, --help         Show this help
EOF
            exit 0
            ;;
        *)
            printf 'Unknown option: %s\n' "$1" >&2
            exit 1
            ;;
    esac
    shift
done

# --- Helpers ---
c_cyan='\033[1;36m'
c_green='\033[1;32m'
c_yellow='\033[1;33m'
c_reset='\033[0m'

info()  { printf "${c_cyan}▸${c_reset} %s\n" "$*"; }
ok()    { printf "${c_green}✓${c_reset} %s\n" "$*"; }
warn()  { printf "${c_yellow}!${c_reset} %s\n" "$*"; }

is_termux() {
    [ -n "${PREFIX:-}" ] && case "$PREFIX" in *com.termux*) return 0 ;; esac
    [ -d "/data/data/com.termux/files/usr" ] && [ "$HOME" = "/data/data/com.termux/files/home" ]
}

# Resolve bin directory
if is_termux; then
    BIN_DIR="${PREFIX:-/data/data/com.termux/files/usr}/bin"
    ENV_LABEL="Android Termux"
else
    if [ -w "/usr/local/bin" ] && [ "${TERMUX_KIT_USER_BIN:-0}" != "1" ]; then
        BIN_DIR="/usr/local/bin"
    else
        BIN_DIR="$HOME/.local/bin"
    fi
    ENV_LABEL="Linux / PRoot-Distro"
fi
mkdir -p "$BIN_DIR"

info "Installing termux-kit for ${ENV_LABEL} (HOME=${HOME})"

# --- 1. Locate or Clone Source Repository ---
SCRIPT_DIR=""
if [ -n "${0:-}" ] && [ -f "$0" ]; then
    SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
fi

if [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/src/welcome/welcome.py" ] && [ -f "$SCRIPT_DIR/src/suggest/zsh-smart-suggest.plugin.zsh" ]; then
    SRC_DIR="$SCRIPT_DIR"
    # Sync local repo copy into KIT_DIR if different
    if [ "$SRC_DIR" != "$KIT_DIR" ]; then
        mkdir -p "$KIT_DIR"
        cp -R "$SRC_DIR/bin" "$SRC_DIR/src" "$SRC_DIR/install.sh" "$SRC_DIR/uninstall.sh" "$KIT_DIR/"
    fi
else
    if ! command -v git >/dev/null 2>&1; then
        warn "git is required to download termux-kit."
        if is_termux && command -v pkg >/dev/null 2>&1; then
            info "Installing git via pkg..."
            pkg install -y git
        else
            printf 'Please install git first and re-run.\n' >&2
            exit 1
        fi
    fi
    if [ -d "$KIT_DIR/.git" ]; then
        info "Updating existing checkout in $KIT_DIR..."
        git -C "$KIT_DIR" pull --ff-only -q || true
    else
        info "Cloning termux-kit into $KIT_DIR..."
        rm -rf "$KIT_DIR"
        mkdir -p "$(dirname "$KIT_DIR")"
        git clone --depth 1 -q "$REPO_URL" "$KIT_DIR"
    fi
    SRC_DIR="$KIT_DIR"
fi

# --- 2. Check Dependencies (python3 for welcome, zsh for suggest) ---
if [ "$INSTALL_WELCOME" -eq 1 ] && ! command -v python3 >/dev/null 2>&1; then
    if is_termux && command -v pkg >/dev/null 2>&1; then
        info "Installing python via pkg..."
        pkg install -y python
    else
        warn "python3 not found — welcome animation requires python3."
    fi
fi

if [ "$INSTALL_SUGGEST" -eq 1 ] && ! command -v zsh >/dev/null 2>&1; then
    if is_termux && command -v pkg >/dev/null 2>&1; then
        info "Installing zsh via pkg..."
        pkg install -y zsh
    elif command -v apt-get >/dev/null 2>&1 && [ "$(id -u)" -eq 0 ]; then
        info "Installing zsh via apt-get..."
        DEBIAN_FRONTEND=noninteractive apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq zsh >/dev/null
    else
        warn "zsh not found — please install zsh to enable personalized suggestions."
    fi
fi

# --- Helper: Upsert Idempotent Managed Block in a Dotfile ---
upsert_block() {
    target_file="$1"
    start_marker="$2"
    end_marker="$3"
    block_content="$4"

    mkdir -p "$(dirname "$target_file")"
    if [ -f "$target_file" ]; then
        # Backup once before first modification
        if ! grep -qF "$start_marker" "$target_file" 2>/dev/null; then
            cp "$target_file" "${target_file}.bak.termux-kit"
        fi
        tmp_f="${target_file}.tmp.$$"
        awk -v s="$start_marker" -v e="$end_marker" '
            $0 == s { skip = 1; next }
            $0 == e { skip = 0; next }
            !skip { print }
        ' "$target_file" > "$tmp_f"
        mv "$tmp_f" "$target_file"
    else
        : > "$target_file"
    fi

    printf '\n%s\n%s\n%s\n' "$start_marker" "$block_content" "$end_marker" >> "$target_file"
}

# --- 3. Install Epic Welcome Animation ---
if [ "$INSTALL_WELCOME" -eq 1 ]; then
    info "Installing Cyber-HUD welcome animation..."
    mkdir -p "$HOME/.termux"
    cp "$SRC_DIR/src/welcome/welcome.py" "$HOME/.termux/welcome.py"
    chmod +x "$HOME/.termux/welcome.py"

    if is_termux; then
        cp "$SRC_DIR/src/welcome/motd.sh.tmpl" "$HOME/.termux/motd.sh"
        chmod +x "$HOME/.termux/motd.sh"
        ok "Wired native Termux MOTD hook (~/.termux/motd.sh)"
    fi

    # Install `welcome` launcher
    cat > "$BIN_DIR/welcome" <<EOF
#!/usr/bin/env sh
if [ -x "${PREFIX:-/data/data/com.termux/files/usr}/bin/python3" ] && [ -f "$HOME/.termux/welcome.py" ]; then
    exec "${PREFIX:-/data/data/com.termux/files/usr}/bin/python3" "$HOME/.termux/welcome.py" "\$@"
else
    exec python3 "$HOME/.termux/welcome.py" "\$@"
fi
EOF
    chmod +x "$BIN_DIR/welcome"

    if [ -n "$INIT_THEME" ]; then
        printf 'theme=%s\n' "$INIT_THEME" > "$HOME/.termux/welcome.conf"
        ok "Default theme set to: $INIT_THEME"
    fi
    ok "Installed welcome launcher ($BIN_DIR/welcome)"
fi

# --- 4. Install Unified CLI (`termux-kit`) ---
cp "$SRC_DIR/bin/termux-kit" "$BIN_DIR/termux-kit"
chmod +x "$BIN_DIR/termux-kit"
ok "Installed CLI manager ($BIN_DIR/termux-kit)"

# --- 5. Install Personalized Zsh Smart Suggestions ---
if [ "$INSTALL_SUGGEST" -eq 1 ]; then
    info "Installing personalized Zsh smart-suggest engine & Cyber-HUD prompt..."
    PLUG_DIR="$HOME/.zsh/plugins"
    mkdir -p "$PLUG_DIR/zsh-smart-suggest" "$PLUG_DIR/termux-kit-prompt"
    cp "$SRC_DIR/src/suggest/zsh-smart-suggest.plugin.zsh" \
       "$PLUG_DIR/zsh-smart-suggest/zsh-smart-suggest.plugin.zsh"
    cp "$SRC_DIR/src/suggest/global-commands.txt" \
       "$PLUG_DIR/zsh-smart-suggest/global-commands.txt"
    cp "$SRC_DIR/src/prompt/cyber-prompt.zsh" \
       "$PLUG_DIR/termux-kit-prompt/cyber-prompt.zsh"
    cp "$SRC_DIR/src/prompt/cyber-prompt.bash" \
       "$PLUG_DIR/termux-kit-prompt/cyber-prompt.bash"

    # Optional: install zsh-syntax-highlighting if git is available and plugin not yet present
    if [ ! -d "$PLUG_DIR/zsh-syntax-highlighting" ] && command -v git >/dev/null 2>&1; then
        if [ "${TERMUX_KIT_OFFLINE:-0}" != "1" ]; then
            info "Installing zsh-syntax-highlighting..."
            git clone --depth 1 -q https://github.com/zsh-users/zsh-syntax-highlighting.git \
                "$PLUG_DIR/zsh-syntax-highlighting" 2>/dev/null || warn "Could not clone zsh-syntax-highlighting (offline?); continuing without it."
        fi
    fi

    # Determine appropriate UTF-8 locale
    UTF8_LOCALE="C.UTF-8"
    if is_termux; then
        UTF8_LOCALE="en_US.UTF-8"
    fi

    # Extract any custom `export PATH=...` lines from ~/.bashrc and ~/.profile so tools
    # previously installed under Bash (e.g. ~/.local/bin/agy, nvm, conda, custom dirs) keep working in Zsh.
    MIGRATED_PATHS="$PLUG_DIR/termux-kit-prompt/migrated-paths.zsh"
    : > "$MIGRATED_PATHS"
    for src_rc in "$HOME/.profile" "$HOME/.bashrc"; do
        if [ -r "$src_rc" ]; then
            awk '
                /^[[:space:]]*#/ { next }
                /^[[:space:]]*(export[[:space:]]+)?PATH=/ { print }
            ' "$src_rc" >> "$MIGRATED_PATHS" 2>/dev/null || true
        fi
    done

    # Upsert UTF-8 locale guard + Linux/Termux user PATH preservation in ~/.zshenv (runs BEFORE ZLE & in subshells!)
    ZSHENV_BLOCK="if [[ \"\${LC_ALL:-\${LC_CTYPE:-\${LANG:-}}}\" != *[Uu][Tt][Ff]*8* ]]; then
    export LANG=\"${UTF8_LOCALE}\"
    export LC_CTYPE=\"${UTF8_LOCALE}\"
fi
# Preserve standard Linux/Termux user tool paths (agy, claude, pipx, uv, cargo, go, bun, nvm, etc.)
typeset -U path PATH
() {
    local _tk_d
    for _tk_d in \\
        \"\$HOME/.local/bin\" \\
        \"\$HOME/bin\" \\
        \"\$HOME/.cargo/bin\" \\
        \"\$HOME/go/bin\" \\
        \"/usr/local/go/bin\" \\
        \"\$HOME/.bun/bin\" \\
        \"\$HOME/.deno/bin\" \\
        \"\$HOME/.npm-global/bin\" \\
        \"\$HOME/.local/share/pnpm\" \\
        \"\$HOME/.pnpm\" \\
        \"\$HOME/.volta/bin\" \\
        \"\$HOME/.pyenv/shims\" \\
        \"\$HOME/.pyenv/bin\" \\
        \"\$HOME/.asdf/shims\" \\
        \"\$HOME/.mise/shims\" \\
        \"\$HOME/.nvm/versions/node\"/*/bin(N[-1]) \\
        \"$BIN_DIR\"
    do
        [[ -d \"\$_tk_d\" ]] && path=(\"\$_tk_d\" \$path)
    done
}
[[ -r \"\$HOME/.zsh/plugins/termux-kit-prompt/migrated-paths.zsh\" ]] && source \"\$HOME/.zsh/plugins/termux-kit-prompt/migrated-paths.zsh\" 2>/dev/null || true"
    upsert_block "$HOME/.zshenv" "# >>> termux-kit zshenv >>>" "# <<< termux-kit zshenv <<<" "$ZSHENV_BLOCK"

    # Upsert Cyber-HUD prompt + smart-suggest + clean defaults into ~/.zshrc
    ZSHRC_BLOCK="setopt MULTIBYTE COMBINING_CHARS APPEND_HISTORY SHARE_HISTORY EXTENDED_HISTORY HIST_IGNORE_ALL_DUPS HIST_IGNORE_SPACE HIST_REDUCE_BLANKS AUTO_CD INTERACTIVE_COMMENTS
HISTFILE=\"\$HOME/.zsh_history\"
HISTSIZE=10000
SAVEHIST=10000
export PATH=\"$BIN_DIR:\$PATH\"

# Fast completion styling (compinit loads immediately if cached, or lazily on first fallback Tab)
zstyle ':completion:*' menu select
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=*'
zstyle ':completion:*' list-colors \"\${(s.:.)LS_COLORS}\" 'ma=1;38;2;0;245;255;48;2;36;28;68'
if [[ -r \"\${XDG_CACHE_HOME:-\$HOME/.cache}/zsh/compdump\" ]]; then
    autoload -Uz compinit
    compinit -u -C -d \"\${XDG_CACHE_HOME:-\$HOME/.cache}/zsh/compdump\"
fi

if [[ -f \"\$HOME/.zsh/plugins/termux-kit-prompt/cyber-prompt.zsh\" ]]; then
    source \"\$HOME/.zsh/plugins/termux-kit-prompt/cyber-prompt.zsh\"
fi
if [[ -f \"\$HOME/.zsh/plugins/zsh-smart-suggest/zsh-smart-suggest.plugin.zsh\" ]]; then
    source \"\$HOME/.zsh/plugins/zsh-smart-suggest/zsh-smart-suggest.plugin.zsh\"
fi
if [[ -f \"\$HOME/.zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh\" ]]; then
    source \"\$HOME/.zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh\"
fi"
    upsert_block "$HOME/.zshrc" "# >>> termux-kit >>>" "# <<< termux-kit <<<" "$ZSHRC_BLOCK"

    # Also configure matching Cyber-HUD PS1 for Bash sessions (~/.bashrc)
    BASHRC_BLOCK="case \"\${LC_ALL:-\${LC_CTYPE:-\${LANG:-}}}\" in
    *[Uu][Tt][Ff]*8*) ;;
    *) export LANG=\"${UTF8_LOCALE}\" LC_CTYPE=\"${UTF8_LOCALE}\" ;;
esac
export PATH=\"$BIN_DIR:\$PATH\"
if [ -f \"\$HOME/.zsh/plugins/termux-kit-prompt/cyber-prompt.bash\" ]; then
    . \"\$HOME/.zsh/plugins/termux-kit-prompt/cyber-prompt.bash\"
fi"
    upsert_block "$HOME/.bashrc" "# >>> termux-kit >>>" "# <<< termux-kit <<<" "$BASHRC_BLOCK"
    ok "Configured ~/.zshenv, ~/.zshrc, and ~/.bashrc (Cyber-HUD PS1 + smart suggestions)"

    # Seed personal history model cleanly
    if command -v zsh >/dev/null 2>&1; then
        HOME="$HOME" ZDOTDIR="$HOME" zsh -i -c 'smart-sync --quiet' </dev/null >/dev/null 2>&1 || true
        ok "Seeded personalized suggestion model from existing shell history"
    fi

    # Switch default shell to Zsh if requested
    if [ "$DO_CHSH" -eq 1 ] && command -v zsh >/dev/null 2>&1; then
        ZSH_PATH="$(command -v zsh)"
        if is_termux; then
            mkdir -p "$HOME/.termux"
            ln -sf "$ZSH_PATH" "$HOME/.termux/shell"
            ok "Set Termux default shell -> $ZSH_PATH"
        elif command -v chsh >/dev/null 2>&1 && [ "$(id -u)" -eq 0 ]; then
            chsh -s "$ZSH_PATH" "$(id -un)" >/dev/null 2>&1 || true
            ok "Set default shell -> $ZSH_PATH"
        else
            warn "Run 'chsh -s $ZSH_PATH' to make Zsh your default shell."
        fi
    fi
fi

printf '\n'
ok "termux-kit installation complete!"
printf '  Try now:\n'
printf '    termux-kit welcome           # Play Cyber-HUD animation\n'
printf '    termux-kit theme matrix      # Switch theme (cyber|matrix|aurora|ember|synth|random)\n'
printf '    termux-kit status            # Check installation & learned stats\n'
printf '    exec zsh                     # Start personalized Zsh suggestions right now\n'
