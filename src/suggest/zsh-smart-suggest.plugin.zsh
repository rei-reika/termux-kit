# =============================================================================
# zsh-smart-suggest — Personalized Frecency & Continuation Predictor for Zsh
# =============================================================================
# Pure Zsh, zero forks per keystroke (<2ms), self-learning from YOUR executions.
# Uses multi-line POSTDISPLAY (zero zle -M cursor-climbing bugs!).
#
# Shortcuts:
#   → (at EOL)        Accept #1 / highlighted ghost suggestion
#   Ctrl+F / Ctrl+→   Accept next word of ghost suggestion
#   Tab               Accept highlighted / #1 suggestion (or normal file completion)
#   Shift+Tab         Move highlight up through suggestion list
#   ↓ / ↑             Move highlight down/up through ranked suggestions
#   Enter             Run typed command (or run highlighted item if browsed)
#   Esc 2x / Ctrl+G   Dismiss suggestion list
#   Ctrl+R            Fuzzy search all personal commands ranked by frecency (fzf)
#
# Commands:
#   smart-stats       Show your top learned commands & frequency
#   smart-forget CMD  Remove a command/typo from your personal model
#   smart-sync        Re-import frequencies from .zsh_history & .bash_history
# =============================================================================

zmodload -F zsh/datetime p:EPOCHSECONDS 2>/dev/null || true
autoload -Uz add-zsh-hook add-zle-hook-widget
setopt MULTIBYTE 2>/dev/null || true

# Auto-select crisp UTF-8 symbols when locale is UTF-8, or clean ASCII fallback otherwise
if [[ "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" == *[Uu][Tt][Ff]*8* ]]; then
    typeset -g _SM_ARROW="▸"
    typeset -g _SM_TIMES="×"
    typeset -g _SM_ELLIP="…"
else
    typeset -g _SM_ARROW=">"
    typeset -g _SM_TIMES="x"
    typeset -g _SM_ELLIP="~"
fi

# --- Storage & In-Memory Model ---
typeset -g  _SM_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/zsh-smart"
typeset -g  _SM_DB="$_SM_DIR/freq.tsv"
typeset -gi _SM_MAX_SHOW=${SMART_SUGGEST_MAX:-5}

# Command frequency, last timestamp, last working directory, and 2-word stem frequency
typeset -gA _sm_cnt=()
typeset -gA _sm_ts=()
typeset -gA _sm_cwd=()
typeset -gA _sm_stem_cnt=()
typeset -gA _sm_stem_ts=()
typeset -gA _sm_stem_maxfull=()  # Highest count of any single full command under this stem

# Live UI state
typeset -ga _sm_cands=()       # Top ranked candidate strings
typeset -ga _sm_meta=()        # Display metadata (e.g. "×12  here")
typeset -gi _sm_sel=0          # 0 = default (#1 ghosted); 1..N = actively highlighted row
typeset -g  _sm_last_buf=""    # Cache key to avoid redundant recomputation
typeset -gi _sm_dismissed=0    # Set by Esc 2x / Ctrl+G until next edit
typeset -g  _sm_pending_cmd="" # Last command executed (recorded only if exit status == 0)
typeset -g  _sm_pending_cwd=""

