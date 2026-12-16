#!/bin/bash
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: lib/common.sh
# Purpose: Common utility library for MSL setup scripts
#
# Main functions/commands used:
#   - log_info(): Information logging with timestamps
#   - log_error(): Error logging with timestamps
#   - log_warn(): Warning logging with timestamps
#   - die(): Error exit with cleanup
#   - validate_ip(): IP address validation
#   - setup_logging(): Initialize logging with optional context name
#   - msl_show_version(): Version of MSL Setup (VERSION) to the console and log
#   - msl_require_env_version() / msl_require_current_install(): Refuse a .env
#     or an install of an older version (ENV_VERSION)
#   - vpn_record_read() / vpn_record_write() / vpn_record_remove(): The record
#     of the VPN server created by 02 (.last_created_vmid)
#   - enable_icmp_rule_by_comment() / disable_icmp_rule_by_comment(): The ICMP
#     validation rules (0201, 0211)
#
# Dependencies:
#   - bash 4.0+
#   - coreutils (date, mkdir, cp, mv)
#
# Usage:
#   source lib/common.sh
#   setup_logging "script-name"
#
# Notes:
#   - All functions use English comments per coding standards
#   - User-facing messages must source messages_jp.sh or messages_en.sh
################################################################################

set -euo pipefail

# Global variables
# Renamed SCRIPT_DIR to COMMON_LIB_DIR to avoid collision with caller scripts
readonly COMMON_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly PROJECT_ROOT="$(cd "${COMMON_LIB_DIR}/.." && pwd)"
readonly BACKUP_DIR="${PROJECT_ROOT}/backup"
readonly LOG_DIR="${PROJECT_ROOT}/logs"
readonly TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
# SDN backup taken by 0102 before the first install. Its .env is the one used
# for the install; restore / destroy paths (0102, 0201, 01, 99) read it
# instead of ./.env.
readonly MSL_SDN_BACKUP_DIR="${PROJECT_ROOT}/sdn_backup"
readonly MSL_SDN_BACKUP_ENV="${MSL_SDN_BACKUP_DIR}/.env"
# Format version of the .env written by 00 (ENV_VERSION). A .env or an install
# (sdn_backup/.env) of another version is refused: no backward compatibility.
# lib/netconfig/items.py ENV_VERSION must have the same value.
readonly MSL_ENV_VERSION="2"
# Record of the VPN server created by 02 (VMID=<id> and VPN_TYPE=<type>; a
# single number is the former format of a Pritunl VM). See vpn_record_read.
readonly MSL_VPN_RECORD_FILE="${PROJECT_ROOT}/.last_created_vmid"
# The maintenance command of the NetBird server and what it reads (installed
# by 0212, removed with the CT by 0211). Not in /etc/pve/mslsetup/: 0103
# --restore (every run of 01) empties that directory.
readonly MSL_NB_CMD=/usr/local/bin/mslnb
readonly MSL_NB_HOST_ENV=/var/lib/mslsetup/netbird.env
# The data of the NetBird server saved before its CT is removed (REVIEW_NOTES
# F-56): <dir>/<domain>/data.tar.gz, meta.env, owner.env (secrets: root
# 0700 / 0600). Written by 0211, read by 0212, kept by 99 (F-64).
readonly MSL_NB_DATA_BACKUP_DIR="${PROJECT_ROOT}/nb_data_backup"

# Create required directories
mkdir -p "${BACKUP_DIR}" "${LOG_DIR}"

# Log file (base). Use MSL_TIMESTAMP from environment if available (for session-wide unified logging),
# otherwise fall back to script-local timestamp.
if [[ -n "${MSL_TIMESTAMP:-}" ]]; then
    readonly LOG_FILE="${LOG_DIR}/msl-setup_${MSL_TIMESTAMP}.log"
else
    readonly LOG_FILE="${LOG_DIR}/msl-setup_${TIMESTAMP}.log"
fi

# Verbose mode flag (set by script arguments, default: false)
MSL_VERBOSE="${MSL_VERBOSE:-false}"

# Initial root password of the Pritunl VM. Set by cloud-init (0201) and shown
# in the VM notes (0202), which ask the user to change it on first login.
readonly PRITUNL_VM_ROOT_PASSWORD='Ze!0gx'

# -----------------------------------------------------------------------------
# Function: msl_show_version
# Description: Show the version of these files (the file VERSION of the
#              installation directory) on the console and in the log. Called
#              first by 01, 02, 0301 and 99; 00 reads the same file.
# -----------------------------------------------------------------------------
msl_show_version() {
    local version=""
    IFS= read -r version 2>/dev/null < "${PROJECT_ROOT}/VERSION" || true
    echo "Zelogx MSL Setup ${version:+v}${version:-(unknown version)}"
    log_info "MSL Setup version: ${version:-unknown} (${PROJECT_ROOT})"
}

# -----------------------------------------------------------------------------
# Function: setup_logging
# Description: Provide an initialization entry and optional context name.
# -----------------------------------------------------------------------------
setup_logging() {
    local context_name="${1:-generic}"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[INFO] [${timestamp}] Logging initialized for context: ${context_name}" >> "${LOG_FILE}"
    if [[ "${MSL_VERBOSE}" == "true" ]]; then
        echo "[INFO] [${timestamp}] Logging initialized for context: ${context_name} (log: ${LOG_FILE})"
    fi
}

#=============================================================================
# Function: get_msg
# Description: Retrieve a message string defined in message files by key.
# Usage: get_msg "VM_FOUND_PREVIOUS"
# Returns the value of variable MSG_<key> or empty string if not defined.
#=============================================================================
get_msg() {
    local key="$1"
    local varname="MSG_${key}"
    # Use indirect expansion to return the variable value if set
    printf "%s" "${!varname:-}"
}

