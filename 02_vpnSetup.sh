#!/bin/bash
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: 02_vpnSetup.sh
# Purpose: Phase 2 orchestrator - VPN infrastructure deployment and configuration
#
# Main functions/commands used:
#   - 0201_createPritunlVM.sh: Deploy Pritunl VM with cloud-init
#   - 0202_configurePritunl.sh: Configure Pritunl servers, organizations, and users
#   - 0211_createNetBirdCT.sh: Deploy the NetBird CT (VPN_TYPE=netbird)
#   - 0212_configureNetBird.sh: Configure the NetBird server in the CT
#   - nb_read_inputs: The NetBird settings asked on every run (not saved)
#
# Dependencies:
#   - 0201_createPritunlVM.sh, 0202_configurePritunl.sh (Pritunl)
#   - 0211_createNetBirdCT.sh (NetBird)
#
# Usage:
#   ./02_vpnSetup.sh [en|jp] [--destroy] [--no-restore]
#     --destroy: remove the VPN server made by 02 (the record
#                .last_created_vmid: 0201 --destroy or 0211 --destroy) after a
#                confirmation, and nothing else (no .env needed, no probe;
#                nb_cert_backup/ and nb_data_backup/ are kept for the next
#                run, 99 removes them)
#     --no-restore: NetBird: create a new server without restoring the data
#                saved from the previous CT (nb_data_backup/, REVIEW_NOTES
#                F-56); the saved data is kept
#
# Notes:
#   - Executes sub-scripts sequentially
#   - Stops on first failure (die propagation)
#   - Language parameter (en/jp) is passed to all sub-scripts
#   - Requires Phase 1 (01_networkSetup.sh) to be completed first
#   - Refuses a .env or an install of an older version (ENV_VERSION) before
#     anything is changed
#   - VPN_TYPE of the .env selects Pritunl (0201 -> 0202) or NetBird (0211 ->
#     0212). A VPN server of the
#     other type made by the previous run is removed first.
#   - NetBird: the domain, the DuckDNS token, whether incoming IPv4 works and
#     the owner's e-mail are asked first (or taken from MSL_NB_DOMAIN,
#     MSL_DUCKDNS_TOKEN, MSL_NB_IPV4_INBOUND=yes|no, MSL_NB_OWNER_EMAIL). They
#     are not saved; the token is kept in a shell variable only (never logged).
#     The allowed countries of the access guard are not asked: the time zone
#     of this host, or MSL_NB_COUNTRIES ("JP,PH", or none: no country
#     restriction).
################################################################################

set -euo pipefail

# Determine script directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

source "$SCRIPT_DIR/lib/common.sh"
source "$SCRIPT_DIR/lib/probe.sh"
source "$SCRIPT_DIR/lib/router_prompt.sh"

# Parse arguments: [en|jp] [--destroy] [--no-restore], in any order (default: en)
LANG_ARG="en"
DESTROY_ONLY=false
NO_RESTORE=""
for arg in "$@"; do
    case "$arg" in
        en|jp) LANG_ARG="$arg" ;;
        --destroy) DESTROY_ONLY=true ;;
        --no-restore) NO_RESTORE=1 ;;
        *)
            echo "Usage: $0 [en|jp] [--destroy] [--no-restore]"
            echo "  en: English (default)"
            echo "  jp: Japanese"
            echo "  --destroy: remove the VPN server (Pritunl VM or NetBird CT) made by this script"
            echo "  --no-restore: NetBird: create a new server without restoring the saved data (nb_data_backup/)"
            exit 1
            ;;
    esac
done

source "$SCRIPT_DIR/lib/messages_${LANG_ARG}.sh"
msl_show_version

