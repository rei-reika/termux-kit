# =============================================================================
# zsh-smart-suggest — Personalized Frecency & Continuation Predictor for Zsh
# =============================================================================
# Pure Zsh, zero forks per keystroke (<2ms), self-learning from YOUR executions.
#
# Features:
#   - Tier 1: YOUR personal execution history (Frecency = frequency × recency + folder boost)
#   - Tier 2: YOUR personal 2-word continuation stems (`next`, e.g. `git commit`, `pkg install`)
#   - Tier 3: YOUR personal substring matches (`match`)
#   - Tier 4: Curated global high-probability command dictionary (`global` fallback)
#   - Incremental auto-sync from ~/.bash_history on new session startup
#   - Cross-tab live sync via zstat mtime (auto-reloads & safe-merges across tabs)
#   - Multi-line POSTDISPLAY renderer (zero zle -M cursor-climbing bugs!)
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
#   smart-sync        Full re-sync from .zsh_history & .bash_history
# =============================================================================

zmodload -F zsh/datetime p:EPOCHSECONDS 2>/dev/null || true
zmodload -F zsh/stat b:zstat 2>/dev/null || true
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

# --- Storage & Plugin Paths ---
typeset -g  _SM_PLUGIN_DIR="${${(%):-%x}:A:h}"
typeset -g  _SM_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/zsh-smart"
typeset -g  _SM_DB="$_SM_DIR/freq.tsv"
typeset -g  _SM_STATE="$_SM_DIR/sync.state"
typeset -gi _SM_MAX_SHOW=${SMART_SUGGEST_MAX:-5}
typeset -gi _SM_USE_GLOBAL=${SMART_SUGGEST_GLOBAL:-1}
typeset -g  _SM_DB_MTIME=""
typeset -gi _SM_BASH_LINES=0

# Personal in-memory tables
typeset -gA _sm_cnt=()
typeset -gA _sm_ts=()
typeset -gA _sm_cwd=()
typeset -gA _sm_stem_cnt=()
typeset -gA _sm_stem_ts=()
typeset -gA _sm_stem_maxfull=()

# Curated global dictionary (command -> base priority 1..99)
typeset -gA _sm_global=()

# Live UI state
typeset -ga _sm_cands=()
typeset -ga _sm_meta=()
typeset -gi _sm_sel=0
typeset -g  _sm_last_buf=""
typeset -gi _sm_dismissed=0
typeset -g  _sm_pending_cmd=""
typeset -g  _sm_pending_cwd=""

# -----------------------------------------------------------------------------
# Helpers: File mtime & Sync State
# -----------------------------------------------------------------------------
_sm_file_mtime() {
    local f="$1"
    [[ -r "$f" ]] || { REPLY=""; return 1; }
    if (( $+builtins[zstat] )); then
        local -a st
        zstat -A st +mtime "$f" 2>/dev/null && { REPLY="${st[1]}"; return 0; }
    fi
    REPLY="$(stat -c %Y "$f" 2>/dev/null || echo "")"
}

_sm_load_state() {
    _SM_BASH_LINES=0
    [[ -r "$_SM_STATE" ]] || return 0
    local line
    while IFS= read -r line; do
        case "$line" in
            bash_lines=*)
                local v="${line#bash_lines=}"
                [[ "$v" == <-> ]] && _SM_BASH_LINES=$v
                ;;
        esac
    done < "$_SM_STATE"
}

_sm_save_state() {
    mkdir -p "$_SM_DIR" 2>/dev/null || return 1
    print -r -- "bash_lines=${_SM_BASH_LINES}" >| "$_SM_STATE"
}

