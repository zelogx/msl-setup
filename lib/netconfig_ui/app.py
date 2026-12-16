################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: lib/netconfig_ui/app.py
# Purpose: Screen of 00_configNetwork.sh (urwid): main screen, focus, keys
#          and the flow of the dialogs
#
# Main functions:
#   - App: The whole screen as one urwid widget (render / keypress)
#   - run(): Start the urwid main loop
#
# Notes:
#   - The values and the checks are in lib/netconfig/editor.py
#   - Focus order (Q-07): the left pane from top to bottom, SAVE, then the
#     editable items of the right pane in screen order. Left / Right move
#     between the panes (CUSTOM). Mode and project count are chosen in a
#     dialog (Enter)
#   - Tests drive App with keypress() / render() without a terminal
################################################################################

from typing import Callable, List, Optional, Tuple

import urwid

from netconfig import editor as editor_mod
from netconfig import envfile, items, rules

from . import palette, preview
from .widgets import ConfirmDialog, Dialog, InputDialog, NoticeDialog, SelectDialog, clip

MIN_COLS, MIN_ROWS = 80, 24
# Items of the left pane (focus order): the ports follow the VPN type
LEFT_ITEMS_COMMON = ("vpn", "mode", "num_pj")
PORT_ITEMS = {"pritunl": ("ovpn", "wg"), "netbird": ("nb_tcp", "nb_udp")}
PAGE_SCROLL = 5


