#!/bin/bash
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: lib/messages_en.sh
# Purpose: English message definitions for interactive user input
#
# Main functions/commands used:
#   - Message variable definitions for EN locale
#
# Dependencies:
#   - None (pure variable definitions)
#
# Usage:
#   source lib/messages_en.sh
#
# Notes:
#   - All user-facing messages in English
#   - Loaded when LANG starts with 'en'
################################################################################

# Welcome messages
MSG_WELCOME="Welcome to Zelogx™ Multi-Project Secure Lab Setup"
MSG_STARTING="Starting setup..."
MSG_PHASE="Phase"

# Uninstall messages
MSG_UNINSTALL_TITLE="Zelogx™ MSL Setup - Uninstall"
MSG_UNINSTALL_PREREQ_TITLE="IMPORTANT: Prerequisites before uninstall"
MSG_UNINSTALL_PREREQ_WARN="Stop all VMs/CTs connected to the tenant networks (vnetpjXX)."
MSG_UNINSTALL_PREREQ_WARN2="If they are left running, the tenant bridges and gateway addresses remain on the host."
MSG_UNINSTALL_PREREQ_ITEM1="  - The VMs/CTs are not deleted (they are removed from their pools)"
MSG_UNINSTALL_PREREQ_ITEM2="  - vnetpjXX will no longer exist: before starting them again, move their NICs to another bridge (e.g., vmbr0)"
MSG_UNINSTALL_WARNING="WARNING: The following items created by MSL Setup will be deleted:"
MSG_UNINSTALL_ITEM1="  - Self-care portal pools, groups, users and permissions (Corporate edition)"
MSG_UNINSTALL_ITEM2="  - The VPN server (Pritunl VM / NetBird CT)"
MSG_UNINSTALL_ITEM3="  - Cluster settings (VIP, keepalived), and SDN zones, VNets, IPSets and firewall rules"
MSG_UNINSTALL_ITEM4="  - The Datacenter / host firewall options go back to the values before MSL Setup"
MSG_UNINSTALL_KEPT="Kept:"
MSG_UNINSTALL_KEPT_HOOK="  - /etc/pve/mslsetup/msl-gw-hook.local.sh (the hook you created)"
MSG_UNINSTALL_KEPT_NETBIRD="  - The saved NetBird data and certificate (nb_data_backup/ and nb_cert_backup/; how to delete them is shown at the end)"
MSG_UNINSTALL_NB_KEPT="The NetBird data and certificate were kept (they contain secrets, such as those of users and devices):"
MSG_UNINSTALL_NB_DELETE="Reinstalling with the same settings brings back the previous users and devices.
If you do not reinstall, delete them:
  The saved copies only:             rm -rf%s
  The whole MSL Setup directory:     rm -rf%s"
MSG_UNINSTALL_CONFIRM="Do you want to proceed with uninstall? [y/N]"
MSG_UNINSTALL_CANCELLED="Uninstall cancelled."
MSG_UNINSTALL_STARTING="Starting uninstall process..."
MSG_UNINSTALL_STEP1="Step 1: Deleting RBAC settings..."
MSG_UNINSTALL_STEP2="Step 2: Destroying the VPN server (Pritunl VM / NetBird CT)..."
MSG_UNINSTALL_STEP3="Step 3: Restoring cluster configuration..."
MSG_UNINSTALL_STEP4="Step 4: Restoring network configuration..."
MSG_UNINSTALL_STEP5="Step 5: Removing network diagram (SVG and node notes)..."
MSG_ASSUMING_NO_RBAC_OR_NO_CORPORATE_EDITION="Skipping RBAC deletion step (not Corporate Edition or script not found)."
MSG_UNINSTALL_COMPLETE="Uninstall completed successfully."
MSG_UNINSTALL_FAILED="Uninstall failed. Please check the logs."
MSG_QUOTA_INSTALL_COMPLETE="Quota enforcement installation completed."
MSG_QUOTA_RESTORE_COMPLETE="Quota enforcement restoration completed."
MSG_QUOTA_UNINSTALL_SKIPPED="Quota setup script not found, skipping quota restoration."
MSG_QUOTA_UNINSTALL_WARN="Quota restoration encountered errors (non-fatal)."

# Network discovery messages
MSG_DISCOVERING_NETWORK="Discovering existing networks..."
MSG_DETECTING_MAINLAN="Detecting MainLAN configuration..."
MSG_DETECTING_PVE_IP="Detecting Proxmox VE IP address..."
MSG_DETECTING_EXISTING="Detecting existing network configuration..."
MSG_CHECKING_CONFLICTS="Checking for network conflicts..."
MSG_NO_CONFLICTS="No conflicts detected"
MSG_CONFLICTS_FOUND="Warning: Network conflicts detected"

# Interactive input prompts (a)-(i)
MSG_INPUT_MAINLAN_CIDR="Enter MainLAN CIDR"
MSG_INPUT_MAINLAN_GW="Enter MainLAN gateway IP"
MSG_DETECTED_MAINLAN="Detected MainLAN configuration"
MSG_CONFIRM_MAINLAN="Is this configuration correct? [Y/n]"

MSG_DETECTED_PVE_IP="Detected PVE IP"
MSG_CONFIRM_PVE_IP="Is this configuration correct? [Y/n]"

MSG_NUM_PJ_NOTE="Note: Must be a power of 2 (2, 4, 8, 16)"
MSG_DEFAULT_NUM_PJ="Default"
MSG_INVALID_NUM_PJ="Error: Number of projects must be 2, 4, 8, or 16"

MSG_INPUT_VPNDMZ_CIDR="Enter VPN DMZ network (VPNDMZ_CIDR)"
MSG_VPNDMZ_NOTE="Note: Minimum /30 network required"
MSG_SUGGEST_VPNDMZ="Suggested"

MSG_VPN_POOL_NOTE="Note: Will be split for OpenVPN/WireGuard and by project count"
MSG_SUGGEST_VPN_POOL="Suggested"