# -----------------------------------------------------------------------------
# Persistence: Load / Record / Seed
# -----------------------------------------------------------------------------
_sm_update_stem() {
    local cmd="$1" inc="${2:-1}" ts="${3:-$EPOCHSECONDS}"
    local -a toks=( ${=cmd} )
    if (( ${#toks} >= 3 )); then
        local stem="${toks[1]} ${toks[2]}"
        if [[ "$toks[2]" != -* && "$toks[1]" != *=* ]]; then
            _sm_stem_cnt[$stem]=$(( ${_sm_stem_cnt[$stem]:-0} + inc ))
            (( ts > ${_sm_stem_ts[$stem]:-0} )) && _sm_stem_ts[$stem]=$ts
            local full_cnt=${_sm_cnt[$cmd]:-$inc}
            (( full_cnt > ${_sm_stem_maxfull[$stem]:-0} )) && _sm_stem_maxfull[$stem]=$full_cnt
        fi
    fi
}

_sm_load_db() {
    _sm_cnt=()
    _sm_ts=()
    _sm_cwd=()
    _sm_stem_cnt=()
    _sm_stem_ts=()
    _sm_stem_maxfull=()

    [[ -r "$_SM_DB" ]] || return 0

    local cnt ts dir cmd
    while IFS=$'\x1f' read -r cnt ts dir cmd; do
        [[ -z "$cmd" || "$cnt" != <-> ]] && continue
        _sm_cnt[$cmd]=$cnt
        _sm_ts[$cmd]=$ts
        [[ -n "$dir" && "$dir" != "-" ]] && _sm_cwd[$cmd]="$dir"
        _sm_update_stem "$cmd" "$cnt" "$ts"
    done < "$_SM_DB"
}

_sm_save_db() {
    mkdir -p "$_SM_DIR" 2>/dev/null || return 1
    local tmp="$_SM_DB.tmp.$$"
    local cmd dir
    {
        for cmd in "${(@k)_sm_cnt}"; do
            [[ "$cmd" == *$'\n'* || "$cmd" == *$'\x1f'* ]] && continue
            dir="${_sm_cwd[$cmd]:--}"
            print -r -- "${_sm_cnt[$cmd]}"$'\x1f'"${_sm_ts[$cmd]:-0}"$'\x1f'"${dir}"$'\x1f'"$cmd"
        done
    } >| "$tmp" && mv -f "$tmp" "$_SM_DB"
}

_sm_record_exec() {
    local cmd="$1" dir="$2" ts="${3:-$EPOCHSECONDS}"
    cmd="${cmd#"${cmd%%[![:space:]]*}"}"
    cmd="${cmd%"${cmd##*[![:space:]]}"}"
    (( ${#cmd} < 3 )) && return 0
    [[ "$cmd" == *$'\n'* || "$cmd" == *$'\x1f'* ]] && return 0
    [[ "$cmd" == (exit|clear|cls|smart-forget*) ]] && return 0

    _sm_cnt[$cmd]=$(( ${_sm_cnt[$cmd]:-0} + 1 ))
    _sm_ts[$cmd]=$ts
    [[ -n "$dir" ]] && _sm_cwd[$cmd]="$dir"
    _sm_update_stem "$cmd" 1 "$ts"
    _sm_save_db
}

# Seed DB from existing .bash_history and .zsh_history (idempotent)
smart-sync() {
    emulate -L zsh
    setopt extendedglob
    mkdir -p "$_SM_DIR" 2>/dev/null

    _sm_cnt=()
    _sm_ts=()
    _sm_stem_cnt=()
    _sm_stem_ts=()
    _sm_stem_maxfull=()

    local now=${EPOCHSECONDS:-$(date +%s)}
    local -i idx=0
    local line cmd ts

    if [[ -r "$HOME/.bash_history" ]]; then
        while IFS= read -r line; do
            [[ "$line" == \#* ]] && continue
            cmd="${line#"${line%%[![:space:]]*}"}"
            cmd="${cmd%"${cmd##*[![:space:]]}"}"
            (( ${#cmd} < 3 )) && continue
            [[ "$cmd" == *$'\x1f'* || "$cmd" == (exit|clear|cls) ]] && continue
            (( idx++ ))
            ts=$(( now - 86400 * 7 + idx * 10 ))
            _sm_cnt[$cmd]=$(( ${_sm_cnt[$cmd]:-0} + 1 ))
            (( ts > ${_sm_ts[$cmd]:-0} )) && _sm_ts[$cmd]=$ts
            _sm_update_stem "$cmd" 1 "$ts"
        done < "$HOME/.bash_history"
    fi

    if [[ -r "$HOME/.zsh_history" ]]; then
        local -i zidx=0
        while IFS= read -r line; do
            if [[ "$line" == :[[:space:]](#b)([0-9]##):[0-9]##\;(*) ]]; then
                ts="$match[1]"
                cmd="$match[2]"
            else
                (( zidx++ ))
                ts=$(( now - 3600 * 12 + zidx * 5 ))
                cmd="$line"
            fi
            cmd="${cmd#"${cmd%%[![:space:]]*}"}"
            cmd="${cmd%"${cmd##*[![:space:]]}"}"
            (( ${#cmd} < 3 )) && continue
            [[ "$cmd" == *$'\x1f'* || "$cmd" == (exit|clear|cls) ]] && continue
            _sm_cnt[$cmd]=$(( ${_sm_cnt[$cmd]:-0} + 1 ))
            (( ts > ${_sm_ts[$cmd]:-0} )) && _sm_ts[$cmd]=$ts
            _sm_update_stem "$cmd" 1 "$ts"
        done < "$HOME/.zsh_history"
    fi

    _sm_save_db
    [[ -o interactive ]] && [[ "$1" != "--quiet" ]] && \
        print -P "%F{51}✓%f Personalized model synced: %B${#_sm_cnt}%b unique commands learned."
}

smart-stats() {
    emulate -L zsh
    local -a rows=()
    local cmd
    for cmd in "${(@k)_sm_cnt}"; do
        rows+=( "${(l:8::0:)_sm_cnt[$cmd]}"$'\t'"$cmd" )
    done
    print -P "%F{51}── Top Personalized Commands (${#_sm_cnt} learned) ──%f"
    local r cnt c
    local -i i=0
    for r in "${(@On)rows}"; do
        (( ++i > 15 )) && break
        cnt=$(( 10#${r%%$'\t'*} ))
        c="${r#*$'\t'}"
        print -P "  %F{177}${(l:3:)i}.%f %F{51}×${(r:4:)cnt}%f $c"
    done
}

smart-forget() {
    emulate -L zsh
    local target="$*"
    if [[ -z "$target" ]]; then
        print "Usage: smart-forget <exact command>"
        return 1
    fi
    if [[ -n "${_sm_cnt[$target]}" ]]; then
        unset "_sm_cnt[$target]" "_sm_ts[$target]" "_sm_cwd[$target]"
        _sm_save_db
        _sm_load_db
        print -P "%F{51}✓%f Forgotten: $target"
    else
        print -P "%F{203}✗%f Not found in personal model: $target"
        return 1
    fi
}

# -----------------------------------------------------------------------------
# Self-Learning Hooks (only learns successful commands!)
# -----------------------------------------------------------------------------
_sm_preexec() {
    if [[ "$1" == [[:space:]]* ]]; then
        _sm_pending_cmd=""
        return
    fi
    _sm_pending_cmd="$1"
    _sm_pending_cwd="$PWD"
}

_sm_precmd() {
    local last_rc=$?
    if [[ -n "$_sm_pending_cmd" ]]; then
        if (( last_rc == 0 )); then
            _sm_record_exec "$_sm_pending_cmd" "$_sm_pending_cwd" "$EPOCHSECONDS"
        fi
        _sm_pending_cmd=""
        _sm_pending_cwd=""
    fi
}

add-zsh-hook preexec _sm_preexec
add-zsh-hook precmd _sm_precmd

# -----------------------------------------------------------------------------
# Pure-Zsh Frecency + Continuation Scoring Engine (<2ms, zero forks)
# -----------------------------------------------------------------------------
_sm_compute() {
    local buf="$1"
    _sm_cands=()
    _sm_meta=()

    [[ -z "$buf" ]] && return 0

    local now=${EPOCHSECONDS:-0}
    local curdir="$PWD"
    local pat="${(b)buf}"
    local -a scored=()
    local -A seen=()
    local cmd cnt ts age rec_bonus cwd_bonus score tag

    # 1. Exact prefix matches from personal command history
    local -a matched=( "${(@k)_sm_cnt[(I)${pat}*]}" )
    for cmd in "${matched[@]}"; do
        [[ "$cmd" == "$buf" ]] && continue
        cnt=${_sm_cnt[$cmd]:-1}
        ts=${_sm_ts[$cmd]:-0}
        age=$(( now - ts ))
        if (( age < 3600 )); then
            rec_bonus=450
        elif (( age < 86400 )); then
            rec_bonus=280
        elif (( age < 604800 )); then
            rec_bonus=140
        else
            rec_bonus=40
        fi

        cwd_bonus=0
        tag="${_SM_TIMES}${cnt}"
        if [[ -n "${_sm_cwd[$cmd]}" && "${_sm_cwd[$cmd]}" == "$curdir" ]]; then
            cwd_bonus=$(( cnt * 400 + 350 ))
            tag="${_SM_TIMES}${cnt} here"
        fi

        score=$(( cnt * 1000 + rec_bonus + cwd_bonus ))
        scored+=( "${(l:12::0:)score}"$'\t'"$tag"$'\t'"$cmd" )
        seen[$cmd]=1
    done

    # 2. High-probability 2-word continuation stems (only when used with MULTIPLE different args!)
    local -a stem_matched=( "${(@k)_sm_stem_cnt[(I)${pat}*]}" )
    for cmd in "${stem_matched[@]}"; do
        [[ "$cmd" == "$buf" || -n "${seen[$cmd]}" ]] && continue
        cnt=${_sm_stem_cnt[$cmd]:-1}
        # Skip redundant stem if all uses came from a single identical full command
        (( cnt < 2 || cnt <= ${_sm_stem_maxfull[$cmd]:-0} )) && continue
        ts=${_sm_stem_ts[$cmd]:-0}
        age=$(( now - ts ))
        rec_bonus=$(( age < 86400 ? 200 : 60 ))
        score=$(( cnt * 920 + rec_bonus ))
        scored+=( "${(l:12::0:)score}"$'\t'"${_SM_TIMES}${cnt} next"$'\t'"$cmd" )
        seen[$cmd]=1
    done

    # 3. Smart substring fallback (only if >=3 chars typed and <3 prefix matches)
    if (( ${#scored} < 3 && ${#buf} >= 3 )); then
        local -a sub_matched=( "${(@k)_sm_cnt[(I)*${pat}*]}" )
        for cmd in "${sub_matched[@]}"; do
            [[ "$cmd" == "$buf" || -n "${seen[$cmd]}" ]] && continue
            cnt=${_sm_cnt[$cmd]:-1}
            ts=${_sm_ts[$cmd]:-0}
            age=$(( now - ts ))
            rec_bonus=$(( age < 86400 ? 150 : 30 ))
            score=$(( cnt * 250 + rec_bonus ))
            scored+=( "${(l:12::0:)score}"$'\t'"${_SM_TIMES}${cnt} match"$'\t'"$cmd" )
            seen[$cmd]=1
        done
    fi

    (( ${#scored} == 0 )) && return 0

    local entry rest meta_str cand_str
    local -i n=0
    for entry in "${(@On)scored}"; do
        rest="${entry#*$'\t'}"
        meta_str="${rest%%$'\t'*}"
        cand_str="${rest#*$'\t'}"
        _sm_cands+=( "$cand_str" )
        _sm_meta+=( "$meta_str" )
        (( ++n >= _SM_MAX_SHOW )) && break
    done
}

# -----------------------------------------------------------------------------
# Flicker-Free Multi-Line POSTDISPLAY Renderer (Zero zle -M Cursor Climbing!)
# -----------------------------------------------------------------------------
_sm_render() {
    # Always strip our previous highlight annotations first
    region_highlight=( "${(@)region_highlight:#*memo=smart-ghost*}" )

    if (( _sm_dismissed )) || [[ -z "$BUFFER" ]]; then
        POSTDISPLAY=""
        return 0
    fi

    # Recompute candidates only when buffer actually changed
    if [[ "$BUFFER" != "$_sm_last_buf" ]]; then
        _sm_last_buf="$BUFFER"
        _sm_sel=0
        _sm_compute "$BUFFER"
    fi

    if (( ${#_sm_cands} == 0 )); then
        POSTDISPLAY=""
        return 0
    fi

    local -i idx=$(( _sm_sel > 0 ? _sm_sel : 1 ))
    local top="${_sm_cands[$idx]}"
    local ghost=""

    # Inline ghost text only when cursor is at EOL and candidate extends BUFFER
    if (( CURSOR == ${#BUFFER} )) && [[ "$top" == "$BUFFER"* && "$top" != "$BUFFER" ]]; then
        ghost="${top#$BUFFER}"
    fi

    # Build multi-line dropdown directly inside POSTDISPLAY so ZLE tracks exact row height!
    local -i maxw=$(( ${COLUMNS:-80} - 2 ))
    (( maxw < 24 )) && maxw=24
    local -i max_rows=$(( ${LINES:-24} - 4 ))
    (( max_rows < 1 )) && max_rows=1
    (( max_rows > ${#_sm_cands} )) && max_rows=${#_sm_cands}

    local out="$ghost"
    local -i base=${#BUFFER}
    local -i pos=$(( base + ${#ghost} ))

    # Style inline ghost text
    if (( ${#ghost} > 0 )); then
        region_highlight+=( "$base $pos fg=242 memo=smart-ghost" )
    fi

    local -i i cmd_w pad line_start line_end meta_start
    local marker cand meta line

    for (( i = 1; i <= max_rows; i++ )); do
        cand="${_sm_cands[$i]}"
        meta="${_sm_meta[$i]}"
        marker=$(( i == idx ? 1 : 0 ))

        cmd_w=$(( maxw - ${#meta} - 5 ))
        if (( cmd_w < 12 )); then
            if (( ${#cand} > maxw - 3 )); then
                cand="${cand[1,$(( maxw - 4 ))]}${_SM_ELLIP}"
            fi
            line="${${marker:#0}:+${_SM_ARROW} }${${marker:#1}:+  }${cand}"
            meta=""
        else
            if (( ${#cand} > cmd_w )); then
                cand="${cand[1,$(( cmd_w - 1 ))]}${_SM_ELLIP}"
            fi
            pad=$(( cmd_w - ${#cand} + 2 ))
            (( pad < 1 )) && pad=1
            line="${${marker:#0}:+${_SM_ARROW} }${${marker:#1}:+  }${cand}${(l:$pad:: :)}${meta}"
        fi

        out+=$'\n'"$line"
        line_start=$(( pos + 1 ))
        line_end=$(( line_start + ${#line} ))

        if (( i == idx )); then
            # Highlight active row: bright cyan arrow + crisp white text + dim cyan tag
            region_highlight+=( "$line_start $(( line_start + 1 )) fg=51,bold memo=smart-ghost" )
            if [[ -n "$meta" ]]; then
                meta_start=$(( line_end - ${#meta} ))
                region_highlight+=( "$(( line_start + 1 )) $meta_start fg=255,bold memo=smart-ghost" )
                region_highlight+=( "$meta_start $line_end fg=44 memo=smart-ghost" )
            else
                region_highlight+=( "$(( line_start + 1 )) $line_end fg=255,bold memo=smart-ghost" )
            fi
        else
            # Unselected row: soft gray command + muted tag
            if [[ -n "$meta" ]]; then
                meta_start=$(( line_end - ${#meta} ))
                region_highlight+=( "$line_start $meta_start fg=245 memo=smart-ghost" )
                region_highlight+=( "$meta_start $line_end fg=240 memo=smart-ghost" )
            else
                region_highlight+=( "$line_start $line_end fg=245 memo=smart-ghost" )
            fi
        fi

        pos=$line_end
    done

    POSTDISPLAY="$out"
}

_sm_line_pre_redraw() {
    [[ "$WIDGET" == *isearch* ]] && return 0
    _sm_render
}

_sm_line_init() {
    _sm_cands=()
    _sm_meta=()
    _sm_sel=0
    _sm_last_buf=""
    _sm_dismissed=0
    POSTDISPLAY=""
}

_sm_line_finish() {
    POSTDISPLAY=""
    _sm_cands=()
    _sm_meta=()
    _sm_sel=0
    _sm_last_buf=""
    _sm_dismissed=0
    region_highlight=( "${(@)region_highlight:#*memo=smart-ghost*}" )
}

# Re-enable suggestions whenever user types or edits
_sm_self_insert() {
    _sm_dismissed=0
    _sm_sel=0
    zle .self-insert
}

_sm_backward_delete() {
    _sm_dismissed=0
    _sm_sel=0
    zle .backward-delete-char
}

# -----------------------------------------------------------------------------
# Editor-Grade Intuitive Keybinding Widgets (never call _sm_render manually!)
# -----------------------------------------------------------------------------

# → (Right Arrow): Accept active ghost/selected suggestion at EOL; else move right
_sm_accept_or_right() {
    if (( CURSOR == ${#BUFFER} && ${#_sm_cands} > 0 && ! _sm_dismissed )); then
        local -i idx=$(( _sm_sel > 0 ? _sm_sel : 1 ))
        local pick="${_sm_cands[$idx]}"
        if [[ -n "$pick" && "$pick" != "$BUFFER" ]]; then
            BUFFER="$pick"
            CURSOR=${#BUFFER}
            _sm_sel=0
            _sm_last_buf=""
            return 0
        fi
    fi
    zle .forward-char
}

# Ctrl+F / Ctrl+→ / Alt+→: Accept ONE word of the ghost suggestion
_sm_accept_word() {
    if (( CURSOR == ${#BUFFER} && ${#_sm_cands} > 0 && ! _sm_dismissed )); then
        local -i idx=$(( _sm_sel > 0 ? _sm_sel : 1 ))
        local pick="${_sm_cands[$idx]}"
        if [[ "$pick" == "$BUFFER"* && "$pick" != "$BUFFER" ]]; then
            local rem="${pick#$BUFFER}"
            local chunk=""
            if [[ "$rem" =~ '^([[:space:]]*[^[:space:]]+)' ]]; then
                chunk="$MATCH"
            else
                chunk="$rem"
            fi
            BUFFER+="$chunk"
            CURSOR=${#BUFFER}
            _sm_sel=0
            _sm_last_buf=""
            return 0
        fi
    fi
    zle .forward-word
}

# Tab: Accept highlighted/#1 personalized suggestion, OR fallback to standard file completion
_sm_tab() {
    if (( ${#_sm_cands} > 0 && ! _sm_dismissed )); then
        local -i idx=$(( _sm_sel > 0 ? _sm_sel : 1 ))
        local pick="${_sm_cands[$idx]}"
        if [[ -n "$pick" && "$pick" != "$BUFFER" ]]; then
            BUFFER="$pick"
            CURSOR=${#BUFFER}
            _sm_sel=0
            _sm_last_buf=""
            return 0
        fi
    fi
    POSTDISPLAY=""
    region_highlight=( "${(@)region_highlight:#*memo=smart-ghost*}" )
    # Lazy-init compinit on first fallback Tab if not yet loaded (keeps shell startup instant!)
    if (( ! $+functions[compdef] )); then
        mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}/zsh" 2>/dev/null
        autoload -Uz compinit
        compinit -u -C -d "${XDG_CACHE_HOME:-$HOME/.cache}/zsh/compdump"
    fi
    zle expand-or-complete
}

# Shift+Tab: Move highlight UP through personalized suggestions
_sm_shift_tab() {
    if (( ${#_sm_cands} > 0 && ! _sm_dismissed )); then
        if (( _sm_sel <= 1 )); then
            _sm_sel=${#_sm_cands}
        else
            (( _sm_sel-- ))
        fi
        return 0
    fi
    zle reverse-menu-complete 2>/dev/null || true
}

# ↓ (Down Arrow): Move highlight DOWN through live suggestion list
_sm_down() {
    if (( ${#_sm_cands} > 0 && ! _sm_dismissed )); then
        if (( _sm_sel == 0 )); then
            _sm_sel=$(( ${#_sm_cands} > 1 ? 2 : 1 ))
        elif (( _sm_sel < ${#_sm_cands} )); then
            (( _sm_sel++ ))
        else
            _sm_sel=1
        fi
        return 0
    fi
    zle .down-line-or-history
}

# ↑ (Up Arrow): Move highlight UP if browsing list; else normal history-up
_sm_up() {
    if (( _sm_sel > 0 && ${#_sm_cands} > 0 && ! _sm_dismissed )); then
        if (( _sm_sel > 1 )); then
            (( _sm_sel-- ))
        else
            _sm_sel=0
        fi
        return 0
    fi
    _sm_sel=0
    zle .up-line-or-history
}

# Enter: Run selected suggestion if user browsed with ↓/Shift+Tab; else run exact BUFFER
_sm_accept_line() {
    if (( _sm_sel > 0 && _sm_sel <= ${#_sm_cands} && ! _sm_dismissed )); then
        BUFFER="${_sm_cands[$_sm_sel]}"
        CURSOR=${#BUFFER}
    fi
    POSTDISPLAY=""
    _sm_sel=0
    _sm_cands=()
    region_highlight=( "${(@)region_highlight:#*memo=smart-ghost*}" )
    zle .accept-line
}

# Ctrl+G / Esc 2x: Dismiss live suggestion list
_sm_dismiss() {
    _sm_dismissed=1
    _sm_sel=0
    POSTDISPLAY=""
    region_highlight=( "${(@)region_highlight:#*memo=smart-ghost*}" )
}

# Ctrl+R: Interactive fuzzy search over ALL personal commands ranked by frecency
_sm_fzf_history() {
    if ! command -v fzf >/dev/null 2>&1; then
        zle history-incremental-search-backward
        return
    fi
    POSTDISPLAY=""
    region_highlight=( "${(@)region_highlight:#*memo=smart-ghost*}" )
    local -a rows=()
    local cmd cnt ts score selected
    local now=${EPOCHSECONDS:-0}
    for cmd in "${(@k)_sm_cnt}"; do
        cnt=${_sm_cnt[$cmd]:-1}
        ts=${_sm_ts[$cmd]:-0}
        score=$(( cnt * 1000 + (now - ts < 86400 ? 300 : 0) ))
        rows+=( "${(l:10::0:)score}"$'\t'"×${(r:4:)cnt}  $cmd" )
    done
    selected=$(
        print -rl -- "${(@On)rows}" \
        | sed 's/^[0-9]*\t//' \
        | fzf --height=45% --layout=reverse --border --prompt='smart history ❯ ' --query="$LBUFFER" \
        | sed 's/^×[0-9]*[[:space:]]*//'
    )
    if [[ -n "$selected" ]]; then
        BUFFER="$selected"
        CURSOR=${#BUFFER}
        _sm_sel=0
        _sm_last_buf=""
        _sm_dismissed=0
    fi
    zle reset-prompt
}

# -----------------------------------------------------------------------------
# Register Widgets, Hooks, & Bindings
# -----------------------------------------------------------------------------
zle -N self-insert           _sm_self_insert
zle -N backward-delete-char  _sm_backward_delete
zle -N _sm_accept_or_right
zle -N _sm_accept_word
zle -N _sm_tab
zle -N _sm_shift_tab
zle -N _sm_down
zle -N _sm_up
zle -N _sm_accept_line
zle -N _sm_dismiss
zle -N _sm_fzf_history

add-zle-hook-widget line-init       _sm_line_init
add-zle-hook-widget line-pre-redraw _sm_line_pre_redraw
add-zle-hook-widget line-finish     _sm_line_finish

() {
    local _sm_btab="${terminfo[kcbt]:-$'\e[Z'}"
    bindkey '^[[C'    _sm_accept_or_right
    bindkey '^[OC'    _sm_accept_or_right
    bindkey '^[[1;5C' _sm_accept_word     # Ctrl+→
    bindkey '^[[1;3C' _sm_accept_word     # Alt+→
    bindkey '^F'      _sm_accept_word     # Ctrl+F (easy on phone keyboard!)
    bindkey '\t'      _sm_tab
    bindkey "$_sm_btab" _sm_shift_tab
    bindkey '^[[B'    _sm_down
    bindkey '^[OB'    _sm_down
    bindkey '^[[A'    _sm_up
    bindkey '^[OA'    _sm_up
    bindkey '^M'      _sm_accept_line
    bindkey '^J'      _sm_accept_line
    bindkey '^R'      _sm_fzf_history
    bindkey '^G'      _sm_dismiss         # Ctrl+G dismisses popup cleanly
    bindkey '\e\e'    _sm_dismiss         # Double-Esc dismisses popup cleanly
}

# Load personal database (auto-seed from history on very first run)
if [[ ! -r "$_SM_DB" ]]; then
    smart-sync --quiet
else
    _sm_load_db
fi
