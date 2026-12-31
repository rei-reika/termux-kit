# =============================================================================
# terminal-kit Cyber-HUD PS1 Prompt for Zsh
# =============================================================================
# Features:
#   - Auto-detects Termux vs PRoot-Distro / Linux distro (debian, ubuntu, etc.)
#   - Theme-synced LIVE with `terminal-kit theme <name>` (no restart needed!)
#   - Two styles via `terminal-kit prompt <hud|compact>` (default: hud)
#   - Built-in Git branch via vcs_info + exit-code reactive prompt arrow
#   - UTF-8 / ASCII safe (never causes cursor-offset bugs)
#
# Opt-out: export TERMINAL_KIT_NO_PROMPT=1 before sourcing.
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

if [[ -x /data/data/com.termux/files/usr/libexec/termux/command-not-found ]]; then
    command_not_found_handler() {
        /data/data/com.termux/files/usr/libexec/termux/command-not-found "$1"
    }
fi

if [[ "${TERMINAL_KIT_NO_PROMPT:-0}" != "1" ]]; then
    autoload -Uz add-zsh-hook vcs_info
    setopt PROMPT_SUBST

    # Cache static environment label once (fast)
    typeset -g _TK_ENV_LABEL="termux"
    () {
        if [[ "${PREFIX:-}" != *com.termux* ]]; then
            if [[ -r /etc/os-release ]]; then
                local _osline
                while IFS= read -r _osline; do
                    if [[ "$_osline" == ID=* ]]; then
                        _TK_ENV_LABEL="${${_osline#ID=}//\"/}"
                        break
                    fi
                done < /etc/os-release
            else
                _TK_ENV_LABEL="${HOST%%.*}"
            fi
        fi
    }

    typeset -g _TK_LAST_CONF_SIG=""

    _tk_refresh_ps1() {
        local conf="$HOME/.termux/welcome.conf"
        [[ ! -r "$conf" ]] && conf="${XDG_CONFIG_HOME:-$HOME/.config}/terminal-kit/welcome.conf"

        local theme="auto"
        local style="hud"
        if [[ -r "$conf" ]]; then
            local line
            while IFS= read -r line; do
                case "$line" in
                    theme=*)  theme="${line#theme=}" ;;
                    prompt=*) style="${line#prompt=}" ;;
                esac
            done < "$conf"
        fi
        # Resolve auto theme to detected distro palette
        if [[ "$theme" == "auto" ]]; then
            case "$_TK_ENV_LABEL" in
                arch*|endeavouros|manjaro|cachyos) theme="arch" ;;
                debian|raspbian)                   theme="debian" ;;
                ubuntu|pop|kubuntu)                theme="ubuntu" ;;
                fedora|nobara|rhel|rocky)          theme="fedora" ;;
                kali|parrot)                       theme="kali" ;;
                alpine)                            theme="alpine" ;;
                *mint*)                            theme="mint" ;;
                nixos)                             theme="nixos" ;;
                *)                                 theme="cyber" ;;
            esac
        fi

        local is_utf8="0"
        [[ "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" == *[Uu][Tt][Ff]*8* ]] && is_utf8="1"

        local sig="${theme}|${style}|${is_utf8}"
        [[ "$sig" == "$_TK_LAST_CONF_SIG" && -n "$PS1" ]] && return 0
        _TK_LAST_CONF_SIG="$sig"

        local c_frame c_env c_path c_git c_ok
        case "$theme" in
            matrix) c_frame="28";  c_env="118"; c_path="48";  c_git="85";  c_ok="48"  ;;
            aurora) c_frame="38";  c_env="50";  c_path="75";  c_git="212"; c_ok="50"  ;;
            ember)  c_frame="166"; c_env="220"; c_path="214"; c_git="203"; c_ok="214" ;;
            synth)  c_frame="99";  c_env="177"; c_path="45";  c_git="209"; c_ok="177" ;;
            arch)   c_frame="31";  c_env="39";  c_path="45";  c_git="117"; c_ok="45"  ;;
            debian) c_frame="125"; c_env="197"; c_path="204"; c_git="218"; c_ok="197" ;;
            ubuntu) c_frame="166"; c_env="208"; c_path="214"; c_git="170"; c_ok="208" ;;
            fedora) c_frame="61";  c_env="75";  c_path="117"; c_git="153"; c_ok="75"  ;;
            kali)   c_frame="25";  c_env="39";  c_path="51";  c_git="49";  c_ok="51"  ;;
            alpine) c_frame="30";  c_env="44";  c_path="81";  c_git="159"; c_ok="44"  ;;
            mint)   c_frame="34";  c_env="113"; c_path="84";  c_git="156"; c_ok="84"  ;;
            nixos)  c_frame="62";  c_env="111"; c_path="117"; c_git="147"; c_ok="111" ;;
            *)      c_frame="61";  c_env="141"; c_path="51";  c_git="177"; c_ok="51"  ;;
        esac

        local tl bl sep arrow
        if [[ "$is_utf8" == "1" ]]; then
            tl="╭─"; bl="╰─"; sep="▸"; arrow="❯"
        else
            tl=",-"; bl="'-"; sep=">"; arrow=">"
        fi

        zstyle ':vcs_info:*' enable git
        zstyle ':vcs_info:git:*' formats " %F{${c_git}}(%b)%f"
        zstyle ':vcs_info:git:*' actionformats " %F{${c_git}}(%b|%a)%f"

        if [[ "$style" == "compact" ]]; then
            PS1="%F{${c_env}}[${_TK_ENV_LABEL}]%f %F{${c_path}}%~%f\${vcs_info_msg_0_} %(?.%F{${c_ok}}${arrow}%f.%F{203}${arrow}%f) "
        else
            PS1="%F{${c_frame}}${tl}%f %B%F{${c_env}}${_TK_ENV_LABEL}%f%b %F{${c_frame}}${sep}%f %B%F{${c_path}}%~%f%b\${vcs_info_msg_0_}"$'\n'"%F{${c_frame}}${bl}%f%(?.%B%F{${c_ok}}${arrow}%f%b.%B%F{203}${arrow}%f%b) "
        fi
        PROMPT="$PS1"
        RPROMPT=""
    }

    # Stop background async welcome animator cleanly the moment user executes a command
    _tk_stop_async_welcome() {
        local tty_id="${${TTY#/}//\//-}"
        [[ -z "$tty_id" ]] && return 0
        local pfile="${TMPDIR:-/tmp}/terminal-kit-anim-${UID}-${tty_id}.pid"
        if [[ -r "$pfile" ]]; then
            local apid="$(< "$pfile")"
            [[ "$apid" == <-> ]] && kill -TERM "$apid" 2>/dev/null || true
            rm -f "$pfile" 2>/dev/null || true
        fi
    }

    add-zsh-hook preexec _tk_stop_async_welcome
    add-zsh-hook precmd vcs_info
    add-zsh-hook precmd _tk_refresh_ps1
    _tk_refresh_ps1
fi
