################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: lib/netconfig/derive.py
# Purpose: Values derived from the edited items (port ranges, last octets,
#          VPN DMZ gateway / Pritunl egress IP, project networks, VPN pools)
#
# Main functions:
#   - apply_derived(): Update all derived values of a configuration
#   - project_cidrs(): PJxx_CIDR / PJxx_GW from PJALL_CIDR
#   - max_pjall_prefix() / max_vpn_pool_prefix(): Smallest sizes for NUM_PJ
#   - auto_prefixes(): Sizes of the parent CIDRs proposed by AUTO
#   - vpn_pools(): OVPN_POOL / WG_POOL and their per-project pools
#
# Notes:
#   - Moved from TUIApp of 00_configNetwork.sh (work C1 of the refactor).
#     Work C2 changed on purpose: PT_EG_IP / VPNDMZ_GW (K-12), the smallest
#     project network and pool (R-04, R-05), the removal of old PJxx (K-11)
################################################################################

import re
from ipaddress import IPv4Network
from typing import Dict, Tuple

from .items import DEFAULT_NB_TCP_PORT, DEFAULT_NB_UDP_PORT, VPN_TYPE_CHOICES


# Smallest network of one project: the DHCP range of 0102 (first host to the
# third last) needs /29 (2026-10-25). Smallest pool of one project for
# OpenVPN and for WireGuard: /29 (OpenVPN refuses "--server" with --dev tun
# on a smaller subnet; the Pritunl server stops. Found by 02, 2026-10-25).
MIN_PJ_PREFIX = 29
MIN_POOL_PREFIX = 29

# Sizes proposed by AUTO (2026-10-25): /24 for each project (gateway .254),
# /27 for each pool (29 clients besides the server), /24 for the VPN DMZ
AUTO_PJ_PREFIX = 24
AUTO_POOL_PREFIX = 27
AUTO_VPNDMZ_PREFIX = 24


def split_bits(num_pj: int) -> int:
    """Prefix bits to split a network into num_pj parts (2 -> 1, ..., 16 -> 4)."""
    return (max(num_pj, 1) - 1).bit_length()


def max_pjall_prefix(num_pj: int) -> int:
    """Largest prefix of PJALL_CIDR for num_pj projects of MIN_PJ_PREFIX (R-04)."""
    return MIN_PJ_PREFIX - split_bits(num_pj)


def max_vpn_pool_prefix(num_pj: int) -> int:
    """Largest prefix of VPN_POOL: halves for OpenVPN / WireGuard, each split
    into num_pj pools of MIN_POOL_PREFIX (R-05)."""
    return MIN_POOL_PREFIX - 1 - split_bits(num_pj)


def auto_prefixes(num_pj: int) -> Dict[str, int]:
    """Prefixes of the parent CIDRs proposed by AUTO for num_pj projects.

    Example: 16 projects -> VPNDMZ_CIDR /24, VPN_POOL /22 (halves /23, pools
    /27), PJALL_CIDR /20 (projects /24).
    """
    bits = split_bits(num_pj)
    return {"VPNDMZ_CIDR": AUTO_VPNDMZ_PREFIX,
            "VPN_POOL": AUTO_POOL_PREFIX - 1 - bits,
            "PJALL_CIDR": AUTO_PJ_PREFIX - bits}


def last_octet(ip_or_cidr: str) -> str:
    """Last octet with a leading dot ("192.168.1.5" -> ".5")."""
    try:
        ip_part = ip_or_cidr.split("/")[0]
        return "." + ip_part.split(".")[-1]
    except (IndexError, ValueError):
        return ""


def vpndmz_addresses(vpndmz_cidr: str) -> Tuple[str, str]:
    """(PT_EG_IP, VPNDMZ_GW) of the VPN DMZ: the first and the last host address.

    Example: 192.168.80.0/24 -> ("192.168.80.1", "192.168.80.254"); the
    smallest /30 -> .1 and .2. The gateway follows the rule of PJxx_GW.
    """
    net = IPv4Network(vpndmz_cidr, strict=False)
    return (str(net.network_address + 1), str(net.broadcast_address - 1))


def project_cidrs(pjall_cidr: str, num_pj: int) -> Dict[str, str]:
    """PJ01_CIDR .. PJxx_CIDR (and _GW, _GW_LO) by splitting PJALL_CIDR.

    Example: 172.16.16.0/20 and 8 projects -> /23 each: PJ01_CIDR =
    172.16.16.0/23, PJ02_CIDR = 172.16.18.0/23, ... The gateway is the last
    host address of each subnet. Nothing is returned if the subnets would be
    smaller than MIN_PJ_PREFIX (R-04, K-02).
    """
    result: Dict[str, str] = {}
    try:
        pjall_net = IPv4Network(pjall_cidr, strict=False)
        pj_prefix = pjall_net.prefixlen + split_bits(num_pj)
        if pj_prefix > MIN_PJ_PREFIX:
            return result
        subnets = list(pjall_net.subnets(new_prefix=pj_prefix))
        for i in range(min(num_pj, len(subnets))):
            pj = f"PJ{i + 1:02d}"
            result[f"{pj}_CIDR"] = str(subnets[i])
            gw_ip = str(subnets[i].broadcast_address - 1)
            result[f"{pj}_GW"] = gw_ip
            result[f"{pj}_GW_LO"] = last_octet(gw_ip)
    except (ValueError, IndexError, AttributeError):
        pass
    return result