MSG_PJALL_NOTE="Note: Will be split into /24 per project"
MSG_SUGGEST_PJALL="Suggested"
MSG_PJALL_SPLIT="Project Network Split Result"

MSG_SUGGEST_PT_IG="Suggested"

MSG_SUGGEST_PT_EG="Suggested"

MSG_INPUT_PORT_OVPN="(i-1) Enter OpenVPN port range"
MSG_INPUT_PORT_WG="(i-2) Enter WireGuard port range"
MSG_PORT_NOTE="Note: Number of ports must match project count"
MSG_SUGGEST_PORT_OVPN="Suggested (OpenVPN)"
MSG_SUGGEST_PORT_WG="Suggested (WireGuard)"
MSG_PORT_FORMAT="Format: start_port-end_port (e.g., 11856-11863)"

MSG_SUGGEST_DNS="Suggested"

# Validation messages
MSG_INVALID_PRIVATE_IP="Error: Not a private IP address range"
MSG_INVALID_PORT_RANGE="Error: Invalid port range"
MSG_INSUFFICIENT_PORTS="Error: Insufficient number of ports"

# .env generation messages
MSG_GENERATING_ENV="Generating .env file..."
MSG_ENV_GENERATED=".env file generated"
MSG_ENV_LOCATION="Location"

# SVG diagram generation messages
MSG_GENERATING_SVG="Generating network diagram (SVG)..."
MSG_SVG_GENERATED="Network diagram generated"
MSG_SVG_LOCATION="Location"
MSG_VIEW_SVG="Please review the network diagram"

# Confirmation messages
MSG_REVIEW_SETTINGS="Please review the configuration"
MSG_USER_CANCELLED="Cancelled by user"
MSG_CONTINUING="Continuing..."

# Phase completion messages
MSG_PHASE_COMPLETE="Phase completed"
MSG_NEXT_PHASE="Next phase"

# Router configuration messages
MSG_ROUTER_PORT_FORWARD="Port Forwarding Configuration"
MSG_ROUTER_STATIC_ROUTE="Static Route Configuration"
MSG_ROUTER_CONFIG_COMPLETE="After completing router configuration, run the next script"

# Error messages
MSG_ERROR_OCCURRED="An error occurred"
MSG_ABORTING="Aborting..."
MSG_CHECK_LOG="Check log file for details"


# Success messages
MSG_SUCCESS="Success"
MSG_COMPLETED="Completed"

# Backup/Restore messages
MSG_BACKING_UP="Creating backup"
MSG_BACKUP_CREATED="Backup created"
MSG_RESTORING="Restoring from backup"
MSG_RESTORED="Restore completed"

# Progress messages
MSG_PLEASE_WAIT="Please wait..."
MSG_PROCESSING="Processing..."
MSG_CALCULATING="Calculating..."

# Input prompt messages

# Router prompt (Phase0 last)
MSG_ROUTER_TITLE="Router configuration required"
MSG_ROUTER_INTRO="Please apply the following settings on your router (values expanded):"

# Port range input

# SVG diagram note messages
MSG_SVG_NOTE_TITLE="Add Network Diagram to Proxmox Notes"
MSG_SVG_NOTE_QUESTION="Display the generated network diagram in Proxmox notes?"
MSG_SVG_NOTE_DETAILS="Details:"
MSG_SVG_NOTE_COPY="  - Copy SVG file to %s"
MSG_SVG_NOTE_APPEND="  - Append <img src=\"/pve2/images/%s\"> to notes"
MSG_SVG_NOTE_PRESERVE="  - Existing note content will be preserved"
MSG_SVG_NOTE_LOCATION="Display location: Datacenter > %s > Summary > Notes"
MSG_SVG_NOTE_CONFIRM="Add diagram?"

# SDN (0102_setupNetwork.sh) console messages
MSG_SDN_BACKUP_START="Taking initial backup of SDN and firewall configuration..."
MSG_SDN_RESTORE_EXISTING="Existing backup found. Restoring SDN and firewall configuration to backup state..."
MSG_SDN_RESTORE_DONE="Restore to backup state completed"
MSG_SDN_RESTORE_ONLY_DONE="SDN configuration has been restored to backup state."
MSG_SDN_RESTORE_NO_BACKUP="No SDN backup found; MSL Setup network configuration is not installed. Nothing to remove."
MSG_ENV_VERSION_OLD_ENV="The .env was made by an older version of 00_configNetwork.sh (ENV_VERSION is not %s). Run ./00_configNetwork.sh of this version to create a new one."
MSG_ENV_VERSION_OLD_INSTALL="MSL Setup is installed from this directory by an older version of MSL Setup (the .env in the SDN backup (sdn_backup/) is of an older format). Run ./99_uninstall.sh with the version used for the install first, then install this version. Nothing was changed."
MSG_VPN_RECORD_INVALID="The record of the VPN server (%s) is broken. Check the VM / CT of MSL Setup and remove the file."
MSG_VPN_SERVER_OTHER_NODE="The VPN server (VMID %s) is on node %s, not on this node (%s). Nothing was changed.
  Move it back to this node, then run this again: Proxmox GUI > the VM/CT > Migrate, or on node %s:
    %s"
MSG_VPN_TYPE_UNSUPPORTED="VPN_TYPE=%s is not supported by this version yet. Nothing was changed."
MSG_SDN_BACKUP_ENV_MISSING="The SDN backup (sdn_backup/) has no .env. It was installed by an older version of MSL Setup, or the backup is broken. Run ./01_networkSetup.sh --restore (or ./99_uninstall.sh) with the version used for the install first, then use this version."
MSG_SDN_HOST_FW_OPTIONS_RESTORE_FAILED="[WARN] Could not restore the host firewall options of node %s to the values before installation (%s). Set them in the Proxmox GUI if needed."
MSG_SDN_DC_FW_OPTIONS_RESTORE_FAILED="[WARN] Could not restore the datacenter firewall options to the values before installation (%s). Set them in the Proxmox GUI if needed."

