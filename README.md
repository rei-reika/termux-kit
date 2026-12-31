# terminal-kit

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
╰────────────────── terminal-kit theme <name> ─────────────────╯
```

---

## Features

### 1. Epic Cyber-HUD Welcome Animation (`welcome`) — Termux & Native Linux Distros
- **Auto-detects your OS/Distro & Terminal Emulator**:
  - **10 custom 3D block-art emblems** with matching signature palettes: `termux`, `arch` (Arch / Manjaro / EndeavourOS / CachyOS), `debian`, `ubuntu` (Ubuntu / Pop!_OS), `fedora` (Fedora / Nobara / RHEL), `kali`, `alpine`, `mint`, `nixos`, and `linux`.
  - **Detects native Linux terminals automatically** (`Kitty`, `Alacritty`, `WezTerm`, `Ghostty`, `Konsole`, `GNOME Terminal`, `Tilix`, `Windows Terminal`, `tmux`, `Termux`) with automatic 24-bit TrueColor / 256-color adaptation.
- **4 distinct boot animations (`--anim`)**:
  - `matrix` — Half-width Katakana digital rain + laser scanline decryption
  - `warp` — Radial hyperspace starfield shockwave lock-in
  - `wave` — Flowing plasma sine-wave cascade reveal
  - `glitch` — Holo-projector horizontal row-slice sync lock
  - Plus `auto` (picks each distro's signature animation) and `random` (fresh effect every open!).
- **13 built-in palettes (`--theme`)**: `auto`, `cyber`, `matrix`, `aurora`, `ember`, `synth`, `arch`, `debian`, `ubuntu`, `fedora`, `kali`, `alpine`, `mint`, `nixos`, `random`.
- **Auto-responsive & skippable**: adapts cleanly across wide (`>=60` cols), portrait (`38–59` cols), and narrow (`<38` cols) screens; press any key (or `Ctrl+C`) to skip immediately.
- **Non-blocking startup (`--async`)**: `PS1` appears **immediately** so you can start typing right away while the Cyber-HUD animates smoothly above your prompt via atomic cursor save/restore (`\0337...\0338`) — and automatically yields if you execute a command early!
- **Auto-wired startup hooks**: uses native `~/.termux/motd.sh` on Android Termux, and a safe once-per-session interactive hook in `~/.zshrc` / `~/.bashrc` on Native Linux / PRoot / WSL (uses clean XDG `~/.config/terminal-kit/`, never breaks `scp`/pipes/CI; opt-out with `export TERMINAL_KIT_NO_WELCOME=1`).

### 2. Personalized Smart Suggestions (`zsh-smart-suggest`)
- **5-tier context-aware ranking** — YOUR habits and current project always come first:
  1. **Personal Frecency + Workflow Chains (`×N`, `×N here`, `×N flow`)**: ranked by **execution frequency** × **recency** + **current folder boost (`here`)** + **Markov workflow prediction (`flow`)** learning which command you usually run next after the previous one (e.g. `git add .` → `git commit` → `git push`).
  2. **Personal Next-Word Stems (`×N next`)**: automatically learns multi-word continuations (e.g. `pkg install`, `git commit`) when arguments vary.
  3. **Context-Aware Project Commands (`proj`)**: automatically scans the current directory (`package.json` scripts with npm/pnpm/bun/yarn detection, `Makefile`, `justfile`, Python `.venv`/`pyproject.toml`, `Cargo.toml`, `go.mod`, `docker-compose.yml`) on `cd` with 0 ms overhead per keystroke.
  4. **Fuzzy Multi-Word Matches (`×N match`)**: typing partial words like `dock log` immediately recalls `docker compose logs -f`.
  5. **Curated Global Dictionary (`global`)**: ~190 high-utility everyday commands shown strictly below your personal & project matches — graduating automatically into your personal model once executed. (Add custom entries in `~/.config/terminal-kit/custom-commands.txt`, or disable via `export SMART_SUGGEST_GLOBAL=0`.)
- **Built-in Security & Safety Guards**:
  - **Anti-Secret Leak**: automatically refuses to save commands containing `API_KEY=`, `TOKEN=`, `PASSWORD=`, `Bearer `, `ghp_`, `sk-`, `AIza`, `AKIA`, or inline URL credentials into `freq.tsv` / `chains.tsv`.
  - **Destructive Command Guard (`⚠ danger`)**: flags dangerous commands (`rm -rf /`, `git reset --hard`, `git push -f`, `dd if=`, `chmod -R 777`, etc.) in red, deprioritizes them, and **never** auto-ghosts them at #1 so fast `→` + `Enter` typing stays safe.
- **Incremental Auto-Sync & Cross-Tab Live Sync**:
  - Automatically absorbs new entries from `~/.bash_history` on every new Zsh session without losing personal counts or folder boosts.
  - Automatically reloads & safe-merges across multiple open terminal tabs whenever another tab learns a new command.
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
- **Theme-synced live**: automatically matches your saved `terminal-kit theme` (`cyber`, `matrix`, `aurora`, `ember`, `synth`) without restarting your shell, and turns `❯` coral-red when the last command fails.
- **Two styles**: switch anytime with `terminal-kit prompt hud` (2-line HUD) or `terminal-kit prompt compact` (1-line `[termux] ~ (main) ❯`).
- Opt-out anytime with `export TERMINAL_KIT_NO_PROMPT=1` before the managed block in `~/.zshrc` / `~/.bashrc`.

---

## Installation Guide

### Requirements
- **Android Termux** (recommended: F-Droid / GitHub release) or **PRoot-Distro / Linux** (Debian, Ubuntu, Arch, etc.)
- `curl` and `git` (for downloading)
- `python3` (for the Cyber-HUD welcome animation)
- `zsh` (for personalized smart suggestions; `install.sh` can also install it automatically via `pkg` / `apt-get`)
- `fzf` *(optional)* — enables `Ctrl+R` fuzzy frecency history search

---

### Option 1: Fresh Install on Android Termux (Recommended)

1. **Update packages and install prerequisites:**
   ```sh
   pkg update -y && pkg install -y curl git python zsh fzf
   ```
2. **Run the one-line installer:**
   ```sh
   curl -fsSL https://raw.githubusercontent.com/rei-reika/terminal-kit/main/install.sh | sh
   ```
3. **Activate immediately** (or close and reopen the Termux app to see the Cyber-HUD welcome animation):
   ```sh
   exec zsh
   ```
4. **Verify installation:**
   ```sh
   terminal-kit status
   ```

---

### Option 2: Install on Native Linux or PRoot-Distro (Arch, Debian, Ubuntu, Fedora, Kali, Alpine, etc.)

1. **Install prerequisites** *(optional — `install.sh` also auto-detects `apt`, `pacman`, `dnf`, `zypper`, and `apk`)*:
   ```sh
   # Debian / Ubuntu / Kali / Mint
   sudo apt update && sudo apt install -y curl git python3 zsh fzf

   # Arch / Manjaro / EndeavourOS
   sudo pacman -Sy --needed curl git python zsh fzf

   # Fedora / RHEL
   sudo dnf install -y curl git python3 zsh fzf

   # Alpine
   sudo apk add curl git python3 zsh fzf
   ```
2. **Run the installer** (automatically detects your distro, terminal emulator, and migrates your existing Bash `PATH` tools like `~/.local/bin/agy`, `cargo`, `nvm`, etc.):
   ```sh
   curl -fsSL https://raw.githubusercontent.com/rei-reika/terminal-kit/main/install.sh | sh
   ```
3. **Start Zsh & verify:**
   ```sh
   exec zsh
   terminal-kit status
   ```
   > **Note:** On native Linux, `terminal-kit` uses standard XDG paths (`~/.config/terminal-kit/`), wires the distro Cyber-HUD animation to play automatically once per interactive terminal session, and adds a UTF-8 locale guard (`C.UTF-8`) to prevent cursor-offset glitches on minimal containers.

---

### Option 3: Custom Install Flags

Pass flags after `sh -s --`:

```sh
# Install with a specific initial theme
curl -fsSL https://raw.githubusercontent.com/rei-reika/terminal-kit/main/install.sh | sh -s -- --theme matrix

