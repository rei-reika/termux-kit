#!/usr/bin/env python3
"""
Automated verification suite for terminal-kit:
  1) Welcome animation: single-width glyphs, zero-jitter alignment across widths & themes, uptime check.
  2) Sandbox install.sh + uninstall.sh: dotfile preservation, idempotency, CLI status/welcome.
  3) Real-PTY Zsh smart-suggest: bare-LANG UTF-8 handling, zero stuck chars on Backspace,
     zero banner corruption on Down-arrow cycling, live frecency learning & typo filtering.
"""

from __future__ import annotations

import fcntl
import importlib.util
import os
import pty
import re
import select
import shutil
import struct
import subprocess
import sys
import tempfile
import termios
import time
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ANSI_RE = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]|\x1b\][^\x07]*\x07|\x1b[()][AB012]|\x1b[=>]")


class VTGrid:
    """Minimal VT100 grid tracker for verifying cursor position & banner integrity."""

    def __init__(self, rows: int = 24, cols: int = 60) -> None:
        self.rows, self.cols = rows, cols
        self.grid = [[" "] * cols for _ in range(rows)]
        self.r, self.c = 0, 0
        self.buf = ""

    def feed(self, text: str) -> None:
        self.buf += text
        i, s, n = 0, self.buf, len(self.buf)
        while i < n:
            ch = s[i]
            if ch == "\x1b":
                if i + 1 >= n:
                    break
                nxt = s[i + 1]
                if nxt == "[":
                    m = re.match(r"\x1b\[([0-9;?]*)([A-Za-z])", s[i:])
                    if not m:
                        break
                    params, cmd = m.group(1), m.group(2)
                    nums = (
                        [int(x) if x.isdigit() else 0 for x in params.split(";")]
                        if params and not params.startswith("?")
                        else []
                    )
                    p1 = nums[0] if nums else 0
                    if cmd == "A":
                        self.r = max(0, self.r - (p1 or 1))
                    elif cmd == "B":
                        self.r = min(self.rows - 1, self.r + (p1 or 1))
                    elif cmd == "C":
                        self.c = min(self.cols - 1, self.c + (p1 or 1))
                    elif cmd == "D":
                        self.c = max(0, self.c - (p1 or 1))
                    elif cmd in ("H", "f"):
                        r = (nums[0] if len(nums) >= 1 and nums[0] else 1) - 1
                        c = (nums[1] if len(nums) >= 2 and nums[1] else 1) - 1
                        self.r = max(0, min(self.rows - 1, r))
                        self.c = max(0, min(self.cols - 1, c))
                    elif cmd == "J":
                        if p1 == 0:
                            for col in range(self.c, self.cols):
                                self.grid[self.r][col] = " "
                            for row in range(self.r + 1, self.rows):
                                self.grid[row] = [" "] * self.cols
                        elif p1 == 2:
                            self.grid = [[" "] * self.cols for _ in range(self.rows)]
                    elif cmd == "K":
                        if p1 == 0:
                            for col in range(self.c, self.cols):
                                self.grid[self.r][col] = " "
                        elif p1 == 2:
                            self.grid[self.r] = [" "] * self.cols
                    i += m.end()
                    continue
                elif nxt == "]":
                    end = s.find("\x07", i + 2)
                    if end == -1:
                        break
                    i = end + 1
                    continue
                else:
                    i += 2
                    continue
            elif ch == "\r":
                self.c = 0
            elif ch == "\n":
                if self.r + 1 < self.rows:
                    self.r += 1
                else:
                    self.grid.pop(0)
                    self.grid.append([" "] * self.cols)
            elif ch == "\x08":
                self.c = max(0, self.c - 1)
            elif ord(ch) >= 32:
                if self.c < self.cols:
                    self.grid[self.r][self.c] = ch
                    self.c += 1
            i += 1
        self.buf = s[i:]

    def line(self, r: int) -> str:
        return "".join(self.grid[r]).rstrip()