MSG_SDN_APPLY_START="Applying SDN configuration..."
MSG_SDN_IPSET_START="Starting IPSet creation..."
MSG_SDN_FW_OPTIONS="Configuring datacenter firewall options..."
MSG_SDN_FW_OPTIONS_ERROR="Failed to configure firewall options"
MSG_SDN_FW_RESTORE="Restoring firewall configuration to backup state..."

MSG_SDN_CREATING_ZONES="Creating SDN zones..."
MSG_SDN_CREATING_VNETS="Creating SDN VNets..."
MSG_SDN_CREATING_SUBNETS="Creating SDN subnets..."
MSG_SDN_CREATING_IPSET="Creating IPSet: "
MSG_SDN_DELETING_IN_PROGRESS="Restoring to backup state (deleting added resources)..."

MSG_SDN_ROUTE_PERSIST="Persisting VPN pool route configuration..."
MSG_SDN_ROUTE_CONFLICT="VPN pool network is directly connected. Skipping custom route addition."
MSG_SDN_ROUTE_SKIP_NO_IFACE="vpndmzvn interface not found. Skipping return route configuration."

MSG_SDN_DONE="SDN configuration completed."
MSG_SDN_ENV_MISSING=".env file not found. Please run ./00_configNetwork.sh first."
MSG_SDN_RESERVED_NAMES_IN_USE="These names are reserved for MSL Setup but already exist: %s. Rename or delete them, then run ./01_networkSetup.sh again."
MSG_SDN_CLUSTER_MODE_ENABLED="MSL Setup cluster mode is enabled. Run ./01_networkSetup.sh (or ./01_networkSetup.sh --restore) instead of this script."

# Messages for VM cleanup prompts
MSG_PREV_VM_FOUND="Found previously created VM (VMID: %s)."
MSG_PREV_VM_AUTOREMOVE="Automatically removing it..."
MSG_VM_STOPPING="Stopping VM..."
MSG_VM_DESTROYING="Destroying VM..."
MSG_VM_REMOVED="Removal complete."

# Router prompt line formats
MSG_ROUTER_STATIC_ROUTE_LINE=" - Static route: destination %s -> gateway %s"
MSG_ROUTER_PF_OV_LINE=" - Port forward (OpenVPN): %s-%s/UDP -> %s"
MSG_ROUTER_PF_WG_LINE=" - Port forward (WireGuard): %s-%s/UDP -> %s"
MSG_ROUTER_PF_NB_LINE=" - Port forward (NetBird): %s/%s -> %s"
MSG_ROUTER_NB_IPV6_LATER=" - Without incoming IPv4 (DS-Lite): the incoming IPv6 to the NetBird CT is shown at the end of 02 (the address of the CT is known then)"
MSG_ROUTER_IPV6_NB_LINE=" - Allow incoming IPv6 (NetBird): destination %s, %s/%s"
MSG_ROUTER_IPV6_NB_REPLACE="Every run of 02 creates the NetBird CT again and its IPv6 address changes: replace the rules of the previous address."
MSG_ROUTER_CLEANUP_TITLE="Router configuration no longer needed"
MSG_ROUTER_CLEANUP_INTRO="The MSL Setup network has been removed. You can delete the following settings from your router:"
MSG_ROUTER_CLEANUP_ROUTE_LINE=" - Static route: destination %s"
MSG_ROUTER_CLEANUP_NB_IPV6_LINE=" - Incoming IPv6 to the NetBird CT, if you allowed it (DS-Lite): %s/TCP and %s/UDP"

# SVG generator messages
MSG_SVG_NOTICE="Generating network diagram now. Please review."
MSG_SVG_URL_LABEL="Network diagram URL:"
MSG_SVG_GUI_LABEL="Or via Proxmox GUI:"



# Additional UI messages
MSG_PROPOSED_NUM_PJ="Proposed number of projects"
MSG_ERROR_PREFIX_TOO_SMALL="Error: /%d cannot be split into %d subnets (would result in /%d). A larger network is required."

# ============================================================================
# VM Deployment Messages (Phase 2)
# ============================================================================

# VM Inventory
MSG_VM_INVENTORY_COLLECT="Collecting existing VM inventory..."
MSG_VM_INVENTORY_NONE="No existing VMs found."
MSG_VM_INVENTORY_FOUND="Found %s existing VM(s)."

# VMID Allocation
MSG_VM_VMID_SEARCH="Searching for available VMID starting from %s..."
MSG_VM_VMID_ALLOCATED="Allocated VMID: %s"

# SSH Key Management
MSG_VM_SSH_KEY_CHECK="Checking for SSH keys..."
MSG_VM_SSH_KEY_FOUND="Using existing SSH key: %s"
MSG_VM_SSH_KEY_GENERATE="No SSH keys found. Generating new key..."
MSG_VM_SSH_KEY_GENERATED="Generated new SSH key: %s"

# Cloud-Init Image
MSG_VM_IMAGE_DOWNLOAD="Downloading AlmaLinux 9.7 cloud-init image..."
MSG_VM_IMAGE_CACHED="Using cached cloud-init image."
MSG_VM_IMAGE_VERIFY="Verifying image hash..."
MSG_VM_IMAGE_HASH_OK="Image hash verified successfully."
MSG_VM_IMAGE_HASH_FAIL="Image hash verification failed. Re-downloading..."
MSG_VM_IMAGE_STORAGE_MULTIPLE="Multiple image storages found. Which one would you like to use?"
MSG_VM_IMAGE_STORAGE_SELECT="Selection (1-%s): "
MSG_VM_IMAGE_STORAGE_INVALID="Invalid selection. Please try again."

# VM Creation
MSG_VM_CREATE_START="Creating Pritunl VM (VMID: %s)..."
MSG_VM_CREATE_SUCCESS="VM created successfully."
MSG_VM_START="Starting VM..."

