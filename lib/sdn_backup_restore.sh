#!/bin/bash
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: sdn_backup_restore.sh
# Purpose: Encapsulate SDN backup and restore (initial backup of firewall
#          options and .env, restore = delete what 0102 installed in the
#          reverse order of the install, state logging)
#
# Main functions/commands used:
#   - pvesh: Query and mutate Proxmox SDN & firewall config
#   - jq: Parse JSON (for data extraction only, not formatting)
#   - ip route: Show / delete kernel routes
#
# Dependencies:
#   - pvesh, jq, iproute2, bash
#
# Usage:
#   source lib/sdn_backup_restore.sh
#   msl_perform_backup / msl_update_backup_env / msl_restore_to_backup
#   (called from 0102_setupNetwork.sh)
#
# Notes:
#   - Relies on global variables: backup_dir, backup_complete_flag,
#     backup_env_file, MSG_* localization strings, log_info/log_warn/log_error.
#   - The backup holds only the pre-MSL firewall options (datacenter / host)
#     and the .env used for the install. The restore reads that .env (not
#     ./.env), so it removes what was installed even if ./.env was edited.
################################################################################

# Comments of datacenter firewall rules created by 0102_setupNetwork.sh.
# The restore first deletes the rules by their exact comments in the reverse
# order of creation (built from the backup .env, see
# _msl_0102_rule_comments_reverse), then deletes any rule still matching these
# patterns (e.g. created with other NUM_PJ / DNS_IP values).
# Rules are identified only by comment: positions change when users edit the
# rules, so they are never used to decide what or in which order to delete
# (a position is used only as the address of the delete, looked up just before).
# Rules owned by mslcm (VXLAN/VRRP) and 0301 (Selfcare) are intentionally excluded.
# Operational rule: comments starting with "MSLSetup" are managed by MSL Setup;
# users must not edit them or reuse them for their own rules.
MSL_0102_RULE_COMMENT_REGEXES=(
    '^MSLSetup ICMP Prtn MAINLAN ANY$'
    '^MSLSetup ICMP Prtn DEVPJS$'
    '^MSLSetup ICMP Prtn VPNDMZ GW$'
    '^MSLSetup Allow intra-vnet PJ[0-9]{2}$'
    '^MSLSetup Allow DNS (UDP|TCP) to .+$'
    '^MSLSetup Drop devpjs to all private networks$'
    '^MSLSetup Disallow internet access for PJ[0-9]{2}$'
    '^MSLSetup Allow https from external network to DC$'
    '^MSLSetup Allow ssh from external network to DC$'
    '^MSLSetup Allow Spice from external network to DC$'
)

# IPSets created by 0102, in the reverse order of creation. Deleted by name
# with all entries (the names are reserved for MSL Setup).
MSL_0102_IPSETS_REVERSE=(all_private_ip vpn_guest_pool mainlan devpjs)

# Names of the SDN zones / VNets and firewall IPSets that MSL Setup creates
# (vxlan_peers is created by mslcm). 0102 uses them to refuse the first install
# when the names are already in use.
MSL_ZONE_NAME_REGEX='^(vpndmz|devpj[0-9]{2})$'
MSL_VNET_NAME_REGEX='^(vpndmzvn|vnetpj[0-9]{2})$'
MSL_IPSET_NAME_REGEX='^(devpjs|mainlan|vpn_guest_pool|all_private_ip|vxlan_peers)$'