################################################################################
# Function: destroy_vpn_server
# Description: --destroy: remove the VPN server of the record after a
#              confirmation (0201 --destroy for Pritunl, 0211 --destroy for
#              NetBird). Does not read ./.env (as the --destroy of 0201 /
#              0211) and sends nothing to the probe API. Exits.
################################################################################
destroy_vpn_server() {
    local response="" label
    msl_require_current_install
    if ! vpn_record_read; then
        echo "$MSG_VPN_DESTROY_NONE"
        log_info "02 --destroy: no VPN server recorded"
        exit 0
    fi
    # pct / qm see this node only (REVIEW_NOTES F-37)
    vpn_server_require_local "$VPN_RECORD_VMID" "$VPN_RECORD_TYPE"
    case "$VPN_RECORD_TYPE" in
        pritunl) label="$MSG_VPN_DESTROY_LABEL_PRITUNL" ;;
        netbird) label="$MSG_VPN_DESTROY_LABEL_NETBIRD" ;;
    esac
    echo ""
    read -r -p "$(msg_printf VPN_DESTROY_CONFIRM "$label" "$VPN_RECORD_VMID") " response || response=""
    if [[ ! "$response" =~ ^[Yy]([Ee][Ss])?$ ]]; then
        echo "$MSG_VPN_DESTROY_CANCELLED"
        log_info "02 --destroy: cancelled by user"
        exit 0
    fi
    log_info "02 --destroy: removing ${VPN_RECORD_TYPE} ${VPN_RECORD_VMID}"
    case "$VPN_RECORD_TYPE" in
        pritunl) ./0201_createPritunlVM.sh "$LANG_ARG" --destroy || { log_error "0201 --destroy failed"; exit 1; } ;;
        netbird) ./0211_createNetBirdCT.sh "$LANG_ARG" --destroy || { log_error "0211 --destroy failed"; exit 1; } ;;
    esac
    msg_printf VPN_DESTROY_DONE "$label" "$VPN_RECORD_VMID"
    log_info "02 --destroy: done"
    exit 0
}

if [[ "$DESTROY_ONLY" == true ]]; then
    destroy_vpn_server
fi

# Check if .env exists (Phase 1 prerequisite)
if [[ ! -f .env ]]; then
    if [[ "$LANG_ARG" == "jp" ]]; then
        echo ""
        echo "エラー: .env ファイルが見つかりません"
        echo "先にフェーズ 1 を実行してください: ./01_networkSetup.sh jp"
        echo ""
    else
        echo ""
        echo "ERROR: .env file not found"
        echo "Please run Phase 1 first: ./01_networkSetup.sh en"
        echo ""
    fi
    exit 1
fi

# Refuse an install or a .env of an older version (no backward compatibility)
msl_require_current_install
msl_require_env_version .env

# NetBird settings (nb_read_inputs); the tokens stay in this process and the
# environment of 0212 only
NB_DOMAIN=""
NB_CERT_MODE=""
NB_DUCKDNS_TOKEN=""
NB_CLOUDFLARE_TOKEN=""
NB_CERT_FILE=""
NB_KEY_FILE=""
NB_COUNTRIES=""
# A certificate given by the user (manual) that expires within this many days
# gets a warning
readonly NB_CERT_WARN_DAYS=30

################################################################################
# Function: nb_ask
# Description: Print a NetBird setting: the environment variable if set, else
#              asked on the terminal (silent for secrets). Exits without a
#              terminal and without the variable.
# Usage: value="$(nb_ask <env name> <prompt> <label> [secret])"
################################################################################
nb_ask() {
    local env_name="$1" prompt="$2" label="$3" secret="${4:-}"
    local value=""
    if [[ -n "${!env_name:-}" ]]; then
        printf '%s\n' "${!env_name}"
        return 0
    fi
    if [[ ! -t 0 ]]; then
        msg_printf NB_INPUT_NO_TTY "$label" "$env_name" >&2
        exit 1
    fi
    if [[ -n "$secret" ]]; then
        read -r -s -p "$prompt" value
        echo >&2
    else
        read -r -p "$prompt" value
    fi
    printf '%s\n' "$value"
}

################################################################################
# Function: nb_cert_covers
# Description: True if the certificate file ($1) is valid for the name ($2)
#              (SAN, wildcards included: openssl -checkhost)
################################################################################
nb_cert_covers() {
    openssl x509 -in "$1" -noout -checkhost "$2" >/dev/null 2>&1
}

