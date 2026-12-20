#!/bin/bash
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2026 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: ct_install.sh
# Purpose: Steps of the NetBird server run inside the NetBird CT (copied to
#          /root/msl-install/ and run by 0212_configureNetBird.sh)
#
# Main functions/commands used:
#   - prepare:   apt full-upgrade and autoremove, purge postfix and sysstat of
#                the template, mask ua-timer and motd-news, journald limit,
#                unattended-upgrades (security only, not Docker), apt packages
#                (curl, jq, dnsutils, python3-venv, openssl, tcpdump)
#                (REVIEW_NOTES F-48, F-46)
#   - duckdns:   install msl-duckdns-update (script, service, timer) and run
#                the first registration
#   - cloudflare-dns: custom domain at Cloudflare (auto): install
#                msl-cloudflare-dns (script, service, timer) and set the
#                records of both names: A = the public IPv4 (incoming IPv4)
#                or AAAA = the IPv6 of the CT (DS-Lite)
#   - dns-check: DuckDNS: the A / AAAA records at the DuckDNS name servers
#                equal the public IPv4 / the IPv6 of the CT (waits up to
#                DNS_WAIT_SECONDS). Custom domain: the records at the
#                authoritative name servers (A public, not proxied by
#                Cloudflare, the same for admin.<domain>; auto waits until
#                both A are the public IPv4 set by cloudflare-dns; with DS-Lite
#                waits until both AAAA are the IPv6 of the CT)
#   - certbot-dryrun: certbot and the DNS plugin of the mode (duckdns /
#                cloudflare) in a venv (/opt/msl-certbot), certonly --dry-run
#                (staging) for the domain and admin.<domain>; skipped when
#                the saved certificates are usable for both (REVIEW_NOTES F-41).
#                The stderr of certbot goes to CERTBOT_STDERR (the host logs it)
#   - docker:    Docker CE from the official apt repository
#   - netbird-server: getting-started.sh (latest, non-interactive, Nginx type,
#                bound to 127.0.0.1) in /opt/netbird, the rewrites (nb_patch.py),
#                the Docker network pinned
#   - api-init:  restart with NB_SETUP_PAT_ENABLED, nb_api_init.py, restart
#                without it (must run before Nginx is configured)
#   - restore-data: in place of api-init when 0212 restores the data of an
#                earlier CT (REVIEW_NOTES F-56): the saved databases and the
#                secrets of the saved config.yaml; the step routing-peer then
#                restores the saved peer instead of using a setup key
#   - cert:      the certificates of the domain and admin.<domain>: the saved
#                ones (letsencrypt.tar.gz from the host) if usable, else new
#                ones from Let's Encrypt; renew timer and the deploy hook;
#                manual: the one of the user in /etc/msl-netbird/tls; writes
#                /etc/msl-netbird/cert.source
#   - print-ipv6: the global IPv6 of eth0 (for the messages of 0212)
#   - nginx:     AUTH_CLIENT_SECRET of the dashboard empty, Nginx from
#                nginx-netbird.conf.tmpl and nginx-netbird-common.conf
#                (private management plane, two names), msl-netbird-check,
#                /etc/hosts, checks
#   - routing-peer: NetBird client (pkgs.netbird.io/install.sh, latest),
#                netbird up with the setup key file, Connected check
#   - admin-user: SSH user msladmin (password changed at the first login),
#                sshd on PT_IG_IP only
#   - guard:     the access guard (REVIEW_NOTES F-44, F-45): nftables and
#                fail2ban, msl-netbird-guard and its units, the country data
#                of the RIRs, the allowed countries (NB_GUARD_COUNTRIES, the
#                restored guard.conf, NB_HOST_TZ or the public address), the
#                table loaded and fail2ban started. 0212 runs it after the
#                checks that use the probe server (a probe outside the
#                allowed countries would be refused)
#   - finish:    apt-get clean, the daily check timer (msl-netbird-check.timer,
#                REVIEW_NOTES F-51), msl-netbird-update (internal steps of
#                mslnb update, F-55); 0212 reboots the CT after it
#   - wait-ready: after the reboot: the network, Docker, the NetBird server,
#                Nginx, the routing peer and the access guard came back by
#                themselves
#   - checks:    msl-netbird-check (REVIEW_NOTES F-73: what MSL builds is
#                checked by the public API of NetBird (nb_api_init.py) and by
#                results, not by the internal marks of NetBird)
#
# Dependencies:
#   - Environment: NB_DOMAIN, NB_IPV4_INBOUND (yes|no), NB_TCP_PORT,
#     NB_OWNER_EMAIL, NB_CERT_MODE (duckdns|cloudflare|manual),
#     NB_GUARD_COUNTRIES (MSL_NB_COUNTRIES: "JP PH", "none" or empty),
#     NB_HOST_TZ (the time zone of the host)
#   - In this directory: nb_patch.py, nb_api_init.py, .env (MSL Setup:
#     NB_UDP_PORT, PT_IG_IP, ML_GW, VPN_POOL), nginx-netbird.conf.tmpl,
#     nginx-netbird-common.conf, msl-netbird-check.sh / .service / .timer,
#     msl-certbot-renew.service / .timer, msl-certbot-deploy-reload-nginx.sh,
#     msl-netbird-guard.py / .service, msl-netbird-guard-update.service /
#     .timer, fail2ban-msl-netbird.jail / -login.filter / -guard.action /
#     .dropin,
#     letsencrypt.tar.gz (only when the host has a saved certificate),
#     manual-fullchain.pem / manual-privkey.pem (manual),
#     msl-cloudflare-dns.sh / .service / .timer
#   - /etc/msl-netbird/duckdns.token and duckdns.ini, or cloudflare.ini
#     (placed by 0212 over stdin, root 0600)
#
# Usage:
#   bash ct_install.sh <prepare|duckdns|dns-check|certbot-dryrun|docker|
#                       netbird-server|api-init|restore-data|cert|nginx|
#                       routing-peer|admin-user|guard|finish|wait-ready|checks|
#                       print-ipv6|
#                       cloudflare-dns>
#
# Notes:
#   - Runs in the CT: standalone, English messages on stdout only (0212 logs
#     them with a [CT] prefix). set -Eeuo pipefail with ERR / EXIT traps that
#     report the failed step and command (CLAUDE.md 5.2).
#   - The token is never printed and never put on a command line.
################################################################################

set -Eeuo pipefail

INSTALL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly CONF_DIR=/etc/msl-netbird
readonly CERTBOT_VENV=/opt/msl-certbot
# stderr of certbot (warnings of its libraries, errors): not on the console;
# the host moves it to its log after every step (0212 collect_ct_stderr)
readonly CERTBOT_STDERR=/var/log/msl-netbird/certbot-stderr.log
readonly DNS_WAIT_SECONDS=120
# Custom domain with DS-Lite: the user sets the AAAA records to the IPv6 of
# the new CT while this waits
readonly DNS_WAIT_AAAA_SECONDS=600
# For the name servers of a custom domain (the records are then read at the
# authoritative servers, not from a cache)
readonly DNS_PUBLIC_RESOLVERS=(1.1.1.1 8.8.8.8)
# Cloudflare proxy addresses (https://www.cloudflare.com/ips-v4/): an A record
# there means the proxy is on, which does not pass NetBird on its port
readonly CLOUDFLARE_IPV4_RANGES="173.245.48.0/20 103.21.244.0/22 103.22.200.0/22 103.31.4.0/22 141.101.64.0/18 108.162.192.0/18 190.93.240.0/20 188.114.96.0/20 197.234.240.0/22 198.41.128.0/17 162.158.0.0/15 104.16.0.0/13 104.24.0.0/14 172.64.0.0/13 131.0.72.0/22"
readonly PUBLIC_IPV4_FILE=/run/msl-netbird/public-ipv4
readonly APT_LOG=/var/log/msl-apt.log
readonly NB_DIR=/opt/netbird
readonly NB_GS_URL=https://github.com/netbirdio/netbird/releases/latest/download/getting-started.sh
readonly NB_GS_LOG=/var/log/msl-netbird-getting-started.log
readonly NB_GS_TIMEOUT=900
readonly NB_NETWORK=netbird_netbird
readonly NB_PAT_COMPOSE=msl-setup-pat.yml
readonly NB_READY_WAIT_SECONDS=60
# Saved data of an earlier CT (REVIEW_NOTES F-56): pushed by 0212 when it
# restores; the routing peer part is kept for the step routing-peer
readonly NB_RESTORE_TAR=nb-data.tar.gz
readonly NB_RESTORE_PEER=nb-peer
readonly NB_VOLUME=netbird_netbird_data
readonly NB_VOLUME_PATH="var/lib/docker/volumes/${NB_VOLUME}/_data"
# Not restored into the volume (REVIEW_NOTES F-74): the geo data, which the
# new server downloads itself. Everything else of the saved volume replaces
# the one of the new server. Keep the same patterns as NB_VOLUME_EXCLUDES of
# 0211_createNetBirdCT.sh. The secrets are the 3 of config.yaml (no .env;
# pve13, 2026-12-20)
readonly NB_VOLUME_EXCLUDES=('geonames_*' 'GeoLite2-*')
# Environment variables of NetBird that override the secrets of config.yaml
# (the official documentation of the configuration files)
readonly NB_SECRET_ENV_VARS=(NB_AUTH_SECRET NB_STORE_ENCRYPTION_KEY)
readonly NB_INSTANCE_URL=http://127.0.0.1:8081/api/instance
readonly NB_READY_URL=http://127.0.0.1:8081/oauth2/.well-known/openid-configuration
readonly CERT_MIN_DAYS=30
# ECDSA P-384 (REVIEW_NOTES F-57): kept in the renewal configuration, so the
# renewals are P-384 too. A saved P-256 certificate is taken again.
readonly CERT_KEY_ARGS=(--key-type ecdsa --elliptic-curve secp384r1)
readonly CERT_KEY_CURVE="NIST CURVE: P-384"
readonly CERT_BACKUP_TAR=letsencrypt.tar.gz
# Certificates used by Nginx: <dir>/<name>/fullchain.pem and privkey.pem
readonly LE_LIVE_DIR=/etc/letsencrypt/live
readonly TLS_MANUAL_DIR=/etc/msl-netbird/tls
readonly NB_CLIENT_INSTALL_URL=https://pkgs.netbird.io/install.sh
readonly NB_CLIENT_LOG=/var/log/msl-netbird-client-install.log
readonly NB_CONNECT_WAIT_SECONDS=60
readonly NGINX_SITE=/etc/nginx/sites-available/netbird
readonly NGINX_COMMON=/etc/nginx/snippets/msl-netbird-common.conf
readonly NGINX_ADMINS=/etc/nginx/msl-netbird-admins.conf
readonly NB_CHECK_BIN=/usr/local/sbin/msl-netbird-check
readonly NB_CHECK_ENV=/etc/msl-netbird/check.env
# Internal steps of mslnb update on the host (REVIEW_NOTES F-55)
readonly NB_UPDATE_BIN=/usr/local/sbin/msl-netbird-update
readonly ADMIN_USER=msladmin
# Access guard (REVIEW_NOTES F-44, F-45)
readonly NB_GUARD_BIN=/usr/local/sbin/msl-netbird-guard
readonly NB_GUARD_ENV=/etc/msl-netbird/guard.env
readonly NB_GUARD_CONF=/etc/msl-netbird/guard.conf
# guard.conf of the restored data, kept by restore-data for the step guard
readonly NB_RESTORE_GUARD=guard.conf.restored
# The counts of the access guard (REVIEW_NOTES F-71): kept with the NetBird
# data, restored by the step guard
readonly NB_GUARD_HISTORY=/var/lib/msl-netbird/guard/history.tsv
readonly NB_RESTORE_HISTORY=guard-history.tsv.restored
readonly NB_LOGIN_LOG=/var/log/nginx/netbird.login.log
readonly F2B_JAIL=msl-netbird-login
# REVIEW_NOTES F-48 / F-46 / F-52
readonly TEMPLATE_PURGE=(postfix sysstat)
readonly TEMPLATE_TIMERS=(ua-timer.timer motd-news.timer)
readonly UNATTENDED_CONF=/etc/apt/apt.conf.d/52msl-unattended-upgrades
readonly AUTO_UPGRADES_CONF=/etc/apt/apt.conf.d/20auto-upgrades
readonly JOURNALD_CONF=/etc/systemd/journald.conf.d/50-msl.conf
readonly JOURNALD_MAX_USE=200M
readonly NGINX_MAIN_CONF=/etc/nginx/modules-enabled/90-msl-main.conf
readonly READY_WAIT_SECONDS=180
CURRENT_STEP="(start)"
export DEBIAN_FRONTEND=noninteractive

