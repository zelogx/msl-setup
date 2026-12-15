#!/bin/bash
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: 0103_clusterSetup.sh
# Purpose: Cluster bootstrap wrapper for mslcm (enable-cluster + add-node loop)
#
# Main functions/commands used:
#   - pvesh get /cluster/status: Detect cluster membership and enumerate nodes
#   - mslcm enable-cluster: Enable HA cluster backend on initial node
#   - mslcm add-node: Register additional cluster members
#   - install_gw_hook_local: Install user hook template (msl-gw-hook.local.sh)
#
# Dependencies:
#   - bash 4.0+
#   - pvesh, jq
#   - ./mslcm
#
# Usage:
#   ./0103_clusterSetup.sh [--restore]
#
# Notes:
#   - This script is intended to run on the initial cluster node.
#   - If this node is not in a cluster, script exits successfully.
#   - --restore keeps the user hook /etc/pve/mslsetup/msl-gw-hook.local.sh
#     and removes everything else in /etc/pve/mslsetup.
################################################################################

set -euo pipefail

RESTORE_MODE=false
MSL_LANG="en"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MSLCM_PATH="${SCRIPT_DIR}/mslcm"
STATE_DIR="/etc/pve/mslsetup"
CLUSTER_ENV_PATH="${STATE_DIR}/cluster.env"
SHARED_ENV_PATH="${STATE_DIR}/.env"
LOCAL_ENV_PATH="${SCRIPT_DIR}/.env"
MSLCM_INSTALL_PATH="/usr/local/bin/mslcm"
GW_HOOK_LOCAL_PATH="${STATE_DIR}/msl-gw-hook.local.sh"
GW_HOOK_EXAMPLE_PATH="${STATE_DIR}/msl-gw-hook.local.sh.example"
GW_HOOK_TEMPLATE_PATH="${SCRIPT_DIR}/lib/msl-gw-hook.local.sh.example"

################################################################################
# Function: log_info
# Description: Print informational message to stdout.
#
# Main commands/functions used:
#   - printf: Print formatted log line
################################################################################
log_info() {
    printf '[INFO] %s\n' "$*"
}

################################################################################
# Function: log_error
# Description: Print error message to stderr.
#
# Main commands/functions used:
#   - printf: Print formatted log line
################################################################################
log_error() {
    printf '[ERROR] %s\n' "$*" >&2
}

################################################################################
# Function: print_usage
# Description: Print command usage.
#
# Main commands/functions used:
#   - cat: Print usage text
################################################################################
print_usage() {
    if [[ "${MSL_LANG}" == "jp" ]]; then
        cat <<'USAGE'
Usage: ./0103_clusterSetup.sh [en|jp] [--restore]
  en|jp     : コンソール言語 (既定: en)
  --restore : クラスタ復元フローを実行
              (cluster.env の BACKUP を全て del-node 後、MASTER で disable-cluster)
USAGE
    else
        cat <<'USAGE'
Usage: ./0103_clusterSetup.sh [en|jp] [--restore]
  en|jp     : Console language (default: en)
  --restore : Run cluster teardown flow (del-node for all BACKUP entries,
              then disable-cluster on MASTER node)
USAGE
    fi
}

