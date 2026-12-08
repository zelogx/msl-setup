################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: lib/netconfig_ui/widgets.py
# Purpose: Dialogs of the screen of 00_configNetwork.sh
#
# Main functions:
#   - ConfirmDialog: Two buttons (Yes / No, Discard / Cancel, ...)
#   - NoticeDialog: A message (scrolls when long: K-18), also the list of the
#     existing networks
#   - SelectDialog: "( x )" choices (mode, project count)
#   - InputDialog: A start port or a CUSTOM item
#
# Notes:
#   - A dialog does not wait for keys: App passes the keys to the top dialog,
#     the dialog calls back with the answer and marks itself closed
#   - Esc cancels every dialog (Q-06)
################################################################################

import re
from typing import Callable, List, Optional, Sequence, Tuple

import urwid

from . import palette
from .preview import width

Row = List[Tuple[str, str]]


def wrap(text: str, cols: int) -> List[str]:
    """Lines of text wrapped to cols cells (Japanese is two cells wide)."""
    lines: List[str] = []
    for paragraph in text.split("\n"):
        if not paragraph:
            lines.append("")
            continue
        canvas = urwid.Text(paragraph).render((max(1, cols),))
        lines.extend(line.decode("utf-8").rstrip() for line in canvas.text)
    return lines


def clip(text: str, cols: int, more: str = "") -> str:
    """text cut to cols cells; when cut, ends with more."""
    if width(text) <= cols:
        return text
    out, used, limit = "", 0, cols - width(more)
    for ch in text:
        if used + width(ch) > limit:
            break
        out += ch
        used += width(ch)
    return out + more


def button_key(label: str, default: str) -> str:
    """Key in "[Y] Yes" -> "y"."""
    match = re.search(r"\[([A-Za-z])\]", label)
    return (match.group(1) if match else default).lower()


class Dialog:
    """Base: a framed box over the main screen."""

    max_width = 70

    def __init__(self, title: str) -> None:
        self.title = title
        self.closed = False
        self.error = ""

    def close(self) -> None:
        self.closed = True

    def keypress(self, key: str) -> None:
        raise NotImplementedError

    def rows(self, inner: int, max_rows: int) -> List[Row]:
        """Rows inside the frame (inner cells wide, at most max_rows)."""
        raise NotImplementedError

    def error_rows(self, inner: int, prefix: str) -> List[Row]:
        if not self.error:
            return []
        return [[("dialog_error", line)] for line in wrap(f"{prefix}{self.error}", inner)]

    def widget(self, cols: int, rows: int) -> Tuple[urwid.Widget, int, int]:
        """(widget, width, height) to put over the main screen."""
        box_w = min(self.max_width, cols - 2)
        inner = box_w - 4
        body = self.rows(inner, rows - 4)[: rows - 4]
        markup: list = []
        for i, row in enumerate(body):
            markup.extend(seg for seg in row if seg[1])
            if i < len(body) - 1:
                markup.append("\n")
        text = urwid.Text(markup or "", wrap="clip")
        box = urwid.LineBox(urwid.Padding(text, left=1, right=1), title=self.title, title_align="left",
                            title_attr="dialog_title", **_box_chars())
        return urwid.AttrMap(box, "dialog"), box_w, len(body) + 2


def _box_chars() -> dict:
    chars = palette.line_chars()
    return {k: chars[k] for k in ("tlcorner", "tline", "lline", "trcorner", "blcorner",
                                  "rline", "bline", "brcorner")}


class ConfirmDialog(Dialog):
    """Two buttons. buttons: [(label, value), (label, value)]; Esc answers
    cancel (Q-06)."""

    def __init__(self, title: str, lines: Sequence[str], buttons: Sequence[Tuple[str, bool]],
                 on_result: Callable[[bool], None], default: int = 0, cancel: bool = False) -> None:
        super().__init__(title)
        self.lines = [line for line in lines if line]
        self.buttons = list(buttons)
        self.focused = default
        self.on_result = on_result
        self.cancel = cancel

    def answer(self, value: bool) -> None:
        self.close()
        self.on_result(value)

    def keypress(self, key: str) -> None:
        if key in ("tab", "shift tab", "left", "right"):
            self.focused = 1 - self.focused
        elif key == "enter":
            self.answer(self.buttons[self.focused][1])
        elif key == "esc":
            self.answer(self.cancel)
        elif len(key) == 1:
            for i, (label, value) in enumerate(self.buttons):
                if key.lower() == button_key(label, "yn"[i]):
                    self.answer(value)
                    return

    def rows(self, inner: int, max_rows: int) -> List[Row]:
        rows: List[Row] = [[("dialog", line)] for text in self.lines for line in wrap(text, inner)]
        buttons: Row = [("dialog", " " * 6)]
        for i, (label, _) in enumerate(self.buttons):
            buttons.append(("dialog_focus" if i == self.focused else "dialog", f" {label} "))
            buttons.append(("dialog", " " * 8))
        return rows + [[("dialog", "")], buttons]


