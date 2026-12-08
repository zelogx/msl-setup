################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: lib/netconfig_ui/preview.py
# Purpose: Rows of the right pane of 00_configNetwork.sh (the configuration
#          preview) in one or two columns, with the places of the editable
#          items
#
# Main functions:
#   - build(): Rows (urwid text markup) and the row of each editable item
#
# Notes:
#   - Two columns when the pane is 60 cells or wider (spec 3.1)
#   - The editable items of CUSTOM mode are drawn as values ("value"), the
#     focused one as "focus" (spec 8.3 "変更できる値の表示")
################################################################################

from ipaddress import IPv4Network
from typing import Dict, List, Optional, Tuple

from urwid.util import calc_width

from netconfig import items

Segment = Tuple[str, str]
Row = List[Segment]

TWO_COLUMNS_MIN_WIDTH = 60
COLUMN_GAP = 2

# Sections of the left / right column (two columns); one column: in this order
LEFT_SECTIONS = ("mainlan", "pj_networks", "ports", "dns")
RIGHT_SECTIONS = ("vpndmz", "pritunl", "vpn_dns", "vpn_pool")
ONE_COLUMN_ORDER = ("mainlan", "vpndmz", "pritunl", "vpn_dns", "vpn_pool", "pj_networks", "ports", "dns")


def addresses(cidr: str) -> int:
    """Number of addresses of a CIDR (0 if it is not valid)."""
    try:
        return IPv4Network(cidr, strict=False).num_addresses
    except ValueError:
        return 0


def vm_count(cidr: str) -> int:
    """VMs of a project network: the host addresses except the gateway."""
    return max(0, addresses(cidr) - 3)


def netbird_client_count(pool_cidr: str) -> int:
    """NetBird clients of VPN_POOL (the Network Range of NetBird): the
    addresses except the network, broadcast and routing peer addresses."""
    return max(0, addresses(pool_cidr) - 3)


def client_count(pool_cidr: str) -> int:
    """VPN clients of a per-project pool: the addresses except the network,
    broadcast and server addresses (/27: 29)."""
    return max(0, addresses(pool_cidr) - 3)


def width(text: str) -> int:
    """Display width (cells) of text."""
    return calc_width(text, 0, len(text))


def row_width(row: Row) -> int:
    return sum(width(text) for _, text in row)


class Preview:
    """Rows of the right pane and the row of each editable item (anchors)."""

    def __init__(self, rows: List[Row], anchors: Dict[str, int], order: List[str]) -> None:
        self.rows = rows
        self.anchors = anchors      # key -> row index
        self.order = order          # editable keys in screen order (focus order, Q-07)


def _sections(cfg: Dict[str, str], msg: Dict[str, str], num_pj: int, ovpn_start: int, wg_start: int,
              editable: Tuple[str, ...], focus: str, display_value) -> Dict[str, List[Row]]:
    """Rows of each section; a row with an editable item is marked by its key
    in the returned rows' first segment attribute "@<key>" (removed later)."""

    def label(key: str) -> str:
        label_key = items.FIELD_LABELS.get(key)
        return msg.get(label_key, key) if label_key else key

    def item(key: str, value: Optional[str] = None) -> Row:
        value = display_value(key, cfg) if value is None else value
        if key in editable:
            attr = "focus" if key == focus else "value"
            return [(f"@{key}", ""), ("normal", f"  {label(key)} "), (attr, value)]
        return [("normal", f"  {label(key)} {value}")]

    def title(key: str) -> Row:
        return [("normal", msg[f"display_section_{key}"])]

    def text(line: str) -> Row:
        return [("normal", line)]

    blank: Row = [("normal", "")]
    netbird = cfg.get("VPN_TYPE") == "netbird"
    sections: Dict[str, List[Row]] = {}
    sections["mainlan"] = [title("mainlan"), item("ML_CIDR"), item("ML_GW"), blank]
    sections["vpndmz"] = [title("vpndmz"), item("VPNDMZ_CIDR"), item("VPNDMZ_GW"), blank]
    # The VPN server (section key "pritunl" for both types; the title follows the type)
    sections["pritunl"] = [title("netbird" if netbird else "pritunl"), item("PT_IG_IP"), item("PT_EG_IP"), blank]
    sections["vpn_dns"] = [title("vpn_dns"), item("VPN_DNS_IP"), blank]

    if netbird:
        # One pool for all the clients (the Network Range of NetBird)
        sections["vpn_pool"] = [title("vpn_pool"), item("VPN_POOL"),
                                text("  " + msg["clients_total"].format(
                                    count=netbird_client_count(cfg.get("VPN_POOL", "")))), blank]
    # Clients of one project (OpenVPN and WireGuard pools have the same size)
    clients = [[("normal", f"  {msg['clients_per_pj']}")],
               [("normal", f"    OpenVPN {client_count(cfg.get('OVPN_POOL1', ''))} / "
                           f"WireGuard {client_count(cfg.get('WG_POOL1', ''))}")]]
    pool = [title("vpn_pool"), item("VPN_POOL")] + clients + [
            [("normal", f"  OVPN_POOL = {cfg.get('OVPN_POOL', '')}")], [("normal", "  OpenVPN Pools:")]]
    pool += [[("normal", f"    OVPN_POOL{i} = {cfg.get(f'OVPN_POOL{i}', '')}")] for i in range(1, num_pj + 1)]
    pool += [[("normal", f"  WG_POOL   = {cfg.get('WG_POOL', '')}")], [("normal", "  WireGuard Pools:")]]
    pool += [[("normal", f"    WG_POOL{i} = {cfg.get(f'WG_POOL{i}', '')}")] for i in range(1, num_pj + 1)]
    if not netbird:
        sections["vpn_pool"] = pool + [blank]

    pj = [title("pj_networks"), item("PJALL_CIDR"), blank,
          [("normal", "PJID | CIDR               | GW              | VMs")],
          [("normal", "-----+--------------------+-----------------+------")]]
    for i in range(1, num_pj + 1):
        cidr, gw = cfg.get(f"PJ{i:02d}_CIDR", ""), cfg.get(f"PJ{i:02d}_GW", "")
        pj.append([("normal", f"PJ{i:02d} | {cidr.ljust(18)} | {gw.ljust(15)} | {vm_count(cidr)}")])
    sections["pj_networks"] = pj + [blank]

    if netbird:
        # What the user sets on the router (spec 3.1; 01 shows it again). No
        # static route of VPN_POOL: masquerade for the MainLAN (REVIEW_NOTES F-39)
        ig = cfg.get("PT_IG_IP", "")
        sections["ports"] = [
            title("router"),
            text(msg["router_static_route"].format(cidr=cfg.get("PJALL_CIDR", ""), ip=cfg.get("PVE_IP", ""))),
            text(msg["router_port_forward"].format(proto="TCP", port=cfg.get("NB_TCP_PORT", ""), ip=ig)),
            text(msg["router_port_forward"].format(proto="UDP", port=cfg.get("NB_UDP_PORT", ""), ip=ig)),
            blank]
    else:
        sections["ports"] = [title("ports"),
                             [("normal", f"OpenVPN:  {ovpn_start} - {ovpn_start + num_pj - 1}")],
                             [("normal", f"WireGuard: {wg_start} - {wg_start + num_pj - 1}")], blank]
    sections["dns"] = [title("dns"), item("DNS_IP1"), item("DNS_IP2"), blank]
    return sections