################################################################################
# Function: msg
# Description: Return localized message by key.
#
# Main commands/functions used:
#   - case: Select message per language and key
################################################################################
msg() {
    local key="$1"
    case "${MSL_LANG}:${key}" in
        jp:UNKNOWN_ARG) printf '%s' '不明な引数: %s' ;;
        en:UNKNOWN_ARG) printf '%s' 'Unknown argument: %s' ;;
        jp:CMD_NOT_FOUND) printf '%s' 'コマンドが見つかりません: %s（先に 00_configNetwork.sh を実行してください）' ;;
        en:CMD_NOT_FOUND) printf '%s' 'Command not found: %s (run 00_configNetwork.sh first)' ;;
        jp:MSLCM_NOT_FOUND) printf '%s' 'mslcm が見つかりません: %s' ;;
        en:MSLCM_NOT_FOUND) printf '%s' 'mslcm not found: %s' ;;
        jp:NOT_CLUSTER_EXIT) printf '%s' 'このノードはクラスタに参加していません。' ;;
        en:NOT_CLUSTER_EXIT) printf '%s' 'This node is not part of a cluster.' ;;
        jp:CLUSTER_NOT_ENABLED_SKIP) printf '%s' 'MSL Setup のクラスタ構成は有効化されていないため、del-node / disable-cluster をスキップします。' ;;
        en:CLUSTER_NOT_ENABLED_SKIP) printf '%s' 'MSL Setup cluster mode is not enabled. Skipping del-node / disable-cluster.' ;;
        jp:CLUSTER_STATUS_FAILED) printf '%s' 'クラスタの状態を取得できませんでした (pvesh get /cluster/status)' ;;
        en:CLUSTER_STATUS_FAILED) printf '%s' 'Failed to get the cluster status (pvesh get /cluster/status)' ;;
        jp:RESTORE_MODE_DETECTED) printf '%s' 'restore モードです。%s から BACKUP エントリを読み込みます...' ;;
        en:RESTORE_MODE_DETECTED) printf '%s' 'Restore mode detected. Reading BACKUP entries from %s...' ;;
        jp:RESTORE_SKIPPED_SHARED_ENV_MISSING) printf '%s' 'restore をスキップします: 共有 .env が見つかりません (%s)' ;;
        en:RESTORE_SKIPPED_SHARED_ENV_MISSING) printf '%s' 'Skipping restore: shared .env not found (%s)' ;;
        jp:NO_BACKUP_ENTRIES) printf '%s' 'cluster.env に BACKUP エントリがありません。' ;;
        en:NO_BACKUP_ENTRIES) printf '%s' 'No BACKUP entries found in cluster.env.' ;;
        jp:RUNNING_CMD) printf '%s' 'ノードをMSL Setupクラスタ制御下に移行中: %s' ;;
        en:RUNNING_CMD) printf '%s' 'Attaching node to MSL Setup cluster control: %s' ;;
        jp:RUNNING_CMD2) printf '%s' 'ノードをMSL Setup制御下から切り離し中: %s' ;;
        en:RUNNING_CMD2) printf '%s' 'Detaching node from MSL Setup control: %s' ;;
        jp:LINE_SEP) printf '%s' '================================' ;;
        en:LINE_SEP) printf '%s' '================================' ;;
        jp:RESTORE_COMPLETED) printf '%s' 'クラスタのリストアが完了しました' ;;
        en:RESTORE_COMPLETED) printf '%s' 'Cluster restore completed successfully' ;;
        jp:SCRIPT_RESTORE_DONE) printf '%s' 'リストア処理が正常終了しました' ;;
        en:SCRIPT_RESTORE_DONE) printf '%s' 'Restore completed successfully' ;;
        jp:MSLCM_INSTALLED) printf '%s' 'mslcm を配置しました: %s -> %s' ;;
        en:MSLCM_INSTALLED) printf '%s' 'Installed mslcm: %s -> %s' ;;
        jp:SHARED_ENV_INSTALLED) printf '%s' '.env を共有領域へ配置しました: %s -> %s' ;;
        en:SHARED_ENV_INSTALLED) printf '%s' 'Installed shared .env: %s -> %s' ;;
        jp:MSLCM_INSTALL_FAILED) printf '%s' 'mslcm の配置に失敗しました: %s -> %s' ;;
        en:MSLCM_INSTALL_FAILED) printf '%s' 'Failed to install mslcm: %s -> %s' ;;
        jp:SHARED_ENV_SOURCE_NOT_FOUND) printf '%s' '.env が見つかりません: %s' ;;
        en:SHARED_ENV_SOURCE_NOT_FOUND) printf '%s' '.env not found: %s' ;;
        jp:SHARED_ENV_INSTALL_FAILED) printf '%s' '共有 .env の配置に失敗しました: %s -> %s' ;;
        en:SHARED_ENV_INSTALL_FAILED) printf '%s' 'Failed to install shared .env: %s -> %s' ;;
        jp:MSLCM_REMOVED) printf '%s' '/usr/local/bin から mslcm を削除しました: %s' ;;
        en:MSLCM_REMOVED) printf '%s' 'Removed mslcm from /usr/local/bin: %s' ;;
        jp:MSLCM_REMOVE_FAILED) printf '%s' 'mslcm の削除に失敗しました: %s' ;;
        en:MSLCM_REMOVE_FAILED) printf '%s' 'Failed to remove mslcm: %s' ;;
        jp:STATE_DIR_REMOVED) printf '%s' '状態ディレクトリを削除しました: %s' ;;
        en:STATE_DIR_REMOVED) printf '%s' 'Removed state directory: %s' ;;
        jp:STATE_DIR_REMOVE_FAILED) printf '%s' '状態ディレクトリの削除に失敗しました: %s' ;;
        en:STATE_DIR_REMOVE_FAILED) printf '%s' 'Failed to remove state directory: %s' ;;
        jp:GW_HOOK_EXAMPLE_INSTALLED) printf '%s' 'ユーザーフックのひな形を配置しました: %s' ;;
        en:GW_HOOK_EXAMPLE_INSTALLED) printf '%s' 'Installed user hook template: %s' ;;
        jp:GW_HOOK_LOCAL_INSTALLED) printf '%s' 'ユーザーフックを配置しました (ひな形のまま): %s' ;;
        en:GW_HOOK_LOCAL_INSTALLED) printf '%s' 'Installed user hook (template as is): %s' ;;
        jp:GW_HOOK_LOCAL_EXISTS) printf '%s' '既存のユーザーフックは変更しません: %s' ;;
        en:GW_HOOK_LOCAL_EXISTS) printf '%s' 'Keeping existing user hook unchanged: %s' ;;
        jp:GW_HOOK_INSTALL_FAILED) printf '%s' 'ユーザーフックの配置に失敗しました: %s -> %s' ;;
        en:GW_HOOK_INSTALL_FAILED) printf '%s' 'Failed to install user hook: %s -> %s' ;;
        jp:GW_HOOK_TEMPLATE_NOT_FOUND) printf '%s' 'ユーザーフックのひな形が見つかりません: %s' ;;
        en:GW_HOOK_TEMPLATE_NOT_FOUND) printf '%s' 'User hook template not found: %s' ;;
        jp:GW_HOOK_LOCAL_KEPT) printf '%s' '利用者のフックは削除せずに残しました: %s（MSL Setup をアンインストールした状態では呼ばれません。不要なら手動で削除してください）' ;;
        en:GW_HOOK_LOCAL_KEPT) printf '%s' 'Kept the user hook: %s (it is not called while MSL Setup is uninstalled; delete it manually if not needed)' ;;
        jp:STATE_FILE_REMOVE_FAILED) printf '%s' '状態ファイルの削除に失敗しました: %s' ;;
        en:STATE_FILE_REMOVE_FAILED) printf '%s' 'Failed to remove state file: %s' ;;
        jp:DETECTING_CLUSTER) printf '%s' 'Proxmox クラスタ状態を検出中...' ;;
        en:DETECTING_CLUSTER) printf '%s' 'Detecting Proxmox cluster state...' ;;
        jp:CLUSTER_NOT_READY_SKIP) printf '%s' 'クラスタメンバーが未検出のため、クラスタセットアップをスキップして正常終了します。' ;;
        en:CLUSTER_NOT_READY_SKIP) printf '%s' 'No cluster members detected. Skipping cluster setup and exiting successfully.' ;;
        jp:CLUSTER_DETECTED_ENABLE) printf '%s' 'Proxmoxはクラスタ状態です。クラスタ設定に移行: ./mslcm enable-cluster' ;;
        en:CLUSTER_DETECTED_ENABLE) printf '%s' 'Cluster detected. Moving to cluster setup: ./mslcm enable-cluster' ;;
        jp:NO_ADDNODE_TARGETS) printf '%s' 'add-node 対象がありません (オンラインの、ノード ID 2 以降)。' ;;
        en:NO_ADDNODE_TARGETS) printf '%s' 'No add-node targets found (online, node ID 2 or later).' ;;
        jp:SETUP_COMPLETED) printf '%s' 'クラスタセットアップが完了しました' ;;
        en:SETUP_COMPLETED) printf '%s' 'Cluster setup completed successfully' ;;
        *) printf '%s' "$key" ;;
    esac
}