# Cloud-Init
MSG_VM_CLOUDINIT_WAIT="Waiting for cloud-init to complete (timeout: %ss)..."
MSG_VM_CLOUDINIT_DONE="Cloud-init completed successfully."
MSG_VM_CLOUDINIT_TIMEOUT="Cloud-init timeout. Check VM console: qm terminal %s"

# SSH Access
MSG_VM_SSH_VERIFY="Verifying SSH access..."
MSG_VM_SSH_OK="SSH access verified."
MSG_VM_SSH_FAIL="SSH access failed after %s retries."

# File Copy and Validation
MSG_VM_COPY_ENV="Copying .env to VM..."
MSG_VM_COPY_SCRIPT="Copying validation script to VM..."
MSG_VM_RUN_VALIDATION="Running remote validation on VM..."
MSG_VM_VALIDATION_OK="VM validation completed successfully."
MSG_VM_VALIDATION_FAIL="VM validation failed. Check logs for details."
MSG_ICMP_ENABLE_START="Enabling temporary ICMP allow rules for validation..."
MSG_ICMP_ENABLE_OK="Enabled ICMP rule (ID: %s)"
MSG_ICMP_ENABLE_SKIP="ICMP rule ID missing/invalid (%s); skipped."
MSG_ICMP_ENABLE_FAIL="Failed to enable ICMP rule (ID: %s)"
MSG_ICMP_DISABLE_START="Disabling temporary ICMP allow rules..."
MSG_ICMP_DISABLE_OK="Disabled ICMP rule (ID: %s)"
MSG_ICMP_DISABLE_SKIP="ICMP rule ID missing/invalid (%s); skipped."
MSG_ICMP_DISABLE_FAIL="Failed to disable ICMP rule (ID: %s)"

# Completion
MSG_VM_DEPLOY_COMPLETE="Pritunl VM deployment completed successfully!"
MSG_VM_ACCESS_INFO="VM Access Information:\n  VMID: %s\n  SSH: ssh root@%s"

# ============================================================================
# RBAC Self-Care Portal Messages (Phase 3.5)
# ============================================================================

# Phase header
MSG_SELFCARE_PHASE_TITLE="Phase 3.5: RBAC Self-Care Portal Setup"
MSG_SELFCARE_PHASE_DESC="Setting up Proxmox RBAC for VPN user VM management"

# Backup/Restore
MSG_SELFCARE_BACKUP_CHECK="Checking for existing RBAC backup..."
MSG_SELFCARE_BACKUP_FOUND="Backup found. Restoring to backup state before proceeding..."
MSG_SELFCARE_BACKUP_NOT_FOUND="No backup found. Creating initial backup..."
MSG_SELFCARE_BACKUP_CREATED="Initial RBAC state backed up to ./rbac_backup/"
MSG_SELFCARE_RESTORE_START="Restoring RBAC configuration to backup state..."
MSG_SELFCARE_POOL_GUESTS_REMOVED="Removed VMs/CTs from pool %s (the VMs/CTs are not deleted): %s"
MSG_SELFCARE_POOL_GUEST_RESTORED="Put VM/CT %s back into pool %s"
MSG_SELFCARE_POOL_GUEST_NO_POOL="VM/CT %s is not put back into pool %s (the pool no longer exists because the number of projects was reduced)"
MSG_SELFCARE_POOL_GUEST_FAILED="WARNING: Failed to put VM/CT %s back into pool %s. Add it manually: %s"
MSG_SELFCARE_RESTORE_COMPLETE="Restore completed successfully."
MSG_SELFCARE_RESTORE_ONLY="Restore-only mode: Exiting after restore."
MSG_SELFCARE_RESTORE_NO_BACKUP="ERROR: No backup found. Cannot restore."
MSG_SELFCARE_RESTORE_NOTHING="No RBAC backup found (Self-Care Portal has not been set up). Nothing to restore."

# ACL Conflict Check
MSG_SELFCARE_ACL_CHECK="Checking for ACL conflicts..."
MSG_SELFCARE_ACL_CONFLICT="ERROR: ACL conflict detected. The following paths already exist:"
MSG_SELFCARE_ACL_OK="No ACL conflicts detected."

# Storage Selection
MSG_SELFCARE_STORAGE_TITLE="Storage Selection for Project Pools"
MSG_SELFCARE_STORAGE_PROMPT="Available storage:"
MSG_SELFCARE_STORAGE_INPUT="Enter storage numbers (comma-separated, e.g., 1,2) or press Enter for all: "
MSG_SELFCARE_STORAGE_CONFIRM_TITLE="Confirm storage selection:"
MSG_SELFCARE_STORAGE_SELECTED="  ✓ Selected"
MSG_SELFCARE_STORAGE_NOT_SELECTED="    Not selected"
MSG_SELFCARE_STORAGE_CONFIRM="Apply this storage configuration to all projects? [Y/n]: "
MSG_SELFCARE_STORAGE_CANCELLED="Storage selection cancelled."
MSG_SELFCARE_STORAGE_INVALID="ERROR: Invalid storage number(s). Please try again."

# Pool/Group/User Creation
MSG_SELFCARE_CREATE_POOLS="Creating %s project pools..."
MSG_SELFCARE_CREATE_POOL="Creating pool: %s"
MSG_SELFCARE_CREATE_GROUPS="Creating %s project groups..."
MSG_SELFCARE_CREATE_GROUP="Creating group: %s"
MSG_SELFCARE_CREATE_USERS="Creating %s project users..."
MSG_SELFCARE_CREATE_USER="Creating user: %s"

# Permission Assignment
MSG_SELFCARE_ASSIGN_PERMS="Assigning permissions to pools and SDN zones..."
MSG_SELFCARE_ASSIGN_POOL_PERM="Assigning pool permission: /pool/%s → %s (PVEAdmin)"
MSG_SELFCARE_ASSIGN_SDN_PERM="Assigning SDN permission: %s → %s (PVEAdmin)"
MSG_SELFCARE_ASSIGN_STORAGE="Assigning storage to pools: %s"