#=============================================================================
# Function: msg_printf
# Description: Print formatted message from message variables to stdout/stderr
# Usage: msg_printf "VM_FOUND_PREVIOUS" "$PREVIOUS_VMID"
#=============================================================================
msg_printf() {
    local key="$1"
    shift || true
    local fmt
    fmt=$(get_msg "$key")
    if [[ -z "$fmt" ]]; then
        # Fallback: print key and args
        printf "%s\n" "$key" "$@"
        return 0
    fi
    # If there are arguments, pass them to printf
    if [[ $# -gt 0 ]]; then
        printf "$fmt\n" "$@"
    else
        printf "%s\n" "$fmt"
    fi
}

#=============================================================================
# Function: msl_env_file_value
# Description: Print the value of KEY in a .env file without sourcing it (the
#              last KEY=VALUE line; empty if there is none).
# Usage: msl_env_file_value <file> <KEY>
#=============================================================================
msl_env_file_value() {
    sed -n "s/^${2}=//p" "$1" | tail -n 1
}

#=============================================================================
# Function: msl_require_env_version
# Description: Exit with an error if the .env was made by an older version of
#              00_configNetwork.sh (ENV_VERSION is not MSL_ENV_VERSION). A
#              missing file passes: the callers check it with their own message.
# Usage: msl_require_env_version <.env file>
# Main commands/functions used:
#   - msl_env_file_value, msg_printf (MSG_ENV_VERSION_OLD_ENV)
#=============================================================================
msl_require_env_version() {
    local file="$1"
    local version
    [[ -f "$file" ]] || return 0
    version="$(msl_env_file_value "$file" ENV_VERSION)"
    if [[ "$version" != "$MSL_ENV_VERSION" ]]; then
        log_error "${file}: ENV_VERSION is '${version}', not ${MSL_ENV_VERSION} (made by an older version of 00_configNetwork.sh)"
        echo "[ERROR] $(msg_printf ENV_VERSION_OLD_ENV "$MSL_ENV_VERSION")" >&2
        exit 1
    fi
}

#=============================================================================
# Function: msl_require_current_install
# Description: Exit with an error, before changing anything, if MSL Setup was
#              installed from this directory by an older version: the SDN
#              backup is complete but has no .env, or its .env has another
#              ENV_VERSION. Such an install must be uninstalled with the version
#              used for it (no backward compatibility). Passes when nothing is
#              installed.
# Usage: msl_require_current_install
# Main commands/functions used:
#   - msl_env_file_value, msg_printf (MSG_SDN_BACKUP_ENV_MISSING,
#     MSG_ENV_VERSION_OLD_INSTALL)
#=============================================================================
msl_require_current_install() {
    local version
    [[ -f "${MSL_SDN_BACKUP_DIR}/.backup_complete" ]] || return 0
    if [[ ! -f "$MSL_SDN_BACKUP_ENV" ]]; then
        log_error "Backup exists but ${MSL_SDN_BACKUP_ENV} is missing (installed by an older version, or the backup is broken)"
        echo "[ERROR] $(msg_printf SDN_BACKUP_ENV_MISSING)" >&2
        exit 1
    fi
    version="$(msl_env_file_value "$MSL_SDN_BACKUP_ENV" ENV_VERSION)"
    if [[ "$version" != "$MSL_ENV_VERSION" ]]; then
        log_error "${MSL_SDN_BACKUP_ENV}: ENV_VERSION is '${version}', not ${MSL_ENV_VERSION} (installed by an older version)"
        echo "[ERROR] $(msg_printf ENV_VERSION_OLD_INSTALL)" >&2
        exit 1
    fi
}

#=============================================================================
# Function: vpn_record_read
# Description: Read the record of the VPN server created by 02 into
#              VPN_RECORD_VMID and VPN_RECORD_TYPE (pritunl | netbird).
#              Returns 1 if there is no record. A single number (the format of
#              the former versions) is a Pritunl VM. The file is not sourced.
#              Exits with an error if the record is broken.
# Usage: if vpn_record_read; then ... "$VPN_RECORD_VMID" ...; fi
# Main commands/functions used:
#   - msg_printf (MSG_VPN_RECORD_INVALID)
#=============================================================================
vpn_record_read() {
    local content line
    VPN_RECORD_VMID=""
    VPN_RECORD_TYPE=""
    [[ -f "$MSL_VPN_RECORD_FILE" ]] || return 1
    content="$(<"$MSL_VPN_RECORD_FILE")"
    if [[ "$content" =~ ^[[:space:]]*([0-9]+)[[:space:]]*$ ]]; then
        VPN_RECORD_VMID="${BASH_REMATCH[1]}"
        VPN_RECORD_TYPE="pritunl"
    else
        while IFS= read -r line; do
            case "$line" in
                VMID=*) VPN_RECORD_VMID="${line#VMID=}" ;;
                VPN_TYPE=*) VPN_RECORD_TYPE="${line#VPN_TYPE=}" ;;
            esac
        done <<< "$content"
    fi
    if [[ ! "$VPN_RECORD_VMID" =~ ^[0-9]+$ || ! "$VPN_RECORD_TYPE" =~ ^(pritunl|netbird)$ ]]; then
        log_error "Invalid VPN server record ${MSL_VPN_RECORD_FILE}: $(tr '\n' ' ' <<< "$content")"
        echo "[ERROR] $(msg_printf VPN_RECORD_INVALID "$MSL_VPN_RECORD_FILE")" >&2
        exit 1
    fi
    return 0
}