################################################################################
# Function: parse_args
# Description: Parse script arguments.
#
# Main commands/functions used:
#   - case: Argument branching
################################################################################
parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            en|jp)
                MSL_LANG="$1"
                shift
                ;;
            --restore)
                RESTORE_MODE=true
                shift
                ;;
            -h|--help)
                print_usage
                exit 0
                ;;
            *)
                log_error "$(printf "$(msg UNKNOWN_ARG)" "$1")"
                print_usage
                exit 1
                ;;
        esac
    done
}

################################################################################
# Function: require_prerequisites
# Description: Ensure required commands/files are present.
#
# Main commands/functions used:
#   - command -v: Check command availability
#   - test: Validate file presence
################################################################################
require_prerequisites() {
    local cmd
    for cmd in pvesh jq; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            log_error "$(printf "$(msg CMD_NOT_FOUND)" "$cmd")"
            exit 1
        fi
    done

    if [[ ! -f "${MSLCM_PATH}" ]]; then
        log_error "$(printf "$(msg MSLCM_NOT_FOUND)" "${MSLCM_PATH}")"
        exit 1
    fi
}

################################################################################
# Function: get_cluster_status
# Description: Print the cluster status as JSON. Fails (return 1) with a message
#              when the API call fails.
#
# Main commands/functions used:
#   - pvesh get /cluster/status: Cluster membership inspection
################################################################################
get_cluster_status() {
    if ! pvesh get /cluster/status --output-format json; then
        log_error "$(msg CLUSTER_STATUS_FAILED)"
        return 1
    fi
}

