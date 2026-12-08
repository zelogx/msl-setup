################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: lib/netconfig/propose.py
# Purpose: Default values proposed to the user (spec 1.6 and 8.3): MainLAN
#          from vmbr0, VPN DMZ / VPN pool / project networks that do not
#          overlap existing networks or each other, Pritunl Ingress IP, DNS
#
# Main functions:
#   - base_proposal(): The proposals that do not depend on NUM_PJ / ports
#   - compute_config(): The base proposals plus the parent CIDRs for NUM_PJ
#     and every derived value
#   - default_network_cidrs(): The preferred parent CIDRs for NUM_PJ
#   - find_free_network(): The first free network of a size (also used for
#     the examples shown when a CUSTOM value is too small)
#
# Notes:
#   - K-06 (2026-10-03 / 2026-10-25): the parent CIDRs are proposed one after
#     the other; each one overlaps neither an existing network nor ML_CIDR nor
#     a parent proposed before it. Their sizes depend on NUM_PJ (2026-10-25:
#     /24 per project, a /27 pool per project; derive.auto_prefixes). The
#     preferred value (default_network_cidrs) is taken if free, otherwise the search goes through SEARCH_RANGES (the
#     range of the preferred value first). The search always ends; if nothing
#     is free, NoFreeNetwork is raised (00 shows an error and exits).
#   - K-13: the Ingress IP is the first host address of ML_CIDR that is not
#     PVE_IP / ML_GW / an address in use (interfaces, ARP, VM / CT settings)
#     and does not answer ping.
################################################################################

from ipaddress import IPv4Interface, IPv4Network
from typing import Callable, Dict, Iterable, List, Optional, Sequence, Tuple

from . import derive, items

Log = Callable[[str, str], None]

DEFAULT_DNS2 = "1.1.1.1"

# Private address ranges searched for free parent networks, in this order
# (after the range of the preferred value)
SEARCH_RANGES = ("192.168.0.0/16", "172.16.0.0/12", "10.0.0.0/8")


class NoFreeNetwork(Exception):
    """No free network of the size for the item (key, prefix)."""

    def __init__(self, key: str, prefix: int) -> None:
        super().__init__(f"No free /{prefix} network for {key} in {', '.join(SEARCH_RANGES)}")
        self.key = key
        self.prefix = prefix


class NoFreeAddress(Exception):
    """No free host address in MainLAN for the Ingress IP."""

    def __init__(self, key: str, cidr: str) -> None:
        super().__init__(f"No free address for {key} in {cidr}")
        self.key = key
        self.cidr = cidr


def _no_log(level: str, msg: str) -> None:
    pass


def _ranges(networks: Iterable) -> List[Tuple[int, int]]:
    """(first, last) address numbers of CIDR strings / ExistingNetwork objects."""
    result = []
    for item in networks:
        cidr = item if isinstance(item, str) else item.cidr
        try:
            net = IPv4Network(cidr.strip(), strict=False)
        except ValueError:
            continue
        result.append((int(net.network_address), int(net.broadcast_address)))
    return result