################################################################################
# Function: _dump_sdn_state
# Description: Dump live SDN/firewall/route state to the log
# Main commands/functions used:
#   - pvesh get ... : Retrieve live config
#   - ip route show : Kernel routes
################################################################################
_dump_sdn_state() {
    local label_prefix="$1"  # e.g., "Current (live)" or "Final"
    local vnets ipsets v n

    log_info "${label_prefix} SDN Zones:"
    pvesh get /cluster/sdn/zones --output-format json 2>/dev/null | while IFS= read -r l; do log_info "  $l"; done || true
    log_info "${label_prefix} SDN VNets:"
    pvesh get /cluster/sdn/vnets --output-format json 2>/dev/null | while IFS= read -r l; do log_info "  $l"; done || true
    vnets=$(pvesh get /cluster/sdn/vnets --output-format json 2>/dev/null | jq -r '.[].vnet' || echo "")
    for v in $vnets; do
        log_info "${label_prefix} SDN Subnets for VNet $v:"
        pvesh get "/cluster/sdn/vnets/$v/subnets" --output-format json 2>/dev/null | while IFS= read -r l; do log_info "  $l"; done || true
    done
    log_info "${label_prefix} Firewall IPSets:"
    pvesh get /cluster/firewall/ipset --output-format json 2>/dev/null | while IFS= read -r l; do log_info "  $l"; done || true
    ipsets=$(pvesh get /cluster/firewall/ipset --output-format json 2>/dev/null | jq -r '.[].name' || echo "")
    for n in $ipsets; do
        log_info "${label_prefix} entries for IPSet $n:"
        pvesh get "/cluster/firewall/ipset/$n" --output-format json 2>/dev/null | while IFS= read -r l; do log_info "  $l"; done || true
    done
    log_info "${label_prefix} Firewall Options:"
    pvesh get /cluster/firewall/options --output-format json 2>/dev/null | while IFS= read -r l; do log_info "  $l"; done || true
    log_info "${label_prefix} Datacenter Firewall Rules:"
    pvesh get "/cluster/firewall/rules" --output-format json 2>/dev/null | while IFS= read -r l; do log_info "  $l"; done || true
    log_info "${label_prefix} kernel routes:"
    ip route show 2>/dev/null | while IFS= read -r l; do log_info "  $l"; done || true
}

################################################################################
# Function: _pvesh_delete_logged
# Description: Delete a pvesh resource (extra pvesh options may follow the
#              path) and log stderr/rc on failure
################################################################################
_pvesh_delete_logged() {
    local desc="$1"
    local path="$2"
    shift 2
    local output rc=0
    # Capture rc explicitly: a bare failing assignment would trigger set -e
    # before the error could be logged.
    output=$(pvesh delete "$path" "$@" 2>&1) || rc=$?
    if [[ $rc -ne 0 ]]; then
        log_error "Failed to delete ${desc} (path=${path}, rc=${rc}): ${output}"
        echo "[ERROR] Failed to delete ${desc} (path=${path}, rc=${rc}): ${output}" >&2
    fi
    return $rc
}

################################################################################
# Function: _route_del_logged
# Description: Delete a route (ip route del <args...>) and log stderr/rc on failure
################################################################################
_route_del_logged() {
    local desc="$1"
    shift
    local output rc=0
    # Capture rc explicitly: a bare failing assignment would trigger set -e
    # before the error could be logged.
    output=$(ip route del "$@" 2>&1) || rc=$?
    if [[ $rc -ne 0 ]]; then
        log_error "Failed to delete ${desc} ($*, rc=${rc}): ${output}"
        echo "[ERROR] Failed to delete ${desc} ($*, rc=${rc}): ${output}" >&2
    fi
    return $rc
}

################################################################################
# Function: _msl_find_dc_rule
# Description: Print "<pos> <digest>" of the first datacenter firewall rule
#              whose comment equals (mode "exact") or matches the ERE (mode
#              "regex") the given value. Returns 1 if none, 2 if the rules
#              cannot be read.
# Main commands/functions used:
#   - pvesh get: Retrieve datacenter firewall rules
#   - jq: Extract pos/digest/comment
################################################################################
_msl_find_dc_rule() {
    local mode="$1"
    local value="$2"
    local rules_json rule_obj comment
    rules_json=$(pvesh get "/cluster/firewall/rules" --output-format json) || return 2
    while IFS= read -r rule_obj; do
        comment=$(jq -r '.comment' <<< "$rule_obj")
        if [[ "$mode" == "exact" && "$comment" == "$value" ]] \
                || [[ "$mode" == "regex" && "$comment" =~ $value ]]; then
            jq -r '"\(.pos) \(.digest)"' <<< "$rule_obj"
            return 0
        fi
    done < <(jq -c '.[] | {pos, digest, comment:(.comment // "")}' <<< "$rules_json")
    return 1
}