# Firewall Rules
MSG_SELFCARE_FW_CREATE="Adding node firewall rules for Proxmox dashboard access..."
MSG_SELFCARE_FW_RULE="Adding rule: vpn_guest_pool → vnetpj%s-gateway:8006"
MSG_SELFCARE_FW_COMPLETE="Added %s firewall rules."

# Password Display
MSG_SELFCARE_PASS_TITLE="╔════════════════════════════════════════════════════════════════╗"
MSG_SELFCARE_PASS_HEADER="║  IMPORTANT: Save these credentials immediately!               ║"
MSG_SELFCARE_PASS_FOOTER="╚════════════════════════════════════════════════════════════════╝"
MSG_SELFCARE_PASS_TABLE_HEADER="Project | Username        | Password"
MSG_SELFCARE_PASS_TABLE_SEPARATOR="--------|-----------------|----------------------------------"
MSG_SELFCARE_PASS_INSTRUCTION="Please copy the above credentials to a secure location."
MSG_SELFCARE_PASS_WARN="These passwords will NOT be displayed again."

# Completion
MSG_SELFCARE_COMPLETE="RBAC Self-Care Portal setup completed successfully!"
MSG_SELFCARE_SUMMARY="Summary: Created %s pools, %s groups, %s users, and %s firewall rules."

# Error Messages
MSG_SELFCARE_ERR_POOL_EXISTS="ERROR: Pool '%s' already exists."
MSG_SELFCARE_ERR_GROUP_EXISTS="ERROR: Group '%s' already exists."
MSG_SELFCARE_ERR_USER_EXISTS="ERROR: User '%s' already exists."
MSG_SELFCARE_ERR_NO_STORAGE="ERROR: No storage available for pool assignment."
MSG_SELFCARE_ERR_CMD_FAILED="ERROR: Command failed: %s"



# 02_vpnSetup.sh --destroy
MSG_VPN_DESTROY_NONE="No VPN server made by 02 is recorded: nothing to remove."
MSG_VPN_DESTROY_LABEL_PRITUNL="the Pritunl VM"
MSG_VPN_DESTROY_LABEL_NETBIRD="the NetBird CT"
MSG_VPN_DESTROY_CONFIRM="Remove %s (VMID %s) with its disks? The VPN users can no longer connect. [y/N]:"
MSG_VPN_DESTROY_CANCELLED="Cancelled. Nothing was changed."
MSG_VPN_DESTROY_DONE="Removed %s (VMID %s). Run ./02_vpnSetup.sh to create the VPN server again."

# ============================================================================
# NetBird (02 input, 0211_createNetBirdCT.sh)
# ============================================================================
MSG_NB_INPUT_TITLE="NetBird settings"
MSG_NB_DOMAIN_PROMPT="Domain name of the NetBird server (e.g. myhome.duckdns.org, netbird.example.com): "
MSG_NB_DOMAIN_INVALID="Invalid domain name: %s"
MSG_NB_CUSTOM_DNS_INFO="Custom domain @DOMAIN@: these records are needed at your DNS provider (DNS only, no proxy):
  - Incoming IPv4 (yes below): A of @DOMAIN@ and admin.@DOMAIN@ = the public IPv4 of the router. No AAAA.
    - auto: MSL Setup creates the A records with the Cloudflare token and updates them when the public IPv4 changes. Do not change them yourself.
    - manual: set them yourself before you continue. MSL Setup does not create or update them: if the public IPv4 changes, update them yourself.
  - DS-Lite (no below): AAAA of both names = the IPv6 of the new CT. No A.
    - auto: MSL Setup creates the AAAA records with the Cloudflare token and updates them when the IPv6 of the CT changes. Do not change them yourself.
    - manual: 02 shows the address later and waits until it is set. MSL Setup does not update them.
      When the VPN server is set up again, the IPv6 of the CT changes: set the address shown then."
MSG_NB_DOMAIN_APEX_WARN="WARNING: %s looks like a whole domain. Use a name only for NetBird (e.g. netbird.example.com):
  the admins resolve every name under it through NetBird (a DNS zone of NetBird)."
MSG_NB_CERT_MODE_INFO="TLS certificate of the domain:
  auto  : Let's Encrypt, taken and renewed automatically (the domain must be at Cloudflare; an API token is needed)
  manual: your own certificate and key files (you renew them yourself)"
MSG_NB_CERT_MODE_PROMPT="Certificate [auto/manual]: "
MSG_NB_CF_TOKEN_INFO="Cloudflare API token: dashboard Settings > Account API tokens > Create token > template 'Edit zone DNS'.
  Resources: Specified Domains, only the domain you use; permission: DNS Write only; expiration: No expiration.
  The token is kept in the CT and used for the DNS record and certificate renewals (not kept on the PVE host).
  How to create it: https://github.com/zelogx/msl-setup/wiki/NetBird-Prerequisites%3A-Creating-a-Cloudflare-API-Token"
MSG_NB_CF_TOKEN_PROMPT="Cloudflare API token (not shown): "
MSG_NB_CF_TOKEN_INVALID="Invalid Cloudflare API token (letters, digits, - and _, 30 characters or more)."
MSG_NB_CERT_FILE_PROMPT="Certificate file on this host (PEM, the full chain; valid for the domain and admin.<domain>): "
MSG_NB_KEY_FILE_PROMPT="Private key file on this host (PEM): "
MSG_NB_CERT_UNREADABLE="Cannot read the file: %s"
MSG_NB_CERT_NOT_PEM="Not a PEM certificate: %s"
MSG_NB_KEY_NOT_PEM="Not a PEM private key (or it is encrypted): %s"
MSG_NB_KEY_MISMATCH="The key %s does not match the certificate %s."
MSG_NB_CERT_NAME_MISSING="The certificate is not valid for %s: %s
  One certificate must cover the domain and admin.<domain> (both names in the SAN, or the domain and *.<domain>)."