def find_free_network(prefix: int, avoid: Iterable, preferred: str = "",
                      ranges: Sequence[str] = SEARCH_RANGES) -> Optional[str]:
    """The preferred network if it is free, else the first /prefix network of
    the ranges (in order, from the lowest address) that overlaps nothing in
    avoid (CIDR strings or host.ExistingNetwork). None if there is none."""
    taken = _ranges(avoid)

    def overlap_end(first: int, last: int) -> Optional[int]:
        ends = [t_last for t_first, t_last in taken if t_first <= last and first <= t_last]
        return max(ends) if ends else None

    if preferred:
        net = IPv4Network(preferred, strict=False)
        if overlap_end(int(net.network_address), int(net.broadcast_address)) is None:
            return str(net)
    size = 1 << (32 - prefix)
    for search in ranges:
        area = IPv4Network(search)
        if area.prefixlen > prefix:
            continue
        start, end = int(area.network_address), int(area.broadcast_address)
        while start + size - 1 <= end:
            hit = overlap_end(start, start + size - 1)
            if hit is None:
                return str(IPv4Network((start, prefix)))
            # Jump past the overlapping network, to the next aligned start
            start = ((hit + 1 + size - 1) // size) * size
    return None


def search_order(preferred: str) -> Tuple[str, ...]:
    """SEARCH_RANGES with the range of the preferred value first."""
    try:
        net = IPv4Network(preferred, strict=False)
    except ValueError:
        return SEARCH_RANGES
    first = [r for r in SEARCH_RANGES if net.subnet_of(IPv4Network(r))]
    return tuple(first + [r for r in SEARCH_RANGES if r not in first])


def default_network_cidrs(num_pj: int) -> Dict[str, str]:
    """Preferred parent CIDRs for num_pj projects: the addresses of
    items.DEFAULT_NETWORK_ADDRESSES with the sizes of derive.auto_prefixes
    (8 projects: 192.168.80.0/24, 192.168.84.0/23, 172.16.16.0/21)."""
    prefixes = derive.auto_prefixes(num_pj)
    return {key: f"{addr}/{prefixes[key]}" for key, addr in items.DEFAULT_NETWORK_ADDRESSES.items()}


def parent_cidrs(ml_cidr: str, existing: Sequence, num_pj: int, log: Log = _no_log) -> Dict[str, str]:
    """VPNDMZ_CIDR, VPN_POOL and PJALL_CIDR for num_pj projects, proposed one
    after the other (sizes: derive.auto_prefixes).

    Raises NoFreeNetwork if no free network of the size is found.
    """
    result: Dict[str, str] = {}
    for key, preferred in default_network_cidrs(num_pj).items():
        prefix = IPv4Network(preferred, strict=False).prefixlen
        avoid = list(existing) + [ml_cidr] + list(result.values())
        chosen = find_free_network(prefix, avoid, preferred, search_order(preferred))
        if chosen is None:
            log("ERROR", f"  {key}: no free /{prefix} network")
            raise NoFreeNetwork(key, prefix)
        log("INFO", f"  {key}: {chosen}" + ("" if chosen == preferred else f" (default {preferred} is not free)"))
        result[key] = chosen
    return result


def ingress_ip(host, ml_cidr: str, pve_ip: str, gateway: str, log: Log = _no_log) -> str:
    """The first host address of ML_CIDR that is free (see Notes). Raises NoFreeAddress."""
    avoid = {pve_ip, gateway} | set(host.local_ipv4_addresses()) | set(host.used_ipv4_addresses())
    for addr in IPv4Network(ml_cidr, strict=False).hosts():
        candidate = str(addr)
        if candidate in avoid:
            continue
        if host.is_reachable(candidate):
            log("INFO", f"  PT_IG_IP: {candidate} answers ping; skipped")
            continue
        return candidate
    raise NoFreeAddress("PT_IG_IP", ml_cidr)


def base_proposal(host, log: Log = _no_log) -> Dict[str, str]:
    """Proposals that do not depend on NUM_PJ or the ports (the parent CIDRs
    are proposed by compute_config).

    Raises RuntimeError if vmbr0 has no IPv4 address or there is no default
    route, NoFreeAddress if no Ingress IP is free.
    """
    vmbr0 = host.vmbr0_ipv4()
    if not vmbr0:
        raise RuntimeError("Failed to detect vmbr0 address")
    gateway = host.default_gateway()
    if not gateway:
        raise RuntimeError("Failed to detect default gateway")
    iface = IPv4Interface(vmbr0[0])
    config: Dict[str, str] = {}

    # MainLAN and PVE IP
    config["ML_CIDR"] = str(iface.network)
    config["ML_GW"] = gateway
    config["PVE_IP"] = str(iface.ip)

    config["PT_IG_IP"] = ingress_ip(host, config["ML_CIDR"], config["PVE_IP"], gateway, log)
    log("INFO", f"  PT_IG_IP: {config['PT_IG_IP']}")

    config["DNS_IP1"] = gateway
    config["DNS_IP2"] = DEFAULT_DNS2
    config["VPN_DNS_IP"] = items.DEFAULT_VPN_DNS_IP
    return config


def compute_config(base: Dict[str, str], existing: Sequence, num_pj: int, ovpn_start: int,
                   wg_start: int, log: Log = _no_log) -> Dict[str, str]:
    """Base proposals + the parent CIDRs for num_pj projects, with all the
    derived values (NUM_PJ, ports, PJxx, pools, VPN DMZ addresses, last octets).
    Raises NoFreeNetwork if a parent CIDR has no free network of its size."""
    config = dict(base)
    log("INFO", f"Proposing parent networks for {num_pj} projects")
    config.update(parent_cidrs(config["ML_CIDR"], existing, num_pj, log))
    derive.apply_derived(config, num_pj, ovpn_start, wg_start)
    return config
