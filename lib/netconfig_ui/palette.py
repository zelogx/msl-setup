################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: lib/netconfig_ui/palette.py
# Purpose: Colors and line characters of the screen of 00_configNetwork.sh
#
# Notes:
#   - Colors (spec 8.3 "変更できる値の表示", decided on Tera Term 2026-10-25):
#     editable values light magenta, underlined, on the terminal background;
#     the focused item yellow on blue. MSL_TUI_PALETTE=<name> selects a
#     candidate of CANDIDATES (for trying colors)
#   - Lines: Unicode box characters, or ASCII (MSL_TUI_ASCII=1) for terminals
#     that show the East Asian ambiguous characters two cells wide
################################################################################

import os
from typing import Dict, List, Tuple

# name: (foreground, background) in the 16 colors of urwid
BASE = {
    "normal": ("default", "default"),
    "title": ("white,bold", "dark blue"),
    "marker": ("white,bold", "dark red"),
    "value": ("light magenta,underline", "default"),  # editable value
    "focus": ("yellow,bold", "dark blue"),       # focused item (over "value")
    "button": ("default", "default"),            # SAVE without focus
    "status": ("default", "default"),
    "error": ("white", "dark red"),
    "warning": ("black", "yellow"),
    "dialog": ("white", "dark blue"),
    "dialog_title": ("white,bold", "dark blue"),
    "dialog_focus": ("dark blue,bold", "light gray"),  # focused button / choice
    "dialog_input": ("white,bold", "dark blue"),
    "dialog_cursor": ("white,bold,underline", "dark blue"),
    "dialog_error": ("white", "dark red"),
    "dialog_dim": ("light gray", "dark blue"),
}

# Candidates compared on Tera Term (changes from BASE)
CANDIDATES = {
    "default": {},
    "value_black": {"value": ("black", "yellow")},
    "value_blue": {"value": ("dark blue", "yellow")},
    "value_brown": {"value": ("light cyan", "brown")},
}


def palette(name: str = "") -> List[Tuple[str, str, str]]:
    """urwid palette: (name, foreground, background)."""
    name = name or os.environ.get("MSL_TUI_PALETTE", "") or "default"
    colors: Dict[str, Tuple[str, str]] = dict(BASE)
    colors.update(CANDIDATES.get(name, {}))
    return [(key, fg, bg) for key, (fg, bg) in colors.items()]


def ascii_lines() -> bool:
    return os.environ.get("MSL_TUI_ASCII", "") == "1"


def line_chars() -> Dict[str, str]:
    """Box characters of urwid.LineBox (and the separator of the left pane)."""
    if ascii_lines():
        return dict(tlcorner="+", tline="-", lline="|", trcorner="+", blcorner="+",
                    rline="|", bline="-", brcorner="+", hline="-", vline="|")
    return dict(tlcorner="┌", tline="─", lline="│", trcorner="┐", blcorner="└",
                rline="│", bline="─", brcorner="┘", hline="─", vline="│")
