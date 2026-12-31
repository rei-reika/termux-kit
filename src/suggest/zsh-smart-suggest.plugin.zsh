# =============================================================================
# zsh-smart-suggest (v2.0.0) — Context-Aware Frecency & Workflow Predictor
# =============================================================================
# Pure Zsh, zero forks per keystroke (<2ms), 100% local & self-learning.
#
# Ranking Tiers:
#   1. Personal Frecency (`×N`, `×N here`) + Workflow Chain Boost (`flow`)
#   2. Personal Next-Word Stems (`×N next`, e.g. `git commit`, `pkg install`)
#   3. Context-Aware Project Commands (`proj`: package.json, Makefile, Python, Rust, Docker, Go)
#   4. Personal Fuzzy Multi-Word / Substring Matches (`×N match`, e.g. `dock log`)
#   5. Curated Global Command Dictionary (`global`)
#
# Security & Safety:
#   - Anti-Secret Leak: automatically ignores commands containing API keys, tokens, passwords
#   - Danger Guard: destructive commands (`rm -rf`, `git reset --hard`, `git push -f`, etc.)
#     are tagged `⚠ danger`, deprioritized, and NEVER auto-ghosted at #1!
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
    typeset -g _SM_WARN="⚠"
else
    typeset -g _SM_ARROW=">"
    typeset -g _SM_TIMES="x"
    typeset -g _SM_ELLIP="~"
    typeset -g _SM_WARN="!"
fi

# --- Storage & Plugin Paths ---
typeset -g  _SM_PLUGIN_DIR="${${(%):-%x}:A:h}"
typeset -g  _SM_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/zsh-smart"
typeset -g  _SM_DB="$_SM_DIR/freq.tsv"
typeset -g  _SM_CHAINS_DB="$_SM_DIR/chains.tsv"
typeset -g  _SM_STATE="$_SM_DIR/sync.state"
typeset -gi _SM_MAX_SHOW=${SMART_SUGGEST_MAX:-5}
typeset -gi _SM_USE_GLOBAL=${SMART_SUGGEST_GLOBAL:-1}
typeset -gi _SM_USE_PROJECT=${SMART_SUGGEST_PROJECT:-1}
typeset -g  _SM_DB_MTIME=""
typeset -gi _SM_BASH_LINES=0

# Personal in-memory tables
typeset -gA _sm_cnt=()
typeset -gA _sm_ts=()
typeset -gA _sm_cwd=()
typeset -gA _sm_stem_cnt=()
typeset -gA _sm_stem_ts=()
typeset -gA _sm_stem_maxfull=()

# Markov workflow transition table: "prev\x1enext" -> count
typeset -gA _sm_chain=()
typeset -g  _sm_last_exec=""

# Context-aware project commands cache (recomputed only on chpwd / startup)
typeset -gA _sm_proj=()
typeset -g  _sm_proj_dir=""

# Curated global dictionary (command -> base priority 1..99)
typeset -gA _sm_global=()

# Live UI state
typeset -ga _sm_cands=()
typeset -ga _sm_meta=()
typeset -ga _sm_danger=()
typeset -gi _sm_sel=0
typeset -g  _sm_last_buf=""
typeset -gi _sm_dismissed=0
typeset -g  _sm_pending_cmd=""
typeset -g  _sm_pending_cwd=""

# -----------------------------------------------------------------------------
# Security & Safety Filters
# -----------------------------------------------------------------------------