################################################################################
# Function: list_cluster_nodes
# Description: Print "nodeid<TAB>ip<TAB>local(1/0)" per online cluster node,
#              sorted by nodeid.
#              Uses the API, not "pvecm status": the columns of that output
#              shift when the cluster has a Qdevice (REVIEW_NOTES F-59).
#
# Main commands/functions used:
#   - pvesh get /cluster/status: Nodes with nodeid, ip, local and online
#   - jq: Parse the JSON
################################################################################
list_cluster_nodes() {
    local json
    json="$(get_cluster_status)" || return 1
    jq -r '[.[] | select(.type=="node" and .online==1 and .ip!=null)]
         | sort_by(.nodeid) | .[] | [.nodeid, .ip, .local] | @tsv' <<< "$json"
}

################################################################################
# Function: run_mslcm
# Description: Execute mslcm subcommand with passthrough arguments.
#
# Main commands/functions used:
#   - bash: Execute mslcm script
################################################################################
run_mslcm() {
    local subcmd="$1"
    shift || true
    # The router guidance (static route -> VIP) is shown once by 01_networkSetup.sh
    MSLCM_NO_ROUTER_HINT=1 bash "$MSLCM_PATH" "$subcmd" "$@"
}

################################################################################
# Function: install_mslcm_to_usr_local_bin
# Description: Overwrite-copy mslcm into /usr/local/bin at script start.
#
# Main commands/functions used:
#   - install: Copy executable with mode and ownership
################################################################################
install_mslcm_to_usr_local_bin() {
    if install -m 0755 "${MSLCM_PATH}" "${MSLCM_INSTALL_PATH}"; then
        log_info "$(printf "$(msg MSLCM_INSTALLED)" "${MSLCM_PATH}" "${MSLCM_INSTALL_PATH}")"
    else
        log_error "$(printf "$(msg MSLCM_INSTALL_FAILED)" "${MSLCM_PATH}" "${MSLCM_INSTALL_PATH}")"
        exit 1
    fi

    if [[ ! -f "${LOCAL_ENV_PATH}" ]]; then
        log_error "$(printf "$(msg SHARED_ENV_SOURCE_NOT_FOUND)" "${LOCAL_ENV_PATH}")"
        exit 1
    fi

    mkdir -p "${STATE_DIR}"
    if [[ -e "${SHARED_ENV_PATH}" ]]; then
        rm -f "${SHARED_ENV_PATH}" || {
            log_error "$(printf "$(msg SHARED_ENV_INSTALL_FAILED)" "${LOCAL_ENV_PATH}" "${SHARED_ENV_PATH}")"
            exit 1
        }
    fi

    if cp "${LOCAL_ENV_PATH}" "${SHARED_ENV_PATH}"; then
        log_info "$(printf "$(msg SHARED_ENV_INSTALLED)" "${LOCAL_ENV_PATH}" "${SHARED_ENV_PATH}")"
        return 0
    fi

    log_error "$(printf "$(msg SHARED_ENV_INSTALL_FAILED)" "${LOCAL_ENV_PATH}" "${SHARED_ENV_PATH}")"
    exit 1
}