#=============================================================================
# Function: vpn_record_write
# Description: Record the VPN server created by 02 (written right after the
#              creation, so that a later run or 99 can remove it even if 02
#              stops halfway).
# Usage: vpn_record_write <pritunl|netbird> <vmid>
#=============================================================================
vpn_record_write() {
    printf 'VMID=%s\nVPN_TYPE=%s\n' "$2" "$1" > "$MSL_VPN_RECORD_FILE"
    log_info "Recorded VPN server: VMID=$2 VPN_TYPE=$1 (${MSL_VPN_RECORD_FILE})"
}

#=============================================================================
# Function: vpn_record_remove
# Description: Delete the record of the VPN server (after it was removed).
#=============================================================================
vpn_record_remove() {
    rm -f "$MSL_VPN_RECORD_FILE"
}

#=============================================================================
# Function: vpn_server_node
# Description: Print the node of the VPN server <vmid> of <type> (pritunl:
#              a VM, netbird: a CT) in the cluster, or nothing when it does
#              not exist. pct / qm see the guests of this node only: a guest
#              moved to another node (by hand or by HA) looks absent to them
#              (REVIEW_NOTES F-37). Dies if the inventory cannot be read.
# Main commands/functions used:
#   - pvesh get /cluster/resources --type vm, jq
#=============================================================================
vpn_server_node() {
    local vmid="$1" type="$2" guest_type inventory
    case "$type" in
        pritunl) guest_type="qemu" ;;
        netbird) guest_type="lxc" ;;
        *) die "vpn_server_node: unknown VPN server type: ${type}" ;;
    esac
    inventory="$(pvesh get /cluster/resources --type vm --output-format json 2>/dev/null)" \
        || die "Failed to get the cluster-wide VM/CT inventory (pvesh get /cluster/resources)"
    jq -r --arg id "$vmid" --arg t "$guest_type" \
        '.[] | select((.vmid | tostring) == $id and .type == $t) | .node' <<<"$inventory" | head -n 1
}

#=============================================================================
# Function: nb_restore_values
# Description: The values the data of a NetBird server depends on (REVIEW_NOTES
#              F-56: its networks, routes, DNS and the routing peer), one
#              KEY=VALUE per line in a fixed order: the domain ($2) and the
#              values of the .env ($1). Saved data is restored only when all
#              of them are the same (0212); written to the CT as build.env.
# Usage: nb_restore_values <.env file> <domain>
# Main commands/functions used:
#   - msl_env_file_value
#=============================================================================
nb_restore_values() {
    local env="$1" domain="$2" key num i t
    printf 'NB_DOMAIN=%s\n' "$domain"
    for key in NB_TCP_PORT NB_UDP_PORT PT_IG_IP ML_CIDR VPN_POOL VPN_DNS_IP PJALL_CIDR NUM_PJ; do
        printf '%s=%s\n' "$key" "$(msl_env_file_value "$env" "$key")"
    done
    num="$(msl_env_file_value "$env" NUM_PJ)"
    [[ "$num" =~ ^[0-9]+$ ]] || num=0
    for ((i = 1; i <= num; i++)); do
        printf -v t '%02d' "$i"
        printf 'PJ%s_CIDR=%s\n' "$t" "$(msl_env_file_value "$env" "PJ${t}_CIDR")"
    done
}

#=============================================================================
# Function: nb_countries_normalize
# Description: MSL_NB_COUNTRIES (the allowed countries of the access guard of
#              NetBird, REVIEW_NOTES F-45): two-letter codes separated by
#              commas or spaces ("JP,PH", "jp ph") -> "JP PH"; "none" (the
#              country restriction off) -> "none"; empty -> empty (decided by
#              the time zone of the host). Returns 1 on an invalid value.
#              Whether a code has address ranges is checked in the CT.
# Usage: nb_countries_normalize <value>
#=============================================================================
nb_countries_normalize() {
    local v="$1" c out=() words=()
    v="${v//,/ }"
    if [[ -z "${v// /}" ]]; then
        return 0
    fi
    if [[ "${v,,}" =~ ^[[:space:]]*none[[:space:]]*$ ]]; then
        echo none
        return 0
    fi
    read -r -a words <<<"${v^^}"
    for c in "${words[@]}"; do
        [[ "$c" =~ ^[A-Z]{2}$ ]] || return 1
        [[ " ${out[*]} " == *" ${c} "* ]] || out+=("$c")
    done
    echo "${out[*]}"
}

#=============================================================================
# Function: vpn_server_require_local
# Description: Stop (nothing changed) when the VPN server <vmid> of <type> is
#              on another node of the cluster: removing the record there would
#              leave it running (99), or create a second server with the same
#              address (02). The user moves it back first (REVIEW_NOTES F-37).
#              Nothing to check when it does not exist.
# Main commands/functions used:
#   - vpn_server_node, hostname
#=============================================================================
vpn_server_require_local() {
    local vmid="$1" type="$2" node local_node cmd
    node="$(vpn_server_node "$vmid" "$type")"
    local_node="$(hostname)"
    if [[ -n "$node" && "$node" != "$local_node" ]]; then
        if [[ "$type" == "netbird" ]]; then
            cmd="pct migrate ${vmid} ${local_node} --restart"
        else
            cmd="qm migrate ${vmid} ${local_node} --online"
        fi
        msg_printf VPN_SERVER_OTHER_NODE "$vmid" "$node" "$local_node" "$node" "$cmd" >&2
        die "The VPN server ${vmid} (${type}) is on node ${node}, not on ${local_node}; nothing changed"
    fi
}

