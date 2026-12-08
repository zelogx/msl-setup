#!/bin/bash
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: lib/router_prompt.sh
# Purpose: Print router configuration guidance (localized, values expanded)
#
# Main functions/commands used:
#   - prompt_router_setup: Static route / port forward guidance (01)
#   - router_prompt_save_cleanup_values: Read the values for the cleanup
#     guidance from the backup .env (before the restore deletes the backup)
#   - prompt_router_cleanup: "no longer needed" guidance (01 --restore, 99)
#
# Dependencies:
#   - .env (setup) / sdn_backup/.env (cleanup), lib/common.sh, messages_*.sh
################################################################################

print_usage_router() {
  cat <<'USAGE'
Usage: router_prompt.sh [en|jp]
  en|jp : Console language (default: en)
Notes:
  - Prints manual router configuration guidance (static routes & port forwards)
  - Values are expanded from .env
USAGE
}

parse_args_router() {
  MSL_LANG=""
  local LANG_SET=false
  
  while [[ $# -gt 0 ]]; do
    case "$1" in
      en|jp)
        if [[ "$LANG_SET" == true ]]; then
          echo "[ERROR] Multiple language codes specified"; print_usage_router; return 1
        fi
        MSL_LANG="$1"
        LANG_SET=true
        shift ;;
      -h|--help)
        print_usage_router; return 1 ;;
      *)
        echo "[ERROR] Unknown argument: $1"; print_usage_router; return 1 ;;
    esac
  done
  
  # Default to English if no language specified
  if [[ -z "$MSL_LANG" ]]; then
    MSL_LANG="en"
  fi
  export MSL_LANG
}

################################################################################
# Function: router_prompt_colors
# Description: Set ROUTER_PROMPT_COLOR / ROUTER_PROMPT_RESET (cyan) when stdout
#              is a terminal, so that the guidance stands out. Empty otherwise
#              (no escape codes in logs or pipes).
################################################################################
ROUTER_CLEANUP_VALUES=()

router_prompt_colors() {
  if [[ -t 1 ]]; then
    ROUTER_PROMPT_COLOR=$'\033[36m'
    ROUTER_PROMPT_RESET=$'\033[0m'
  else
    ROUTER_PROMPT_COLOR=""
    ROUTER_PROMPT_RESET=""
  fi
}

################################################################################
# Function: _router_prompt_load_env
# Description: Source .env of the project (values used in the guidance).
################################################################################
_router_prompt_load_env() {
  local script_dir project_root env_file
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  project_root="${PROJECT_ROOT:-$(cd "${script_dir}/.." && pwd)}"
  env_file="${project_root}/.env"

  # shellcheck disable=SC1090
  [[ -f "${env_file}" ]] && source "${env_file}"
  return 0
}

################################################################################
# Function: prompt_router_setup
# Description: Print localized router setup guidance with expanded .env values.
#              The static route points to the cluster VIP when the cluster mode
#              is enabled (MAIN_VIP in /etc/pve/mslsetup/cluster.env), otherwise
#              to PVE_IP. Shown once at the end of 01_networkSetup.sh.
#
# Main commands/functions used:
#   - awk: Read MAIN_VIP from cluster.env
#   - msg_printf: Localized lines
################################################################################
prompt_router_setup() {
  local cluster_env="/etc/pve/mslsetup/cluster.env"
  local gateway main_vip v need

  _router_prompt_load_env

  # Ensure required vars exist (the ports depend on the VPN type)
  if [[ "${VPN_TYPE-}" == "netbird" ]]; then
    need=(PJALL_CIDR PVE_IP NB_TCP_PORT NB_UDP_PORT PT_IG_IP)
  else
    need=(PJALL_CIDR PVE_IP PF_ST_OV PF_ED_OV PF_ST_WG PF_ED_WG PT_IG_IP)
  fi
  for v in "${need[@]}"; do
    if [[ -z "${!v-}" ]]; then
      log_warn "router prompt: ${v} is missing in .env"
    fi
  done

  gateway="${PVE_IP-}"
  if [[ -f "${cluster_env}" ]]; then
    main_vip="$(awk -F'=' '/^MAIN_VIP=/{print $2; exit}' "${cluster_env}")"
    if [[ -n "${main_vip}" ]]; then
      gateway="${main_vip%%/*} (VIP)"
    fi
  fi

  router_prompt_colors
  echo
  printf '%s' "${ROUTER_PROMPT_COLOR}"
  echo "========================================"
  echo "${MSG_ROUTER_TITLE}"
  echo "----------------------------------------"
  echo "${MSG_ROUTER_INTRO}"
  echo
  msg_printf ROUTER_STATIC_ROUTE_LINE "${PJALL_CIDR-}" "${gateway}"
  _router_prompt_vpn_lines "${VPN_TYPE-}" "${PT_IG_IP-}" \
    "${PF_ST_OV-}" "${PF_ED_OV-}" "${PF_ST_WG-}" "${PF_ED_WG-}" "${NB_TCP_PORT-}" "${NB_UDP_PORT-}"
  if [[ "${VPN_TYPE-}" == "netbird" ]]; then
    # The address of the CT is known after 02 (prompt_router_ipv6_inbound)
    echo "${MSG_ROUTER_NB_IPV6_LATER}"
  fi
  echo "========================================"
  printf '%s' "${ROUTER_PROMPT_RESET}"
}