# Install only the Cyber-HUD welcome animation
curl -fsSL https://raw.githubusercontent.com/rei-reika/terminal-kit/main/install.sh | sh -s -- --welcome-only

# Install only personalized Zsh suggestions + PS1 (keep current default shell)
curl -fsSL https://raw.githubusercontent.com/rei-reika/terminal-kit/main/install.sh | sh -s -- --suggest-only --no-chsh
```

| Flag | Description |
| :--- | :--- |
| `--theme <name>` | Set initial color palette (`auto`, `cyber`, `matrix`, `aurora`, `ember`, `synth`, `arch`, `debian`, `ubuntu`, `fedora`, `kali`, `alpine`, `mint`, `nixos`, `random`) |
| `--anim <style>` | Set boot animation (`auto`, `matrix`, `warp`, `wave`, `glitch`, `random`) |
| `--distro <name>` | Override distro emblem (`auto`, `termux`, `arch`, `debian`, `ubuntu`, `fedora`, `kali`, `alpine`, `mint`, `nixos`, `linux`) |
| `--welcome-only` | Install only the welcome animation (`welcome` + startup hook) |
| `--suggest-only` | Install only `zsh-smart-suggest` + Cyber-HUD `PS1` (skip welcome animation) |
| `--no-chsh` | Do not change the default login shell to Zsh |
| `-y`, `--yes` | Run non-interactively |

---

### Option 4: Manual Install via Git Clone

```sh
git clone https://github.com/rei-reika/terminal-kit.git
cd terminal-kit
./install.sh
```

---

### What the Installer Modifies
`install.sh` is **idempotent** and backs up existing dotfiles (`*.bak.terminal-kit`) before its first edit:
- `~/.termux/welcome.py` & `~/.termux/motd.sh` — Cyber-HUD welcome animation & Termux startup hook
- `~/.zsh/plugins/zsh-smart-suggest/` — personalized frecency suggestion engine
- `~/.zsh/plugins/terminal-kit-prompt/` — theme-synced Cyber-HUD `PS1` for Zsh & Bash
- `~/.zshenv`, `~/.zshrc`, `~/.bashrc` — appends a single managed `# >>> terminal-kit >>>` block (never overwrites your own config)
- `$PREFIX/bin/{terminal-kit,welcome}` (Termux) or `/usr/local/bin/{terminal-kit,welcome}` (Linux) — CLI launchers