################################################################################
# Function: msl_delete_dc_rules_where
# Description: Delete all datacenter firewall rules whose comment equals
#              (mode "exact") or matches the ERE (mode "regex") the given value,
#              one at a time: look the rule up by comment, delete it at its
#              current position with the digest of that listing (Proxmox
#              refuses the delete if the rules changed in between), repeat.
#              Returns non-zero on the first failure.
# Main commands/functions used:
#   - _msl_find_dc_rule: Find the rule by comment
#   - _pvesh_delete_logged: Delete rule with error logging
################################################################################
msl_delete_dc_rules_where() {
    local mode="$1"
    local value="$2"
    local found rc pos digest count=0
    while true; do
        rc=0
        found=$(_msl_find_dc_rule "$mode" "$value") || rc=$?
        (( rc == 1 )) && return 0
        if (( rc != 0 )); then
            log_error "Failed to read datacenter firewall rules"
            return 1
        fi
        read -r pos digest <<< "$found"
        log_info "Deleting managed datacenter firewall rule at position $pos (${mode}: ${value})"
        _pvesh_delete_logged "managed datacenter firewall rule (${value}) at position $pos" \
            "/cluster/firewall/rules/$pos" -digest "$digest" || return 1
        echo -n "."
        count=$((count + 1))
        if (( count > 500 )); then
            log_error "Too many datacenter firewall rules deleted for ${value}; stopping"
            return 1
        fi
    done
}

################################################################################
# Function: msl_delete_dc_rules_matching
# Description: Delete all datacenter firewall rules whose comment matches the
#              given ERE (see msl_delete_dc_rules_where)
################################################################################
msl_delete_dc_rules_matching() {
    msl_delete_dc_rules_where regex "$1"
}

################################################################################
# Function: msl_perform_backup
# Description: Take the initial backup before MSL Setup changes anything: the
#              datacenter / host firewall options (restored at uninstall) and
#              the .env used for the install. The completion flag is created
#              last, so an interrupted backup is taken again on the next run.
# Main commands/functions used:
#   - pvesh get: Firewall options
#   - cp: Copy ./.env into the backup
################################################################################
msl_perform_backup() {
    local node_name
    node_name=$(hostname)

    log_info "$MSG_SDN_BACKUP_START"
    log_info "==== INITIAL STATE (BEFORE BACKUP) ===="
    _dump_sdn_state "Initial (live)"

    pvesh get /cluster/firewall/options --output-format json > "$backup_dir/firewall_options_initial.json" 2>/dev/null \
        || echo '{}' > "$backup_dir/firewall_options_initial.json"
    log_info "Firewall Options JSON:"; while IFS= read -r l; do log_info "  $l"; done < "$backup_dir/firewall_options_initial.json"

    pvesh get "/nodes/${node_name}/firewall/options" --output-format json > "$backup_dir/host_firewall_options_initial.json" 2>/dev/null \
        || echo '{}' > "$backup_dir/host_firewall_options_initial.json"
    log_info "Host Firewall Options JSON (node: $node_name):"; while IFS= read -r l; do log_info "  $l"; done < "$backup_dir/host_firewall_options_initial.json"

    cp -f .env "$backup_env_file" || die "Failed to copy .env to ${backup_env_file}"
    log_info "Saved .env for restore: ${backup_env_file}"

    touch "$backup_complete_flag"
    log_info "Backup complete: $backup_dir"
    log_info "==== END INITIAL STATE ===="
}

################################################################################
# Function: msl_update_backup_env
# Description: Replace the .env in the backup with ./.env before (re)installing,
#              so that the next restore removes what this run creates even if
#              the run fails halfway. The firewall options backup is kept (it
#              holds the pre-MSL values).
# Main commands/functions used:
#   - cp: Copy ./.env into the backup
################################################################################
msl_update_backup_env() {
    cp -f .env "$backup_env_file" || die "Failed to copy .env to ${backup_env_file}"
    log_info "Replaced .env in the backup with ./.env: ${backup_env_file}"
}

