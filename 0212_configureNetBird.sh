#!/bin/bash
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2026 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: 0212_configureNetBird.sh
# Purpose: Configure the NetBird server in the NetBird CT made by 0211:
#          the OS update of the CT (rebooted near the end), DuckDNS (registration, timer) or the records of a custom domain
#          (at Cloudflare with auto: set and kept by a timer; DNS check), the
#          certbot dry run, Docker, the NetBird server
#          (getting-started.sh and the rewrites), its initialization through
#          the API, the certificate (saved one, a new one from Let's Encrypt
#          with DuckDNS or Cloudflare, or the one of the user), Nginx, the
#          routing peer, the access guard (allowed countries, login ban), the
#          reboot, the checks, the saved certificate on the host and the
#          notes of the CT.
#
# Main functions/commands used:
#   - show_public_ipv4: The public IPv4 detected by DuckDNS or Cloudflare (in
#     the CT)
#   - place_duckdns_token / place_cloudflare_token: The token to the CT over
#     stdin (root 0600)
#   - push_manual_certificate: The certificate and key of the user to the CT
#   - run_ct_step: lib/netbird_ct/ct_install.sh <step> in the CT, output with a
#     [CT] prefix in the log
#   - push_saved_certificate / save_certificate: nb_cert_backup/<domain>/
#     letsencrypt.tar.gz (NetBird plan Q-27; removed by 99)
#   - check_dashboard_from_host / check_nginx_port: LAN and port forward checks
#     (the port forward before the access guard: the probe server may be
#     outside the allowed countries)
#   - host_timezone: the time zone of this host for the allowed country of the
#     access guard (step guard in the CT; REVIEW_NOTES F-44, F-45)
#   - write_ct_notes: the values of the CT and the owner and SSH credentials
#     in the CT notes
#   - install_mslnb: the maintenance command /usr/local/bin/mslnb and
#     /var/lib/mslsetup/netbird.env
#   - decide_restore / push_saved_data: the data saved by 0211 from the
#     previous CT (nb_data_backup/<domain>/, REVIEW_NOTES F-56) is restored
#     (step restore-data in place of api-init) when all the values it
#     depends on are the same (nb_restore_values) and --no-restore is not
#     given (MSL_NB_NO_RESTORE=1 from 02)
#
# Dependencies:
#   - lib/common.sh, lib/messages_*.sh
#   - The NetBird CT recorded by 0211 (.last_created_vmid, VPN_TYPE=netbird)
#   - mslnb (installed in /usr/local/bin)
#   - Environment (set by 02_vpnSetup.sh): MSL_NB_DOMAIN, MSL_NB_IPV4_INBOUND
#     (yes|no), MSL_NB_OWNER_EMAIL, MSL_NB_CERT_MODE (duckdns|auto|manual) and
#     by the mode MSL_DUCKDNS_TOKEN, MSL_CLOUDFLARE_TOKEN (auto: Let's Encrypt
#     with Cloudflare DNS-01) or MSL_NB_CERT_FILE / MSL_NB_KEY_FILE (manual:
#     checked by 02), MSL_NB_NO_RESTORE=1 (02 --no-restore),
#     MSL_NB_COUNTRIES (the allowed countries: "JP,PH" or none; empty: the
#     time zone of this host).
#     MSL_NB_RESTORE_FORCE_FAIL=1 makes the restore fail (test; not documented)
#
# Usage:
#   ./0212_configureNetBird.sh [en|jp]
#
# Notes:
#   - The token (DuckDNS or Cloudflare) is kept in the environment of this
#     process only; it is given
#     to the CT on stdin and never written to the host, a log or a command line.
#   - The owner password and the setup key of the routing peer are made in
#     the CT (/etc/msl-netbird, root 0600); the PAT used for the
#     initialization is revoked in the CT. The setup key is removed after the
#     registration; the password is moved to the CT notes (the only place,
#     as the Pritunl VM notes).
#   - The CT gets /etc/msl-netbird/build.env (the values of nb_restore_values)
#     at the start and /etc/msl-netbird/setup.done at the end: 0211 saves the
#     data of a CT only when its setup finished (a failed or interrupted run
#     does not replace a good backup).
#   - A failure after the restore started stops with the guidance of
#     MSG_NB_RESTORE_FAILED (the saved data stays; ./02_vpnSetup.sh
#     --no-restore creates a new server). Nothing is rebuilt automatically.
#   - nb_cert_backup/ holds the Let's Encrypt files (private key included):
#     root 0700 / 0600. Only a newly issued certificate is saved (not a
#     manual one: the user keeps it).
#   - The public IPv4 (A record) is detected by DuckDNS from the source of
#     the request (Cloudflare with auto: cdn-cgi/trace), for the first
#     registration as for the timer, so that the registration, the DNS check
#     and the updates use the same value.
################################################################################

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

MSL_LANG="${1:-en}"
case "$MSL_LANG" in
    en|jp) ;;
    *) echo "Usage: $0 [en|jp]"; exit 1 ;;
esac
export MSL_LANG

source lib/common.sh
source "lib/messages_${MSL_LANG}.sh"

readonly CT_INSTALL_DIR="/root/msl-install"
readonly CT_FILES=(
    "${SCRIPT_DIR}/lib/netbird_ct/ct_install.sh"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-duckdns-update.sh"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-duckdns-update.service"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-duckdns-update.timer"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-cloudflare-dns.sh"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-cloudflare-dns.service"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-cloudflare-dns.timer"
    "${SCRIPT_DIR}/lib/netbird_ct/nb_patch.py"
    "${SCRIPT_DIR}/lib/netbird_ct/nb_api_init.py"
    "${SCRIPT_DIR}/lib/netbird_ct/nb_restore_secrets.py"
    "${SCRIPT_DIR}/lib/netbird_ct/nginx-netbird.conf.tmpl"
    "${SCRIPT_DIR}/lib/netbird_ct/nginx-netbird-common.conf"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-netbird-check.sh"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-netbird-update.sh"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-netbird-check.service"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-netbird-check.timer"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-certbot-renew.service"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-certbot-renew.timer"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-certbot-deploy-reload-nginx.sh"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-netbird-guard.py"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-netbird-guard.service"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-netbird-guard-update.service"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-netbird-guard-update.timer"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-netbird-guard-cut.service"
    "${SCRIPT_DIR}/lib/netbird_ct/msl-netbird-guard-cut.timer"
    "${SCRIPT_DIR}/lib/netbird_ct/fail2ban-msl-netbird.jail"
    "${SCRIPT_DIR}/lib/netbird_ct/fail2ban-msl-netbird-login.filter"
    "${SCRIPT_DIR}/lib/netbird_ct/fail2ban-msl-netbird-guard.action"
    "${SCRIPT_DIR}/lib/netbird_ct/fail2ban-msl-netbird.dropin"
    "${SCRIPT_DIR}/lib/msl_probe.py"
    "${SCRIPT_DIR}/.env"
)