# Anti-Secret Leak: returns 0 (true) if command appears to contain credentials/tokens
_sm_is_secret() {
    local c="$1"
    # Common env secret assignments (case-insensitive via (#i) in extendedglob or regex)
    local lc="${c:l}"
    if [[ "$lc" == *(api_key|apikey|access_token|auth_token|secret_key|private_key|password|passwd|client_secret|bearer\ )* ]]; then
        return 0
    fi
    # High-confidence token prefixes (GitHub, OpenAI/Anthropic, Google, AWS, Slack, Stripe, JWT)
    if [[ "$c" == *(ghp_|gho_|ghu_|github_pat_|sk-[A-Za-z0-9]|AIza[0-9A-Za-z]|AKIA[0-9A-Z]|xoxb-|xoxp-|sk_live_|rk_live_|eyJhbGciOi)* ]]; then
        return 0
    fi
    # Inline URL credentials (https://user:pass@host) or sshpass / mysql -p<pass>
    if [[ "$c" == *://*:*@* || "$lc" == *sshpass\ -p* || "$lc" == *mysql*-p[^[:space:]]* ]]; then
        return 0
    fi
    return 1
}

# Safety Guard: returns 0 (true) if command is high-risk / destructive
_sm_is_dangerous() {
    local c="$1"
    local lc="${c:l}"
    # Destructive rm patterns
    if [[ "$lc" == *rm\ * && ( "$lc" == *\ -rf\ * || "$lc" == *\ -fr\ * || "$lc" == *\ -r\ * && "$lc" == *\ -f\ * ) ]]; then
        if [[ "$lc" == *\ / || "$lc" == *\ /\ * || "$lc" == *\ ~* || "$lc" == *\ \** || "$lc" == *\ . || "$lc" == *\ ./ || "$lc" == *\ ..* ]]; then
            return 0
        fi
    fi
    # Destructive Git, Disk, Permission, Power & Fork-bomb patterns
    if [[ "$lc" == *git\ reset\ --hard* \
       || "$lc" == *git\ push\ --force* \
       || "$lc" == *git\ push\ -f\ * \
       || "$lc" == *git\ push\ -f \
       || "$lc" == *git\ clean\ -f* \
       || "$lc" == *dd\ if=* \
       || "$lc" == *mkfs.* \
       || "$lc" == *chmod\ -r\ 777* \
       || "$lc" == *">\ /dev/sd"* \
       || "$lc" == *kill\ -9\ -1* \
       || "$lc" == *":(){"* \
       || "$lc" == (shutdown|reboot|poweroff|halt)* ]]; then
        return 0
    fi
    return 1
}

# -----------------------------------------------------------------------------
# Context-Aware Project Scanner (Pure Zsh, runs only on chpwd — 0ms per key!)
# -----------------------------------------------------------------------------
_sm_scan_project() {
    (( _SM_USE_PROJECT )) || { _sm_proj=(); return 0; }
    [[ "$PWD" == "$_sm_proj_dir" ]] && return 0
    _sm_proj_dir="$PWD"
    _sm_proj=()

    local line

    # 1. Node.js / JS / TS: parse "scripts" from package.json in pure Zsh
    if [[ -r "package.json" ]]; then
        local pm="npm run"
        if [[ -f "pnpm-lock.yaml" ]]; then
            pm="pnpm"
        elif [[ -f "bun.lock" || -f "bun.lockb" ]]; then
            pm="bun run"
        elif [[ -f "yarn.lock" ]]; then
            pm="yarn"
        fi
        local in_scripts=0 name
        while IFS= read -r line; do
            if (( ! in_scripts )); then
                if [[ "$line" == *'"scripts"'*'{'* ]]; then
                    in_scripts=1
                fi
                continue
            fi
            if [[ "$line" == *'}'* ]]; then
                break
            fi
            if [[ "$line" =~ '^[[:space:]]*"([^"]+)"[[:space:]]*:' ]]; then
                name="$match[1]"
                [[ -n "$name" && "$name" != //* ]] || continue
                if [[ "$pm" == "npm run" && ( "$name" == "test" || "$name" == "start" ) ]]; then
                    _sm_proj["npm ${name}"]=560
                else
                    _sm_proj["${pm} ${name}"]=560
                fi
            fi
        done < "package.json"
        _sm_proj["${pm%% *} install"]=510
    fi

    # 2. Makefile targets
    if [[ -r "Makefile" || -r "makefile" ]]; then
        local mf="Makefile"
        [[ -r "makefile" && ! -r "Makefile" ]] && mf="makefile"
        local tgt
        while IFS= read -r line; do
            if [[ "$line" =~ '^([A-Za-z0-9][A-Za-z0-9_.-]*)[[:space:]]*:([^=]|$)' ]]; then
                tgt="$match[1]"
                [[ "$tgt" == (.PHONY|.DEFAULT|.SUFFIXES|.SILENT|all) ]] && continue
                _sm_proj["make ${tgt}"]=550
            fi
        done < "$mf"
    fi

    # 3. justfile targets
    if [[ -r "justfile" || -r "Justfile" ]]; then
        local jf="justfile"
        [[ -r "Justfile" && ! -r "justfile" ]] && jf="Justfile"
        local jtgt
        while IFS= read -r line; do
            if [[ "$line" =~ '^([A-Za-z0-9][A-Za-z0-9_-]*)([[:space:]][^:=]*)?:' ]]; then
                jtgt="$match[1]"
                _sm_proj["just ${jtgt}"]=550
            fi
        done < "$jf"
    fi

    # 4. Python project (.venv / venv / pyproject.toml / requirements.txt)
    if [[ -f ".venv/bin/activate" ]]; then
        _sm_proj["source .venv/bin/activate"]=570
    elif [[ -f "venv/bin/activate" ]]; then
        _sm_proj["source venv/bin/activate"]=570
    fi
    if [[ -f "pyproject.toml" || -f "requirements.txt" || -f "pytest.ini" ]]; then
        _sm_proj["pytest -q"]=540
        [[ -f "requirements.txt" ]] && _sm_proj["pip install -r requirements.txt"]=530
        [[ -f "uv.lock" ]] && _sm_proj["uv run"]=545
    fi

    # 5. Rust (Cargo.toml)
    if [[ -f "Cargo.toml" ]]; then
        _sm_proj["cargo run"]=560
        _sm_proj["cargo test"]=550
        _sm_proj["cargo build --release"]=540
        _sm_proj["cargo clippy"]=530
    fi

    # 6. Go (go.mod)
    if [[ -f "go.mod" ]]; then
        _sm_proj["go run ."]=560
        _sm_proj["go test ./..."]=550
        _sm_proj["go build ./..."]=540
    fi

    # 7. Docker Compose
    if [[ -f "docker-compose.yml" || -f "docker-compose.yaml" || -f "compose.yml" || -f "compose.yaml" ]]; then
        _sm_proj["docker compose up -d"]=555
        _sm_proj["docker compose logs -f"]=545
        _sm_proj["docker compose down"]=535
    fi
}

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
# Global Dictionary Loader
# -----------------------------------------------------------------------------
_sm_load_global() {
    _sm_global=()
    (( _SM_USE_GLOBAL )) || return 0

    local -a dict_files=(
        "$_SM_PLUGIN_DIR/global-commands.txt"
        "${XDG_CONFIG_HOME:-$HOME/.config}/terminal-kit/custom-commands.txt"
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
# Persistence: Personal DB + Workflow Chains DB + Incremental Auto-Sync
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

_sm_load_chains() {
    _sm_chain=()
    [[ -r "$_SM_CHAINS_DB" ]] || return 0
    local cnt prev nxt
    while IFS=$'\x1f' read -r cnt prev nxt; do
        [[ -z "$prev" || -z "$nxt" || "$cnt" != <-> ]] && continue
        _sm_chain["${prev}"$'\x1e'"${nxt}"]=$cnt
    done < "$_SM_CHAINS_DB"
}

_sm_save_chains() {
    mkdir -p "$_SM_DIR" 2>/dev/null || return 1
    local tmp="$_SM_CHAINS_DB.tmp.$$"
    local k prev nxt
    {
        for k in "${(@k)_sm_chain}"; do
            prev="${k%%$'\x1e'*}"
            nxt="${k#*$'\x1e'}"
            [[ "$prev" == *$'\n'* || "$nxt" == *$'\n'* ]] && continue
            print -r -- "${_sm_chain[$k]}"$'\x1f'"$prev"$'\x1f'"$nxt"
        done
    } >| "$tmp" && mv -f "$tmp" "$_SM_CHAINS_DB"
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
        _sm_is_secret "$cmd" && continue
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
        _sm_load_chains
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
    [[ "$cmd" == *$'\n'* || "$cmd" == *$'\x1f'* || "$cmd" == *$'\x1e'* ]] && return 0
    [[ "$cmd" == (exit|clear|cls|smart-forget*) ]] && return 0
    # Anti-Secret Leak: NEVER store credentials/API keys/tokens!
    _sm_is_secret "$cmd" && return 0

    _sm_check_reload

    _sm_cnt[$cmd]=$(( ${_sm_cnt[$cmd]:-0} + 1 ))
    _sm_ts[$cmd]=$ts
    [[ -n "$dir" ]] && _sm_cwd[$cmd]="$dir"
    _sm_update_stem "$cmd" 1 "$ts"
    _sm_save_db

    # Record Markov workflow transition (prev_cmd -> cmd)
    if [[ -n "$_sm_last_exec" && "$_sm_last_exec" != "$cmd" ]]; then
        local ckey="${_sm_last_exec}"$'\x1e'"${cmd}"
        _sm_chain[$ckey]=$(( ${_sm_chain[$ckey]:-0} + 1 ))
        _sm_save_chains
    fi
    _sm_last_exec="$cmd"
}

_sm_auto_sync_incremental() {
    _sm_load_state
    local bh="$HOME/.bash_history"
    [[ -r "$bh" ]] || return 0

    local -i total=0 added=0
    local now=${EPOCHSECONDS:-$(date +%s)}
    local line cmd

    local -a all_lines=( "${(@f)$(< "$bh")}" )
    total=${#all_lines}
    (( total == _SM_BASH_LINES )) && return 0

    local -i start_idx=1
    (( total > _SM_BASH_LINES && _SM_BASH_LINES > 0 )) && start_idx=$(( _SM_BASH_LINES + 1 ))

    local -i i
    for (( i = start_idx; i <= total; i++ )); do
        line="${all_lines[$i]}"
        [[ "$line" == \#* ]] && continue
        cmd="${line#"${line%%[![:space:]]*}"}"
        cmd="${cmd%"${cmd##*[![:space:]]}"}"
        (( ${#cmd} < 3 )) && continue
        [[ "$cmd" == *$'\x1f'* || "$cmd" == (exit|clear|cls) ]] && continue
        _sm_is_secret "$cmd" && continue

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
    local line cmd ts prev_cmd=""

    if [[ -r "$HOME/.bash_history" ]]; then
        while IFS= read -r line; do
            (( idx++ ))
            [[ "$line" == \#* ]] && continue
            cmd="${line#"${line%%[![:space:]]*}"}"
            cmd="${cmd%"${cmd##*[![:space:]]}"}"
            (( ${#cmd} < 3 )) && continue
            [[ "$cmd" == *$'\x1f'* || "$cmd" == (exit|clear|cls) ]] && continue
            _sm_is_secret "$cmd" && continue
            ts=$(( now - 86400 * 7 + idx * 10 ))
            _sm_cnt[$cmd]=$(( ${_sm_cnt[$cmd]:-0} + 1 ))
            (( ts > ${_sm_ts[$cmd]:-0} )) && _sm_ts[$cmd]=$ts
            _sm_update_stem "$cmd" 1 "$ts"
            if [[ -n "$prev_cmd" && "$prev_cmd" != "$cmd" ]]; then
                local ck="${prev_cmd}"$'\x1e'"${cmd}"
                _sm_chain[$ck]=$(( ${_sm_chain[$ck]:-0} + 1 ))
            fi
            prev_cmd="$cmd"
        done < "$HOME/.bash_history"
        _SM_BASH_LINES=$idx
    else
        _SM_BASH_LINES=0
    fi

    prev_cmd=""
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
            _sm_is_secret "$cmd" && continue
            _sm_cnt[$cmd]=$(( ${_sm_cnt[$cmd]:-0} + 1 ))
            (( ts > ${_sm_ts[$cmd]:-0} )) && _sm_ts[$cmd]=$ts
            _sm_update_stem "$cmd" 1 "$ts"
            if [[ -n "$prev_cmd" && "$prev_cmd" != "$cmd" ]]; then
                local ck="${prev_cmd}"$'\x1e'"${cmd}"
                _sm_chain[$ck]=$(( ${_sm_chain[$ck]:-0} + 1 ))
            fi
            prev_cmd="$cmd"
        done < "$HOME/.zsh_history"
    fi

    _sm_save_db
    _sm_save_chains
    _sm_save_state
    [[ -o interactive ]] && [[ "$1" != "--quiet" ]] && \
        print -P "%F{51}✓%f Synced: %B${#_sm_cnt}%b personal + %B${#_sm_proj}%b project + %B${#_sm_global}%b global commands."
}

smart-stats() {
    emulate -L zsh
    _sm_check_reload
    local -a rows=()
    local cmd
    for cmd in "${(@k)_sm_cnt}"; do
        rows+=( "${(l:8::0:)_sm_cnt[$cmd]}"$'\t'"$cmd" )
    done
    print -P "%F{51}── Top Personalized Commands (${#_sm_cnt} personal, ${#_sm_proj} project, ${#_sm_global} global) ──%f"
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
# Hooks: Self-Learning, Cross-Tab Sync, & Project Context Scan on chpwd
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
        _sm_check_reload
    fi
}

_sm_chpwd() {
    _sm_scan_project
    _sm_last_buf=""
}

add-zsh-hook preexec _sm_preexec
add-zsh-hook precmd  _sm_precmd
add-zsh-hook chpwd   _sm_chpwd

# -----------------------------------------------------------------------------
# Pure-Zsh 5-Tier Scoring Engine:
#   1. Personal Frecency + Workflow Chain Boost (`×N`, `here`, `flow`)
#   2. Personal 2-Word Stems (`×N next`)
#   3. Context-Aware Project Commands (`proj`)
#   4. Personal Multi-Word Fuzzy / Substring Matches (`×N match`)
#   5. Curated Global Command Dictionary (`global`)
#   + Safety Guard (`⚠ danger` tag & deprioritization)
# -----------------------------------------------------------------------------
_sm_compute() {
    local buf="$1"
    _sm_cands=()
    _sm_meta=()
    _sm_danger=()

    [[ -z "$buf" ]] && return 0

    local now=${EPOCHSECONDS:-0}
    local curdir="$PWD"
    local pat="${(b)buf}"
    local -a scored=()
    local -A seen=()
    local cmd cnt ts age rec_bonus cwd_bonus flow_bonus score tag prio is_d ckey fcnt

    # Helper inline logic via danger flag (0 or 1)
    # Tier 1: Exact prefix matches from YOUR personal history
    local -a matched=( "${(@k)_sm_cnt[(I)${pat}*]}" )
    for cmd in "${matched[@]}"; do
        [[ "$cmd" == "$buf" ]] && continue
        cnt=${_sm_cnt[$cmd]:-1}
        ts=${_sm_ts[$cmd]:-0}
        age=$(( now - ts ))
        if (( age < 3600 )); then rec_bonus=450
        elif (( age < 86400 )); then rec_bonus=280
        elif (( age < 604800 )); then rec_bonus=140
        else rec_bonus=40
        fi

        cwd_bonus=0
        tag="${_SM_TIMES}${cnt}"
        if [[ -n "${_sm_cwd[$cmd]}" && "${_sm_cwd[$cmd]}" == "$curdir" ]]; then
            cwd_bonus=$(( cnt * 400 + 350 ))
            tag="${_SM_TIMES}${cnt} here"
        fi

        # Markov workflow transition boost if this command frequently follows last executed command!
        flow_bonus=0
        if [[ -n "$_sm_last_exec" ]]; then
            ckey="${_sm_last_exec}"$'\x1e'"${cmd}"
            fcnt=${_sm_chain[$ckey]:-0}
            if (( fcnt > 0 )); then
                flow_bonus=$(( fcnt * 850 + 600 ))
                tag="${_SM_TIMES}${cnt} flow"
            fi
        fi

        score=$(( cnt * 1000 + rec_bonus + cwd_bonus + flow_bonus ))
        is_d=0
        if _sm_is_dangerous "$cmd"; then
            is_d=1
            tag="${_SM_WARN} danger"
            score=$(( score > 800 ? score - 750 : 80 ))
        fi
        scored+=( "${(l:12::0:)score}"$'\t'"${is_d}"$'\t'"$tag"$'\t'"$cmd" )
        seen[$cmd]=1
    done

    # Tier 2: High-probability 2-word continuation stems from YOUR history
    local -a stem_matched=( "${(@k)_sm_stem_cnt[(I)${pat}*]}" )
    for cmd in "${stem_matched[@]}"; do
        [[ "$cmd" == "$buf" || -n "${seen[$cmd]}" ]] && continue
        cnt=${_sm_stem_cnt[$cmd]:-1}
        (( cnt < 2 || cnt <= ${_sm_stem_maxfull[$cmd]:-0} )) && continue
        ts=${_sm_stem_ts[$cmd]:-0}
        age=$(( now - ts ))
        rec_bonus=$(( age < 86400 ? 200 : 60 ))
        score=$(( cnt * 920 + rec_bonus ))
        is_d=0
        tag="${_SM_TIMES}${cnt} next"
        if _sm_is_dangerous "$cmd"; then
            is_d=1
            tag="${_SM_WARN} danger"
            score=$(( score > 800 ? score - 750 : 75 ))
        fi
        scored+=( "${(l:12::0:)score}"$'\t'"${is_d}"$'\t'"$tag"$'\t'"$cmd" )
        seen[$cmd]=1
    done

    # Tier 3: Context-Aware Project Commands (package.json, Makefile, Python, Rust, Go, Docker)
    if (( _SM_USE_PROJECT && ${#_sm_proj} > 0 )); then
        local -a p_matched=( "${(@k)_sm_proj[(I)${pat}*]}" )
        for cmd in "${p_matched[@]}"; do
            [[ "$cmd" == "$buf" || -n "${seen[$cmd]}" ]] && continue
            score=${_sm_proj[$cmd]:-520}
            scored+=( "${(l:12::0:)score}"$'\t'"0"$'\t'"proj"$'\t'"$cmd" )
            seen[$cmd]=1
        done
    fi

    # Tier 4: Fuzzy Multi-Word & Substring Matches from YOUR personal + project commands
    if (( ${#scored} < _SM_MAX_SHOW && ${#buf} >= 3 )); then
        # Turn spaces into '*' so "dock log" matches "docker compose logs -f"!
        local fuzzy_pat="*"
        local -a words=( ${=buf} )
        local w
        for w in "${words[@]}"; do
            fuzzy_pat+="${(b)w}*"
        done

        local -a sub_matched=( "${(@k)_sm_cnt[(I)${fuzzy_pat}]}" )
        for cmd in "${sub_matched[@]}"; do
            [[ "$cmd" == "$buf" || -n "${seen[$cmd]}" ]] && continue
            cnt=${_sm_cnt[$cmd]:-1}
            ts=${_sm_ts[$cmd]:-0}
            age=$(( now - ts ))
            rec_bonus=$(( age < 86400 ? 150 : 30 ))
            score=$(( cnt * 250 + rec_bonus ))
            is_d=0
            tag="${_SM_TIMES}${cnt} match"
            if _sm_is_dangerous "$cmd"; then
                is_d=1
                tag="${_SM_WARN} danger"
                score=60
            fi
            scored+=( "${(l:12::0:)score}"$'\t'"${is_d}"$'\t'"$tag"$'\t'"$cmd" )
            seen[$cmd]=1
        done

        if (( _SM_USE_PROJECT && ${#_sm_proj} > 0 )); then
            local -a p_sub=( "${(@k)_sm_proj[(I)${fuzzy_pat}]}" )
            for cmd in "${p_sub[@]}"; do
                [[ "$cmd" == "$buf" || -n "${seen[$cmd]}" ]] && continue
                scored+=( "000000000320"$'\t'"0"$'\t'"proj"$'\t'"$cmd" )
                seen[$cmd]=1
            done
        fi
    fi

    # Tier 5: Curated Global High-Probability Dictionary (strictly below personal/project!)
    if (( _SM_USE_GLOBAL && ${#_sm_global} > 0 && ${#scored} < _SM_MAX_SHOW )); then
        local -a g_matched=( "${(@k)_sm_global[(I)${pat}*]}" )
        for cmd in "${g_matched[@]}"; do
            [[ "$cmd" == "$buf" || -n "${seen[$cmd]}" ]] && continue
            prio=${_sm_global[$cmd]:-70}
            score=$(( 100 + prio ))
            is_d=0
            tag="global"
            if _sm_is_dangerous "$cmd"; then
                is_d=1
                tag="${_SM_WARN} danger"
                score=30
            fi
            scored+=( "${(l:12::0:)score}"$'\t'"${is_d}"$'\t'"$tag"$'\t'"$cmd" )
            seen[$cmd]=1
        done

        if (( ${#scored} == 0 && ${#buf} >= 3 )); then
            local g_fuzzy="*"
            local -a gwords=( ${=buf} )
            local gw
            for gw in "${gwords[@]}"; do
                g_fuzzy+="${(b)gw}*"
            done
            local -a g_sub=( "${(@k)_sm_global[(I)${g_fuzzy}]}" )
            for cmd in "${g_sub[@]}"; do
                [[ "$cmd" == "$buf" || -n "${seen[$cmd]}" ]] && continue
                prio=${_sm_global[$cmd]:-70}
                is_d=0
                tag="global"
                score=$(( prio ))
                if _sm_is_dangerous "$cmd"; then
                    is_d=1
                    tag="${_SM_WARN} danger"
                    score=20
                fi
                scored+=( "${(l:12::0:)score}"$'\t'"${is_d}"$'\t'"$tag"$'\t'"$cmd" )
                seen[$cmd]=1
            done
        fi
    fi

    (( ${#scored} == 0 )) && return 0

    local entry r1 r2 d_str meta_str cand_str
    local -i n=0
    for entry in "${(@On)scored}"; do
        r1="${entry#*$'\t'}"
        d_str="${r1%%$'\t'*}"
        r2="${r1#*$'\t'}"
        meta_str="${r2%%$'\t'*}"
        cand_str="${r2#*$'\t'}"
        _sm_cands+=( "$cand_str" )
        _sm_meta+=( "$meta_str" )
        _sm_danger+=( "$d_str" )
        (( ++n >= _SM_MAX_SHOW )) && break
    done
}

# -----------------------------------------------------------------------------
# Flicker-Free Multi-Line POSTDISPLAY Renderer (with Danger Safety Guard!)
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
    local top_danger="${_sm_danger[$idx]:-0}"
    local ghost=""

    # Safety Guard: NEVER auto-ghost destructive commands unless user explicitly navigated to them!
    if (( CURSOR == ${#BUFFER} )) && [[ "$top" == "$BUFFER"* && "$top" != "$BUFFER" ]]; then
        if [[ "$top_danger" != "1" || $_sm_sel -gt 0 ]]; then
            ghost="${top#$BUFFER}"
        fi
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
        local ghost_fg="242"
        [[ "$top_danger" == "1" ]] && ghost_fg="203"
        region_highlight+=( "$base $pos fg=${ghost_fg} memo=smart-ghost" )
    fi

    local -i i cmd_w pad line_start line_end meta_start
    local marker cand meta line is_d

    for (( i = 1; i <= max_rows; i++ )); do
        cand="${_sm_cands[$i]}"
        meta="${_sm_meta[$i]}"
        is_d="${_sm_danger[$i]:-0}"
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
            local arrow_c="51"
            [[ "$is_d" == "1" ]] && arrow_c="203"
            region_highlight+=( "$line_start $(( line_start + 1 )) fg=${arrow_c},bold memo=smart-ghost" )
            if [[ -n "$meta" ]]; then
                meta_start=$(( line_end - ${#meta} ))
                local tag_c="44"
                [[ "$is_d" == "1" ]] && tag_c="203,bold"
                [[ "$meta" == "proj" ]] && tag_c="118"
                [[ "$meta" == *flow* ]] && tag_c="177,bold"
                region_highlight+=( "$(( line_start + 1 )) $meta_start fg=255,bold memo=smart-ghost" )
                region_highlight+=( "$meta_start $line_end fg=${tag_c} memo=smart-ghost" )
            else
                region_highlight+=( "$(( line_start + 1 )) $line_end fg=255,bold memo=smart-ghost" )
            fi
        else
            if [[ -n "$meta" ]]; then
                meta_start=$(( line_end - ${#meta} ))
                local dim_tag_c="240"
                [[ "$is_d" == "1" ]] && dim_tag_c="203"
                [[ "$meta" == "proj" ]] && dim_tag_c="71"
                region_highlight+=( "$line_start $meta_start fg=245 memo=smart-ghost" )
                region_highlight+=( "$meta_start $line_end fg=${dim_tag_c} memo=smart-ghost" )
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
    _sm_danger=()
    _sm_sel=0
    _sm_last_buf=""
    _sm_dismissed=0
    POSTDISPLAY=""
}

_sm_line_finish() {
    POSTDISPLAY=""
    _sm_cands=()
    _sm_meta=()
    _sm_danger=()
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
# Editor-Grade Keybinding Widgets (with Danger Guard on accidental → accept!)
# -----------------------------------------------------------------------------
_sm_accept_or_right() {
    if (( CURSOR == ${#BUFFER} && ${#_sm_cands} > 0 && ! _sm_dismissed )); then
        local -i idx=$(( _sm_sel > 0 ? _sm_sel : 1 ))
        # Safety Guard: refuse blind → accept on a dangerous #1 unless user explicitly chose it with ↓
        if [[ "${_sm_danger[$idx]:-0}" == "1" && $_sm_sel -eq 0 ]]; then
            zle .forward-char
            return 0
        fi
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
        if [[ "${_sm_danger[$idx]:-0}" == "1" && $_sm_sel -eq 0 ]]; then
            zle .forward-word
            return 0
        fi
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
        if [[ "${_sm_danger[$idx]:-0}" != "1" || $_sm_sel -gt 0 ]]; then
            local pick="${_sm_cands[$idx]}"
            if [[ -n "$pick" && "$pick" != "$BUFFER" ]]; then
                BUFFER="$pick"
                CURSOR=${#BUFFER}
                _sm_sel=0
                _sm_last_buf=""
                return 0
            fi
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
            # If #1 is dangerous (not auto-ghosted), first ↓ selects #1; otherwise jumps to #2
            if [[ "${_sm_danger[1]:-0}" == "1" ]]; then
                _sm_sel=1
            else
                _sm_sel=$(( ${#_sm_cands} > 1 ? 2 : 1 ))
            fi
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
    _sm_danger=()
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
# Startup: Load Global Dict + Project Context + Personal DB + Workflow Chains + Auto-Sync
# -----------------------------------------------------------------------------
_sm_load_global
_sm_scan_project
if [[ ! -r "$_SM_DB" ]]; then
    smart-sync --quiet
else
    _sm_load_db
    _sm_load_chains
    _sm_auto_sync_incremental
fi