def _strip_anchor(row: Row) -> Tuple[Row, str]:
    if row and row[0][0].startswith("@"):
        return row[1:], row[0][0][1:]
    return row, ""


def _stack(sections: Dict[str, List[Row]], names) -> List[Row]:
    rows: List[Row] = []
    for name in names:
        rows.extend(sections[name])
    return rows


def build(cfg: Dict[str, str], msg: Dict[str, str], num_pj: int, ovpn_start: int, wg_start: int,
          pane_width: int, editable: Tuple[str, ...] = (), focus: str = "",
          display_value=None) -> Preview:
    """Rows of the right pane for its width. editable: keys drawn as editable
    values (CUSTOM mode); focus: the focused key."""
    display_value = display_value or (lambda key, c: c.get(key, ""))
    header: List[Row] = [[("normal", msg["preview_title"])],
                         [("normal", "-" * 40)]]
    if not cfg:
        return Preview(header + [[("normal", msg["preview_empty"])]], {}, [])
    sections = _sections(cfg, msg, num_pj, ovpn_start, wg_start, editable, focus, display_value)

    if pane_width < TWO_COLUMNS_MIN_WIDTH:
        rows: List[Row] = []
        anchors: Dict[str, int] = {}
        for row in header + _stack(sections, ONE_COLUMN_ORDER):
            row, key = _strip_anchor(row)
            if key:
                anchors[key] = len(rows)
            rows.append(row)
        order = sorted(anchors, key=lambda k: anchors[k])
        return Preview(rows, anchors, order)

    left = header + _stack(sections, LEFT_SECTIONS)
    right = _stack(sections, RIGHT_SECTIONS)
    col_width = max(20, (pane_width - COLUMN_GAP) // 2)
    left_width = max(max(row_width(_strip_anchor(r)[0]) for r in left), col_width)
    # A narrower gap when very large networks make the left column wide
    right_width = max(row_width(_strip_anchor(r)[0]) for r in right)
    gap = COLUMN_GAP if left_width + COLUMN_GAP + right_width <= pane_width else 1
    rows = []
    anchors = {}
    left_keys: List[str] = []
    right_keys: List[str] = []
    for i in range(max(len(left), len(right))):
        lrow, lkey = _strip_anchor(left[i]) if i < len(left) else ([], "")
        rrow, rkey = _strip_anchor(right[i]) if i < len(right) else ([], "")
        pad = left_width - row_width(lrow) + gap
        rows.append(lrow + [("normal", " " * pad)] + rrow)
        for key, keys in ((lkey, left_keys), (rkey, right_keys)):
            if key:
                anchors[key] = i
                keys.append(key)
    # Q-07: the left column from top to bottom, then the right column
    return Preview(rows, anchors, left_keys + right_keys)