#=============================================================================
# Function: vpn_server_macs
# Description: Print the MAC addresses (lower case) of the network devices of
#              the VPN server <vmid> of <type> on this node (pritunl: qm,
#              netbird: pct). Nothing when it does not exist. Read before the
#              guest is destroyed (REVIEW_NOTES F-40).
# Main commands/functions used:
#   - qm config / pct config
#=============================================================================
vpn_server_macs() {
    local vmid="$1" type="$2" cmd
    case "$type" in
        pritunl) cmd="qm" ;;
        netbird) cmd="pct" ;;
        *) die "vpn_server_macs: unknown VPN server type: ${type}" ;;
    esac
    # qm: net0: virtio=BC:24:11:..,bridge=..  pct: net0: name=eth0,..,hwaddr=BC:24:11:..
    "$cmd" config "$vmid" 2>/dev/null | grep -E '^net[0-9]+:' \
        | grep -oiE '([0-9a-f]{2}:){5}[0-9a-f]{2}' | tr 'A-F' 'a-f' | sort -u || true
}

#=============================================================================
# Function: neigh_remove_by_macs
# Description: Delete the neighbor (ARP / NDP) entries of this node that point
#              to the given MAC addresses (a destroyed guest). A STALE entry is
#              not garbage-collected while the table is small (gc_thresh1), and
#              00 takes it for an existing network (REVIEW_NOTES F-40).
#              A failure is logged and ignored.
# Main commands/functions used:
#   - ip neigh show / ip neigh del
#=============================================================================
neigh_remove_by_macs() {
    local mac addr dev
    for mac in "$@"; do
        while read -r addr dev; do
            if ip neigh del "$addr" dev "$dev" 2>/dev/null; then
                log_info "Removed neighbor entry ${addr} on ${dev} (${mac})"
            else
                log_warn "Failed to remove neighbor entry ${addr} on ${dev} (${mac})"
            fi
        done < <(ip neigh show 2>/dev/null | awk -v m="$mac" '
            { d = ""; l = ""
              for (i = 1; i < NF; i++) { if ($i == "dev") d = $(i+1); if ($i == "lladdr") l = tolower($(i+1)) }
              if (l == m && d != "") print $1, d }')
    done
}

#=============================================================================
# ICMP validation rules of 0102 (disabled; enabled only while 0201 / 0211
# check the reachability from the VPN server, then disabled again). The
# comments are fixed identifiers (restore matches them; CLAUDE.md 4.3).
#=============================================================================
readonly ICMP_RULE_COMMENT1_FIXED="MSLSetup ICMP Prtn VPNDMZ GW"
readonly ICMP_RULE_COMMENT2_FIXED="MSLSetup ICMP Prtn DEVPJS"
readonly ICMP_RULE_COMMENT3_FIXED="MSLSetup ICMP Prtn MAINLAN ANY"

################################################################################
# Function: find_rule_pos_by_comment
# Description: Find the datacenter firewall rule position by its comment.
#
# Main commands/functions used:
#   - pvesh: Query datacenter firewall rules
#   - jq: JSON filtering
################################################################################
find_rule_pos_by_comment() {
    local comment="$1"
    pvesh get "/cluster/firewall/rules" --output-format json 2>/dev/null \
        | jq -r --arg c "$comment" '.[] | select(.comment == $c) | .pos' \
        | head -n 1
}

################################################################################
# Function: enable_icmp_rule_by_comment
# Description: Enable a datacenter firewall ICMP rule by comment (no-op if missing)
#
# Main commands/functions used:
#   - pvesh set: Toggle rule enable flag
################################################################################
enable_icmp_rule_by_comment() {
    local comment="$1"
    local desc="$2"

    if [[ -z "$comment" ]]; then
        log_warn "ICMP rule comment missing for ${desc}; skipping enable"
        printf "$MSG_ICMP_ENABLE_SKIP\n" "${desc:-unknown}"
        return 0
    fi

    local rule_id
    rule_id=$(find_rule_pos_by_comment "$comment")
    if [[ -z "$rule_id" ]]; then
        log_warn "ICMP rule not found for comment ${comment}; skipping enable"
        printf "$MSG_ICMP_ENABLE_SKIP\n" "$comment"
        return 0
    fi

    if pvesh set "/cluster/firewall/rules/${rule_id}" -enable 1 2>&1; then
        log_info "Enabled ICMP rule comment=${comment} (pos=${rule_id}) (${desc})"
        printf "$MSG_ICMP_ENABLE_OK\n" "$rule_id"
    else
        log_warn "Failed to enable ICMP rule comment=${comment} (pos=${rule_id}) (${desc})"
        printf "$MSG_ICMP_ENABLE_FAIL\n" "$rule_id"
    fi
}

################################################################################
# Function: disable_icmp_rule_by_comment
# Description: Disable a datacenter firewall ICMP rule by comment (no-op if missing)
#
# Main commands/functions used:
#   - pvesh set: Toggle rule enable flag
################################################################################
disable_icmp_rule_by_comment() {
    local comment="$1"
    local desc="$2"

    if [[ -z "$comment" ]]; then
        log_warn "ICMP rule comment missing for ${desc}; skipping disable"
        printf "$MSG_ICMP_DISABLE_SKIP\n" "${desc:-unknown}"
        return 0
    fi

    local rule_id
    rule_id=$(find_rule_pos_by_comment "$comment")
    if [[ -z "$rule_id" ]]; then
        log_warn "ICMP rule not found for comment ${comment}; skipping disable"
        printf "$MSG_ICMP_DISABLE_SKIP\n" "$comment"
        return 0
    fi

    if pvesh set "/cluster/firewall/rules/${rule_id}" -enable 0 2>&1; then
        log_info "Disabled ICMP rule comment=${comment} (pos=${rule_id}) (${desc})"
        printf "$MSG_ICMP_DISABLE_OK\n" "$rule_id"
    else
        log_warn "Failed to disable ICMP rule comment=${comment} (pos=${rule_id}) (${desc})"
        printf "$MSG_ICMP_DISABLE_FAIL\n" "$rule_id"
    fi
}

log_info() {
    local message="$1"
    local flag="${2:-}"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    local log_line="[INFO] [${timestamp}] ${message}"
    echo "${log_line}" >> "${LOG_FILE}"
    # Console output if verbose mode or -c passed
    if [[ "${MSL_VERBOSE}" == "true" || "${flag}" == "-c" ]]; then
        echo "${log_line}"
    fi
}

log_error() {
    local message="$1"
    local flag="${2:-}"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    local log_line="[ERROR] [${timestamp}] ${message}"
    echo "${log_line}" >> "${LOG_FILE}"
    # Only print to stderr if -c passed (or verbose mode forces console output)
    if [[ "${MSL_VERBOSE}" == "true" || "${flag}" == "-c" ]]; then
        echo "${log_line}" >&2
    fi
}

log_warn() {
    local message="$1"
    local flag="${2:-}"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    local log_line="[WARN] [${timestamp}] ${message}"
    echo "${log_line}" >> "${LOG_FILE}"
    # Console output only if verbose mode or -c explicitly requested
    if [[ "${MSL_VERBOSE}" == "true" || "${flag}" == "-c" ]]; then
        echo "${log_line}"
    fi
}

die() {
    local message="$1"
    local exit_code="${2:-1}"
    # Ensure die still prints error to console by default
    log_error "${message}" -c
    exit "${exit_code}"
}

validate_ip() {
    local ip="$1"
    local stat=1
    if [[ $ip =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]]; then
        IFS='.' read -ra OCTETS <<< "$ip"
        [[ ${OCTETS[0]} -le 255 && ${OCTETS[1]} -le 255 && \
           ${OCTETS[2]} -le 255 && ${OCTETS[3]} -le 255 ]]
        stat=$?
    fi
    return $stat
}

validate_private_ip() {
    local ip="$1"
    if ! validate_ip "${ip}"; then
        return 1
    fi
    IFS='.' read -ra OCTETS <<< "$ip"
    local first="${OCTETS[0]}"
    local second="${OCTETS[1]}"
    if [[ ${first} -eq 10 ]]; then
        return 0
    fi
    if [[ ${first} -eq 172 && ${second} -ge 16 && ${second} -le 31 ]]; then
        return 0
    fi
    if [[ ${first} -eq 192 && ${second} -eq 168 ]]; then
        return 0
    fi
    return 1
}


#===========================================================
# Create a new IPSet
#  - Exits 1 if it already exists or pvesh fails
#  - No existence check beforehand (failing to create means something is wrong)
#-----------------------------------------------------------
create_ipset() {
    local name="$1"
    local comment="$2"
    if [[ -z "$name" ]]; then
        log_error "create_ipset(): IPSet name is empty"
        exit 1
    fi
    echo -n "$MSG_SDN_CREATING_IPSET" "$name"
    log_info "Creating IPSet ${name}..."
    if ! pvesh create /cluster/firewall/ipset \
            -name "$name" \
            -comment "$comment"; then
        log_error "Failed to create IPSet ${name} (already exists or pvesh error)"
        exit 1
    fi
    log_info "  IPSet ${name} created"
    echo -n "."
}

#===========================================================
# Add an entry (CIDR) to an IPSet
#  - Exits 1 if adding fails
#-----------------------------------------------------------
create_ipset_entry() {
    local name="$1"
    local cidr="$2"
    local comment="$3"
    if [[ -z "$name" || -z "$cidr" ]]; then
        log_error "create_ipset_entry(): name or cidr is empty (name='${name}', cidr='${cidr}')"
        exit 1
    fi
    log_info "  Adding entry to ${name}: ${cidr} (${comment})"
    if ! pvesh create "/cluster/firewall/ipset/${name}" \
            -cidr "$cidr" \
            -comment "$comment"; then
        log_error "Failed to add CIDR=${cidr} to IPSet ${name}"
        exit 1
    fi
    echo -n "."
}

################################################################################
# Function: pvesh_logged
# Description: Run pvesh with stdout discarded; on failure, log the command,
#              exit code and pvesh stderr. Returns pvesh's exit code so the
#              caller decides whether the failure is fatal.
# Main commands/functions used:
#   - pvesh: Proxmox API operation
################################################################################
pvesh_logged() {
    local desc="$1"
    shift
    local err_out rc=0
    err_out=$(pvesh "$@" 2>&1 >/dev/null) || rc=$?
    if (( rc != 0 )); then
        log_error "Failed to ${desc} (rc=${rc}): pvesh $*"
        if [[ -n "$err_out" ]]; then
            log_error "pvesh error: ${err_out}"
        fi
    fi
    return "$rc"
}

################################################################################
# Function: create_sdn_zone
# Description: Create an SDN zone. Exits if it cannot be created (e.g. a zone
#              with the same name already exists): the name is reserved for
#              MSL Setup and existing objects are never reused.
# Main commands/functions used:
#   - pvesh_logged: Proxmox API operation with error logging
################################################################################
create_sdn_zone() {
    local zone_name="$1"
    local zone_type="$2"
    local params="$3"
    log_info "Creating SDN zone $zone_name, Type: $zone_type, Params: $params"
    # shellcheck disable=SC2086  # params holds multiple pvesh options
    pvesh_logged "create SDN zone ${zone_name}" create /cluster/sdn/zones -zone "$zone_name" -type "$zone_type" $params \
        || die "Failed to create SDN zone ${zone_name} (already exists or pvesh error). See log: ${LOG_FILE}"
    log_info "  Zone $zone_name created successfully"
    echo -n "."
}

################################################################################
# Function: create_sdn_vnet
# Description: Create an SDN VNet. Exits if it cannot be created (e.g. a VNet
#              with the same name already exists; see create_sdn_zone).
# Main commands/functions used:
#   - pvesh_logged: Proxmox API operation with error logging
################################################################################
create_sdn_vnet() {
    local vnet_name="$1"
    local zone="$2"
    local params="$3"
    log_info "Creating SDN VNet $vnet_name, Zone: $zone, Params: $params"
    # shellcheck disable=SC2086  # params holds multiple pvesh options
    pvesh_logged "create SDN VNet ${vnet_name}" create /cluster/sdn/vnets -vnet "$vnet_name" -zone "$zone" $params \
        || die "Failed to create SDN VNet ${vnet_name} (already exists or pvesh error). See log: ${LOG_FILE}"
    log_info "  VNet $vnet_name created successfully"
    echo -n "."
}

################################################################################
# Function: create_sdn_subnet
# Description: Create an SDN subnet under a VNet (no existence check)
# Main commands/functions used:
#   - pvesh: Proxmox API operations
################################################################################
create_sdn_subnet() {
    local subnet_cidr="$1"
    local vnet="$2"
    local params="$3"
    log_info "Creating SDN subnet $subnet_cidr, VNet: $vnet, Params: $params"
    if ! pvesh create /cluster/sdn/vnets/$vnet/subnets -subnet "$subnet_cidr" -type subnet $params; then
        log_info "Create SDN $vnet Subnet $subnet_cidr Param $params failed."
        return 1
    fi
    log_info "  Subnet $subnet_cidr created successfully"
    echo -n "."
}

################################################################################
# Function: ipv4_to_int
# Description: Convert dotted IPv4 string to unsigned integer
# Main commands/functions used:
#   - bash arithmetic: Convert octets to 32-bit integer
################################################################################
ipv4_to_int() {
    local ip="$1"
    local a b c d
    IFS='.' read -r a b c d <<< "$ip"
    printf '%u\n' "$(( (a << 24) + (b << 16) + (c << 8) + d ))"
}

################################################################################
# Function: int_to_ipv4
# Description: Convert unsigned integer to dotted IPv4 string
# Main commands/functions used:
#   - bash arithmetic: Extract octets from 32-bit integer
################################################################################
int_to_ipv4() {
    local int_ip="$1"
    local o1 o2 o3 o4
    o1=$(( (int_ip >> 24) & 255 ))
    o2=$(( (int_ip >> 16) & 255 ))
    o3=$(( (int_ip >> 8) & 255 ))
    o4=$(( int_ip & 255 ))
    printf '%d.%d.%d.%d\n' "$o1" "$o2" "$o3" "$o4"
}

################################################################################
# Function: calculate_project_dhcp_range
# Description: Calculate DHCP range as host-min to (host-max - 2) for CIDR
# Main commands/functions used:
#   - ipv4_to_int/int_to_ipv4: Host range from the network address and prefix
################################################################################
calculate_project_dhcp_range() {
    local cidr="$1"
    local prefix="${cidr#*/}"
    local size start_int end_int

    if [[ "$cidr" != */* || ! "$prefix" =~ ^([0-9]|[12][0-9]|3[0-2])$ ]]; then
        log_error "Unable to calculate host range from CIDR: $cidr"
        return 1
    fi

    # Host-min = network + 1, host-max = broadcast - 1
    size=$(( 1 << (32 - prefix) ))
    start_int=$(( ($(ipv4_to_int "${cidr%/*}") & ~(size - 1)) + 1 ))
    end_int=$(( start_int + size - 3 - 2 ))

    if (( end_int < start_int )); then
        log_error "Calculated DHCP range is invalid for CIDR: $cidr"
        return 1
    fi

    printf '%s-%s\n' "$(int_to_ipv4 "$start_int")" "$(int_to_ipv4 "$end_int")"
}

################################################################################
# Function: set_vnet_subnet_dhcp_range
# Description: Set DHCP range for a specific VNet subnet
# Main commands/functions used:
#   - pvesh set: Update SDN subnet dhcp-range property
################################################################################
set_vnet_subnet_dhcp_range() {
    local vnet="$1"
    local subnet_cidr="$2"
    local subnet_id dhcp_range err_out
    local range_start range_end dhcp_range_param

    dhcp_range=$(calculate_project_dhcp_range "$subnet_cidr") || return 1
    range_start="${dhcp_range%-*}"
    range_end="${dhcp_range#*-}"
    dhcp_range_param="start-address=${range_start},end-address=${range_end}"
    subnet_id=$(pvesh get "/cluster/sdn/vnets/${vnet}/subnets" --output-format json 2>/dev/null \
        | jq -r --arg cidr "$subnet_cidr" '.[] | select(.cidr == $cidr) | .subnet' \
        | head -n1)
    if [[ -z "$subnet_id" ]]; then
        log_error "Subnet ${subnet_cidr} not found on ${vnet}; cannot set dhcp-range"
        return 1
    fi

    log_info "Setting DHCP range on ${vnet}/${subnet_cidr} (subnet-id: ${subnet_id}): ${dhcp_range} (${dhcp_range_param})"
    if ! err_out=$(pvesh set "/cluster/sdn/vnets/${vnet}/subnets/${subnet_id}" -dhcp-range "$dhcp_range_param" 2>&1); then
        log_error "Failed to set dhcp-range on ${vnet}/${subnet_cidr}"
        if [[ -n "$err_out" ]]; then
            log_error "pvesh error: ${err_out}"
        fi
        return 1
    fi

    return 0
}

################################################################################
# Function: persist_project_gateway_hooks
# Description: Ensure per-project gateway hooks exist via if-up/if-down scripts.
#              After the MSL interfaces are handled, the hooks call the user
#              hook /etc/pve/mslsetup/msl-gw-hook.local.sh (master on if-up,
#              stop on if-down) if it exists.
# Main commands/functions used:
#   - cat/printf: Generate hook scripts for vnetpjXX interfaces
################################################################################
persist_project_gateway_hooks() {
    local if_up_hook="/etc/network/if-up.d/mslsetup-vxlan-gw"
    local if_down_hook="/etc/network/if-down.d/mslsetup-vxlan-gw"
    local up_tmp
    local down_tmp
    local i idx iface cidr_var gw_var cidr gw prefix
    local valid_count=0

    up_tmp="$(mktemp)"
    down_tmp="$(mktemp)"

    cat > "$up_tmp" <<'EOF'
#!/bin/bash
################################################################################
# Zelogx Multi-Project Secure Lab Setup
#
# Filename: mslsetup-vxlan-gw
# Purpose: Add project gateway IP when a vnetpjXX interface is brought up
################################################################################

set -euo pipefail

apply_arp_isolation() {
    local ifname="$1"

    [ -d "/proc/sys/net/ipv4/conf/${ifname}" ] || return 0

    sysctl -w "net.ipv4.conf.${ifname}.arp_ignore=1" >/dev/null || true
    sysctl -w "net.ipv4.conf.${ifname}.arp_announce=2" >/dev/null || true
}

case "${IFACE:-}" in
EOF

    cat > "$down_tmp" <<'EOF'
#!/bin/bash
################################################################################
# Zelogx Multi-Project Secure Lab Setup
#
# Filename: mslsetup-vxlan-gw
# Purpose: Remove project gateway IP when a vnetpjXX interface is brought down
################################################################################

set -euo pipefail

case "${IFACE:-}" in
EOF

    for i in $(seq 1 "$NUM_PJ"); do
        idx=$(printf '%02d' "$i")
        iface="vnetpj${idx}"
        cidr_var="PJ${idx}_CIDR"
        gw_var="PJ${idx}_GW"
        cidr="${!cidr_var:-}"
        gw="${!gw_var:-}"

        if [[ -z "$cidr" || -z "$gw" ]]; then
            log_warn "Skipping $iface hook generation due to missing ${cidr_var} or ${gw_var}"
            continue
        fi

        if [[ "$cidr" != */* ]]; then
            log_warn "Skipping $iface hook generation due to invalid CIDR: $cidr"
            continue
        fi
        prefix="${cidr#*/}"

        printf '    %s) apply_arp_isolation %s; ip addr replace %s/%s dev %s || true ;;\n' "$iface" "$iface" "$gw" "$prefix" "$iface" >> "$up_tmp"
        printf '    %s) ip addr del %s/%s dev %s || true ;;\n' "$iface" "$gw" "$prefix" "$iface" >> "$down_tmp"
        valid_count=$((valid_count + 1))
    done

    if [[ -n "${VPNDMZ_CIDR:-}" && -n "${VPNDMZ_GW:-}" && "${VPNDMZ_CIDR}" == */* ]]; then
        prefix="${VPNDMZ_CIDR#*/}"
        printf '    vpndmzvn) apply_arp_isolation vpndmzvn; ip addr replace %s/%s dev vpndmzvn || true; ip route replace %s via %s dev vpndmzvn ;;\n' "$VPNDMZ_GW" "$prefix" "$VPN_POOL" "$PT_EG_IP" >> "$up_tmp"
        printf '    vpndmzvn) ip route del %s via %s dev vpndmzvn 2>/dev/null || true; ip addr del %s/%s dev vpndmzvn || true ;;\n' "$VPN_POOL" "$PT_EG_IP" "$VPNDMZ_GW" "$prefix" >> "$down_tmp"
        valid_count=$((valid_count + 1))
    else
        log_warn "Skipping vpndmzvn hook generation due to missing/invalid VPNDMZ_CIDR or VPNDMZ_GW"
    fi

    cat >> "$up_tmp" <<'EOF'
    *)
        exit 0
        ;;
esac

# User hook (not overwritten by MSL Setup). pmxcfs cannot hold the exec bit,
# so run it via bash. Failures and timeouts are logged and ignored.
GW_HOOK_LOCAL="/etc/pve/mslsetup/msl-gw-hook.local.sh"
if [[ -f "$GW_HOOK_LOCAL" ]]; then
    timeout 30 bash "$GW_HOOK_LOCAL" master "${IFACE:-}" \
        || logger -t mslsetup-vxlan-gw "msl-gw-hook.local.sh failed or timed out (ignored): action=master iface=${IFACE:-}"
fi

exit 0
EOF

    cat >> "$down_tmp" <<'EOF'
    *)
        exit 0
        ;;
esac

# User hook (not overwritten by MSL Setup). pmxcfs cannot hold the exec bit,
# so run it via bash. Failures and timeouts are logged and ignored.
GW_HOOK_LOCAL="/etc/pve/mslsetup/msl-gw-hook.local.sh"
if [[ -f "$GW_HOOK_LOCAL" ]]; then
    timeout 30 bash "$GW_HOOK_LOCAL" stop "${IFACE:-}" \
        || logger -t mslsetup-vxlan-gw "msl-gw-hook.local.sh failed or timed out (ignored): action=stop iface=${IFACE:-}"
fi

exit 0
EOF

    mv "$up_tmp" "$if_up_hook"
    mv "$down_tmp" "$if_down_hook"
    chmod 0755 "$if_up_hook" "$if_down_hook"

    ifreload -a

    if [[ "$valid_count" -gt 0 ]]; then
        log_info "Project gateway hooks configured successfully for $valid_count interfaces"
    else
        log_warn "Project gateway hooks created with no valid vnetpj entries"
    fi
}

