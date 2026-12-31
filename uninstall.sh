#!/usr/bin/env sh
# =============================================================================
# terminal-kit Uninstaller
# Cleanly removes terminal-kit managed blocks, hooks, and binaries without
# touching the rest of your dotfiles.
# =============================================================================

set -eu

PURGE=0
for arg in "$@"; do
    case "$arg" in
        --purge) PURGE=1 ;;
        -h|--help)
            printf 'Usage: uninstall.sh [--purge]\n'
            printf '  --purge  Also delete your learned personal command frequency database\n'
            exit 0
            ;;
    esac
done

is_termux() {
    [ -n "${PREFIX:-}" ] && case "$PREFIX" in *com.termux*) return 0 ;; esac
    [ -d "/data/data/com.termux/files/usr" ] && [ "$HOME" = "/data/data/com.termux/files/home" ]
}

remove_block() {
    target_file="$1"
    start_marker="$2"
    end_marker="$3"
    [ -f "$target_file" ] || return 0
    tmp_f="${target_file}.tmp.$$"
    awk -v s="$start_marker" -v e="$end_marker" '
        $0 == s { skip = 1; next }
        $0 == e { skip = 0; next }
        !skip { print }
    ' "$target_file" > "$tmp_f"
    mv "$tmp_f" "$target_file"
}

remove_block "$HOME/.zshrc"  "# >>> terminal-kit >>>"        "# <<< terminal-kit <<<"
remove_block "$HOME/.zshenv" "# >>> terminal-kit zshenv >>>" "# <<< terminal-kit zshenv <<<"
remove_block "$HOME/.bashrc" "# >>> terminal-kit >>>"        "# <<< terminal-kit <<<"
remove_block "$HOME/.zshrc"  "# >>> termux-kit >>>"          "# <<< termux-kit <<<"
remove_block "$HOME/.zshenv" "# >>> termux-kit zshenv >>>"   "# <<< termux-kit zshenv <<<"
remove_block "$HOME/.bashrc" "# >>> termux-kit >>>"          "# <<< termux-kit <<<"

rm -f "$HOME/.termux/motd.sh" "$HOME/.termux/welcome.py" "$HOME/.termux/.welcome_device_cache"
rm -f "${XDG_CONFIG_HOME:-$HOME/.config}/terminal-kit/welcome.py" "${XDG_CONFIG_HOME:-$HOME/.config}/terminal-kit/.welcome_device_cache"
rm -rf "$HOME/.zsh/plugins/zsh-smart-suggest" "$HOME/.zsh/plugins/terminal-kit-prompt" "$HOME/.zsh/plugins/termux-kit-prompt"

for d in "${PREFIX:-/data/data/com.termux/files/usr}/bin" "/usr/local/bin" "$HOME/.local/bin"; do
    rm -f "$d/welcome" "$d/terminal-kit" "$d/termux-kit" 2>/dev/null || true
done

KIT_DIR="${TERMINAL_KIT_HOME:-$HOME/.local/share/terminal-kit}"
rm -rf "$KIT_DIR"

if [ "$PURGE" -eq 1 ]; then
    rm -rf "${XDG_DATA_HOME:-$HOME/.local/share}/zsh-smart" "$HOME/.termux/welcome.conf" "${XDG_CONFIG_HOME:-$HOME/.config}/terminal-kit"
    printf '✓ terminal-kit uninstalled and personal suggestion database purged.\n'
else
    printf '✓ terminal-kit uninstalled (personal frequency DB kept; pass --purge to remove it).\n'
fi
