################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: lib/netconfig/rules.py
# Purpose: Input checks of the network configuration (rules R-01 .. R-14 of
#          docs/specs/00_configNetwork_current_spec.md, chapter 4)
#
# Main functions:
#   - check_ports(): Start ports of OpenVPN / WireGuard (Pritunl)
#   - check_nb_ports(): TCP / UDP ports of NetBird
#   - check_field(): One item edited in CUSTOM mode
#   - check_change(): An edited item and the items depending on it (Q-10)
#   - check_sizes(): PJALL_CIDR / VPN_POOL large enough for NUM_PJ (R-04, R-05)
#   - check_network_conflicts(): Overlaps of the parent / derived CIDRs
#   - check_before_save(): All checks of the SAVE button
#
# Notes:
#   - Moved from TUIApp of 00_configNetwork.sh without changing the results or
#     the English messages; Japanese added (K-15). Each function returns
#     (ok, message); lang is "en" (default) or "jp".
#   - The existing networks are passed in by the caller: host.ExistingNetwork
#     (messages name where the network was found) or plain CIDR strings.
################################################################################

import re
from ipaddress import IPv4Address, IPv4Network, ip_address
from typing import Dict, Iterable, List, Optional, Sequence, Tuple

from . import derive
from .host import overlapping

Result = Tuple[bool, str]

PARENT_KEYS = ("VPNDMZ_CIDR", "VPN_POOL", "PJALL_CIDR")

# Editable items that may be empty (K-16: DNS_IP2 is omitted)
OPTIONAL_KEYS = ("DNS_IP2",)