MSG_NB_CERT_EXPIRED="The certificate %s has expired (%s)."
MSG_NB_CERT_EXPIRES_SOON="WARNING: the certificate expires soon (%s). Replace it in time (see the CT notes after the setup)."
MSG_NB_CERT_NO_CHAIN="WARNING: %s has only one certificate. Use the full chain (the certificate followed by the intermediate ones),
  otherwise the NetBird apps cannot verify it."
MSG_NB_CERT_OK="Certificate OK (until %s)."
MSG_NB_DUCKDNS_TOKEN_PROMPT="DuckDNS token (not shown): "
MSG_NB_DUCKDNS_TOKEN_INVALID="Invalid DuckDNS token (expected the 36-character token shown on duckdns.org)."
MSG_NB_IPV4_INBOUND_INFO="Can your Internet connection receive incoming connections over IPv4?
  No : DS-Lite (transix, v6 connect, Cross Pass, ...)
  Yes: PPPoE, fixed IP, MAP-E (v6 plus, OCN Virtual Connect, ...)"
MSG_NB_IPV4_INBOUND_PROMPT="Incoming IPv4 connections possible? [y/n]: "
MSG_NB_EMAIL_PROMPT="E-mail address of the NetBird owner (administrator login): "
MSG_NB_EMAIL_INVALID="Invalid e-mail address: %s"
MSG_NB_COUNTRIES_INVALID="MSL_NB_COUNTRIES must be two-letter country codes separated by commas (e.g. JP,PH), or none: %s"
MSG_NB_INPUT_NO_TTY="%s is required. Run in a terminal, or set %s."
MSG_NB_PREV_PRITUNL_DESTROY="The previous VPN server is a Pritunl VM (VMID %s). Removing it first..."
MSG_NB_PREV_NETBIRD_DESTROY="The previous VPN server is a NetBird CT (CTID %s). Removing it first..."
MSG_NB_CT_TITLE="NetBird CT deployment"
MSG_NB_CT_PREV_FOUND="Removing the previous NetBird CT (CTID %s)..."
MSG_NB_CT_REMOVED="Previous NetBird CT removed."
# Saved data of the NetBird server (REVIEW_NOTES F-56)
MSG_NB_DATA_SAVED="The NetBird data (users and devices) was saved to %s.
  Running ./02_vpnSetup.sh with the same settings restores it. It contains secrets."
MSG_NB_DATA_NOT_SAVED_INCOMPLETE="The setup of CT %s did not finish: its data is not saved (a previous saved copy in nb_data_backup/ is kept)."
MSG_NB_DATA_BACKUP_FAILED="ERROR: The NetBird data of CT %s could not be saved. The CT was not removed. See the log: %s
  If you do not need the data, run the same command with MSL_NB_SKIP_DATA_BACKUP=1 in front of it: the CT is removed without saving it."
MSG_NB_CT_NONE="No NetBird CT to remove."
MSG_NB_CT_RECORD_OTHER="The recorded VPN server (VMID %s) is a %s server, not a NetBird CT; not touching it."
MSG_NB_STORAGE_LABEL_TEMPLATE="the CT template (vztmpl)"
MSG_NB_STORAGE_LABEL_DISK="the CT disk (rootdir)"
MSG_NB_STORAGE_MULTIPLE="Multiple storages are available for %s:"
MSG_NB_STORAGE_SELECT="Select a storage [1-%s]: "
MSG_NB_STORAGE_INVALID="Invalid selection."
MSG_NB_STORAGE_NONE="No storage on node %s can be used for '%s' (it must be enabled and active on this node)."
MSG_NB_STORAGE_VZTMPL_HINT="To keep CT templates on the storage 'local', run this command and try again:
  pvesm set local --content %s,vztmpl"
MSG_NB_STORAGE_AUTO="Storage for %s: %s"
MSG_NB_STORAGE_ENV_UNUSABLE="Storage '%s' (%s) cannot be used on node %s for '%s'."
MSG_NB_TEMPLATE_CHECK="Checking the CT template (Ubuntu 26.04)..."
MSG_NB_TEMPLATE_DOWNLOAD="Downloading the CT template %s to %s..."
MSG_NB_TEMPLATE_READY="CT template: %s"
MSG_NB_CT_CREATE="Creating the NetBird CT (CTID %s)..."
MSG_NB_CT_START="Starting the NetBird CT..."
MSG_NB_CT_NETWORK_WAIT="Waiting for the network of the CT..."
MSG_NB_CT_CONFIGURE="Configuring the routes and IP forwarding in the CT..."
MSG_NB_CHECK_TITLE="Checking the reachability from the CT..."
MSG_NB_CHECK_OK="  OK: %s"
MSG_NB_CHECK_FAIL="  NG: %s"
MSG_NB_CHECK_FAILED="Reachability check failed. The CT (CTID %s) is left running for inspection: pct enter %s"
MSG_NB_IPV6_REQUIRED="The CT has no global IPv6 address on eth0. Without incoming IPv4 (DS-Lite), NetBird is reached over IPv6: enable IPv6 (router advertisement) on the MainLAN."
MSG_NB_PORT_CHECK="Checking the router port forwards from the Internet (probe server)..."
MSG_NB_PORT_CHECK_SKIP_DSLITE="Skipping the port forward check (no incoming IPv4). Check from outside after the setup that %s/TCP and %s/UDP of the IPv6 address of the CT are reachable."
MSG_NB_PORT_CHECK_FAILED="The port forward %s does not reach the NetBird CT: %s
Check the port forward on your router: %s -> %s, then run ./02_vpnSetup.sh again.
If the WAN address of your router is 100.64.x.x (CGNAT) or 192.168.x.x etc. (another router in front of it),
a port forward does not bring connections from outside. Then run ./02_vpnSetup.sh again and answer n to the incoming IPv4
question, to use incoming IPv6."
MSG_NB_PORT_CHECK_UNAVAILABLE="WARNING: the port forward %s could not be checked (%s). Continuing; check it from outside after the setup."
MSG_NB_CT_DONE="NetBird CT deployed: CTID %s, MainLAN %s, vpndmzvn %s"
MSG_NB_SRC_UNKNOWN="WARNING: the source address of the probe connection was not recorded. After the setup, check in the CT that /var/log/nginx/netbird.access.log shows the public addresses of the clients."
MSG_NB_SRC_PROBE_IN_LAN="  Source address not judged: the probe server %s is in the LAN (%s; source %s). Check from outside after the setup that /var/log/nginx/netbird.access.log shows public addresses."
MSG_NB_SRC_ROUTER_GW="WARNING: the router rewrites the source of the port forward to its LAN address (%s).
  Nginx denies the dashboard and the API to this address, so they stay closed from the Internet,
  but the logs of Nginx and NetBird do not show the addresses of the clients."