readonly NB_CERT_BACKUP_DIR="${SCRIPT_DIR}/nb_cert_backup"
# stderr of certbot in the CT (ct_install.sh CERTBOT_STDERR)
readonly CT_CERTBOT_STDERR=/var/log/msl-netbird/certbot-stderr.log
# The probe server (msl_probe.py connects to its default URL)
readonly PROBE_HOST="msl-setup-probe.zelogx.com"
# In /tmp: the AppArmor profile of tcpdump (Ubuntu) denies writing elsewhere,
# also to a file opened by the shell (/run/msl-netbird/ gave an empty file)
readonly CT_PROBE_SYN_FILE="/tmp/msl-probe-syn.txt"
readonly CT_CERT_TAR="/root/msl-letsencrypt.tar.gz"
readonly CT_BUILD_ENV=/etc/msl-netbird/build.env
readonly CT_SETUP_DONE=/etc/msl-netbird/setup.done
# Set by decide_restore: yes when the saved data is restored (REVIEW_NOTES F-56)
NB_RESTORE=no
NB_RESTORE_STARTED=false

setup_logging "0212_configureNetBird"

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
# Function: stream_ct_output
# Description: Show each line read from stdin on the console and append it to
#              the log file with a [CT] prefix (as stream_vm_output of Pritunl)
################################################################################
stream_ct_output() {
    local line ts
    while IFS= read -r line || [[ -n "${line}" ]]; do
        printf '%s\n' "${line}"
        printf -v ts '%(%Y-%m-%d %H:%M:%S)T' -1
        printf '[CT] [%s] %s\n' "${ts}" "${line}" >> "${LOG_FILE}"
    done
}

################################################################################
# Function: collect_ct_stderr
# Description: Move the stderr of certbot kept in the CT
#              (/var/log/msl-netbird/certbot-stderr.log, written by
#              ct_install.sh certbot_run) to the log file with a [CT stderr]
#              prefix, then remove it in the CT. Shown on the console too
#              when the step failed ($1 != 0), so that the error is not
#              hidden. Warnings of a successful step stay in the log only
#              (REVIEW_NOTES F-41).
################################################################################
collect_ct_stderr() {
    local rc="$1" out line ts
    out="$(ct_exec "$CTID" cat "$CT_CERTBOT_STDERR" 2>/dev/null || true)"
    [[ -n "$out" ]] || return 0
    printf -v ts '%(%Y-%m-%d %H:%M:%S)T' -1
    while IFS= read -r line; do
        printf '[CT stderr] [%s] %s\n' "$ts" "$line" >>"$LOG_FILE"
    done <<<"$out"
    if [[ "$rc" -ne 0 ]]; then
        printf '%s\n' "$out" >&2
    fi
    ct_exec "$CTID" rm -f "$CT_CERTBOT_STDERR" || log_warn "Failed to remove ${CT_CERTBOT_STDERR} in CT ${CTID}"
}

################################################################################
# Function: run_ct_step
# Description: Run one step of ct_install.sh in the CT with the NetBird values
#              in its environment (no secret); dies on failure (the files are
#              kept in the CT for inspection)
################################################################################
run_ct_step() {
    local step="$1" rc=0
    log_info "CT step: ${step}"
    ct_exec "$CTID" env NB_DOMAIN="$NB_DOMAIN" NB_IPV4_INBOUND="$NB_IPV4_INBOUND" \
        NB_TCP_PORT="$NB_TCP_PORT" NB_OWNER_EMAIL="$NB_OWNER_EMAIL" NB_CERT_MODE="$NB_CERT_MODE" \
        NB_GUARD_COUNTRIES="$NB_GUARD_COUNTRIES" NB_HOST_TZ="$NB_HOST_TZ" \
        MSL_NB_RESTORE_FORCE_FAIL="${MSL_NB_RESTORE_FORCE_FAIL:-}" \
        bash "${CT_INSTALL_DIR}/ct_install.sh" "$step" 2>&1 \
        | stream_ct_output || rc=$?
    collect_ct_stderr "$rc"
    if [[ "$rc" -ne 0 ]]; then
        msg_printf NB_CFG_STEP_FAILED "$step" "$CTID" >&2
        die "CT step ${step} failed (exit ${rc}); files kept in CT ${CTID}:${CT_INSTALL_DIR}"
    fi
}

################################################################################
# Function: is_global_ipv4
# Description: True if the address is a global (public) IPv4 address
################################################################################
is_global_ipv4() {
    python3 -c 'import ipaddress, sys
a = ipaddress.ip_address(sys.argv[1])
sys.exit(0 if a.version == 4 and a.is_global else 1)' "$1" 2>/dev/null
}

################################################################################
# Function: show_public_ipv4
# Description: Show the public IPv4 detected in the duckdns or
#              cloudflare-dns step (/run/msl-netbird/public-ipv4 in the CT;
#              $1: DuckDNS or Cloudflare). Dies if it is not a global address
#              (a safety check; CGNAT is not seen here, only by the port
#              forward check of 0211).
################################################################################
show_public_ipv4() {
    local source="$1" ipv4
    ipv4="$(ct_exec "$CTID" cat /run/msl-netbird/public-ipv4 2>/dev/null || true)"
    if ! is_global_ipv4 "$ipv4"; then
        msg_printf NB_CFG_PUBLIC_IP_NOT_GLOBAL "$source" "${ipv4:-(none)}" >&2
        die "Public IPv4 detected by ${source} is not a global address: ${ipv4:-(none)}"
    fi
    msg_printf NB_CFG_PUBLIC_IP "$ipv4" "$source"
    log_info "Public IPv4: ${ipv4} (detected by ${source})"
}

