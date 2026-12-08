#!/bin/bash
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2026 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: msl-cloudflare-dns.sh
# Purpose: Keep the DNS records of the NetBird server (the domain and
#          admin.<domain>) at Cloudflare, for a custom domain with Let's
#          Encrypt through Cloudflare (auto):
#          - incoming IPv4: the A records = the public IPv4 (as Cloudflare
#            sees this CT); AAAA records are not touched
#          - DS-Lite: the AAAA records = the IPv6 of this CT; A records are
#            not touched
#          Run in the NetBird CT by msl-cloudflare-dns.timer every 5 minutes
#          and at boot (a changed public IPv4 or IPv6 prefix is followed), and
#          once by ct_install.sh.
#
# Main functions/commands used:
#   - curl -K -: The API token is given on stdin, never on the command line
#   - jq: The answers of the Cloudflare API (v4)
#   - curl -4 https://cloudflare.com/cdn-cgi/trace: The public IPv4
#   - ip -6: The stable global IPv6 address of eth0
#
# Dependencies:
#   - /etc/msl-netbird/cloudflare-dns.conf: NB_DOMAIN, IPV4_INBOUND (yes|no)
#   - /etc/msl-netbird/cloudflare.ini: dns_cloudflare_api_token = <token>
#     (the credentials of certbot-dns-cloudflare; root 0600). The token needs
#     Zone / DNS / Edit on the zone (template "Edit zone DNS").
#
# Usage:
#   msl-cloudflare-dns.sh
#
# Notes:
#   - For each name: no record of the type: one is created (DNS only, TTL
#     auto); one record: its address is replaced if it differs; more than
#     one: error (which one is ours is not known). A CNAME on the name is an
#     error (no other record can be next to it). Both names are checked
#     before anything is changed.
#   - Incoming IPv4: the public IPv4 is written to /run/msl-netbird/public-ipv4
#     (read by the dns-check step and 0212). If it cannot be found or is not a
#     public IPv4, nothing is changed (exit 1).
#   - Prints one line per name (unchanged / updated / created) or the error;
#     exit 1 on an error (the timer leaves it in the journal).
################################################################################

set -euo pipefail

readonly CONF=/etc/msl-netbird/cloudflare-dns.conf
readonly CREDENTIALS=/etc/msl-netbird/cloudflare.ini
readonly API=https://api.cloudflare.com/client/v4
readonly TRACE_URL=https://cloudflare.com/cdn-cgi/trace
readonly PUBLIC_IPV4_FILE=/run/msl-netbird/public-ipv4

################################################################################
# Function: global_ipv6
# Description: The stable global IPv6 address of eth0 (as ct_install.sh)
################################################################################
global_ipv6() {
    ip -6 -o addr show dev eth0 scope global 2>/dev/null \
        | grep -v -e temporary -e deprecated | awk '{print $4}' | cut -d/ -f1 \
        | grep -vi '^f[cd]' | head -n 1 || true
}

################################################################################
# Function: public_ipv4
# Description: The public IPv4 of this CT as Cloudflare sees it (the ip= line
#              of cdn-cgi/trace, over IPv4); exit 1 if it is missing or not a
#              public IPv4 address
################################################################################
public_ipv4() {
    local trace a
    trace="$(curl -4 -sS --max-time 30 "$TRACE_URL" 2>&1)" \
        || { echo "ERROR: ${TRACE_URL}: $(tr '\n' ' ' <<<"$trace")" >&2; exit 1; }
    a="$(sed -n 's/^ip=//p' <<<"$trace" | head -n 1)"
    if ! python3 -c 'import ipaddress, sys
a = ipaddress.ip_address(sys.argv[1])
sys.exit(0 if a.version == 4 and a.is_global else 1)' "$a" 2>/dev/null; then
        echo "ERROR: the public IPv4 from ${TRACE_URL} is not a public IPv4 address: ${a:-(none)}" >&2
        exit 1
    fi
    printf '%s' "$a"
}

################################################################################
# Function: save_public_ipv4
# Description: Write the public IPv4 ($1) to PUBLIC_IPV4_FILE (through a
#              temporary file, as msl-duckdns-update.sh)
################################################################################
save_public_ipv4() {
    local tmp
    mkdir -p "$(dirname "$PUBLIC_IPV4_FILE")"
    tmp="$(mktemp "${PUBLIC_IPV4_FILE}.XXXXXX")"
    printf '%s\n' "$1" > "$tmp"
    chmod 0644 "$tmp"
    mv -f "$tmp" "$PUBLIC_IPV4_FILE"
}