MSG_NB_SRC_REWRITTEN="The port forward arrives from %s, a private address that is not the router of the MainLAN (%s).
A router in front of it (e.g. the router of the provider) rewrites the source address. Nginx allows the dashboard
and the API to the private networks, so they would be open to the Internet. Configure the front router to keep
the source address of the port forward, then run ./02_vpnSetup.sh again."

# NetBird configuration (0212_configureNetBird.sh)
MSG_NB_CFG_TITLE="NetBird configuration"
MSG_NB_CFG_PREPARE="Preparing the CT (OS update and packages, a few minutes; the token or the certificate)..."
MSG_NB_CFG_PUBLIC_IP="Public IPv4: %s (detected by %s)"
MSG_NB_CFG_PUBLIC_IP_NOT_GLOBAL="The public IPv4 detected by %s (%s) is not a public address.
Check the network of the CT, then run ./02_vpnSetup.sh again."
MSG_NB_CFG_DUCKDNS="Registering the domain at DuckDNS..."
MSG_NB_CFG_DNS_CHECK="Checking the DNS records of the domain (up to 2 minutes)..."
MSG_NB_CFG_CERTBOT="Preparing certbot (when the saved certificates are not usable, the issuance is checked with a dry run: Let's Encrypt staging, about 1-2 minutes)..."
MSG_NB_CFG_STEP_FAILED="The step '%s' failed in the NetBird CT (CTID %s). See the output above."
MSG_NB_CFG_DOCKER="Installing Docker in the CT..."
MSG_NB_CFG_SERVER="Setting up the NetBird server (getting-started.sh, pulls the images; a few minutes)..."
MSG_NB_CFG_API="Initializing NetBird (owner, groups, networks, policies)..."
MSG_NB_CFG_RESTORE="Restoring the saved NetBird data (users, devices, groups, networks, policies)..."
MSG_NB_RESTORE_YES="Saved NetBird data found with the same settings: it is restored (%s)."
MSG_NB_RESTORE_MISMATCH="Saved NetBird data in %s is not restored: these settings differ from it: %s
  A new NetBird server is created (users and devices must be registered again). The saved data is kept."
MSG_NB_RESTORE_SKIPPED_OPTION="With --no-restore, the saved NetBird data in %s is not restored; a new NetBird server is created. The saved data is kept."
MSG_NB_RESTORE_FAILED="ERROR: Restoring the NetBird data failed. The previous data is kept in %s/.
To create a new server without it instead (users and devices must be registered again), run: ./02_vpnSetup.sh --no-restore"
MSG_NB_CFG_CERT="Setting up the certificate (a saved one if still valid, otherwise Let's Encrypt; about 1-2 minutes)..."
MSG_NB_CFG_DNS_CHECK_CUSTOM="Checking the DNS records of %s and admin.%s at their name server..."
MSG_NB_CFG_DNS_AAAA_WAIT="Set the AAAA records of %s and admin.%s to %s (DNS only) at your DNS provider now.
02 waits up to 10 minutes until the name server answers this address..."
MSG_NB_CFG_CF_A="Setting the A records of %s and admin.%s at Cloudflare to the public IPv4..."
MSG_NB_CFG_CF_AAAA="Setting the AAAA records of %s and admin.%s at Cloudflare to the IPv6 of the CT (%s)..."
MSG_NB_CFG_CERT_MANUAL="Installing your certificate in the CT..."
MSG_NB_CFG_CERT_SAVED="The certificate is saved for the next run: %s"
MSG_NB_CFG_CERT_REUSED="The saved certificate of %s is reused (no new certificate taken)."
MSG_NB_CFG_NGINX="Setting up Nginx..."
MSG_NB_CFG_DASHBOARD_FAILED="The dashboard %s does not answer from this host through %s (HTTP %s).
Check Nginx in the CT: pct enter <CTID>, then systemctl status nginx and nginx -t."
MSG_NB_CFG_ROUTING_PEER="Registering the routing peer (the NetBird client in the CT)..."
MSG_NB_CFG_ADMIN_USER="Setting up the SSH login of the CT (user msladmin)..."
MSG_NB_CFG_PORT_CHECK="Checking the port forward of TCP from the Internet (probe server)..."
MSG_NB_CFG_GUARD="Setting up the access guard: allowed countries, and a ban of sources that keep failing the login (downloads the country data of the RIRs, about 50 MB)..."
MSG_NB_CFG_REBOOT="Restarting the CT (applies the OS update; NetBird must start by itself)..."
MSG_NB_CFG_CHECKS="Checking the NetBird setup..."
# Operation guide on the website (source: docs/OPERATION_GUIDE.md); the NetBird edition is chapter 5
MSG_NB_GUIDE_URL="https://www.zelogx.com/documents/operation-guide/#5-netbird-edition-operations"
MSG_NB_CFG_NOTES="The configuration and the initial credentials (NetBird owner, SSH) are written to the notes of CT %s. The operation procedures are in the Operation guide (chapter 5): %s"
MSG_NB_CFG_DONE="The NetBird server for %s is ready."
MSG_NB_CFG_DONE_RESTORED="The NetBird data was restored from %s: the users and devices are as before.
  Open the dashboard and check that the peers, the access control policies and the setup keys are there."