# -----------------------------------------------------------------------------
# Global Dictionary Loader (fast pure Zsh, ~3ms)
# -----------------------------------------------------------------------------
_sm_load_global() {
    _sm_global=()
    (( _SM_USE_GLOBAL )) || return 0

    local -a dict_files=(
        "$_SM_PLUGIN_DIR/global-commands.txt"
        "${XDG_CONFIG_HOME:-$HOME/.config}/termux-kit/custom-commands.txt"
    )
    local df line prio cmd
    for df in "${dict_files[@]}"; do
        [[ -r "$df" ]] || continue
        while IFS= read -r line; do
            [[ -z "$line" || "$line" == \#* ]] && continue
            if [[ "$line" == *$'\t'* ]]; then
                prio="${line%%$'\t'*}"
                cmd="${line#*$'\t'}"
                [[ "$prio" != <-> ]] && prio=70
            else
                prio=75
                cmd="$line"
            fi
            cmd="${cmd#"${cmd%%[![:space:]]*}"}"
            cmd="${cmd%"${cmd##*[![:space:]]}"}"
            (( ${#cmd} < 2 )) && continue
            _sm_global[$cmd]=$prio
        done < "$df"
    done
}

# -----------------------------------------------------------------------------
# Persistence: Load / Save / Record / Cross-Tab Sync / Incremental Auto-Sync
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

    if [[ ! -r "$_SM_DB" ]]; then
        _SM_DB_MTIME=""
        return 0
    fi

    local cnt ts dir cmd
    while IFS=$'\x1f' read -r cnt ts dir cmd; do
        [[ -z "$cmd" || "$cnt" != <-> ]] && continue
        _sm_cnt[$cmd]=$cnt
        _sm_ts[$cmd]=$ts
        [[ -n "$dir" && "$dir" != "-" ]] && _sm_cwd[$cmd]="$dir"
        _sm_update_stem "$cmd" "$cnt" "$ts"
    done < "$_SM_DB"

    local REPLY=""
    _sm_file_mtime "$_SM_DB"
    _SM_DB_MTIME="$REPLY"
}

_sm_check_reload() {
    [[ -r "$_SM_DB" ]] || return 0
    local REPLY=""
    _sm_file_mtime "$_SM_DB"
    if [[ -n "$REPLY" && "$REPLY" != "$_SM_DB_MTIME" ]]; then
        _sm_load_db
        _sm_last_buf=""
    fi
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

    local REPLY=""
    _sm_file_mtime "$_SM_DB"
    _SM_DB_MTIME="$REPLY"
}

_sm_record_exec() {
    local cmd="$1" dir="$2" ts="${3:-$EPOCHSECONDS}"
    cmd="${cmd#"${cmd%%[![:space:]]*}"}"
    cmd="${cmd%"${cmd##*[![:space:]]}"}"
    (( ${#cmd} < 3 )) && return 0
    [[ "$cmd" == *$'\n'* || "$cmd" == *$'\x1f'* ]] && return 0
    [[ "$cmd" == (exit|clear|cls|smart-forget*) ]] && return 0

    # Safe cross-tab merge: reload latest disk state first if another tab wrote to DB
    _sm_check_reload

    _sm_cnt[$cmd]=$(( ${_sm_cnt[$cmd]:-0} + 1 ))
    _sm_ts[$cmd]=$ts
    [[ -n "$dir" ]] && _sm_cwd[$cmd]="$dir"
    _sm_update_stem "$cmd" 1 "$ts"
    _sm_save_db
}

# Incremental auto-sync on new session startup: absorbs newly appended ~/.bash_history lines
# without resetting existing personal counts or directory affinity (`here`).
_sm_auto_sync_incremental() {
    _sm_load_state
    local bh="$HOME/.bash_history"
    [[ -r "$bh" ]] || return 0

    local -i total=0
    local -i added=0
    local now=${EPOCHSECONDS:-$(date +%s)}
    local line cmd

    # Count total lines fast using pure Zsh read
    local -a all_lines=( "${(@f)$(< "$bh")}" )
    total=${#all_lines}

    if (( total == _SM_BASH_LINES )); then
        return 0
    fi

    # If file shrank/rotated, reset watermark safely without duplicating existing entries
    local -i start_idx=1
    if (( total > _SM_BASH_LINES && _SM_BASH_LINES > 0 )); then
        start_idx=$(( _SM_BASH_LINES + 1 ))
    elif (( total < _SM_BASH_LINES )); then
        start_idx=1
    fi

    local -i i
    for (( i = start_idx; i <= total; i++ )); do
        line="${all_lines[$i]}"
        [[ "$line" == \#* ]] && continue
        cmd="${line#"${line%%[![:space:]]*}"}"
        cmd="${cmd%"${cmd##*[![:space:]]}"}"
        (( ${#cmd} < 3 )) && continue
        [[ "$cmd" == *$'\x1f'* || "$cmd" == (exit|clear|cls) ]] && continue

        # On rotation fallback, only add commands not yet known
        if (( total < _SM_BASH_LINES )) && [[ -n "${_sm_cnt[$cmd]}" ]]; then
            continue
        fi
        _sm_cnt[$cmd]=$(( ${_sm_cnt[$cmd]:-0} + 1 ))
        (( now > ${_sm_ts[$cmd]:-0} )) && _sm_ts[$cmd]=$now
        _sm_update_stem "$cmd" 1 "$now"
        (( added++ ))
    done

    _SM_BASH_LINES=$total
    _sm_save_state
    (( added > 0 )) && _sm_save_db
}

# Full re-sync from existing .bash_history and .zsh_history (idempotent)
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
            (( idx++ ))
            [[ "$line" == \#* ]] && continue
            cmd="${line#"${line%%[![:space:]]*}"}"
            cmd="${cmd%"${cmd##*[![:space:]]}"}"
            (( ${#cmd} < 3 )) && continue
            [[ "$cmd" == *$'\x1f'* || "$cmd" == (exit|clear|cls) ]] && continue
            ts=$(( now - 86400 * 7 + idx * 10 ))
            _sm_cnt[$cmd]=$(( ${_sm_cnt[$cmd]:-0} + 1 ))
            (( ts > ${_sm_ts[$cmd]:-0} )) && _sm_ts[$cmd]=$ts
            _sm_update_stem "$cmd" 1 "$ts"
        done < "$HOME/.bash_history"
        _SM_BASH_LINES=$idx
    else
        _SM_BASH_LINES=0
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
    _sm_save_state
    [[ -o interactive ]] && [[ "$1" != "--quiet" ]] && \
        print -P "%F{51}✓%f Personalized model synced: %B${#_sm_cnt}%b personal + %B${#_sm_global}%b global commands."
}

smart-stats() {
    emulate -L zsh
    _sm_check_reload
    local -a rows=()
    local cmd
    for cmd in "${(@k)_sm_cnt}"; do
        rows+=( "${(l:8::0:)_sm_cnt[$cmd]}"$'\t'"$cmd" )
    done
    print -P "%F{51}── Top Personalized Commands (${#_sm_cnt} personal, ${#_sm_global} global) ──%f"
    local r cnt c
    local -i i=0
    for r in "${(@On)rows}"; do
        (( ++i > 15 )) && break
        cnt=$(( 10#${r%%$'\t'*} ))
        c="${r#*$'\t'}"
        print -P "  %F{177}${(l:3:)i}.%f %F{51}${_SM_TIMES}${(r:4:)cnt}%f $c"
    done
}

smart-forget() {
    emulate -L zsh
    local target="$*"
    if [[ -z "$target" ]]; then
        print "Usage: smart-forget <exact command>"
        return 1
    fi
    _sm_check_reload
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
# Self-Learning + Cross-Tab Reload Hooks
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
    else
        # Lightweight cross-tab mtime check so other tabs' commands show up immediately
        _sm_check_reload
    fi
}

add-zsh-hook preexec _sm_preexec
add-zsh-hook precmd _sm_precmd

# -----------------------------------------------------------------------------
# Pure-Zsh 4-Tier Scoring Engine: Personal Frecency -> Stems -> Substring -> Global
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
    local cmd cnt ts age rec_bonus cwd_bonus score tag prio

    # Tier 1: Exact prefix matches from YOUR personal command history (score >= 1040)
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

    # Tier 2: High-probability 2-word continuation stems from YOUR history (only multi-arg stems)
    local -a stem_matched=( "${(@k)_sm_stem_cnt[(I)${pat}*]}" )
    for cmd in "${stem_matched[@]}"; do
        [[ "$cmd" == "$buf" || -n "${seen[$cmd]}" ]] && continue
        cnt=${_sm_stem_cnt[$cmd]:-1}
        (( cnt < 2 || cnt <= ${_sm_stem_maxfull[$cmd]:-0} )) && continue
        ts=${_sm_stem_ts[$cmd]:-0}
        age=$(( now - ts ))
        rec_bonus=$(( age < 86400 ? 200 : 60 ))
        score=$(( cnt * 920 + rec_bonus ))
        scored+=( "${(l:12::0:)score}"$'\t'"${_SM_TIMES}${cnt} next"$'\t'"$cmd" )
        seen[$cmd]=1
    done

    # Tier 3: Substring matches from YOUR personal history (when >=3 chars and <3 prefix hits)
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

    # Tier 4: Curated global high-probability commands (ONLY fills remaining slots below personal!)
    if (( _SM_USE_GLOBAL && ${#_sm_global} > 0 && ${#scored} < _SM_MAX_SHOW )); then
        local -a g_matched=( "${(@k)_sm_global[(I)${pat}*]}" )
        for cmd in "${g_matched[@]}"; do
            [[ "$cmd" == "$buf" || -n "${seen[$cmd]}" ]] && continue
            prio=${_sm_global[$cmd]:-70}
            # Max global score is 199 — ALWAYS strictly below Tier 1/2/3 personal matches!
            score=$(( 100 + prio ))
            scored+=( "${(l:12::0:)score}"$'\t'"global"$'\t'"$cmd" )
            seen[$cmd]=1
        done

        # Global substring fallback only if still empty and >=3 chars typed
        if (( ${#scored} == 0 && ${#buf} >= 3 )); then
            local -a g_sub=( "${(@k)_sm_global[(I)*${pat}*]}" )
            for cmd in "${g_sub[@]}"; do
                [[ "$cmd" == "$buf" || -n "${seen[$cmd]}" ]] && continue
                prio=${_sm_global[$cmd]:-70}
                score=$(( prio ))
                scored+=( "${(l:12::0:)score}"$'\t'"global"$'\t'"$cmd" )
                seen[$cmd]=1
            done
        fi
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
    region_highlight=( "${(@)region_highlight:#*memo=smart-ghost*}" )

    if (( _sm_dismissed )) || [[ -z "$BUFFER" ]]; then
        POSTDISPLAY=""
        return 0
    fi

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

    if (( CURSOR == ${#BUFFER} )) && [[ "$top" == "$BUFFER"* && "$top" != "$BUFFER" ]]; then
        ghost="${top#$BUFFER}"
    fi

    local -i maxw=$(( ${COLUMNS:-80} - 2 ))
    (( maxw < 24 )) && maxw=24
    local -i max_rows=$(( ${LINES:-24} - 5 ))
    (( max_rows < 1 )) && max_rows=1
    (( max_rows > ${#_sm_cands} )) && max_rows=${#_sm_cands}

    local out="$ghost"
    local -i base=${#BUFFER}
    local -i pos=$(( base + ${#ghost} ))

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
            region_highlight+=( "$line_start $(( line_start + 1 )) fg=51,bold memo=smart-ghost" )
            if [[ -n "$meta" ]]; then
                meta_start=$(( line_end - ${#meta} ))
                region_highlight+=( "$(( line_start + 1 )) $meta_start fg=255,bold memo=smart-ghost" )
                region_highlight+=( "$meta_start $line_end fg=44 memo=smart-ghost" )
            else
                region_highlight+=( "$(( line_start + 1 )) $line_end fg=255,bold memo=smart-ghost" )
            fi
        else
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
# Editor-Grade Intuitive Keybinding Widgets
# -----------------------------------------------------------------------------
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
    if (( ! $+functions[compdef] )); then
        mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}/zsh" 2>/dev/null
        autoload -Uz compinit
        compinit -u -C -d "${XDG_CACHE_HOME:-$HOME/.cache}/zsh/compdump"
    fi
    zle expand-or-complete
}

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

_sm_dismiss() {
    _sm_dismissed=1
    _sm_sel=0
    POSTDISPLAY=""
    region_highlight=( "${(@)region_highlight:#*memo=smart-ghost*}" )
}

_sm_fzf_history() {
    if ! command -v fzf >/dev/null 2>&1; then
        zle history-incremental-search-backward
        return
    fi
    POSTDISPLAY=""
    region_highlight=( "${(@)region_highlight:#*memo=smart-ghost*}" )
    _sm_check_reload
    local -a rows=()
    local cmd cnt ts score selected
    local now=${EPOCHSECONDS:-0}
    for cmd in "${(@k)_sm_cnt}"; do
        cnt=${_sm_cnt[$cmd]:-1}
        ts=${_sm_ts[$cmd]:-0}
        score=$(( cnt * 1000 + (now - ts < 86400 ? 300 : 0) ))
        rows+=( "${(l:10::0:)score}"$'\t'"${_SM_TIMES}${(r:4:)cnt}  $cmd" )
    done
    selected=$(
        print -rl -- "${(@On)rows}" \
        | sed 's/^[0-9]*\t//' \
        | fzf --height=45% --layout=reverse --border --prompt='smart history ❯ ' --query="$LBUFFER" \
        | sed "s/^${_SM_TIMES}[0-9]*[[:space:]]*//"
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
    bindkey '^[[1;5C' _sm_accept_word
    bindkey '^[[1;3C' _sm_accept_word
    bindkey '^F'      _sm_accept_word
    bindkey '\t'      _sm_tab
    bindkey "$_sm_btab" _sm_shift_tab
    bindkey '^[[B'    _sm_down
    bindkey '^[OB'    _sm_down
    bindkey '^[[A'    _sm_up
    bindkey '^[OA'    _sm_up
    bindkey '^M'      _sm_accept_line
    bindkey '^J'      _sm_accept_line
    bindkey '^R'      _sm_fzf_history
    bindkey '^G'      _sm_dismiss
    bindkey '\e\e'    _sm_dismiss
}

# -----------------------------------------------------------------------------
# Startup: Load Global Dictionary + Personal DB + Incremental Auto-Sync
# -----------------------------------------------------------------------------
_sm_load_global
if [[ ! -r "$_SM_DB" ]]; then
    smart-sync --quiet
else
    _sm_load_db
    _sm_auto_sync_incremental
fi