################################################################################
# Function: nb_check_manual_cert
# Description: Check the certificate and key given for a custom domain
#              (NetBird plan Q-28): readable PEM files, the key matches the
#              certificate, both names (the domain and admin.<domain>) are
#              covered, not expired (a warning within NB_CERT_WARN_DAYS), and
#              the chain is included (a warning if only one certificate).
#              Prints the reason and returns 1 when not usable.
# Main commands/functions used: openssl x509 / pkey
################################################################################
nb_check_manual_cert() {
    local crt="$1" key="$2" domain="$3" name end
    local f
    for f in "$crt" "$key"; do
        if [[ ! -f "$f" || ! -r "$f" ]]; then
            msg_printf NB_CERT_UNREADABLE "$f" >&2
            return 1
        fi
    done
    if ! openssl x509 -in "$crt" -noout >/dev/null 2>&1; then
        msg_printf NB_CERT_NOT_PEM "$crt" >&2
        return 1
    fi
    if ! openssl pkey -in "$key" -noout >/dev/null 2>&1; then
        msg_printf NB_KEY_NOT_PEM "$key" >&2
        return 1
    fi
    if [[ "$(openssl x509 -in "$crt" -noout -pubkey 2>/dev/null)" != "$(openssl pkey -in "$key" -pubout 2>/dev/null)" ]]; then
        msg_printf NB_KEY_MISMATCH "$key" "$crt" >&2
        return 1
    fi
    for name in "$domain" "admin.${domain}"; do
        if ! nb_cert_covers "$crt" "$name"; then
            msg_printf NB_CERT_NAME_MISSING "$name" "$crt" >&2
            return 1
        fi
    done
    end="$(openssl x509 -in "$crt" -noout -enddate | cut -d= -f2)"
    if ! openssl x509 -in "$crt" -noout -checkend 0 >/dev/null 2>&1; then
        msg_printf NB_CERT_EXPIRED "$crt" "$end" >&2
        return 1
    fi
    if ! openssl x509 -in "$crt" -noout -checkend $((NB_CERT_WARN_DAYS * 86400)) >/dev/null 2>&1; then
        msg_printf NB_CERT_EXPIRES_SOON "$end" >&2
    fi
    if (( $(grep -c -- '-----BEGIN CERTIFICATE-----' "$crt") < 2 )); then
        msg_printf NB_CERT_NO_CHAIN "$crt" >&2
    fi
    msg_printf NB_CERT_OK "$end"
    log_info "Manual certificate ${crt} (key ${key}): covers ${domain} and admin.${domain}, until ${end}"
    return 0
}