################################################################################
# Function: place_duckdns_token
# Description: Write the DuckDNS token to the CT over stdin: duckdns.token (for
#              msl-duckdns-update) and duckdns.ini (for certbot), root 0600 in
#              a 0700 directory. Nothing on the host, the log or argv.
################################################################################
place_duckdns_token() {
    printf '%s' "$MSL_DUCKDNS_TOKEN" | ct_exec "$CTID" bash -c 'set -e
        umask 077
        mkdir -p /etc/msl-netbird
        chmod 0700 /etc/msl-netbird
        cat > /etc/msl-netbird/duckdns.token
        printf "dns_duckdns_token=%s\n" "$(cat /etc/msl-netbird/duckdns.token)" > /etc/msl-netbird/duckdns.ini' \
        || die "Failed to place the DuckDNS token in CT ${CTID}"
    log_info "DuckDNS token placed in CT ${CTID}:/etc/msl-netbird (0600)"
}

################################################################################
# Function: place_cloudflare_token
# Description: Write the Cloudflare API token to the CT over stdin as the
#              credentials of certbot-dns-cloudflare (cloudflare.ini, root 0600
#              in a 0700 directory; also used by the renewals). Nothing on the
#              host, the log or argv.
################################################################################
place_cloudflare_token() {
    printf '%s' "$MSL_CLOUDFLARE_TOKEN" | ct_exec "$CTID" bash -c 'set -e
        umask 077
        mkdir -p /etc/msl-netbird
        chmod 0700 /etc/msl-netbird
        printf "dns_cloudflare_api_token = %s\n" "$(cat)" > /etc/msl-netbird/cloudflare.ini' \
        || die "Failed to place the Cloudflare token in CT ${CTID}"
    log_info "Cloudflare token placed in CT ${CTID}:/etc/msl-netbird/cloudflare.ini (0600)"
}

################################################################################
# Function: push_manual_certificate
# Description: Give the certificate and key of the user (checked by 02) to the
#              CT; the step cert installs them
################################################################################
push_manual_certificate() {
    pct push "$CTID" "$MSL_NB_CERT_FILE" "${CT_INSTALL_DIR}/manual-fullchain.pem" --perms 0644 \
        || die "Failed to copy ${MSL_NB_CERT_FILE} to CT ${CTID}"
    pct push "$CTID" "$MSL_NB_KEY_FILE" "${CT_INSTALL_DIR}/manual-privkey.pem" --perms 0600 \
        || die "Failed to copy ${MSL_NB_KEY_FILE} to CT ${CTID}"
    log_info "Manual certificate pushed to CT ${CTID}: ${MSL_NB_CERT_FILE}, key ${MSL_NB_KEY_FILE}"
}

################################################################################
# Function: ct_global_ipv6
# Description: The global IPv6 address of the CT (as the CT steps see it)
################################################################################
ct_global_ipv6() {
    ct_exec "$CTID" bash "${CT_INSTALL_DIR}/ct_install.sh" print-ipv6 2>/dev/null || true
}

################################################################################
# Function: push_saved_certificate
# Description: Give the saved certificate of the domain (if any) to the CT;
#              the steps certbot-dryrun (skips the dry run) and cert decide
#              whether it is still usable
################################################################################
push_saved_certificate() {
    local tarball="${NB_CERT_BACKUP_DIR}/${NB_DOMAIN}/letsencrypt.tar.gz"
    if [[ -s "$tarball" ]]; then
        pct push "$CTID" "$tarball" "${CT_INSTALL_DIR}/letsencrypt.tar.gz" --perms 0600
        log_info "Saved certificate pushed to CT ${CTID}: ${tarball}"
    else
        log_info "No saved certificate for ${NB_DOMAIN}"
    fi
}

################################################################################
# Function: save_certificate
# Description: Save /etc/letsencrypt of the CT (a newly issued certificate)
#              to nb_cert_backup/<domain>/letsencrypt.tar.gz (root 0700/0600),
#              so that running 02 again reuses it (Let's Encrypt rate limits)
################################################################################
save_certificate() {
    local dir="${NB_CERT_BACKUP_DIR}/${NB_DOMAIN}"
    ct_exec "$CTID" tar -czf "$CT_CERT_TAR" -C / etc/letsencrypt
    (umask 077 && mkdir -p "$dir")
    chmod 0700 "$NB_CERT_BACKUP_DIR" "$dir"
    pct pull "$CTID" "$CT_CERT_TAR" "${dir}/letsencrypt.tar.gz.tmp"
    chmod 0600 "${dir}/letsencrypt.tar.gz.tmp"
    mv -f "${dir}/letsencrypt.tar.gz.tmp" "${dir}/letsencrypt.tar.gz"
    ct_exec "$CTID" rm -f /root/msl-letsencrypt.tar.gz || log_warn "Failed to remove ${CT_CERT_TAR} in CT ${CTID}"
    msg_printf NB_CFG_CERT_SAVED "${dir}/letsencrypt.tar.gz"
    log_info "Certificate saved: ${dir}/letsencrypt.tar.gz"
}

################################################################################
# Function: check_dashboard_from_host
# Description: The dashboard answers 200 from the MainLAN (this host) through
#              Nginx at PT_IG_IP on both names (the domain and admin.<domain>),
#              with the certificates verified
################################################################################
check_dashboard_from_host() {
    local code host url
    for host in "$NB_DOMAIN" "admin.${NB_DOMAIN}"; do
        url="https://${host}:${NB_TCP_PORT}/"
        code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 15 \
            --resolve "${host}:${NB_TCP_PORT}:${PT_IG_IP}" "$url" 2>>"$LOG_FILE" || true)"
        log_info "Dashboard ${url} from this host (${PT_IG_IP}): ${code}"
        if [[ "$code" != "200" ]]; then
            msg_printf NB_CFG_DASHBOARD_FAILED "$url" "$PT_IG_IP" "${code:-none}" >&2
            die "Dashboard ${url} via ${PT_IG_IP} answers ${code:-nothing} from this host"
        fi
        msg_printf NB_CHECK_OK "${url} (MainLAN -> ${PT_IG_IP})"
    done
}

