#!/bin/bash
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2026 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: msl-netbird-update.sh
# Purpose: The steps of "mslnb update" that run in the NetBird CT (installed
#          as /usr/local/sbin/msl-netbird-update by ct_install.sh). Internal:
#          mslnb on the Proxmox host calls it with pct exec and takes the
#          snapshot, reboots the CT and rolls back (REVIEW_NOTES F-55).
#
# Main functions/commands used:
#   - cmd_plan:     what an update would change, without changing it: the
#                   packages (apt-get update, then a simulated full-upgrade),
#                   the NetBird images (digest of the registry vs the local
#                   one, HEAD requests: no pull) and certbot (venv, pip list
#                   --outdated). Last line: PENDING=<count>
#   - cmd_apply:    apt-get full-upgrade / autoremove / clean, pip install -U
#                   of certbot and its plugin, docker compose pull / up -d
#   - cmd_verify:   NetBird works: Docker, the NetBird server answers, the
#                   dashboard and the server listen on 127.0.0.1:8080 / 8081,
#                   Nginx with the dashboard (200), the routing peer
#                   Connected (waits up to the given seconds)
#   - cmd_versions: the versions (images, NetBird client, Docker, Nginx, OS,
#                   certbot)
#   - cmd_prune:    docker image prune -f (the images replaced by the update)
#
# Dependencies:
#   - /etc/msl-netbird/check.env (NB_DOMAIN, NB_TCP_PORT; ct_install.sh)
#   - apt-get, docker compose in /opt/netbird, curl, jq, netbird, nginx
#
# Usage:
#   msl-netbird-update <plan|apply|verify [seconds]|versions|prune>
#
# Notes:
#   - English messages on stdout only (mslnb shows them). Exit 1 on failure.
#   - The judgement of mslnb update (rollback or not) is cmd_verify only:
#     msl-netbird-check (the protections) is shown by mslnb and does not
#     cause a rollback (user decision 2026-12-13: a setting changed on
#     purpose by the admin must not block the updates).
#   - MSL_NB_UPDATE_FORCE_FAIL=1 makes cmd_verify fail (test of the
#     rollback; not documented).
################################################################################

set -uo pipefail

readonly CHECK_ENV=/etc/msl-netbird/check.env
readonly NB_DIR=/opt/netbird
readonly CERTBOT_VENV=/opt/msl-certbot
readonly CERTBOT_PACKAGES=(certbot certbot-dns-duckdns certbot-dns-cloudflare)
readonly APT_LOG=/var/log/msl-apt.log
readonly NB_READY_URL=http://127.0.0.1:8081/oauth2/.well-known/openid-configuration
readonly REGISTRY=https://registry-1.docker.io
readonly REGISTRY_AUTH=https://auth.docker.io/token
readonly MANIFEST_ACCEPT="application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json"
export DEBIAN_FRONTEND=noninteractive

log() { echo "$*"; }
fail() { echo "ERROR: $*"; exit 1; }

################################################################################
# Function: load_env
# Description: Read CHECK_ENV (NB_DOMAIN, NB_TCP_PORT)
################################################################################
load_env() {
    [[ -r "$CHECK_ENV" ]] || fail "${CHECK_ENV} not found"
    # shellcheck source=/dev/null
    source "$CHECK_ENV"
    [[ -n "${NB_DOMAIN:-}" && -n "${NB_TCP_PORT:-}" ]] || fail "NB_DOMAIN / NB_TCP_PORT not set in ${CHECK_ENV}"
}

################################################################################
# Function: nb_compose
# Description: docker compose in NB_DIR
################################################################################
nb_compose() {
    (cd "$NB_DIR" && docker compose "$@")
}

################################################################################
# Function: nb_images
# Description: The images of the compose file (one per line)
################################################################################
nb_images() {
    nb_compose config --images 2>/dev/null | sort -u
}

################################################################################
# Function: apt_get
# Description: apt-get with the configuration files kept, output to APT_LOG
################################################################################
apt_get() {
    if ! apt-get -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "$@" >>"$APT_LOG" 2>&1; then
        tail -n 30 "$APT_LOG"
        fail "apt-get $* failed (see ${APT_LOG} in the CT)"
    fi
}

################################################################################
# Function: certbot_packages
# Description: The certbot packages installed in the venv (none without the
#              venv: a certificate of the user)
################################################################################
certbot_packages() {
    local p
    [[ -x "${CERTBOT_VENV}/bin/pip" ]] || return 0
    for p in "${CERTBOT_PACKAGES[@]}"; do
        "${CERTBOT_VENV}/bin/pip" show -q "$p" >/dev/null 2>&1 && echo "$p"
    done
}