################################################################################
# Function: nb_read_cert_inputs
# Description: For a custom domain: Let's Encrypt with the Cloudflare token
#              (NB_CERT_MODE=auto, NB_CLOUDFLARE_TOKEN) or a certificate and
#              key given by the user (NB_CERT_MODE=manual, NB_CERT_FILE,
#              NB_KEY_FILE: absolute paths, checked here)
################################################################################
nb_read_cert_inputs() {
    local v from_env from_env2
    echo "$MSG_NB_CUSTOM_DNS_INFO" | sed "s/@DOMAIN@/${NB_DOMAIN}/g"
    if [[ "$NB_DOMAIN" != *.*.* ]]; then
        msg_printf NB_DOMAIN_APEX_WARN "$NB_DOMAIN" >&2
    fi
    [[ -n "${MSL_NB_CERT_MODE:-}" ]] || echo "$MSG_NB_CERT_MODE_INFO"
    while true; do
        from_env="${MSL_NB_CERT_MODE:-}"
        v="$(nb_ask MSL_NB_CERT_MODE "$MSG_NB_CERT_MODE_PROMPT" "certificate (auto/manual)")"
        case "${v,,}" in
            y|yes|auto) NB_CERT_MODE=auto; break ;;
            n|no|manual) NB_CERT_MODE=manual; break ;;
        esac
        [[ -z "$from_env" ]] || { echo "MSL_NB_CERT_MODE must be auto or manual" >&2; exit 1; }
    done
    if [[ "$NB_CERT_MODE" == "auto" ]]; then
        [[ -n "${MSL_CLOUDFLARE_TOKEN:-}" ]] || echo "$MSG_NB_CF_TOKEN_INFO"
        while true; do
            from_env="${MSL_CLOUDFLARE_TOKEN:-}"
            v="$(nb_ask MSL_CLOUDFLARE_TOKEN "$MSG_NB_CF_TOKEN_PROMPT" "Cloudflare API token" secret)"
            if [[ "$v" =~ ^[A-Za-z0-9_-]{30,}$ ]]; then
                break
            fi
            echo "$MSG_NB_CF_TOKEN_INVALID" >&2
            [[ -z "$from_env" ]] || exit 1
        done
        NB_CLOUDFLARE_TOKEN="$v"
        return 0
    fi
    while true; do
        from_env="${MSL_NB_CERT_FILE:-}"
        from_env2="${MSL_NB_KEY_FILE:-}"
        NB_CERT_FILE="$(nb_ask MSL_NB_CERT_FILE "$MSG_NB_CERT_FILE_PROMPT" "certificate file")"
        NB_KEY_FILE="$(nb_ask MSL_NB_KEY_FILE "$MSG_NB_KEY_FILE_PROMPT" "key file")"
        NB_CERT_FILE="$(realpath -m -- "$NB_CERT_FILE")"
        NB_KEY_FILE="$(realpath -m -- "$NB_KEY_FILE")"
        if nb_check_manual_cert "$NB_CERT_FILE" "$NB_KEY_FILE" "$NB_DOMAIN"; then
            break
        fi
        [[ -z "$from_env" && -z "$from_env2" ]] || exit 1
    done
}

################################################################################
# Function: nb_read_inputs
# Description: Ask the NetBird settings (NetBird plan 2.1) into NB_DOMAIN,
#              NB_CERT_MODE (duckdns / auto: Let's Encrypt with Cloudflare /
#              manual) and its token or files, NB_IPV4_INBOUND (yes / no),
#              NB_OWNER_EMAIL. Invalid values are asked again (or exit if they
#              came from the environment).
################################################################################
nb_read_inputs() {
    local v from_env
    echo ""
    echo "$MSG_NB_INPUT_TITLE"
    while true; do
        from_env="${MSL_NB_DOMAIN:-}"
        v="$(nb_ask MSL_NB_DOMAIN "$MSG_NB_DOMAIN_PROMPT" "domain")"
        v="${v,,}"
        if [[ "$v" =~ ^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,}$ ]]; then
            break
        fi
        msg_printf NB_DOMAIN_INVALID "$v" >&2
        [[ -z "$from_env" ]] || exit 1
    done
    NB_DOMAIN="$v"
    if [[ "$NB_DOMAIN" == *.duckdns.org ]]; then
        NB_CERT_MODE=duckdns
        while true; do
            from_env="${MSL_DUCKDNS_TOKEN:-}"
            v="$(nb_ask MSL_DUCKDNS_TOKEN "$MSG_NB_DUCKDNS_TOKEN_PROMPT" "DuckDNS token" secret)"
            if [[ "${v,,}" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]]; then
                break
            fi
            echo "$MSG_NB_DUCKDNS_TOKEN_INVALID" >&2
            [[ -z "$from_env" ]] || exit 1
        done
        NB_DUCKDNS_TOKEN="$v"
    else
        nb_read_cert_inputs
    fi
    [[ -n "${MSL_NB_IPV4_INBOUND:-}" ]] || echo "$MSG_NB_IPV4_INBOUND_INFO"
    while true; do
        from_env="${MSL_NB_IPV4_INBOUND:-}"
        v="$(nb_ask MSL_NB_IPV4_INBOUND "$MSG_NB_IPV4_INBOUND_PROMPT" "incoming IPv4 (yes/no)")"
        case "${v,,}" in
            y|yes) NB_IPV4_INBOUND=yes; break ;;
            n|no) NB_IPV4_INBOUND=no; break ;;
        esac
        [[ -z "$from_env" ]] || { echo "MSL_NB_IPV4_INBOUND must be yes or no" >&2; exit 1; }
    done
    while true; do
        from_env="${MSL_NB_OWNER_EMAIL:-}"
        v="$(nb_ask MSL_NB_OWNER_EMAIL "$MSG_NB_EMAIL_PROMPT" "owner e-mail")"
        if [[ "$v" =~ ^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$ ]]; then
            break
        fi
        msg_printf NB_EMAIL_INVALID "$v" >&2
        [[ -z "$from_env" ]] || exit 1
    done
    NB_OWNER_EMAIL="$v"
    # Allowed countries of the access guard (not asked; REVIEW_NOTES F-45):
    # MSL_NB_COUNTRIES or, when empty, decided by 0212 from the time zone
    if ! NB_COUNTRIES="$(nb_countries_normalize "${MSL_NB_COUNTRIES:-}")"; then
        msg_printf NB_COUNTRIES_INVALID "${MSL_NB_COUNTRIES:-}" >&2
        exit 1
    fi
    # The tokens are not logged
    log_info "NetBird settings: domain ${NB_DOMAIN}, certificate ${NB_CERT_MODE}, incoming IPv4 ${NB_IPV4_INBOUND}, owner ${NB_OWNER_EMAIL}, countries ${NB_COUNTRIES:-(time zone)}"
}

