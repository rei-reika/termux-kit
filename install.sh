#!/usr/bin/env sh
# =============================================================================
# terminal-kit Installer (v2.0.0)
# Auto-detects Android Termux, PRoot-Distro, WSL, and Native Linux desktops!
# Auto-detects terminal emulators, Linux distro, and package manager.
#
# One-line install:
#   curl -fsSL https://raw.githubusercontent.com/rei-reika/terminal-kit/main/install.sh | sh
# =============================================================================

set -eu

REPO_URL="https://github.com/rei-reika/terminal-kit.git"
KIT_DIR="${TERMINAL_KIT_HOME:-$HOME/.local/share/terminal-kit}"

INSTALL_WELCOME=1
INSTALL_SUGGEST=1
DO_CHSH=1
AUTO_YES=0
INIT_THEME=""
INIT_ANIM=""
INIT_DISTRO=""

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
        --anim)
            shift
            INIT_ANIM="${1:-}"
            ;;
        --distro)
            shift
            INIT_DISTRO="${1:-}"
            ;;
        -h|--help)
            cat <<EOF
terminal-kit installer (v2.0.0)

Options:
  --welcome-only     Install only the Cyber-HUD welcome animation
  --suggest-only     Install only personalized Zsh smart suggestions + PS1
  --theme <name>     Initial theme (auto|cyber|matrix|aurora|ember|synth|arch|debian|ubuntu|fedora|kali|alpine|mint|nixos|random)
  --anim <style>     Animation style (auto|matrix|warp|wave|glitch|random)
  --distro <name>    Logo override (auto|termux|arch|debian|ubuntu|fedora|kali|alpine|mint|nixos|linux)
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

# --- Environment, Distro & Terminal Auto-Detection ---
is_termux() {
    [ -n "${PREFIX:-}" ] && case "$PREFIX" in *com.termux*) return 0 ;; esac
    [ -d "/data/data/com.termux/files/usr" ] && [ "$HOME" = "/data/data/com.termux/files/home" ]
}

detect_distro_pretty() {
    if is_termux; then
        printf 'Android Termux'
        return
    fi
    if [ -r /etc/os-release ]; then
        p="$(awk -F= '$1=="PRETTY_NAME"{gsub(/"/,"",$2); print $2; exit}' /etc/os-release 2>/dev/null)"
        [ -n "$p" ] && { printf '%s' "$p"; return; }
    fi
    uname -s
}

detect_active_terminal() {
    if is_termux || [ -n "${TERMUX_VERSION:-}" ]; then printf 'Termux'; return; fi
    if [ -n "${KITTY_WINDOW_ID:-}" ]; then printf 'Kitty'; return; fi
    if [ -n "${ALACRITTY_SOCKET:-}" ] || [ -n "${ALACRITTY_LOG:-}" ]; then printf 'Alacritty'; return; fi
    if [ -n "${WEZTERM_EXECUTABLE:-}" ]; then printf 'WezTerm'; return; fi
    if [ -n "${GHOSTTY_RESOURCES_DIR:-}" ]; then printf 'Ghostty'; return; fi
    if [ -n "${KONSOLE_VERSION:-}" ]; then printf 'Konsole'; return; fi
    if [ -n "${GNOME_TERMINAL_SCREEN:-}" ]; then printf 'GNOME Terminal'; return; fi
    if [ -n "${TILIX_ID:-}" ]; then printf 'Tilix'; return; fi
    if [ -n "${WT_SESSION:-}" ]; then printf 'Windows Terminal'; return; fi
    if [ -n "${TMUX:-}" ]; then printf 'tmux'; return; fi
    if [ -n "${TERM_PROGRAM:-}" ]; then printf '%s' "$TERM_PROGRAM"; return; fi
    printf '%s' "${TERM:-unknown}"
}

detect_installed_terminals() {
    found=""
    for t in kitty alacritty wezterm ghostty gnome-terminal konsole xfce4-terminal foot tilix terminator xterm; do
        if command -v "$t" >/dev/null 2>&1; then
            found="${found}${found:+, }${t}"
        fi
    done
    printf '%s' "$found"
}

detect_pkg_mgr() {
    if is_termux && command -v pkg >/dev/null 2>&1; then printf 'pkg'
    elif command -v apt-get >/dev/null 2>&1; then printf 'apt'
    elif command -v pacman >/dev/null 2>&1; then printf 'pacman'
    elif command -v dnf >/dev/null 2>&1; then printf 'dnf'
    elif command -v zypper >/dev/null 2>&1; then printf 'zypper'
    elif command -v apk >/dev/null 2>&1; then printf 'apk'
    else printf 'none'
    fi
}

