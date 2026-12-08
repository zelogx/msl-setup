#!/bin/bash
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2026 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: 0211_createNetBirdCT.sh
# Purpose: Create the NetBird CT (the VPN server of VPN_TYPE=netbird) and check
#          its network: the routes to the tenants, the reachability and the
#          router port forwards (probe server). --destroy removes it.
#
# Main functions/commands used:
#   - destroy_netbird_ct: pct stop / pct destroy --purge (stops first if the
#     CT is on another node: vpn_server_require_local, REVIEW_NOTES F-37),
#     then removes the ARP entries of the CT's MACs (F-40)
#   - select_ct_storage: Storage for the template (vztmpl) / the CT (rootdir)
#   - ensure_ct_template: pveam (latest ubuntu-26.04-standard, kept as a cache)
#   - pct create / pct exec / pct push
#   - enable/disable_icmp_rule_by_comment (lib/common.sh): ICMP validation rules
#   - lib/msl_probe.py (in the CT): TCP / UDP port forward check
#
# Dependencies:
#   - lib/common.sh, lib/messages_*.sh, lib/vm_utils.sh (find_available_vmid)
#   - .env with VPN_TYPE=netbird (not read by --destroy)
#   - 01_networkSetup.sh done (vpndmzvn exists)
#
# Usage:
#   ./0211_createNetBirdCT.sh [en|jp] [--destroy]
#   Environment (set by 02_vpnSetup.sh / for runs without a terminal):
#     MSL_NB_IPV4_INBOUND=yes|no   no (DS-Lite): IPv6 is required, the port
#                                  forward check over IPv4 is skipped
#     MSL_CT_STORAGE / MSL_TEMPLATE_STORAGE   storages when several exist
#
# Notes:
#   - The CT is a black-box VPN gateway at the place of the Pritunl VM: eth0 =
#     PT_IG_IP on vmbr0 (default route ML_GW, IPv6 by SLAAC), eth1 = PT_EG_IP
#     on vpndmzvn with the route PJALL_CIDR via VPNDMZ_GW (NetBird plan 0.1).
#   - Unprivileged, features nesting=1,keyctl=1 and the tun device (Docker and
#     NetBird; checked in step 0-1 of the NetBird work). No password, no ssh
#     key: everything is done with pct exec / pct push.
#   - The CT is recorded (lib/common.sh vpn_record_write) right after its
#     creation, so that a later run or 99 removes it even if this script stops.
#   - --destroy decides by the record only (no .env), as 0201 --destroy.
#   - pct exec runs with LANG=C.UTF-8 (the CT has no en_US.UTF-8 locale).
#   - In the development LAN the probe server is on the same LAN, so the port
#     forward check passes without the router (see docs/specs/netbird_progress.md).
################################################################################

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

MSL_LANG="en"
DESTROY_ONLY=false
for arg in "$@"; do
    case "$arg" in
        en|jp) MSL_LANG="$arg" ;;
        --destroy) DESTROY_ONLY=true ;;
        *)
            echo "Usage: $0 [en|jp] [--destroy]"
            exit 1
            ;;
    esac
done
export MSL_LANG

source lib/common.sh
source "lib/messages_${MSL_LANG}.sh"
source lib/vm_utils.sh

readonly CT_HOSTNAME="netbird-msl"
readonly CT_ID_START=100
readonly CT_CORES=2
readonly CT_MEMORY_MB=1024
readonly CT_SWAP_MB=512
readonly CT_DISK_GB=8
readonly CT_TEMPLATE_PREFIX="ubuntu-26.04-standard_"
readonly CT_INSTALL_DIR="/root/msl-install"
readonly PROBE_CLIENT="${SCRIPT_DIR}/lib/msl_probe.py"

setup_logging "0211_createNetBirdCT"

################################################################################
# Function: ct_exec
# Description: Run a command in the CT (LANG=C.UTF-8)
################################################################################
ct_exec() {
    local ctid="$1"
    shift
    pct exec "$ctid" -- env LANG=C.UTF-8 LC_ALL=C.UTF-8 "$@"
}

