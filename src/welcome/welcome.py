#!/usr/bin/env python3
"""
terminal-kit — Epic Cyber-HUD Welcome Animation for Termux & Native Linux Distros
Zero-dependency, 24-bit TrueColor (with 256-color fallback), auto-detects OS/distro
& terminal emulator, responsive across wide/portrait/narrow screens, skippable anytime.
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
# Themes (24-bit TrueColor RGB palettes — classic + Linux distro palettes)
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
    # --- Native Linux Distro Signature Palettes ---
    "arch": {
        "face": [(23, 147, 209), (0, 212, 255), (156, 236, 255)],
        "shadow": (18, 66, 108),
        "border": [(23, 147, 209), (0, 212, 255), (96, 180, 255)],
        "accent": (0, 212, 255),
        "accent2": (23, 147, 209),
        "muted": (98, 128, 156),
        "text": (228, 244, 255),
        "glint": (245, 252, 255),
        "rain": (23, 180, 240),
        "tag": "ARCH // ROLLING EDGE",
    },
    "debian": {
        "face": [(255, 56, 112), (215, 10, 83), (168, 30, 122)],
        "shadow": (104, 16, 48),
        "border": [(215, 10, 83), (255, 72, 134), (178, 58, 154)],
        "accent": (255, 72, 134),
        "accent2": (255, 160, 190),
        "muted": (146, 106, 124),
        "text": (255, 236, 242),
        "glint": (255, 248, 252),
        "rain": (235, 40, 105),
        "tag": "DEBIAN // UNIVERSAL OS",
    },
    "ubuntu": {
        "face": [(255, 159, 28), (233, 84, 32), (164, 46, 134)],
        "shadow": (102, 32, 62),
        "border": [(233, 84, 32), (255, 138, 42), (148, 42, 126)],
        "accent": (255, 134, 48),
        "accent2": (196, 86, 174),
        "muted": (148, 114, 118),
        "text": (255, 242, 234),
        "glint": (255, 250, 236),
        "rain": (233, 104, 42),
        "tag": "UBUNTU // HUMANITY OS",
    },
    "fedora": {
        "face": [(60, 110, 180), (81, 162, 218), (186, 232, 255)],
        "shadow": (28, 54, 104),
        "border": [(60, 110, 180), (81, 162, 218), (120, 200, 255)],
        "accent": (81, 180, 240),
        "accent2": (186, 232, 255),
        "muted": (104, 126, 158),
        "text": (232, 244, 255),
        "glint": (255, 255, 255),
        "rain": (81, 162, 218),
        "tag": "FEDORA // WORKSTATION",
    },
    "kali": {
        "face": [(38, 139, 238), (0, 229, 255), (0, 255, 198)],
        "shadow": (18, 56, 116),
        "border": [(38, 139, 238), (0, 229, 255), (0, 255, 180)],
        "accent": (0, 229, 255),
        "accent2": (38, 139, 238),
        "muted": (92, 124, 156),
        "text": (222, 246, 255),
        "glint": (240, 255, 255),
        "rain": (0, 205, 245),
        "tag": "KALI // OFFSEC ENGINE",
    },
    "alpine": {
        "face": [(46, 146, 196), (77, 208, 225), (200, 246, 255)],
        "shadow": (16, 62, 92),
        "border": [(13, 120, 168), (77, 208, 225), (156, 234, 245)],
        "accent": (77, 208, 225),
        "accent2": (168, 236, 250),
        "muted": (98, 130, 146),
        "text": (232, 248, 252),
        "glint": (255, 255, 255),
        "rain": (77, 208, 225),
        "tag": "ALPINE // ZERO BLOAT",
    },
    "mint": {
        "face": [(135, 207, 62), (0, 230, 118), (64, 240, 178)],
        "shadow": (36, 86, 42),
        "border": [(135, 207, 62), (0, 230, 118), (110, 235, 150)],
        "accent": (135, 224, 78),
        "accent2": (0, 230, 148),
        "muted": (102, 138, 112),
        "text": (232, 252, 236),
        "glint": (246, 255, 244),
        "rain": (80, 220, 110),
        "tag": "MINT // FRESH SHELL",
    },
    "nixos": {
        "face": [(82, 119, 195), (126, 186, 228), (186, 224, 255)],
        "shadow": (40, 58, 108),
        "border": [(82, 119, 195), (126, 186, 228), (146, 170, 255)],
        "accent": (126, 186, 228),
        "accent2": (152, 164, 255),
        "muted": (106, 122, 158),
        "text": (234, 242, 255),
        "glint": (255, 255, 255),
        "rain": (110, 170, 235),
        "tag": "NIXOS // DECLARATIVE",
    },
}

# ---------------------------------------------------------------------------
# Precision-Aligned Block-Art Logos per Distro (Strictly Single-Width Glyphs!)
# ---------------------------------------------------------------------------
DISTRO_LOGOS: dict[str, dict[str, list[str]]] = {
    "termux": {
        "wide": [
            "████████╗███████╗██████╗ ███╗   ███╗██╗   ██╗██╗  ██╗",
            "╚══██╔══╝██╔════╝██╔══██╗████╗ ████║██║   ██║╚██╗██╔╝",
            "   ██║   █████╗  ██████╔╝██╔████╔██║██║   ██║ ╚███╔╝ ",
            "   ██║   ██╔══╝  ██╔══██╗██║╚██╔╝██║██║   ██║ ██╔██╗ ",
            "   ██║   ███████╗██║  ██║██║ ╚═╝ ██║╚██████╔╝██╔╝ ██╗",
            "   ╚═╝   ╚══════╝╚═╝  ╚═╝╚═╝     ╚═╝ ╚═════╝ ╚═╝  ╚═╝",
        ],
        "compact": [
            "▀▀█▀▀ █▀▀▀ █▀▀▄ █▄ ▄█ █  █ ▀▄ ▄▀",
            "  █   █▀▀  █▄▄▀ █ ▀ █ █  █  ▄▀▄ ",
            "  ▀   ▀▀▀▀ ▀  ▀ ▀   ▀ ▀▀▀▀ ▀   ▀",
        ],
        "mini": ["◈ T E R M U X ◈"],
        "default_theme": "cyber",
        "default_anim": "matrix",
    },
    "arch": {
        "wide": [
            "     /\\      █████╗ ██████╗  ██████╗██╗  ██╗",
            "    /  \\    ██╔══██╗██╔══██╗██╔════╝██║  ██║",
            "   / /\\ \\   ███████║██████╔╝██║     ███████║",
            "  / ____ \\  ██╔══██║██╔══██╗██║     ██╔══██║",
            " /_/    \\_\\ ██║  ██║██║  ██║╚██████╗██║  ██║",
            "            ╚═╝  ╚═╝╚═╝  ╚═╝ ╚═════╝╚═╝  ╚═╝",
        ],
        "compact": [
            "  ▲   ▄▀▀▄ █▀▀▄ ▄▀▀▀ █  █",
            " /_\\  █▀▀█ █▄▄▀ █    █▀▀█",
            "▀   ▀ ▀  ▀ ▀  ▀  ▀▀▀ ▀  ▀",
        ],
        "mini": ["▲ A R C H  L I N U X ▲"],
        "default_theme": "arch",
        "default_anim": "warp",
    },
    "debian": {
        "wide": [
            "██████╗ ███████╗██████╗ ██╗ █████╗ ███╗   ██╗",
            "██╔══██╗██╔════╝██╔══██╗██║██╔══██╗████╗  ██║",
            "██║  ██║█████╗  ██████╔╝██║███████║██╔██╗ ██║",
            "██║  ██║██╔══╝  ██╔══██╗██║██╔══██║██║╚██╗██║",
            "██████╔╝███████╗██████╔╝██║██║  ██║██║ ╚████║",
            "╚═════╝ ╚══════╝╚═════╝ ╚═╝╚═╝  ╚═╝╚═╝  ╚═══╝",
        ],
        "compact": [
            "█▀▀▄ █▀▀▀ █▀▀▄ ▀█▀ ▄▀▀▄ █▄  █",
            "█  █ █▀▀  █▀▀▄  █  █▀▀█ █ ▀▄█",
            "▀▀▀  ▀▀▀▀ ▀▀▀  ▀▀▀ ▀  ▀ ▀   ▀",
        ],
        "mini": ["◈ D E B I A N ◈"],
        "default_theme": "debian",
        "default_anim": "glitch",
    },
    "ubuntu": {
        "wide": [
            "██╗   ██╗██████╗ ██╗   ██╗███╗   ██╗████████╗██╗   ██╗",
            "██║   ██║██╔══██╗██║   ██║████╗  ██║╚══██╔══╝██║   ██║",
            "██║   ██║██████╔╝██║   ██║██╔██╗ ██║   ██║   ██║   ██║",
            "██║   ██║██╔══██╗██║   ██║██║╚██╗██║   ██║   ██║   ██║",
            "╚██████╔╝██████╔╝╚██████╔╝██║ ╚████║   ██║   ╚██████╔╝",
            " ╚═════╝ ╚═════╝  ╚═════╝ ╚═╝  ╚═══╝   ╚═╝    ╚═════╝ ",
        ],
        "compact": [
            "█  █ █▀▀▄ █  █ █▄  █ ▀▀█▀▀ █  █",
            "█  █ █▀▀▄ █  █ █ ▀▄█   █   █  █",
            "▀▀▀▀ ▀▀▀  ▀▀▀▀ ▀   ▀   ▀   ▀▀▀▀",
        ],
        "mini": ["◈ U B U N T U ◈"],
        "default_theme": "ubuntu",
        "default_anim": "wave",
    },
    "fedora": {
        "wide": [
            "███████╗███████╗██████╗  ██████╗ ██████╗  █████╗ ",
            "██╔════╝██╔════╝██╔══██╗██╔═══██╗██╔══██╗██╔══██╗",
            "█████╗  █████╗  ██║  ██║██║   ██║██████╔╝███████║",
            "██╔══╝  ██╔══╝  ██║  ██║██║   ██║██╔══██╗██╔══██║",
            "██║     ███████╗██████╔╝╚██████╔╝██║  ██║██║  ██║",
            "╚═╝     ╚══════╝╚═════╝  ╚═════╝ ╚═╝  ╚═╝╚═╝  ╚═╝",
        ],
        "compact": [
            "█▀▀▀ █▀▀▀ █▀▀▄ ▄▀▀▄ █▀▀▄ ▄▀▀▄",
            "█▀▀  █▀▀  █  █ █  █ █▄▄▀ █▀▀█",
            "▀    ▀▀▀▀ ▀▀▀   ▀▀  ▀  ▀ ▀  ▀",
        ],
        "mini": ["◈ F E D O R A ◈"],
        "default_theme": "fedora",
        "default_anim": "warp",
    },
    "kali": {
        "wide": [
            "██╗  ██╗ █████╗ ██╗     ██╗",
            "██║ ██╔╝██╔══██╗██║     ██║",
            "█████╔╝ ███████║██║     ██║",
            "██╔═██╗ ██╔══██║██║     ██║",
            "██║  ██╗██║  ██║███████╗██║",
            "╚═╝  ╚═╝╚═╝  ╚═╝╚══════╝╚═╝",
        ],
        "compact": [
            "█  ▄▀ ▄▀▀▄ █    ▀█▀",
            "█▄▀   █▀▀█ █     █ ",
            "▀  ▀▄ ▀  ▀ ▀▀▀▀ ▀▀▀",
        ],
        "mini": ["◈ K A L I  L I N U X ◈"],
        "default_theme": "kali",
        "default_anim": "matrix",
    },
    "alpine": {
        "wide": [
            " █████╗ ██╗     ██████╗ ██╗███╗   ██╗███████╗",
            "██╔══██╗██║     ██╔══██╗██║████╗  ██║██╔════╝",
            "███████║██║     ██████╔╝██║██╔██╗ ██║█████╗  ",
            "██╔══██║██║     ██╔═══╝ ██║██║╚██╗██║██╔══╝  ",
            "██║  ██║███████╗██║     ██║██║ ╚████║███████╗",
            "╚═╝  ╚═╝╚══════╝╚═╝     ╚═╝╚═╝  ╚═══╝╚══════╝",
        ],
        "compact": [
            "▄▀▀▄ █    █▀▀▄ ▀█▀ █▄  █ █▀▀▀",
            "█▀▀█ █    █▄▄▀  █  █ ▀▄█ █▀▀ ",
            "▀  ▀ ▀▀▀▀ ▀    ▀▀▀ ▀   ▀ ▀▀▀▀",
        ],
        "mini": ["▲ A L P I N E ▲"],
        "default_theme": "alpine",
        "default_anim": "wave",
    },
    "mint": {
        "wide": [
            "███╗   ███╗██╗███╗   ██╗████████╗",
            "████╗ ████║██║████╗  ██║╚══██╔══╝",
            "██╔████╔██║██║██╔██╗ ██║   ██║   ",
            "██║╚██╔╝██║██║██║╚██╗██║   ██║   ",
            "██║ ╚═╝ ██║██║██║ ╚████║   ██║   ",
            "╚═╝     ╚═╝╚═╝╚═╝  ╚═══╝   ╚═╝   ",
        ],
        "compact": [
            "█▄ ▄█ ▀█▀ █▄  █ ▀▀█▀▀",
            "█ ▀ █  █  █ ▀▄█   █  ",
            "▀   ▀ ▀▀▀ ▀   ▀   ▀  ",
        ],
        "mini": ["◈ L I N U X  M I N T ◈"],
        "default_theme": "mint",
        "default_anim": "wave",
    },
    "nixos": {
        "wide": [
            "███╗   ██╗██╗██╗  ██╗ ██████╗ ███████╗",
            "████╗  ██║██║╚██╗██╔╝██╔═══██╗██╔════╝",
            "██╔██╗ ██║██║ ╚███╔╝ ██║   ██║███████╗",
            "██║╚██╗██║██║ ██╔██╗ ██║   ██║╚════██║",
            "██║ ╚████║██║██╔╝ ██╗╚██████╔╝███████║",
            "╚═╝  ╚═══╝╚═╝╚═╝  ╚═╝ ╚═════╝ ╚══════╝",
        ],
        "compact": [
            "█▄  █ ▀█▀ ▀▄ ▄▀ ▄▀▀▄ ▄▀▀▀",
            "█ ▀▄█  █   ▄▀▄  █  █  ▀▀▄",
            "▀   ▀ ▀▀▀ ▀   ▀  ▀▀  ▀▀▀ ",
        ],
        "mini": ["❄ N I X O S ❄"],
        "default_theme": "nixos",
        "default_anim": "warp",
    },
    "linux": {
        "wide": [
            "██╗     ██╗███╗   ██╗██╗   ██╗██╗  ██╗",
            "██║     ██║████╗  ██║██║   ██║╚██╗██╔╝",
            "██║     ██║██╔██╗ ██║██║   ██║ ╚███╔╝ ",
            "██║     ██║██║╚██╗██║██║   ██║ ██╔██╗ ",
            "███████╗██║██║ ╚████║╚██████╔╝██╔╝ ██╗",
            "╚══════╝╚═╝╚═╝  ╚═══╝ ╚═════╝ ╚═╝  ╚═╝",
        ],
        "compact": [
            "█    ▀█▀ █▄  █ █  █ ▀▄ ▄▀",
            "█     █  █ ▀▄█ █  █  ▄▀▄ ",
            "▀▀▀▀ ▀▀▀ ▀   ▀ ▀▀▀▀ ▀   ▀",
        ],
        "mini": ["◈ L I N U X ◈"],
        "default_theme": "cyber",
        "default_anim": "glitch",
    },
}

ANIM_STYLES = ("matrix", "warp", "wave", "glitch")
SHADOW_CHARS = set("╗╔║╚╝═")
GLITCH_GLYPHS = "01░▒▓ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄ◇◆╳┼≡∆λΩ"
WARP_GLYPHS = "·∙•✦✧+*◦○◇"
WAVE_GLYPHS = "░▒▓~≈∼≡·"


def _resolve_config_dir() -> Path:
    env_dir = os.environ.get("TERMINAL_KIT_CONF_DIR")
    if env_dir:
        return Path(env_dir)
    home = Path.home()
    termux_dir = home / ".termux"
    if termux_dir.exists() or "com.termux" in os.environ.get("PREFIX", ""):
        return termux_dir
    return Path(os.environ.get("XDG_CONFIG_HOME", str(home / ".config"))) / "terminal-kit"


CONF_DIR = _resolve_config_dir()
CONF_PATH = CONF_DIR / "welcome.conf"
CACHE_PATH = CONF_DIR / ".welcome_device_cache"


# ---------------------------------------------------------------------------
# Color Depth Detection & Formatting (24-bit TrueColor + 256-color fallback)
# ---------------------------------------------------------------------------
def _detect_truecolor() -> bool:
    ct = os.environ.get("COLORTERM", "").lower()
    if ct in ("truecolor", "24bit"):
        return True
    term = os.environ.get("TERM", "").lower()
    if any(k in term for k in ("kitty", "alacritty", "wezterm", "ghostty", "foot", "direct", "xterm-256color", "tmux-256color", "screen-256color")):
        return True
    if os.environ.get("TERMUX_VERSION") or "com.termux" in os.environ.get("PREFIX", ""):
        return True
    if any(os.environ.get(v) for v in ("KITTY_WINDOW_ID", "ALACRITTY_SOCKET", "WEZTERM_EXECUTABLE", "WT_SESSION", "VTE_VERSION", "KONSOLE_VERSION")):
        return True
    return False


USE_TRUECOLOR = _detect_truecolor()
RESET = "\033[0m"


def _rgb_to_256(r: int, g: int, b: int) -> int:
    ri = int(round(r / 255 * 5))
    gi = int(round(g / 255 * 5))
    bi = int(round(b / 255 * 5))
    return 16 + 36 * ri + 6 * gi + bi


def fg(r: int, g: int, b: int) -> str:
    if USE_TRUECOLOR:
        return f"\033[38;2;{r};{g};{b}m"
    return f"\033[38;5;{_rgb_to_256(r, g, b)}m"


def fg_bold(r: int, g: int, b: int) -> str:
    if USE_TRUECOLOR:
        return f"\033[1;38;2;{r};{g};{b}m"
    return f"\033[1;38;5;{_rgb_to_256(r, g, b)}m"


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
# Auto-Detection: Linux Distro, Terminal Emulator & Fast System Telemetry
# ---------------------------------------------------------------------------
def detect_distro() -> tuple[str, str]:
    """Return (distro_key, pretty_name) auto-detected from Termux or /etc/os-release."""
    if "com.termux" in os.environ.get("PREFIX", "") or (
        os.environ.get("TERMUX_VERSION") and not os.path.exists("/etc/os-release")
    ):
        return "termux", "Android Termux"

    os_id = ""
    id_like = ""
    pretty = ""
    try:
        with open("/etc/os-release", "r", encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line.startswith("ID="):
                    os_id = line.split("=", 1)[1].strip().strip('"').lower()
                elif line.startswith("ID_LIKE="):
                    id_like = line.split("=", 1)[1].strip().strip('"').lower()
                elif line.startswith("PRETTY_NAME="):
                    pretty = line.split("=", 1)[1].strip().strip('"')
    except Exception:
        pass

    # Map known distros & popular derivatives
    alias_map = {
        "arch": "arch",
        "archlinux": "arch",
        "endeavouros": "arch",
        "manjaro": "arch",
        "cachyos": "arch",
        "garuda": "arch",
        "artix": "arch",
        "debian": "debian",
        "raspbian": "debian",
        "ubuntu": "ubuntu",
        "pop": "ubuntu",
        "elementary": "ubuntu",
        "zorin": "ubuntu",
        "kubuntu": "ubuntu",
        "fedora": "fedora",
        "nobara": "fedora",
        "rhel": "fedora",
        "rocky": "fedora",
        "almalinux": "fedora",
        "kali": "kali",
        "parrot": "kali",
        "alpine": "alpine",
        "linuxmint": "mint",
        "mint": "mint",
        "nixos": "nixos",
    }

    if os_id in alias_map:
        return alias_map[os_id], pretty or os_id.title()
    for token in id_like.split():
        if token in alias_map:
            return alias_map[token], pretty or os_id.title() or token.title()
    return "linux", pretty or f"{platform.system()} {platform.release().split('-')[0]}"


def detect_terminal() -> str:
    """Detect the active terminal emulator cleanly (no slow subprocesses)."""
    if os.environ.get("TERMUX_VERSION") or "com.termux" in os.environ.get("PREFIX", ""):
        return "termux"
    if os.environ.get("KITTY_WINDOW_ID"):
        return "kitty"
    if os.environ.get("ALACRITTY_SOCKET") or os.environ.get("ALACRITTY_LOG"):
        return "alacritty"
    if os.environ.get("WEZTERM_EXECUTABLE") or os.environ.get("TERM_PROGRAM") == "WezTerm":
        return "wezterm"
    if os.environ.get("GHOSTTY_RESOURCES_DIR") or "ghostty" in os.environ.get("TERM", "").lower():
        return "ghostty"
    if os.environ.get("KONSOLE_VERSION"):
        return "konsole"
    if os.environ.get("GNOME_TERMINAL_SCREEN"):
        return "gnome-term"
    if os.environ.get("TILIX_ID"):
        return "tilix"
    if os.environ.get("WT_SESSION"):
        return "win-term"
    if os.environ.get("TMUX"):
        return "tmux"
    tp = os.environ.get("TERM_PROGRAM", "").strip()
    if tp:
        return tp.lower()[:12]
    term = os.environ.get("TERM", "").strip()
    if term:
        return term.split("-")[0][:12]
    return "tty"


def get_device_info(distro_key: str, pretty_os: str) -> tuple[str, str]:
    """Read Android model or Linux hostname + OS label (cached on Android)."""
    if distro_key == "termux":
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
        model = model or platform.node() or "Android"
        os_ver = os_ver or "Android"
        try:
            CACHE_PATH.parent.mkdir(parents=True, exist_ok=True)
            CACHE_PATH.write_text(f"{model}\n{os_ver}\n", encoding="utf-8")
        except Exception:
            pass
        return model, os_ver

    # Native Linux / PRoot: show clean host + short pretty OS name
    host = (platform.node() or "linux").split(".")[0]
    short_os = " ".join(pretty_os.replace("GNU/Linux", "").split())
    if len(short_os) > 22:
        short_os = short_os[:21] + "…"
    return host, short_os


def collect_telemetry(distro_override: str | None = None) -> dict:
    detected_key, pretty_os = detect_distro()
    distro_key = distro_override if (distro_override and distro_override in DISTRO_LOGOS) else detected_key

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
    disk_path = str(Path.home()) if distro_key == "termux" else "/"
    try:
        du = shutil.disk_usage(disk_path)
        disk_used_gb = du.used / (1024**3)
        disk_total_gb = du.total / (1024**3)
        disk_pct = clamp(du.used / du.total) if du.total else 0.0
    except Exception:
        disk_used_gb, disk_total_gb, disk_pct = 0.0, 0.0, 0.0

    # Uptime (CLOCK_BOOTTIME fallback for Android 16)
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

    model, os_ver = get_device_info(distro_key, pretty_os)
    shell_name = os.path.basename(os.environ.get("SHELL", "zsh"))
    term_name = detect_terminal()

    return {
        "distro": distro_key,
        "pretty_os": pretty_os,
        "arch": platform.machine() or "x86_64",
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
        "terminal": term_name,
        "greeting": greeting,
        "time": now.strftime("%H:%M"),
        "date": now.strftime("%a %d %b"),
    }


# ---------------------------------------------------------------------------
# Config Handling (preserves theme, anim, distro, prompt keys cleanly)
# ---------------------------------------------------------------------------
def load_config() -> dict[str, str]:
    cfg: dict[str, str] = {"theme": "auto", "anim": "auto", "distro": "auto"}
    try:
        if CONF_PATH.exists():
            for line in CONF_PATH.read_text(encoding="utf-8").splitlines():
                line = line.strip()
                if "=" in line and not line.startswith("#"):
                    k, v = line.split("=", 1)
                    cfg[k.strip().lower()] = v.strip().lower()
    except Exception:
        pass
    return cfg


def save_config_key(key: str, value: str) -> None:
    CONF_PATH.parent.mkdir(parents=True, exist_ok=True)
    kept: list[str] = []
    if CONF_PATH.exists():
        for line in CONF_PATH.read_text(encoding="utf-8").splitlines():
            if not line.strip().startswith(f"{key}="):
                kept.append(line)
    kept.append(f"{key}={value}")
    CONF_PATH.write_text("\n".join(kept) + "\n", encoding="utf-8")


# ---------------------------------------------------------------------------
# Frame Renderer (Supports 4 Distinct Animation Styles + All Distro Logos)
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


def _render_logo_rows(
    logo: list[str],
    progress: float,
    p_decrypt: float,
    p_shimmer: float,
    anim_style: str,
    theme: dict,
    rng_seed_cells: list[list[float]],
    rain_cols: list[tuple[float, float]],
    is_final: bool,
) -> list[tuple[str, int]]:
    """Render logo lines for the selected animation style (matrix | warp | wave | glitch)."""
    logo_h = len(logo)
    logo_w = max(len(r) for r in logo)
    wave_phase = 0.0 if is_final else (progress * 1.4)
    laser_col = p_decrypt * (logo_w + 5) - 2.5

    rendered: list[tuple[str, int]] = []

    for r_idx, raw_row in enumerate(logo):
        row_padded = raw_row.ljust(logo_w)

        # Glitch style: horizontal chromatic row-slice alignment lock-in!
        row_shift = 0
        if not is_final and anim_style == "glitch" and progress < 0.64:
            lock_t = clamp((progress - 0.16 - r_idx * 0.05) / 0.34)
            if lock_t < 1.0:
                direction = 1 if (r_idx % 2 == 0) else -1
                jitter = int(round((1.0 - ease_out_cubic(lock_t)) * 9.0 * direction))
                # Brief micro-glitch snap right before lock
                if 0.65 < lock_t < 0.90:
                    jitter = direction * (1 if int(progress * 50 + r_idx) % 2 == 0 else -1)
                row_shift = jitter

        row_buf: list[str] = []
        for c_idx in range(logo_w):
            src_c = c_idx - row_shift
            ch = row_padded[src_c] if (0 <= src_c < logo_w) else " "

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

            # Compute shimmer boost during Stage 4
            shimmer_boost = 0.0
            if 0.0 <= p_shimmer <= 1.0:
                diag = nx * 0.78 + ny * 0.22
                beam_pos = lerp(-0.22, 1.22, ease_in_out_sine(p_shimmer))
                d = abs(diag - beam_pos)
                if d < 0.14:
                    shimmer_boost = (1.0 - d / 0.14) ** 2

            cell_jitter = rng_seed_cells[r_idx % len(rng_seed_cells)][c_idx % len(rng_seed_cells[0])]

            # --- Animation Style 1: MATRIX (Rain + Laser Decryption) ---
            if anim_style == "matrix":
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
                    continue
                if abs(laser_col - c_idx) <= 1.25 and p_decrypt < 0.98:
                    if ch == " ":
                        row_buf.append(f"{fg(*scale_rgb(theme['accent'], 0.45))}┆")
                    else:
                        g = GLITCH_GLYPHS[int((progress * 60 + c_idx * 3 + r_idx * 9)) % len(GLITCH_GLYPHS)]
                        row_buf.append(f"{fg_bold(*theme['glint'])}{g}")
                    continue

            # --- Animation Style 2: WARP (Radial Hyperspace Lock-In) ---
            elif anim_style == "warp":
                dx = (nx - 0.5) * 2.0
                dy = (ny - 0.5) * 1.4
                dist_c = math.hypot(dx, dy)  # 0 at center .. ~1.2 at corners
                shock_r = ease_out_cubic(clamp((progress - 0.12) / 0.50)) * 1.35
                if dist_c > shock_r + 0.08:
                    # Starfield twinkling ahead of shockwave
                    star_phase = (progress * 18.0 + cell_jitter * 20.0 + c_idx * 0.7) % 6.0
                    if star_phase < 0.55:
                        g = WARP_GLYPHS[int(star_phase * 12 + c_idx) % len(WARP_GLYPHS)]
                        row_buf.append(f"{fg(*scale_rgb(theme['accent'], 0.65))}{g}")
                    else:
                        row_buf.append(" ")
                    continue
                if abs(dist_c - shock_r) <= 0.11 and progress < 0.68:
                    g = WARP_GLYPHS[int(progress * 40 + c_idx + r_idx) % len(WARP_GLYPHS)] if ch == " " else ch
                    row_buf.append(f"{fg_bold(*theme['glint'])}{g}")
                    continue

            # --- Animation Style 3: WAVE (Plasma Sine Cascade Reveal) ---
            elif anim_style == "wave":
                wave_front = ease_in_out_sine(clamp((progress - 0.12) / 0.50)) * (logo_h + 1.5)
                sine_offset = math.sin(nx * math.pi * 2.5 - progress * 10.0) * 0.85
                eff_y = r_idx + sine_offset
                if eff_y > wave_front + 0.4:
                    # Soft plasma ripple ahead of wave
                    ripple = 0.5 + 0.5 * math.sin(nx * 10.0 + ny * 6.0 - progress * 14.0)
                    if ripple > 0.78:
                        g = WAVE_GLYPHS[int(ripple * 10 + c_idx) % len(WAVE_GLYPHS)]
                        row_buf.append(f"{fg(*scale_rgb(theme['rain'], 0.45))}{g}")
                    else:
                        row_buf.append(" ")
                    continue
                if abs(eff_y - wave_front) <= 0.65 and progress < 0.68:
                    if ch == " ":
                        row_buf.append(f"{fg(*scale_rgb(theme['accent2'], 0.55))}∼")
                    else:
                        row_buf.append(f"{fg_bold(*theme['glint'])}{ch}")
                    continue

            # --- Animation Style 4: GLITCH (Holo-Projector Sync Lock) ---
            else:
                lock_t = clamp((progress - 0.14 - r_idx * 0.05) / 0.36)
                if lock_t < 0.25:
                    if cell_jitter > 0.72:
                        g = GLITCH_GLYPHS[int(progress * 55 + c_idx * 5 + r_idx) % len(GLITCH_GLYPHS)]
                        row_buf.append(f"{fg(*scale_rgb(theme['accent2'], 0.75))}{g}")
                    else:
                        row_buf.append(" ")
                    continue
                if lock_t < 0.85 and ch != " " and ((int(progress * 45) + c_idx + r_idx) % 7 == 0):
                    g = GLITCH_GLYPHS[int(progress * 60 + c_idx * 3) % len(GLITCH_GLYPHS)]
                    row_buf.append(f"{fg_bold(*theme['glint'])}{g}")
                    continue

            # Revealed logo cell
            if ch == " ":
                row_buf.append(" ")
            else:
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

        rendered.append(("".join(row_buf) + RESET, logo_w))

    return rendered


def render_frame(
    progress: float,
    cols: int,
    theme: dict,
    tel: dict,
    rng_seed_cells: list[list[float]],
    rain_cols: list[tuple[float, float]],
    is_final: bool = False,
    anim_style: str = "matrix",
) -> str:
    """Render a single complete frame as one ANSI string (zero flicker)."""
    distro_spec = DISTRO_LOGOS.get(tel.get("distro", "termux"), DISTRO_LOGOS["linux"])

    if cols >= 60:
        tier = "wide"
        logo = distro_spec["wide"]
        box_w = min(cols - 2, max(62, max(len(r) for r in logo) + 8))
        box_w = min(box_w, cols - 2)
    elif cols >= 38:
        tier = "compact"
        logo = distro_spec["compact"]
        box_w = min(cols - 2, 46)
    else:
        tier = "mini"
        logo = distro_spec["mini"]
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
        tag_text = f" {tel.get('distro', 'linux').upper()} OS "
    if len(tag_text) > inner_w - 4:
        tag_text = " OS "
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
    logo_rows = _render_logo_rows(
        logo, progress, p_decrypt, p_shimmer, anim_style, theme, rng_seed_cells, rain_cols, is_final
    )
    logo_h = len(logo_rows)
    for r_idx, (row_str, logo_w) in enumerate(logo_rows):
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

        sh_part = f"  UP    {tel['uptime']}  •  {tel['shell']}@{tel['terminal']}"
        st_part = f"{status_txt}  "
        if len(sh_part) + len(st_part) + 1 > inner_w:
            sh_part = f"  UP    {tel['uptime']}  •  SH {tel['shell']}"
            r4_left = (
                f"  {fg_bold(*lbl_c)}UP{RESET}    {fg(*val_c)}{tel['uptime']}"
                f"  {fg(*dim_c)}•{RESET}  {fg_bold(*lbl_c)}SH{RESET} {fg(*val_c)}{tel['shell']}"
            )
        else:
            r4_left = (
                f"  {fg_bold(*lbl_c)}UP{RESET}    {fg(*val_c)}{tel['uptime']}"
                f"  {fg(*dim_c)}•{RESET}  {fg(*val_c)}{tel['shell']}{fg(*dim_c)}@{fg(*lbl_c)}{tel['terminal']}"
            )
        gap4 = max(1, inner_w - len(sh_part) - len(st_part))
        r4 = f"{r4_left}{' ' * gap4}{fg_bold(*st_c)}{st_part}{RESET}"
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
    hint = " terminal-kit theme <name> " if is_final and inner_w >= 34 else ""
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
# Animation Loop (Foreground Interactive + Non-Blocking Async Mode!)
# ---------------------------------------------------------------------------
def _tty_pid_file() -> Path:
    """Return a per-TTY PID file path so Zsh/Bash preexec can stop async animation on Enter."""
    try:
        tty_name = os.ttyname(sys.stdout.fileno())
    except Exception:
        tty_name = "tty"
    safe = tty_name.strip("/").replace("/", "-") or "tty"
    tmp_base = Path(os.environ.get("TMPDIR", "/tmp"))
    if not tmp_base.exists():
        tmp_base = Path("/tmp")
    return tmp_base / f"terminal-kit-anim-{os.getuid()}-{safe}.pid"


def _stop_existing_async_anim(pid_file: Path) -> None:
    try:
        if pid_file.exists():
            old_pid = int(pid_file.read_text(encoding="utf-8").strip())
            if old_pid > 1 and old_pid != os.getpid():
                os.kill(old_pid, signal.SIGTERM)
            pid_file.unlink(missing_ok=True)
    except Exception:
        pass


def _resolve_render_params(theme_name: str, anim_name: str, distro_name: str | None) -> tuple[dict, dict, str]:
    tel = collect_telemetry(distro_override=None if distro_name in (None, "auto") else distro_name)
    distro_spec = DISTRO_LOGOS.get(tel["distro"], DISTRO_LOGOS["linux"])

    if theme_name == "auto":
        theme_name = distro_spec["default_theme"]
    elif theme_name == "random":
        theme_name = random.choice(list(THEMES.keys()))
    theme = THEMES.get(theme_name, THEMES["cyber"])

    if anim_name == "auto":
        anim_style = distro_spec["default_anim"]
    elif anim_name == "random":
        anim_style = random.choice(ANIM_STYLES)
    else:
        anim_style = anim_name if anim_name in ANIM_STYLES else "matrix"

    return tel, theme, anim_style


def run_async_launch(
    theme_name: str,
    anim_name: str,
    distro_name: str | None,
    duration: float,
    clear: bool,
) -> None:
    """
    Non-blocking startup mode:
    1) Reserves the exact banner height at rows 1..H synchronously (<20ms) and positions cursor at row H+1
       so PS1 appears IMMEDIATELY with zero waiting.
    2) Spawns a detached background worker that animates rows 1..H via atomic DEC save/restore cursor
       (\\0337 ... \\0338) without touching stdin or anything below row H.
    """
    if not sys.stdout.isatty():
        return

    cols, rows = shutil.get_terminal_size((80, 24))
    tel, theme, anim_style = _resolve_render_params(theme_name, anim_name, distro_name)
    rng = random.Random()
    rng_seed_cells = [[rng.random() for _ in range(64)] for _ in range(8)]
    rain_cols = [(rng.uniform(0.75, 1.45), rng.uniform(0.0, 10.0)) for _ in range(64)]

    # Check banner height against terminal height; if terminal is too short, paint static instantly
    sample_final = render_frame(1.0, cols, theme, tel, rng_seed_cells, rain_cols, is_final=True, anim_style=anim_style)
    banner_lines = sample_final.split("\n")
    banner_h = len(banner_lines)

    if rows < banner_h + 4 or duration <= 0:
        if clear:
            sys.stdout.write("\033[2J\033[H")
        sys.stdout.write(sample_final)
        sys.stdout.flush()
        return

    pid_file = _tty_pid_file()
    _stop_existing_async_anim(pid_file)

    # Synchronously clear + paint frame 0 so exact rows 1..H are reserved and cursor sits cleanly at row H+1
    frame0 = render_frame(0.02, cols, theme, tel, rng_seed_cells, rain_cols, is_final=False, anim_style=anim_style)
    prefix = "\033[2J\033[H" if clear else ""
    cleaned0 = "\n".join(line + "\033[K" for line in frame0.split("\n"))
    sys.stdout.write(prefix + cleaned0)
    sys.stdout.flush()

    # Fork a detached background worker to animate rows 1..H while PS1 accepts input at row H+1!
    try:
        tty_path = os.ttyname(sys.stdout.fileno())
    except Exception:
        tty_path = "/dev/tty"

    pid = os.fork()
    if pid > 0:
        # Parent exits immediately -> shell renders PS1 right away!
        return

    # Detached background animator child
    try:
        os.setsid()
        # Detach stdio completely so shell owns stdin/stdout/stderr with zero contention
        devnull = os.open(os.devnull, os.O_RDWR)
        os.dup2(devnull, 0)
        os.dup2(devnull, 1)
        os.dup2(devnull, 2)
        if devnull > 2:
            os.close(devnull)

        tty_fd = os.open(tty_path, os.O_WRONLY | os.O_NOCTTY)
        try:
            pid_file.write_text(str(os.getpid()), encoding="utf-8")
        except Exception:
            pass

        stop_flag = False

        def _on_stop(_sig, _frame):
            nonlocal stop_flag
            stop_flag = True

        signal.signal(signal.SIGTERM, _on_stop)
        signal.signal(signal.SIGUSR1, _on_stop)
        signal.signal(signal.SIGHUP, _on_stop)
        signal.signal(signal.SIGINT, signal.SIG_IGN)

        fps = 30.0
        frame_dt = 1.0 / fps
        start_t = time.perf_counter()

        def write_atomic(frame_text: str) -> None:
            # Strip trailing empty newline so we ONLY overwrite rows 1..banner_h-1 and never scroll!
            flines = frame_text.split("\n")
            if flines and flines[-1] == "":
                flines = flines[:-1]
            # Position explicitly line-by-line from row 1 using \033[r;1H inside \0337...\0338
            # Never emits \033[J so PS1 and smart-suggest below are 100% untouched!
            chunks = ["\0337\033[?25l"]
            for idx, ln in enumerate(flines, start=1):
                chunks.append(f"\033[{idx};1H{ln}\033[K")
            chunks.append(RESET + "\0338\033[?25h")
            payload = "".join(chunks).encode("utf-8", "replace")
            os.write(tty_fd, payload)

        while not stop_flag:
            now = time.perf_counter()
            elapsed = now - start_t
            progress = min(1.0, elapsed / duration)

            # Abort gracefully if terminal width changed dramatically mid-animation
            try:
                cur_cols = os.get_terminal_size(tty_fd).columns
                if cur_cols != cols:
                    break
            except Exception:
                pass

            frame_str = render_frame(
                progress=progress,
                cols=cols,
                theme=theme,
                tel=tel,
                rng_seed_cells=rng_seed_cells,
                rain_cols=rain_cols,
                is_final=False,
                anim_style=anim_style,
            )
            write_atomic(frame_str)

            if progress >= 1.0:
                break

            next_tick = start_t + (int(elapsed / frame_dt) + 1) * frame_dt
            wait_s = max(0.0, next_tick - time.perf_counter())
            if wait_s > 0:
                time.sleep(wait_s)

        if not stop_flag:
            final_frame = render_frame(
                progress=1.0,
                cols=cols,
                theme=theme,
                tel=tel,
                rng_seed_cells=rng_seed_cells,
                rain_cols=rain_cols,
                is_final=True,
                anim_style=anim_style,
            )
            write_atomic(final_frame)

        os.close(tty_fd)
    except Exception:
        pass
    finally:
        try:
            if pid_file.exists() and pid_file.read_text(encoding="utf-8").strip() == str(os.getpid()):
                pid_file.unlink(missing_ok=True)
        except Exception:
            pass
        os._exit(0)


def run_animation(
    theme_name: str,
    anim_name: str,
    distro_name: str | None,
    duration: float,
    static: bool,
    clear: bool,
) -> None:
    tel, theme, anim_style = _resolve_render_params(theme_name, anim_name, distro_name)

    cols = shutil.get_terminal_size((80, 24)).columns

    rng = random.Random()
    rng_seed_cells = [[rng.random() for _ in range(64)] for _ in range(8)]
    rain_cols = [(rng.uniform(0.75, 1.45), rng.uniform(0.0, 10.0)) for _ in range(64)]

    is_tty = sys.stdout.isatty() and sys.stdin.isatty()

    if static or not is_tty or duration <= 0:
        if clear and is_tty:
            sys.stdout.write("\033[2J\033[H")
        sys.stdout.write(
            render_frame(1.0, cols, theme, tel, rng_seed_cells, rain_cols, is_final=True, anim_style=anim_style)
        )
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
                anim_style=anim_style,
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
            anim_style=anim_style,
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
    valid_themes = ["auto"] + list(THEMES.keys()) + ["random"]
    valid_anims = ["auto"] + list(ANIM_STYLES) + ["random"]
    valid_distros = ["auto"] + list(DISTRO_LOGOS.keys())

    parser = argparse.ArgumentParser(
        prog="welcome",
        description="terminal-kit Cyber-HUD Welcome Animation for Termux & Linux Distros",
    )
    parser.add_argument("-t", "--theme", choices=valid_themes, default=None, help="Preview with color theme")
    parser.add_argument("--set-theme", choices=valid_themes, default=None, help="Save default color theme")
    parser.add_argument("-a", "--anim", choices=valid_anims, default=None, help="Preview animation style (matrix|warp|wave|glitch|random)")
    parser.add_argument("--set-anim", choices=valid_anims, default=None, help="Save default animation style")
    parser.add_argument("-d", "--distro", choices=valid_distros, default=None, help="Preview distro logo (arch|debian|ubuntu|fedora|kali|alpine|mint|nixos|linux|termux)")
    parser.add_argument("--set-distro", choices=valid_distros, default=None, help="Save default distro logo override")
    parser.add_argument("--fast", action="store_true", help="Snappy 1.1s animation mode")
    parser.add_argument("--static", action="store_true", help="Render final HUD immediately without animation")
    parser.add_argument("--async", dest="async_mode", action="store_true", help="Non-blocking mode: render PS1 immediately while banner animates above")
    parser.add_argument("--no-clear", action="store_true", help="Do not clear screen before rendering")
    parser.add_argument("--width", type=int, default=None, help="Simulate a specific terminal width")
    args = parser.parse_args()

    cfg = load_config()

    if args.set_theme:
        save_config_key("theme", args.set_theme)
        theme_name = args.set_theme
    else:
        theme_name = args.theme or cfg.get("theme", "auto")

    if args.set_anim:
        save_config_key("anim", args.set_anim)
        anim_name = args.set_anim
    else:
        anim_name = args.anim or cfg.get("anim", "auto")

    if args.set_distro:
        save_config_key("distro", args.set_distro)
        distro_name = args.set_distro
    else:
        distro_name = args.distro or cfg.get("distro", "auto")

    duration = 1.1 if args.fast else 2.2

    def _dispatch() -> None:
        if args.async_mode and not args.static:
            run_async_launch(theme_name, anim_name, distro_name, duration, clear=not args.no_clear)
        else:
            run_animation(theme_name, anim_name, distro_name, duration, static=args.static, clear=not args.no_clear)

    if args.width is not None:
        orig_gts = shutil.get_terminal_size
        shutil.get_terminal_size = lambda fallback=(80, 24): os.terminal_size((args.width, fallback[1]))
        try:
            _dispatch()
        finally:
            shutil.get_terminal_size = orig_gts
    else:
        _dispatch()


if __name__ == "__main__":
    main()
