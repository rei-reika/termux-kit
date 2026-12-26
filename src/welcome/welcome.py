#!/usr/bin/env python3
"""
termux-kit — Epic Cyber-HUD Welcome Animation
Zero-dependency, 24-bit TrueColor, responsive, skippable on any keypress.
Works natively on Android Termux as well as PRoot-Distro / Linux terminals.
"""

from __future__ import annotations

import argparse
import datetime
import math
import os
import platform
import random
import select
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

try:
    import termios
    import tty
    HAS_TERMIOS = True
except ImportError:
    HAS_TERMIOS = False


# ---------------------------------------------------------------------------
# Themes (24-bit TrueColor RGB palettes)
# ---------------------------------------------------------------------------
THEMES: dict[str, dict] = {
    "cyber": {
        "face": [(0, 245, 255), (140, 82, 255), (255, 42, 133)],
        "shadow": (74, 38, 128),
        "border": [(0, 229, 255), (168, 85, 247), (255, 42, 133)],
        "accent": (0, 245, 255),
        "accent2": (255, 77, 166),
        "muted": (110, 122, 154),
        "text": (228, 236, 255),
        "glint": (255, 248, 220),
        "rain": (0, 200, 230),
        "tag": "CYBER // NEURAL SHELL",
    },
    "matrix": {
        "face": [(185, 255, 102), (0, 235, 118), (0, 180, 140)],
        "shadow": (14, 92, 54),
        "border": [(0, 255, 128), (0, 195, 110), (120, 255, 120)],
        "accent": (0, 255, 136),
        "accent2": (180, 255, 90),
        "muted": (82, 138, 104),
        "text": (214, 255, 228),
        "glint": (240, 255, 244),
        "rain": (0, 220, 100),
        "tag": "MATRIX // CONSTRUCT",
    },
    "aurora": {
        "face": [(0, 255, 198), (56, 182, 255), (255, 94, 188)],
        "shadow": (42, 68, 122),
        "border": [(0, 255, 198), (94, 158, 255), (255, 110, 199)],
        "accent": (0, 255, 198),
        "accent2": (255, 110, 199),
        "muted": (116, 132, 168),
        "text": (232, 244, 255),
        "glint": (255, 255, 255),
        "rain": (80, 220, 255),
        "tag": "AURORA // BOREALIS OS",
    },
    "ember": {
        "face": [(255, 224, 71), (255, 123, 0), (235, 35, 85)],
        "shadow": (118, 32, 24),
        "border": [(255, 196, 0), (255, 94, 0), (235, 35, 85)],
        "accent": (255, 185, 35),
        "accent2": (255, 72, 88),
        "muted": (152, 116, 104),
        "text": (255, 240, 228),
        "glint": (255, 252, 232),
        "rain": (255, 140, 40),
        "tag": "EMBER // SOLAR CORE",
    },
    "synth": {
        "face": [(0, 215, 255), (196, 69, 255), (255, 95, 109)],
        "shadow": (88, 28, 120),
        "border": [(0, 215, 255), (196, 69, 255), (255, 140, 82)],
        "accent": (196, 98, 255),
        "accent2": (0, 225, 255),
        "muted": (132, 114, 164),
        "text": (240, 232, 255),
        "glint": (255, 245, 255),
        "rain": (200, 90, 255),
        "tag": "SYNTHWAVE // OVERDRIVE",
    },
}

# ---------------------------------------------------------------------------
# Precision-aligned Block-Art Logos (strictly single-column glyphs)
# ---------------------------------------------------------------------------
LOGO_WIDE = [
    "████████╗███████╗██████╗ ███╗   ███╗██╗   ██╗██╗  ██╗",
    "╚══██╔══╝██╔════╝██╔══██╗████╗ ████║██║   ██║╚██╗██╔╝",
    "   ██║   █████╗  ██████╔╝██╔████╔██║██║   ██║ ╚███╔╝ ",
    "   ██║   ██╔══╝  ██╔══██╗██║╚██╔╝██║██║   ██║ ██╔██╗ ",
    "   ██║   ███████╗██║  ██║██║ ╚═╝ ██║╚██████╔╝██╔╝ ██╗",
    "   ╚═╝   ╚══════╝╚═╝  ╚═╝╚═╝     ╚═╝ ╚═════╝ ╚═╝  ╚═╝",
]  # 53 cols wide

LOGO_COMPACT = [
    "▀▀█▀▀ █▀▀▀ █▀▀▄ █▄ ▄█ █  █ ▀▄ ▄▀",
    "  █   █▀▀  █▄▄▀ █ ▀ █ █  █  ▄▀▄ ",
    "  ▀   ▀▀▀▀ ▀  ▀ ▀   ▀ ▀▀▀▀ ▀   ▀",
]  # 32 cols wide