################################################################################
# Function: destroy_netbird_ct
# Description: Stop and destroy a CT with its volumes (nothing if it is gone)
#
# Main commands/functions used:
#   - pct status / pct stop / pct destroy --purge
################################################################################
destroy_netbird_ct() {
    local ctid="$1"
    local -a macs
    # pct sees this node only: a CT on another node is not "gone" (F-37)
    vpn_server_require_local "$ctid" netbird
    if ! pct status "$ctid" >/dev/null 2>&1; then
        log_info "NetBird CT ${ctid} does not exist"
        return 0
    fi
    msg_printf NB_CT_PREV_FOUND "$ctid"
    # Read before the CT (and its configuration) is gone (F-40)
    mapfile -t macs < <(vpn_server_macs "$ctid" netbird)
    if pct status "$ctid" | grep -q running; then
        pct stop "$ctid" >>"$LOG_FILE" 2>&1 || die "Failed to stop CT ${ctid} (see ${LOG_FILE})"
    fi
    # The output (e.g. the progress of an RBD image removal) goes to the log
    pct destroy "$ctid" --purge >>"$LOG_FILE" 2>&1 || die "Failed to destroy CT ${ctid} (see ${LOG_FILE})"
    log_info "Destroyed NetBird CT ${ctid}"
    # Stale ARP entries of the CT (e.g. its NetBird IP in VPN_POOL) would make
    # 00 refuse the same values on the next install (F-40)
    neigh_remove_by_macs "${macs[@]}"
    echo "$MSG_NB_CT_REMOVED"
}

