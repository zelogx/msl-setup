#!/bin/bash
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2026 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: msl-netbird-check.sh
# Purpose: Check the private management plane of the NetBird CT (installed as
#          /usr/local/sbin/msl-netbird-check by ct_install.sh). Run it after
#          every update of NetBird, Nginx or the OS (an update can lift the
#          restrictions; NetBird docs: selfhosted/maintenance/
#          private-management-plane).
#
# Main functions/commands used:
#   - check_client_secret: AUTH_CLIENT_SECRET of the dashboard is empty
#     (docker compose config; the pages of the dashboard are open)
#   - check_listeners: the containers publish on 127.0.0.1 only, nothing on
#     3478
#   - check_nginx: nginx -t, the site file and the common snippet unchanged
#     since 02 (sha256), worker_shutdown_timeout set (REVIEW_NOTES F-52)
#   - check_certs: the certificates of the domain and admin.<domain> (WARN
#     20 days before the expiry)
#   - check_timer_services: the last run of the certificate renewal and of
#     the DNS update did not fail (from the journal, kept over a restart of
#     the CT; REVIEW_NOTES F-51)
#   - check_tls: TLS 1.3 only, the key exchange X25519MLKEM768 and (Let's
#     Encrypt) the signature ECDSA P-384 on both names (REVIEW_NOTES F-54,
#     F-57)
#   - check_outside: requests from a non-admin source (127.0.0.2) are closed
#     (444) except the open paths
#   - check_outside_admin_host: the same on admin.<domain> (REVIEW_NOTES
#     F-32): the API as on the domain, the pages 403 (a guide), /invite
#     redirected to the domain, gRPC, /relay and /oauth2/ closed
#   - check_login_limit: the local password login is limited per source
#     (429 after the burst; REVIEW_NOTES F-36)
#   - check_admin: requests from an admin source (127.0.0.1)
#   - check_router_source: no request from the router (ML_GW) in the access
#     log (a router that rewrites the source of the port forwards)
#   - check_guard: the access guard (msl-netbird-guard check): the table
#     inet msl_guard on the NetBird ports, PT_IG_IP and 127.0.0.0/8 exempt,
#     the allowed countries loaded, the age of the country data (WARN after
#     45 days; refreshed monthly), the fail2ban jail; the stopped packets
#     and the banned sources as INFO (REVIEW_NOTES F-44, F-45)
#
# Dependencies:
#   - /etc/msl-netbird/check.env (NB_DOMAIN, NB_TCP_PORT, ML_GW, TLS_DIR,
#     NGINX_SITE_SHA256, NGINX_COMMON_SHA256; written by ct_install.sh step
#     nginx)
#   - docker compose in /opt/netbird, nginx, curl, jq, ss, openssl,
#     journalctl, python3
#
# Usage:
#   mslnb check (on the Proxmox host), or msl-netbird-check.timer once a day
#   msl-netbird-check --last-run <unit>  (internal, for mslnb status: the
#     last run of the service and its result, e.g.
#     "2026-12-13 11:29:04 JST: success", or "no run recorded yet")
#
# Notes:
#   - Standalone, English messages on stdout only. Runs once and exits. Exit
#     0: no NG (WARN allowed), 1: at least one NG. INFO lines are not counted. The daily run of the timer
#     leaves the output in the journal (msl-netbird-check.service).
#   - 127.0.0.2 is not an admin source: the geo block of Nginx allows
#     127.0.0.1 only from 127.0.0.0/8.
################################################################################

set -uo pipefail

readonly CHECK_ENV=/etc/msl-netbird/check.env
readonly NB_DIR=/opt/netbird
readonly NGINX_SITE=/etc/nginx/sites-available/netbird
readonly NGINX_COMMON=/etc/nginx/snippets/msl-netbird-common.conf
readonly NGINX_MAIN_CONF=/etc/nginx/modules-enabled/90-msl-main.conf
# The renewal starts 30 days before the expiry: 20 days left means it failed
# for 10 days (REVIEW_NOTES F-51)
readonly CERT_WARN_DAYS=20
# Services of the timers whose failure is otherwise seen only in the journal
readonly TIMER_SERVICES=(msl-certbot-renew msl-duckdns-update msl-cloudflare-dns msl-netbird-guard-update msl-netbird-guard-cut)
# Access guard (REVIEW_NOTES F-44, F-45): its own checks
readonly GUARD_BIN=/usr/local/sbin/msl-netbird-guard
readonly ACCESS_LOG=/var/log/nginx/netbird.access.log
readonly OUTSIDE_SRC=127.0.0.2
readonly ADMIN_SRC=127.0.0.1