################################################################################
# Function: _router_prompt_vpn_lines
# Description: Print the router lines of the VPN server: Pritunl: the OpenVPN /
#              WireGuard port forwards (UDP ranges). NetBird: the TCP / UDP
#              port forwards. No static route of VPN_POOL: the access of the
#              administrators to the MainLAN uses masquerade (REVIEW_NOTES F-39)
# Usage: _router_prompt_vpn_lines <vpn_type> <pt_ig_ip>
#          <pf_st_ov> <pf_ed_ov> <pf_st_wg> <pf_ed_wg> <nb_tcp_port> <nb_udp_port>
################################################################################
_router_prompt_vpn_lines() {
  if [[ "$1" == "netbird" ]]; then
    msg_printf ROUTER_PF_NB_LINE "$7" "TCP" "$2"
    msg_printf ROUTER_PF_NB_LINE "$8" "UDP" "$2"
  else
    msg_printf ROUTER_PF_OV_LINE "$3" "$4" "$2"
    msg_printf ROUTER_PF_WG_LINE "$5" "$6" "$2"
  fi
}

################################################################################
# Function: router_prompt_save_cleanup_values
# Description: Read PJALL_CIDR, the ports (both VPN types), PT_IG_IP and
#              VPN_TYPE from the given .env (the backup .env, i.e. the
#              values used for the install) into ROUTER_CLEANUP_VALUES. Call it before the restore: a
#              successful 0102 --restore deletes the backup. Leaves the array
#              empty if the file does not exist (nothing was installed).
#
# Main commands/functions used:
#   - source (in a subshell): Read the .env without changing the caller's variables
################################################################################
router_prompt_save_cleanup_values() {
  local env_file="$1"
  ROUTER_CLEANUP_VALUES=()
  [[ -f "${env_file}" ]] || return 0
  mapfile -t ROUTER_CLEANUP_VALUES < <(
    # shellcheck disable=SC1090
    source "${env_file}"
    printf '%s\n' "${PJALL_CIDR-}" "${PF_ST_OV-}" "${PF_ED_OV-}" "${PF_ST_WG-}" "${PF_ED_WG-}" "${PT_IG_IP-}" \
      "${VPN_TYPE-}" "${NB_TCP_PORT-}" "${NB_UDP_PORT-}"
  )
}

################################################################################
# Function: prompt_router_cleanup
# Description: After a restore / uninstall, tell the user that the static route
#              and port forwards on the router are no longer needed.
#              Shown once at the end of 01_networkSetup.sh --restore and
#              99_uninstall.sh, with the values saved by
#              router_prompt_save_cleanup_values. Prints nothing if no values
#              were saved.
#
# Main commands/functions used:
#   - msg_printf: Localized lines
################################################################################
prompt_router_cleanup() {
  local -a v=("${ROUTER_CLEANUP_VALUES[@]}")
  (( ${#v[@]} == 9 )) || return 0
  # 0 PJALL_CIDR, 1-4 PF_ST_OV PF_ED_OV PF_ST_WG PF_ED_WG, 5 PT_IG_IP,
  # 6 VPN_TYPE, 7-8 NB_TCP_PORT NB_UDP_PORT
  [[ -n "${v[0]}" ]] || return 0

  router_prompt_colors
  echo
  printf '%s' "${ROUTER_PROMPT_COLOR}"
  echo "========================================"
  echo "${MSG_ROUTER_CLEANUP_TITLE}"
  echo "----------------------------------------"
  echo "${MSG_ROUTER_CLEANUP_INTRO}"
  echo
  msg_printf ROUTER_CLEANUP_ROUTE_LINE "${v[0]}"
  _router_prompt_vpn_lines "${v[6]}" "${v[5]}" "${v[1]}" "${v[2]}" "${v[3]}" "${v[4]}" "${v[7]}" "${v[8]}"
  if [[ "${v[6]}" == "netbird" ]]; then
    msg_printf ROUTER_CLEANUP_NB_IPV6_LINE "${v[7]}" "${v[8]}"
  fi
  echo "========================================"
  printf '%s' "${ROUTER_PROMPT_RESET}"
}

################################################################################
# Function: prompt_router_ipv6_inbound
# Description: NetBird without incoming IPv4 (DS-Lite): the incoming IPv6 the
#              router must allow to the NetBird CT, with its address. Shown at
#              the end of 02_vpnSetup.sh: the CT is created again by every run
#              of 02 and its IPv6 address changes (REVIEW_NOTES F-38), so the
#              rules of the previous address are to be replaced.
# Usage: prompt_router_ipv6_inbound <ipv6 of the CT> <tcp port> <udp port>
#
# Main commands/functions used:
#   - msg_printf: Localized lines
################################################################################
prompt_router_ipv6_inbound() {
  router_prompt_colors
  echo
  printf '%s' "${ROUTER_PROMPT_COLOR}"
  echo "========================================"
  echo "${MSG_ROUTER_TITLE}"
  echo "----------------------------------------"
  echo "${MSG_ROUTER_INTRO}"
  echo
  msg_printf ROUTER_IPV6_NB_LINE "$1" "$2" "TCP"
  msg_printf ROUTER_IPV6_NB_LINE "$1" "$3" "UDP"
  echo
  echo "${MSG_ROUTER_IPV6_NB_REPLACE}"
  echo "========================================"
  printf '%s' "${ROUTER_PROMPT_RESET}"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  if ! parse_args_router "$@"; then
    exit 1
  fi
  # Load messages after language resolution
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  if [[ "$MSL_LANG" == en ]]; then
    # shellcheck disable=SC1090
    source "$script_dir/messages_en.sh"
  else
    # shellcheck disable=SC1090
    source "$script_dir/messages_jp.sh"
  fi
  prompt_router_setup
fi