################################################################################
# Function: _msl_0102_rule_comments_reverse
# Description: Print the comments of the datacenter firewall rules that 0102
#              creates, in the reverse order of creation, for NUM_PJ / DNS_IP1 /
#              DNS_IP2 of the backup .env (rules that 0102 skipped, e.g. DNS of
#              a public IP or the access rules, are simply not found).
################################################################################
_msl_0102_rule_comments_reverse() {
    local i idx dns
    printf '%s\n' "MSLSetup ICMP Prtn MAINLAN ANY" "MSLSetup ICMP Prtn DEVPJS" "MSLSetup ICMP Prtn VPNDMZ GW"
    for ((i = 1; i <= NUM_PJ; i++)); do
        printf 'MSLSetup Allow intra-vnet PJ%02d\n' "$i"
    done
    for dns in "${DNS_IP2:-}" "${DNS_IP1:-}"; do
        [[ -n "$dns" ]] || continue
        printf '%s\n' "MSLSetup Allow DNS TCP to $dns" "MSLSetup Allow DNS UDP to $dns"
    done
    printf '%s\n' "MSLSetup Drop devpjs to all private networks"
    for ((i = 1; i <= NUM_PJ; i++)); do
        idx=$(printf '%02d' "$i")
        printf '%s\n' "MSLSetup Disallow internet access for PJ${idx}"
    done
    printf '%s\n' "MSLSetup Allow https from external network to DC" \
        "MSLSetup Allow ssh from external network to DC" \
        "MSLSetup Allow Spice from external network to DC"
}

################################################################################
# Function: _msl_restore_fw_options
# Description: Set firewall options back to the backed-up values. A failure is
#              reported and ignored: the user cannot fix it from the scripts,
#              and the rest of the restore does not depend on it.
# Main commands/functions used:
#   - pvesh set: Firewall options
#   - jq: Read backup JSON
################################################################################
_msl_restore_fw_options() {
    local node_name host_enable host_nft dc_enable
    node_name=$(hostname)

    echo -n "Restoring host firewall options.."
    if [[ -f "$backup_dir/host_firewall_options_initial.json" ]]; then
        host_enable=$(jq -r '.enable // 0' "$backup_dir/host_firewall_options_initial.json" 2>/dev/null || echo 0)
        host_nft=$(jq -r '.nftables // 0' "$backup_dir/host_firewall_options_initial.json" 2>/dev/null || echo 0)
        log_info "Restoring host firewall options on ${node_name}: enable=$host_enable nftables=$host_nft"
        if pvesh_logged "restore host firewall options on ${node_name}" set "/nodes/${node_name}/firewall/options" -enable "$host_enable" -nftables "$host_nft"; then
            echo " [OK]"
        else
            echo " [WARN]"
            msg_printf SDN_HOST_FW_OPTIONS_RESTORE_FAILED "$node_name" "enable=$host_enable, nftables=$host_nft"
        fi
    else
        log_warn "No host_firewall_options_initial.json found; leaving current host firewall options unchanged"
        echo " [SKIP]"
    fi

    echo -n "Restoring DC firewall options...."
    if [[ -f "$backup_dir/firewall_options_initial.json" ]]; then
        dc_enable=$(jq -r '.enable // 0' "$backup_dir/firewall_options_initial.json" 2>/dev/null || echo 0)
        log_info "Restoring datacenter firewall options: enable=$dc_enable"
        if pvesh_logged "restore datacenter firewall options" set /cluster/firewall/options -enable "$dc_enable"; then
            echo " [OK]"
        else
            echo " [WARN]"
            msg_printf SDN_DC_FW_OPTIONS_RESTORE_FAILED "enable=$dc_enable"
        fi
    else
        log_warn "No firewall_options_initial.json found; leaving current datacenter firewall options unchanged"
        echo " [SKIP]"
    fi
}