################################################################################
# Function: check_nginx_port
# Description: The port forward of NB_TCP_PORT reaches Nginx: the probe
#              server connects (msl_probe.py tcp --connect-only; Nginx uses the
#              port). Not reachable: stop. The probe server unavailable: warn
#              and continue (as 0211). tcpdump in the CT records the SYNs to
#              the port during the probe for check_probe_source (the probe
#              starts when tcpdump is listening).
################################################################################
check_nginx_port() {
    local out rc=0 result message forward="${NB_TCP_PORT}/TCP"
    # shellcheck disable=SC2016
    out="$(ct_exec "$CTID" bash -c '
timeout 60 tcpdump -n -l -c 50 -i eth0 "tcp dst port $1 and (tcp[tcpflags] & (tcp-syn|tcp-ack)) == tcp-syn" >"$3" 2>"$3.err" &
for _ in $(seq 1 20); do
    grep -q "^listening on" "$3.err" 2>/dev/null && break
    sleep 0.5
done
rc=0
python3 "$2/msl_probe.py" tcp "$1" --connect-only || rc=$?
sleep 1
kill "$!" 2>/dev/null
wait 2>/dev/null
exit "$rc"' _ "$NB_TCP_PORT" "$CT_INSTALL_DIR" "$CT_PROBE_SYN_FILE" 2>&1)" || rc=$?
    log_info "Probe ${forward} (connect only): rc=${rc} ${out}"
    result="$(jq -r '.result // empty' <<<"$out" 2>/dev/null || true)"
    message="$(jq -r '.message // empty' <<<"$out" 2>/dev/null || true)"
    if [[ "$rc" -eq 0 && "$result" == "ok" ]]; then
        msg_printf NB_CHECK_OK "${forward} -> ${PT_IG_IP} (Nginx)"
        check_probe_source
    elif [[ "$rc" -eq 1 ]]; then
        msg_printf NB_CHECK_FAIL "${forward} -> ${PT_IG_IP} (Nginx)"
        msg_printf NB_PORT_CHECK_FAILED "$forward" "${message:-$out}" "$forward" "$PT_IG_IP" >&2
        die "Port forward ${forward} does not reach Nginx in the NetBird CT"
    else
        msg_printf NB_PORT_CHECK_UNAVAILABLE "$forward" "${message:-$out}"
        log_warn "Port forward ${forward} not checked: ${message:-$out}"
    fi
}

################################################################################
# Function: check_probe_source
# Description: The source addresses Nginx saw during the probe (REVIEW_NOTES
#              F-31). Nginx allows the dashboard and the API to the private
#              networks except ML_GW, so a router that rewrites the source of
#              the port forward to a private address other than ML_GW (e.g. an
#              upstream router) would open them to the Internet. The probe
#              connection sends no data, so every SYN of the probe time is
#              judged: a public source (the probe, not rewritten): OK; ML_GW:
#              warn (denied by Nginx); else an RFC1918 source outside
#              ML_CIDR (admin source of Nginx): stop; else (LAN clients of
#              ML_CIDR only, nothing recorded): not judged. A probe
#              server inside the LAN (no router on the way): not judged.
################################################################################
check_probe_source() {
    local syn srcs probe_ip verdict
    syn="$(ct_exec "$CTID" cat "$CT_PROBE_SYN_FILE" 2>/dev/null || true)"
    # e.g. "12:00:00.000000 IP 203.0.113.5.40000 > 192.168.77.31.20051: Flags [S], ..."
    srcs="$(awk '$2 == "IP" {a = $3; sub(/\.[0-9]+$/, "", a); print a}' <<<"$syn" | sort -u | tr '\n' ' ')"
    srcs="${srcs% }"
    log_info "Sources of the SYNs during the probe: ${srcs:-none}"
    if [[ -z "$srcs" ]]; then
        log_info "tcpdump: $(ct_exec "$CTID" cat "${CT_PROBE_SYN_FILE}.err" 2>/dev/null | tr '\n' ' ' || true)"
    fi
    probe_ip="$(getent ahostsv4 "$PROBE_HOST" 2>/dev/null | awk '{print $1; exit}' || true)"
    if [[ -n "$probe_ip" ]] && ! is_global_ipv4 "$probe_ip"; then
        msg_printf NB_SRC_PROBE_IN_LAN "$PROBE_HOST" "$probe_ip" "${srcs:-none}"
        log_warn "Probe server ${PROBE_HOST} resolves to ${probe_ip} (not global): source rewriting not judged"
        return 0
    fi
    # shellcheck disable=SC2086
    verdict="$(python3 -c 'import ipaddress, sys
ml = ipaddress.ip_network(sys.argv[1], strict=False)
gw = ipaddress.ip_address(sys.argv[2])
srcs = [ipaddress.ip_address(a) for a in sys.argv[3:]]
rfc1918 = [ipaddress.ip_network(n) for n in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")]
other = [str(a) for a in srcs if a != gw and a not in ml and any(a in n for n in rfc1918)]
if gw in srcs:
    print("gw")
if any(a.is_global for a in srcs):
    print("ok")
elif gw not in srcs and other:
    print("rewritten " + other[0])
elif gw not in srcs:
    print("unknown")' "$(msl_env_file_value .env ML_CIDR)" "$ML_GW" $srcs)" \
        || die "Failed to judge the source addresses: ${srcs}"
    if grep -qx gw <<<"$verdict"; then
        msg_printf NB_SRC_ROUTER_GW "$ML_GW"
        log_warn "The router rewrites the source of the port forward to ${ML_GW} (ML_GW; denied by Nginx)"
    fi
    case "$(grep -vx gw <<<"$verdict" || true)" in
        ok)
            msg_printf NB_CHECK_OK "source ${srcs} (not rewritten by the router)" ;;
        rewritten\ *)
            verdict="$(grep '^rewritten ' <<<"$verdict")"
            msg_printf NB_SRC_REWRITTEN "${verdict#rewritten }" "$ML_GW" >&2
            die "The port forward arrives from ${verdict#rewritten } (private, not ML_GW): the dashboard and the API would be open to the Internet" ;;
        unknown)
            echo "$MSG_NB_SRC_UNKNOWN"
            log_warn "Source of the probe connection not recorded (SYN sources: ${srcs:-none})" ;;
    esac
}