NG=0
WARN=0

ok() { echo "OK   $*"; }
warn() { echo "WARN $*"; WARN=$((WARN + 1)); }
ng() { echo "NG   $*"; NG=$((NG + 1)); }

################################################################################
# Function: logged_status
# Description: The status Nginx logged for the last request of a source, a
#              method and a path (the request URI as sent) in ACCESS_LOG
################################################################################
logged_status() {
    tail -n 200 "$ACCESS_LOG" 2>/dev/null \
        | awk -v src="$1" -v req="\"$2" -v path="$3" \
            '$1 == src && $6 == req && $7 == path {status = $9} END {print status}'
}

################################################################################
# Function: request
# Description: HTTP status of a request (method, default GET; name, default
#              NB_DOMAIN) through Nginx from a source address; "closed" when
#              Nginx closed the connection with 444 (curl gets no answer: exit
#              52, 56 or 92 depending on TLS and HTTP/2; the 444 is read from
#              the access log). The certificate of the name is verified.
################################################################################
request() {
    local src="$1" path="$2" method="${3:-GET}" host="${4:-$NB_DOMAIN}" code rc=0
    code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 10 --path-as-is --http1.1 -X "$method" \
        --interface "$src" --resolve "${host}:${NB_TCP_PORT}:127.0.0.1" \
        "https://${host}:${NB_TCP_PORT}${path}" 2>/dev/null)" || rc=$?
    if [[ "$rc" -ne 0 || "$code" == "000" ]]; then
        if [[ "$(logged_status "$src" "$method" "$path")" == "444" ]]; then
            echo "closed"
        else
            echo "error(curl ${rc}, not logged as 444)"
        fi
    else
        echo "$code"
    fi
}

################################################################################
# Function: check_client_secret
################################################################################
check_client_secret() {
    local secret
    if ! secret="$(cd "$NB_DIR" && docker compose config --format json dashboard 2>/dev/null \
            | jq -r '.services.dashboard.environment.AUTH_CLIENT_SECRET // ""')"; then
        ng "docker compose config dashboard failed in ${NB_DIR}"
    elif [[ -n "$secret" ]]; then
        ng "AUTH_CLIENT_SECRET of the dashboard is not empty: the open pages of the dashboard expose it. Remove it"
    else
        ok "AUTH_CLIENT_SECRET of the dashboard is empty"
    fi
}

################################################################################
# Function: check_listeners
################################################################################
check_listeners() {
    local lines bad
    lines="$(ss -Hlntup 2>/dev/null | grep -E 'docker-proxy|:3478 ' | awk '{print $1, $5}')"
    bad="$(grep -vE '^tcp 127\.0\.0\.1:[0-9]+$' <<<"$lines" | grep -v '^$' || true)"
    if [[ -n "$bad" ]]; then
        ng "Listeners outside 127.0.0.1 (they bypass Nginx): $(tr '\n' ' ' <<<"$bad")"
    else
        ok "The containers publish on 127.0.0.1 only; nothing on 3478"
    fi
}