# "Private" is RFC1918 only (Q-01): the networks 0102 isolates the tenants from
RFC1918_NETWORKS = tuple(IPv4Network(n) for n in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"))

# Messages in English and Japanese (K-15; spec 8.5). The English texts are
# the ones of the curses version of 00
MESSAGES = {
    "en": {
        "not_within": "address {ip} is not within {cidr}",
        "network_address": "cannot use network address {ip} (network CIDR: {cidr})",
        "broadcast_address": "cannot use broadcast address {ip} (network CIDR: {cidr})",
        "invalid_address": "invalid address or subnet: {reason}",
        "port_range": "{proto} port must be 1024-65535",
        "ports_exceed": "{proto} ports exceed max (need {num_pj} ports from {start})",
        "port_conflict": "Port conflict: OpenVPN ({ov_start}-{ov_end}) overlaps WireGuard ({wg_start}-{wg_end})",
        "overlaps_existing": "{key}: overlaps with existing network {network}",
        "overlaps_other": "{key}: overlaps with {other} ({cidr})",
        "invalid_cidr": "{key}: invalid CIDR format (e.g., {example})",
        "not_private_range": "{key}: must be private IP range",
        "min_30": "{key}: minimum /30 required for gateway assignment",
        "invalid_ipv4": "{key}: invalid IPv4 format (e.g., {example})",
        "not_private_ip": "{key}: must be private IP address",
        "same_as": "{key}: cannot be same as {other} ({ip})",
        "value_required": "{key}: value required",
        "host_bits": "{key}: '{cidr}' is not a network address (host bits are set). Suggested: {suggested}",
        "not_network_address": "{key}: must use network address, not host address",
        "save_overlaps": "{key} overlaps with {other} ({cidr})",
        "save_overlaps_existing": "{key} ({cidr}) overlaps with existing network {network}",
        "save_required": "{key} is required",
        "vpn_dns_not_public": ("Only public IP addresses can be specified at this time. If you need a "
                               "private IP address, set it directly in the VPN server settings."),
        # Short enough for the status line of an 80-column terminal (with an example)
        "PJALL_CIDR_too_small": "PJALL_CIDR: /{prefix} too small for {num_pj} PJs (need /{max_prefix}+)",
        "VPN_POOL_too_small": "VPN_POOL: /{prefix} too small for {num_pj} PJs (need /{max_prefix}+)",
        "free_example": "e.g. {cidr}",
    },
    "jp": {
        "not_within": "アドレス {ip} が {cidr} の範囲外です",
        "network_address": "ネットワークアドレス {ip} は使えません（ネットワーク: {cidr}）",
        "broadcast_address": "ブロードキャストアドレス {ip} は使えません（ネットワーク: {cidr}）",
        "invalid_address": "アドレスまたはサブネットが正しくありません: {reason}",
        "port_range": "{proto} のポートは 1024〜65535 にしてください",
        "ports_exceed": "{proto} のポートが 65535 を超えます（{start} から {num_pj} 個必要）",
        "port_conflict": "ポートが重なっています: OpenVPN（{ov_start}-{ov_end}）と WireGuard（{wg_start}-{wg_end}）",
        "overlaps_existing": "{key}: 既設ネットワーク {network} と重なっています",
        "overlaps_other": "{key}: {other}（{cidr}）と重なっています",
        "invalid_cidr": "{key}: CIDR の形式が正しくありません（例: {example}）",
        "not_private_range": "{key}: プライベートアドレス（RFC1918）の範囲にしてください",
        "min_30": "{key}: ゲートウェイを割り当てるには /30 以上が必要です",
        "invalid_ipv4": "{key}: IPv4 アドレスの形式が正しくありません（例: {example}）",
        "not_private_ip": "{key}: プライベートアドレス（RFC1918）にしてください",
        "same_as": "{key}: {other}（{ip}）と同じにはできません",
        "value_required": "{key}: 値を入力してください",
        "host_bits": "{key}: '{cidr}' はネットワークアドレスではありません（ホスト部が 0 ではない）。候補: {suggested}",
        "not_network_address": "{key}: ホストアドレスではなく、ネットワークアドレスにしてください",
        "save_overlaps": "{key} と {other}（{cidr}）が重なっています",
        "save_overlaps_existing": "{key}（{cidr}）が既設ネットワーク {network} と重なっています",
        "save_required": "{key} を入力してください",
        "vpn_dns_not_public": ("現時点ではパブリック IP しか指定できません。プライベート IP が必要な場合は、"
                               "VPN サーバーの設定で直接設定してください。"),
        "PJALL_CIDR_too_small": "PJALL_CIDR: /{prefix} は {num_pj} PJ に不足（/{max_prefix} 以上）",
        "VPN_POOL_too_small": "VPN_POOL: /{prefix} は {num_pj} PJ に不足（/{max_prefix} 以上）",
        "free_example": "例: {cidr}",
    },
}


def message(lang: str, name: str, **values) -> str:
    """Message name of MESSAGES in lang (English if lang is unknown)."""
    return MESSAGES.get(lang, MESSAGES["en"])[name].format(**values)


def is_valid_ipv4(ip_str: str) -> bool:
    """True for a dotted IPv4 address (0.0.0.0 - 255.255.255.255)."""
    try:
        if not re.match(r"^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$", ip_str.strip()):
            return False
        return all(0 <= int(o) <= 255 for o in ip_str.strip().split("."))
    except (ValueError, AttributeError):
        return False


def is_valid_cidr(cidr_str: str) -> bool:
    """True for CIDR notation with a prefix (e.g. 192.168.0.0/24)."""
    try:
        cidr_str = cidr_str.strip()
        if not re.match(r"^[0-9\.]+/[0-9]+$", cidr_str):
            return False
        ip, prefix_str = cidr_str.split("/")
        prefix = int(prefix_str)
        if not is_valid_ipv4(ip):
            return False
        return 0 <= prefix <= 32
    except (ValueError, AttributeError):
        return False


def is_network_aligned(cidr_str: str) -> bool:
    """True if the address is the network address (192.168.0.0/24, not 192.168.1.1/24)."""
    try:
        cidr_str = cidr_str.strip()
        net = IPv4Network(cidr_str, strict=False)
        return cidr_str == f"{net.network_address}/{cidr_str.split('/')[1]}"
    except ValueError:
        return False


def aligned_network_cidr(cidr_str: str) -> str:
    """Network CIDR for the input, keeping the prefix (192.168.180.0/20 -> 192.168.176.0/20)."""
    try:
        cidr_str = cidr_str.strip()
        net = IPv4Network(cidr_str, strict=False)
        return f"{net.network_address}/{cidr_str.split('/')[1]}"
    except Exception:  # noqa: BLE001
        return ""


def network_alignment_error(field_key: str, cidr_str: str, lang: str = "en") -> str:
    """Message for a CIDR whose host bits are set."""
    suggested = aligned_network_cidr(cidr_str)
    if suggested and suggested != cidr_str.strip():
        return message(lang, "host_bits", key=field_key, cidr=cidr_str, suggested=suggested)
    return message(lang, "not_network_address", key=field_key)


def is_public_ip(ip_str: str) -> bool:
    """True for an address reachable on the Internet: ipaddress is_global and not
    multicast (is_global alone accepts e.g. 224.0.0.1)."""
    try:
        addr = IPv4Address(ip_str.strip())
    except (ValueError, AttributeError):
        return False
    return addr.is_global and not addr.is_multicast


def is_private_ip(ip_str: str) -> bool:
    """True for an RFC1918 address (Q-01)."""
    try:
        addr = IPv4Address(ip_str.strip())
    except (ValueError, AttributeError):
        return False
    return any(addr in net for net in RFC1918_NETWORKS)


def is_private_cidr(cidr_str: str) -> bool:
    """True if the whole network is inside one RFC1918 range (Q-01:
    192.168.0.0/15 is not, its range goes up to 192.169.255.255)."""
    try:
        net = IPv4Network(cidr_str.strip(), strict=False)
    except (ValueError, AttributeError):
        return False
    return any(net.subnet_of(private) for private in RFC1918_NETWORKS)


def host_address_in_subnet(ip: str, subnet_cidr: str, lang: str = "en") -> Result:
    """The IP is a host address of the subnet (not the network / broadcast address)."""
    try:
        subnet = IPv4Network(subnet_cidr, strict=False)
        addr = ip_address(ip.strip())
        if addr not in subnet:
            return (False, message(lang, "not_within", ip=ip, cidr=subnet_cidr))
        if addr == subnet.network_address:
            return (False, message(lang, "network_address", ip=ip, cidr=subnet_cidr))
        if addr == subnet.broadcast_address:
            return (False, message(lang, "broadcast_address", ip=ip, cidr=subnet_cidr))
        return (True, "")
    except (ValueError, TypeError) as e:
        return (False, message(lang, "invalid_address", reason=str(e)))


def cidr_overlaps(cidr1: str, cidr2: str) -> bool:
    """True if two CIDRs overlap (including containment)."""
    try:
        return IPv4Network(cidr1.strip(), strict=False).overlaps(IPv4Network(cidr2.strip(), strict=False))
    except Exception:  # noqa: BLE001
        return False


def _valid(existing: Iterable) -> List:
    """Existing networks whose CIDR is valid (strings or host.ExistingNetwork)."""
    return [e for e in existing if is_valid_cidr(e if isinstance(e, str) else e.cidr)]


def _describe(network) -> str:
    """"<cidr>" or "<cidr> (<where it was found>)"."""
    return f"{network.cidr} ({network.label})" if network.label else network.cidr


def check_ports(num_pj: int, ovpn_start: int, wg_start: int, lang: str = "en") -> Result:
    """Start ports in 1024-65535, num_pj ports fit (R-14), ranges do not overlap (R-13)."""
    for proto, start in (("OpenVPN", ovpn_start), ("WireGuard", wg_start)):
        if not (1024 <= start <= 65535):
            return (False, message(lang, "port_range", proto=proto))
    for proto, start in (("OpenVPN", ovpn_start), ("WireGuard", wg_start)):
        if start + num_pj - 1 > 65535:
            return (False, message(lang, "ports_exceed", proto=proto, num_pj=num_pj, start=start))
    if set(range(ovpn_start, ovpn_start + num_pj)) & set(range(wg_start, wg_start + num_pj)):
        return (False, message(lang, "port_conflict", ov_start=ovpn_start, ov_end=ovpn_start + num_pj - 1,
                               wg_start=wg_start, wg_end=wg_start + num_pj - 1))
    return (True, "")


def check_nb_ports(tcp_port: int, udp_port: int, lang: str = "en") -> Result:
    """NetBird ports in 1024-65535 (R-15). TCP and UDP may have the same
    number (R-16: one port forward on the router for both)."""
    for proto, port in (("TCP", tcp_port), ("UDP", udp_port)):
        if not (1024 <= port <= 65535):
            return (False, message(lang, "port_range", proto=proto))
    return (True, "")


def _port(config: Dict[str, str], key: str) -> int:
    """A port of the configuration (0, out of the range, if not a number)."""
    try:
        return int(config.get(key, ""))
    except ValueError:
        return 0


def check_cidr_conflicts(field_key: str, value: str, config: Dict[str, str],
                         existing: Iterable[str], lang: str = "en") -> Result:
    """A parent CIDR overlaps neither an existing network (R-02) nor another parent (R-01)."""
    hit = overlapping(value, _valid(existing))
    if hit:
        return (False, message(lang, "overlaps_existing", key=field_key, network=_describe(hit)))
    for other_key in PARENT_KEYS:
        if other_key == field_key:
            continue
        other_cidr = (config.get(other_key, "") or "").strip()
        if other_cidr and is_valid_cidr(other_cidr) and cidr_overlaps(value, other_cidr):
            return (False, message(lang, "overlaps_other", key=field_key, other=other_key, cidr=other_cidr))
    return (True, "")


def _check_parent_cidr(field_key: str, value: str, example: str, config: Dict[str, str],
                       existing: Iterable[str], max_prefix: int = 0, lang: str = "en") -> Result:
    if not is_valid_cidr(value):
        return (False, message(lang, "invalid_cidr", key=field_key, example=example))
    if not is_network_aligned(value):
        return (False, network_alignment_error(field_key, value, lang))
    if not is_private_cidr(value):
        return (False, message(lang, "not_private_range", key=field_key))
    if max_prefix:
        try:
            if int(value.split("/")[1]) > max_prefix:
                return (False, message(lang, "min_30", key=field_key))
        except (ValueError, IndexError):
            pass
    return check_cidr_conflicts(field_key, value, config, existing, lang)


def _check_host(field_key: str, value: str, example: str, subnet_key: str,
                config: Dict[str, str], not_same_as: Sequence[str], lang: str = "en") -> Result:
    if not is_valid_ipv4(value):
        return (False, message(lang, "invalid_ipv4", key=field_key, example=example))
    if not is_private_ip(value):
        return (False, message(lang, "not_private_ip", key=field_key))
    if config and config.get(subnet_key):
        ok, msg = host_address_in_subnet(value, config[subnet_key], lang)
        if not ok:
            return (False, f"{field_key}: {msg}")
    for other in not_same_as:
        if config and config.get(other) and value == config[other]:
            return (False, message(lang, "same_as", key=field_key, other=other, ip=config[other]))
    return (True, "")


def check_field(field_key: str, value: str, config: Dict[str, str], existing: Iterable[str],
                lang: str = "en") -> Result:
    """Check one item edited in CUSTOM mode against the current config.

    Only the edited item is checked (items depending on it are not checked
    again here; check_before_save does that).
    """
    value = value.strip()
    if not value:
        if field_key in OPTIONAL_KEYS:
            return (True, "")
        return (False, message(lang, "value_required", key=field_key))
    if field_key == "PJALL_CIDR":
        return _check_parent_cidr(field_key, value, "172.16.0.0/24", config, existing, lang=lang)
    if field_key == "VPNDMZ_CIDR":
        return _check_parent_cidr(field_key, value, "192.168.80.0/24", config, existing, max_prefix=30,
                                  lang=lang)
    if field_key == "VPN_POOL":
        return _check_parent_cidr(field_key, value, "192.168.81.0/24", config, existing, lang=lang)
    if field_key in ("DNS_IP1", "DNS_IP2"):
        # DNS can be public or private
        if not is_valid_ipv4(value):
            return (False, message(lang, "invalid_ipv4", key=field_key, example="192.168.77.254"))
        return (True, "")
    if field_key == "VPN_DNS_IP":
        if not is_valid_ipv4(value):
            return (False, message(lang, "invalid_ipv4", key=field_key, example="1.1.1.1"))
        if not is_public_ip(value):
            return (False, f"{field_key}: {message(lang, 'vpn_dns_not_public')}")
        return (True, "")
    if field_key == "PT_IG_IP":
        return _check_host(field_key, value, "192.168.77.9", "ML_CIDR", config, ("ML_GW", "PVE_IP"), lang)
    return (True, "")


def check_derived(config: Dict[str, str], lang: str = "en") -> Result:
    """Self-check of the values calculated from VPNDMZ_CIDR (R-06 .. R-08):
    PT_EG_IP and VPNDMZ_GW are different host addresses of the VPN DMZ."""
    ok, msg = _check_host("PT_EG_IP", config.get("PT_EG_IP", ""), "192.168.80.1", "VPNDMZ_CIDR",
                          config, ("VPNDMZ_GW",), lang)
    if not ok:
        return (ok, msg)
    return _check_host("VPNDMZ_GW", config.get("VPNDMZ_GW", ""), "192.168.80.254", "VPNDMZ_CIDR",
                       config, ("PT_EG_IP",), lang)


def size_problem(config: Dict[str, str], num_pj: int) -> Optional[Tuple[str, int, int]]:
    """(key, prefix, largest allowed prefix) of the first parent too small for
    num_pj projects (R-04 PJALL_CIDR, R-05 VPN_POOL), or None."""
    for key, max_prefix in (("PJALL_CIDR", derive.max_pjall_prefix(num_pj)),
                            ("VPN_POOL", derive.max_vpn_pool_prefix(num_pj))):
        value = (config.get(key, "") or "").strip()
        if value and is_valid_cidr(value):
            prefix = IPv4Network(value, strict=False).prefixlen
            if prefix > max_prefix:
                return (key, prefix, max_prefix)
    return None


def check_sizes(config: Dict[str, str], num_pj: int, lang: str = "en") -> Result:
    """PJALL_CIDR and VPN_POOL can be split for num_pj projects (R-04, R-05)."""
    problem = size_problem(config, num_pj)
    if problem:
        key, prefix, max_prefix = problem
        return (False, message(lang, f"{key}_too_small", prefix=prefix, num_pj=num_pj, max_prefix=max_prefix))
    return (True, "")


def check_change(field_key: str, value: str, config: Dict[str, str], existing: Iterable[str],
                 num_pj: int, ovpn_start: int, wg_start: int, lang: str = "en") -> Result:
    """Check an item edited in CUSTOM mode and the items depending on it (Q-10):
    the item itself (check_field), then with the derived values recalculated,
    the sizes (R-04, R-05) and the overlaps of the derived networks (R-03)."""
    existing = list(existing)
    ok, msg = check_field(field_key, value, config, existing, lang)
    if not ok:
        return (ok, msg)
    trial = dict(config)
    trial[field_key] = value.strip()
    derive.apply_derived(trial, num_pj, ovpn_start, wg_start)
    ok, msg = check_sizes(trial, num_pj, lang)
    if not ok:
        return (ok, msg)
    if field_key in PARENT_KEYS:
        return check_network_conflicts(trial, existing, lang)
    return (True, "")


def check_network_conflicts(config: Dict[str, str], existing: Iterable[str], lang: str = "en") -> Result:
    """Parent CIDRs do not overlap each other (R-01); parents and derived CIDRs
    (PJxx_CIDR, OVPN_POOLn, WG_POOLn) do not overlap existing networks (R-02, R-03)."""
    existing = list(existing)
    parent_values: List[Tuple[str, str]] = []
    for key in PARENT_KEYS:
        value = (config.get(key, "") or "").strip()
        if value and is_valid_cidr(value):
            parent_values.append((key, value))
    for i, (k1, c1) in enumerate(parent_values):
        for k2, c2 in parent_values[i + 1:]:
            if cidr_overlaps(c1, c2):
                return (False, message(lang, "save_overlaps", key=k1, other=k2, cidr=c2))

    candidates: List[Tuple[str, str]] = []
    for key, value in config.items():
        if key in PARENT_KEYS or re.match(r"^(OVPN_POOL\d+|WG_POOL\d+|PJ\d{2}_CIDR)$", key):
            cidr = (value or "").strip()
            if cidr and is_valid_cidr(cidr):
                candidates.append((key, cidr))
    for key, cidr in candidates:
        hit = overlapping(cidr, _valid(existing))
        if hit:
            return (False, message(lang, "save_overlaps_existing", key=key, cidr=cidr, network=_describe(hit)))
    return (True, "")


def check_before_save(config: Dict[str, str], existing: Iterable[str], num_pj: int,
                      ovpn_start: int, wg_start: int, custom: bool,
                      custom_keys: Sequence[str] = (), lang: str = "en") -> Result:
    """All checks of the SAVE button, in the order of the screen: ports (of the
    VPN type), network conflicts, then (CUSTOM) every editable item is required
    and checked again."""
    existing = list(existing)
    if config.get("VPN_TYPE") == "netbird":
        ok, msg = check_nb_ports(_port(config, "NB_TCP_PORT"), _port(config, "NB_UDP_PORT"), lang)
    else:
        ok, msg = check_ports(num_pj, ovpn_start, wg_start, lang)
    if not ok:
        return (ok, msg)
    ok, msg = check_sizes(config, num_pj, lang)
    if not ok:
        return (ok, msg)
    ok, msg = check_network_conflicts(config, existing, lang)
    if not ok:
        return (ok, msg)
    ok, msg = check_derived(config, lang)
    if not ok:
        return (ok, msg)
    if custom:
        for key in custom_keys:
            value = config.get(key, "").strip()
            if not value:
                if key in OPTIONAL_KEYS:
                    continue
                return (False, message(lang, "save_required", key=key))
            ok, msg = check_field(key, value, config, existing, lang)
            if not ok:
                return (ok, msg)
    return (True, "")