################################################################################
# Function: host_timezone
# Description: The time zone of this host (e.g. Asia/Tokyo): the base of the
#              allowed country of the access guard (REVIEW_NOTES F-45; the CT
#              has the same time zone, F-47). Empty if unknown.
################################################################################
host_timezone() {
    local tz
    tz="$(timedatectl show -p Timezone --value 2>/dev/null || true)"
    if [[ -z "$tz" ]]; then
        tz="$(readlink /etc/localtime 2>/dev/null | sed -n 's|^.*/zoneinfo/||p')"
    fi
    printf '%s' "$tz"
}

################################################################################
# Function: write_build_env
# Description: The values the data of this server depends on (nb_restore_values
#              of ./.env and the domain) to the CT as /etc/msl-netbird/
#              build.env (no secret). 0211 saves them with the data and reads
#              this file as the mark of a CT made by this version.
################################################################################
write_build_env() {
    nb_restore_values .env "$NB_DOMAIN" | ct_exec "$CTID" bash -c "set -e; umask 077
        mkdir -p /etc/msl-netbird; chmod 0700 /etc/msl-netbird; cat > '${CT_BUILD_ENV}'" \
        || die "Failed to write ${CT_BUILD_ENV} in CT ${CTID}"
    log_info "Wrote ${CT_BUILD_ENV} in CT ${CTID}"
}

################################################################################
# Function: decide_restore
# Description: Restore the data saved by 0211 (nb_data_backup/<domain>/) only
#              when every value of its meta.env is the same as now
#              (nb_restore_values; REVIEW_NOTES F-56) and --no-restore is not
#              given. Sets NB_RESTORE (yes|no) and tells which way and why.
#              The saved data is never removed here.
################################################################################
decide_restore() {
    local dir="${MSL_NB_DATA_BACKUP_DIR}/${NB_DOMAIN}" diff
    NB_RESTORE=no
    if [[ ! -s "${dir}/data.tar.gz" || ! -s "${dir}/meta.env" ]]; then
        log_info "No saved NetBird data for ${NB_DOMAIN}: new server"
        return 0
    fi
    if [[ "${MSL_NB_NO_RESTORE:-}" == "1" ]]; then
        msg_printf NB_RESTORE_SKIPPED_OPTION "$dir"
        log_info "Saved NetBird data in ${dir} not restored (--no-restore)"
        return 0
    fi
    # Keys whose value differs, or that are only on one side
    diff="$(python3 -c 'import sys
def read(p):
    d = {}
    for line in open(p):
        k, sep, v = line.rstrip("\n").partition("=")
        if sep:
            d[k] = v
    return d
a, b = read(sys.argv[1]), read(sys.argv[2])
print(" ".join(k for k in sorted(set(a) | set(b)) if a.get(k) != b.get(k)))' \
        "${dir}/meta.env" <(nb_restore_values .env "$NB_DOMAIN"))" || die "Failed to compare ${dir}/meta.env"
    if [[ -n "$diff" ]]; then
        msg_printf NB_RESTORE_MISMATCH "$dir" "$diff"
        log_info "Saved NetBird data in ${dir} not restored: different ${diff}"
        return 0
    fi
    NB_RESTORE=yes
    msg_printf NB_RESTORE_YES "$dir"
    log_info "Saved NetBird data in ${dir} will be restored"
}

################################################################################
# Function: push_saved_data
# Description: Give the saved data (data.tar.gz, secrets: 0600) to the CT for
#              the step restore-data
################################################################################
push_saved_data() {
    local tarball="${MSL_NB_DATA_BACKUP_DIR}/${NB_DOMAIN}/data.tar.gz"
    pct push "$CTID" "$tarball" "${CT_INSTALL_DIR}/nb-data.tar.gz" --perms 0600 \
        || die "Failed to copy ${tarball} to CT ${CTID}"
    log_info "Saved NetBird data pushed to CT ${CTID}: ${tarball}"
}

################################################################################
# Function: on_exit_restore
# Description: EXIT trap: a failure after the restore started (REVIEW_NOTES
#              F-56) gets the guidance: the saved data stays, and
#              ./02_vpnSetup.sh --no-restore creates a new server instead.
#              Nothing is rebuilt automatically.
################################################################################
on_exit_restore() {
    local rc=$?
    if [[ "$rc" -ne 0 && "$NB_RESTORE_STARTED" == true ]]; then
        echo "" >&2
        msg_printf NB_RESTORE_FAILED "${MSL_NB_DATA_BACKUP_DIR}/${NB_DOMAIN}" >&2
        log_error "Restoring the saved NetBird data failed; the saved data is kept"
    fi
    return "$rc"
}

################################################################################
# Function: install_mslnb
# Description: The maintenance command of the NetBird server on this host
#              (REVIEW_NOTES F-51 / F-55, hardening plan "mslnb"):
#              /usr/local/bin/mslnb and what it reads about the CT
#              (/var/lib/mslsetup/netbird.env, no secret). 0211 removes both
#              with the CT.
################################################################################
install_mslnb() {
    install -m 0755 "${SCRIPT_DIR}/mslnb" "$MSL_NB_CMD"
    install -d -m 0755 "$(dirname "$MSL_NB_HOST_ENV")"
    printf '# Written by 0212_configureNetBird.sh; read by mslnb. Removed with the CT by 0211.
CTID=%s
INSTALL_DIR=%s
NB_DOMAIN=%s
NB_TCP_PORT=%s
NB_CERT_MODE=%s
' \
        "$CTID" "$SCRIPT_DIR" "$NB_DOMAIN" "$NB_TCP_PORT" "$NB_CERT_MODE" > "${MSL_NB_HOST_ENV}.new"
    chmod 0644 "${MSL_NB_HOST_ENV}.new"
    mv -f "${MSL_NB_HOST_ENV}.new" "$MSL_NB_HOST_ENV"
    log_info "Installed ${MSL_NB_CMD} (${MSL_NB_HOST_ENV}: CT ${CTID})"
}