class NoticeDialog(Dialog):
    """A message with OK. Long text is wrapped and scrolls (K-18)."""

    def __init__(self, title: str, text: str, hint: str, on_close: Optional[Callable[[], None]] = None,
                 lines: Optional[List[str]] = None, max_width: int = 70, scroll_hint: str = "") -> None:
        """lines: rows shown as they are (clipped) instead of wrapping text.
        scroll_hint: shown instead of hint when the text does not fit."""
        super().__init__(title)
        self.text = text
        self.lines = lines
        self.hint = hint
        self.scroll_hint = scroll_hint or hint
        self.on_close = on_close
        self.max_width = max_width
        self.scroll = 0
        self.page = 1

    def keypress(self, key: str) -> None:
        if key in ("enter", "esc", "o", "O", "q", "Q"):
            self.close()
            if self.on_close:
                self.on_close()
        elif key == "up":
            self.scroll -= 1
        elif key == "down":
            self.scroll += 1
        elif key == "page up":
            self.scroll -= self.page
        elif key == "page down":
            self.scroll += self.page
        elif key == "home":
            self.scroll = 0
        elif key == "end":
            self.scroll = 1 << 30

    def body(self, inner: int) -> List[str]:
        return self.lines if self.lines is not None else wrap(self.text, inner)

    def rows(self, inner: int, max_rows: int) -> List[Row]:
        body = self.body(inner)
        page = max(1, max_rows - 2)
        self.page = max(1, page - 1)
        self.scroll = max(0, min(self.scroll, len(body) - page))
        shown = body[self.scroll: self.scroll + page]
        hint = self.hint if len(body) <= page else self.scroll_hint
        return [[("dialog", line)] for line in shown] + [[("dialog", "")], [("dialog", hint)]]


class SelectDialog(Dialog):
    """Choices as "( x ) value" in a column; Up / Down select, Enter chooses,
    Esc cancels. on_choose(value) returns "" (done: close), an error (shown,
    the dialog stays) or None (the dialog stays, e.g. a confirmation follows)."""

    max_width = 50

    def __init__(self, title: str, choices: Sequence[Tuple[object, str]], current: object, hint: str,
                 error_prefix: str, on_choose: Callable[[object], Optional[str]]) -> None:
        super().__init__(title)
        self.choices = list(choices)
        self.current = current
        self.cursor = [value for value, _ in self.choices].index(current)
        self.hint = hint
        self.error_prefix = error_prefix
        self.on_choose = on_choose

    def keypress(self, key: str) -> None:
        if key == "up":
            self.cursor = max(0, self.cursor - 1)
        elif key == "down":
            self.cursor = min(len(self.choices) - 1, self.cursor + 1)
        elif key == "esc":
            self.close()
        elif key == "enter":
            self.error = ""
            result = self.on_choose(self.choices[self.cursor][0])
            if result == "":
                self.close()
            elif result:
                self.error = result

    def rows(self, inner: int, max_rows: int) -> List[Row]:
        rows: List[Row] = []
        for i, (value, label) in enumerate(self.choices):
            mark = "x" if value == self.current else " "
            attr = "dialog_focus" if i == self.cursor else "dialog"
            rows.append([("dialog", "  "), (attr, f" ( {mark} ) {label} ")])
        errors = self.error_rows(inner, self.error_prefix)
        return rows + [[("dialog", "")]] + (errors + [[("dialog", "")]] if errors else []) + \
            [[("dialog", line)] for line in wrap(self.hint, inner)]


class InputDialog(Dialog):
    """One line of input with a cursor (Left / Right / Home / End, Insert
    toggles insert / overwrite, Backspace / Delete). on_enter(value) closes
    the dialog (or keeps it open with self.error); Esc cancels."""

    def __init__(self, title: str, original_label: str, original: str, value: str,
                 allowed: Callable[[str], bool], max_len: int, labels: dict,
                 on_enter: Callable[["InputDialog", str], None]) -> None:
        """labels: new_value, ins, ovr, hint, error (prefix)."""
        super().__init__(title)
        self.original_label = original_label
        self.original = original
        self.value = value
        self.cursor = len(value)
        self.insert = True
        self.allowed = allowed
        self.max_len = max_len
        self.labels = labels
        self.on_enter = on_enter

    def keypress(self, key: str) -> None:
        if key == "esc":
            self.close()
        elif key == "enter":
            self.error = ""
            self.on_enter(self, self.value)
        elif key == "left":
            self.cursor = max(0, self.cursor - 1)
        elif key == "right":
            self.cursor = min(len(self.value), self.cursor + 1)
        elif key == "home":
            self.cursor = 0
        elif key == "end":
            self.cursor = len(self.value)
        elif key == "insert":
            self.insert = not self.insert
        elif key == "backspace":
            if self.cursor > 0:
                self.value = self.value[: self.cursor - 1] + self.value[self.cursor:]
                self.cursor -= 1
        elif key == "delete":
            self.value = self.value[: self.cursor] + self.value[self.cursor + 1:]
        elif len(key) == 1 and self.allowed(key):
            if self.insert or self.cursor >= len(self.value):
                if len(self.value) >= self.max_len:
                    return
                self.value = self.value[: self.cursor] + key + self.value[self.cursor:]
            else:
                self.value = self.value[: self.cursor] + key + self.value[self.cursor + 1:]
            self.cursor += 1

    def rows(self, inner: int, max_rows: int) -> List[Row]:
        mode = self.labels["ins"] if self.insert else self.labels["ovr"]
        label = f"{self.labels['new_value']} ({mode}): "
        field_w = max(8, inner - width(label))
        offset = 0 if len(self.value) < field_w else max(0, self.cursor - field_w + 1)
        shown = self.value[offset: offset + field_w]
        at = self.cursor - offset
        field: Row = [("dialog", label), ("dialog_input", shown[:at])]
        field.append(("dialog_cursor", shown[at] if at < len(shown) else "_"))
        field.append(("dialog_input", shown[at + 1:]))
        rows: List[Row] = [[("dialog", f"{self.original_label} {self.original}")], [("dialog", "")], field,
                           [("dialog", "")]]
        errors = self.error_rows(inner, self.labels["error"])
        if errors:
            rows += errors + [[("dialog", "")]]
        return rows + [[("dialog", line)] for line in wrap(self.labels["hint"], inner)]