################################################################################
# Function: check_nginx
################################################################################
check_nginx() {
    local sum
    if nginx -t >/dev/null 2>&1; then
        ok "nginx -t"
    else
        ng "nginx -t failed: $(nginx -t 2>&1 | tail -n 1)"
    fi
    sum="$(sha256sum "$NGINX_SITE" 2>/dev/null | cut -d' ' -f1)"
    if [[ -n "$sum" && "$sum" == "${NGINX_SITE_SHA256:-}" ]]; then
        ok "${NGINX_SITE} unchanged since 02"
    else
        warn "${NGINX_SITE} changed since 02 (the checks below show whether the restrictions still hold)"
    fi
    sum="$(sha256sum "$NGINX_COMMON" 2>/dev/null | cut -d' ' -f1)"
    if [[ -n "$sum" && "$sum" == "${NGINX_COMMON_SHA256:-}" ]]; then
        ok "${NGINX_COMMON} unchanged since 02"
    else
        warn "${NGINX_COMMON} changed since 02 (the checks below show whether the restrictions still hold)"
    fi
    if nginx -T 2>/dev/null | grep -qE '^[[:space:]]*worker_shutdown_timeout[[:space:]]'; then
        ok "worker_shutdown_timeout is set (${NGINX_MAIN_CONF})"
    else
        warn "worker_shutdown_timeout is not set (${NGINX_MAIN_CONF} missing?): old workers may stay up to 1 day after a reload"
    fi
}

################################################################################
# Function: check_tls
# Description: On both names (openssl s_client to 127.0.0.1): TLS 1.2 is
#              refused, TLS 1.3 uses the group X25519MLKEM768 and, with the
#              certificates of Let's Encrypt, the signature
#              ecdsa_secp384r1_sha384 (a certificate of the user: its key type
#              is the choice of the user, only shown)
################################################################################
check_tls() {
    local name out group sig
    for name in "$NB_DOMAIN" "admin.${NB_DOMAIN}"; do
        if timeout 10 openssl s_client -connect "127.0.0.1:${NB_TCP_PORT}" -servername "$name" -tls1_2 -brief \
                </dev/null >/dev/null 2>&1; then
            ng "TLS of ${name}: TLS 1.2 is accepted (expected TLS 1.3 only)"
        else
            ok "TLS of ${name}: TLS 1.2 refused"
        fi
        out="$(timeout 10 openssl s_client -connect "127.0.0.1:${NB_TCP_PORT}" -servername "$name" -brief \
            </dev/null 2>&1)"
        group="$(sed -n 's/^Negotiated TLS1.3 group: //p' <<<"$out" | head -n 1)"
        sig="$(sed -n 's/^Signature type: //p' <<<"$out" | head -n 1)"
        if [[ "$group" == "X25519MLKEM768" ]]; then
            ok "TLS of ${name}: TLS 1.3, group ${group}"
        else
            ng "TLS of ${name}: group '${group:-none}' (expected X25519MLKEM768)"
        fi
        if [[ "${TLS_DIR:-/etc/letsencrypt/live}" != "/etc/letsencrypt/live" ]]; then
            ok "TLS of ${name}: signature ${sig:-unknown} (certificate of the user)"
        elif [[ "$sig" == "ecdsa_secp384r1_sha384" ]]; then
            ok "TLS of ${name}: signature ${sig}"
        else
            ng "TLS of ${name}: signature '${sig:-unknown}' (expected ecdsa_secp384r1_sha384)"
        fi
    done
}