################################################################################
# Function: write_ct_notes
# Description: Write the configuration, the initial credentials and the
#              values of this CT to the CT notes (NetBird plan Q-16; as
#              save_config_to_vm_notes of Pritunl), then remove the password
#              files in the CT. The operation procedures are in the Operation
#              guide on the website (chapter 5; docs/OPERATION_GUIDE*.md):
#              the notes link to it (MSG_NB_GUIDE_URL; user decision
#              2026-12-13, REVIEW_NOTES F-42).
#              The text is lib/netbird_ct_notes_<lang>.md with @NAME@
#              replaced (the parts that depend on the DNS / certificate mode
#              are MSG_NB_NOTES_* of the messages). Proxmox limits the notes
#              to 8192 characters; pct decodes its arguments with the locale,
#              so it runs with LC_ALL=C.UTF-8 and the length is checked in
#              characters before writing (the password files stay in the CT
#              if the notes are not written).
#
# Main commands/functions used:
#   - pct set --description, ct_exec (owner / SSH passwords)
################################################################################
write_ct_notes() {
    local password admin_password tenants="" i t notes dns_note cert_note v6="" end="" key chars ipv4_text
    local template="${SCRIPT_DIR}/lib/netbird_ct_notes_${MSL_LANG}.md"
    local owner_email="$NB_OWNER_EMAIL" owner_note="$MSG_NB_NOTES_OWNER_CHANGE" owner_env
    local -A values
    [[ -f "$template" ]] || die "Notes template not found: ${template}"
    if [[ "$NB_RESTORE" == yes ]]; then
        # The owner is in the restored data: the credentials of the previous
        # notes (saved by 0211) if any (REVIEW_NOTES F-56)
        owner_env="${MSL_NB_DATA_BACKUP_DIR}/${NB_DOMAIN}/owner.env"
        password="$(msl_env_file_value "$owner_env" OWNER_PASSWORD 2>/dev/null || true)"
        owner_email="$(msl_env_file_value "$owner_env" OWNER_EMAIL 2>/dev/null || true)"
        owner_email="${owner_email:-$NB_OWNER_EMAIL}"
        password="${password:-$MSG_NB_NOTES_OWNER_PW_UNKNOWN}"
        owner_note="$MSG_NB_NOTES_OWNER_RESTORED"
    else
        password="$(ct_exec "$CTID" cat /etc/msl-netbird/owner.password)" \
            || die "Owner password not found in CT ${CTID}"
    fi
    admin_password="$(ct_exec "$CTID" cat /etc/msl-netbird/admin.password)" \
        || die "SSH password not found in CT ${CTID}"
    for ((i = 1; i <= NUM_PJ; i++)); do
        printf -v t '%02d' "$i"
        tenants+="    - ${t}: $(msl_env_file_value .env "PJ${t}_CIDR")"$'\n'
    done
    tenants="${tenants%$'\n'}"
    case "$NB_CERT_MODE" in
        duckdns)
            dns_note="$MSG_NB_NOTES_DNS_DUCKDNS"
            cert_note="$MSG_NB_NOTES_CERT_DUCKDNS"
            ;;
        cloudflare)
            cert_note="$MSG_NB_NOTES_CERT_CLOUDFLARE"
            ;;
        manual)
            end="$(ct_exec "$CTID" openssl x509 -in "/etc/msl-netbird/tls/${NB_DOMAIN}/fullchain.pem" -noout -enddate 2>/dev/null | cut -d= -f2)"
            cert_note="$MSG_NB_NOTES_CERT_MANUAL"
            ;;
    esac
    if [[ "$NB_CERT_MODE" != "duckdns" ]]; then
        if [[ "$NB_IPV4_INBOUND" == "yes" && "$NB_CERT_MODE" == "cloudflare" ]]; then
            dns_note="$MSG_NB_NOTES_DNS_CF_A"
        elif [[ "$NB_IPV4_INBOUND" == "yes" ]]; then
            dns_note="$MSG_NB_NOTES_DNS_CUSTOM_A"
        else
            v6="$(ct_global_ipv6)"
            if [[ "$NB_CERT_MODE" == "cloudflare" ]]; then
                dns_note="$MSG_NB_NOTES_DNS_CF_AAAA"
            else
                dns_note="$MSG_NB_NOTES_DNS_MANUAL_AAAA"
            fi
            dns_note+=$'\n'"$MSG_NB_NOTES_DNS_ROUTER_V6"
        fi
    fi
    if [[ "$NB_IPV4_INBOUND" == "yes" ]]; then
        ipv4_text="$MSG_NB_NOTES_IPV4_YES"
    else
        ipv4_text="$MSG_NB_NOTES_IPV4_NO"
    fi
    notes="$(<"$template")"
    # The parts first (they hold @NAME@ of the values below)
    notes="${notes//@DNS_NOTE@/"$dns_note"}"
    notes="${notes//@CERT_NOTE@/"$cert_note"}"
    notes="${notes//@OWNER_CHANGE_NOTE@/"$owner_note"}"
    values=(
        [DATE]="$(date '+%Y-%m-%d %H:%M')"
        [CTID]="$CTID"
        [PT_IG_IP]="$PT_IG_IP"
        [PT_EG_IP]="$(msl_env_file_value .env PT_EG_IP)"
        [ML_GW]="$ML_GW"
        [ML_CIDR]="$(msl_env_file_value .env ML_CIDR)"
        [PJALL_CIDR]="$(msl_env_file_value .env PJALL_CIDR)"
        [VPN_POOL]="$(msl_env_file_value .env VPN_POOL)"
        [VPN_DNS_IP]="$(msl_env_file_value .env VPN_DNS_IP)"
        [TENANTS]="$tenants"
        [NB_DOMAIN]="$NB_DOMAIN"
        [NB_TCP_PORT]="$NB_TCP_PORT"
        [NB_UDP_PORT]="$NB_UDP_PORT"
        [IPV4_INBOUND]="$ipv4_text"
        [OWNER_EMAIL]="$owner_email"
        [V6]="${v6:-?}"
        [CERT_END]="${end:-?}"
        [GUIDE_URL]="$MSG_NB_GUIDE_URL"
    )
    for key in "${!values[@]}"; do
        notes="${notes//@${key}@/"${values[$key]}"}"
    done
    # The passwords last: a value is never searched for a placeholder again
    notes="${notes//@ADMIN_PASSWORD@/"$admin_password"}"
    notes="${notes//@OWNER_PASSWORD@/"$password"}"
    # Characters, as pct counts them with a UTF-8 locale (it decodes the
    # arguments with the locale: pct set runs with LC_ALL=C.UTF-8 below)
    chars="$(LC_ALL=C.UTF-8 python3 -c 'import sys; print(len(sys.stdin.buffer.read().decode("utf-8")))' <<<"$notes")"
    chars=$((chars - 1))    # the newline added by <<<
    log_info "Notes of CT ${CTID}: ${chars} characters (${MSL_LANG})"
    if (( chars > 8192 )); then
        msg_printf NB_NOTES_TOO_LONG "$CTID" "$chars" 8192 >&2
        die "Notes of CT ${CTID} are ${chars} characters (limit 8192); not written, password files kept in the CT"
    fi
    LC_ALL=C.UTF-8 pct set "$CTID" --description "$notes" >/dev/null || die "Failed to write the notes of CT ${CTID}"
    ct_exec "$CTID" rm -f /etc/msl-netbird/owner.password /etc/msl-netbird/admin.password \
        || log_warn "Failed to remove the password files in CT ${CTID}"
    msg_printf NB_CFG_NOTES "$CTID" "$MSG_NB_GUIDE_URL"
    log_info "Notes of CT ${CTID} written (owner credentials); password file removed from the CT"
}