class App(urwid.Widget):
    """The configuration editor. finished becomes True when the TUI should end."""

    _sizing = frozenset(["box"])
    _selectable = True

    def __init__(self, runner, lang: str, msg: dict, env_path: str = "", reference_env: str = "",
                 log: Optional[Callable[[str, str], None]] = None,
                 timed: Optional[Callable] = None, version: str = "") -> None:
        """runner: ConfigRunner of 00 (proposals, existing networks, .env, SVG).
        env_path: the .env to offer to load. reference_env: the .env shown in
        reference (read-only) mode. version: shown after the title."""
        super().__init__()
        self.lang = lang
        self.msg = msg
        self.version = version
        self.log = log or (lambda level, text: None)
        self.timed = timed or (lambda what, func, *args: func(*args))
        self.editor = editor_mod.Editor(runner, lang, msg, log=self.log)
        self.reference = bool(reference_env)
        self.dialogs: List[Dialog] = []
        self.size: Tuple[int, int] = (MIN_COLS, MIN_ROWS)
        self.status = msg["status_ready"]
        self.status_warning = ""
        self.scroll = 0
        self.follow_focus = False
        self.finished = False
        self.loop: Optional[urwid.MainLoop] = None
        if self.reference:
            self.focused = ""
            self.editor.apply_reference_values(envfile.read_env(reference_env))
            self.status = msg["status_reference"]
            self.push(NoticeDialog(msg["reference_title"],
                                   "\n".join([msg["reference_msg1"], msg["reference_msg2"], msg["reference_msg3"]]),
                                   msg["notice_ok"]))
            return
        self.focused = LEFT_ITEMS_COMMON[0]
        self._set_error(self.editor.recalculate())
        if env_path:
            self._offer_env(env_path)

    # ---- state -----------------------------------------------------------

    def push(self, dialog: Dialog) -> Dialog:
        self.dialogs.append(dialog)
        self._invalidate()
        return dialog

    @property
    def dialog(self) -> Optional[Dialog]:
        """The dialog that gets the keys, or None."""
        return self.dialogs[-1] if self.dialogs else None

    def finish(self) -> None:
        self.finished = True
        if self.loop:
            raise urwid.ExitMainLoop()

    def _ready(self) -> None:
        self.status = self.msg["status_ready"]

    def _set_error(self, error: str) -> None:
        if error:
            self.status = f"{self.msg['status_error']}{error}"
        else:
            self._ready()

    def status_is_error(self) -> bool:
        return self.status.startswith(self.msg["status_error"])

    def pane_widths(self) -> Tuple[int, int]:
        cols = self.size[0]
        left = max(24, cols * 25 // 100)
        return left, cols - left - 1

    def preview(self) -> preview.Preview:
        editable = tuple(self.editor.custom_keys) if self.editor.mode == "CUSTOM" and not self.reference else ()
        return preview.build(self.editor.config or self.editor.last_good_config, self.msg, self.editor.num_pj,
                             self.editor.ovpn_start, self.editor.wg_start, self.pane_widths()[1],
                             editable, self.focused, self.editor.display_value)

    def left_items(self) -> List[str]:
        """Focusable items of the left pane, from top to bottom."""
        return list(LEFT_ITEMS_COMMON) + list(PORT_ITEMS[self.editor.vpn_type])

    def focus_order(self) -> List[str]:
        """Q-07: the left pane, SAVE, then the right pane in screen order."""
        if self.reference:
            return []
        order = self.left_items() + ["save"]
        if self.editor.mode == "CUSTOM":
            order += self.preview().order
        return order

    def move_focus(self, name: str) -> None:
        self.focused = name
        self.follow_focus = True

    # ---- keys ------------------------------------------------------------

    def keypress(self, size, key: str) -> Optional[str]:
        self.size = (size[0], size[1]) if len(size) > 1 else (size[0], self.size[1])
        if key == "ctrl c":
            raise KeyboardInterrupt
        if self.dialogs:
            self.dialogs[-1].keypress(key)
            self.dialogs = [d for d in self.dialogs if not d.closed]
        elif self.reference:
            self._reference_key(key)
        else:
            self._main_key(key)
        self._invalidate()
        return None

    def _reference_key(self, key: str) -> None:
        """Read-only: Esc exits without confirmation, PgUp / PgDn scroll."""
        if key == "esc":
            self.finish()
        elif key in ("page up", "page down"):
            self._scroll(key)

    def _scroll(self, key: str) -> None:
        self.scroll = max(0, self.scroll + (PAGE_SCROLL if key == "page down" else -PAGE_SCROLL))
        self.follow_focus = False

    def _main_key(self, key: str) -> None:
        order = self.focus_order()
        if self.focused not in order:
            self.focused = order[0]
        if key in ("tab", "down", "shift tab", "up"):
            step = 1 if key in ("tab", "down") else -1
            self.move_focus(order[(order.index(self.focused) + step) % len(order)])
            self._ready()
            self.status_warning = ""
        elif key in ("left", "right"):
            right_items = order[len(self.left_items()) + 1:]
            if not right_items:
                return
            in_right = self.focused in right_items
            if key == "right" and not in_right:
                self.move_focus(right_items[0])
            elif key == "left" and in_right:
                self.move_focus(self.left_items()[0])
            self._ready()
            self.status_warning = ""
        elif key in ("page up", "page down"):
            self._scroll(key)
        elif key == "esc":
            self._confirm_exit()
        elif key in ("n", "N"):
            self._show_networks()
        elif key in ("e", "E") and self.status_is_error():
            self.push(NoticeDialog(self.msg["error_title"], self.status[len(self.msg["status_error"]):],
                                   self.msg["notice_ok"], scroll_hint=self.msg["notice_hint"]))
        elif key == "enter":
            self._enter()
        elif self.focused in ("ovpn", "wg") and key.isdigit() and len(key) == 1:
            # A digit on a start port opens its dialog with that digit
            self._edit_port(self.focused, key)
        elif self.focused in ("nb_tcp", "nb_udp") and key.isdigit() and len(key) == 1:
            self._edit_nb_port(self.focused[3:], key)

    def _enter(self) -> None:
        if self.focused == "vpn":
            self._select_vpn()
        elif self.focused == "mode":
            self._select_mode()
        elif self.focused == "num_pj":
            self._select_num_pj()
        elif self.focused in ("ovpn", "wg"):
            self._edit_port(self.focused, str(getattr(self.editor, f"{self.focused}_start")))
        elif self.focused in ("nb_tcp", "nb_udp"):
            self._edit_nb_port(self.focused[3:], str(getattr(self.editor, f"{self.focused}_port")))
        elif self.focused == "save":
            self._save()
        else:
            self._edit_field(self.focused)

    # ---- dialogs ---------------------------------------------------------

    def _confirm(self, prefix: str, lines: List[str], on_result: Callable[[bool], None],
                 default_yes: bool = True, yes: str = "yes", no: str = "no") -> None:
        """Yes / No dialog from the messages <prefix>_title, <prefix>_<yes> / _<no>."""
        msg = self.msg
        self.push(ConfirmDialog(msg[f"{prefix}_title"], lines,
                                [(msg[f"{prefix}_{yes}"], True), (msg[f"{prefix}_{no}"], False)],
                                on_result, default=0 if default_yes else 1, cancel=False))

    def _offer_env(self, env_path: str) -> None:
        def answer(load: bool) -> None:
            if not load:
                return  # Esc / No: start with the defaults (Q-06)
            loaded, reason = self.editor.load_env(env_path)
            if loaded:
                self._ready()
                self.scroll = 0
            else:
                self.status = f"{self.msg['status_error']}{self.msg['load_env_failed']} ({reason})"
        self._confirm("load_env", [self.msg["load_env_msg"], self.msg["load_env_msg2"]], answer)

    def _confirm_exit(self) -> None:
        def answer(discard: bool) -> None:
            if discard:
                self.finish()
            else:
                self._ready()
        self._confirm("exit", [self.msg["exit_msg1"], self.msg["exit_msg2"]], answer, default_yes=False,
                      yes="discard", no="cancel")

    def _show_networks(self) -> None:
        title = self.msg["networks_title"]
        try:
            networks = self.editor.runner.existing_networks()
        except Exception as exc:  # noqa: BLE001
            self.push(NoticeDialog(title, f"{self.msg['networks_error']}: {exc}", self.msg["notice_ok"]))
            return
        lines = [f"{n.cidr}  ({n.label})" if n.label else n.cidr for n in networks]
        lines = ([f"{i:>2}. {line}" for i, line in enumerate(lines, 1)] if lines
                 else [self.msg["networks_empty"]])
        self.push(NoticeDialog(f"{title} ({len(networks)})", "", self.msg["networks_hint"],
                               lines=lines, max_width=90))

    def _select_vpn(self) -> None:
        """VPN server type. The ports of each type are kept (Editor)."""
        def choose(vpn_type: object) -> Optional[str]:
            if vpn_type != self.editor.vpn_type:
                self.editor.set_vpn_type(str(vpn_type))
                self.scroll = 0
            self._ready()
            return ""

        self.push(SelectDialog(self.msg["select_vpn_title"],
                               [(t, self.msg[f"vpn_{t}"]) for t in items.VPN_TYPE_CHOICES],
                               self.editor.vpn_type, self.msg["select_hint"], self.msg["status_error"], choose))

    def _select_mode(self) -> None:
        ed = self.editor

        def choose(mode: object) -> Optional[str]:
            if mode == ed.mode:
                return ""
            if mode == "CUSTOM":
                ed.set_custom()
                self._ready()
                return ""
            # CUSTOM -> AUTO: values are reset after a confirmation (Q-09)
            def answer(yes: bool) -> None:
                if not yes:
                    return
                error = ed.set_auto()
                if error:
                    dialog.error = error
                    return
                dialog.close()
                self.dialogs = [d for d in self.dialogs if not d.closed]
                self.scroll = 0
                self._ready()
            self._confirm("auto_switch", [self.msg["auto_switch_msg1"], self.msg["auto_switch_msg2"],
                                          self.msg["auto_switch_msg3"]], answer, default_yes=False)
            return None

        dialog = self.push(SelectDialog(self.msg["select_mode_title"],
                                        [("AUTO", self.msg["mode_auto"]), ("CUSTOM", self.msg["mode_custom"])],
                                        ed.mode, self.msg["select_hint"], self.msg["status_error"], choose))

    def _select_num_pj(self) -> None:
        def choose(num_pj: object) -> Optional[str]:
            if num_pj == self.editor.num_pj:
                return ""
            error, warning = self.editor.change_num_pj(num_pj)
            if error:
                return error  # shown in the dialog; the count is not changed (Q-10)
            self._ready()
            self.status_warning = warning
            self.scroll = 0
            return ""

        self.push(SelectDialog(self.msg["select_pj_title"], [(n, str(n)) for n in items.NUM_PJ_CHOICES],
                               self.editor.num_pj, self.msg["select_hint"], self.msg["status_error"], choose))

    def _input_labels(self) -> dict:
        msg = self.msg
        return {"new_value": msg["input_new_value"], "ins": msg["input_ins"], "ovr": msg["input_ovr"],
                "hint": msg["input_hint"], "error": msg["status_error"]}

    def _edit_port(self, which: str, value: str) -> None:
        """Start port dialog (K-26: the item and its original value). Errors
        keep it open, as for the CUSTOM items (2026-10-25)."""
        original = str(getattr(self.editor, f"{which}_start"))

        def enter(dialog: InputDialog, text: str) -> None:
            # An empty value is out of the range (rules.check_ports)
            error = self.editor.set_port(which, int(text) if text else 0)
            if error:
                dialog.error = error
                return
            dialog.close()
            self._ready()

        self.push(InputDialog(self.msg["input_title"].format(label=self.msg[f"{which}_start_label"]),
                              self.msg["input_original"], original, value, str.isdigit, 5,
                              self._input_labels(), enter))

    def _edit_nb_port(self, which: str, value: str) -> None:
        """NetBird TCP / UDP port dialog (as the start ports of Pritunl)."""
        original = str(getattr(self.editor, f"nb_{which}_port"))

        def enter(dialog: InputDialog, text: str) -> None:
            # An empty value is out of the range (rules.check_nb_ports)
            error = self.editor.set_nb_port(which, int(text) if text else 0)
            if error:
                dialog.error = error
                return
            dialog.close()
            self._ready()

        self.push(InputDialog(self.msg["input_title"].format(label=self.msg[f"nb_{which}_label"]),
                              self.msg["input_original"], original, value, str.isdigit, 5,
                              self._input_labels(), enter))

    def _edit_field(self, key: str) -> None:
        """CUSTOM item dialog; errors (also of the items depending on it, Q-10)
        keep it open."""
        ed = self.editor
        original = ed.config.get(key, "") or ""

        def commit(dialog: InputDialog, text: str) -> None:
            ok, error = ed.set_field(key, text)
            if not ok:
                dialog.error = error
                return
            dialog.close()
            self.dialogs = [d for d in self.dialogs if not d.closed]
            self.status = self.msg["saved_field"].format(key=key)

        def enter(dialog: InputDialog, text: str) -> None:
            ok, error = ed.check_field(key, text)
            if not ok:
                dialog.error = error
                return
            ip = text.strip()
            if key == "PT_IG_IP" and ed.ingress_ip_in_use(ip):
                # Q-03: used only if confirmed (default No keeps the dialog open)
                self._confirm("ig_in_use", [self.msg["ig_in_use_msg1"].format(ip=ip), self.msg["ig_in_use_msg2"],
                                            self.msg["ig_in_use_msg3"]],
                              lambda yes: commit(dialog, text) if yes else None, default_yes=False)
                return
            commit(dialog, text)

        label = self.msg[items.FIELD_LABELS[key]].rstrip(":")
        self.push(InputDialog(self.msg["input_title_field"].format(label=label, key=key),
                              self.msg["input_original"], original, original,
                              lambda ch: ch.isdigit() or ch in "./", 20, self._input_labels(), enter))

    # ---- save ------------------------------------------------------------

    def _save(self) -> None:
        custom = self.editor.mode == "CUSTOM"
        error = self.editor.check_before_save(custom)
        if error:
            self._set_error(error)
            return
        if not custom:
            self._write(custom)
            return

        def answer(yes: bool) -> None:
            if yes:
                self._write(custom)
            else:
                self._ready()
        self._confirm("generate", [self.msg["generate_msg1"], self.msg["generate_msg2"], self.msg["generate_msg3"]],
                      answer)

    def _write(self, custom: bool) -> None:
        msg = self.msg
        try:
            self.timed("Writing .env", self.editor.save, custom)
        except Exception as exc:  # noqa: BLE001
            # K-18: the whole error, scrolled when long
            self.push(NoticeDialog(msg["env_fail_title"], f"{msg['env_fail_msg']}\n{exc}", msg["notice_ok"],
                                   scroll_hint=msg["notice_hint"]))
            return
        self.push(NoticeDialog(msg["env_success_title"], msg["env_success_msg"], msg["env_result_ok"],
                               on_close=self._ask_svg))

    def _ask_svg(self) -> None:
        msg = self.msg
        ed = self.editor
        if not ed.runner.svg_template_available(ed.vpn_type, ed.num_pj):
            # No template of this VPN type yet (NetBird, Q-11): not offered
            self.log("INFO", f"No network diagram template for VPN {ed.vpn_type}, {ed.num_pj} projects; "
                             "the diagram is not offered")
            self.finish()
            return

        def answer(yes: bool) -> None:
            if not yes:
                self.finish()
                return
            try:
                self.timed("Generating the network diagram", self.editor.runner.generate_svg)
                title, text = msg["svg_success_title"], msg["svg_success_msg"]
            except Exception as exc:  # noqa: BLE001
                title, text = msg["svg_fail_title"], f"{msg['svg_fail_msg']}\n{exc}"
            self.push(NoticeDialog(title, text, msg["notice_ok"], on_close=self.finish,
                                   scroll_hint=msg["notice_hint"]))
        self._confirm("svg_dialog", [msg["svg_dialog_msg"], msg["svg_dialog_msg2"]], answer)

    # ---- drawing ---------------------------------------------------------

    def render(self, size, focus: bool = False) -> urwid.Canvas:
        self.size = (size[0], size[1])
        return self._widget().render(size, focus)

    def _widget(self) -> urwid.Widget:
        cols, rows = self.size
        if cols < MIN_COLS or rows < MIN_ROWS:
            return urwid.Filler(urwid.AttrMap(urwid.Text(self.msg["status_resize"], wrap="clip"), "error"),
                                valign="top")
        body_h = rows - 2
        left_w, right_w = self.pane_widths()
        widget: urwid.Widget = urwid.Pile([
            ("pack", self._title_row()),
            (body_h, urwid.Columns([
                (left_w, _rows_box(self._left_rows(body_h))),
                (1, _rows_box([[("normal", palette.line_chars()["vline"])]] * body_h)),
                (right_w, _rows_box(self._right_rows(body_h))),
            ])),
            ("pack", self._status_row(cols)),
        ])
        for dialog in self.dialogs:
            box, w, h = dialog.widget(cols, rows)
            widget = urwid.Overlay(box, widget, "center", w, "middle", h)
        return widget

    def _title_row(self) -> urwid.Widget:
        version = f"  v{self.version}" if self.version else ""
        parts: list = [urwid.Text(("title", f"  {self.msg['title']}{version}"), wrap="clip")]
        if self.reference:
            parts.append(("pack", urwid.Text(("marker", self.msg["reference_marker"]))))
            parts.append((2, urwid.Text("")))
        return urwid.AttrMap(urwid.Columns(parts), "title")

    def _left_rows(self, height: int) -> List[list]:
        ed, msg = self.editor, self.msg

        def value(name: str, text: str) -> list:
            if self.reference:
                attr = "normal"
            else:
                attr = "focus" if self.focused == name else "value"
            return [("normal", " "), (attr, f" {text} ")]

        def ports(start: int, shown: int) -> List[list]:
            numbers = [start + i for i in range(1, ed.num_pj)]
            if len(numbers) > shown:
                numbers = numbers[: max(0, shown - 1)]
                return [[("normal", f"  {n}")] for n in numbers] + [[("normal", "  ...")]]
            return [[("normal", f"  {n}")] for n in numbers]

        fixed = 12 if self.reference else 15
        shown = max(0, (height - fixed) // 2 - 1)   # ports after the first one, per protocol
        blank = [("normal", "")]
        rows = [[("normal", f" {msg['vpn_label']}")], value("vpn", msg[f"vpn_{ed.vpn_type}"]), blank,
                [("normal", f" {msg['mode_label']}")],
                value("mode", msg["mode_auto"] if ed.mode == "AUTO" else msg["mode_custom"]), blank,
                [("normal", f" {msg['num_pj_label']}")], value("num_pj", str(ed.num_pj)), blank]
        if ed.vpn_type == "netbird":
            # One TCP and one UDP port whatever the project count
            rows += [[("normal", f" {msg['nb_tcp_port_label']}")], value("nb_tcp", str(ed.nb_tcp_port)), blank,
                     [("normal", f" {msg['nb_udp_port_label']}")], value("nb_udp", str(ed.nb_udp_port))]
        else:
            rows += [[("normal", f" {msg['ovpn_ports_label']}")], value("ovpn", str(ed.ovpn_start))]
            rows += ports(ed.ovpn_start, shown)
            rows += [blank, [("normal", f" {msg['wg_ports_label']}")], value("wg", str(ed.wg_start))]
            rows += ports(ed.wg_start, shown)
        if not self.reference:
            rows += [blank, [("normal", " " + palette.line_chars()["hline"] * (self.pane_widths()[0] - 4))],
                     [("normal", " "), ("focus" if self.focused == "save" else "button", f"[ {msg['ok_button']} ]")]]
        return rows[:height]

    def _right_rows(self, height: int) -> List[list]:
        pv = self.preview()
        if self.follow_focus and self.focused in pv.anchors:
            line = pv.anchors[self.focused]
            if line < self.scroll:
                self.scroll = line
            elif line >= self.scroll + height:
                self.scroll = line - height + 1
        self.follow_focus = False
        self.scroll = max(0, min(self.scroll, len(pv.rows) - height))
        return pv.rows[self.scroll: self.scroll + height]

    def _status_row(self, cols: int) -> urwid.Widget:
        if self.status_warning:
            text, attr = self.status_warning, "warning"
        elif self.status_is_error():
            text, attr = self.status, "error"
        else:
            text, attr = self.status, "status"
        more = self.msg["status_more"] if attr == "error" else ""
        text = clip(text, cols - 1, more)
        return urwid.AttrMap(urwid.Text(text + " " * (cols - 1 - preview.width(text)), wrap="clip"), attr)


def _rows_box(rows: List[list]) -> urwid.Widget:
    """Box widget showing rows of markup (clipped, from the top)."""
    markup: list = []
    for i, row in enumerate(rows):
        markup.extend(seg for seg in row if seg[1])
        if i < len(rows) - 1:
            markup.append("\n")
    return urwid.Filler(urwid.Text(markup or "", wrap="clip"), valign="top")


def run(app: App) -> None:
    """Run the main loop until the app finishes (Ctrl+C raises KeyboardInterrupt)."""
    screen = urwid.raw_display.Screen()
    loop = urwid.MainLoop(app, palette.palette(), screen=screen, handle_mouse=False)
    app.loop = loop
    loop.run()
