#!/bin/bash
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2026 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: msl-duckdns-update.sh
# Purpose: Update the DuckDNS records of the NetBird server (run in the NetBird
#          CT by msl-duckdns-update.timer every 5 minutes and at boot, and once
#          by ct_install.sh). The public IPv4 detected by DuckDNS is written
#          to /run/msl-netbird/public-ipv4.
#
# Main functions/commands used:
#   - curl -K -: The token is given on stdin, never on the command line
#   - ip -6: The stable global IPv6 address of eth0
#
# Dependencies:
#   - /etc/msl-netbird/duckdns.conf: DUCKDNS_SUBDOMAIN, IPV4_INBOUND (yes|no)
#   - /etc/msl-netbird/duckdns.token: the DuckDNS token (root 0600)
#
# Usage:
#   msl-duckdns-update.sh [--clear]
#     --clear clear both records first (DS-Lite: remove a previous A record)
#   The A record is always detected by DuckDNS (a request without ip / ipv6,
#   over IPv4), for the first registration as for the timer, so that a
#   changed public IPv4 is followed.
#
# Notes:
#   - DuckDNS behavior (checked in step 0-5 of the NetBird work): a request
#     with ipv6= does not detect the A record; a request without ip and ipv6
#     detects it from the source address (IPv4: the update host has no AAAA).
#   - The requests are sent over IPv4 (curl -4): DuckDNS detects only the
#     IPv4 address of a request without ip=.
#   - /run/msl-netbird/public-ipv4 is replaced (temporary file, then mv) only
#     when the answer is OK with an IPv4 address on its second line; a KO or
#     a broken answer keeps the previous value.
#   - IPV4_INBOUND=no (DS-Lite): only the AAAA record is set (the detected
#     IPv4 would be the shared address of the AFTR, NetBird plan R-7).
#   - Prints one line per request: OK / KO and what DuckDNS answered. Exit
#     code 1 if a request failed.
################################################################################

set -euo pipefail

CONF=/etc/msl-netbird/duckdns.conf
TOKEN_FILE=/etc/msl-netbird/duckdns.token
URL=https://www.duckdns.org/update
PUBLIC_IPV4_FILE=/run/msl-netbird/public-ipv4

clear=false
while [[ $# -gt 0 ]]; do
    case "$1" in
        --clear) clear=true; shift ;;
        *) echo "Usage: $0 [--clear]" >&2; exit 2 ;;
    esac
done

# shellcheck disable=SC1090
source "$CONF"
token="$(cat "$TOKEN_FILE")"

################################################################################
# Function: global_ipv6
# Description: Print the stable global IPv6 address of eth0 (not temporary,
#              not deprecated, not ULA), or nothing
################################################################################
global_ipv6() {
    ip -6 -o addr show dev eth0 scope global 2>/dev/null \
        | grep -v -e temporary -e deprecated | awk '{print $4}' | cut -d/ -f1 \
        | grep -vi '^f[cd]' | head -n 1 || true
}

################################################################################
# Function: update
# Description: One DuckDNS request with the given query (after the token);
#              prints the answer on one line, returns 1 on KO. The raw answer
#              (verbose: OK / IPv4 / IPv6 / UPDATED or NOCHANGE) is kept in
#              LAST_ANSWER.
################################################################################
update() {
    local query="$1"
    LAST_ANSWER="$(printf 'url = "%s?domains=%s&token=%s%s&verbose=true"\n' "$URL" "$DUCKDNS_SUBDOMAIN" "$token" "$query" \
        | curl -4 -sS --max-time 30 -K - 2>&1 || true)"
    echo "duckdns ${query:-<detect A>}: $(tr '\n' ' ' <<<"$LAST_ANSWER")"
    [[ "$LAST_ANSWER" == OK* ]]
}

################################################################################
# Function: save_detected_ipv4
# Description: Write the IPv4 detected by DuckDNS (second line of LAST_ANSWER)
#              to PUBLIC_IPV4_FILE, only if the answer is OK and the line is
#              an IPv4 address; returns 1 otherwise (the file is kept)
################################################################################
save_detected_ipv4() {
    local first a tmp
    first="$(sed -n 1p <<<"$LAST_ANSWER")"
    a="$(sed -n 2p <<<"$LAST_ANSWER")"
    if [[ "$first" != "OK" || ! "$a" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]]; then
        echo "duckdns: no IPv4 address in the answer; ${PUBLIC_IPV4_FILE} not changed" >&2
        return 1
    fi
    mkdir -p "$(dirname "$PUBLIC_IPV4_FILE")"
    tmp="$(mktemp "${PUBLIC_IPV4_FILE}.XXXXXX")"
    printf '%s\n' "$a" > "$tmp"
    chmod 0644 "$tmp"
    mv -f "$tmp" "$PUBLIC_IPV4_FILE"
}

rc=0
v6="$(global_ipv6)"
if [[ "$clear" == true ]]; then
    update "&clear=true" || rc=1
fi
if [[ "${IPV4_INBOUND}" == "no" ]]; then
    if [[ -n "$v6" ]]; then
        update "&ipv6=${v6}" || rc=1
    else
        echo "duckdns: no global IPv6 address on eth0; nothing to update" >&2
        rc=1
    fi
else
    if update ""; then
        save_detected_ipv4 || rc=1
    else
        rc=1
    fi
    if [[ -n "$v6" ]]; then
        update "&ipv6=${v6}" || rc=1
    fi
fi
exit "$rc"
