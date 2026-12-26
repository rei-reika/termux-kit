# =============================================================================
# termux-kit Cyber-HUD Zsh Prompt & Shell Polish
# =============================================================================
# Auto-adapts to:
#   - Termux vs PRoot-Distro / Linux (shows [debian], [ubuntu], etc. badge)
#   - Saved termux-kit theme (cyber | matrix | aurora | ember | synth)
#   - Live Git branch via built-in vcs_info (zero external dependencies)
#   - Exit-code reactive prompt arrow (turns coral-red when last command fails)
#
# Set TERMUX_KIT_NO_PROMPT=1 before sourcing if you prefer your own prompt.
# =============================================================================

# --- Standard Emacs Navigation Keys & Color Aliases ---
bindkey -e
bindkey '^[[3~'   delete-char
bindkey '^[[H'    beginning-of-line
bindkey '^[[F'    end-of-line
bindkey '^[OH'    beginning-of-line
bindkey '^[OF'    end-of-line
bindkey '^[[1;5D' backward-word

alias ls='ls --color=auto'
alias ll='ls -la --color=auto'
alias la='ls -A --color=auto'
alias grep='grep --color=auto'

# Preserve Termux package-suggestion helper on unknown commands
if [[ -x /data/data/com.termux/files/usr/libexec/termux/command-not-found ]]; then
    command_not_found_handler() {
        /data/data/com.termux/files/usr/libexec/termux/command-not-found "$1"
    }
fi

# --- Cyber-HUD Prompt ---
if [[ "${TERMUX_KIT_NO_PROMPT:-0}" != "1" ]]; then
    autoload -Uz add-zsh-hook vcs_info
    setopt PROMPT_SUBST

    # Pick accent colors matching saved termux-kit theme
    _tk_apply_prompt_theme() {
        local conf="$HOME/.termux/welcome.conf"
        [[ ! -r "$conf" ]] && conf="${XDG_CONFIG_HOME:-$HOME/.config}/termux-kit/welcome.conf"
        local theme="cyber"
        if [[ -r "$conf" ]]; then
            local line
            while IFS= read -r line; do
                if [[ "$line" == theme=* ]]; then
                    theme="${line#theme=}"
                    break
                fi
            done < "$conf"
        fi

        local c_path c_git c_badge c_ok
        case "$theme" in
            matrix)
                c_path="48"    # Bright emerald green
                c_git="118"    # Neon lime
                c_badge="36"   # Deep teal
                c_ok="48"
                ;;
            aurora)
                c_path="50"    # Mint cyan
                c_git="212"    # Rose pink
                c_badge="75"   # Sky blue
                c_ok="50"
                ;;
            ember)
                c_path="214"   # Solar orange
                c_git="220"    # Gold
                c_badge="203"  # Crimson
                c_ok="214"
                ;;
            synth)
                c_path="45"    # Electric blue
                c_git="177"    # Neon purple
                c_badge="209"  # Sunset coral
                c_ok="177"
                ;;
            *)
                c_path="51"    # Cyber cyan
                c_git="177"    # Electric violet
                c_badge="141"  # Soft purple
                c_ok="51"
                ;;
        esac

        # UTF-8 prompt arrow with safe ASCII fallback
        local arrow="❯"
        [[ "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" != *[Uu][Tt][Ff]*8* ]] && arrow=">"

        # Detect PRoot-Distro / Linux distro badge (omit on native Termux)
        local badge=""
        if [[ "${PREFIX:-}" != *com.termux* && -r /etc/os-release ]]; then
            local distro_id=""
            local osline
            while IFS= read -r osline; do
                if [[ "$osline" == ID=* ]]; then
                    distro_id="${${osline#ID=}//\"/}"
                    break
                fi
            done < /etc/os-release
            [[ -n "$distro_id" ]] && badge="%F{${c_badge}}[${distro_id}]%f "
        fi

        zstyle ':vcs_info:*' enable git
        zstyle ':vcs_info:git:*' formats " %F{${c_git}}(%b)%f"
        zstyle ':vcs_info:git:*' actionformats " %F{${c_git}}(%b|%a)%f"

        PROMPT="${badge}%F{${c_path}}%~%f\${vcs_info_msg_0_} %(?.%F{${c_ok}}${arrow}%f.%F{203}${arrow}%f) "
        RPROMPT=""
    }

    add-zsh-hook precmd vcs_info
    _tk_apply_prompt_theme
fi