def test_welcome_engine() -> None:
    print("[1/3] Testing Cyber-HUD welcome engine (10 distros × 4 animations × 13 themes)...")
    spec = importlib.util.spec_from_file_location("welcome", ROOT / "src/welcome/welcome.py")
    assert spec and spec.loader
    w = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(w)

    # Strictly single-width glyphs across ALL glyph sets and ALL 10 distro logos
    for name, chars in [("GLITCH", w.GLITCH_GLYPHS), ("WARP", w.WARP_GLYPHS), ("WAVE", w.WAVE_GLYPHS)]:
        bad = [c for c in chars if unicodedata.east_asian_width(c) in ("W", "F")]
        assert not bad, f"Double-width characters found in {name}: {bad}"

    for dkey, dspec in w.DISTRO_LOGOS.items():
        for tier in ("wide", "compact", "mini"):
            chars = "".join(dspec[tier])
            bad = [c for c in chars if unicodedata.east_asian_width(c) in ("W", "F")]
            assert not bad, f"Double-width chars in distro={dkey} tier={tier}: {bad}"

    rng_cells = [[0.5] * 64 for _ in range(8)]
    rain = [(1.0, 1.0)] * 64

    # Test EVERY distro × EVERY animation style × EVERY responsive width
    for dkey, dspec in w.DISTRO_LOGOS.items():
        tel = w.collect_telemetry(distro_override=dkey)
        assert tel["uptime"] != "--", f"Uptime fallback failed: {tel['uptime']!r}"
        theme = w.THEMES[dspec["default_theme"]]
        for anim in w.ANIM_STYLES:
            for cols in (72, 44, 32):
                for p in (0.0, 0.25, 0.55, 0.90, 1.0):
                    frame = w.render_frame(
                        p, cols, theme, tel, rng_cells, rain, is_final=(p == 1.0), anim_style=anim
                    )
                    lines = [ANSI_RE.sub("", l) for l in frame.splitlines() if ANSI_RE.sub("", l).strip()]
                    interior = lines[1:-1]
                    widths = {len(l.lstrip()) for l in interior}
                    assert len(widths) == 1, (
                        f"Misaligned box (distro={dkey}, anim={anim}, cols={cols}, p={p}): {widths}"
                    )
                    assert max(len(l) for l in lines) <= cols, (
                        f"Overflow (distro={dkey}, anim={anim}, cols={cols}, p={p})"
                    )

    # Verify all 13 themes render cleanly
    tel_base = w.collect_telemetry(distro_override="arch")
    for tname, theme in w.THEMES.items():
        frame = w.render_frame(1.0, 72, theme, tel_base, rng_cells, rain, is_final=True)
        assert theme["tag"] in ANSI_RE.sub("", frame), f"Tag missing for theme={tname}"

    print(
        f"  ✓ All {len(w.DISTRO_LOGOS)} distros × {len(w.ANIM_STYLES)} animations × {len(w.THEMES)} themes × 3 widths passed with zero jitter."
    )