# ============================================================================
# Main
# ============================================================================
log_info "========================================="
log_info "Phase 2: NetBird configuration"
log_info "========================================="
echo "$MSG_NB_CFG_TITLE"

vpn_record_read && [[ "$VPN_RECORD_TYPE" == "netbird" ]] \
    || die "No NetBird CT recorded. Please run ./02_vpnSetup.sh first."
CTID="$VPN_RECORD_VMID"
pct status "$CTID" 2>/dev/null | grep -q running || die "NetBird CT ${CTID} is not running (pct start ${CTID})"

[[ -f .env ]] || die ".env not found"
msl_require_env_version .env
[[ "$(msl_env_file_value .env VPN_TYPE)" == "netbird" ]] || die "VPN_TYPE in .env is not netbird"
case "${MSL_NB_CERT_MODE:-}" in
    duckdns) NB_CERT_MODE=duckdns; mode_vars=(MSL_DUCKDNS_TOKEN) ;;
    auto) NB_CERT_MODE=cloudflare; mode_vars=(MSL_CLOUDFLARE_TOKEN) ;;
    manual) NB_CERT_MODE=manual; mode_vars=(MSL_NB_CERT_FILE MSL_NB_KEY_FILE) ;;
    *) die "MSL_NB_CERT_MODE is not duckdns, auto or manual (run ./02_vpnSetup.sh, which asks it)" ;;
esac
for var in MSL_NB_DOMAIN MSL_NB_IPV4_INBOUND MSL_NB_OWNER_EMAIL "${mode_vars[@]}"; do
    [[ -n "${!var:-}" ]] || die "${var} is not set (run ./02_vpnSetup.sh, which asks it)"
done
NB_DOMAIN="$MSL_NB_DOMAIN"
if [[ "$NB_CERT_MODE" == "duckdns" ]]; then
    [[ "$NB_DOMAIN" == *.duckdns.org ]] || die "MSL_NB_CERT_MODE=duckdns needs a *.duckdns.org domain: ${NB_DOMAIN}"
else
    [[ "$NB_DOMAIN" != *.duckdns.org ]] || die "A *.duckdns.org domain needs MSL_NB_CERT_MODE=duckdns: ${NB_DOMAIN}"
fi
NB_IPV4_INBOUND="$MSL_NB_IPV4_INBOUND"
NB_OWNER_EMAIL="$MSL_NB_OWNER_EMAIL"
# Allowed countries of the access guard (REVIEW_NOTES F-45): MSL_NB_COUNTRIES,
# else decided in the CT (the restored data, the time zone of this host, the
# public address)
NB_GUARD_COUNTRIES="$(nb_countries_normalize "${MSL_NB_COUNTRIES:-}")" \
    || die "MSL_NB_COUNTRIES is not a list of two-letter country codes or none: ${MSL_NB_COUNTRIES:-}"
NB_HOST_TZ="$(host_timezone)"
NB_TCP_PORT="$(msl_env_file_value .env NB_TCP_PORT)"
[[ "$NB_TCP_PORT" =~ ^[0-9]+$ ]] || die "NB_TCP_PORT in .env is not a port number: ${NB_TCP_PORT}"
NB_UDP_PORT="$(msl_env_file_value .env NB_UDP_PORT)"
PT_IG_IP="$(msl_env_file_value .env PT_IG_IP)"
ML_GW="$(msl_env_file_value .env ML_GW)"
NUM_PJ="$(msl_env_file_value .env NUM_PJ)"
[[ "$NB_DOMAIN" =~ ^[A-Za-z0-9.-]+$ ]] || die "Invalid domain: ${NB_DOMAIN}"
log_info "CT ${CTID}, domain ${NB_DOMAIN}, certificate ${NB_CERT_MODE}, incoming IPv4 ${NB_IPV4_INBOUND}, TCP port ${NB_TCP_PORT}, owner ${NB_OWNER_EMAIL}, countries ${NB_GUARD_COUNTRIES:-(decided in the CT)}, host time zone ${NB_HOST_TZ:-unknown}"

for f in "${CT_FILES[@]}"; do
    [[ -f "$f" ]] || die "File not found: ${f}"
done
ct_exec "$CTID" bash -c "rm -rf '${CT_INSTALL_DIR}' && mkdir -p '${CT_INSTALL_DIR}'"
for f in "${CT_FILES[@]}"; do
    pct push "$CTID" "$f" "${CT_INSTALL_DIR}/$(basename "$f")" --perms 0644
done
write_build_env
decide_restore
trap on_exit_restore EXIT

# 1. Packages, 2. the token or the manual certificate
echo "$MSG_NB_CFG_PREPARE"
run_ct_step prepare
case "$NB_CERT_MODE" in
    duckdns) place_duckdns_token ;;
    cloudflare) place_cloudflare_token ;;
    manual) push_manual_certificate ;;
esac

# 3. DNS. DuckDNS: first registration (the A record detected by DuckDNS), the
#    timer and the check at the DuckDNS name servers. Custom domain: the
#    records at their authoritative name servers; auto (Cloudflare): set
#    first by MSL (A = the public IPv4, or AAAA with DS-Lite) and kept by
#    msl-cloudflare-dns.timer; manual: the records of the user (with DS-Lite,
#    waits until the AAAA records are the IPv6 of this new CT)
if [[ "$NB_CERT_MODE" == "duckdns" ]]; then
    echo "$MSG_NB_CFG_DUCKDNS"
    run_ct_step duckdns
    if [[ "$NB_IPV4_INBOUND" == "yes" ]]; then
        show_public_ipv4 DuckDNS
    fi
    echo "$MSG_NB_CFG_DNS_CHECK"