log() { echo "[ct_install] $*"; }
fail() { echo "[ct_install] ERROR: $*"; exit 1; }

################################################################################
# Function: on_error / on_exit
# Description: ERR trap (the failed command) and EXIT trap (the failed step)
################################################################################
on_error() {
    echo "[ct_install] ERROR: command failed (exit $1) at line $2: $3"
}
on_exit() {
    local rc="$1"
    if [[ "$rc" -ne 0 ]]; then
        echo "[ct_install] FAILED at step: ${CURRENT_STEP} (exit ${rc})"
    fi
}
trap 'on_error $? $LINENO "$BASH_COMMAND"' ERR
trap 'on_exit $?' EXIT

################################################################################
# Function: require_env
################################################################################
require_env() {
    local v
    for v in "$@"; do
        [[ -n "${!v:-}" ]] || fail "${v} is not set"
    done
}

################################################################################
# Function: global_ipv6
# Description: The stable global IPv6 address of eth0, or nothing
################################################################################
global_ipv6() {
    ip -6 -o addr show dev eth0 scope global 2>/dev/null \
        | grep -v -e temporary -e deprecated | awk '{print $4}' | cut -d/ -f1 \
        | grep -vi '^f[cd]' | head -n 1 || true
}

################################################################################
# Function: certbot_run
# Description: Run certbot of the venv with its stderr appended to
#              CERTBOT_STDERR (a header line per run); stdout as usual.
#              Returns the exit code of certbot.
################################################################################
certbot_run() {
    mkdir -p "$(dirname "$CERTBOT_STDERR")"
    printf '=== %s certbot %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >>"$CERTBOT_STDERR"
    "${CERTBOT_VENV}/bin/certbot" "$@" 2>>"$CERTBOT_STDERR"
}

################################################################################
# Function: saved_certs_usable
# Description: True if the saved certificates pushed by the host
#              (letsencrypt.tar.gz) are usable for NB_DOMAIN and
#              admin.NB_DOMAIN (cert_usable). They are left in
#              /etc/letsencrypt when usable; removed otherwise (the dry run
#              starts clean). The step cert extracts them again.
################################################################################
saved_certs_usable() {
    local name tarball="${INSTALL_DIR:?}/${CERT_BACKUP_TAR:?}"
    [[ -s "$tarball" ]] || return 1
    rm -rf /etc/letsencrypt
    tar -xzf "$tarball" -C /
    for name in "$NB_DOMAIN" "admin.${NB_DOMAIN}"; do
        if ! cert_usable "$name"; then
            rm -rf /etc/letsencrypt
            return 1
        fi
    done
    return 0
}

################################################################################
# Function: certbot_auth
# Description: Set CERTBOT_AUTH (the authenticator arguments of certbot) and
#              CERTBOT_PLUGIN (its pip package) for NB_CERT_MODE
################################################################################
certbot_auth() {
    case "${NB_CERT_MODE:-}" in
        duckdns)
            CERTBOT_PLUGIN=certbot-dns-duckdns
            CERTBOT_AUTH=(--authenticator dns-duckdns --dns-duckdns-credentials "${CONF_DIR}/duckdns.ini"
                --dns-duckdns-propagation-seconds 60)
            ;;
        cloudflare)
            CERTBOT_PLUGIN=certbot-dns-cloudflare
            CERTBOT_AUTH=(--authenticator dns-cloudflare --dns-cloudflare-credentials "${CONF_DIR}/cloudflare.ini"
                --dns-cloudflare-propagation-seconds 30)
            ;;
        *) fail "NB_CERT_MODE '${NB_CERT_MODE:-}' does not use certbot" ;;
    esac
}

################################################################################
# Function: tls_dir
# Description: The directory of the certificates used by Nginx
################################################################################
tls_dir() {
    if [[ "${NB_CERT_MODE:-}" == "manual" ]]; then
        printf '%s' "$TLS_MANUAL_DIR"
    else
        printf '%s' "$LE_LIVE_DIR"
    fi
}

################################################################################
# Function: apt_run
# Description: apt-get with its output in APT_LOG (the last lines on failure).
#              Changed configuration files of packages are kept (confold).
################################################################################
apt_run() {
    if ! apt-get -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "$@" >>"$APT_LOG" 2>&1; then
        tail -n 30 "$APT_LOG"
        fail "apt-get $* failed (see ${APT_LOG} in the CT)"
    fi
}