################################################################################
# Function: install_gw_hook_local
# Description: Install the user hook template. The .example is always
#              overwritten; msl-gw-hook.local.sh is created only when missing
#              and is never overwritten.
#
# Main commands/functions used:
#   - cp: Copy template (pmxcfs does not support chmod; hook is run via bash)
################################################################################
install_gw_hook_local() {
    if [[ ! -f "${GW_HOOK_TEMPLATE_PATH}" ]]; then
        log_error "$(printf "$(msg GW_HOOK_TEMPLATE_NOT_FOUND)" "${GW_HOOK_TEMPLATE_PATH}")"
        exit 1
    fi

    mkdir -p "${STATE_DIR}"
    if cp -f "${GW_HOOK_TEMPLATE_PATH}" "${GW_HOOK_EXAMPLE_PATH}"; then
        log_info "$(printf "$(msg GW_HOOK_EXAMPLE_INSTALLED)" "${GW_HOOK_EXAMPLE_PATH}")"
    else
        log_error "$(printf "$(msg GW_HOOK_INSTALL_FAILED)" "${GW_HOOK_TEMPLATE_PATH}" "${GW_HOOK_EXAMPLE_PATH}")"
        exit 1
    fi

    if [[ -e "${GW_HOOK_LOCAL_PATH}" ]]; then
        log_info "$(printf "$(msg GW_HOOK_LOCAL_EXISTS)" "${GW_HOOK_LOCAL_PATH}")"
        return 0
    fi

    if cp "${GW_HOOK_TEMPLATE_PATH}" "${GW_HOOK_LOCAL_PATH}"; then
        log_info "$(printf "$(msg GW_HOOK_LOCAL_INSTALLED)" "${GW_HOOK_LOCAL_PATH}")"
    else
        log_error "$(printf "$(msg GW_HOOK_INSTALL_FAILED)" "${GW_HOOK_TEMPLATE_PATH}" "${GW_HOOK_LOCAL_PATH}")"
        exit 1
    fi
}