################################################################################
# Function: last_run
# Description: The last start job of a service from the journal of systemd
#              (persistent: kept over a restart of the CT, unlike
#              systemctl show / is-failed). Prints "<epoch seconds> <result>"
#              (JOB_RESULT: done, failed, ...) or nothing.
################################################################################
last_run() {
    journalctl _PID=1 UNIT="$1" JOB_TYPE=start -n 20 -o json --no-pager 2>/dev/null | python3 -c '
import json, sys
last = None
for line in sys.stdin:
    try:
        d = json.loads(line)
    except ValueError:
        continue
    if d.get("JOB_RESULT") and d.get("__REALTIME_TIMESTAMP"):
        last = d
if last:
    print(int(last["__REALTIME_TIMESTAMP"]) // 1000000, last["JOB_RESULT"])
' 2>/dev/null || true
}

################################################################################
# Function: last_run_text
# Description: last_run as text: "<local time>: success|failed|<result>" or
#              "no run recorded yet"
################################################################################
last_run_text() {
    local when result
    read -r when result <<<"$(last_run "$1")"
    if [[ -z "${when:-}" ]]; then
        echo "no run recorded yet"
        return
    fi
    [[ "$result" == "done" ]] && result=success
    echo "$(date -d "@${when}" '+%Y-%m-%d %H:%M:%S %Z'): ${result}"
}

################################################################################
# Function: local_date
# Description: A date of openssl (e.g. "Mar 13 00:25:21 2027 GMT") in the
#              time zone of the CT ("2027-03-13 09:25 JST"), or as given
################################################################################
local_date() {
    date -d "$1" '+%Y-%m-%d %H:%M %Z' 2>/dev/null || echo "$1"
}

################################################################################
# Function: check_certs
# Description: The certificates of the domain and admin.<domain> in TLS_DIR
#              (Let's Encrypt: renewed by msl-certbot-renew.timer from 30 days
#              before the expiry; a certificate of the user: replaced by the
#              admin, see the CT notes)
################################################################################
check_certs() {
    local name crt end hint
    if [[ "${TLS_DIR:-}" == "/etc/letsencrypt/live" || -z "${TLS_DIR:-}" ]]; then
        hint="see systemctl status msl-certbot-renew"
    else
        hint="replace it (the CT notes)"
    fi
    for name in "$NB_DOMAIN" "admin.${NB_DOMAIN}"; do
        crt="${TLS_DIR:-/etc/letsencrypt/live}/${name}/fullchain.pem"
        if [[ ! -s "$crt" ]]; then
            ng "certificate of ${name}: ${crt} not found"
            continue
        fi
        end="$(local_date "$(openssl x509 -in "$crt" -noout -enddate 2>/dev/null | cut -d= -f2)")"
        if ! openssl x509 -in "$crt" -noout -checkhost "$name" >/dev/null 2>&1; then
            ng "certificate of ${name}: the name is not in its SAN"
        elif ! openssl x509 -in "$crt" -noout -checkend 0 >/dev/null 2>&1; then
            ng "certificate of ${name}: expired (${end})"
        elif ! openssl x509 -in "$crt" -noout -checkend $((CERT_WARN_DAYS * 86400)) >/dev/null 2>&1; then
            warn "certificate of ${name}: expires within ${CERT_WARN_DAYS} days (${end}); ${hint}"
        else
            ok "certificate of ${name}: until ${end}"
        fi
    done
}

################################################################################
# Function: check_timer_services
# Description: The services of the certificate renewal and of the DNS update
#              (those installed for this mode): their last run in the journal
#              did not fail (REVIEW_NOTES F-51)
################################################################################
check_timer_services() {
    local unit text
    for unit in "${TIMER_SERVICES[@]}"; do
        systemctl cat "${unit}.service" >/dev/null 2>&1 || continue
        text="$(last_run_text "${unit}.service")"
        case "$text" in
            *": success"|"no run recorded yet") ok "${unit}.service: last run: ${text}" ;;
            *) warn "${unit}.service: last run: ${text} (journalctl -u ${unit}.service)" ;;
        esac
    done
}

################################################################################
# Function: check_outside
################################################################################
check_outside() {
    local path got
    for path in /api/peers /api/users /api/users/invites/abc \
            '/api/users/invites/nbi_x%2F..%2F..%2Fpeers' /api/setup \
            /api/agent-network/agent-config /api/users/current/ \
            '/api/users/current%2F..%2F..%2Fpeers' '/api/instance%2F..%2Fpeers' \
            /ws-proxy/ /relay/x /relay/../api/peers; do
        got="$(request "$OUTSIDE_SRC" "$path")"
        if [[ "$got" == "closed" ]]; then
            ok "outside ${path}: closed (444)"
        else
            ng "outside ${path}: ${got} (expected closed)"
        fi
    done
    for path in /api/users/current /api/instance; do
        got="$(request "$OUTSIDE_SRC" "$path" POST)"
        if [[ "$got" == "closed" ]]; then
            ok "outside POST ${path}: closed (444)"
        else
            ng "outside POST ${path}: ${got} (expected closed)"
        fi
        # The CORS preflight of the dashboard (the API is on admin.<domain>)
        got="$(request "$OUTSIDE_SRC" "$path" OPTIONS)"
        if [[ "$got" =~ ^[0-9]{3}$ && "$got" != "000" ]]; then
            ok "outside OPTIONS ${path}: ${got} (answered by NetBird)"
        else
            ng "outside OPTIONS ${path}: ${got} (expected an answer of NetBird)"
        fi
    done
    got="$(request "$OUTSIDE_SRC" /api/peers OPTIONS)"
    if [[ "$got" == "closed" ]]; then
        ok "outside OPTIONS /api/peers: closed (444)"
    else
        ng "outside OPTIONS /api/peers: ${got} (expected closed)"
    fi
    for path in / /peers /invite /oauth2/.well-known/openid-configuration /api/instance; do
        got="$(request "$OUTSIDE_SRC" "$path")"
        if [[ "$got" == "200" ]]; then
            ok "outside ${path}: 200"
        else
            ng "outside ${path}: ${got} (expected 200)"
        fi
    done
    got="$(request "$OUTSIDE_SRC" /api/users/current)"
    if [[ "$got" == "401" ]]; then
        ok "outside /api/users/current: 401 (answered by NetBird, login required)"
    else
        ng "outside /api/users/current: ${got} (expected 401)"
    fi
    got="$(request "$OUTSIDE_SRC" /api/users/invites/nbi_msl-check)"
    if [[ "$got" =~ ^[0-9]{3}$ && "$got" != "000" ]]; then
        ok "outside /api/users/invites/nbi_...: ${got} (answered by NetBird)"
    else
        ng "outside /api/users/invites/nbi_...: ${got} (expected an answer of NetBird)"
    fi
}