################################################################################
# Function: cf_api
# Description: Call the Cloudflare API: cf_api <method> <path> [json]. The
#              token is read from the credentials file and given to curl on
#              stdin. Prints the answer; exit 1 if it is not a success.
################################################################################
cf_api() {
    local method="$1" path="$2" data="${3:-}" token out
    local -a body=()
    [[ -z "$data" ]] || body=(--data "$data")
    token="$(sed -n 's/^dns_cloudflare_api_token[[:space:]]*=[[:space:]]*//p' "$CREDENTIALS" | head -n 1)"
    [[ -n "$token" ]] || { echo "ERROR: no token in ${CREDENTIALS}" >&2; exit 1; }
    out="$(printf 'header = "Authorization: Bearer %s"\n' "$token" \
        | curl -sS -K - -X "$method" -H 'Content-Type: application/json' \
            "${body[@]}" "${API}${path}")" || { echo "ERROR: ${method} ${path}: curl failed" >&2; exit 1; }
    if [[ "$(jq -r '.success' <<<"$out" 2>/dev/null)" != "true" ]]; then
        echo "ERROR: ${method} ${path}: $(jq -c '.errors' <<<"$out" 2>/dev/null || echo "$out")" >&2
        exit 1
    fi
    printf '%s' "$out"
}

################################################################################
# Function: zone_id
# Description: The id of the zone of a name: the name or its nearest parent
#              that is a zone of the account
################################################################################
zone_id() {
    local d="$1" id
    while [[ "$d" == *.* ]]; do
        id="$(cf_api GET "/zones?name=${d}" | jq -r '.result[0].id // empty')"
        if [[ -n "$id" ]]; then
            printf '%s' "$id"
            return 0
        fi
        d="${d#*.}"
    done
    echo "ERROR: no Cloudflare zone for $1 (check the domain and the zone of the token)" >&2
    exit 1
}

################################################################################
# Function: check_name
# Description: Exit 1 if a name ($3) in a zone ($1) has a CNAME record or more
#              than one record of the type ($2)
################################################################################
check_name() {
    local zone="$1" type="$2" name="$3" count
    count="$(cf_api GET "/zones/${zone}/dns_records?type=CNAME&name=${name}" | jq -r '.result | length')"
    if [[ "$count" != "0" ]]; then
        echo "ERROR: ${name} has a CNAME record at Cloudflare: remove it (no ${type} record can be next to a CNAME)"
        exit 1
    fi
    count="$(cf_api GET "/zones/${zone}/dns_records?type=${type}&name=${name}" | jq -r '.result | length')"
    if (( count > 1 )); then
        echo "ERROR: ${name} has ${count} ${type} records at Cloudflare: keep at most one"
        exit 1
    fi
}

################################################################################
# Function: set_record
# Description: The record of a type ($2: A or AAAA) of a name ($3) in a zone
#              ($1) = the address ($4): see Notes in the header
################################################################################
set_record() {
    local zone="$1" type="$2" name="$3" addr="$4" records count id content
    records="$(cf_api GET "/zones/${zone}/dns_records?type=${type}&name=${name}")"
    count="$(jq -r '.result | length' <<<"$records")"
    case "$count" in
        0)
            cf_api POST "/zones/${zone}/dns_records" \
                "$(jq -nc --arg t "$type" --arg n "$name" --arg c "$addr" '{type: $t, name: $n, content: $c, ttl: 1, proxied: false}')" >/dev/null
            echo "OK ${name} ${type} ${addr} (created)"
            ;;
        1)
            id="$(jq -r '.result[0].id' <<<"$records")"
            content="$(jq -r '.result[0].content' <<<"$records")"
            if [[ "$content" == "$addr" ]]; then
                echo "OK ${name} ${type} ${addr} (unchanged)"
            else
                cf_api PATCH "/zones/${zone}/dns_records/${id}" \
                    "$(jq -nc --arg c "$addr" '{content: $c, proxied: false}')" >/dev/null
                echo "OK ${name} ${type} ${addr} (updated from ${content})"
            fi
            ;;
        *)
            echo "ERROR: ${name} has ${count} ${type} records at Cloudflare: keep at most one"
            exit 1
            ;;
    esac
}

# shellcheck source=/dev/null
source "$CONF"
[[ -n "${NB_DOMAIN:-}" ]] || { echo "ERROR: NB_DOMAIN is not set in ${CONF}"; exit 1; }
case "${IPV4_INBOUND:-}" in
    yes)
        type=A
        addr="$(public_ipv4)"
        save_public_ipv4 "$addr"
        ;;
    no)
        type=AAAA
        addr="$(global_ipv6)"
        [[ -n "$addr" ]] || { echo "ERROR: no global IPv6 address on eth0"; exit 1; }
        ;;
    *) echo "ERROR: IPV4_INBOUND in ${CONF} is not yes or no: ${IPV4_INBOUND:-}"; exit 1 ;;
esac
zone="$(zone_id "$NB_DOMAIN")"
check_name "$zone" "$type" "$NB_DOMAIN"
check_name "$zone" "$type" "admin.${NB_DOMAIN}"
set_record "$zone" "$type" "$NB_DOMAIN" "$addr"
set_record "$zone" "$type" "admin.${NB_DOMAIN}" "$addr"