LOGO_MINI = [
    "◈ T E R M U X ◈",
]

SHADOW_CHARS = set("╗╔║╚╝═")
FACE_CHARS = set("█▀▄")
# Strictly single-width glyphs (half-width katakana + cyber symbols) for zero border jitter
GLITCH_GLYPHS = "01░▒▓ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄ◇◆╳┼≡∆λΩ"


def _resolve_config_dir() -> Path:
    env_dir = os.environ.get("TERMUX_KIT_CONF_DIR")
    if env_dir:
        return Path(env_dir)
    home = Path.home()
    termux_dir = home / ".termux"
    if termux_dir.exists() or "com.termux" in os.environ.get("PREFIX", ""):
        return termux_dir
    return Path(os.environ.get("XDG_CONFIG_HOME", str(home / ".config"))) / "termux-kit"


CONF_DIR = _resolve_config_dir()
CONF_PATH = CONF_DIR / "welcome.conf"
CACHE_PATH = CONF_DIR / ".welcome_device_cache"


# ---------------------------------------------------------------------------
# Color & Easing Helpers
# ---------------------------------------------------------------------------
def fg(r: int, g: int, b: int) -> str:
    return f"\033[38;2;{r};{g};{b}m"


def fg_bold(r: int, g: int, b: int) -> str:
    return f"\033[1;38;2;{r};{g};{b}m"


RESET = "\033[0m"