################################################################################
# Function: step_prepare
# Description: Bring the template up to date and trim it (REVIEW_NOTES F-48):
#              full-upgrade and autoremove (the CT is reachable from the
#              Internet; 0212 reboots the CT at the end of the setup), purge
#              postfix and sysstat (not used; Proxmox keeps the statistics of
#              the CT), mask the timers that call Canonical (ubuntu-pro-client
#              stays installed). journald limited (F-46). unattended-upgrades
#              for the security updates of Ubuntu only: Docker comes from its
#              own repository and is updated by hand (a restart of Docker
#              stops NetBird). Then the packages needed by the following steps.
################################################################################
step_prepare() {
    CURRENT_STEP="prepare"
    local pkg timer purge=()
    : >"$APT_LOG"
    log "Updating the OS (apt-get full-upgrade, autoremove; output in ${APT_LOG})..."
    apt_run update
    apt_run -y full-upgrade
    for pkg in "${TEMPLATE_PURGE[@]}"; do
        dpkg-query -W -f '${Status}' "$pkg" 2>/dev/null | grep -q 'install ok installed' && purge+=("$pkg")
    done
    if [[ ${#purge[@]} -gt 0 ]]; then
        log "Removing packages of the template not used here: ${purge[*]}"
        apt_run -y purge "${purge[@]}"
    fi
    apt_run -y autoremove --purge
    log "OS updated: $(. /etc/os-release && echo "$PRETTY_NAME")"
    for timer in "${TEMPLATE_TIMERS[@]}"; do
        systemctl mask --now "$timer" >/dev/null 2>&1 || true
        # is-enabled prints "masked" with exit 1
        log "Masked ${timer} ($(systemctl is-enabled "$timer" 2>/dev/null || true))"
    done

    install -m 0755 -d "$(dirname "$JOURNALD_CONF")"
    printf '# MSL Setup: limit the journal (REVIEW_NOTES F-46)
[Journal]
SystemMaxUse=%s
'         "$JOURNALD_MAX_USE" > "$JOURNALD_CONF"
    systemctl restart systemd-journald
    log "journald: SystemMaxUse=${JOURNALD_MAX_USE}"

    log "Installing packages (unattended-upgrades, curl, jq, dnsutils, python3-venv, openssl, tcpdump)..."
    apt_run install -y ca-certificates curl jq dnsutils python3-venv openssl tcpdump unattended-upgrades
    cat > "$UNATTENDED_CONF" <<'UU'
// MSL Setup (REVIEW_NOTES F-48): only the security updates of Ubuntu. Docker
// (download.docker.com) is not an allowed origin and is listed below as
// well: it is updated by hand (see the Operation guide), as a restart of
// Docker stops NetBird. This file is read after 50unattended-upgrades and
// replaces its list of origins.
#clear Unattended-Upgrade::Allowed-Origins;
#clear Unattended-Upgrade::Origins-Pattern;
Unattended-Upgrade::Allowed-Origins {
    "${distro_id}:${distro_codename}-security";
};
Unattended-Upgrade::Package-Blacklist {
    "docker-ce";
    "docker-ce-cli";
    "docker-ce-rootless-extras";
    "containerd.io";
    "docker-compose-plugin";
    "docker-buildx-plugin";
};
Unattended-Upgrade::Remove-Unused-Dependencies "true";
Unattended-Upgrade::Automatic-Reboot "false";
UU
    printf 'APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
' > "$AUTO_UPGRADES_CONF"
    systemctl enable --now unattended-upgrades >/dev/null 2>&1 || true
    log "unattended-upgrades: security updates of Ubuntu only (${UNATTENDED_CONF})"
    log "Packages installed"
}

################################################################################
# Function: step_duckdns
# Description: Install msl-duckdns-update and its timer, register once:
#              IPv4 inbound: A detected by DuckDNS (written to
#              PUBLIC_IPV4_FILE), AAAA = the IPv6 of the CT. DS-Lite: clear
#              the records first, then only AAAA.
################################################################################
step_duckdns() {
    CURRENT_STEP="duckdns"
    require_env NB_DOMAIN NB_IPV4_INBOUND
    [[ "$NB_DOMAIN" == *.duckdns.org ]] || fail "not a DuckDNS domain: ${NB_DOMAIN}"
    [[ -s "${CONF_DIR}/duckdns.token" ]] || fail "${CONF_DIR}/duckdns.token is missing"
    printf 'DUCKDNS_SUBDOMAIN=%s\nIPV4_INBOUND=%s\n' "${NB_DOMAIN%.duckdns.org}" "$NB_IPV4_INBOUND" \
        > "${CONF_DIR}/duckdns.conf"
    chmod 0600 "${CONF_DIR}/duckdns.conf"
    install -m 0755 "${INSTALL_DIR}/msl-duckdns-update.sh" /usr/local/sbin/msl-duckdns-update.sh
    install -m 0644 "${INSTALL_DIR}/msl-duckdns-update.service" /etc/systemd/system/
    install -m 0644 "${INSTALL_DIR}/msl-duckdns-update.timer" /etc/systemd/system/
    systemctl daemon-reload

    log "Registering ${NB_DOMAIN} at DuckDNS..."
    if [[ "$NB_IPV4_INBOUND" == "no" ]]; then
        /usr/local/sbin/msl-duckdns-update.sh --clear || fail "DuckDNS update failed (check the token and the domain)"
    else
        rm -f "$PUBLIC_IPV4_FILE"
        /usr/local/sbin/msl-duckdns-update.sh \
            || fail "DuckDNS update failed (check the token and the domain)"
        [[ -s "$PUBLIC_IPV4_FILE" ]] || fail "${PUBLIC_IPV4_FILE} was not written"
        log "Public IPv4 detected by DuckDNS: $(cat "$PUBLIC_IPV4_FILE")"
    fi
    systemctl enable --now msl-duckdns-update.timer
    log "DuckDNS registered; msl-duckdns-update.timer enabled (every 5 minutes)"
}

################################################################################
# Function: step_cloudflare_dns
# Description: Custom domain at Cloudflare (auto): the records of the domain
#              and admin.<domain> with the API token of certbot, kept by
#              msl-cloudflare-dns.timer: incoming IPv4: A = the public IPv4
#              (written to PUBLIC_IPV4_FILE; a changed address is followed);
#              DS-Lite: AAAA = the IPv6 of this CT (the CT is new on every run
#              of 02, so its IPv6 changes; a changed prefix is followed). The
#              other type is not touched.
################################################################################
step_cloudflare_dns() {
    local type=A
    CURRENT_STEP="cloudflare-dns"
    require_env NB_DOMAIN NB_CERT_MODE NB_IPV4_INBOUND
    [[ "$NB_CERT_MODE" == "cloudflare" ]] || fail "cloudflare-dns is for a Cloudflare domain (auto)"
    [[ "$NB_IPV4_INBOUND" != "no" ]] || type=AAAA
    [[ -s "${CONF_DIR}/cloudflare.ini" ]] || fail "${CONF_DIR}/cloudflare.ini is missing"
    printf 'NB_DOMAIN=%s\nIPV4_INBOUND=%s\n' "$NB_DOMAIN" "$NB_IPV4_INBOUND" > "${CONF_DIR}/cloudflare-dns.conf"
    chmod 0600 "${CONF_DIR}/cloudflare-dns.conf"
    install -m 0755 "${INSTALL_DIR}/msl-cloudflare-dns.sh" /usr/local/sbin/msl-cloudflare-dns.sh
    install -m 0644 "${INSTALL_DIR}/msl-cloudflare-dns.service" /etc/systemd/system/
    install -m 0644 "${INSTALL_DIR}/msl-cloudflare-dns.timer" /etc/systemd/system/
    systemctl daemon-reload
    log "Setting the ${type} records of ${NB_DOMAIN} and admin.${NB_DOMAIN} at Cloudflare..."
    if [[ "$type" == "A" ]]; then
        rm -f "$PUBLIC_IPV4_FILE"
    fi
    /usr/local/sbin/msl-cloudflare-dns.sh \
        || fail "Setting the ${type} records at Cloudflare failed (see the line above; the token needs Zone / DNS / Edit on the zone of ${NB_DOMAIN})"
    if [[ "$type" == "A" ]]; then
        [[ -s "$PUBLIC_IPV4_FILE" ]] || fail "${PUBLIC_IPV4_FILE} was not written"
        log "Public IPv4 detected by Cloudflare: $(cat "$PUBLIC_IPV4_FILE")"
    fi
    systemctl enable --now msl-cloudflare-dns.timer >/dev/null 2>&1
    log "msl-cloudflare-dns.timer enabled (every 5 minutes)"
}

################################################################################
# Function: step_dns_check
# Description: The DNS records of the domain: DuckDNS (dns_check_duckdns) or a
#              custom domain (dns_check_custom)
################################################################################
step_dns_check() {
    CURRENT_STEP="dns-check"
    require_env NB_DOMAIN NB_IPV4_INBOUND NB_CERT_MODE
    if [[ "$NB_CERT_MODE" == "duckdns" ]]; then
        dns_check_duckdns
    else
        dns_check_custom
    fi
}

################################################################################
# Function: dns_check_duckdns
# Description: The A / AAAA records at the DuckDNS name servers (see
#              step_dns_check)
################################################################################
dns_check_duckdns() {
    local v6 want_a="" got_a got_aaaa waited=0
    v6="$(global_ipv6)"
    if [[ "$NB_IPV4_INBOUND" != "no" ]]; then
        want_a="$(cat "$PUBLIC_IPV4_FILE" 2>/dev/null || true)"
        [[ -n "$want_a" ]] || fail "${PUBLIC_IPV4_FILE} is missing (run the duckdns step first)"
    fi
    log "Expecting ${NB_DOMAIN}: A=${want_a:-(none)} AAAA=${v6:-(none)}"
    while true; do
        got_a="$(dig +short +time=3 +tries=2 @ns1.duckdns.org "$NB_DOMAIN" A | tail -n 1 || true)"
        got_aaaa="$(dig +short +time=3 +tries=2 @ns1.duckdns.org "$NB_DOMAIN" AAAA | tail -n 1 || true)"
        if [[ "$got_a" == "$want_a" && ( -z "$v6" || "$got_aaaa" == "$v6" ) ]]; then
            log "DNS OK: A=${got_a:-(none)} AAAA=${got_aaaa:-(none)}"
            return 0
        fi
        if (( waited >= DNS_WAIT_SECONDS )); then
            fail "DNS of ${NB_DOMAIN} does not match: A=${got_a:-(none)} (expected ${want_a:-none}), AAAA=${got_aaaa:-(none)} (expected ${v6:-none})"
        fi
        sleep 10
        waited=$((waited + 10))
    done
}

################################################################################
# Function: auth_ns
# Description: An authoritative name server of a name ($1): the NS of the
#              name or of the nearest parent that has them, asked to a public
#              resolver. Nothing if none was found.
################################################################################
auth_ns() {
    local d="$1" r ns
    while [[ "$d" == *.* ]]; do
        for r in "${DNS_PUBLIC_RESOLVERS[@]}"; do
            ns="$(dig +noall +answer +time=3 +tries=2 @"$r" "$d" NS 2>/dev/null \
                | awk '$4 == "NS" {print $5; exit}' || true)"
            if [[ -n "$ns" ]]; then
                printf '%s' "${ns%.}"
                return 0
            fi
        done
        d="${d#*.}"
    done
}

################################################################################
# Function: dns_records
# Description: The addresses of a name ($2) and type ($3: A or AAAA) at the
#              server $1 (authoritative, no recursion; a public resolver if $1
#              is empty), sorted, on one line. CNAME targets are followed by
#              the resolver only.
################################################################################
dns_records() {
    local server="$1" name="$2" type="$3" r out=""
    if [[ -n "$server" ]]; then
        out="$(dig +short +norecurse +time=3 +tries=2 @"$server" "$name" "$type" 2>/dev/null || true)"
    fi
    if [[ -z "$server" ]] || grep -q '\.$' <<<"$out"; then
        for r in "${DNS_PUBLIC_RESOLVERS[@]}"; do
            out="$(dig +short +time=3 +tries=2 @"$r" "$name" "$type" 2>/dev/null)" && break
        done
    fi
    grep -v '\.$' <<<"$out" | grep -v '^$' | sort | tr '\n' ' ' | sed 's/ $//' || true
}

################################################################################
# Function: ipv4_class
# Description: "cloudflare" if the IPv4 ($1) is a Cloudflare proxy address,
#              "global" if it is another public address, else "private"
################################################################################
ipv4_class() {
    python3 - "$1" "$CLOUDFLARE_IPV4_RANGES" <<'PY'
import ipaddress, sys
try:
    a = ipaddress.ip_address(sys.argv[1])
except ValueError:
    print("private"); sys.exit(0)
if a.version != 4 or not a.is_global:
    print("private")
elif any(a in ipaddress.ip_network(n) for n in sys.argv[2].split()):
    print("cloudflare")
else:
    print("global")
PY
}

################################################################################
# Function: dns_check_custom
# Description: The records of a custom domain at an authoritative name
#              server (no cache):
#              - incoming IPv4: the A of the domain is one public address, not
#                a Cloudflare proxy address, and admin.<domain> has the same;
#                auto (set by cloudflare-dns): waits (DNS_WAIT_SECONDS) until
#                both are the public IPv4 in PUBLIC_IPV4_FILE; an AAAA that is
#                not the IPv6 of this CT is a warning (the IPv6 changes when
#                02 creates the CT again)
#              - DS-Lite: waits (DNS_WAIT_AAAA_SECONDS) until the AAAA of both
#                names is the IPv6 of this CT; an A record is a warning
#              The public IPv4 itself is not known here (the port forward is
#              checked by 0211; the name, by the clients after the setup).
################################################################################
dns_check_custom() {
    local admin="admin.${NB_DOMAIN}" ns v6 a a_admin aaaa aaaa_admin class name want_a="" waited=0
    ns="$(auth_ns "$NB_DOMAIN")"
    log "Authoritative name server of ${NB_DOMAIN}: ${ns:-(not found; using ${DNS_PUBLIC_RESOLVERS[*]})}"
    v6="$(global_ipv6)"
    if [[ "$NB_IPV4_INBOUND" != "no" ]]; then
        if [[ "$NB_CERT_MODE" == "cloudflare" ]]; then
            want_a="$(cat "$PUBLIC_IPV4_FILE" 2>/dev/null || true)"
            [[ -n "$want_a" ]] || fail "${PUBLIC_IPV4_FILE} is missing (run the cloudflare-dns step first)"
            log "Waiting up to $((DNS_WAIT_SECONDS / 60)) minutes until the A records of ${NB_DOMAIN} and ${admin} are ${want_a}..."
        fi
        while true; do
            a="$(dns_records "$ns" "$NB_DOMAIN" A)"
            a_admin="$(dns_records "$ns" "$admin" A)"
            if [[ -z "$want_a" || ( "$a" == "$want_a" && "$a_admin" == "$want_a" ) ]]; then
                break
            fi
            if (( waited >= DNS_WAIT_SECONDS )); then
                fail "A of ${NB_DOMAIN}=${a:-(none)}, ${admin}=${a_admin:-(none)} (expected ${want_a} for both)"
            fi
            sleep 10
            waited=$((waited + 10))
        done
        log "${NB_DOMAIN}: A=${a:-(none)}; ${admin}: A=${a_admin:-(none)}"
        [[ -n "$a" ]] || fail "${NB_DOMAIN} has no A record: add one with the public IPv4 of the router (DNS only)"
        [[ "$a" != *" "* ]] || fail "${NB_DOMAIN} has more than one A record (${a}): keep only the public IPv4 of the router"
        class="$(ipv4_class "$a")"
        case "$class" in
            private) fail "The A record of ${NB_DOMAIN} (${a}) is not a public address: set the public IPv4 of the router" ;;
            cloudflare) fail "The A record of ${NB_DOMAIN} (${a}) is a Cloudflare proxy address: turn the proxy off (DNS only) for ${NB_DOMAIN} and ${admin}" ;;
        esac
        [[ "$a_admin" == "$a" ]] \
            || fail "${admin} must have the same A record as ${NB_DOMAIN} (${a}), DNS only; it has ${a_admin:-none}"
        for name in "$NB_DOMAIN" "$admin"; do
            aaaa="$(dns_records "$ns" "$name" AAAA)"
            if [[ -n "$aaaa" && "$aaaa" != "$v6" ]]; then
                log "WARNING: ${name} has an AAAA record (${aaaa}) that is not the IPv6 of this CT (${v6:-none}): clients that prefer IPv6 fail. Remove it (the IPv6 of the CT changes when 02 creates it again)"
            fi
        done
        log "DNS OK: ${NB_DOMAIN} and ${admin} -> ${a}"
        return 0
    fi
    [[ -n "$v6" ]] || fail "The CT has no global IPv6 address (needed without incoming IPv4)"
    log "Waiting up to $((DNS_WAIT_AAAA_SECONDS / 60)) minutes until the AAAA records of ${NB_DOMAIN} and ${admin} are ${v6}..."
    while true; do
        aaaa="$(dns_records "$ns" "$NB_DOMAIN" AAAA)"
        aaaa_admin="$(dns_records "$ns" "$admin" AAAA)"
        if [[ "$aaaa" == "$v6" && "$aaaa_admin" == "$v6" ]]; then
            break
        fi
        if (( waited >= DNS_WAIT_AAAA_SECONDS )); then
            fail "AAAA of ${NB_DOMAIN}=${aaaa:-(none)}, ${admin}=${aaaa_admin:-(none)} (expected ${v6} for both)"
        fi
        if (( waited % 60 == 0 )); then
            log "Waiting: AAAA of ${NB_DOMAIN}=${aaaa:-(none)}, ${admin}=${aaaa_admin:-(none)}"
        fi
        sleep 10
        waited=$((waited + 10))
    done
    a="$(dns_records "$ns" "$NB_DOMAIN" A)"
    if [[ -n "$a" ]]; then
        log "WARNING: ${NB_DOMAIN} has an A record (${a}) but there is no incoming IPv4: clients that use IPv4 fail. Remove it"
    fi
    log "DNS OK: ${NB_DOMAIN} and ${admin} -> ${v6}"
}

################################################################################
# Function: step_certbot_dryrun
# Description: certbot + the DNS plugin of NB_CERT_MODE (certbot-dns-duckdns
#              or certbot-dns-cloudflare) in a venv (not in apt; snap does
#              not run in an unprivileged CT; NetBird plan R-3), then a dry run
#              of DNS-01 on the Let's Encrypt staging server: checks the token
#              and the DNS without using the rate limit of the production CA.
#              One name at a time: DuckDNS holds one TXT record per domain
#              (the domain and admin.<domain>, REVIEW_NOTES F-32).
################################################################################
step_certbot_dryrun() {
    CURRENT_STEP="certbot-dryrun"
    require_env NB_DOMAIN NB_CERT_MODE
    local name
    certbot_auth
    if [[ ! -x "${CERTBOT_VENV}/bin/certbot" ]]; then
        log "Installing certbot into ${CERTBOT_VENV}..."
        python3 -m venv "$CERTBOT_VENV"
        "${CERTBOT_VENV}/bin/pip" install -q --upgrade pip
        "${CERTBOT_VENV}/bin/pip" install -q certbot
    fi
    if ! "${CERTBOT_VENV}/bin/pip" show -q "$CERTBOT_PLUGIN" >/dev/null 2>&1; then
        "${CERTBOT_VENV}/bin/pip" install -q "$CERTBOT_PLUGIN"
    fi
    log "$(certbot_run --version)"
    if saved_certs_usable; then
        for name in "$NB_DOMAIN" "admin.${NB_DOMAIN}"; do
            log "Saved certificate of ${name} is usable ($(openssl x509 -in "/etc/letsencrypt/live/${name}/fullchain.pem" -noout -enddate)); dry run skipped"
        done
        return 0
    fi
    for name in "$NB_DOMAIN" "admin.${NB_DOMAIN}"; do
        log "certbot dry run (staging) for ${name} (takes about 1-2 minutes)..."
        certbot_run certonly --dry-run --non-interactive --agree-tos \
            --register-unsafely-without-email "${CERT_KEY_ARGS[@]}" "${CERTBOT_AUTH[@]}" -d "$name"
        log "certbot dry run succeeded for ${name}"
    done
}

################################################################################
# Function: step_docker
# Description: Docker CE and the compose plugin from the official apt
#              repository (NetBird plan R-5: nesting / keyctl and tun are set
#              by 0211); checks cgroup v2
################################################################################
step_docker() {
    CURRENT_STEP="docker"
    local codename
    if ! docker compose version >/dev/null 2>&1; then
        # shellcheck disable=SC1091
        codename="$(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")"
        [[ -n "$codename" ]] || fail "Ubuntu codename not found in /etc/os-release"
        log "Installing Docker CE (${codename}; output in ${APT_LOG})..."
        install -m 0755 -d /etc/apt/keyrings
        curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
        chmod a+r /etc/apt/keyrings/docker.asc
        echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu ${codename} stable" \
            > /etc/apt/sources.list.d/docker.list
        if ! { apt-get update && apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin; } >>"$APT_LOG" 2>&1; then
            tail -n 30 "$APT_LOG"
            fail "Docker installation failed (see ${APT_LOG} in the CT)"
        fi
    fi
    systemctl enable --now docker >/dev/null 2>&1
    log "$(docker version --format 'Docker {{.Server.Version}}'), $(docker compose version)"
    log "Docker: $(docker info --format 'cgroup v{{.CgroupVersion}}, cgroup driver {{.CgroupDriver}}, storage {{.Driver}}')"
    [[ "$(docker info --format '{{.CgroupVersion}}')" == "2" ]] || fail "Docker does not use cgroup v2"
}