################################################################################
# Function: remote_digest
# Description: The digest of a tag at Docker Hub (HEAD of the manifest with an
#              anonymous token: not counted in the pull rate limit). Prints
#              nothing on error.
################################################################################
remote_digest() {
    local image="$1" repo tag token
    repo="${image%:*}"
    tag="${image##*:}"
    [[ "$repo" == */* ]] || repo="library/${repo}"
    token="$(curl -fsS --max-time 15 "${REGISTRY_AUTH}?service=registry.docker.io&scope=repository:${repo}:pull" 2>/dev/null \
        | jq -r '.token // empty' 2>/dev/null)" || return 0
    [[ -n "$token" ]] || return 0
    curl -fsSI --max-time 15 -H "Authorization: Bearer ${token}" -H "Accept: ${MANIFEST_ACCEPT}" \
        "${REGISTRY}/v2/${repo}/manifests/${tag}" 2>/dev/null \
        | tr -d '\r' | awk 'tolower($1) == "docker-content-digest:" {print $2}'
}

################################################################################
# Function: local_digest
# Description: The digest the local image was pulled with (RepoDigests)
################################################################################
local_digest() {
    docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' "$1" 2>/dev/null \
        | sed -n 's/.*@//p' | head -n 1
}

################################################################################
# Function: cmd_plan
# Description: List what an update would change; nothing is changed except
#              the package lists (apt-get update). The simulated full-upgrade
#              is used instead of apt list --upgradable: it leaves out the
#              packages that the upgrade would hold back (phased updates of
#              Ubuntu), which would otherwise make an update without changes.
#              Last line: PENDING=<count>; exit 1 when something could not be
#              checked.
################################################################################
cmd_plan() {
    load_env
    local pending=0 lines img remote local_d pkgs outdated
    log "Packages (OS, Docker, NetBird client):"
    apt_get update
    lines="$(apt-get -s -o Debug::NoLocking=1 full-upgrade 2>/dev/null \
        | awk '$1 == "Inst" {
            # "Inst <pkg> [<old>] (<new> <suite> [<arch>])", or without [<old>] for a new package
            if ($3 ~ /^\[/) { old = $3; new = $4 } else { old = "(new)"; new = $3 }
            gsub(/[\[\]]/, "", old); sub(/^\(/, "", new)
            print $2 " " old " -> " new
        }')"
    if [[ -n "$lines" ]]; then
        sed 's/^/  /' <<<"$lines"
        pending=$((pending + $(wc -l <<<"$lines")))
    else
        log "  none"
    fi
    log "NetBird images:"
    while read -r img; do
        [[ -n "$img" ]] || continue
        remote="$(remote_digest "$img")"
        local_d="$(local_digest "$img")"
        if [[ -z "$remote" ]]; then
            fail "Could not read the digest of ${img} at Docker Hub"
        elif [[ "$remote" == "$local_d" ]]; then
            log "  ${img}: up to date"
        else
            log "  ${img}: newer image available"
            pending=$((pending + 1))
        fi
    done <<<"$(nb_images)"
    pkgs="$(certbot_packages)"
    if [[ -n "$pkgs" ]]; then
        log "certbot (${CERTBOT_VENV}):"
        # pip prints the names normalized (certbot_dns_duckdns): compared as certbot-dns-duckdns
        outdated="$("${CERTBOT_VENV}/bin/pip" list --outdated --format=json 2>/dev/null)" \
            || fail "pip list --outdated failed"
        lines="$(jq -r --arg p "$(tr '\n' ' ' <<<"$pkgs")" \
            '.[] | (.name | ascii_downcase | gsub("[_.]"; "-")) as $n
                 | select($p | split(" ") | index($n)) | "\($n) \(.version) -> \(.latest_version)"' \
            <<<"$outdated")"
        if [[ -n "$lines" ]]; then
            sed 's/^/  /' <<<"$lines"
            pending=$((pending + $(wc -l <<<"$lines")))
        else
            log "  up to date"
        fi
    fi
    echo "PENDING=${pending}"
}

################################################################################
# Function: cmd_apply
# Description: Update: the packages (full-upgrade, autoremove, clean),
#              certbot in the venv, then the NetBird images (pull, up -d)
################################################################################
cmd_apply() {
    load_env
    local pkgs
    log "Updating the packages (log: ${APT_LOG} in the CT)..."
    apt_get update
    apt_get full-upgrade -y
    apt_get autoremove --purge -y
    apt-get clean
    pkgs="$(certbot_packages)"
    if [[ -n "$pkgs" ]]; then
        log "Updating certbot in ${CERTBOT_VENV}..."
        # shellcheck disable=SC2086  # one package per word
        "${CERTBOT_VENV}/bin/pip" install -q --upgrade pip $pkgs || fail "pip install --upgrade failed"
    fi
    log "Updating the NetBird images..."
    nb_compose pull -q || fail "docker compose pull failed"
    nb_compose up -d || fail "docker compose up -d failed"
    log "Updated"
}

################################################################################
# Function: cmd_verify
# Description: NetBird works (waits up to the given seconds, default 180):
#              Docker, the NetBird server answers, the listeners of the
#              dashboard and the server (127.0.0.1:8080 / 8081), Nginx and the
#              dashboard
#              (200 through Nginx), the routing peer Connected. Prints what is
#              missing and exits 1 when the time is over.
################################################################################
cmd_verify() {
    load_env
    local max="${1:-180}" waited=0 missing listeners status
    [[ "$max" =~ ^[0-9]+$ ]] || fail "verify: seconds must be a number"
    while true; do
        missing=()
        systemctl is-active -q docker || missing+=("Docker")
        curl -fsS -o /dev/null --max-time 5 "$NB_READY_URL" 2>/dev/null || missing+=("NetBird server")
        # Not the log lines of NetBird: their wording may change (REVIEW_NOTES F-73)
        listeners="$(ss -Hlnt '( sport = :8080 or sport = :8081 )' | awk '{print $4}')"
        grep -qx '127.0.0.1:8080' <<<"$listeners" || missing+=("listener 127.0.0.1:8080 (dashboard)")
        grep -qx '127.0.0.1:8081' <<<"$listeners" || missing+=("listener 127.0.0.1:8081 (server)")
        systemctl is-active -q nginx || missing+=("Nginx")
        [[ "$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 \
            --resolve "${NB_DOMAIN}:${NB_TCP_PORT}:127.0.0.1" "https://${NB_DOMAIN}:${NB_TCP_PORT}/" 2>/dev/null || true)" == "200" ]] \
            || missing+=("dashboard")
        status="$(netbird status 2>/dev/null || true)"
        { grep -q '^Management: Connected' <<<"$status" && grep -q '^Signal: Connected' <<<"$status"; } \
            || missing+=("routing peer")
        [[ "${MSL_NB_UPDATE_FORCE_FAIL:-}" == "1" ]] && missing+=("forced failure (MSL_NB_UPDATE_FORCE_FAIL=1)")
        if [[ ${#missing[@]} -eq 0 ]]; then
            log "NetBird works: Docker, the NetBird server, its listeners, Nginx, the dashboard and the routing peer"
            return 0
        fi
        if (( waited >= max )); then
            log "Not working after ${waited} s:"
            printf '  %s\n' "${missing[@]}"
            nb_compose ps 2>&1 | sed 's/^/  /' || true
            exit 1
        fi
        sleep 5
        waited=$((waited + 5))
    done
}

################################################################################
# Function: cmd_versions
# Description: The versions, one per line ("name: version")
################################################################################
cmd_versions() {
    local img p
    while read -r img; do
        [[ -n "$img" ]] || continue
        printf '%s: %s (%s)\n' "${img%%:*}" \
            "$(docker image inspect --format '{{.Created}}' "$img" 2>/dev/null | cut -c1-19 | tr T ' ' || echo '?')" \
            "$(local_digest "$img" | cut -c1-19)"
    done <<<"$(nb_images)"
    echo "NetBird client: $(netbird version 2>/dev/null | head -n 1 || echo '?')"
    echo "Docker: $(docker version --format '{{.Server.Version}}' 2>/dev/null || echo '?')"
    echo "Nginx: $(nginx -v 2>&1 | sed 's/^.*nginx\///')"
    echo "OS: $(. /etc/os-release && echo "$PRETTY_NAME")"
    for p in $(certbot_packages); do
        echo "${p}: $("${CERTBOT_VENV}/bin/pip" show "$p" 2>/dev/null | sed -n 's/^Version: //p')"
    done
}

################################################################################
# Function: cmd_prune
# Description: Remove the images no longer used (dangling: the previous
#              latest after the pull; REVIEW_NOTES F-55)
################################################################################
cmd_prune() {
    docker image prune -f | tail -n 1
}

case "${1:-}" in
    plan) cmd_plan ;;
    apply) cmd_apply ;;
    verify) cmd_verify "${2:-180}" ;;
    versions) cmd_versions ;;
    prune) cmd_prune ;;
    *) echo "Usage: msl-netbird-update <plan|apply|verify [seconds]|versions|prune>"; exit 2 ;;
esac