################################################################################
# Function: check_outside_admin_host
# Description: Requests to admin.<domain> from the non-admin source (an admin
#              from outside without NetBird, or a user whose dashboard calls
#              the API there)
################################################################################
check_outside_admin_host() {
    local host="admin.${NB_DOMAIN}" path got loc want
    for path in /api/peers /api/users '/api/users/current%2F..%2F..%2Fpeers' /ws-proxy/ \
            /relay /relay/x /oauth2/.well-known/openid-configuration; do
        got="$(request "$OUTSIDE_SRC" "$path" GET "$host")"
        if [[ "$got" == "closed" ]]; then
            ok "outside ${host}${path}: closed (444)"
        else
            ng "outside ${host}${path}: ${got} (expected closed)"
        fi
    done
    got="$(request "$OUTSIDE_SRC" /management.ManagementService/GetServerKey POST "$host")"
    if [[ "$got" == "closed" ]]; then
        ok "outside ${host} gRPC: closed (444)"
    else
        ng "outside ${host} gRPC: ${got} (expected closed)"
    fi
    for path in / /peers /nb-auth; do
        got="$(request "$OUTSIDE_SRC" "$path" GET "$host")"
        if [[ "$got" == "403" ]]; then
            ok "outside ${host}${path}: 403 (the guide)"
        else
            ng "outside ${host}${path}: ${got} (expected 403)"
        fi
    done
    got="$(request "$OUTSIDE_SRC" /api/instance GET "$host")"
    [[ "$got" == "200" ]] && ok "outside ${host}/api/instance: 200" \
        || ng "outside ${host}/api/instance: ${got} (expected 200)"
    got="$(request "$OUTSIDE_SRC" /api/users/current GET "$host")"
    [[ "$got" == "401" ]] && ok "outside ${host}/api/users/current: 401 (login required)" \
        || ng "outside ${host}/api/users/current: ${got} (expected 401)"
    want="https://${NB_DOMAIN}:${NB_TCP_PORT}/invite?token=msl-check"
    loc="$(curl -sS -o /dev/null -w '%{http_code} %{redirect_url}' --max-time 10 --http1.1 \
        --interface "$OUTSIDE_SRC" --resolve "${host}:${NB_TCP_PORT}:127.0.0.1" \
        "https://${host}:${NB_TCP_PORT}/invite?token=msl-check" 2>/dev/null || true)"
    if [[ "$loc" == "302 ${want}" ]]; then
        ok "outside ${host}/invite: redirected to ${NB_DOMAIN}"
    else
        ng "outside ${host}/invite: '${loc}' (expected 302 ${want})"
    fi
}