################################################################################
# Function: nb_compose
# Description: docker compose in NB_DIR (docker-compose.yml and, if present,
#              docker-compose.override.yml)
################################################################################
nb_compose() {
    (cd "$NB_DIR" && docker compose "$@")
}

################################################################################
# Function: nb_wait_ready
# Description: Wait until the NetBird server answers on 127.0.0.1:8081
################################################################################
nb_wait_ready() {
    local waited=0
    until curl -fsS -o /dev/null "$NB_READY_URL" 2>/dev/null; do
        if (( waited >= NB_READY_WAIT_SECONDS )); then
            nb_compose logs --tail=40 netbird-server || true
            fail "The NetBird server does not answer on ${NB_READY_URL}"
        fi
        sleep 2
        waited=$((waited + 2))
    done
}

################################################################################
# Function: nb_check_listeners
# Description: 8080 / 8081 listen on 127.0.0.1 only, nothing on 3478 (other
#              services of the CT, e.g. sshd, are not checked)
################################################################################
nb_check_listeners() {
    local lines bad
    lines="$(ss -Hlntu '( sport = :8080 or sport = :8081 or sport = :3478 )' | awk '{print $1, $5}')"
    log "Listeners of 8080 / 8081 / 3478:"
    sed 's/^/  /' <<<"$lines"
    bad="$(grep -vE '^tcp 127\.0\.0\.1:808[01]$' <<<"$lines" || true)"
    [[ -z "$bad" ]] || fail "Unexpected listener: ${bad}"
    grep -q ' 127.0.0.1:8080$' <<<"$lines" || fail "Nothing listens on 127.0.0.1:8080 (dashboard)"
    grep -q ' 127.0.0.1:8081$' <<<"$lines" || fail "Nothing listens on 127.0.0.1:8081 (server)"
}

