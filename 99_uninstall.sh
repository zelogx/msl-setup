#!/bin/bash
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: 99_uninstall.sh
# Purpose: Uninstall MSL setup by destroying Pritunl VM and restoring network config
#
# Main functions/commands used:
#   - 0301_setupSelfCarePortal.sh --restore: Remove RBAC (Corporate edition only)
#   - 0201_createPritunlVM.sh --destroy: Remove Pritunl VM
#   - 0211_createNetBirdCT.sh --destroy: Save the NetBird data to
#     nb_data_backup/ and remove the CT (VPN_TYPE=netbird)
#   - 0103_clusterSetup.sh --restore: Remove cluster (keepalived/VXLAN peers) setup
#   - 0102_setupNetwork.sh --restore: Restore network configuration, remove msldhcp
#   - remove_network_diagram: Remove the SVG and node notes block created by 00
#
# Dependencies:
#   - lib/common.sh: Common utility functions
#   - lib/messages_*.sh: Localized messages
#   - 0201_createPritunlVM.sh: VM management script
#   - 0102_setupNetwork.sh: Network configuration script
#
# Usage:
#   ./99_uninstall.sh [en|jp]
#
# Notes:
#   - Requires user confirmation before proceeding (default: No)
#   - Destroys Pritunl VM first, then restores network configuration
#   - Logs all operations for audit trail
#   - nb_data_backup/ and nb_cert_backup/ are kept (a later install with the
#     same settings restores them); where they are and how to delete them is
#     shown at the end (REVIEW_NOTES F-64)
################################################################################

set -euo pipefail

# Determine script directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# ============================================================================
# Argument Parsing and Language Setup
# ============================================================================

# Default to English
MSL_LANG="${1:-en}"

# Validate argument
case "$MSL_LANG" in
    en|jp)
        ;;
    *)
        echo "Usage: $0 [en|jp]"
        echo ""
        echo "Arguments:"
        echo "  en    English output (default)"
        echo "  jp    Japanese output"
        exit 1
        ;;
esac

export MSL_LANG

# ============================================================================
# Load Libraries
# ============================================================================

# Load common functions
if [ ! -f "lib/common.sh" ]; then
    echo "ERROR: lib/common.sh not found"
    exit 1
fi
source lib/common.sh

################################################################################
# Function: remove_network_diagram
# Description: Remove the network diagram installed by 00_configNetwork.sh:
#              the SVG under /usr/share/pve-manager/images and the
#              "MSL Setup - Network Diagram" block appended to this node's
#              notes (same block boundaries as 00 uses when replacing it).
#
# Main commands/functions used:
#   - pvesh get/set: Read and update node notes
#   - awk: Cut the block and trailing "---" separators
################################################################################
remove_network_diagram() {
    local node notes new_notes
    rm -f /usr/share/pve-manager/images/msl-setup-network-diagram.svg

    node="$(hostname)"
    notes="$(pvesh get "/nodes/${node}/config" --output-format json | jq -r '.description // ""')" || return 1
    if ! grep -q 'MSL Setup - Network Diagram' <<< "$notes"; then
        log_info "No MSL network diagram block in notes of node ${node}"
        return 0
    fi

    new_notes="$(awk '/MSL Setup - Network Diagram/ {exit} {a[n++]=$0}
        END {while (n > 0 && a[n-1] ~ /^[ \t]*---[ \t]*$/) n--; for (i = 0; i < n; i++) print a[i]}' <<< "$notes")"
    if [[ -z "${new_notes//[[:space:]]/}" ]]; then
        pvesh set "/nodes/${node}/config" --delete description >/dev/null || return 1
    else
        pvesh set "/nodes/${node}/config" --description "$new_notes" >/dev/null || return 1
    fi
    log_info "Removed MSL network diagram block from notes of node ${node}"
}

# Load messages
if [ "$MSL_LANG" = "jp" ]; then
    if [ ! -f "lib/messages_jp.sh" ]; then
        die "lib/messages_jp.sh not found"
    fi
    source lib/messages_jp.sh
else
    if [ ! -f "lib/messages_en.sh" ]; then
        die "lib/messages_en.sh not found"
    fi
    source lib/messages_en.sh
fi
source lib/router_prompt.sh

msl_show_version

# Refuse an install of an older version before asking (no backward
# compatibility: it must be uninstalled with the version used for it)
msl_require_current_install