################################################################################
# Function: nb_ct_global_ipv6
# Description: The stable global IPv6 address of eth0 of the NetBird CT ($1)
#              (as global_ipv6 of lib/netbird_ct/ct_install.sh), or "?"
################################################################################
nb_ct_global_ipv6() {
    local v6
    v6="$(pct exec "$1" -- ip -6 -o addr show dev eth0 scope global 2>/dev/null \
        | grep -v -e temporary -e deprecated | awk '{print $4}' | cut -d/ -f1 \
        | grep -vi '^f[cd]' | head -n 1 || true)"
    printf '%s' "${v6:-?}"
}

################################################################################
# Function: nb_print_guard
# Description: The allowed countries of the access guard and how they were
#              decided (/etc/msl-netbird/guard.conf of the CT $1; REVIEW_NOTES
#              F-45), with the command to add a country
################################################################################
nb_print_guard() {
    local conf filter countries src how
    conf="$(pct exec "$1" -- cat /etc/msl-netbird/guard.conf 2>/dev/null || true)"
    filter="$(sed -n 's/^FILTER=//p' <<<"$conf")"
    countries="$(sed -n 's/^COUNTRIES=//p' <<<"$conf")"
    src="$(sed -n 's/^SOURCE=//p' <<<"$conf")"
    case "$src" in
        env) how="$MSG_NB_GUARD_SRC_ENV" ;;
        restored) how="$MSG_NB_GUARD_SRC_RESTORED" ;;
        timezone\ *) how="$(msg_printf NB_GUARD_SRC_TIMEZONE "${src#timezone }")" ;;
        ipv4\ *|ipv6\ *) how="$(msg_printf NB_GUARD_SRC_ADDRESS "${src#* }")" ;;
        *) how="$src" ;;
    esac
    if [[ "$filter" == "on" ]]; then
        msg_printf NB_DONE_GUARD "$countries" "$how"
    elif [[ "$src" == "none" ]]; then
        echo "$MSG_NB_DONE_GUARD_UNDECIDED"
    elif [[ -n "$conf" ]]; then
        msg_printf NB_DONE_GUARD_OFF "$how"
    fi
}

