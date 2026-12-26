# termux-kit

> **Cyber-HUD Welcome Animation + Personalized Frecency Command Suggestions** for **Android Termux** & **PRoot-Distro / Linux**.

Zero bloat, zero external servers, pure Python 3 + pure Zsh (<2 ms per keystroke).

```text
╭────────────────── CYBER // NEURAL SHELL ───────────────────╮
│                                                            │
│   ████████╗███████╗██████╗ ███╗   ███╗██╗   ██╗██╗  ██╗    │
│   ╚══██╔══╝██╔════╝██╔══██╗████╗ ████║██║   ██║╚██╗██╔╝    │
│      ██║   █████╗  ██████╔╝██╔████╔██║██║   ██║ ╚███╔╝     │
│      ██║   ██╔══╝  ██╔══██╗██║╚██╔╝██║██║   ██║ ██╔██╗     │
│      ██║   ███████╗██║  ██║██║ ╚═╝ ██║╚██████╔╝██╔╝ ██╗    │
│      ╚═╝   ╚══════╝╚═╝  ╚═╝╚═╝     ╚═╝ ╚═════╝ ╚═╝  ╚═╝    │
│             ✦ GOOD EVENING • Thu 24 Dec 21:05 ✦            │
├────────────────────────────────────────────────────────────┤
│  SYS   Android Device (Android 16)       CPU  8x aarch64   │
│  MEM   ━━━━━━━━━━━━━━━━━━━──────────      4.9/7.3G (67%)   │
│  DSK   ━━━━━━━━━━━━━━━━━━━━━────────     162/221G (73%)    │
│  UP    3h 14m  •  SH zsh                        ● ONLINE   │
╰────────────────── termux-kit theme <name> ─────────────────╯
```

---

## Features

### 1. Epic Cyber-HUD Welcome Animation (`welcome`)
- **24-bit TrueColor 4-phase boot sequence**: expanding neon frame + half-width Katakana matrix rain → laser decryption into 3D shaded `TERMUX` block-art → animated live telemetry bars (RAM, Storage, CPU, Device, Uptime) → diagonal holographic shimmer.
- **Auto-responsive**: adapts cleanly to wide/landscape (`>=60` cols), phone portrait (`38–59` cols), and ultra-narrow (`<38` cols) screens with zero border jitter.
- **5 built-in themes + random**: `cyber`, `matrix`, `aurora`, `ember`, `synth`, `random`.
- **Skippable anytime**: press any key (or `Ctrl+C`) to jump straight to the final HUD.
- **Native Termux MOTD hook**: runs automatically via `~/.termux/motd.sh` only on interactive Termux opens (never breaks scripts or subshells).

### 2. Personalized Smart Suggestions (`zsh-smart-suggest`)
- **100% personalized to YOUR habits** — no noisy system plumbing commands you never use.
- **Frecency + Directory Affinity + Next-Word Stems**:
  - Ranks suggestions by **execution frequency (`×N`)** × **recency** + bonus for commands frequently used in the **current folder (`here`)**.
  - Automatically learns multi-word continuations (`next`) when you run a 2-word stem with varying arguments (e.g. `pkg install`, `git commit`).
  - **Self-learning & anti-typo**: learns every successful command (`exit 0`) live, and ignores failed typos (`exit != 0`).
- **Editor-grade UI & zero cursor-climbing bugs**:
  - Inline gray **ghost-text** for the #1 highest-probability continuation + **Top 5 ranked dropdown** rendered natively inside Zsh `POSTDISPLAY` (never corrupts banners above the prompt).
  - Automatic UTF-8 locale guard (`~/.zshenv`) so PRoot-Distro / minimal Linux containers never suffer stuck prompt characters or `<e2><96><b8>` hex escapes.

### 3. Theme-Synced Cyber-HUD `PS1` Prompt (Zsh + Bash)
- Replaces the bare default `~ $` / `localhost#` prompt in **both Zsh and Bash** with a sleek Cyber-HUD `PS1`:
  ```text
  ╭─ termux ▸ ~/project (main)
  ╰─❯ _
  ```