install_pkg() {
    pkg_name="$1"
    mgr="$(detect_pkg_mgr)"
    sudo_cmd=""
    if [ "$(id -u)" -ne 0 ] && ! is_termux; then
        if command -v sudo >/dev/null 2>&1; then
            sudo_cmd="sudo"
        else
            warn "Need root/sudo to install '$pkg_name' automatically."
            return 1
        fi
    fi
    case "$mgr" in
        pkg)    pkg install -y "$pkg_name" ;;
        apt)    $sudo_cmd env DEBIAN_FRONTEND=noninteractive apt-get update -qq && $sudo_cmd env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$pkg_name" >/dev/null ;;
        pacman) $sudo_cmd pacman -Sy --noconfirm --needed "$pkg_name" >/dev/null ;;
        dnf)    $sudo_cmd dnf install -y -q "$pkg_name" >/dev/null ;;
        zypper) $sudo_cmd zypper --non-interactive install -y "$pkg_name" >/dev/null ;;
        apk)    $sudo_cmd apk add --no-cache "$pkg_name" >/dev/null ;;
        *)      return 1 ;;
    esac
}

# Resolve Environment, Config Dir & Bin Dir
DISTRO_PRETTY="$(detect_distro_pretty)"
ACTIVE_TERM="$(detect_active_terminal)"

if is_termux; then
    ENV_TYPE="termux"
    ENV_LABEL="Android Termux"
    BIN_DIR="${PREFIX:-/data/data/com.termux/files/usr}/bin"
    CONF_DIR="$HOME/.termux"
else
    if grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null; then
        ENV_TYPE="wsl"
        ENV_LABEL="WSL (${DISTRO_PRETTY})"
    elif uname -r 2>/dev/null | grep -qi 'proot'; then
        ENV_TYPE="proot"
        ENV_LABEL="PRoot-Distro (${DISTRO_PRETTY})"
    else
        ENV_TYPE="linux"
        ENV_LABEL="Native Linux (${DISTRO_PRETTY})"
    fi

    if [ -w "/usr/local/bin" ] && [ "${TERMINAL_KIT_USER_BIN:-0}" != "1" ]; then
        BIN_DIR="/usr/local/bin"
    else
        BIN_DIR="$HOME/.local/bin"
    fi

    if [ -d "$HOME/.termux" ]; then
        CONF_DIR="$HOME/.termux"
    else
        CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/terminal-kit"
    fi
fi

mkdir -p "$BIN_DIR" "$CONF_DIR"

info "Detected Environment : ${ENV_LABEL}"
info "Detected Terminal    : ${ACTIVE_TERM}"
if [ "$ENV_TYPE" = "linux" ]; then
    INST_TERMS="$(detect_installed_terminals)"
    [ -n "$INST_TERMS" ] && info "Installed Terminals  : ${INST_TERMS}"
fi
info "Config / Bin Paths   : ${CONF_DIR} | ${BIN_DIR}"

# --- 1. Locate or Clone Source Repository ---
SCRIPT_DIR=""
if [ -n "${0:-}" ] && [ -f "$0" ]; then
    SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
fi