---

### Updating
```sh
terminal-kit update
```

### Troubleshooting
- **Missing commands like `agy`, `uv`, `claude`, or `cargo` after switching from Bash to Zsh on Linux?** Run `terminal-kit update && exec zsh`. Since `v1.3.1`, `install.sh` automatically preserves `~/.local/bin`, `~/bin`, `~/.cargo/bin`, `~/go/bin`, `~/.bun/bin`, `nvm`, and migrates custom `PATH=` exports from `~/.bashrc` & `~/.profile` into `~/.zshenv`.
- **Still seeing default `~ $` or `localhost#` prompt?** Run `exec zsh` (or `exec bash`) to reload the shell, or check `terminal-kit status`.
- **Want to keep your own prompt (e.g. Powerlevel10k / Starship)?** Add `export TERMINAL_KIT_NO_PROMPT=1` above the `# >>> terminal-kit >>>` block in `~/.zshrc` or `~/.bashrc`.
- **Want to switch back to Bash on Termux?** Run `rm -f ~/.termux/shell` and reopen Termux (the Cyber-HUD Bash `PS1` and welcome animation still work).
- **Suggestions feel empty on a brand-new device?** Run a few commands — `zsh-smart-suggest` learns every successful command (`exit 0`) live, or run `terminal-kit sync` after importing history.

---

## Usage & CLI

```sh
terminal-kit welcome              # Replay auto-detected distro Cyber-HUD animation
terminal-kit welcome --fast       # Snappy 1.1s animation
terminal-kit welcome --static     # Instant static HUD
terminal-kit theme auto           # Preview & save palette (auto|cyber|matrix|aurora|ember|synth|arch|debian|ubuntu|fedora|kali|alpine|mint|nixos|random)
terminal-kit anim warp            # Preview & save animation style (auto|matrix|warp|wave|glitch|random)
terminal-kit distro arch          # Preview & save distro emblem (auto|termux|arch|debian|ubuntu|fedora|kali|alpine|mint|nixos|linux)
terminal-kit prompt hud           # Switch PS1 style: hud (2-line) | compact (1-line)
terminal-kit stats                # Show your top 15 learned personal commands
terminal-kit sync                 # Re-sync personal model from .zsh_history & .bash_history
terminal-kit status               # Show detected environment, terminal, distro, theme, anim, & learned count
terminal-kit update               # Pull latest release from GitHub
terminal-kit uninstall            # Cleanly remove hooks & files (add --purge to delete learned DB)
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
terminal-kit uninstall
# Or remove everything including your learned frequency database:
terminal-kit uninstall --purge
```

---

## License

[MIT](LICENSE)