def clamp(v: float, lo: float = 0.0, hi: float = 1.0) -> float:
    return lo if v < lo else (hi if v > hi else v)


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def lerp_rgb(c1: tuple[int, int, int], c2: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    t = clamp(t)
    return (
        int(c1[0] + (c2[0] - c1[0]) * t),
        int(c1[1] + (c2[1] - c1[1]) * t),
        int(c1[2] + (c2[2] - c1[2]) * t),
    )


def gradient_rgb(stops: list[tuple[int, int, int]], t: float) -> tuple[int, int, int]:
    t = clamp(t)
    if len(stops) == 1:
        return stops[0]
    scaled = t * (len(stops) - 1)
    idx = min(int(scaled), len(stops) - 2)
    frac = scaled - idx
    return lerp_rgb(stops[idx], stops[idx + 1], frac)


def ease_out_cubic(t: float) -> float:
    t = clamp(t)
    return 1.0 - (1.0 - t) ** 3


def ease_in_out_sine(t: float) -> float:
    t = clamp(t)
    return -(math.cos(math.pi * t) - 1.0) / 2.0


def scale_rgb(c: tuple[int, int, int], factor: float) -> tuple[int, int, int]:
    return (
        min(255, max(0, int(c[0] * factor))),
        min(255, max(0, int(c[1] * factor))),
        min(255, max(0, int(c[2] * factor))),
    )


# ---------------------------------------------------------------------------
# Fast System Telemetry Collector
# ---------------------------------------------------------------------------
def get_device_info() -> tuple[str, str]:
    """Read Android/OS model & version once and cache to avoid subprocess lag."""
    try:
        if CACHE_PATH.exists():
            lines = CACHE_PATH.read_text(encoding="utf-8").splitlines()
            if len(lines) >= 2 and lines[0]:
                return lines[0], lines[1]
    except Exception:
        pass

    model = ""
    os_ver = ""
    getprop = "/system/bin/getprop"
    if os.path.exists(getprop):
        try:
            model = subprocess.check_output(
                [getprop, "ro.product.model"], timeout=0.35, text=True
            ).strip()
            android_ver = subprocess.check_output(
                [getprop, "ro.build.version.release"], timeout=0.35, text=True
            ).strip()
            if android_ver:
                os_ver = f"Android {android_ver}"
        except Exception:
            pass

    if not model:
        model = platform.node() or "Linux"
    if not os_ver:
        os_ver = f"{platform.system()} {platform.release().split('-')[0]}"

    try:
        CACHE_PATH.parent.mkdir(parents=True, exist_ok=True)
        CACHE_PATH.write_text(f"{model}\n{os_ver}\n", encoding="utf-8")
    except Exception:
        pass

    return model, os_ver


def collect_telemetry() -> dict:
    # Memory from /proc/meminfo
    mem_total_kb = 0
    mem_avail_kb = 0
    try:
        with open("/proc/meminfo", "r", encoding="utf-8") as f:
            for line in f:
                if line.startswith("MemTotal:"):
                    mem_total_kb = int(line.split()[1])
                elif line.startswith("MemAvailable:"):
                    mem_avail_kb = int(line.split()[1])
                if mem_total_kb and mem_avail_kb:
                    break
    except Exception:
        pass

    if mem_total_kb > 0:
        mem_used_gb = (mem_total_kb - mem_avail_kb) / (1024 * 1024)
        mem_total_gb = mem_total_kb / (1024 * 1024)
        mem_pct = clamp((mem_total_kb - mem_avail_kb) / mem_total_kb)
    else:
        mem_used_gb, mem_total_gb, mem_pct = 0.0, 0.0, 0.0

    # Disk usage
    disk_path = str(Path.home())
    try:
        du = shutil.disk_usage(disk_path)
        disk_used_gb = du.used / (1024**3)
        disk_total_gb = du.total / (1024**3)
        disk_pct = clamp(du.used / du.total) if du.total else 0.0
    except Exception:
        disk_used_gb, disk_total_gb, disk_pct = 0.0, 0.0, 0.0

    # Uptime (uses CLOCK_BOOTTIME fallback on Android 16 where /proc/uptime is restricted)
    uptime_str = "--"
    secs = None
    try:
        with open("/proc/uptime", "r", encoding="utf-8") as f:
            secs = int(float(f.read().split()[0]))
    except Exception:
        try:
            clk = getattr(time, "CLOCK_BOOTTIME", getattr(time, "CLOCK_MONOTONIC", None))
            if clk is not None:
                secs = int(time.clock_gettime(clk))
        except Exception:
            pass
    if secs is not None:
        days, rem = divmod(secs, 86400)
        hours, rem = divmod(rem, 3600)
        mins = rem // 60
        if days > 0:
            uptime_str = f"{days}d {hours}h {mins}m"
        elif hours > 0:
            uptime_str = f"{hours}h {mins}m"
        else:
            uptime_str = f"{mins}m"

    now = datetime.datetime.now()
    hour = now.hour
    if 5 <= hour < 12:
        greeting = "GOOD MORNING"
    elif 12 <= hour < 17:
        greeting = "GOOD AFTERNOON"
    elif 17 <= hour < 22:
        greeting = "GOOD EVENING"
    else:
        greeting = "NIGHT SHIFT"

    model, os_ver = get_device_info()
    shell_name = os.path.basename(os.environ.get("SHELL", "zsh"))
    termux_ver = os.environ.get("TERMUX_VERSION", "")

    return {
        "arch": platform.machine() or "aarch64",
        "cores": os.cpu_count() or 1,
        "mem_used": mem_used_gb,
        "mem_total": mem_total_gb,
        "mem_pct": mem_pct,
        "disk_used": disk_used_gb,
        "disk_total": disk_total_gb,
        "disk_pct": disk_pct,
        "uptime": uptime_str,
        "model": model,
        "os_ver": os_ver,
        "shell": shell_name,
        "termux_ver": termux_ver,
        "greeting": greeting,
        "time": now.strftime("%H:%M"),
        "date": now.strftime("%a %d %b"),
    }


# ---------------------------------------------------------------------------
# Config Handling
# ---------------------------------------------------------------------------
def load_saved_theme() -> str:
    try:
        if CONF_PATH.exists():
            for line in CONF_PATH.read_text(encoding="utf-8").splitlines():
                line = line.strip()
                if line.startswith("theme="):
                    val = line.split("=", 1)[1].strip().lower()
                    if val in THEMES or val == "random":
                        return val
    except Exception:
        pass
    return "cyber"


def save_theme(name: str) -> None:
    CONF_PATH.parent.mkdir(parents=True, exist_ok=True)
    kept: list[str] = []
    if CONF_PATH.exists():
        for line in CONF_PATH.read_text(encoding="utf-8").splitlines():
            if not line.strip().startswith("theme="):
                kept.append(line)
    kept.insert(0, f"theme={name}")
    CONF_PATH.write_text("\n".join(kept) + "\n", encoding="utf-8")


# ---------------------------------------------------------------------------
# Frame Renderer
# ---------------------------------------------------------------------------
def make_bar(pct: float, width: int, theme: dict) -> str:
    pct = clamp(pct)
    filled = int(round(pct * width))
    empty = max(0, width - filled)

    if pct >= 0.85:
        bar_stops = [theme["accent"], (255, 165, 0), (255, 64, 96)]
    elif pct >= 0.65:
        bar_stops = [theme["accent"], theme["accent2"], (255, 190, 60)]
    else:
        bar_stops = [theme["accent"], theme["accent2"]]

    parts = []
    for i in range(filled):
        t = i / max(1, width - 1)
        c = gradient_rgb(bar_stops, t)
        parts.append(f"{fg(*c)}━")
    if empty:
        parts.append(f"{fg(*scale_rgb(theme['muted'], 0.55))}{'─' * empty}")
    parts.append(RESET)
    return "".join(parts)


def pad_visible(colored: str, visible_len: int, inner_w: int, align: str = "left") -> str:
    pad = max(0, inner_w - visible_len)
    if align == "center":
        left = pad // 2
        right = pad - left
        return (" " * left) + colored + (" " * right)
    return colored + (" " * pad)


def render_frame(
    progress: float,
    cols: int,
    theme: dict,
    tel: dict,
    rng_seed_cells: list[list[float]],
    rain_cols: list[tuple[float, float]],
    is_final: bool = False,
) -> str:
    """Render a single complete frame as one ANSI string (zero flicker)."""
    if cols >= 60:
        tier = "wide"
        logo = LOGO_WIDE
        box_w = min(cols - 2, 62)
    elif cols >= 38:
        tier = "compact"
        logo = LOGO_COMPACT
        box_w = min(cols - 2, 46)
    else:
        tier = "mini"
        logo = LOGO_MINI
        box_w = max(24, cols - 2)

    inner_w = box_w - 2
    left_margin = " " * max(0, (cols - box_w) // 2)

    p_frame = 1.0 if is_final else ease_out_cubic(progress / 0.28)
    p_decrypt = 1.0 if is_final else clamp((progress - 0.20) / 0.42)
    p_hud = 1.0 if is_final else ease_out_cubic((progress - 0.54) / 0.30)
    p_shimmer = -1.0 if is_final else (progress - 0.80) / 0.20

    lines: list[str] = []

    # --- Top Border ---
    tag_text = f" {theme['tag']} "
    if len(tag_text) > inner_w - 6:
        tag_text = " TERMUX OS "
    if p_frame < 1.0:
        span = int(round(inner_w * p_frame))
        side_pad = (inner_w - span) // 2
        right_pad = inner_w - span - side_pad
        bar_chars = []
        for i in range(span):
            c = gradient_rgb(theme["border"], i / max(1, span - 1))
            bar_chars.append(f"{fg(*c)}─")
        if span >= 2:
            c0 = theme["border"][0]
            c1 = theme["border"][-1]
            top_line = (
                f"{left_margin}{' ' * side_pad}"
                f"{fg(*c0)}╭{''.join(bar_chars[1:-1])}{fg(*c1)}╮{RESET}"
                f"{' ' * right_pad}"
            )
        else:
            top_line = f"{left_margin}{' ' * (inner_w // 2)}{fg(*theme['glint'])}✦{RESET}"
    else:
        dash_total = inner_w - len(tag_text)
        left_d = max(2, dash_total // 2)
        right_d = max(0, dash_total - left_d)
        top_buf = [f"{left_margin}{fg(*theme['border'][0])}╭"]
        for i in range(left_d):
            t = i / max(1, inner_w)
            top_buf.append(f"{fg(*gradient_rgb(theme['border'], t))}─")
        top_buf.append(f"{fg_bold(*theme['accent'])}{tag_text}")
        for i in range(right_d):
            t = (left_d + len(tag_text) + i) / max(1, inner_w)
            top_buf.append(f"{fg(*gradient_rgb(theme['border'], t))}─")
        top_buf.append(f"{fg(*theme['border'][-1])}╮{RESET}")
        top_line = "".join(top_buf)

    lines.append("")
    lines.append(top_line)

    def wrap_row(content: str, vis_len: int, row_t: float, align: str = "left") -> str:
        if p_frame < 0.85:
            b_alpha = clamp((p_frame - 0.35) / 0.5)
            bc_l = scale_rgb(theme["border"][0], b_alpha)
            bc_r = scale_rgb(theme["border"][-1], b_alpha)
        else:
            bc_l = gradient_rgb(theme["border"], row_t * 0.45)
            bc_r = gradient_rgb(theme["border"], 1.0 - row_t * 0.45)
        body = pad_visible(content, vis_len, inner_w, align=align)
        return f"{left_margin}{fg(*bc_l)}│{RESET}{body}{fg(*bc_r)}│{RESET}"

    lines.append(wrap_row("", 0, 0.05))

    # --- Logo Block ---
    logo_h = len(logo)
    logo_w = max(len(r) for r in logo)
    wave_phase = 0.0 if is_final else (progress * 1.4)
    laser_col = p_decrypt * (logo_w + 5) - 2.5

    for r_idx, raw_row in enumerate(logo):
        row_padded = raw_row.ljust(logo_w)
        row_buf: list[str] = []

        for c_idx, ch in enumerate(row_padded):
            nx = c_idx / max(1, logo_w - 1)
            ny = r_idx / max(1, logo_h - 1)

            if is_final:
                if ch == " ":
                    row_buf.append(" ")
                elif ch in SHADOW_CHARS:
                    sc = lerp_rgb(theme["shadow"], gradient_rgb(theme["face"], nx), 0.22)
                    row_buf.append(f"{fg(*sc)}{ch}")
                else:
                    base_c = gradient_rgb(theme["face"], clamp(nx * 0.85 + ny * 0.15))
                    row_buf.append(f"{fg_bold(*base_c)}{ch}")
                continue

            cell_jitter = rng_seed_cells[r_idx % len(rng_seed_cells)][c_idx % len(rng_seed_cells[0])]
            reveal_threshold = c_idx + (cell_jitter - 0.5) * 3.0

            if progress < 0.22 or laser_col < reveal_threshold - 2.2:
                speed, offset = rain_cols[c_idx % len(rain_cols)]
                drop_y = (progress * speed * 14.0 + offset) % (logo_h + 4.0)
                dist = drop_y - r_idx
                if 0.0 <= dist < 0.9:
                    g = GLITCH_GLYPHS[int((progress * 45 + c_idx * 7 + r_idx * 13)) % len(GLITCH_GLYPHS)]
                    row_buf.append(f"{fg_bold(*theme['glint'])}{g}")
                elif 0.9 <= dist < 3.2:
                    fade = 1.0 - (dist - 0.9) / 2.3
                    g = GLITCH_GLYPHS[int((progress * 28 + c_idx * 11 + r_idx * 5)) % len(GLITCH_GLYPHS)]
                    row_buf.append(f"{fg(*scale_rgb(theme['rain'], fade * 0.85))}{g}")
                else:
                    row_buf.append(" ")
            elif abs(laser_col - c_idx) <= 1.25 and p_decrypt < 0.98:
                if ch == " ":
                    row_buf.append(f"{fg(*scale_rgb(theme['accent'], 0.45))}┆")
                else:
                    g = GLITCH_GLYPHS[int((progress * 60 + c_idx * 3 + r_idx * 9)) % len(GLITCH_GLYPHS)]
                    row_buf.append(f"{fg_bold(*theme['glint'])}{g}")
            else:
                if ch == " ":
                    row_buf.append(" ")
                else:
                    shimmer_boost = 0.0
                    if 0.0 <= p_shimmer <= 1.0:
                        diag = nx * 0.78 + ny * 0.22
                        beam_pos = lerp(-0.22, 1.22, ease_in_out_sine(p_shimmer))
                        d = abs(diag - beam_pos)
                        if d < 0.14:
                            shimmer_boost = (1.0 - d / 0.14) ** 2

                    grad_t = (nx * 0.85 + ny * 0.15 + math.sin(wave_phase * math.pi) * 0.12) % 1.0
                    if ch in SHADOW_CHARS:
                        sc = lerp_rgb(theme["shadow"], gradient_rgb(theme["face"], nx), 0.22)
                        if shimmer_boost > 0:
                            sc = lerp_rgb(sc, theme["glint"], shimmer_boost * 0.55)
                        row_buf.append(f"{fg(*sc)}{ch}")
                    else:
                        base_c = gradient_rgb(theme["face"], clamp(grad_t))
                        if shimmer_boost > 0:
                            base_c = lerp_rgb(base_c, theme["glint"], shimmer_boost * 0.88)
                        row_buf.append(f"{fg_bold(*base_c)}{ch}")

        row_str = "".join(row_buf) + RESET
        lines.append(wrap_row(row_str, logo_w, 0.15 + (r_idx / max(1, logo_h)) * 0.35, align="center"))

    # --- Subtitle / Greeting Line ---
    if p_decrypt > 0.55 or is_final:
        sub_alpha = 1.0 if is_final else clamp((p_decrypt - 0.55) / 0.35)
        sub_plain = f"✦ {tel['greeting']} • {tel['date']} {tel['time']} ✦"
        if len(sub_plain) > inner_w - 2:
            sub_plain = f"✦ {tel['greeting']} • {tel['time']} ✦"
        if len(sub_plain) > inner_w - 2:
            sub_plain = f"{tel['greeting']} {tel['time']}"
        c_sub = scale_rgb(theme["text"], sub_alpha)
        c_star = scale_rgb(theme["accent2"], sub_alpha)
        if sub_plain.startswith("✦"):
            inner_sub = sub_plain[1:-1]
            sub_colored = f"{fg(*c_star)}✦{fg(*c_sub)}{inner_sub}{fg(*c_star)}✦{RESET}"
        else:
            sub_colored = f"{fg(*c_sub)}{sub_plain}{RESET}"
        lines.append(wrap_row(sub_colored, len(sub_plain), 0.55, align="center"))
    else:
        lines.append(wrap_row("", 0, 0.55))

    # --- Mid Divider ---
    div_alpha = 1.0 if is_final else clamp((progress - 0.45) / 0.20)
    div_c = scale_rgb(theme["muted"], div_alpha * 0.8)
    div_l = scale_rgb(theme["border"][0], max(0.25, div_alpha))
    div_r = scale_rgb(theme["border"][-1], max(0.25, div_alpha))
    lines.append(
        f"{left_margin}{fg(*div_l)}├{fg(*div_c)}{'─' * inner_w}{fg(*div_r)}┤{RESET}"
    )

    # --- Telemetry HUD Rows ---
    hud_alpha = 1.0 if is_final else p_hud
    lbl_c = scale_rgb(theme["accent"], hud_alpha)
    val_c = scale_rgb(theme["text"], hud_alpha)
    dim_c = scale_rgb(theme["muted"], hud_alpha)

    if tier == "wide":
        left_plain = f"  SYS   {tel['model']} ({tel['os_ver']})"
        right_plain = f"CPU  {tel['cores']}x {tel['arch']}  "
        gap = max(2, inner_w - len(left_plain) - len(right_plain))
        if len(left_plain) + len(right_plain) + 2 > inner_w:
            left_plain = f"  SYS   {tel['model']}"
            gap = max(2, inner_w - len(left_plain) - len(right_plain))
        r1 = (
            f"  {fg_bold(*lbl_c)}SYS{RESET}   {fg(*val_c)}{left_plain[8:]}"
            f"{' ' * gap}"
            f"{fg_bold(*lbl_c)}CPU{RESET}  {fg(*val_c)}{tel['cores']}x {tel['arch']}  {RESET}"
        )
        lines.append(wrap_row(r1, len(left_plain) + gap + len(right_plain), 0.68))

        bar_w = max(10, inner_w - 31)
        anim_mem_pct = tel["mem_pct"] * hud_alpha
        mem_num = f"{tel['mem_used']:.1f}/{tel['mem_total']:.1f}G ({int(round(anim_mem_pct * 100)):2d}%)"
        mem_bar = make_bar(anim_mem_pct, bar_w, theme) if hud_alpha > 0.05 else (" " * bar_w)
        r2_plain_len = 2 + 3 + 3 + bar_w + 2 + len(mem_num) + 2
        pad_mid = max(1, inner_w - r2_plain_len + 2)
        r2 = (
            f"  {fg_bold(*lbl_c)}MEM{RESET}   {mem_bar}{' ' * pad_mid}"
            f"{fg(*val_c)}{mem_num}  {RESET}"
        )
        lines.append(wrap_row(r2, 8 + bar_w + pad_mid + len(mem_num) + 2, 0.76))

        anim_disk_pct = tel["disk_pct"] * hud_alpha
        disk_num = f"{tel['disk_used']:.0f}/{tel['disk_total']:.0f}G ({int(round(anim_disk_pct * 100)):2d}%)"
        disk_bar = make_bar(anim_disk_pct, bar_w, theme) if hud_alpha > 0.05 else (" " * bar_w)
        r3_plain_len = 2 + 3 + 3 + bar_w + 2 + len(disk_num) + 2
        pad_mid3 = max(1, inner_w - r3_plain_len + 2)
        r3 = (
            f"  {fg_bold(*lbl_c)}DSK{RESET}   {disk_bar}{' ' * pad_mid3}"
            f"{fg(*val_c)}{disk_num}  {RESET}"
        )
        lines.append(wrap_row(r3, 8 + bar_w + pad_mid3 + len(disk_num) + 2, 0.84))

        if is_final or progress >= 0.85:
            status_txt = "● ONLINE"
            st_c = (0, 245, 148)
        elif progress >= 0.65:
            status_txt = "◐ SYNCING"
            st_c = theme["accent2"]
        else:
            status_txt = "◌ BOOTING"
            st_c = theme["muted"]

        sh_part = f"  UP    {tel['uptime']}  •  SH {tel['shell']}"
        st_part = f"{status_txt}  "
        gap4 = max(1, inner_w - len(sh_part) - len(st_part))
        r4 = (
            f"  {fg_bold(*lbl_c)}UP{RESET}    {fg(*val_c)}{tel['uptime']}"
            f"  {fg(*dim_c)}•{RESET}  {fg_bold(*lbl_c)}SH{RESET} {fg(*val_c)}{tel['shell']}"
            f"{' ' * gap4}{fg_bold(*st_c)}{st_part}{RESET}"
        )
        lines.append(wrap_row(r4, len(sh_part) + gap4 + len(st_part), 0.92))

    elif tier == "compact":
        sys_txt = f" {tel['model']} • {tel['cores']}c {tel['arch']} • {tel['uptime']}"
        if len(sys_txt) > inner_w - 1:
            sys_txt = f" {tel['model']} • {tel['cores']}c • {tel['uptime']}"
        lines.append(wrap_row(f"{fg(*val_c)}{sys_txt}{RESET}", len(sys_txt), 0.70, align="center"))

        bar_w = max(8, inner_w - 22)
        anim_mem_pct = tel["mem_pct"] * hud_alpha
        mem_txt = f"{tel['mem_used']:.1f}/{tel['mem_total']:.1f}G"
        mem_bar = make_bar(anim_mem_pct, bar_w, theme) if hud_alpha > 0.05 else (" " * bar_w)
        r_mem_len = 6 + bar_w + 2 + len(mem_txt)
        r_mem = f" {fg_bold(*lbl_c)}MEM{RESET}  {mem_bar}  {fg(*val_c)}{mem_txt}{RESET}"
        lines.append(wrap_row(r_mem, r_mem_len, 0.80, align="center"))

        anim_disk_pct = tel["disk_pct"] * hud_alpha
        disk_txt = f"{tel['disk_used']:.0f}/{tel['disk_total']:.0f}G"
        disk_bar = make_bar(anim_disk_pct, bar_w, theme) if hud_alpha > 0.05 else (" " * bar_w)
        r_dsk_len = 6 + bar_w + 2 + len(disk_txt)
        r_dsk = f" {fg_bold(*lbl_c)}DSK{RESET}  {disk_bar}  {fg(*val_c)}{disk_txt}{RESET}"
        lines.append(wrap_row(r_dsk, r_dsk_len, 0.88, align="center"))

    else:
        t1 = f"MEM {int(tel['mem_pct']*100)}% • DSK {int(tel['disk_pct']*100)}%"
        t2 = f"{tel['cores']}c {tel['arch']} • UP {tel['uptime']}"
        lines.append(wrap_row(f"{fg(*val_c)}{t1}{RESET}", len(t1), 0.75, align="center"))
        lines.append(wrap_row(f"{fg(*dim_c)}{t2}{RESET}", len(t2), 0.88, align="center"))

    # --- Bottom Border ---
    hint = " termux-kit theme <name> " if is_final and inner_w >= 34 else ""
    if p_frame < 1.0:
        span = int(round(inner_w * p_frame))
        side_pad = (inner_w - span) // 2
        right_pad = inner_w - span - side_pad
        bar_chars = []
        for i in range(span):
            c = gradient_rgb(theme["border"], 1.0 - (i / max(1, span - 1)))
            bar_chars.append(f"{fg(*c)}─")
        if span >= 2:
            bot_line = (
                f"{left_margin}{' ' * side_pad}"
                f"{fg(*theme['border'][0])}╰{''.join(bar_chars[1:-1])}{fg(*theme['border'][-1])}╯{RESET}"
                f"{' ' * right_pad}"
            )
        else:
            bot_line = f"{left_margin}{' ' * (inner_w // 2)}{fg(*theme['glint'])}✦{RESET}"
    else:
        dash_total = inner_w - len(hint)
        left_d = dash_total // 2
        right_d = dash_total - left_d
        bot_buf = [f"{left_margin}{fg(*theme['border'][0])}╰"]
        for i in range(left_d):
            t = i / max(1, inner_w)
            bot_buf.append(f"{fg(*gradient_rgb(theme['border'], t))}─")
        if hint:
            bot_buf.append(f"{fg(*scale_rgb(theme['muted'], 0.9))}{hint}")
        for i in range(right_d):
            t = (left_d + len(hint) + i) / max(1, inner_w)
            bot_buf.append(f"{fg(*gradient_rgb(theme['border'], t))}─")
        bot_buf.append(f"{fg(*theme['border'][-1])}╯{RESET}")
        bot_line = "".join(bot_buf)

    lines.append(bot_line)
    lines.append("")

    return "\n".join(lines)


# ---------------------------------------------------------------------------
# Animation Loop with Safe Terminal Handling & Instant Keypress Skip
# ---------------------------------------------------------------------------
def run_animation(theme_name: str, duration: float, static: bool, clear: bool) -> None:
    if theme_name == "random":
        theme_name = random.choice(list(THEMES.keys()))
    theme = THEMES.get(theme_name, THEMES["cyber"])

    tel = collect_telemetry()
    cols = shutil.get_terminal_size((80, 24)).columns

    rng = random.Random()
    rng_seed_cells = [[rng.random() for _ in range(60)] for _ in range(8)]
    rain_cols = [(rng.uniform(0.75, 1.45), rng.uniform(0.0, 10.0)) for _ in range(60)]

    is_tty = sys.stdout.isatty() and sys.stdin.isatty()

    if static or not is_tty or duration <= 0:
        if clear and is_tty:
            sys.stdout.write("\033[2J\033[H")
        sys.stdout.write(render_frame(1.0, cols, theme, tel, rng_seed_cells, rain_cols, is_final=True))
        sys.stdout.flush()
        return

    old_termios = None
    interrupted = False

    def handle_sigint(_signum, _frame):
        nonlocal interrupted
        interrupted = True

    prev_sigint = signal.signal(signal.SIGINT, handle_sigint)

    try:
        if HAS_TERMIOS:
            fd = sys.stdin.fileno()
            old_termios = termios.tcgetattr(fd)
            tty.setcbreak(fd)

        prefix = "\033[?25l\033[2J\033[H" if clear else "\033[?25l"
        sys.stdout.write(prefix)
        sys.stdout.flush()

        fps = 36.0
        frame_dt = 1.0 / fps
        start_t = time.perf_counter()

        while not interrupted:
            now = time.perf_counter()
            elapsed = now - start_t
            progress = min(1.0, elapsed / duration)

            cols = shutil.get_terminal_size((80, 24)).columns

            frame_str = render_frame(
                progress=progress,
                cols=cols,
                theme=theme,
                tel=tel,
                rng_seed_cells=rng_seed_cells,
                rain_cols=rain_cols,
                is_final=False,
            )

            cleaned = "\n".join(line + "\033[K" for line in frame_str.split("\n"))
            sys.stdout.write("\033[H" + cleaned)
            sys.stdout.flush()

            if progress >= 1.0:
                break

            next_tick = start_t + (int(elapsed / frame_dt) + 1) * frame_dt
            wait_s = max(0.0, next_tick - time.perf_counter())
            try:
                ready, _, _ = select.select([sys.stdin], [], [], wait_s)
                if ready:
                    os.read(sys.stdin.fileno(), 32)
                    break
            except Exception:
                if wait_s > 0:
                    time.sleep(wait_s)

        cols = shutil.get_terminal_size((80, 24)).columns
        final_frame = render_frame(
            progress=1.0,
            cols=cols,
            theme=theme,
            tel=tel,
            rng_seed_cells=rng_seed_cells,
            rain_cols=rain_cols,
            is_final=True,
        )
        cleaned_final = "\n".join(line + "\033[K" for line in final_frame.split("\n"))
        sys.stdout.write("\033[H" + cleaned_final + "\033[J")
        sys.stdout.flush()

    finally:
        sys.stdout.write(RESET + "\033[?25h")
        sys.stdout.flush()
        if HAS_TERMIOS and old_termios is not None:
            try:
                termios.tcsetattr(sys.stdin.fileno(), termios.TCSADRAIN, old_termios)
            except Exception:
                pass
        signal.signal(signal.SIGINT, prev_sigint)


# ---------------------------------------------------------------------------
# CLI Entry Point
# ---------------------------------------------------------------------------
def main() -> None:
    parser = argparse.ArgumentParser(
        prog="welcome",
        description="termux-kit Cyber-HUD Welcome Animation",
    )
    valid_themes = list(THEMES.keys()) + ["random"]
    parser.add_argument(
        "-t", "--theme",
        choices=valid_themes,
        default=None,
        help=f"Preview with theme ({', '.join(valid_themes)})",
    )
    parser.add_argument(
        "--set-theme",
        choices=valid_themes,
        default=None,
        help="Save default theme for future sessions",
    )
    parser.add_argument(
        "--fast",
        action="store_true",
        help="Snappy 1.1s animation mode",
    )
    parser.add_argument(
        "--static",
        action="store_true",
        help="Render final HUD immediately without animation",
    )
    parser.add_argument(
        "--no-clear",
        action="store_true",
        help="Do not clear screen before rendering",
    )
    parser.add_argument(
        "--width",
        type=int,
        default=None,
        help="Simulate a specific terminal width (for testing)",
    )
    args = parser.parse_args()

    if args.set_theme:
        save_theme(args.set_theme)
        theme_name = args.set_theme
    else:
        theme_name = args.theme or load_saved_theme()

    duration = 1.1 if args.fast else 2.2

    if args.width is not None:
        orig_gts = shutil.get_terminal_size
        shutil.get_terminal_size = lambda fallback=(80, 24): os.terminal_size((args.width, fallback[1]))
        try:
            run_animation(theme_name, duration, static=args.static, clear=not args.no_clear)
        finally:
            shutil.get_terminal_size = orig_gts
    else:
        run_animation(theme_name, duration, static=args.static, clear=not args.no_clear)


if __name__ == "__main__":
    main()