################################################################################
# Function: _msl_restore_steps
# Description: Delete what 0102 installed, in the reverse order of the install
#              (msldhcp is removed by the caller beforehand, --restore only).
#              Uses the variables of the backup .env (sourced by the caller).
#              Objects that do not exist are skipped, so a failed restore can
#              be run again. Any delete failure stops the restore (the backup
#              is kept for the next run).
#                1. GW hooks and the VPN pool route added by the hook
#                2. Datacenter firewall rules (reverse order of creation,
#                   by comment; then leftovers by pattern)
#                3. Host, then datacenter firewall options (back to pre-MSL)
#                4. IPSets (with all entries)
#                5. Subnets (dhcp-range first): vnetpjNN (NN descending), vpndmzvn
#                6. VNets: vnetpjNN (NN descending), vpndmzvn
#                7. Zones: devpjNN (NN descending), vpndmz last
#                8. SDN apply
# Main commands/functions used:
#   - pvesh get/set/delete: SDN and firewall objects
#   - ip route: VPN pool route
################################################################################
_msl_restore_steps() {
    local i idx re vnet cidr_var cidr subnet_id name entries entry
    local vnets zones ipsets subnets_json
    local -a vnet_order zone_order

    [[ "${NUM_PJ:-}" =~ ^[0-9]+$ ]] || die "NUM_PJ is missing or invalid in ${backup_env_file}"

    vnet_order=()
    zone_order=()
    for ((i = NUM_PJ; i >= 1; i--)); do
        idx=$(printf '%02d' "$i")
        vnet_order+=("vnetpj${idx}")
        zone_order+=("devpj${idx}")
    done
    vnet_order+=("vpndmzvn")
    zone_order+=("vpndmz")

    # 1. GW hooks and the VPN pool route (added by the vpndmzvn if-up hook)
    echo -n "Removing GW hooks and VPN route.."
    remove_project_gateway_hooks
    if [[ -n "${VPN_POOL:-}" && -n "${PT_EG_IP:-}" ]] \
            && ip route show to "$VPN_POOL" via "$PT_EG_IP" 2>/dev/null | grep -q .; then
        log_info "Deleting VPN pool route: $VPN_POOL via $PT_EG_IP"
        _route_del_logged "VPN pool route" "$VPN_POOL" via "$PT_EG_IP" \
            || die "Failed to delete VPN pool route. See log: ${LOG_FILE}"
    else
        log_info "No VPN pool route (${VPN_POOL:-} via ${PT_EG_IP:-}) to delete"
    fi
    echo " [OK]"

    # 2. Datacenter firewall rules
    log_info "Deleting managed datacenter firewall rules by comment pattern"
    echo -n "Deleting managed DC FW rules....."
    local comment
    while IFS= read -r comment; do
        msl_delete_dc_rules_where exact "$comment" \
            || die "Failed to delete datacenter firewall rule (${comment}). See log: ${LOG_FILE}"
    done < <(_msl_0102_rule_comments_reverse)
    # Leftovers created with other NUM_PJ / DNS_IP values
    for re in "${MSL_0102_RULE_COMMENT_REGEXES[@]}"; do
        msl_delete_dc_rules_matching "$re" \
            || die "Failed to delete datacenter firewall rules (${re}). See log: ${LOG_FILE}"
    done
    echo " [OK]"

    # 3. Firewall options (after the rules: the install enables them first)
    log_info "$MSG_SDN_FW_RESTORE"
    _msl_restore_fw_options

    # 4. IPSets
    echo -n "Deleting MSL IPSets.............."
    ipsets=$(pvesh get /cluster/firewall/ipset --output-format json | jq -r '.[].name') \
        || die "Failed to list firewall IPSets. See log: ${LOG_FILE}"
    for name in "${MSL_0102_IPSETS_REVERSE[@]}"; do
        grep -Fxq "$name" <<< "$ipsets" || { log_info "IPSet $name does not exist; skipping"; continue; }
        entries=$(pvesh get "/cluster/firewall/ipset/$name" --output-format json | jq -r '.[].cidr') \
            || die "Failed to list entries of IPSet $name. See log: ${LOG_FILE}"
        for entry in $entries; do
            log_info "Deleting IPSet entry: $name/$entry"
            _pvesh_delete_logged "IPSet entry $name/$entry" "/cluster/firewall/ipset/$name/$entry" \
                || die "Failed to delete IPSet entry $name/$entry. See log: ${LOG_FILE}"
        done
        log_info "Deleting IPSet: $name"
        _pvesh_delete_logged "IPSet $name" "/cluster/firewall/ipset/$name" \
            || die "Failed to delete IPSet $name. See log: ${LOG_FILE}"
        echo -n "."
    done
    echo " [OK]"

    # 5. Subnets (found by the CIDR in the backup .env)
    echo -n "Deleting MSL subnets............."
    vnets=$(pvesh get /cluster/sdn/vnets --output-format json | jq -r '.[].vnet') \
        || die "Failed to list SDN VNets. See log: ${LOG_FILE}"
    for vnet in "${vnet_order[@]}"; do
        if [[ "$vnet" == "vpndmzvn" ]]; then
            cidr_var="VPNDMZ_CIDR"
        else
            cidr_var="PJ${vnet#vnetpj}_CIDR"
        fi
        cidr="${!cidr_var:-}"
        if [[ -z "$cidr" ]]; then
            log_warn "${cidr_var} is not set in ${backup_env_file}; skipping subnet of ${vnet}"
            continue
        fi
        grep -Fxq "$vnet" <<< "$vnets" || { log_info "VNet $vnet does not exist; skipping subnet $cidr"; continue; }
        subnets_json=$(pvesh get "/cluster/sdn/vnets/${vnet}/subnets" --output-format json) \
            || die "Failed to list subnets of ${vnet}. See log: ${LOG_FILE}"
        subnet_id=$(jq -r --arg cidr "$cidr" '.[] | select(.cidr == $cidr) | .subnet' <<< "$subnets_json" | head -n1)
        [[ -n "$subnet_id" ]] || { log_info "Subnet $cidr does not exist on $vnet; skipping"; continue; }
        if [[ "$vnet" != "vpndmzvn" ]]; then
            if pvesh_logged "clear dhcp-range on ${vnet}/${cidr}" set "/cluster/sdn/vnets/${vnet}/subnets/${subnet_id}" -delete dhcp-range; then
                log_info "Cleared dhcp-range on ${vnet}/${cidr}"
            else
                log_warn "Failed to clear dhcp-range on ${vnet}/${cidr}; continuing"
            fi
        fi
        log_info "Deleting subnet: $cidr (vnet: $vnet, id: $subnet_id)"
        _pvesh_delete_logged "SDN subnet $cidr (vnet: $vnet)" "/cluster/sdn/vnets/${vnet}/subnets/${subnet_id}" \
            || die "Failed to delete subnet $cidr of $vnet. See log: ${LOG_FILE}"
        echo -n "."
    done
    echo " [OK]"

    # 6. VNets
    echo -n "Deleting MSL VNets..............."
    for vnet in "${vnet_order[@]}"; do
        grep -Fxq "$vnet" <<< "$vnets" || { log_info "VNet $vnet does not exist; skipping"; continue; }
        log_info "Deleting VNet: $vnet"
        _pvesh_delete_logged "SDN VNet $vnet" "/cluster/sdn/vnets/$vnet" \
            || die "Failed to delete VNet $vnet. See log: ${LOG_FILE}"
        echo -n "."
    done
    echo " [OK]"

    # 7. Zones (vpndmz last: it is the first zone the install creates)
    echo -n "Deleting MSL zones..............."
    zones=$(pvesh get /cluster/sdn/zones --output-format json | jq -r '.[].zone') \
        || die "Failed to list SDN zones. See log: ${LOG_FILE}"
    for name in "${zone_order[@]}"; do
        grep -Fxq "$name" <<< "$zones" || { log_info "Zone $name does not exist; skipping"; continue; }
        log_info "Deleting zone: $name"
        _pvesh_delete_logged "SDN zone $name" "/cluster/sdn/zones/$name" \
            || die "Failed to delete zone $name. See log: ${LOG_FILE}"
        echo -n "."
    done
    echo " [OK]"

    # 8. SDN apply
    log_info "Applying SDN delete configuration..."
    pvesh_logged "apply SDN delete configuration" set /cluster/sdn \
        || die "SDN apply (restore) failed. See log: ${LOG_FILE}"
}

################################################################################
# Function: msl_restore_to_backup
# Description: Remove what 0102 installed (see _msl_restore_steps), using the
#              .env saved in the backup. Runs in a subshell so that the backup
#              .env does not overwrite the variables of ./.env.
################################################################################
msl_restore_to_backup() {
    log_info "$MSG_SDN_RESTORE_EXISTING"
    echo "$MSG_SDN_DELETING_IN_PROGRESS"
    log_info "==== PRE-RESTORE CURRENT STATE ===="
    _dump_sdn_state "Current (live)"
    log_info "Restore uses the .env saved at install: ${backup_env_file}"
    # Not followed by "|| ...": that would disable set -e inside the subshell.
    # A failure in the subshell exits the caller (set -e).
    (
        # shellcheck source=/dev/null
        source "$backup_env_file"
        _msl_restore_steps
    )
    log_info "$MSG_SDN_RESTORE_DONE"
    log_info "==== POST-RESTORE STATE ===="
    _dump_sdn_state "Post-restore (live)"
    log_info "==== END POST-RESTORE STATE ===="
}