################################################################################
# Function: cleanup_restore_artifacts
# Description: Remove restore-only artifacts at the end of restore flow.
#              The user hook (msl-gw-hook.local.sh) is kept; everything else in
#              the state directory is removed, and the directory is removed
#              only when it becomes empty.
#
# Main commands/functions used:
#   - rm: Remove installed mslcm binary and state files
#   - rmdir: Remove the state directory when empty
################################################################################
cleanup_restore_artifacts() {
    local entry

    if [[ -e "${MSLCM_INSTALL_PATH}" ]]; then
        if rm -f "${MSLCM_INSTALL_PATH}"; then
            log_info "$(printf "$(msg MSLCM_REMOVED)" "${MSLCM_INSTALL_PATH}")"
        else
            log_error "$(printf "$(msg MSLCM_REMOVE_FAILED)" "${MSLCM_INSTALL_PATH}")"
            exit 1
        fi
    fi

    [[ -d "${STATE_DIR}" ]] || return 0

    shopt -s dotglob nullglob
    for entry in "${STATE_DIR}"/*; do
        [[ "$entry" == "${GW_HOOK_LOCAL_PATH}" ]] && continue
        if ! rm -rf "$entry"; then
            shopt -u dotglob nullglob
            log_error "$(printf "$(msg STATE_FILE_REMOVE_FAILED)" "$entry")"
            exit 1
        fi
    done
    shopt -u dotglob nullglob

    if [[ -e "${GW_HOOK_LOCAL_PATH}" ]]; then
        log_info "$(printf "$(msg GW_HOOK_LOCAL_KEPT)" "${GW_HOOK_LOCAL_PATH}")"
        return 0
    fi

    if rmdir "${STATE_DIR}"; then
        log_info "$(printf "$(msg STATE_DIR_REMOVED)" "${STATE_DIR}")"
    else
        log_error "$(printf "$(msg STATE_DIR_REMOVE_FAILED)" "${STATE_DIR}")"
        exit 1
    fi
}

################################################################################
# Function: collect_add_node_targets
# Description: Print the IPs of the online nodes whose nodeid is 2 or later,
#              excluding the local node.
#
# Main commands/functions used:
#   - list_cluster_nodes: Nodes as "nodeid<TAB>ip<TAB>local"
################################################################################
collect_add_node_targets() {
    local nodes
    nodes="$(list_cluster_nodes)" || return 1
    awk -F'\t' '$1 != "1" && $3 == "0" {print $2}' <<< "$nodes"
}

################################################################################
# Function: collect_backup_targets_from_cluster_env
# Description: Collect BACKUP node IPs from cluster.env.
#
# Main commands/functions used:
#   - awk: Parse BACKUP entries from cluster.env
################################################################################
collect_backup_targets_from_cluster_env() {
    if [[ ! -f "${CLUSTER_ENV_PATH}" ]]; then
        return 0
    fi

    awk -F'=' '/^BACKUP=/{print $2}' "${CLUSTER_ENV_PATH}" | awk '!seen[$0]++'
}

################################################################################
# Function: run_restore_flow
# Description: Restore flow: del-node for all BACKUP entries, then disable-cluster.
#
# Main commands/functions used:
#   - run_mslcm: Invoke del-node and disable-cluster
#   - mapfile: Build BACKUP IP list from cluster.env
################################################################################
run_restore_flow() {
    local backup_ips
    local ip

    if [[ ! -f "${SHARED_ENV_PATH}" ]]; then
        log_info "$(printf "$(msg RESTORE_SKIPPED_SHARED_ENV_MISSING)" "${SHARED_ENV_PATH}")"
        return 0
    fi

    # cluster.env exists only after mslcm enable-cluster succeeded (and is removed
    # last by disable-cluster). Without it, there is nothing to tear down in
    # keepalived/VXLAN peers; just remove the installed artifacts.
    if [[ ! -f "${CLUSTER_ENV_PATH}" ]]; then
        log_info "$(msg CLUSTER_NOT_ENABLED_SKIP)"
        cleanup_restore_artifacts
        return 0
    fi

    log_info "$(printf "$(msg RESTORE_MODE_DETECTED)" "${CLUSTER_ENV_PATH}")"
    mapfile -t backup_ips < <(collect_backup_targets_from_cluster_env)

    if [[ "${#backup_ips[@]}" -eq 0 ]]; then
        log_info "$(msg NO_BACKUP_ENTRIES)"
    else
        for ip in "${backup_ips[@]}"; do
            log_info "$(msg LINE_SEP)"
            log_info "$(printf "$(msg RUNNING_CMD2)" "./mslcm del-node ${ip}")"
            run_mslcm del-node "$ip"
        done
    fi

    log_info "$(msg LINE_SEP)"
    log_info "$(printf "$(msg RUNNING_CMD2)" "./mslcm disable-cluster")"
    run_mslcm disable-cluster

    log_info "$(msg LINE_SEP)"
    log_info "$(msg RESTORE_COMPLETED)"
    log_info "$(msg LINE_SEP)"
    log_info "$(msg SCRIPT_RESTORE_DONE)"

    cleanup_restore_artifacts
}

################################################################################
# Function: main
# Description: Orchestrate cluster setup: detect cluster, enable-cluster,
#              then add-node for the members with nodeid 2 and later.
#
# Main commands/functions used:
#   - get_cluster_status: Retrieve and validate cluster status
#   - run_mslcm: Invoke mslcm subcommands
#   - mapfile: Build target IP list for add-node loop
################################################################################
main() {
    local status_output
    local is_cluster=false
    local targets
    local target_ips
    local ip

    parse_args "$@"
    require_prerequisites

    # Skip mslcm/env installation during restore (will be cleaned up at end)
    if [[ "$RESTORE_MODE" != "true" ]]; then
        install_mslcm_to_usr_local_bin
        install_gw_hook_local
    fi

    log_info "$(msg DETECTING_CLUSTER)"
    status_output="$(get_cluster_status)"
    # The status has a "cluster" entry only when the node is in a cluster
    if jq -e 'any(.[]; .type=="cluster")' <<< "$status_output" >/dev/null; then
        is_cluster=true
    else
        log_info "$(msg NOT_CLUSTER_EXIT)"
    fi

    if [[ "$RESTORE_MODE" == "true" ]]; then
        run_restore_flow
        exit 0
    fi

    # Not in a cluster: skip cluster setup as a successful no-op.
    if [[ "$is_cluster" != "true" ]]; then
        log_info "$(msg CLUSTER_NOT_READY_SKIP)"
        exit 0
    fi

    log_info "$(msg CLUSTER_DETECTED_ENABLE)"
    run_mslcm enable-cluster

    targets="$(collect_add_node_targets)"

    if [[ -z "$targets" ]]; then
        log_info "$(msg NO_ADDNODE_TARGETS)"
        exit 0
    fi

    mapfile -t target_ips <<< "$targets"
    for ip in "${target_ips[@]}"; do
        log_info "$(msg LINE_SEP)"
        log_info "$(printf "$(msg RUNNING_CMD)" "./mslcm add-node ${ip}")"
        run_mslcm add-node "$ip"
    done

    log_info "$(msg LINE_SEP)"
    log_info "$(msg SETUP_COMPLETED)"
    log_info "$(msg LINE_SEP)"

}

main "$@"