################################################################################
# Function: step_netbird_server
# Description: Generate the NetBird server with the official getting-started.sh
#              (latest; its size and sha256 are logged), rewrite the generated
#              files (nb_patch.py), pin the Docker network (its gateway is the
#              trusted proxy), start again and check that the server
#              answers, the listeners and the memory. The log lines of
#              NetBird are not checked (REVIEW_NOTES F-73: its wording may
#              change); no listener on 3478 shows that STUN is off
################################################################################
step_netbird_server() {
    CURRENT_STEP="netbird-server"
    require_env NB_DOMAIN NB_TCP_PORT
    local net subnet gw tz
    [[ ! -e "${NB_DIR}/config.yaml" ]] || fail "${NB_DIR}/config.yaml already exists (02 creates the CT again)"
    mkdir -p "$NB_DIR"
    curl -fsSL -o "${NB_DIR}/getting-started.sh" "$NB_GS_URL"
    log "getting-started.sh (latest): $(wc -c <"${NB_DIR}/getting-started.sh") bytes, sha256 $(sha256sum "${NB_DIR}/getting-started.sh" | cut -d' ' -f1)"

    log "Running getting-started.sh (non-interactive, Nginx type, 127.0.0.1; pulls the images; output in ${NB_GS_LOG})..."
    if ! (cd "$NB_DIR" && NETBIRD_NON_INTERACTIVE=true NETBIRD_DOMAIN="$NB_DOMAIN" \
            NETBIRD_REVERSE_PROXY_TYPE=2 NETBIRD_BIND_LOCALHOST_ONLY=true \
            timeout "$NB_GS_TIMEOUT" bash ./getting-started.sh) >"$NB_GS_LOG" 2>&1; then
        tail -n 30 "$NB_GS_LOG"
        fail "getting-started.sh failed or timed out (see ${NB_GS_LOG} in the CT)"
    fi

    # The network Docker chose (does not overlap the networks of the host)
    net="$(docker network inspect "$NB_NETWORK" --format '{{range .IPAM.Config}}{{.Subnet}} {{.Gateway}}{{"\n"}}{{end}}' \
        | grep -E '^[0-9]+\.' | head -n 1)" || fail "Docker network ${NB_NETWORK} not found"
    read -r subnet gw <<<"$net"
    [[ -n "$subnet" && -n "$gw" ]] || fail "No IPv4 subnet / gateway in the Docker network ${NB_NETWORK}"
    log "Docker network ${NB_NETWORK}: ${subnet}, gateway ${gw}"

    # The time zone of the CT (the one of the host: pct create --timezone
    # host) for the logs of the containers (REVIEW_NOTES F-47)
    tz="$(readlink -f /etc/localtime 2>/dev/null || true)"
    tz="${tz#/usr/share/zoneinfo/}"
    [[ "$tz" != /* ]] || tz=""
    python3 "${INSTALL_DIR}/nb_patch.py" --dir "$NB_DIR" --domain "$NB_DOMAIN" --port "$NB_TCP_PORT" \
        --subnet "$subnet" --gateway "$gw" --timezone "$tz" || fail "Rewriting the NetBird files failed"

    # down / up: the network is created again with the pinned subnet
    log "Starting NetBird again with the rewritten files..."
    nb_compose down >/dev/null 2>&1
    nb_compose up -d >/dev/null 2>&1 || { nb_compose up -d; fail "docker compose up failed"; }
    net="$(docker network inspect "$NB_NETWORK" --format '{{range .IPAM.Config}}{{.Subnet}} {{.Gateway}}{{"\n"}}{{end}}' \
        | grep -E '^[0-9]+\.' | head -n 1)"
    [[ "$net" == "${subnet} ${gw}" ]] || fail "Docker network ${NB_NETWORK} is '${net}', expected '${subnet} ${gw}'"
    log "Docker network pinned: ${subnet}, gateway ${gw}"
    log "Time of the containers: netbird-server $(docker exec netbird-server date '+%Z %z' 2>/dev/null || echo '?'), dashboard $(docker exec netbird-dashboard date '+%Z %z' 2>/dev/null || echo '?')"

    nb_wait_ready
    nb_check_listeners
    log "Memory: $(free -m | awk '/^Mem:/ {print "used " $3 " MB / " $2 " MB"}'); swap $(free -m | awk '/^Swap:/ {print "used " $3 " MB / " $2 " MB"}')"
    docker stats --no-stream --format '{{.Name}}: {{.MemUsage}}' | sed 's/^/  /'
    log "NetBird server running (127.0.0.1:8080 dashboard, 127.0.0.1:8081 server)"
}

################################################################################
# Function: nb_check_env_secrets
# Description: Stop when the new server would take its secrets from
#              environment variables (NB_SECRET_ENV_VARS, non-empty) in
#              /opt/netbird/.env or in the environment of netbird-server
#              (docker compose config): they override config.yaml, so the
#              server would run with new keys and the encrypted fields of
#              the restored data could not be read, without an error that
#              the checks see (REVIEW_NOTES F-74). Only the names are printed
################################################################################
nb_check_env_secrets() {
    local var found=() environment value
    for var in "${NB_SECRET_ENV_VARS[@]}"; do
        [[ -f "${NB_DIR}/.env" ]] || break
        # Empty: nothing, only a comment, or only quotes ("" or '')
        while IFS= read -r value; do
            value="$(sed -E 's/^[[:space:]]*#.*$//' <<<"$value" | tr -d " \t\"'")"
            if [[ -n "$value" ]]; then
                found+=("${var} (${NB_DIR}/.env)")
                break
            fi
        done < <(sed -nE "s/^[[:space:]]*(export[[:space:]]+)?${var}[[:space:]]*=(.*)$/\\2/p" "${NB_DIR}/.env")
    done
    environment="$(nb_compose config --format json 2>/dev/null \
        | jq -r '.services["netbird-server"].environment // {} | to_entries[] | select((.value // "") != "") | .key' 2>/dev/null || true)"
    for var in "${NB_SECRET_ENV_VARS[@]}"; do
        grep -qx "$var" <<<"$environment" && found+=("${var} (environment of netbird-server)")
    done
    if [[ ${#found[@]} -gt 0 ]]; then
        printf '  %s\n' "${found[@]}"
        fail "The new NetBird server takes secrets from environment variables: they override config.yaml, so the restored data would not be readable. Not restored"
    fi
}

################################################################################
# Function: step_restore_data
# Description: In place of api-init when 0212 restores the data of an earlier
#              CT (REVIEW_NOTES F-56): check that the new server does not
#              take its secrets from environment variables
#              (nb_check_env_secrets), stop the server, replace the volume
#              but the geo data (NB_VOLUME_EXCLUDES) with the saved one
#              (REVIEW_NOTES F-74), put the 3 secrets of the saved
#              config.yaml into the new one (nb_restore_secrets.py), start it
#              again and check that it runs with the data (setup_required
#              false). A saved /opt/netbird/.env is not restored (a
#              warning). The routing peer (/var/lib/netbird) is kept for the
#              step routing-peer. MSL_NB_RESTORE_FORCE_FAIL=1 fails at the end
#              (test of the failure; not documented).
################################################################################
step_restore_data() {
    CURRENT_STEP="restore-data"
    require_env NB_DOMAIN NB_TCP_PORT
    local tarball="${INSTALL_DIR}/${NB_RESTORE_TAR}" tmp vol f answer
    local -a keep=()
    [[ -s "$tarball" ]] || fail "${tarball} is missing (pushed by 0212)"
    [[ -f "${NB_DIR}/docker-compose.override.yml" ]] || fail "Run the step netbird-server first"
    nb_check_env_secrets
    tmp="$(mktemp -d /root/msl-nb-restore.XXXXXX)"
    tar -xzf "$tarball" -C "$tmp" --no-same-owner || fail "Cannot extract ${tarball}"
    [[ -s "${tmp}/${NB_VOLUME_PATH}/store.db" ]] || fail "No store.db in the saved data"
    [[ -s "${tmp}/opt/netbird/config.yaml" ]] || fail "No config.yaml in the saved data"
    [[ -d "${tmp}/var/lib/netbird" ]] || fail "No routing peer (var/lib/netbird) in the saved data"
    vol="$(docker volume inspect "$NB_VOLUME" --format '{{.Mountpoint}}')" || fail "Docker volume ${NB_VOLUME} not found"
    for f in "${NB_VOLUME_EXCLUDES[@]}"; do
        keep+=(! -name "$f")
    done
    # The secrets are taken from config.yaml only (nb_restore_secrets.py)
    if [[ -f "${tmp}/opt/netbird/.env" ]]; then
        log "WARNING: the saved data has /opt/netbird/.env; it is not restored (it stays in nb_data_backup/ on the host)"
    fi

    log "Stopping NetBird to put the saved data in place..."
    nb_compose stop >/dev/null 2>&1 || fail "docker compose stop failed"
    # The whole volume but the geo data of the new server (F-74): the saved
    # data of v2.3.2 and earlier has the databases only, the result is the same
    find "$vol" -mindepth 1 -maxdepth 1 "${keep[@]}" -exec rm -rf {} + || fail "Cannot empty the volume ${vol}"
    find "${tmp}/${NB_VOLUME_PATH}" -mindepth 1 -maxdepth 1 "${keep[@]}" -exec cp -a -t "$vol" {} + \
        || fail "Cannot copy the saved volume into ${vol}"
    log "Volume restored: $(find "$vol" -mindepth 1 -maxdepth 1 "${keep[@]}" -printf '%f ')(the geo data of the new server kept)"
    python3 "${INSTALL_DIR}/nb_restore_secrets.py" --old "${tmp}/opt/netbird/config.yaml" --new "${NB_DIR}/config.yaml" \
        || fail "Putting the saved secrets into ${NB_DIR}/config.yaml failed"
    rm -rf "${INSTALL_DIR:?}/${NB_RESTORE_PEER}" "${INSTALL_DIR:?}/${NB_RESTORE_GUARD}" "${INSTALL_DIR:?}/${NB_RESTORE_HISTORY}"
    mv "${tmp}/var/lib/netbird" "${INSTALL_DIR}/${NB_RESTORE_PEER}"
    # The allowed countries of the earlier CT (saved since v2.2.1), for the step guard
    if [[ -s "${tmp}${NB_GUARD_CONF}" ]]; then
        install -m 0600 "${tmp}${NB_GUARD_CONF}" "${INSTALL_DIR}/${NB_RESTORE_GUARD}"
        log "Allowed countries of the saved data kept for the step guard: $(sed -n 's/^COUNTRIES=//p' "${INSTALL_DIR}/${NB_RESTORE_GUARD}")"
    fi
    # The counts of the access guard of the earlier CT (REVIEW_NOTES F-71)
    if [[ -s "${tmp}${NB_GUARD_HISTORY}" ]]; then
        install -m 0644 "${tmp}${NB_GUARD_HISTORY}" "${INSTALL_DIR}/${NB_RESTORE_HISTORY}"
        log "Counts of the access guard of the saved data kept for the step guard: $(grep -vc '^#' "${INSTALL_DIR}/${NB_RESTORE_HISTORY}") lines"
    fi
    chmod 0700 "${INSTALL_DIR}/${NB_RESTORE_PEER}"
    rm -rf "$tmp" "$tarball"

    log "Starting NetBird with the restored data..."
    nb_compose up -d --force-recreate >/dev/null 2>&1 || { nb_compose up -d --force-recreate; fail "docker compose up failed"; }
    nb_wait_ready
    nb_check_listeners
    answer="$(curl -fsS --max-time 10 "$NB_INSTANCE_URL" 2>/dev/null || true)"
    [[ "$(jq -r '.setup_required' <<<"$answer" 2>/dev/null)" == "false" ]] \
        || fail "The NetBird server does not run with the restored data (${NB_INSTANCE_URL}: ${answer:-no answer})"
    [[ "${MSL_NB_RESTORE_FORCE_FAIL:-}" != "1" ]] || fail "Forced failure of the restore (MSL_NB_RESTORE_FORCE_FAIL=1)"
    log "NetBird server running with the restored data (setup_required: false)"
}

################################################################################
# Function: step_api_init
# Description: Start the server with NB_SETUP_PAT_ENABLED (msl-setup-pat.yml,
#              given with -f so the pinned network in the override stays),
#              run nb_api_init.py, then start it again without the setting
#              and check that it is gone.
#              ORDER: this must run before Nginx is configured. While
#              NB_SETUP_PAT_ENABLED is set, /api/setup accepts requests
#              without authentication; now 8081 is bound to 127.0.0.1 and
#              nothing outside the CT reaches the server.
################################################################################
step_api_init() {
    CURRENT_STEP="api-init"
    require_env NB_OWNER_EMAIL NB_DOMAIN
    local rc=0
    [[ -f "${NB_DIR}/docker-compose.override.yml" ]] || fail "Run the step netbird-server first"
    [[ ! -e /etc/nginx/sites-enabled/netbird ]] || fail "Nginx is configured already: /api/setup must not be reachable"
    mkdir -p "$CONF_DIR"
    chmod 0700 "$CONF_DIR"

    printf 'services:\n  netbird-server:\n    environment:\n      NB_SETUP_PAT_ENABLED: "true"\n' \
        > "${NB_DIR}/${NB_PAT_COMPOSE}"
    log "Starting the server with NB_SETUP_PAT_ENABLED (setup-time PAT)..."
    nb_compose -f docker-compose.yml -f docker-compose.override.yml -f "$NB_PAT_COMPOSE" \
        up -d --force-recreate netbird-server >/dev/null 2>&1
    nb_wait_ready

    python3 "${INSTALL_DIR}/nb_api_init.py" --env "${INSTALL_DIR}/.env" --conf-dir "$CONF_DIR" \
        --email "$NB_OWNER_EMAIL" --domain "$NB_DOMAIN" || rc=$?

    # Always remove the setting, also when the initialization failed
    rm -f "${NB_DIR}/${NB_PAT_COMPOSE}"
    log "Starting the server without NB_SETUP_PAT_ENABLED..."
    nb_compose up -d --force-recreate netbird-server >/dev/null 2>&1
    if docker inspect netbird-server --format '{{range .Config.Env}}{{println .}}{{end}}' | grep -q '^NB_SETUP_PAT_ENABLED='; then
        fail "NB_SETUP_PAT_ENABLED is still set in the netbird-server container"
    fi
    nb_wait_ready
    [[ "$rc" -eq 0 ]] || fail "NetBird API initialization failed (exit ${rc})"
    log "NetBird initialized; NB_SETUP_PAT_ENABLED removed"
}

################################################################################
# Function: env_val
# Description: A value of the .env of MSL Setup sent with the files
################################################################################
env_val() {
    local v
    v="$(sed -n "s/^$1=//p" "${INSTALL_DIR}/.env" | tail -n 1)"
    v="${v%\"}"; v="${v#\"}"
    [[ -n "$v" ]] || fail "$1 is not set in ${INSTALL_DIR}/.env"
    printf '%s' "$v"
}

################################################################################
# Function: cert_usable
# Description: True if the Let's Encrypt certificate of a name ($1) exists, is
#              not from the staging CA, has the name in its SAN, is valid for
#              CERT_MIN_DAYS more days, and has its renewal configuration.
#              Prints the reason when not.
################################################################################
cert_usable() {
    local name="$1" crt="/etc/letsencrypt/live/${1}/fullchain.pem"
    [[ -s "$crt" && -s "/etc/letsencrypt/live/${name}/privkey.pem" ]] \
        || { log "No certificate for ${name}"; return 1; }
    [[ -s "/etc/letsencrypt/renewal/${name}.conf" ]] \
        || { log "No renewal configuration for ${name}"; return 1; }
    if openssl x509 -in "$crt" -noout -issuer | grep -qi staging; then
        log "The certificate of ${name} is from the staging CA"; return 1
    fi
    openssl x509 -in "$crt" -noout -ext subjectAltName 2>/dev/null | grep -qF "DNS:${name}" \
        || { log "${name} is not in the SAN of its certificate"; return 1; }
    openssl x509 -in "$crt" -noout -checkend $((CERT_MIN_DAYS * 86400)) >/dev/null \
        || { log "The certificate of ${name} expires within ${CERT_MIN_DAYS} days"; return 1; }
    openssl x509 -in "$crt" -noout -text | grep -qF "$CERT_KEY_CURVE" \
        || { log "The key of the certificate of ${name} is not ECDSA P-384 (REVIEW_NOTES F-57)"; return 1; }
    return 0
}

################################################################################
# Function: issue_cert
# Description: Take the certificate of a name ($1) from Let's Encrypt
#              (production; NetBird plan R-4: the dry run before checked the
#              token and DNS-01). Removes an unusable lineage of the name
#              first (no <name>-0001).
################################################################################
issue_cert() {
    local name="$1"
    rm -rf "/etc/letsencrypt/live/${name:?}" "/etc/letsencrypt/archive/${name:?}" \
        "/etc/letsencrypt/renewal/${name:?}.conf"
    certbot_auth
    log "Taking the certificate of ${name} from Let's Encrypt (about 1-2 minutes)..."
    certbot_run certonly --non-interactive --agree-tos \
        --register-unsafely-without-email "${CERT_KEY_ARGS[@]}" "${CERTBOT_AUTH[@]}" -d "$name"
    cert_usable "$name" || fail "The new certificate of ${name} is not usable"
}

################################################################################
# Function: step_cert
# Description: The certificates of NB_DOMAIN and admin.NB_DOMAIN (one each:
#              DuckDNS holds one TXT record, and Nginx needs static paths).
#              Use the saved ones (letsencrypt.tar.gz pushed by the host from
#              nb_cert_backup/<domain>/) when usable; take the others from
#              Let's Encrypt, one after the other (a saved set from before
#              admin.<domain> gets only that one). Install the renew timer and
#              the deploy hook (reload Nginx). Writes "restored" (nothing new)
#              or "issued" (the host saves the set again) to
#              /etc/msl-netbird/cert.source.
################################################################################
step_cert() {
    CURRENT_STEP="cert"
    require_env NB_DOMAIN NB_CERT_MODE
    if [[ "$NB_CERT_MODE" == "manual" ]]; then
        cert_manual
        return 0
    fi
    local source="restored" name tarball="${INSTALL_DIR:?}/${CERT_BACKUP_TAR:?}"
    if [[ -s "$tarball" ]]; then
        log "Restoring the saved certificates of ${NB_DOMAIN}..."
        rm -rf /etc/letsencrypt
        tar -xzf "$tarball" -C /
        rm -f "$tarball"
    else
        # The dry run left a staging account and no certificate: start clean
        rm -rf /etc/letsencrypt
    fi
    for name in "$NB_DOMAIN" "admin.${NB_DOMAIN}"; do
        if cert_usable "$name"; then
            log "Certificate of ${name} (restored): $(openssl x509 -in "/etc/letsencrypt/live/${name}/fullchain.pem" -noout -enddate)"
            continue
        fi
        [[ -x "${CERTBOT_VENV}/bin/certbot" ]] || fail "certbot is not installed (run certbot-dryrun first)"
        issue_cert "$name"
        source="issued"
        log "Certificate of ${name} (issued): $(openssl x509 -in "/etc/letsencrypt/live/${name}/fullchain.pem" -noout -enddate)"
    done

    install -m 0755 -d /etc/letsencrypt/renewal-hooks/deploy
    install -m 0755 "${INSTALL_DIR}/msl-certbot-deploy-reload-nginx.sh" \
        /etc/letsencrypt/renewal-hooks/deploy/msl-reload-nginx.sh
    install -m 0644 "${INSTALL_DIR}/msl-certbot-renew.service" /etc/systemd/system/
    install -m 0644 "${INSTALL_DIR}/msl-certbot-renew.timer" /etc/systemd/system/
    systemctl daemon-reload
    systemctl enable --now msl-certbot-renew.timer >/dev/null 2>&1
    log "msl-certbot-renew.timer enabled (twice a day); deploy hook reloads Nginx"
    printf '%s\n' "$source" > "${CONF_DIR}/cert.source"
}

################################################################################
# Function: cert_manual
# Description: The certificate and key of the user (checked by 02, pushed by
#              0212) to TLS_MANUAL_DIR/<domain>/; admin.<domain> is a link to
#              the same directory (one certificate for both names: one file
#              pair to replace when it is renewed). Checked again here: the key
#              matches, both names, not expired. No renew timer.
################################################################################
cert_manual() {
    local crt="${INSTALL_DIR}/manual-fullchain.pem" key="${INSTALL_DIR}/manual-privkey.pem"
    local dir="${TLS_MANUAL_DIR}/${NB_DOMAIN}" name
    [[ -s "$crt" && -s "$key" ]] || fail "The manual certificate files were not pushed to ${INSTALL_DIR}"
    [[ "$(openssl x509 -in "$crt" -noout -pubkey)" == "$(openssl pkey -in "$key" -pubout)" ]] \
        || fail "The key does not match the certificate"
    for name in "$NB_DOMAIN" "admin.${NB_DOMAIN}"; do
        openssl x509 -in "$crt" -noout -checkhost "$name" >/dev/null \
            || fail "The certificate is not valid for ${name}"
    done
    openssl x509 -in "$crt" -noout -checkend 0 >/dev/null || fail "The certificate has expired"
    rm -rf "${TLS_MANUAL_DIR:?}"
    install -d -m 0700 "$dir"
    install -m 0644 "$crt" "${dir}/fullchain.pem"
    install -m 0600 "$key" "${dir}/privkey.pem"
    ln -sfn "$NB_DOMAIN" "${TLS_MANUAL_DIR}/admin.${NB_DOMAIN}"
    rm -f "$crt" "$key"
    log "Certificate (manual) in ${dir} (admin.${NB_DOMAIN} links to it): $(openssl x509 -in "${dir}/fullchain.pem" -noout -enddate)"
    printf 'manual\n' > "${CONF_DIR}/cert.source"
}

################################################################################
# Function: dashboard_client_secret
# Description: The effective AUTH_CLIENT_SECRET of the dashboard service
#              (docker compose config: dashboard.env and environment:)
################################################################################
dashboard_client_secret() {
    nb_compose config --format json dashboard \
        | jq -r '.services.dashboard.environment.AUTH_CLIENT_SECRET // ""'
}

################################################################################
# Function: step_nginx
# Description: Nginx in front of NetBird on NB_TCP_PORT (IPv4 and IPv6) from
#              nginx-netbird.conf.tmpl and nginx-netbird-common.conf (NetBird
#              plan 2.4, private management plane: the pages of the dashboard,
#              the invitation and two GET APIs are open, the rest of the API
#              answers the admin sources only; admin.<domain> shows the
#              dashboard to the admin sources only, REVIEW_NOTES F-32). Stops
#              first if the dashboard has a client secret (the open pages
#              expose its static files). The config is written to
#              sites-available, then linked (evaluation 4: a real file in
#              sites-enabled hid the edits). /etc/hosts maps both names to
#              PT_IG_IP (the CT reaches itself without hairpin NAT). Installs
#              msl-netbird-check. Checks: the listeners, the dashboard on both
#              names and the issuer of the IdP with the real certificates.
################################################################################
step_nginx() {
    CURRENT_STEP="nginx"
    require_env NB_DOMAIN NB_TCP_PORT NB_CERT_MODE
    local ml_gw pt_ig_ip v6 v6_line="" v6_net="" url code issuer lines secret
    ml_gw="$(env_val ML_GW)"
    pt_ig_ip="$(env_val PT_IG_IP)"

    # The dashboard writes AUTH_CLIENT_SECRET into its static files, which
    # are open (NetBird docs: private management plane)
    secret="$(dashboard_client_secret)" || fail "docker compose config dashboard failed"
    [[ -z "$secret" ]] || fail "AUTH_CLIENT_SECRET of the dashboard is not empty: the open pages would expose it (NetBird changed its defaults?)"
    log "AUTH_CLIENT_SECRET of the dashboard is empty"

    v6="$(global_ipv6)"
    if [[ -n "$v6" ]]; then
        v6_net="$(python3 -c 'import ipaddress, sys; print(ipaddress.ip_interface(sys.argv[1] + "/64").network)' "$v6")"
        v6_line="    ${v6_net} 1;"
    fi

    if ! command -v nginx >/dev/null 2>&1; then
        log "Installing Nginx (output in ${APT_LOG})..."
        apt-get install -y nginx >>"$APT_LOG" 2>&1 || { tail -n 30 "$APT_LOG"; fail "apt-get install nginx failed"; }
    fi
    sed -e "s|@NB_DOMAIN@|${NB_DOMAIN}|g" -e "s|@NB_TCP_PORT@|${NB_TCP_PORT}|g" \
        -e "s|@ML_GW@|${ml_gw}|g" -e "s|@PT_IG_IP@|${pt_ig_ip}|g" -e "s|@TLS_DIR@|$(tls_dir)|g" \
        -e "s|^@IPV6_ALLOW@$|${v6_line}|" \
        "${INSTALL_DIR}/nginx-netbird.conf.tmpl" > "${NGINX_SITE}.new"
    if grep -q '@[A-Z0-9_]*@' "${NGINX_SITE}.new"; then
        fail "Placeholders left in the Nginx configuration: $(grep -o '@[A-Z0-9_]*@' "${NGINX_SITE}.new" | sort -u | tr '\n' ' ')"
    fi
    mv "${NGINX_SITE}.new" "$NGINX_SITE"
    # The main context of nginx.conf includes modules-enabled/*.conf: a
    # directive of the main context goes there, so that nginx.conf of the
    # package stays unchanged (its updates apply without a question)
    printf '# MSL Setup (REVIEW_NOTES F-52): the main context of nginx.conf reads this
# directory. Old workers of a reload end after 1 hour at the latest (the
# gRPC and relay connections last up to 1 day; the clients connect again).
worker_shutdown_timeout 1h;
' \
        > "$NGINX_MAIN_CONF"
    install -m 0755 -d "$(dirname "$NGINX_COMMON")"
    install -m 0644 "${INSTALL_DIR}/nginx-netbird-common.conf" "$NGINX_COMMON"
    if [[ ! -e "$NGINX_ADMINS" ]]; then
        cat > "$NGINX_ADMINS" <<'ADMINS'
# Admin sources of the NetBird dashboard and API, added to the geo block of
# /etc/nginx/sites-available/netbird (private networks except the router).
# The most specific entry wins. Examples:
#   203.0.113.10 1;      allow the exit address of another VPN
#   10.20.0.0/16 0;      deny a private network
# Then: sudo nginx -t && sudo systemctl reload nginx && sudo msl-netbird-check
ADMINS
    fi
    ln -sfn "$NGINX_SITE" /etc/nginx/sites-enabled/netbird
    rm -f /etc/nginx/sites-enabled/default
    log "Admin sources: 127.0.0.1, ::1, 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, fc00::/7${v6_net:+, ${v6_net}}; not ${ml_gw} (router); and ${NGINX_ADMINS}"
    nginx -t 2>&1
    systemctl enable nginx >/dev/null 2>&1
    systemctl restart nginx

    install -m 0755 "${INSTALL_DIR}/msl-netbird-check.sh" "$NB_CHECK_BIN"
    install -d -m 0700 "$(dirname "$NB_CHECK_ENV")"
    printf 'NB_DOMAIN=%s\nNB_TCP_PORT=%s\nML_GW=%s\nTLS_DIR=%s\nNGINX_SITE_SHA256=%s\nNGINX_COMMON_SHA256=%s\n' \
        "$NB_DOMAIN" "$NB_TCP_PORT" "$ml_gw" "$(tls_dir)" "$(sha256sum "$NGINX_SITE" | cut -d' ' -f1)" \
        "$(sha256sum "$NGINX_COMMON" | cut -d' ' -f1)" > "$NB_CHECK_ENV"
    chmod 0600 "$NB_CHECK_ENV"
    log "Installed ${NB_CHECK_BIN} (${NB_CHECK_ENV})"

    sed -i "/[[:space:]]\(admin\.\)\?${NB_DOMAIN//./\\.}\([[:space:]]\|$\)/d" /etc/hosts
    printf '%s %s admin.%s\n' "$pt_ig_ip" "$NB_DOMAIN" "$NB_DOMAIN" >> /etc/hosts
    log "/etc/hosts: ${pt_ig_ip} ${NB_DOMAIN} admin.${NB_DOMAIN}"

    lines="$(ss -Hlnt "( sport = :${NB_TCP_PORT} )" | awk '{print $4}' | sort -u)"
    log "Listeners of ${NB_TCP_PORT}/tcp: $(tr '\n' ' ' <<<"$lines")"
    grep -qx "0.0.0.0:${NB_TCP_PORT}" <<<"$lines" || fail "Nginx does not listen on 0.0.0.0:${NB_TCP_PORT}"
    grep -qx "\[::\]:${NB_TCP_PORT}" <<<"$lines" || fail "Nginx does not listen on [::]:${NB_TCP_PORT}"

    # Through Nginx with certificate verification (the name resolves to PT_IG_IP)
    url="https://${NB_DOMAIN}:${NB_TCP_PORT}"
    code="$(curl -sS -o /dev/null -w '%{http_code}' "${url}/" || true)"
    [[ "$code" == "200" ]] || fail "Dashboard ${url}/ answers ${code:-nothing} (expected 200)"
    issuer="$(curl -fsS "${url}/oauth2/.well-known/openid-configuration" | jq -r '.issuer // empty' || true)"
    [[ "$issuer" == "${url}/oauth2" ]] || fail "Issuer is '${issuer}' (expected ${url}/oauth2)"
    url="https://admin.${NB_DOMAIN}:${NB_TCP_PORT}"
    code="$(curl -sS -o /dev/null -w '%{http_code}' "${url}/" || true)"
    [[ "$code" == "200" ]] || fail "Dashboard ${url}/ answers ${code:-nothing} (expected 200 from this CT)"
    log "Nginx OK: dashboard 200 on both names, issuer ${issuer} (certificates verified)"
}

################################################################################
# Function: step_routing_peer
# Description: The NetBird client in the CT as the routing peer: the official
#              install.sh (latest; size and sha256 logged), netbird up with
#              the one-off setup key from a file (not on the command line) and
#              the WireGuard port NB_UDP_PORT; waits until Management and
#              Signal are Connected and, for a new peer, the NetBird IP is
#              in VPN_POOL (the network range set by nb_api_init.py). The
#              key file is removed afterwards (the key is used up). A
#              restored peer keeps the settings of the earlier CT: its
#              address is only logged (REVIEW_NOTES F-73)
################################################################################
step_routing_peer() {
    CURRENT_STEP="routing-peer"
    require_env NB_DOMAIN NB_TCP_PORT
    local udp_port vpn_pool key="${CONF_DIR:?}/routing-peer.setupkey" script status ip waited=0
    local saved="${INSTALL_DIR}/${NB_RESTORE_PEER}" restored=false
    udp_port="$(env_val NB_UDP_PORT)"
    vpn_pool="$(env_val VPN_POOL)"
    script="${INSTALL_DIR}/netbird-install.sh"
    # Restored (REVIEW_NOTES F-56): the saved peer (its WireGuard key) instead
    # of a setup key: the same peer connects again, no second peer
    [[ -d "$saved" || -s "$key" ]] || fail "${key} is missing (run api-init first)"

    if ! command -v netbird >/dev/null 2>&1; then
        curl -fsSL -o "$script" "$NB_CLIENT_INSTALL_URL"
        log "install.sh (latest): $(wc -c <"$script") bytes, sha256 $(sha256sum "$script" | cut -d' ' -f1)"
        log "Installing the NetBird client (output in ${NB_CLIENT_LOG})..."
        if ! sh "$script" >"$NB_CLIENT_LOG" 2>&1; then
            tail -n 30 "$NB_CLIENT_LOG"
            fail "NetBird client installation failed (see ${NB_CLIENT_LOG} in the CT)"
        fi
    fi
    log "NetBird client $(netbird version 2>/dev/null | head -n 1)"
    netbird service install >/dev/null 2>&1 || true
    netbird service start >/dev/null 2>&1 || true

    if [[ -d "$saved" ]]; then
        restored=true
        log "Restoring the routing peer of the saved data (the same peer and WireGuard key)..."
        netbird service stop >/dev/null 2>&1 || true
        rm -rf /var/lib/netbird
        cp -a "$saved" /var/lib/netbird
        chown -R root:root /var/lib/netbird
        chmod 0750 /var/lib/netbird
        rm -rf "$saved"
        netbird service start >/dev/null 2>&1 || fail "netbird service start failed"
    else
        log "Registering the routing peer (netbird up, WireGuard port ${udp_port})..."
        netbird up --management-url "https://${NB_DOMAIN}:${NB_TCP_PORT}" --setup-key-file "$key" \
            --wireguard-port "$udp_port" 2>&1
        rm -f "$key"
    fi
    while true; do
        status="$(netbird status -d 2>&1 || true)"
        if grep -q '^Management: Connected' <<<"$status" && grep -q '^Signal: Connected' <<<"$status"; then
            break
        fi
        if (( waited >= NB_CONNECT_WAIT_SECONDS )); then
            printf '%s\n' "$status" | head -n 40
            fail "The routing peer is not connected to the NetBird server"
        fi
        sleep 3
        waited=$((waited + 3))
    done
    grep -E '^(Management|Signal|Relays|NetBird IP|Interface type):' <<<"$status" | sed 's/^/  /'
    ip="$(sed -n 's|^NetBird IP: \([0-9.]*\)/.*|\1|p' <<<"$status" | head -n 1)"
    systemctl is-enabled netbird >/dev/null 2>&1 || fail "The netbird service is not enabled (it must start with the CT)"
    if [[ "$restored" == true ]]; then
        log "Routing peer connected: NetBird IP ${ip:-unknown} (the saved peer restored; its settings are not checked)"
        return 0
    fi
    python3 -c 'import ipaddress, sys; sys.exit(0 if ipaddress.ip_address(sys.argv[1]) in ipaddress.ip_network(sys.argv[2]) else 1)' \
        "${ip:-0.0.0.0}" "$vpn_pool" || fail "NetBird IP '${ip}' is not in VPN_POOL ${vpn_pool}"
    log "Routing peer connected: NetBird IP ${ip} (in ${vpn_pool}); setup key file removed"
}

################################################################################
# Function: step_admin_user
# Description: The SSH login of the CT (user request 2026-12-02): user
#              msladmin (sudo) with a random password that must be changed at
#              the first login (chage -d 0). sshd listens on PT_IG_IP only (as
#              the Pritunl VM, CLAUDE.md 2.4) and refuses root. The password is
#              written to /etc/msl-netbird/admin.password (0600) for the notes;
#              0212 removes it after writing the notes.
################################################################################
step_admin_user() {
    CURRENT_STEP="admin-user"
    local pt_ig_ip lines
    pt_ig_ip="$(env_val PT_IG_IP)"
    if ! id "$ADMIN_USER" >/dev/null 2>&1; then
        useradd -m -s /bin/bash -G sudo "$ADMIN_USER"
    fi
    python3 -c 'import secrets, string
a = string.ascii_letters + string.digits
while True:
    p = "".join(secrets.choice(a) for _ in range(20))
    if any(c.islower() for c in p) and any(c.isupper() for c in p) and any(c.isdigit() for c in p):
        print(p)
        break' > "${CONF_DIR}/admin.password"
    chmod 0600 "${CONF_DIR}/admin.password"
    printf '%s:%s\n' "$ADMIN_USER" "$(cat "${CONF_DIR}/admin.password")" | chpasswd
    chage -d 0 "$ADMIN_USER"
    log "User ${ADMIN_USER} (sudo): password must be changed at the first login"

    install -m 0755 -d /etc/ssh/sshd_config.d
    printf '# MSL Setup: SSH on the MainLAN address only, no root login\nListenAddress %s\nPermitRootLogin no\nPasswordAuthentication yes\nKbdInteractiveAuthentication yes\n' \
        "$pt_ig_ip" > /etc/ssh/sshd_config.d/99-msl.conf
    sshd -t
    # Ubuntu: sshd is socket activated; the generator reads ListenAddress
    systemctl daemon-reload
    if systemctl is-enabled ssh.socket >/dev/null 2>&1; then
        systemctl restart ssh.socket
    fi
    systemctl restart ssh
    sleep 1
    lines="$(ss -Hlnt '( sport = :22 )' | awk '{print $4}' | sort -u)"
    log "Listeners of 22/tcp: $(tr '\n' ' ' <<<"$lines")"
    [[ "$lines" == "${pt_ig_ip}:22" ]] || fail "sshd must listen on ${pt_ig_ip}:22 only"
}

################################################################################
# Function: step_guard
# Description: The access guard (REVIEW_NOTES F-44, F-45; hardening plan,
#              stage 3): nftables and fail2ban, msl-netbird-guard (the
#              table inet msl_guard: exempt, ban and allowed countries on the
#              NetBird ports), its units (load at boot before Nginx and the
#              routing peer; the country data refreshed once a month), the
#              fail2ban jail on the login log of Nginx. The country data of
#              the five RIRs is downloaded (a failure stops the setup). The
#              allowed countries: NB_GUARD_COUNTRIES, else the guard.conf of
#              the restored data, else the time zone of the host, else the
#              public IPv4 / the IPv6 of this CT, else off with a warning.
#              Must run after the checks that use the probe server.
################################################################################
step_guard() {
    CURRENT_STEP="guard"
    require_env NB_TCP_PORT
    local udp_port pt_ig_ip vpn_pool out restored="${INSTALL_DIR}/${NB_RESTORE_GUARD}" args=()
    udp_port="$(env_val NB_UDP_PORT)"
    pt_ig_ip="$(env_val PT_IG_IP)"
    vpn_pool="$(env_val VPN_POOL)"
    log "Installing nftables and fail2ban (output in ${APT_LOG})..."
    apt_run install -y nftables fail2ban
    # fail2ban starts with the package: stop it until its jail is in place
    systemctl stop fail2ban >/dev/null 2>&1 || true
    log "nftables.service: $(systemctl is-enabled nftables.service 2>/dev/null || true) (not used: its flush ruleset would remove the rules of Docker and NetBird)"

    install -m 0755 "${INSTALL_DIR}/msl-netbird-guard.py" "$NB_GUARD_BIN"
    install -d -m 0700 "$CONF_DIR"
    printf '# MSL Setup: values of the access guard (written by 02; do not edit)\nNB_TCP_PORT=%s\nNB_UDP_PORT=%s\nPT_IG_IP=%s\nVPN_POOL=%s\n' \
        "$NB_TCP_PORT" "$udp_port" "$pt_ig_ip" "$vpn_pool" > "$NB_GUARD_ENV"
    chmod 0600 "$NB_GUARD_ENV"

    log "Downloading the country data (delegation files of the five RIRs, about 50 MB)..."
    "$NB_GUARD_BIN" fetch || fail "The country data could not be downloaded (see above)"
    if [[ -n "${NB_GUARD_COUNTRIES:-}" ]]; then
        args+=(--countries "$NB_GUARD_COUNTRIES")
    fi
    [[ -s "$restored" ]] && args+=(--restored "$restored")
    args+=(--timezone "${NB_HOST_TZ:-}")
    "$NB_GUARD_BIN" setup "${args[@]}" || fail "The allowed countries could not be set (see above)"
    rm -f "$restored"
    # The counts of the earlier CT (REVIEW_NOTES F-71); its last line is the
    # cut of the rebuild, so the first cut here is not marked
    if [[ -s "${INSTALL_DIR}/${NB_RESTORE_HISTORY}" ]]; then
        install -d -m 0755 "$(dirname "$NB_GUARD_HISTORY")"
        install -m 0644 "${INSTALL_DIR}/${NB_RESTORE_HISTORY}" "$NB_GUARD_HISTORY"
        rm -f "${INSTALL_DIR}/${NB_RESTORE_HISTORY}"
        log "Counts of the access guard restored: $(grep -vc '^#' "$NB_GUARD_HISTORY") lines"
    fi
    "$NB_GUARD_BIN" load || fail "The access guard could not be loaded (see above)"

    # Nginx writes the login log since the step nginx; fail2ban needs the file
    if [[ ! -e "$NB_LOGIN_LOG" ]]; then
        install -m 0640 -o www-data -g adm /dev/null "$NB_LOGIN_LOG"
    fi
    install -m 0644 "${INSTALL_DIR}/fail2ban-msl-netbird-login.filter" /etc/fail2ban/filter.d/msl-netbird-login.conf
    install -m 0644 "${INSTALL_DIR}/fail2ban-msl-netbird-guard.action" /etc/fail2ban/action.d/msl-netbird-guard.conf
    install -m 0644 "${INSTALL_DIR}/fail2ban-msl-netbird.jail" /etc/fail2ban/jail.d/msl-netbird.conf
    install -d -m 0755 /etc/systemd/system/fail2ban.service.d
    install -m 0644 "${INSTALL_DIR}/fail2ban-msl-netbird.dropin" /etc/systemd/system/fail2ban.service.d/msl-netbird.conf
    install -m 0644 "${INSTALL_DIR}/msl-netbird-guard.service" /etc/systemd/system/
    install -m 0644 "${INSTALL_DIR}/msl-netbird-guard-update.service" /etc/systemd/system/
    install -m 0644 "${INSTALL_DIR}/msl-netbird-guard-update.timer" /etc/systemd/system/
    install -m 0644 "${INSTALL_DIR}/msl-netbird-guard-cut.service" /etc/systemd/system/
    install -m 0644 "${INSTALL_DIR}/msl-netbird-guard-cut.timer" /etc/systemd/system/
    systemctl daemon-reload
    # The start loads the table again (the same content): the unit is active
    systemctl enable msl-netbird-guard.service msl-netbird-guard-update.timer msl-netbird-guard-cut.timer >/dev/null 2>&1
    systemctl start msl-netbird-guard.service msl-netbird-guard-update.timer msl-netbird-guard-cut.timer
    fail2ban-client -t >/dev/null 2>&1 || { fail2ban-client -t 2>&1 | tail -n 20; fail "fail2ban configuration test failed"; }
    systemctl enable fail2ban >/dev/null 2>&1
    systemctl restart fail2ban
    for _ in $(seq 1 15); do
        fail2ban-client status "$F2B_JAIL" >/dev/null 2>&1 && break
        sleep 1
    done
    fail2ban-client status "$F2B_JAIL" >/dev/null 2>&1 || { journalctl -u fail2ban -n 20 --no-pager; fail "The fail2ban jail ${F2B_JAIL} is not running"; }
    log "fail2ban: jail ${F2B_JAIL} on ${NB_LOGIN_LOG} ($(sed -n 's/^\(findtime\|maxretry\|bantime\) = //p' /etc/fail2ban/jail.d/msl-netbird.conf | paste -sd/ -): findtime/maxretry/bantime)"
    out="$("$NB_GUARD_BIN" check)"
    sed 's/^/  /' <<<"$out"
    ! grep -q '^NG' <<<"$out" || fail "The access guard is not complete (NG above)"
}

################################################################################
# Function: step_finish
# Description: The daily check (REVIEW_NOTES F-51: msl-netbird-check once a
#              day by a timer, the result in the journal; mslnb status shows
#              the last one), msl-netbird-update (the steps of mslnb update
#              in the CT, F-55), then the apt cache (REVIEW_NOTES F-48: the
#              packages of the setup, about 100 MB or more on the small disk).
#              The lists stay (the next apt update needs them). 0212 reboots
#              the CT after it.
################################################################################
step_finish() {
    CURRENT_STEP="finish"
    install -m 0644 "${INSTALL_DIR}/msl-netbird-check.service" /etc/systemd/system/
    install -m 0644 "${INSTALL_DIR}/msl-netbird-check.timer" /etc/systemd/system/
    install -m 0755 "${INSTALL_DIR}/msl-netbird-update.sh" "$NB_UPDATE_BIN"
    systemctl daemon-reload
    systemctl enable msl-netbird-check.timer >/dev/null 2>&1
    log "msl-netbird-check.timer enabled (once a day; starts with the reboot)"
    apt-get clean
    log "apt cache cleaned; disk: $(df -h / | awk 'NR == 2 {print "used " $3 " / " $2}')"
}

################################################################################
# Function: step_wait_ready
# Description: After the reboot by 0212 (REVIEW_NOTES F-48): wait until the
#              services of NetBird came back by themselves (up to
#              READY_WAIT_SECONDS): eth0 has PT_IG_IP, Docker, the NetBird
#              server on 127.0.0.1:8081, Nginx with the dashboard on the
#              domain (200), the routing peer Connected, the table of the
#              access guard and the jail of fail2ban. Shows what is missing
#              and stops when the time is over.
################################################################################
step_wait_ready() {
    CURRENT_STEP="wait-ready"
    require_env NB_DOMAIN NB_TCP_PORT
    local pt_ig_ip waited=0 missing status
    pt_ig_ip="$(env_val PT_IG_IP)"
    while true; do
        missing=()
        ip -4 -o addr show dev eth0 2>/dev/null | grep -q " ${pt_ig_ip}/" || missing+=("eth0 ${pt_ig_ip}")
        systemctl is-active -q docker || missing+=("docker")
        curl -fsS -o /dev/null "$NB_READY_URL" 2>/dev/null || missing+=("NetBird server")
        systemctl is-active -q nginx || missing+=("nginx")
        [[ "$(curl -sS -o /dev/null -w '%{http_code}' "https://${NB_DOMAIN}:${NB_TCP_PORT}/" 2>/dev/null || true)" == "200" ]] \
            || missing+=("dashboard")
        status="$(netbird status 2>/dev/null || true)"
        { grep -q '^Management: Connected' <<<"$status" && grep -q '^Signal: Connected' <<<"$status"; } \
            || missing+=("routing peer")
        nft list table inet msl_guard >/dev/null 2>&1 || missing+=("access guard (nftables)")
        fail2ban-client status "$F2B_JAIL" >/dev/null 2>&1 || missing+=("fail2ban")
        if [[ ${#missing[@]} -eq 0 ]]; then
            log "After the reboot: eth0, Docker, the NetBird server, Nginx, the routing peer and the access guard are up (${waited} s)"
            return 0
        fi
        if (( waited >= READY_WAIT_SECONDS )); then
            (cd "$NB_DIR" && docker compose ps) 2>&1 | sed 's/^/  /' || true
            fail "Not up ${READY_WAIT_SECONDS} s after the reboot: ${missing[*]}"
        fi
        sleep 5
        waited=$((waited + 5))
    done
}

################################################################################
# Function: step_checks
# Description: msl-netbird-check (the private management plane, the access
#              guard). The masquerade of the networks is not checked here:
#              for a new server nb_api_init.py reads them back through the
#              API; restored data keeps the settings of the earlier CT. The
#              nftables rules of NetBird are internal (REVIEW_NOTES F-73)
################################################################################
step_checks() {
    CURRENT_STEP="checks"
    "$NB_CHECK_BIN" || fail "msl-netbird-check found a problem (see above)"
}

case "${1:-}" in
    prepare) step_prepare ;;
    duckdns) step_duckdns ;;
    dns-check) step_dns_check ;;
    certbot-dryrun) step_certbot_dryrun ;;
    docker) step_docker ;;
    netbird-server) step_netbird_server ;;
    api-init) step_api_init ;;
    restore-data) step_restore_data ;;
    cert) step_cert ;;
    nginx) step_nginx ;;
    routing-peer) step_routing_peer ;;
    admin-user) step_admin_user ;;
    guard) step_guard ;;
    finish) step_finish ;;
    wait-ready) step_wait_ready ;;
    checks) step_checks ;;
    print-ipv6) global_ipv6 ;;
    cloudflare-dns) step_cloudflare_dns ;;
    *) echo "Usage: $0 <prepare|duckdns|dns-check|certbot-dryrun|docker|netbird-server|api-init|restore-data|cert|nginx|routing-peer|admin-user|guard|finish|wait-ready|checks|print-ipv6|cloudflare-dns>"; exit 2 ;;
esac