################################################################################
# Function: select_ct_storage
# Description: Print the storage for a content type (vztmpl / rootdir): the
#              environment variable if set, the only one, or the user's choice
#
# Main commands/functions used:
#   - pvesh get /storage: Enabled storages and their content
################################################################################
select_ct_storage() {
    local content="$1" env_name="$2" label="$3"
    local -a choices
    local sel i
    if [[ -n "${!env_name:-}" ]]; then
        log_info "Storage for ${content} from ${env_name}: ${!env_name}"
        printf '%s\n' "${!env_name}"
        return 0
    fi
    mapfile -t choices < <(pvesh get /storage --output-format json 2>/dev/null \
        | jq -r --arg c "$content" '.[] | select((.enabled == 1) or (.enabled == null))
            | select((.content // "") | split(",") | index($c)) | .storage' | sort)
    if (( ${#choices[@]} == 0 )); then
        msg_printf NB_STORAGE_NONE "$content" >&2
        die "No storage with ${content} content"
    fi
    if (( ${#choices[@]} == 1 )); then
        log_info "Auto-selected storage for ${content}: ${choices[0]}"
        printf '%s\n' "${choices[0]}"
        return 0
    fi
    msg_printf NB_STORAGE_MULTIPLE "$label" >&2
    for i in "${!choices[@]}"; do
        echo "  $((i + 1))) ${choices[$i]}" >&2
    done
    while true; do
        printf "$MSG_NB_STORAGE_SELECT" "${#choices[@]}" >&2
        read -r sel || die "No storage selected for ${content} (no terminal: set ${env_name})"
        if [[ "$sel" =~ ^[0-9]+$ ]] && (( sel >= 1 && sel <= ${#choices[@]} )); then
            log_info "User selected storage for ${content}: ${choices[$((sel - 1))]}"
            printf '%s\n' "${choices[$((sel - 1))]}"
            return 0
        fi
        echo "$MSG_NB_STORAGE_INVALID" >&2
    done
}

################################################################################
# Function: ensure_ct_template
# Description: Print the volume ID of the latest Ubuntu 26.04 standard template
#              on the storage, downloading it if it is not there (kept as a
#              cache; 99 does not delete it, as the Pritunl cloud image)
#
# Main commands/functions used:
#   - pveam update / available / list / download
################################################################################
ensure_ct_template() {
    local storage="$1"
    local name
    echo "$MSG_NB_TEMPLATE_CHECK" >&2
    pveam update >>"$LOG_FILE" 2>&1 || log_warn "pveam update failed; using the current template list"
    name="$(pveam available --section system 2>/dev/null | awk '{print $2}' \
        | grep "^${CT_TEMPLATE_PREFIX}" | sort -V | tail -n 1)"
    if [[ -z "$name" ]]; then
        # Offline: use the newest template already on the storage
        name="$(pveam list "$storage" 2>/dev/null | awk '{print $1}' | sed 's|.*/||' \
            | grep "^${CT_TEMPLATE_PREFIX}" | sort -V | tail -n 1)"
        [[ -n "$name" ]] || die "No ${CT_TEMPLATE_PREFIX}* template available (pveam available)"
    fi
    if ! pveam list "$storage" 2>/dev/null | awk '{print $1}' | grep -q "/${name}$"; then
        msg_printf NB_TEMPLATE_DOWNLOAD "$name" "$storage" >&2
        pveam download "$storage" "$name" >>"$LOG_FILE" 2>&1 || die "Failed to download template ${name}"
    fi
    msg_printf NB_TEMPLATE_READY "$name" >&2
    log_info "CT template: ${storage}:vztmpl/${name}"
    printf '%s\n' "${storage}:vztmpl/${name}"
}

################################################################################
# Function: wait_ct_network
# Description: Wait until eth0 of the CT has PT_IG_IP and the system bus is up
#              (up to 60 seconds each)
################################################################################
wait_ct_network() {
    local ctid="$1" i
    echo "$MSG_NB_CT_NETWORK_WAIT"
    for ((i = 0; i < 60; i++)); do
        if ct_exec "$ctid" ip -4 -o addr show dev eth0 2>/dev/null | grep -q " ${PT_IG_IP}/"; then
            break
        fi
        sleep 1
    done
    ((i < 60)) || die "eth0 of CT ${ctid} did not get ${PT_IG_IP}"
    # networkctl needs the system bus, which can start after the address is
    # set (2026-12-02: "Failed to connect to system bus" right after the start)
    for ((i = 0; i < 60; i++)); do
        if ct_exec "$ctid" test -S /run/dbus/system_bus_socket 2>/dev/null; then
            return 0
        fi
        sleep 1
    done
    die "The system bus of CT ${ctid} did not start"
}

################################################################################
# Function: configure_ct_network
# Description: Route to the tenants on eth1 (systemd-networkd drop-in, kept
#              when Proxmox rewrites eth1.network) and IP forwarding
################################################################################
configure_ct_network() {
    local ctid="$1"
    echo "$MSG_NB_CT_CONFIGURE"
    ct_exec "$ctid" bash -c "set -e
        mkdir -p /etc/systemd/network/eth1.network.d
        printf '[Route]\nDestination=%s\nGateway=%s\n' '${PJALL_CIDR}' '${VPNDMZ_GW}' \
            > /etc/systemd/network/eth1.network.d/msl-tenant-routes.conf
        printf 'net.ipv4.ip_forward = 1\n' > /etc/sysctl.d/99-msl-netbird.conf
        sysctl -q -p /etc/sysctl.d/99-msl-netbird.conf
        networkctl reload
        ip route replace '${PJALL_CIDR}' via '${VPNDMZ_GW}' dev eth1" \
        || die "Failed to configure the network of CT ${ctid}"
    log_info "CT ${ctid}: route ${PJALL_CIDR} via ${VPNDMZ_GW} dev eth1, ip_forward=1"
}

################################################################################
# Function: check_item
# Description: Run one reachability check in the CT and print OK / NG
################################################################################
CHECK_FAILED=0
check_item() {
    local ctid="$1" desc="$2"
    shift 2
    if ct_exec "$ctid" "$@" >>"$LOG_FILE" 2>&1; then
        msg_printf NB_CHECK_OK "$desc"
        log_info "Check OK: ${desc}"
    else
        msg_printf NB_CHECK_FAIL "$desc"
        log_error "Check failed: ${desc} ($*)"
        CHECK_FAILED=$((CHECK_FAILED + 1))
    fi
}

################################################################################
# Function: global_ipv6
# Description: Print a stable global IPv6 address of eth0 of the CT (not
#              temporary, not deprecated, not ULA), waiting up to 30 seconds
################################################################################
global_ipv6() {
    local ctid="$1" i addr
    for ((i = 0; i < 30; i++)); do
        addr="$(ct_exec "$ctid" ip -6 -o addr show dev eth0 scope global 2>/dev/null \
            | grep -v -e temporary -e deprecated | awk '{print $4}' | cut -d/ -f1 \
            | grep -vi '^f[cd]' | head -n 1 || true)"
        if [[ -n "$addr" ]]; then
            printf '%s\n' "$addr"
            return 0
        fi
        sleep 1
    done
    return 1
}

################################################################################
# Function: disable_icmp_rules
# Description: Disable the ICMP validation rules (also on exit after a failure)
################################################################################
ICMP_ENABLED=false
disable_icmp_rules() {
    [[ "$ICMP_ENABLED" == true ]] || return 0
    ICMP_ENABLED=false
    echo "$MSG_ICMP_DISABLE_START"
    disable_icmp_rule_by_comment "$ICMP_RULE_COMMENT1_FIXED" "vpndmz gateway"
    disable_icmp_rule_by_comment "$ICMP_RULE_COMMENT2_FIXED" "devpjs"
    disable_icmp_rule_by_comment "$ICMP_RULE_COMMENT3_FIXED" "mainlan any"
}

################################################################################
# Function: check_port
# Description: Check one router port forward with the probe client in the CT.
#              Not reachable: stop with the router guidance. The probe server
#              unavailable (or another error): warn and continue (an external
#              service must not block the setup; user decision 2026-11-30).
################################################################################
check_port() {
    local ctid="$1" proto="$2" port="$3"
    local out rc result message forward="${port}/${proto^^}"
    rc=0
    out="$(ct_exec "$ctid" python3 "${CT_INSTALL_DIR}/msl_probe.py" "$proto" "$port" 2>&1)" || rc=$?
    log_info "Probe ${forward}: rc=${rc} ${out}"
    result="$(jq -r '.result // empty' <<<"$out" 2>/dev/null || true)"
    message="$(jq -r '.message // empty' <<<"$out" 2>/dev/null || true)"
    if [[ "$rc" -eq 0 && "$result" == "ok" ]]; then
        msg_printf NB_CHECK_OK "${forward} -> ${PT_IG_IP}"
    elif [[ "$rc" -eq 1 ]]; then
        msg_printf NB_CHECK_FAIL "${forward} -> ${PT_IG_IP}"
        msg_printf NB_PORT_CHECK_FAILED "$forward" "${message:-$out}" "$forward" "$PT_IG_IP" >&2
        die "Port forward ${forward} does not reach the NetBird CT"
    else
        msg_printf NB_PORT_CHECK_UNAVAILABLE "$forward" "${message:-$out}"
        log_warn "Port forward ${forward} not checked: ${message:-$out}"
    fi
}

# ============================================================================
# --destroy: decided by the record only (no .env)
# ============================================================================
if [[ "$DESTROY_ONLY" == true ]]; then
    if vpn_record_read; then
        if [[ "$VPN_RECORD_TYPE" != "netbird" ]]; then
            msg_printf NB_CT_RECORD_OTHER "$VPN_RECORD_VMID" "$VPN_RECORD_TYPE"
            log_info "Destroy-only: the record is ${VPN_RECORD_TYPE} (VMID ${VPN_RECORD_VMID}); nothing to do"
            exit 0
        fi
        destroy_netbird_ct "$VPN_RECORD_VMID"
        vpn_record_remove
        log_info "Destroy-only: NetBird CT ${VPN_RECORD_VMID} removed"
    else
        echo "$MSG_NB_CT_NONE"
        log_info "Destroy-only: no VPN server record"
    fi
    exit 0
fi

# ============================================================================
# Creation
# ============================================================================
log_info "========================================="
log_info "Phase 2: NetBird CT deployment"
log_info "========================================="
echo "$MSG_NB_CT_TITLE"

[[ -f .env ]] || { echo "$MSG_SDN_ENV_MISSING"; die ".env not found"; }
msl_require_env_version .env
# shellcheck disable=SC1091
source .env
[[ "${VPN_TYPE:-}" == "netbird" ]] || die "VPN_TYPE in .env is not netbird (${VPN_TYPE:-})"
for var in PT_IG_IP PT_EG_IP ML_CIDR ML_GW VPNDMZ_CIDR VPNDMZ_GW PJALL_CIDR NUM_PJ DNS_IP1 NB_TCP_PORT NB_UDP_PORT; do
    [[ -n "${!var:-}" ]] || die "Required variable ${var} is not set in .env"
done
ipv4_inbound="${MSL_NB_IPV4_INBOUND:-yes}"
log_info "MainLAN ${PT_IG_IP}, vpndmzvn ${PT_EG_IP}, ports ${NB_TCP_PORT}/tcp ${NB_UDP_PORT}/udp, IPv4 inbound: ${ipv4_inbound}"

# The previous VPN server (02 removes a server of the other type first)
if vpn_record_read; then
    if [[ "$VPN_RECORD_TYPE" != "netbird" ]]; then
        msg_printf NB_CT_RECORD_OTHER "$VPN_RECORD_VMID" "$VPN_RECORD_TYPE" >&2
        die "The recorded VPN server is not a NetBird CT; run ./02_vpnSetup.sh (it removes it first)"
    fi
    destroy_netbird_ct "$VPN_RECORD_VMID"
    vpn_record_remove
fi

ip link show vpndmzvn >/dev/null 2>&1 || die "vpndmzvn interface not found. Please run ./01_networkSetup.sh first."
ip link show vmbr0 >/dev/null 2>&1 || die "vmbr0 interface not found."
for cmd in pct pveam pvesh jq python3; do
    command -v "$cmd" >/dev/null 2>&1 || die "Required command not found: ${cmd}"
done
[[ -f "$PROBE_CLIENT" ]] || die "Probe client not found: ${PROBE_CLIENT}"

template_storage="$(select_ct_storage vztmpl MSL_TEMPLATE_STORAGE "$MSG_NB_STORAGE_LABEL_TEMPLATE")"
ct_storage="$(select_ct_storage rootdir MSL_CT_STORAGE "$MSG_NB_STORAGE_LABEL_DISK")"
template="$(ensure_ct_template "$template_storage")"
CTID="$(find_available_vmid "$CT_ID_START" | tail -n 1)"

msg_printf NB_CT_CREATE "$CTID"
dns_servers="${DNS_IP1}${DNS_IP2:+ ${DNS_IP2}}"
pct create "$CTID" "$template" \
    --hostname "$CT_HOSTNAME" --unprivileged 1 --features nesting=1,keyctl=1 \
    --cores "$CT_CORES" --memory "$CT_MEMORY_MB" --swap "$CT_SWAP_MB" \
    --rootfs "${ct_storage}:${CT_DISK_GB}" \
    --net0 "name=eth0,bridge=vmbr0,ip=${PT_IG_IP}/${ML_CIDR#*/},gw=${ML_GW},ip6=auto,firewall=1" \
    --net1 "name=eth1,bridge=vpndmzvn,ip=${PT_EG_IP}/${VPNDMZ_CIDR#*/},firewall=1" \
    --nameserver "$dns_servers" --onboot 1 \
    --description "MSL Setup NetBird CT (VPN server). Created by 0211_createNetBirdCT.sh." \
    >>"$LOG_FILE" 2>&1 || die "pct create failed (see ${LOG_FILE})"
vpn_record_write netbird "$CTID"

# The tun device for NetBird (WireGuard in user space / the routing peer)
cat >> "/etc/pve/lxc/${CTID}.conf" <<'EOF'
lxc.cgroup2.devices.allow: c 10:200 rwm
lxc.mount.entry: /dev/net dev/net none bind,create=dir
lxc.mount.entry: /dev/net/tun dev/net/tun none bind,create=file
EOF
log_info "CT ${CTID}: tun device entries added"

echo "$MSG_NB_CT_START"
pct start "$CTID" || die "Failed to start CT ${CTID}"
wait_ct_network "$CTID"
configure_ct_network "$CTID"

# Reachability (the ICMP validation rules are enabled only for the check)
echo "$MSG_NB_CHECK_TITLE"
echo "$MSG_ICMP_ENABLE_START"
ICMP_ENABLED=true
trap disable_icmp_rules EXIT
enable_icmp_rule_by_comment "$ICMP_RULE_COMMENT1_FIXED" "vpndmz gateway"
enable_icmp_rule_by_comment "$ICMP_RULE_COMMENT2_FIXED" "devpjs"
enable_icmp_rule_by_comment "$ICMP_RULE_COMMENT3_FIXED" "mainlan any"
check_item "$CTID" "MainLAN GW ${ML_GW}" ping -c 2 -W 2 "$ML_GW"
check_item "$CTID" "Internet (1.1.1.1)" ping -c 2 -W 2 1.1.1.1
check_item "$CTID" "DNS (pkgs.netbird.io)" getent hosts pkgs.netbird.io
check_item "$CTID" "VPN DMZ GW ${VPNDMZ_GW}" ping -c 2 -W 2 "$VPNDMZ_GW"
for ((i = 1; i <= NUM_PJ; i++)); do
    gw_var="$(printf 'PJ%02d_GW' "$i")"
    check_item "$CTID" "${gw_var} ${!gw_var}" ping -c 2 -W 2 "${!gw_var}"
done
if ipv6="$(global_ipv6 "$CTID")"; then
    msg_printf NB_CHECK_OK "IPv6 ${ipv6}"
    log_info "CT ${CTID}: global IPv6 ${ipv6}"
elif [[ "$ipv4_inbound" == "no" ]]; then
    msg_printf NB_CHECK_FAIL "IPv6"
    echo "$MSG_NB_IPV6_REQUIRED" >&2
    CHECK_FAILED=$((CHECK_FAILED + 1))
else
    log_info "CT ${CTID}: no global IPv6 (not required with incoming IPv4)"
fi
disable_icmp_rules
if (( CHECK_FAILED > 0 )); then
    msg_printf NB_CHECK_FAILED "$CTID" "$CTID" >&2
    die "Reachability check failed (${CHECK_FAILED})"
fi

# Router port forwards (probe server; a new token right before each probe)
echo "$MSG_NB_PORT_CHECK"
if [[ "$ipv4_inbound" == "no" ]]; then
    msg_printf NB_PORT_CHECK_SKIP_DSLITE "$NB_TCP_PORT" "$NB_UDP_PORT"
    log_info "Port forward check skipped (no incoming IPv4)"
else
    ct_exec "$CTID" mkdir -p "$CT_INSTALL_DIR"
    pct push "$CTID" "$PROBE_CLIENT" "${CT_INSTALL_DIR}/msl_probe.py" --perms 0644
    check_port "$CTID" tcp "$NB_TCP_PORT"
    check_port "$CTID" udp "$NB_UDP_PORT"
    ct_exec "$CTID" rm -rf "$CT_INSTALL_DIR"
fi

msg_printf NB_CT_DONE "$CTID" "$PT_IG_IP" "$PT_EG_IP"
log_info "NetBird CT deployment completed: CTID ${CTID}"
exit 0