################################################################################
# Function: remove_project_gateway_hooks
# Description: Remove vnetpj gateway hook scripts created by persist_project_gateway_hooks
# Main commands/functions used:
#   - rm: Delete hook scripts if present
################################################################################
remove_project_gateway_hooks() {
    local if_up_hook="/etc/network/if-up.d/mslsetup-vxlan-gw"
    local if_down_hook="/etc/network/if-down.d/mslsetup-vxlan-gw"

    rm -f "$if_up_hook" "$if_down_hook"
    log_info "vnetpj gateway hooks removed (if existed)"
}

################################################################################
# Function: check_vm_snapshot_exists
# Description: Check if VM snapshot exists using pvesh (Proxmox API)
#
# Parameters:
#   $1 - VM ID
#   $2 - Optional snapshot name (if not provided, looks for any snapshot)
#
# Returns: Outputs snapshot name if found (non-empty), exits with 0 if found, 1 if not
################################################################################
check_vm_snapshot_exists() {
    local vmid="$1"
    local snap_name="${2:-}"
    local node="$(hostname -s)"
    
    # Get snapshots list via pvesh
    local snapshots
    if ! snapshots=$(pvesh get /nodes/"${node}"/qemu/"$vmid"/snapshot --output=json 2>/dev/null); then
        return 1
    fi
    
    if [ -z "$snap_name" ]; then
        # Check if any snapshots exist (excluding "current")
        local latest_snap=$(echo "$snapshots" | jq -r '.[] | select(.name != "current") | .name' | tail -1 2>/dev/null)
        
        if [ -n "$latest_snap" ]; then
            echo "$latest_snap"
            return 0
        else
            return 1
        fi
    else
        # Check for specific snapshot
        if echo "$snapshots" | jq -e ".[] | select(.name == \"$snap_name\")" &>/dev/null; then
            echo "$snap_name"
            return 0
        else
            return 1
        fi
    fi
}