################################################################################
# Function: nb_print_done
# Description: Final guidance of NetBird (NetBird plan D-7 / D-26): the
#              dashboard, where the credentials are, the LAN access without
#              hairpin NAT, the allowed countries, and the incoming IPv6 with
#              DS-Lite
################################################################################
nb_print_done() {
    local ctid port udp_port pt_ig_ip
    vpn_record_read && ctid="$VPN_RECORD_VMID" || ctid="?"
    port="$(msl_env_file_value .env NB_TCP_PORT)"
    udp_port="$(msl_env_file_value .env NB_UDP_PORT)"
    pt_ig_ip="$(msl_env_file_value .env PT_IG_IP)"
    echo ""
    echo "=========================================="
    msg_printf NB_DONE "$NB_DOMAIN" "$port" "$ctid" "$ctid" "$MSG_NB_GUIDE_URL"
    echo ""
    msg_printf NB_DONE_LAN "$NB_DOMAIN" "$NB_DOMAIN" "$pt_ig_ip" "$pt_ig_ip" "$NB_DOMAIN" "$NB_DOMAIN"
    echo ""
    nb_print_guard "$ctid"
    if [[ "$NB_CERT_MODE" == "manual" ]]; then
        echo ""
        msg_printf NB_DONE_MANUAL_CERT "$(openssl x509 -in "$NB_CERT_FILE" -noout -enddate | cut -d= -f2)" "$ctid"
    fi
    echo "=========================================="
    if [[ "$NB_IPV4_INBOUND" == "no" ]]; then
        # The router lets the clients reach the CT over IPv6 (manual; the
        # address changes when 02 creates the CT again, REVIEW_NOTES F-38)
        prompt_router_ipv6_inbound "$(nb_ct_global_ipv6 "$ctid")" "$port" "$udp_port"
    fi
    echo ""
}

# The previous VPN server must be on this node (pct / qm see this node only;
# REVIEW_NOTES F-37): checked before the inputs, nothing changed
if vpn_record_read; then
    vpn_server_require_local "$VPN_RECORD_VMID" "$VPN_RECORD_TYPE"
fi

# VPN server type of the .env
vpn_type="$(msl_env_file_value .env VPN_TYPE)"
case "$vpn_type" in
    pritunl) ;;
    netbird) nb_read_inputs ;;
    *)
        log_error "VPN_TYPE=${vpn_type} in .env is not supported by this version"
        echo "[ERROR] $(msg_printf VPN_TYPE_UNSUPPORTED "$vpn_type")" >&2
        exit 1
        ;;
esac

# A VPN server of the other type made by the previous run is removed first
# (the scripts of the same type remove their previous server themselves)
if vpn_record_read && [[ "$VPN_RECORD_TYPE" != "$vpn_type" ]]; then
    case "$VPN_RECORD_TYPE" in
        pritunl)
            msg_printf NB_PREV_PRITUNL_DESTROY "$VPN_RECORD_VMID"
            ./0201_createPritunlVM.sh "$LANG_ARG" --destroy || { log_error "0201 --destroy failed"; exit 1; }
            ;;
        netbird)
            msg_printf NB_PREV_NETBIRD_DESTROY "$VPN_RECORD_VMID"
            ./0211_createNetBirdCT.sh "$LANG_ARG" --destroy || { log_error "0211 --destroy failed"; exit 1; }
            ;;
    esac
fi

load_phase_uuid_or_exit "$LANG_ARG"
post_phase_probe_token "$LANG_ARG" "02_start"