- **Auto-detects environment**: displays `termux` on Android Termux, or distro name (`debian`, `ubuntu`, `arch`, etc.) in PRoot-Distro / Linux.
- **Theme-synced live**: automatically matches your saved `termux-kit theme` (`cyber`, `matrix`, `aurora`, `ember`, `synth`) without restarting your shell, and turns `❯` coral-red when the last command fails.
- **Two styles**: switch anytime with `termux-kit prompt hud` (2-line HUD) or `termux-kit prompt compact` (1-line `[termux] ~ (main) ❯`).
- Opt-out anytime with `export TERMUX_KIT_NO_PROMPT=1` before the managed block in `~/.zshrc` / `~/.bashrc`.

---

## Quick Install

### One-line install (Termux or PRoot-Distro / Linux)
```sh
curl -fsSL https://raw.githubusercontent.com/rei-reika/termux-kit/main/install.sh | sh
```

### Custom install options
```sh
# Install with a specific initial theme
curl -fsSL https://raw.githubusercontent.com/rei-reika/termux-kit/main/install.sh | sh -s -- --theme matrix

# Install only the welcome animation
curl -fsSL https://raw.githubusercontent.com/rei-reika/termux-kit/main/install.sh | sh -s -- --welcome-only

# Install only personalized Zsh suggestions (without changing default shell)
curl -fsSL https://raw.githubusercontent.com/rei-reika/termux-kit/main/install.sh | sh -s -- --suggest-only --no-chsh
```

### Local install from clone
```sh
git clone https://github.com/rei-reika/termux-kit.git
cd termux-kit
./install.sh
```

After installing, open a new Termux session or run `exec zsh`.

---

## Usage & CLI

```sh
termux-kit welcome              # Replay the Cyber-HUD animation
termux-kit welcome --fast       # Snappy 1.1s animation
termux-kit welcome --static     # Instant static HUD
termux-kit theme aurora         # Preview & save default theme (cyber|matrix|aurora|ember|synth|random)
termux-kit prompt hud           # Switch PS1 style: hud (2-line) | compact (1-line)
termux-kit stats                # Show your top 15 learned personal commands
termux-kit sync                 # Re-sync personal model from .zsh_history & .bash_history
termux-kit status               # Show environment, locale, theme, and learned count
termux-kit update               # Pull latest release from GitHub
termux-kit uninstall            # Cleanly remove hooks & files (add --purge to delete learned DB)
```

Direct shortcuts inside Zsh:
- `smart-stats` — list top 15 learned commands
- `smart-forget "<command>"` — remove a specific entry from your personal model
- `smart-sync` — re-sync from shell histories

---

## Keyboard Shortcuts (Smart Suggestions)

| Key | Action |
| :--- | :--- |
| **`→` (Right Arrow)** | Accept #1 / highlighted ghost suggestion (at end of line) |
| **`Ctrl+F` / `Ctrl+→` / `Alt+→`** | Accept **1 word** of the ghost suggestion |
| **`↓` / `↑`** | Move selection `▸` down/up through the Top 5 ranked list (`↑` falls back to history) |
| **`Tab`** | Accept highlighted suggestion (falls back to standard file completion if no match) |
| **`Shift+Tab`** | Move selection up through the suggestion list |
| **`Enter`** | Run typed command — or run highlighted item if you browsed with `↓` |
| **`Esc` 2×** or **`Ctrl+G`** | Dismiss suggestion dropdown |
| **`Ctrl+R`** | Fuzzy search all personal commands ranked by frecency (via `fzf`) |

---

## Testing

Run the automated verification suite (checks glyph widths, zero-jitter rendering across widths & themes, sandbox install/uninstall idempotency, and real-PTY Zsh UTF-8/backspace/banner integrity):

```sh
python3 tests/verify.py
```

---

## Uninstall

```sh
termux-kit uninstall
# Or remove everything including your learned frequency database:
termux-kit uninstall --purge
```

---

## License

[MIT](LICENSE)
