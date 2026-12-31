# =============================================================================
# terminal-kit Cyber-HUD PS1 Prompt for Bash
# =============================================================================
# Matching theme-synced Cyber-HUD PS1 for Bash sessions (Termux & PRoot/Linux).
# Opt-out: export TERMINAL_KIT_NO_PROMPT=1 before sourcing.
# =============================================================================

alias ls='ls --color=auto'
alias ll='ls -la --color=auto'
alias la='ls -A --color=auto'
alias grep='grep --color=auto'

if [ "${TERMINAL_KIT_NO_PROMPT:-0}" != "1" ]; then
    _TK_BASH_ENV="termux"
    if [[ "${PREFIX:-}" != *com.termux* ]]; then
        if [ -r /etc/os-release ]; then
            _TK_BASH_ENV="$(awk -F= '$1=="ID"{gsub(/"/,"",$2); print $2; exit}' /etc/os-release 2>/dev/null)"
        fi
        [ -z "$_TK_BASH_ENV" ] && _TK_BASH_ENV="${HOSTNAME%%.*}"
    fi

    _tk_bash_ps1() {
        local last_rc=$?
        local conf="$HOME/.termux/welcome.conf"
        [ ! -r "$conf" ] && conf="${XDG_CONFIG_HOME:-$HOME/.config}/terminal-kit/welcome.conf"

        local theme="auto"
        local style="hud"
        if [ -r "$conf" ]; then
            local line
            while IFS= read -r line; do
                case "$line" in
                    theme=*)  theme="${line#theme=}" ;;
                    prompt=*) style="${line#prompt=}" ;;
                esac
            done < "$conf"
        fi
        if [ "$theme" = "auto" ]; then
            case "$_TK_BASH_ENV" in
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

        local git_part=""
        if command -v git >/dev/null 2>&1; then
            local br
            br="$(git symbolic-ref --short HEAD 2>/dev/null || git rev-parse --short HEAD 2>/dev/null || true)"
            [ -n "$br" ] && git_part=" \[\e[38;5;${c_git}m\](${br})\[\e[0m\]"
        fi

        local c_arrow="$c_ok"
        [ "$last_rc" -ne 0 ] && c_arrow="203"

        local tl="╭─" bl="╰─" sep="▸" arrow="❯"
        if [[ "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" != *[Uu][Tt][Ff]*8* ]]; then
            tl=",-"; bl="'-"; sep=">"; arrow=">"
        fi

        if [ "$style" = "compact" ]; then
            PS1="\[\e[38;5;${c_env}m\][${_TK_BASH_ENV}]\[\e[0m\] \[\e[38;5;${c_path}m\]\w\[\e[0m\]${git_part} \[\e[1;38;5;${c_arrow}m\]${arrow}\[\e[0m\] "
        else
            PS1="\[\e[38;5;${c_frame}m\]${tl}\[\e[0m\] \[\e[1;38;5;${c_env}m\]${_TK_BASH_ENV}\[\e[0m\] \[\e[38;5;${c_frame}m\]${sep}\[\e[0m\] \[\e[1;38;5;${c_path}m\]\w\[\e[0m\]${git_part}\n\[\e[38;5;${c_frame}m\]${bl}\[\e[0m\]\[\e[1;38;5;${c_arrow}m\]${arrow}\[\e[0m\] "
        fi
    }

    # Stop background async welcome animator cleanly on first executed command (0-fork fast path!)
    _TK_BASH_PIDFILE=""
    _tk_tty_raw="$(tty 2>/dev/null || true)"
    if [ -n "$_tk_tty_raw" ] && [ "$_tk_tty_raw" != "not a tty" ]; then
        _tk_tty_id="${_tk_tty_raw#/}"
        _tk_tty_id="${_tk_tty_id//\//-}"
        _TK_BASH_PIDFILE="${TMPDIR:-/tmp}/terminal-kit-anim-${UID:-$(id -u)}-${_tk_tty_id}.pid"
    fi
    unset _tk_tty_raw _tk_tty_id

    _tk_bash_stop_async_welcome() {
        [ -n "$_TK_BASH_PIDFILE" ] && [ -r "$_TK_BASH_PIDFILE" ] || return 0
        local apid
        read -r apid < "$_TK_BASH_PIDFILE" 2>/dev/null || true
        [ -n "$apid" ] && kill -TERM "$apid" 2>/dev/null || true
        rm -f "$_TK_BASH_PIDFILE" 2>/dev/null || true
    }

    case "${PROMPT_COMMAND:-}" in
        *_tk_bash_ps1*) ;;
        "") PROMPT_COMMAND="_tk_bash_ps1" ;;
        *)  PROMPT_COMMAND="_tk_bash_ps1; ${PROMPT_COMMAND}" ;;
    esac
    trap '_tk_bash_stop_async_welcome' DEBUG
    _tk_bash_ps1
fi