if [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/src/welcome/welcome.py" ] && [ -f "$SCRIPT_DIR/src/suggest/zsh-smart-suggest.plugin.zsh" ]; then
    SRC_DIR="$SCRIPT_DIR"
    if [ "$SRC_DIR" != "$KIT_DIR" ]; then
        mkdir -p "$KIT_DIR"
        cp -R "$SRC_DIR/bin" "$SRC_DIR/src" "$SRC_DIR/install.sh" "$SRC_DIR/uninstall.sh" "$KIT_DIR/"
    fi
else
    if ! command -v git >/dev/null 2>&1; then
        info "Installing git..."
        install_pkg git || { printf 'Please install git first and re-run.\n' >&2; exit 1; }
    fi
    if [ -d "$KIT_DIR/.git" ]; then
        info "Updating existing checkout in $KIT_DIR..."
        git -C "$KIT_DIR" pull --ff-only -q || true
    else
        info "Cloning terminal-kit into $KIT_DIR..."
        rm -rf "$KIT_DIR"
        mkdir -p "$(dirname "$KIT_DIR")"
        git clone --depth 1 -q "$REPO_URL" "$KIT_DIR"
    fi
    SRC_DIR="$KIT_DIR"
fi

# --- 2. Check Dependencies (python3 for welcome, zsh for suggest) ---
if [ "$INSTALL_WELCOME" -eq 1 ] && ! command -v python3 >/dev/null 2>&1; then
    info "Installing python3..."
    if is_termux; then
        install_pkg python || warn "python3 not found — welcome animation requires python3."
    else
        install_pkg python3 || warn "python3 not found — welcome animation requires python3."
    fi
fi

if [ "$INSTALL_SUGGEST" -eq 1 ] && ! command -v zsh >/dev/null 2>&1; then
    info "Installing zsh..."
    install_pkg zsh || warn "zsh not found — please install zsh to enable personalized suggestions."
fi

# --- Helper: Upsert Idempotent Managed Block in a Dotfile ---
upsert_block() {
    target_file="$1"
    start_marker="$2"
    end_marker="$3"
    block_content="$4"

    mkdir -p "$(dirname "$target_file")"
    if [ -f "$target_file" ]; then
        if ! grep -qF "$start_marker" "$target_file" 2>/dev/null; then
            cp "$target_file" "${target_file}.bak.terminal-kit"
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

remove_legacy_block() {
    target_file="$1"
    start_marker="$2"
    end_marker="$3"
    [ -f "$target_file" ] || return 0
    grep -qF "$start_marker" "$target_file" 2>/dev/null || return 0
    tmp_f="${target_file}.tmp.$$"
    awk -v s="$start_marker" -v e="$end_marker" '
        $0 == s { skip = 1; next }
        $0 == e { skip = 0; next }
        !skip { print }
    ' "$target_file" > "$tmp_f"
    mv "$tmp_f" "$target_file"
}

# Migrate seamlessly if upgrading from legacy `termux-kit` name
for legacy_rc in "$HOME/.zshrc" "$HOME/.zshenv" "$HOME/.bashrc"; do
    remove_legacy_block "$legacy_rc" "# >>> termux-kit >>>" "# <<< termux-kit <<<"
    remove_legacy_block "$legacy_rc" "# >>> termux-kit zshenv >>>" "# <<< termux-kit zshenv <<<"
done
rm -rf "$HOME/.zsh/plugins/termux-kit-prompt" "$HOME/.local/share/termux-kit" 2>/dev/null || true
rm -f "$BIN_DIR/termux-kit" 2>/dev/null || true

upsert_conf_key() {
    conf_f="$1"
    k="$2"
    v="$3"
    tmp_f="${conf_f}.tmp.$$"
    if [ -f "$conf_f" ]; then
        grep -v "^${k}=" "$conf_f" > "$tmp_f" 2>/dev/null || true
    else
        : > "$tmp_f"
    fi
    printf '%s=%s\n' "$k" "$v" >> "$tmp_f"
    mv "$tmp_f" "$conf_f"
}

# --- 3. Install Epic Welcome Animation ---
WELCOME_SCRIPT="$CONF_DIR/welcome.py"
if [ "$INSTALL_WELCOME" -eq 1 ]; then
    info "Installing Cyber-HUD welcome animation..."
    cp "$SRC_DIR/src/welcome/welcome.py" "$WELCOME_SCRIPT"
    chmod +x "$WELCOME_SCRIPT"

    if is_termux; then
        cp "$SRC_DIR/src/welcome/motd.sh.tmpl" "$HOME/.termux/motd.sh"
        chmod +x "$HOME/.termux/motd.sh"
        ok "Wired native Termux MOTD hook (~/.termux/motd.sh)"
    fi

    cat > "$BIN_DIR/welcome" <<EOF
#!/usr/bin/env sh
if [ -x "${PREFIX:-/data/data/com.termux/files/usr}/bin/python3" ] && [ -f "$WELCOME_SCRIPT" ]; then
    exec "${PREFIX:-/data/data/com.termux/files/usr}/bin/python3" "$WELCOME_SCRIPT" "\$@"
else
    exec python3 "$WELCOME_SCRIPT" "\$@"
fi
EOF
    chmod +x "$BIN_DIR/welcome"

    [ -n "$INIT_THEME" ]  && upsert_conf_key "$CONF_DIR/welcome.conf" "theme" "$INIT_THEME"
    [ -n "$INIT_ANIM" ]   && upsert_conf_key "$CONF_DIR/welcome.conf" "anim" "$INIT_ANIM"
    [ -n "$INIT_DISTRO" ] && upsert_conf_key "$CONF_DIR/welcome.conf" "distro" "$INIT_DISTRO"
    ok "Installed welcome launcher ($BIN_DIR/welcome)"
fi

# --- 4. Install Unified CLI (`terminal-kit`) ---
cp "$SRC_DIR/bin/terminal-kit" "$BIN_DIR/terminal-kit"
chmod +x "$BIN_DIR/terminal-kit"
ok "Installed CLI manager ($BIN_DIR/terminal-kit)"

# --- 5. Install Personalized Zsh Smart Suggestions + Cyber-HUD PS1 (Zsh & Bash) ---
if [ "$INSTALL_SUGGEST" -eq 1 ]; then
    info "Installing personalized Zsh smart-suggest engine & Cyber-HUD PS1..."
    PLUG_DIR="$HOME/.zsh/plugins"
    mkdir -p "$PLUG_DIR/zsh-smart-suggest" "$PLUG_DIR/terminal-kit-prompt"
    cp "$SRC_DIR/src/suggest/zsh-smart-suggest.plugin.zsh" \
       "$PLUG_DIR/zsh-smart-suggest/zsh-smart-suggest.plugin.zsh"
    cp "$SRC_DIR/src/suggest/global-commands.txt" \
       "$PLUG_DIR/zsh-smart-suggest/global-commands.txt"
    cp "$SRC_DIR/src/prompt/cyber-prompt.zsh" \
       "$PLUG_DIR/terminal-kit-prompt/cyber-prompt.zsh"
    cp "$SRC_DIR/src/prompt/cyber-prompt.bash" \
       "$PLUG_DIR/terminal-kit-prompt/cyber-prompt.bash"

    if [ ! -d "$PLUG_DIR/zsh-syntax-highlighting" ] && command -v git >/dev/null 2>&1; then
        if [ "${TERMINAL_KIT_OFFLINE:-0}" != "1" ]; then
            info "Installing zsh-syntax-highlighting..."
            git clone --depth 1 -q https://github.com/zsh-users/zsh-syntax-highlighting.git \
                "$PLUG_DIR/zsh-syntax-highlighting" 2>/dev/null || warn "Could not clone zsh-syntax-highlighting (offline?); continuing without it."
        fi
    fi

    UTF8_LOCALE="C.UTF-8"
    if is_termux; then
        UTF8_LOCALE="en_US.UTF-8"
    fi

    # Migrate custom `export PATH=...` lines from ~/.profile & ~/.bashrc into Zsh
    MIGRATED_PATHS="$PLUG_DIR/terminal-kit-prompt/migrated-paths.zsh"
    : > "$MIGRATED_PATHS"
    for src_rc in "$HOME/.profile" "$HOME/.bashrc"; do
        if [ -r "$src_rc" ]; then
            awk '
                /^[[:space:]]*#/ { next }
                /^[[:space:]]*(export[[:space:]]+)?PATH=/ { print }
            ' "$src_rc" >> "$MIGRATED_PATHS" 2>/dev/null || true
        fi
    done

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
[[ -r \"\$HOME/.zsh/plugins/terminal-kit-prompt/migrated-paths.zsh\" ]] && source \"\$HOME/.zsh/plugins/terminal-kit-prompt/migrated-paths.zsh\" 2>/dev/null || true"
    upsert_block "$HOME/.zshenv" "# >>> terminal-kit zshenv >>>" "# <<< terminal-kit zshenv <<<" "$ZSHENV_BLOCK"

    # Interactive non-blocking welcome hook for Native Linux / PRoot / WSL (PS1 appears immediately!)
    LINUX_WELCOME_ZSH=""
    LINUX_WELCOME_BASH=""
    if [ "$INSTALL_WELCOME" -eq 1 ] && ! is_termux; then
        LINUX_WELCOME_ZSH="
# Auto-play Linux Distro Cyber-HUD welcome non-blocking (PS1 appears immediately!)
if [[ -t 0 && -t 1 && -z \"\${TERMINAL_KIT_WELCOME_SHOWN:-}\" && \"\${TERMINAL_KIT_NO_WELCOME:-0}\" != \"1\" && -z \"\${CI:-}\" && \"\${SHLVL:-1}\" -le 2 && -f \"$WELCOME_SCRIPT\" ]]; then
    export TERMINAL_KIT_WELCOME_SHOWN=1
    python3 \"$WELCOME_SCRIPT\" --async
fi"
        LINUX_WELCOME_BASH="
# Auto-play Linux Distro Cyber-HUD welcome non-blocking (PS1 appears immediately!)
if [ -t 0 ] && [ -t 1 ] && [ -z \"\${TERMINAL_KIT_WELCOME_SHOWN:-}\" ] && [ \"\${TERMINAL_KIT_NO_WELCOME:-0}\" != \"1\" ] && [ -z \"\${CI:-}\" ] && [ \"\${SHLVL:-1}\" -le 2 ] && [ -f \"$WELCOME_SCRIPT\" ]; then
    export TERMINAL_KIT_WELCOME_SHOWN=1
    python3 \"$WELCOME_SCRIPT\" --async
fi"
    fi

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

if [[ -f \"\$HOME/.zsh/plugins/terminal-kit-prompt/cyber-prompt.zsh\" ]]; then
    source \"\$HOME/.zsh/plugins/terminal-kit-prompt/cyber-prompt.zsh\"
fi
if [[ -f \"\$HOME/.zsh/plugins/zsh-smart-suggest/zsh-smart-suggest.plugin.zsh\" ]]; then
    source \"\$HOME/.zsh/plugins/zsh-smart-suggest/zsh-smart-suggest.plugin.zsh\"
fi
if [[ -f \"\$HOME/.zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh\" ]]; then
    source \"\$HOME/.zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh\"
fi${LINUX_WELCOME_ZSH}"
    upsert_block "$HOME/.zshrc" "# >>> terminal-kit >>>" "# <<< terminal-kit <<<" "$ZSHRC_BLOCK"

    BASHRC_BLOCK="case \"\${LC_ALL:-\${LC_CTYPE:-\${LANG:-}}}\" in
    *[Uu][Tt][Ff]*8*) ;;
    *) export LANG=\"${UTF8_LOCALE}\" LC_CTYPE=\"${UTF8_LOCALE}\" ;;
esac
export PATH=\"$BIN_DIR:\$HOME/.local/bin:\$PATH\"
if [ -f \"\$HOME/.zsh/plugins/terminal-kit-prompt/cyber-prompt.bash\" ]; then
    . \"\$HOME/.zsh/plugins/terminal-kit-prompt/cyber-prompt.bash\"
fi${LINUX_WELCOME_BASH}"
    upsert_block "$HOME/.bashrc" "# >>> terminal-kit >>>" "# <<< terminal-kit <<<" "$BASHRC_BLOCK"
    ok "Configured ~/.zshenv, ~/.zshrc, and ~/.bashrc (Cyber-HUD PS1 + smart suggestions + auto-welcome)"

    if command -v zsh >/dev/null 2>&1; then
        HOME="$HOME" ZDOTDIR="$HOME" TERMINAL_KIT_NO_WELCOME=1 zsh -i -c 'smart-sync --quiet' </dev/null >/dev/null 2>&1 || true
        ok "Seeded personalized suggestion model from existing shell history"
    fi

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
            warn "To set Zsh as your login shell on native Linux, run: chsh -s $ZSH_PATH"
        fi
    fi
elif [ "$INSTALL_WELCOME" -eq 1 ] && ! is_termux; then
    # Even with --welcome-only on Native Linux, wire non-blocking startup welcome cleanly!
    LINUX_ONLY_HOOK="if [ -t 0 ] && [ -t 1 ] && [ -z \"\${TERMINAL_KIT_WELCOME_SHOWN:-}\" ] && [ \"\${TERMINAL_KIT_NO_WELCOME:-0}\" != \"1\" ] && [ -z \"\${CI:-}\" ] && [ \"\${SHLVL:-1}\" -le 2 ] && [ -f \"$WELCOME_SCRIPT\" ]; then
    export TERMINAL_KIT_WELCOME_SHOWN=1
    python3 \"$WELCOME_SCRIPT\" --async
fi"
    upsert_block "$HOME/.bashrc" "# >>> terminal-kit >>>" "# <<< terminal-kit <<<" "$LINUX_ONLY_HOOK"
    [ -f "$HOME/.zshrc" ] && upsert_block "$HOME/.zshrc" "# >>> terminal-kit >>>" "# <<< terminal-kit <<<" "$LINUX_ONLY_HOOK"
fi

printf '\n'
ok "terminal-kit v2.0.0 installed for ${ENV_LABEL} (${ACTIVE_TERM})!"
printf '  Try now:\n'
printf '    terminal-kit welcome              # Play auto-detected distro Cyber-HUD animation\n'
printf '    terminal-kit anim warp            # Switch animation (auto|matrix|warp|wave|glitch|random)\n'
printf '    terminal-kit distro arch          # Preview/set distro logo (auto|arch|debian|ubuntu|fedora|kali|alpine|mint|nixos|linux|termux)\n'
printf '    terminal-kit theme auto           # Switch palette (auto|cyber|matrix|aurora|ember|synth|arch|debian|ubuntu|fedora|kali|random)\n'
printf '    terminal-kit status               # Inspect detected terminal, distro, theme & learned commands\n'
printf '    exec zsh                        # Launch Zsh with Cyber-HUD PS1 & smart suggestions\n'