# Type of the VPN server made by 02 (Step 2): the record (lib/common.sh
# vpn_record_read; a broken record stops here, before the confirmation)
VPN_SERVER_TYPE="pritunl"
if vpn_record_read; then
    VPN_SERVER_TYPE="$VPN_RECORD_TYPE"
    # It must be on this node (pct / qm see this node only; REVIEW_NOTES
    # F-37): checked before the confirmation, nothing changed
    vpn_server_require_local "$VPN_RECORD_VMID" "$VPN_RECORD_TYPE"
fi

# ============================================================================
# Logging Setup
# ============================================================================

setup_logging "99_uninstall"

################################################################################
# Function: netbird_backup_dirs
# Description: Print the directories with the saved NetBird data (0211) and
#              certificate (0212) that exist, one per line
################################################################################
netbird_backup_dirs() {
    local dir
    for dir in "$MSL_NB_DATA_BACKUP_DIR" "${SCRIPT_DIR}/nb_cert_backup"; do
        [[ -d "$dir" ]] && echo "$dir"
    done
    return 0
}

################################################################################
# Function: print_netbird_backups
# Description: Where the kept NetBird backups are, that they hold secrets, and
#              how to delete them (nothing if there are none). The user deletes
#              them or the installation directory (REVIEW_NOTES F-64).
################################################################################
print_netbird_backups() {
    local -a dirs
    mapfile -t dirs < <(netbird_backup_dirs)
    (( ${#dirs[@]} > 0 )) || return 0
    echo "$MSG_UNINSTALL_NB_KEPT"
    printf '  %s/\n' "${dirs[@]}"
    msg_printf UNINSTALL_NB_DELETE "$(printf ' %q' "${dirs[@]}")" "$(printf ' %q' "$SCRIPT_DIR")"
    echo ""
    log_info "Kept NetBird backups: ${dirs[*]}"
}

# ============================================================================
# Main Execution
# ============================================================================

log_info "========================================="
log_info "MSL Setup Uninstall"
log_info "Language: $MSL_LANG"
log_info "========================================="

echo ""
echo "========================================="
echo "$MSG_UNINSTALL_TITLE"
echo "========================================="
echo ""
echo "$MSG_UNINSTALL_PREREQ_TITLE"
echo ""
echo "$MSG_UNINSTALL_PREREQ_WARN"
echo "$MSG_UNINSTALL_PREREQ_WARN2"
echo ""
echo "$MSG_UNINSTALL_PREREQ_ITEM1"
echo "$MSG_UNINSTALL_PREREQ_ITEM2"
echo ""
echo "========================================="
echo ""
echo "$MSG_UNINSTALL_WARNING"
echo "$MSG_UNINSTALL_ITEM1"
echo "$MSG_UNINSTALL_ITEM2"
echo "$MSG_UNINSTALL_ITEM3"
echo "$MSG_UNINSTALL_ITEM4"
echo ""
echo "$MSG_UNINSTALL_KEPT"
echo "$MSG_UNINSTALL_KEPT_HOOK"
if [[ "$VPN_SERVER_TYPE" == "netbird" || -n "$(netbird_backup_dirs)" ]]; then
    echo "$MSG_UNINSTALL_KEPT_NETBIRD"
fi
echo ""

# Confirmation prompt
read -p "$MSG_UNINSTALL_CONFIRM " -r response
echo ""

# Default to No if empty response
response="${response:-n}"

# Check response (accept y/Y/yes/YES)
if [[ ! "$response" =~ ^[Yy]([Ee][Ss])?$ ]]; then
    echo "$MSG_UNINSTALL_CANCELLED"
    log_info "Uninstall cancelled by user"
    exit 0
fi

# User confirmed - proceed with uninstall
log_info "User confirmed uninstall. Starting process..."

# Values for the router guidance, read before 0102 --restore deletes the backup
router_prompt_save_cleanup_values "$MSL_SDN_BACKUP_ENV"
echo "$MSG_UNINSTALL_STARTING"
echo ""

# ============================================================================
# Step 1: Delete RBAC Configurations (if applicable)
# ============================================================================

echo "$MSG_UNINSTALL_STEP1"
log_info "Step 1: Deleting RBAC Configurations (if applicable)..."

if [ ! -f "0301_setupSelfCarePortal.sh" ]; then
    log_warn "0301_setupSelfCarePortal.sh not found"
    echo "$MSG_ASSUMING_NO_RBAC_OR_NO_CORPORATE_EDITION"
    log_info "Skipping RBAC deletion step"
else
    if ! bash 0301_setupSelfCarePortal.sh "$MSL_LANG" --restore; then
        log_error "Failed to delete RBAC configurations"
        echo "$MSG_UNINSTALL_FAILED"
        die "RBAC deletion failed. Check logs for details."
    fi
    log_info "RBAC deletion completed"
fi
echo ""

# ============================================================================
# Step 2: Destroy Pritunl VM
# ============================================================================

echo "$MSG_UNINSTALL_STEP2"
log_info "Step 2: Destroying the VPN server (${VPN_SERVER_TYPE})..."
case "$VPN_SERVER_TYPE" in
    pritunl)
        if [ ! -f "0201_createPritunlVM.sh" ]; then
            log_error "0201_createPritunlVM.sh not found"
            echo "$MSG_UNINSTALL_FAILED"
            die "Required script not found: 0201_createPritunlVM.sh"
        fi
        if ! bash 0201_createPritunlVM.sh "$MSL_LANG" --destroy; then
            log_error "Failed to destroy Pritunl VM"
            echo "$MSG_UNINSTALL_FAILED"
            die "VM destruction failed. Check logs for details."
        fi
        ;;
    netbird)
        if [ ! -f "0211_createNetBirdCT.sh" ]; then
            log_error "0211_createNetBirdCT.sh not found"
            echo "$MSG_UNINSTALL_FAILED"
            die "Required script not found: 0211_createNetBirdCT.sh"
        fi
        # Saves the NetBird data first; stops without removing the CT on an error
        if ! bash 0211_createNetBirdCT.sh "$MSL_LANG" --destroy; then
            log_error "Failed to destroy the NetBird CT"
            echo "$MSG_UNINSTALL_FAILED"
            die "CT destruction failed. Check logs for details."
        fi
        ;;
esac

log_info "VPN server destruction completed"
echo ""

# ============================================================================
# Step 3: Restore Cluster Configuration
# ============================================================================

echo "$MSG_UNINSTALL_STEP3"
log_info "Step 3: Restoring cluster configuration..."

if [ ! -f "0103_clusterSetup.sh" ]; then
    log_error "0103_clusterSetup.sh not found"
    echo "$MSG_UNINSTALL_FAILED"
    die "Required script not found: 0103_clusterSetup.sh"
fi

if ! bash 0103_clusterSetup.sh "$MSL_LANG" --restore; then
    log_error "Failed to restore cluster configuration"
    echo "$MSG_UNINSTALL_FAILED"
    die "Cluster restoration failed."
fi

log_info "Cluster configuration restoration completed"
echo ""

# ============================================================================
# Step 4: Restore Network Configuration
# ============================================================================

echo "$MSG_UNINSTALL_STEP4"
log_info "Step 4: Restoring network configuration..."

if [ ! -f "0102_setupNetwork.sh" ]; then
    log_error "0102_setupNetwork.sh not found"
    echo "$MSG_UNINSTALL_FAILED"
    die "Required script not found: 0102_setupNetwork.sh"
fi

if ! bash 0102_setupNetwork.sh "$MSL_LANG" --restore; then
    log_error "Failed to restore network configuration"
    echo "$MSG_UNINSTALL_FAILED"
    die "Network restoration failed. Check logs for details."
fi

log_info "Network configuration restoration completed"
# echo ""

# # ============================================================================
# # Step 4: Restore Quota Configuration
# # ============================================================================

# echo "$MSG_UNINSTALL_STEP4"
# log_info "Step 4: Restoring quota enforcement settings..."

# if [ -f "0302_quotaSetup.sh" ]; then
#     if bash 0302_quotaSetup.sh "$MSL_LANG" --restore; then
#         log_info "Quota enforcement restore completed"
#     else
#         log_warn "Quota enforcement restore encountered errors (non-fatal)"
#         echo "$MSG_QUOTA_UNINSTALL_WARN"
#     fi
# else
#     log_info "0302_quotaSetup.sh not found; skipping quota restore"
#     echo "$MSG_QUOTA_UNINSTALL_SKIPPED"
# fi
echo ""

# ============================================================================
# Step 5: Remove Network Diagram (created by 00_configNetwork.sh)
# ============================================================================

echo "$MSG_UNINSTALL_STEP5"
log_info "Step 5: Removing network diagram..."
remove_network_diagram || log_warn "Failed to remove network diagram from node notes (non-fatal)"
echo ""

# ============================================================================
# Completion
# ============================================================================

log_info "========================================="
log_info "MSL Setup Uninstall Completed"
log_info "========================================="

echo "========================================="
echo "$MSG_UNINSTALL_COMPLETE"
echo "========================================="

# The static route and port forwards on the router are no longer needed
prompt_router_cleanup
echo ""

print_netbird_backups
log_info "Uninstall process completed successfully"
exit 0