################################################################################
# Function: check_login_limit
# Description: 12 empty POSTs of the local login from the non-admin source
#              (no account is used; NetBird answers them with an error). The
#              last one must get 429 (burst 10). Running it again soon gets
#              429 from the start; the result is the same.
################################################################################
check_login_limit() {
    local i got=""
    for i in $(seq 1 12); do
        got="$(request "$OUTSIDE_SRC" /oauth2/auth/local/login POST)"
    done
    if [[ "$got" == "429" ]]; then
        ok "outside POST /oauth2/auth/local/login x12: the last one 429 (limited)"
    else
        ng "outside POST /oauth2/auth/local/login x12: the last one ${got} (expected 429)"
    fi
}

################################################################################
# Function: check_admin
################################################################################
check_admin() {
    local got
    got="$(request "$ADMIN_SRC" /)"
    [[ "$got" == "200" ]] && ok "admin /: 200" || ng "admin /: ${got} (expected 200)"
    got="$(request "$ADMIN_SRC" /api/users)"
    [[ "$got" == "401" ]] && ok "admin /api/users: 401 (login required)" || ng "admin /api/users: ${got} (expected 401)"
    got="$(request "$ADMIN_SRC" / GET "admin.${NB_DOMAIN}")"
    [[ "$got" == "200" ]] && ok "admin admin.${NB_DOMAIN}/: 200" || ng "admin admin.${NB_DOMAIN}/: ${got} (expected 200)"
    got="$(request "$ADMIN_SRC" /api/users GET "admin.${NB_DOMAIN}")"
    [[ "$got" == "401" ]] && ok "admin admin.${NB_DOMAIN}/api/users: 401 (login required)" \
        || ng "admin admin.${NB_DOMAIN}/api/users: ${got} (expected 401)"
}

################################################################################
# Function: check_guard
# Description: The lines of msl-netbird-guard check (OK, WARN, NG, INFO)
#              counted as the checks here
################################################################################
check_guard() {
    local line
    if [[ ! -x "$GUARD_BIN" ]]; then
        warn "access guard: ${GUARD_BIN} not installed (a CT of an earlier version: run ./02_vpnSetup.sh again)"
        return
    fi
    while IFS= read -r line; do
        case "$line" in
            "OK   "*) ok "${line#OK   }" ;;
            "WARN "*) warn "${line#WARN }" ;;
            "NG   "*) ng "${line#NG   }" ;;
            "INFO "*) echo "$line" ;;
            "") ;;
            *) ng "access guard: ${line}" ;;
        esac
    done < <("$GUARD_BIN" check 2>&1)
}

################################################################################
# Function: check_router_source
################################################################################
check_router_source() {
    local n
    if [[ ! -r "$ACCESS_LOG" ]]; then
        warn "${ACCESS_LOG} not found"
        return
    fi
    n="$(awk -v gw="$ML_GW" '$1 == gw' "$ACCESS_LOG" | wc -l)"
    if [[ "$n" -gt 0 ]]; then
        warn "${n} requests from the router ${ML_GW} in ${ACCESS_LOG}: the router rewrites the source of the port forward (they are not admin requests; the log does not show the clients)"
    else
        ok "No request from the router ${ML_GW} in ${ACCESS_LOG}"
    fi
}

[[ "$(id -u)" -eq 0 ]] || { echo "Run as root (sudo msl-netbird-check)"; exit 1; }
if [[ "${1:-}" == "--last-run" ]]; then
    [[ -n "${2:-}" ]] || { echo "Usage: msl-netbird-check --last-run <unit>"; exit 2; }
    last_run_text "$2"
    exit 0
fi
[[ -r "$CHECK_ENV" ]] || { echo "${CHECK_ENV} not found"; exit 1; }
# shellcheck source=/dev/null
source "$CHECK_ENV"
for v in NB_DOMAIN NB_TCP_PORT ML_GW; do
    [[ -n "${!v:-}" ]] || { echo "${v} is not set in ${CHECK_ENV}"; exit 1; }
done

echo "msl-netbird-check: https://${NB_DOMAIN}:${NB_TCP_PORT}"
check_client_secret
check_listeners
check_nginx
check_certs
check_timer_services
check_tls
check_outside
check_outside_admin_host
check_login_limit
check_admin
check_router_source
check_guard
echo "Result: ${NG} NG, ${WARN} WARN"
[[ "$NG" -eq 0 ]]