MSG_NB_CFG_DONE_NO_RESTORE="Note: the saved data in %s was not used. Running ./02_vpnSetup.sh again saves the data of this new server there (it replaces the saved data)."
# Parts of the CT notes (lib/netbird_ct_notes_en.md); @NAME@ is replaced by 0212
MSG_NB_NOTES_DNS_DUCKDNS='  - DuckDNS, updated by msl-duckdns-update.timer.'
MSG_NB_NOTES_DNS_CUSTOM_A='  - Your DNS: A records of @NB_DOMAIN@ and admin.@NB_DOMAIN@ = the public IPv4, DNS only (no proxy).
  - Do not add AAAA records (the IPv6 of the CT changes when 02 rebuilds it).'
MSG_NB_NOTES_DNS_CF_A='  - Cloudflare: A records of @NB_DOMAIN@ and admin.@NB_DOMAIN@ = the public IPv4, kept by msl-cloudflare-dns.timer (every 5 minutes). No AAAA records.'
MSG_NB_NOTES_DNS_CF_AAAA='  - Cloudflare: AAAA records of @NB_DOMAIN@ and admin.@NB_DOMAIN@ = @V6@ (this CT), kept by msl-cloudflare-dns.timer. No A records.'
MSG_NB_NOTES_DNS_MANUAL_AAAA='  - Your DNS: AAAA records of @NB_DOMAIN@ and admin.@NB_DOMAIN@ = @V6@ (this CT), DNS only.
  - Update them when 02 rebuilds the CT (its IPv6 changes).'
MSG_NB_NOTES_DNS_ROUTER_V6='  - Router: allow inbound IPv6 to @V6@ on TCP @NB_TCP_PORT@ and UDP @NB_UDP_PORT@ (replace the rules of a previous CT).'
MSG_NB_NOTES_IPV4_YES='available'
MSG_NB_NOTES_IPV4_NO='not available (DS-Lite; inbound over IPv6)'
MSG_NB_NOTES_OWNER_CHANGE='   - **Change the password after logging in.**'
MSG_NB_NOTES_OWNER_RESTORED='   - The NetBird data was restored from the previous CT: this is the initial password of the previous CT. If it was changed, use the changed password.'
MSG_NB_NOTES_OWNER_PW_UNKNOWN='(the password of the previous CT)'
MSG_NB_NOTES_CERT_DUCKDNS='- Let'"'"'s Encrypt (DNS-01 with DuckDNS). Both hostnames are renewed automatically by msl-certbot-renew.timer.'
MSG_NB_NOTES_CERT_CLOUDFLARE='- Let'"'"'s Encrypt (DNS-01 with Cloudflare; keep the token valid). Both hostnames are renewed automatically by msl-certbot-renew.timer.'
MSG_NB_NOTES_CERT_MANUAL='- Certificate (manual)
  - **Expires: @CERT_END@.** Replace it before that.
  - On the Proxmox host (one certificate valid for @NB_DOMAIN@ and admin.@NB_DOMAIN@):
    - `pct push @CTID@ <fullchain> /etc/msl-netbird/tls/@NB_DOMAIN@/fullchain.pem --perms 0644`
    - `pct push @CTID@ <key> /etc/msl-netbird/tls/@NB_DOMAIN@/privkey.pem --perms 0600`
  - Then in the CT: `sudo nginx -t && sudo systemctl reload nginx && sudo msl-netbird-check`'
MSG_NB_NOTES_TOO_LONG="The notes of CT %s are %s characters; Proxmox accepts up to %s. The configuration is done, but the notes were not written: the initial passwords are kept in /etc/msl-netbird/*.password in the CT."
MSG_NB_DONE="NetBird setup complete.

  Dashboard (admins): https://admin.%s:%s/
    - From the Internet: connect the NetBird app with an account in MSL admins first, then open it
    - From the LAN: see the note below (other places get a guide page)
    - The first login shows \"Get started with NetBird\": choose \"Skip to Dashboard\" at the bottom
  Owner and SSH login: the notes of CT %s (Proxmox GUI: CT %s > Summary > Notes)
  Operation guide (users, updates, backup): %s (chapter 5)
  Maintenance on this Proxmox host (as root): mslnb status (mslnb help)
  People: Users > Invite User in the dashboard (group MSL tenant-XX-users); the invitation link works from the Internet,
          and after the login the dashboard shows the user how to install and set up the NetBird app.
  Devices of people: their own account. Setup keys only for a machine where no one can log in (e.g. a server). See the Operation guide.
  Do not add MSL admins to \"Disable DNS management\" in the DNS settings of the dashboard: the admins can no longer
  open the dashboard from the Internet (admin.<domain> resolves to the CT through the DNS of NetBird)."
MSG_NB_DONE_LAN="Note: most home routers do not loop back to the public IPv4 (no hairpin NAT).
  To open the dashboard over IPv4 from a device in the LAN:
  - With a DNS server for the LAN: add %s and admin.%s -> %s
  - Without one: add the line \"%s %s admin.%s\" to the hosts file of the device"
MSG_NB_DONE_MANUAL_CERT="Your certificate expires %s. Replace it before that: the procedure is in the notes of CT %s."
# Allowed countries of the access guard (02 nb_print_guard; REVIEW_NOTES F-45)
MSG_NB_GUARD_SRC_ENV="given by MSL_NB_COUNTRIES"
MSG_NB_GUARD_SRC_RESTORED="kept from the restored data"
MSG_NB_GUARD_SRC_TIMEZONE="from the time zone of this host, %s"
MSG_NB_GUARD_SRC_ADDRESS="from the public address %s"
MSG_NB_DONE_GUARD="Allowed countries: %s (%s). Connections to the NetBird port from other countries are refused.
  To add a country: mslnb country add PH   (list: mslnb country list; no country restriction: mslnb country off)"
MSG_NB_DONE_GUARD_OFF="Country restriction: off (%s). To turn it on: mslnb country add JP"
MSG_NB_DONE_GUARD_UNDECIDED="WARNING: the country restriction is off: the country could not be decided from the time zone of this host or the public address.
  To turn it on: mslnb country add JP   (two-letter country code)"
