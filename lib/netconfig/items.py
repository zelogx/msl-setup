################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: lib/netconfig/items.py
# Purpose: Items of the network configuration and their defaults
#
# Notes:
#   - Labels are keys of MESSAGES in 00_configNetwork.sh
################################################################################

# Format version of the .env. Every script refuses a .env (or an install whose
# sdn_backup/.env) has another value: the former format, without ENV_VERSION,
# counts as 1 (no backward compatibility). Raise it when the format changes;
# lib/common.sh MSL_ENV_VERSION must have the same value.
ENV_VERSION = "2"

# VPN server types (VPN_TYPE of the .env). The first is the default.
VPN_TYPE_CHOICES = ("pritunl", "netbird")

# NetBird: one TCP port (Nginx: management, signal, relay, dashboard) and one
# UDP port (WireGuard of the routing peer, for P2P). The same number may be
# used for both (checked on pve13 in step 0-6 of the NetBird work); the
# default is the same number, so the router needs one port number (TCP + UDP).
DEFAULT_NB_TCP_PORT = 20051
DEFAULT_NB_UDP_PORT = 20051

DEFAULT_NUM_PJ = 8
DEFAULT_OVPN_START = 11856
DEFAULT_WG_START = 15952

# DNS server pushed to the VPN clients (VPN_DNS_IP); only public addresses
DEFAULT_VPN_DNS_IP = "1.1.1.1"

# Project counts that can be chosen
NUM_PJ_CHOICES = (2, 4, 8, 16)

# Network addresses of the preferred parent CIDRs. The size depends on the
# project count (derive.auto_prefixes): e.g. 8 projects -> 192.168.80.0/24,
# 192.168.84.0/23, 172.16.16.0/21. Used when they do not overlap existing
# networks; otherwise free networks of the same size are searched
# (propose.parent_cidrs). Each address is aligned for every size it takes
# (VPN_POOL up to /22, PJALL_CIDR up to /20) and they do not overlap.
# Keep all editable network default addresses in this single block.
DEFAULT_NETWORK_ADDRESSES = {
    "VPNDMZ_CIDR": "192.168.80.0",
    "VPN_POOL": "192.168.84.0",
    "PJALL_CIDR": "172.16.16.0",
}

# Default configuration values for Demo environment
# DEFAULT_NETWORK_ADDRESSES = {
#     "VPNDMZ_CIDR": "192.168.180.0",
#     "VPN_POOL": "192.168.184.0",
#     "PJALL_CIDR": "172.31.16.0",
# }

# Items editable in CUSTOM mode: (key, label message key, section message key).
# The order is the focus order of the current screen. VPNDMZ_GW and PT_EG_IP
# are calculated from VPNDMZ_CIDR (derive.vpndmz_addresses), not edited.
CUSTOM_FIELDS = (
    ("PJALL_CIDR", "custom_pjall_label", "section_pj_networks"),
    ("DNS_IP1", "custom_dns1_label", "section_dns"),
    ("DNS_IP2", "custom_dns2_label", "section_dns"),
    ("VPNDMZ_CIDR", "custom_vpndmz_label", "section_vpndmz"),
    ("PT_IG_IP", "custom_ing_label", "section_pritunl"),
    ("VPN_DNS_IP", "custom_vpn_dns_label", "section_vpn_dns"),
    ("VPN_POOL", "custom_vpnpool_label", "section_vpn_pool"),
)

# Label message keys of the items shown with a label on the screen
FIELD_LABELS = dict(
    [(key, label) for key, label, _ in CUSTOM_FIELDS]
    + [("VPNDMZ_GW", "custom_vpndmz_gw_label"), ("PT_EG_IP", "custom_egr_label")]
)