def vpn_pools(vpn_pool: str, num_pj: int) -> Dict[str, str]:
    """OVPN_POOL / WG_POOL (halves of VPN_POOL) and OVPN_POOLn / WG_POOLn.

    Example: 192.168.81.0/24 and 8 projects -> OVPN_POOL = .0/25, WG_POOL =
    .128/25, OVPN_POOL1..8 = .0/28, .16/28, ..., WG_POOL1..8 = .128/28, ...
    If the halves cannot be split for num_pj (pools smaller than
    MIN_POOL_PREFIX), no per-project pools are returned (R-05, K-04).
    """
    result: Dict[str, str] = {}
    try:
        vpn_net = IPv4Network(vpn_pool, strict=False)
        halves = list(vpn_net.subnets(new_prefix=vpn_net.prefixlen + 1))
        if len(halves) >= 2:
            ovpn_pool, wg_pool = halves[0], halves[1]
            result["OVPN_POOL"] = str(ovpn_pool)
            result["WG_POOL"] = str(wg_pool)
            pj_prefix = ovpn_pool.prefixlen + split_bits(num_pj)
            if pj_prefix > MIN_POOL_PREFIX:
                return result
            ovpn_subnets = list(ovpn_pool.subnets(new_prefix=pj_prefix))[:num_pj]
            wg_subnets = list(wg_pool.subnets(new_prefix=pj_prefix))[:num_pj]
            for i in range(num_pj):
                if i < len(ovpn_subnets):
                    result[f"OVPN_POOL{i + 1}"] = str(ovpn_subnets[i])
                if i < len(wg_subnets):
                    result[f"WG_POOL{i + 1}"] = str(wg_subnets[i])
    except (ValueError, IndexError, AttributeError):
        pass
    return result


def apply_derived(config: Dict[str, str], num_pj: int, ovpn_start: int, wg_start: int) -> None:
    """Update the derived values of config in place.

    - VPN_TYPE (the first type if missing). The keys of the other type are
      removed: Pritunl has the port ranges (PF_ST_* / PF_ED_*) and the
      OpenVPN / WireGuard pools; NetBird has NB_TCP_PORT / NB_UDP_PORT (set by
      the caller; the defaults if missing) and uses VPN_POOL as one pool
    - NUM_PJ
    - last octets (*_LO)
    - PT_EG_IP / VPNDMZ_GW from VPNDMZ_CIDR (first / last host address)
    - PJxx_CIDR / PJxx_GW from PJALL_CIDR (keys of a previous NUM_PJ removed)
    - VPN pools from VPN_POOL (per-project pool keys of a previous NUM_PJ are
      removed first)
    """
    vpn_type = config.get("VPN_TYPE") or VPN_TYPE_CHOICES[0]
    config["VPN_TYPE"] = vpn_type
    config["NUM_PJ"] = str(num_pj)
    if vpn_type == "netbird":
        for key in [k for k in config
                    if re.match(r"^(PF_(ST|ED)_(OV|WG)|OVPN_POOL\d*|WG_POOL\d*)$", k)]:
            config.pop(key, None)
        config.setdefault("NB_TCP_PORT", str(DEFAULT_NB_TCP_PORT))
        config.setdefault("NB_UDP_PORT", str(DEFAULT_NB_UDP_PORT))
    else:
        config.pop("NB_TCP_PORT", None)
        config.pop("NB_UDP_PORT", None)
        config["PF_ST_OV"] = str(ovpn_start)
        config["PF_ED_OV"] = str(ovpn_start + num_pj - 1)
        config["PF_ST_WG"] = str(wg_start)
        config["PF_ED_WG"] = str(wg_start + num_pj - 1)

    if "ML_CIDR" in config:
        config["ML_GW_LO"] = last_octet(config.get("ML_GW", ""))
    if "PVE_IP" in config:
        config["PVE_IP_LO"] = last_octet(config["PVE_IP"])
    if "PT_IG_IP" in config:
        config["PT_IG_IP_LO"] = last_octet(config["PT_IG_IP"])

    if config.get("VPNDMZ_CIDR"):
        try:
            config["PT_EG_IP"], config["VPNDMZ_GW"] = vpndmz_addresses(config["VPNDMZ_CIDR"])
            config["PT_EG_IP_LO"] = last_octet(config["PT_EG_IP"])
            config["VPNDMZ_GW_LO"] = last_octet(config["VPNDMZ_GW"])
        except (ValueError, IndexError, AttributeError):
            pass

    # Project networks of a previous NUM_PJ / PJALL_CIDR are removed first (K-11, K-27)
    for key in [k for k in config if re.match(r"^PJ\d{2}_(CIDR|GW|GW_LO)$", k)]:
        config.pop(key, None)
    if config.get("PJALL_CIDR"):
        config.update(project_cidrs(config["PJALL_CIDR"], num_pj))

    if config.get("VPN_POOL") and vpn_type != "netbird":
        for key in [k for k in config if re.match(r"^(OVPN_POOL\d+|WG_POOL\d+)$", k)]:
            config.pop(key, None)
        config.update(vpn_pools(config["VPN_POOL"], num_pj))