if [[ "$vpn_type" == "netbird" ]]; then
    ############################################################################
    # Phase 2.1 (NetBird): Deploy the NetBird CT
    ############################################################################
    echo ""
    echo "=========================================="
    if [[ "$LANG_ARG" == "jp" ]]; then
        echo "フェーズ 2.1: NetBird の CT の作成"
    else
        echo "Phase 2.1: NetBird CT Deployment"
    fi
    echo "=========================================="
    echo ""
    if ! MSL_NB_IPV4_INBOUND="$NB_IPV4_INBOUND" ./0211_createNetBirdCT.sh "$LANG_ARG"; then
        if [[ "$LANG_ARG" == "jp" ]]; then
            echo ""
            echo "エラー: NetBird の CT の作成が失敗しました"
            echo "詳細はログを確認してください: logs/"
        else
            echo ""
            echo "ERROR: NetBird CT deployment failed"
            echo "Check logs for details: logs/"
        fi
        exit 1
    fi
    ############################################################################
    # Phase 2.2 (NetBird): Configure the NetBird server (the token is given in
    # the environment of 0212 only)
    ############################################################################
    echo ""
    echo "=========================================="
    if [[ "$LANG_ARG" == "jp" ]]; then
        echo "フェーズ 2.2: NetBird の設定"
    else
        echo "Phase 2.2: NetBird Configuration"
    fi
    echo "=========================================="
    echo ""
    if ! MSL_NB_DOMAIN="$NB_DOMAIN" MSL_NB_CERT_MODE="$NB_CERT_MODE" MSL_DUCKDNS_TOKEN="$NB_DUCKDNS_TOKEN" \
            MSL_CLOUDFLARE_TOKEN="$NB_CLOUDFLARE_TOKEN" MSL_NB_CERT_FILE="$NB_CERT_FILE" \
            MSL_NB_KEY_FILE="$NB_KEY_FILE" MSL_NB_IPV4_INBOUND="$NB_IPV4_INBOUND" \
            MSL_NB_OWNER_EMAIL="$NB_OWNER_EMAIL" MSL_NB_NO_RESTORE="$NO_RESTORE" MSL_NB_COUNTRIES="$NB_COUNTRIES" \
            ./0212_configureNetBird.sh "$LANG_ARG"; then
        if [[ "$LANG_ARG" == "jp" ]]; then
            echo ""
            echo "エラー: NetBird の設定が失敗しました"
            echo "詳細はログを確認してください: logs/"
        else
            echo ""
            echo "ERROR: NetBird configuration failed"
            echo "Check logs for details: logs/"
        fi
        exit 1
    fi
    nb_print_done
    post_phase_probe_token "$LANG_ARG" "02_done"
    exit 0
fi

################################################################################
# Phase 2.1: Deploy Pritunl VM
################################################################################
echo ""
echo "=========================================="
if [[ "$LANG_ARG" == "jp" ]]; then
    echo "フェーズ 2.1: Pritunl VM デプロイ"
else
    echo "Phase 2.1: Pritunl VM Deployment"
fi
echo "=========================================="
echo ""

if ! ./0201_createPritunlVM.sh "$LANG_ARG"; then
    if [[ "$LANG_ARG" == "jp" ]]; then
        echo ""
        echo "エラー: Pritunl VM デプロイが失敗しました"
        echo "詳細はログを確認してください: logs/"
    else
        echo ""
        echo "ERROR: Pritunl VM deployment failed"
        echo "Check logs for details: logs/"
    fi
    exit 1
fi

################################################################################
# Phase 2.2: Configure Pritunl
################################################################################
echo ""
echo "=========================================="
if [[ "$LANG_ARG" == "jp" ]]; then
    echo "フェーズ 2.2: Pritunl 設定"
else
    echo "Phase 2.2: Pritunl Configuration"
fi
echo "=========================================="
echo ""

if ! ./0202_configurePritunl.sh "$LANG_ARG"; then
    if [[ "$LANG_ARG" == "jp" ]]; then
        echo ""
        echo "エラー: Pritunl 設定が失敗しました"
        echo "詳細はログを確認してください: logs/"
    else
        echo ""
        echo "ERROR: Pritunl configuration failed"
        echo "Check logs for details: logs/"
    fi
    exit 1
fi

################################################################################
# Phase 2 Complete
################################################################################
echo ""
echo "=========================================="
if [[ "$LANG_ARG" == "jp" ]]; then
    echo "フェーズ 2 完了: VPN セットアップ成功"
    echo ""
    echo "セットアップ完了！"
else
    echo "Phase 2 Complete: VPN Setup Successful"
    echo ""
    echo "Setup Complete!"
fi
echo "=========================================="
echo ""

post_phase_probe_token "$LANG_ARG" "02_done"

exit 0