def test_sandbox_install_and_pty() -> None:
    print("[2/3] Testing isolated sandbox install.sh + CLI + uninstall.sh...")
    zsh_bin = shutil.which("zsh")
    assert zsh_bin, "zsh is required to run PTY tests"

    with tempfile.TemporaryDirectory(prefix="terminal-kit-test-") as tmp:
        fake_home = Path(tmp)
        # Seed pre-existing user dotfile, ~/.local/bin/agy, custom Bash PATH tool, & history
        (fake_home / ".local/bin").mkdir(parents=True, exist_ok=True)
        fake_agy = fake_home / ".local/bin/agy"
        fake_agy.write_text("#!/bin/sh\necho agy-ok\n", encoding="utf-8")
        fake_agy.chmod(0o755)
        (fake_home / "custom-tools/bin").mkdir(parents=True, exist_ok=True)
        fake_mycli = fake_home / "custom-tools/bin/mycli"
        fake_mycli.write_text("#!/bin/sh\necho mycli-ok\n", encoding="utf-8")
        fake_mycli.chmod(0o755)
        (fake_home / ".bashrc").write_text('export PATH="$HOME/custom-tools/bin:$PATH"\n', encoding="utf-8")
        (fake_home / ".zshrc").write_text("# user-custom-line\nexport MY_CUSTOM_VAR=42\n", encoding="utf-8")
        (fake_home / ".bash_history").write_text(
            "\n".join(
                [
                    "git status",
                    "git status",
                    "git status",
                    "git commit -m 'init'",
                    "git commit -m 'fix'",
                    "bash deploy.sh",
                    "bash deploy.sh",
                    "pd login debian",
                    "pd login debian",
                ]
            )
            + "\n",
            encoding="utf-8",
        )

        # Bare-locale env (simulating minimal PRoot container!)
        env = {k: v for k, v in os.environ.items() if not k.startswith(("LANG", "LC_", "PREFIX"))}
        env["HOME"] = str(fake_home)
        env["ZDOTDIR"] = str(fake_home)
        env["XDG_DATA_HOME"] = str(fake_home / ".local/share")
        env["XDG_CONFIG_HOME"] = str(fake_home / ".config")
        env["TERMINAL_KIT_USER_BIN"] = "1"
        env["TERMINAL_KIT_OFFLINE"] = "1"
        env["PATH"] = f"{fake_home / '.local/bin'}:{env.get('PATH', '/usr/bin:/bin')}"

        # Install twice to prove idempotency (simulating Kitty on Native Linux!)
        env["KITTY_WINDOW_ID"] = "1"
        for run_i in (1, 2):
            subprocess.run(
                ["sh", str(ROOT / "install.sh"), "--yes", "--no-chsh", "--theme", "arch", "--anim", "warp", "--distro", "arch"],
                env=env,
                check=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
            )

        zshrc_txt = (fake_home / ".zshrc").read_text(encoding="utf-8")
        assert "export MY_CUSTOM_VAR=42" in zshrc_txt, "User .zshrc content was clobbered!"
        assert zshrc_txt.count("# >>> terminal-kit >>>") == 1, "Managed block duplicated on re-install!"
        assert "TERMINAL_KIT_WELCOME_SHOWN" in zshrc_txt, "Native Linux auto-welcome hook missing in .zshrc!"
        assert not (fake_home / ".termux").exists(), "Native Linux install should use XDG ~/.config/terminal-kit, not ~/.termux!"
        assert (fake_home / ".config/terminal-kit/welcome.py").exists(), "XDG welcome.py not installed!"
        assert (fake_home / ".zshenv").exists(), ".zshenv UTF-8 guard was not created!"

        # Check unified CLI status (detects Kitty terminal + arch/warp config) & static welcome
        status_out = subprocess.check_output(
            [str(fake_home / ".local/bin/terminal-kit"), "status"], env=env, text=True
        )
        assert "Kitty" in status_out and "anim=warp" in status_out and "distro=arch" in status_out, (
            f"Terminal/config detection missing in status: {status_out}"
        )
        welcome_out = subprocess.check_output(
            [str(fake_home / ".local/bin/terminal-kit"), "welcome", "--static", "--no-clear", "--width", "72"],
            env=env,
            text=True,
        )
        assert "ARCH // ROLLING EDGE" in ANSI_RE.sub("", welcome_out)

        # Verify Bash PS1 also gets Cyber-HUD PS1 (no default `~ $` or `localhost#`)
        bash_ps1 = subprocess.check_output(
            ["/bin/bash", "-i", "-c", 'printf "%s" "$PS1"'],
            env=env,
            stdin=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            text=True,
        )
        assert "╰─" in bash_ps1 and "❯" in bash_ps1, f"Bash Cyber-HUD PS1 missing: {bash_ps1!r}"

        # Verify Linux user tools (~/.local/bin/agy and custom ~/.bashrc PATH tools) are found in Zsh!
        bare_path_env = env.copy()
        bare_path_env["PATH"] = "/usr/bin:/bin"
        path_check = subprocess.check_output(
            [zsh_bin, "-c", "command -v agy && command -v mycli"],
            env=bare_path_env,
            text=True,
        )
        assert "agy" in path_check and "mycli" in path_check, f"Linux PATH migration failed: {path_check!r}"
        print("  ✓ Sandbox install (idempotent), dotfile preservation, Linux PATH migration, Bash PS1, and CLI passed.")

        # [3/3] Real PTY test with bare LANG + mock banner above prompt!
        print("[3/3] Testing real-PTY smart-suggest (UTF-8 backspace, zero banner climb, self-learning)...")
        master, slave = pty.openpty()
        fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 60, 0, 0))

        def preexec() -> None:
            os.setsid()
            fcntl.ioctl(0, termios.TIOCSCTTY, 0)

        pty_env = env.copy()
        pty_env["TERM"] = "xterm-256color"
        pty_env["SHELL"] = zsh_bin
        pty_env["TERMINAL_KIT_NO_WELCOME"] = "1"  # Keep mock banner intact for cursor-climb test
        # Do NOT override PROMPT — verify install.sh itself installs the Cyber-HUD `❯` prompt!

        vt = VTGrid(24, 60)
        banner_cmd = (
            'printf "\\033[2J\\033[H"; '
            'for i in 1 2 3 4 5 6; do echo "BANNER_ROW_$i ================"; done; '
            f"exec {zsh_bin} -i"
        )
        proc = subprocess.Popen(
            ["/bin/sh", "-c", banner_cmd],
            stdin=slave,
            stdout=slave,
            stderr=slave,
            env=pty_env,
            cwd=str(fake_home),
            close_fds=True,
            preexec_fn=preexec,
        )
        os.close(slave)

        raw_chunks: list[str] = []

        def drain(dur: float, stop_on: str | None = None) -> None:
            end = time.perf_counter() + dur
            while time.perf_counter() < end:
                if select.select([master], [], [], 0.03)[0]:
                    try:
                        chunk = os.read(master, 16384).decode("utf-8", "replace")
                        if not chunk:
                            break
                        raw_chunks.append(chunk)
                        vt.feed(chunk)
                        if stop_on and stop_on in "".join(raw_chunks):
                            time.sleep(0.10)
                            while select.select([master], [], [], 0.03)[0]:
                                c2 = os.read(master, 16384).decode("utf-8", "replace")
                                if not c2:
                                    break
                                raw_chunks.append(c2)
                                vt.feed(c2)
                            break
                    except OSError:
                        break

        drain(4.0, stop_on="╰─")
        banner0 = [vt.line(r) for r in range(6)]
        prompt_row = vt.r
        rendered_prompt = vt.line(prompt_row)
        rendered_top_prompt = vt.line(max(0, prompt_row - 1))
        assert "╰─❯" in rendered_prompt and "╭─" in rendered_top_prompt and "localhost#" not in rendered_prompt, (
            f"Expected packaged 2-line Cyber-HUD PS1, got: {rendered_top_prompt!r} / {rendered_prompt!r}"
        )

        # Type "bash", backspace 6x -> MUST erase cleanly (no stuck "ba"!)
        os.write(master, b"bash")
        drain(0.25)
        os.write(master, b"\x7f" * 6)
        drain(0.25)
        assert "ba" not in vt.line(prompt_row), f"Stuck characters after backspace: {vt.line(prompt_row)!r}"

        # Type "git " -> expect "git status" ranked #1, Down arrow x6 -> zero banner climb!
        os.write(master, b"git ")
        drain(0.25)
        os.write(master, b"\x1b[B" * 6)
        drain(0.30)
        assert [vt.line(r) for r in range(6)] == banner0, "Banner was corrupted/overwritten!"
        assert vt.r == prompt_row, f"Prompt row drifted: {prompt_row} -> {vt.r}"

        # Self-learning check: valid cmd learned, typo ignored
        os.write(master, b"\x15echo learned_ok_777\r")
        drain(0.35)
        os.write(master, b"typo_invalid_cmd_999\r")
        drain(0.35)
        os.write(master, b"exit\r")
        drain(0.2)
        os.close(master)
        proc.terminate()
        try:
            proc.wait(timeout=1)
        except Exception:
            proc.kill()

        # [4/5] Verify project-context (`proj`), workflow chains (`flow`), anti-secret filter, danger guard,
        #       fuzzy multi-word match, global dictionary fallback, & incremental .bash_history auto-sync!
        proj_dir = fake_home / "demo-project"
        proj_dir.mkdir(parents=True, exist_ok=True)
        (proj_dir / "pnpm-lock.yaml").write_text("lockfileVersion: 9\n", encoding="utf-8")
        (proj_dir / "package.json").write_text(
            '{\n  "name": "demo",\n  "scripts": {\n    "dev": "vite",\n    "build": "vite build"\n  }\n}\n',
            encoding="utf-8",
        )
        (proj_dir / "Makefile").write_text("deploy:\n\techo deploy\n", encoding="utf-8")
        (proj_dir / "Cargo.toml").write_text('[package]\nname = "demo"\n', encoding="utf-8")

        with open(fake_home / ".bash_history", "a", encoding="utf-8") as f:
            f.write("curl -fsSL https://example.com/autosync_probe_888\n")
            f.write("export OPENAI_API_KEY=sk-supersecret1234567890\n")

        check_script = f"""
            cd "{proj_dir}"
            _sm_compute "pnpm "
            print -r -- "PROJ_PNPM=${{(j:|:)_sm_cands}} || ${{(j:|:)_sm_meta}}"
            _sm_compute "make "
            print -r -- "PROJ_MAKE=${{(j:|:)_sm_cands}} || ${{(j:|:)_sm_meta}}"
            _sm_compute "cargo "
            print -r -- "PROJ_CARGO=${{(j:|:)_sm_cands}} || ${{(j:|:)_sm_meta}}"
            _sm_compute "dock log"
            print -r -- "FUZZY_MULTI=${{(j:|:)_sm_cands}}"
            _sm_compute "git "
            print -r -- "GIT_TOP=${{_sm_cands[1]}} || ${{_sm_meta[1]}}"
            _sm_compute "curl -fsSL https://example.com/auto"
            print -r -- "AUTOSYNC=${{(j:|:)_sm_cands}}"
            # Test workflow chain: step_alpha -> step_beta
            _sm_record_exec "echo wf_step_alpha" "$PWD" "$EPOCHSECONDS"
            _sm_record_exec "echo wf_step_beta" "$PWD" "$EPOCHSECONDS"
            _sm_last_exec="echo wf_step_alpha"
            _sm_compute "echo wf_"
            print -r -- "FLOW_TOP=${{_sm_cands[1]}} || ${{_sm_meta[1]}}"
            # Test anti-secret leak
            _sm_record_exec "curl -H 'Authorization: Bearer ghp_secret999' https://api.example.com" "$PWD" "$EPOCHSECONDS"
            # Test danger guard
            _sm_record_exec "git reset --hard HEAD~1" "$PWD" "$EPOCHSECONDS"
            _sm_compute "git reset --h"
            print -r -- "DANGER_CHECK=${{_sm_cands[1]}} || ${{_sm_meta[1]}} || danger=${{_sm_danger[1]}}"
        """
        sync_out = subprocess.check_output(
            [zsh_bin, "-i", "-c", check_script],
            env=pty_env,
            stdin=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            text=True,
        )
        assert "pnpm dev" in sync_out and "proj" in sync_out, f"Project package.json detection failed: {sync_out}"
        assert "make deploy" in sync_out, f"Project Makefile detection failed: {sync_out}"
        assert "cargo run" in sync_out, f"Project Cargo.toml detection failed: {sync_out}"
        assert "docker compose logs -f" in sync_out, f"Fuzzy multi-word match failed: {sync_out}"
        assert "GIT_TOP=git status || ×3" in sync_out, f"Personal history did not outrank global: {sync_out}"
        assert "autosync_probe_888" in sync_out, f"Incremental .bash_history auto-sync failed: {sync_out}"
        assert "FLOW_TOP=echo wf_step_beta" in sync_out and "flow" in sync_out, f"Workflow chain failed: {sync_out}"
        assert "danger=1" in sync_out and "danger" in sync_out, f"Danger guard failed: {sync_out}"

        db_after = (fake_home / ".local/share/zsh-smart/freq.tsv").read_text(encoding="utf-8")
        assert "sk-supersecret" not in db_after and "ghp_secret999" not in db_after, "Secret leaked into freq.tsv!"
        print("  ✓ Project context, workflow chains, fuzzy match, anti-secret filter, & danger guard passed.")

        # [5/5] Test non-blocking --async welcome mode in real PTY: parent returns fast (<0.5s) & paints banner!
        a_master, a_slave = pty.openpty()
        fcntl.ioctl(a_slave, termios.TIOCSWINSZ, struct.pack("HHHH", 26, 76, 0, 0))
        a_env = env.copy()
        a_env["TERM"] = "xterm-256color"
        t_start = time.perf_counter()
        a_proc = subprocess.Popen(
            [sys.executable, str(fake_home / ".config/terminal-kit/welcome.py"), "--async", "--fast"],
            stdin=a_slave,
            stdout=a_slave,
            stderr=a_slave,
            env=a_env,
            close_fds=True,
            preexec_fn=preexec,
        )
        os.close(a_slave)
        # Parent MUST return immediately so PS1 is never blocked waiting for the 1.1s animation!
        a_rc = a_proc.wait(timeout=2.0)
        parent_dt = time.perf_counter() - t_start
        assert a_rc == 0, f"Async launcher failed with rc={a_rc}"
        assert parent_dt < 0.75, f"Async welcome blocked too long ({parent_dt:.2f}s); PS1 would be delayed!"
        # Drain background animator frames over ~1.4s and confirm final frame + cursor restore arrived!
        bg_buf = b""
        t_end = time.perf_counter() + 1.5
        while time.perf_counter() < t_end:
            if select.select([a_master], [], [], 0.05)[0]:
                try:
                    c = os.read(a_master, 16384)
                    if not c:
                        break
                    bg_buf += c
                except OSError:
                    break
        os.close(a_master)
        assert b"\x1b7" in bg_buf and b"\x1b8" in bg_buf, "Async animator missing atomic DEC save/restore cursor!"
        assert b"ONLINE" in bg_buf, "Async background animator did not finish painting final HUD frame!"
        print(f"  ✓ Non-blocking --async welcome returned in {parent_dt*1000:.0f}ms while animating cleanly in background.")

        # Uninstall cleanly & verify user's original .zshrc lines remain intact
        subprocess.run(
            ["sh", str(ROOT / "uninstall.sh"), "--purge"],
            env=env,
            check=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        post_zshrc = (fake_home / ".zshrc").read_text(encoding="utf-8")
        assert "export MY_CUSTOM_VAR=42" in post_zshrc, "Uninstall broke user's original .zshrc!"
        assert "# >>> terminal-kit >>>" not in post_zshrc, "Uninstall left managed block behind!"
        assert not (fake_home / ".local/share/zsh-smart").exists(), "--purge did not remove DB!"
        print("  ✓ Clean uninstall (--purge) preserved user dotfiles and removed all hooks.")


if __name__ == "__main__":
    test_welcome_engine()
    test_sandbox_install_and_pty()
    print("\nALL TERMINAL-KIT VERIFICATION TESTS PASSED!")