elif [[ "$NB_CERT_MODE" == "cloudflare" ]]; then
    if [[ "$NB_IPV4_INBOUND" == "yes" ]]; then
        msg_printf NB_CFG_CF_A "$NB_DOMAIN" "$NB_DOMAIN"
        run_ct_step cloudflare-dns
        show_public_ipv4 Cloudflare
    else
        msg_printf NB_CFG_CF_AAAA "$NB_DOMAIN" "$NB_DOMAIN" "$(ct_global_ipv6)"
        run_ct_step cloudflare-dns
    fi
    msg_printf NB_CFG_DNS_CHECK_CUSTOM "$NB_DOMAIN" "$NB_DOMAIN"
elif [[ "$NB_IPV4_INBOUND" == "no" ]]; then
    msg_printf NB_CFG_DNS_AAAA_WAIT "$NB_DOMAIN" "$NB_DOMAIN" "$(ct_global_ipv6)"
else
    msg_printf NB_CFG_DNS_CHECK_CUSTOM "$NB_DOMAIN" "$NB_DOMAIN"
fi
run_ct_step dns-check

# 5. certbot dry run (staging): checks the token and DNS-01 without using the
#    rate limit of Let's Encrypt; the real certificate is taken later
#    (skipped in the CT when the saved certificates are usable)
if [[ "$NB_CERT_MODE" != "manual" ]]; then
    push_saved_certificate
    echo "$MSG_NB_CFG_CERTBOT"
    run_ct_step certbot-dryrun
fi

# 6. Docker and the NetBird server on 127.0.0.1 (no certificate needed)
echo "$MSG_NB_CFG_DOCKER"
run_ct_step docker
echo "$MSG_NB_CFG_SERVER"
run_ct_step netbird-server

# 7. Initialization through the API. Keep this before Nginx (the next steps):
#    /api/setup is open while the server runs with NB_SETUP_PAT_ENABLED.
#    Restored data (REVIEW_NOTES F-56): already initialized (no /api/setup,
#    no PAT): the saved databases and secrets instead
if [[ "$NB_RESTORE" == yes ]]; then
    echo "$MSG_NB_CFG_RESTORE"
    NB_RESTORE_STARTED=true
    push_saved_data
    run_ct_step restore-data
else
    echo "$MSG_NB_CFG_API"
    run_ct_step api-init
fi

# 8. Certificate: the saved one if still usable, else a new one (production);
#    manual: the one of the user (pushed in 2.)
if [[ "$NB_CERT_MODE" == "manual" ]]; then
    echo "$MSG_NB_CFG_CERT_MANUAL"
else
    echo "$MSG_NB_CFG_CERT"
fi
run_ct_step cert
CERT_SOURCE="$(ct_exec "$CTID" cat /etc/msl-netbird/cert.source 2>/dev/null || true)"
log_info "Certificate source: ${CERT_SOURCE}"

# 9. Nginx, and the dashboard from the MainLAN
echo "$MSG_NB_CFG_NGINX"
run_ct_step nginx
check_dashboard_from_host

# 10. Routing peer
echo "$MSG_NB_CFG_ROUTING_PEER"
run_ct_step routing-peer

# 10'. SSH login of the CT (msladmin; the password is changed at the first login)
echo "$MSG_NB_CFG_ADMIN_USER"
run_ct_step admin-user

# 10''. The port forward of TCP reaches Nginx (the probe server). Before the
#    access guard: a probe server outside the allowed countries is refused
if [[ "$NB_IPV4_INBOUND" == "yes" ]]; then
    echo "$MSG_NB_CFG_PORT_CHECK"
    check_nginx_port
fi

# 10'''. Access guard (REVIEW_NOTES F-44, F-45): the allowed countries and
#    the login ban (nftables in the CT, fail2ban); loaded again at the reboot
echo "$MSG_NB_CFG_GUARD"
run_ct_step guard

# 10''''. The apt cache, then a reboot (REVIEW_NOTES F-48): the OS updates of
#    the prepare step take effect, and every service must come back by itself
run_ct_step finish
echo "$MSG_NB_CFG_REBOOT"
log_info "Rebooting CT ${CTID}"
pct reboot "$CTID" --timeout 120 >>"$LOG_FILE" 2>&1 || die "Failed to reboot CT ${CTID}"
run_ct_step wait-ready

# 11. Checks: masquerade for the MainLAN only, msl-netbird-check (with the
#    access guard)
echo "$MSG_NB_CFG_CHECKS"
run_ct_step checks

# 12. Save a new certificate on the host, 13. the notes of the CT
if [[ "$CERT_SOURCE" == "issued" ]]; then
    save_certificate
elif [[ "$CERT_SOURCE" == "restored" ]]; then
    msg_printf NB_CFG_CERT_REUSED "$NB_DOMAIN"
fi
write_ct_notes
install_mslnb
# The setup finished: 0211 saves the data of this CT from now on
ct_exec "$CTID" touch "$CT_SETUP_DONE" || die "Failed to write ${CT_SETUP_DONE} in CT ${CTID}"

ct_exec "$CTID" rm -rf "$CT_INSTALL_DIR" || log_warn "Failed to remove ${CT_INSTALL_DIR} in CT ${CTID}"
msg_printf NB_CFG_DONE "$NB_DOMAIN"
if [[ "$NB_RESTORE" == yes ]]; then
    msg_printf NB_CFG_DONE_RESTORED "${MSL_NB_DATA_BACKUP_DIR}/${NB_DOMAIN}"
elif [[ "${MSL_NB_NO_RESTORE:-}" == "1" && -s "${MSL_NB_DATA_BACKUP_DIR}/${NB_DOMAIN}/data.tar.gz" ]]; then
    msg_printf NB_CFG_DONE_NO_RESTORE "${MSL_NB_DATA_BACKUP_DIR}/${NB_DOMAIN}"
fi
log_info "NetBird configuration completed"
exit 0