################################################################################
# Function: take_vm_snapshot
# Description: Create VM snapshot for retry capability
#
# Parameters:
#   $1 - VM ID
#   $2 - Snapshot name (default: msl-setup-<timestamp>)
#
# Main commands/functions used:
#   - qm: Proxmox VM snapshot management
################################################################################
take_vm_snapshot() {
    local vmid="$1"
    local snap_name="${2:-msl-setup-$(date +%s)}"
    
    log_info "Creating VM snapshot for retry capability..." -c
    log_info "  VM ID: ${vmid}" -c
    if qm snapshot "$vmid" "$snap_name" --description "MSL Setup checkpoint" 2>&1; then
        log_info "Snapshot created successfully: ${snap_name}" -c
        return 0
    else
        log_error "Failed to create VM snapshot"
        return 1
    fi
}

################################################################################
# Function: restore_from_vm_snapshot
# Description: Restores a VM from the specified snapshot checkpoint
#
# Parameters:
#   $1 - VM ID
#   $2 - Snapshot name
#
# Main commands/functions used:
#   - qm: Proxmox VM snapshot management
################################################################################
restore_from_vm_snapshot() {
    local vmid="$1"
    local snap_name="${2:-}"
    
    # Determine snapshot name - check via pvesh if not provided
    if [ -z "$snap_name" ]; then
        snap_name=$(check_vm_snapshot_exists "$vmid")
        if [ -z "$snap_name" ]; then
            log_error "No snapshot found for VM ${vmid}"
            return 1
        fi
    fi
    
    log_info "Restoring VM from snapshot..." -c
    log_info "  VM ID: ${vmid}" -c
    log_info "  Snapshot name: ${snap_name}" -c
    
    # Verify snapshot exists via pvesh API
    local node="$(hostname -s)"
    local snapshots_json
    snapshots_json=$(pvesh get /nodes/"${node}"/qemu/"$vmid"/snapshot --output=json 2>&1)
    local pvesh_rc=$?
    
    if [ $pvesh_rc -ne 0 ]; then
        log_error "Failed to list snapshots via pvesh (exit code: $pvesh_rc)"
        log_error "pvesh output: $snapshots_json"
        return 1
    fi
    
    # Check if snapshot exists in list
    if ! echo "$snapshots_json" | jq -e ".[] | select(.name == \"$snap_name\")" &>/dev/null; then
        log_error "Snapshot '${snap_name}' not found for VM ${vmid}"
        log_error "Available snapshots:"
        echo "$snapshots_json" | jq -r '.[] | "\(.name) (created: \(.snaptime))"' | while read -r snap_info; do
            log_error "  - $snap_info"
        done
        return 1
    fi
    
    # VM must be stopped before restore
    log_info "Stopping VM ${vmid}..."
    local vm_status
    vm_status=$(qm status "$vmid" 2>&1)
    log_info "Current VM status: $vm_status"
    
    if echo "$vm_status" | grep -q "running"; then
        log_info "VM is running, stopping it..."
        local stop_output
        stop_output=$(qm stop "$vmid" 2>&1)
        local stop_rc=$?
        if [ $stop_rc -ne 0 ]; then
            log_warn "qm stop returned exit code: $stop_rc"
            log_warn "qm stop output: $stop_output"
        fi
        sleep 3
    fi
    
    log_info "Performing rollback from snapshot: ${snap_name}" -c
    local rollback_output
    rollback_output=$(qm rollback "$vmid" "$snap_name" 2>&1)
    local rollback_rc=$?
    
    if [ $rollback_rc -eq 0 ]; then
        log_info "Snapshot rollback completed successfully" -c
        log_info "Rollback output: $rollback_output"
        
        # Start VM after rollback
        log_info "Starting VM ${vmid}..."
        local start_output
        start_output=$(qm start "$vmid" 2>&1)
        local start_rc=$?
        if [ $start_rc -eq 0 ]; then
            log_info "VM started successfully"
            sleep 3
        else
            log_error "Failed to start VM after rollback (exit code: $start_rc)"
            log_error "Start output: $start_output"
            return 1
        fi
        return 0
    else
        log_error "Rollback failed with exit code: $rollback_rc"
        log_error "Rollback output: $rollback_output"
        return 1
    fi
}

log_info "Common library loaded successfully"