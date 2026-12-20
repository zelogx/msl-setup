#!/bin/bash
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: lib/messages_jp.sh
# Purpose: Japanese message definitions for interactive user input
#
# Main functions/commands used:
#   - Message variable definitions for JP locale
#
# Dependencies:
#   - None (pure variable definitions)
#
# Usage:
#   source lib/messages_jp.sh
#
# Notes:
#   - All user-facing messages in Japanese
#   - Loaded when LANG does not start with 'en'
################################################################################

# Welcome messages
MSG_WELCOME="Zelogx™ Multi-Project Secure Lab セットアップへようこそ"
MSG_STARTING="セットアップを開始します..."
MSG_PHASE="フェーズ"

# Uninstall messages
MSG_UNINSTALL_TITLE="Zelogx™ MSL セットアップ - アンインストール"
MSG_UNINSTALL_PREREQ_TITLE="重要: アンインストール前の準備事項"
MSG_UNINSTALL_PREREQ_WARN="テナントのネットワーク（vnetpjXX）につながる VM/CT を、すべて停止してください。"
MSG_UNINSTALL_PREREQ_WARN2="動いたままだと、テナントのブリッジとゲートウェイのアドレスがホストに残ります。"
MSG_UNINSTALL_PREREQ_ITEM1="  - VM/CT は削除されません（Pool からは外れます）"
MSG_UNINSTALL_PREREQ_ITEM2="  - vnetpjXX は無くなるので、次に起動する前に NIC を別のブリッジ（例: vmbr0）に付け替えてください"
MSG_UNINSTALL_WARNING="警告: MSL Setup が作成した以下のものが削除されます:"
MSG_UNINSTALL_ITEM1="  - セルフケアポータルの Pool・グループ・ユーザー・権限（Corporate 版）"
MSG_UNINSTALL_ITEM2="  - VPN サーバー（Pritunl VM / NetBird の CT）"
MSG_UNINSTALL_ITEM3="  - クラスタの設定（VIP、keepalived）と、SDN の Zone・VNet・IPSet・ファイアウォールルール"
MSG_UNINSTALL_ITEM4="  - Datacenter / ホストのファイアウォールのオプションは、導入前の値に戻ります"
MSG_UNINSTALL_KEPT="残るもの:"
MSG_UNINSTALL_KEPT_HOOK="  - /etc/pve/mslsetup/msl-gw-hook.local.sh（利用者作成のフック）"
MSG_UNINSTALL_KEPT_NETBIRD="  - NetBird のデータと証明書の退避（nb_data_backup/ と nb_cert_backup/。消し方は最後に表示します）"
MSG_UNINSTALL_NB_KEPT="NetBird のデータと証明書を残しました（ユーザー・デバイスなどの秘密情報を含みます）:"
MSG_UNINSTALL_NB_DELETE="同じ設定で再インストールすると、以前のユーザーとデバイスが戻ります。
再インストールしない場合は、削除してください:
  退避だけ:                     rm -rf%s
  MSL Setup のディレクトリごと: rm -rf%s"
MSG_UNINSTALL_CONFIRM="アンインストールを実行してもよろしいですか？ [y/N]"
MSG_UNINSTALL_CANCELLED="アンインストールがキャンセルされました。"
MSG_UNINSTALL_STARTING="アンインストール処理を開始します..."
MSG_UNINSTALL_STEP1="ステップ1: RBAC設定を削除しています..."
MSG_UNINSTALL_STEP2="ステップ2: VPN サーバー（Pritunl VM / NetBird の CT）を破棄しています..."
MSG_UNINSTALL_STEP3="ステップ3: クラスタ設定を復元しています..."
MSG_UNINSTALL_STEP4="ステップ4: ネットワーク設定を復元しています..."
MSG_UNINSTALL_STEP5="ステップ5: ネットワーク図（SVG とノードのメモ）を削除しています..."
MSG_ASSUMING_NO_RBAC_OR_NO_CORPORATE_EDITION="RBAC設定の削除をスキップします（Corporate Editionではないか、関連スクリプトが見つかりません）。"
MSG_UNINSTALL_COMPLETE="アンインストールが正常に完了しました。"
MSG_UNINSTALL_FAILED="アンインストールに失敗しました。ログを確認してください。"
MSG_QUOTA_INSTALL_COMPLETE="Quota強制設定のインストールが完了しました。"
MSG_QUOTA_RESTORE_COMPLETE="Quota強制設定の復元が完了しました。"
MSG_QUOTA_UNINSTALL_SKIPPED="Quota設定スクリプトが見つからないため、Quota復元をスキップします。"
MSG_QUOTA_UNINSTALL_WARN="Quota復元でエラーが発生しました（致命的ではありません）。"

# Network discovery messages
MSG_DISCOVERING_NETWORK="既設ネットワークを探索しています..."
MSG_DETECTING_MAINLAN="MainLAN設定を検出しています..."
MSG_DETECTING_PVE_IP="Proxmox VE IPアドレスを検出しています..."
MSG_DETECTING_EXISTING="既設ネットワーク構成を検出しています..."
MSG_CHECKING_CONFLICTS="ネットワーク競合をチェックしています..."
MSG_NO_CONFLICTS="競合は検出されませんでした"
MSG_CONFLICTS_FOUND="警告: ネットワーク競合が検出されました"

# Interactive input prompts (a)-(i)
MSG_INPUT_MAINLAN_CIDR="MainLAN CIDR を入力してください"
MSG_INPUT_MAINLAN_GW="MainLAN ゲートウェイIPを入力してください"
MSG_DETECTED_MAINLAN="検出されたMainLAN設定"
MSG_CONFIRM_MAINLAN="この設定でよろしいですか？ [Y/n]"

MSG_DETECTED_PVE_IP="検出されたPVE IP"
MSG_CONFIRM_PVE_IP="この設定でよろしいですか？ [Y/n]"

MSG_NUM_PJ_NOTE="注意: 2の累乗 (2, 4, 8, 16) で指定してください"
MSG_DEFAULT_NUM_PJ="デフォルト"
MSG_INVALID_NUM_PJ="エラー: プロジェクト数は 2, 4, 8, 16 のいずれかである必要があります"

MSG_INPUT_VPNDMZ_CIDR="VPN DMZ ネットワーク (VPNDMZ_CIDR) を入力してください"
MSG_VPNDMZ_NOTE="注意: 最低 /30 のネットワークが必要です"
MSG_SUGGEST_VPNDMZ="提案"

MSG_VPN_POOL_NOTE="注意: OpenVPN/WireGuard用に分割され、さらにプロジェクト数で分割されます"
MSG_SUGGEST_VPN_POOL="提案"

MSG_PJALL_NOTE="注意: プロジェクト数に応じて各 /24 に分割されます"
MSG_SUGGEST_PJALL="提案"
MSG_PJALL_SPLIT="プロジェクトネットワーク分割結果"

MSG_SUGGEST_PT_IG="提案"

MSG_SUGGEST_PT_EG="提案"

MSG_INPUT_PORT_OVPN="(i-1) OpenVPN ポート範囲を入力してください"
MSG_INPUT_PORT_WG="(i-2) WireGuard ポート範囲を入力してください"
MSG_PORT_NOTE="注意: プロジェクト数分のポートが必要です"
MSG_SUGGEST_PORT_OVPN="提案 (OpenVPN)"
MSG_SUGGEST_PORT_WG="提案 (WireGuard)"
MSG_PORT_FORMAT="形式: 開始ポート-終了ポート (例: 11856-11863)"

MSG_SUGGEST_DNS="提案"

# Validation messages
MSG_INVALID_PRIVATE_IP="エラー: プライベートIPアドレス範囲ではありません"
MSG_INVALID_PORT_RANGE="エラー: 無効なポート範囲です"
MSG_INSUFFICIENT_PORTS="エラー: ポート数が不足しています"

# .env generation messages
MSG_GENERATING_ENV=".env ファイルを生成しています..."
MSG_ENV_GENERATED=".env ファイルが生成されました"
MSG_ENV_LOCATION="場所"

# SVG diagram generation messages
MSG_GENERATING_SVG="ネットワーク図 (SVG) を生成しています..."
MSG_SVG_GENERATED="ネットワーク図が生成されました"
MSG_SVG_LOCATION="場所"
MSG_VIEW_SVG="ネットワーク図を確認してください"

# Confirmation messages
MSG_REVIEW_SETTINGS="設定内容を確認してください"
MSG_USER_CANCELLED="ユーザーによりキャンセルされました"
MSG_CONTINUING="続行します..."

# Phase completion messages
MSG_PHASE_COMPLETE="フェーズ完了"
MSG_NEXT_PHASE="次のフェーズ"

# Router configuration messages
MSG_ROUTER_PORT_FORWARD="ポートフォワード設定"
MSG_ROUTER_STATIC_ROUTE="スタティックルート設定"
MSG_ROUTER_CONFIG_COMPLETE="ルーター設定が完了したら次のスクリプトを実行してください"

# Router prompt (Phase0 last)
MSG_ROUTER_TITLE="ルーター設定のお願い"
MSG_ROUTER_INTRO="以下の設定をルーターに適用してください(値は自動展開済み):"

# VM cleanup messages
MSG_PREV_VM_FOUND="前回の実行で作成されたVM (VMID: %s) が見つかりました。"
MSG_PREV_VM_AUTOREMOVE="自動的に削除します..."
MSG_VM_STOPPING="  VMを停止中..."
MSG_VM_DESTROYING="  VMを完全削除中..."
MSG_VM_REMOVED="  削除完了。"

# Router prompt line formats
MSG_ROUTER_STATIC_ROUTE_LINE=" - スタティックルート: 宛先 %s → ゲートウェイ %s"
MSG_ROUTER_PF_OV_LINE=" - ポートフォワード (OpenVPN): %s-%s/UDP → %s"
MSG_ROUTER_PF_WG_LINE=" - ポートフォワード (WireGuard): %s-%s/UDP → %s"
MSG_ROUTER_PF_NB_LINE=" - ポートフォワード (NetBird): %s/%s → %s"
MSG_ROUTER_NB_IPV6_LATER=" - IPv4 の着信が無い場合（DS-Lite）: NetBird の CT への IPv6 の着信許可は、02 の最後に案内します（CT のアドレスはそのときに決まります）"
MSG_ROUTER_IPV6_NB_LINE=" - IPv6 の着信許可 (NetBird): 宛先 %s、%s/%s"
MSG_ROUTER_IPV6_NB_REPLACE="02 を実行するたびに NetBird の CT を作り直し、IPv6 アドレスが変わります。前のアドレスへの許可は、この値に置き換えてください。"
MSG_ROUTER_CLEANUP_TITLE="ルーター設定の削除"
MSG_ROUTER_CLEANUP_INTRO="MSL Setup のネットワークを削除しました。ルーターに設定した以下の項目は不要になったので、削除してください:"
MSG_ROUTER_CLEANUP_ROUTE_LINE=" - スタティックルート: 宛先 %s"
MSG_ROUTER_CLEANUP_NB_IPV6_LINE=" - NetBird の CT への IPv6 の着信許可（DS-Lite で設定した場合）: %s/TCP と %s/UDP"

# SVG generator messages
MSG_SVG_NOTICE="今からこの環境を生成します。ご確認お願いします。"
MSG_SVG_URL_LABEL="ネットワーク図URL:"
MSG_SVG_GUI_LABEL="または Proxmox GUI:"

# Port range input

# SVG diagram note messages
MSG_SVG_NOTE_TITLE="Proxmox ノートへのネットワーク図追加"
MSG_SVG_NOTE_QUESTION="生成されたネットワーク図をProxmoxのノートに表示しますか？"
MSG_SVG_NOTE_DETAILS="追加内容:"
MSG_SVG_NOTE_COPY="  - SVGファイルを %s にコピー"
MSG_SVG_NOTE_APPEND="  - ノートに <img src=\"/pve2/images/%s\"> を追記"
MSG_SVG_NOTE_PRESERVE="  - 既存のノート内容は保持されます"
MSG_SVG_NOTE_LOCATION="表示場所: Datacenter > %s > Summary > Notes"
MSG_SVG_NOTE_CONFIRM="追加しますか?"

# Additional UI messages
MSG_PROPOSED_NUM_PJ="提案されたプロジェクト数"
MSG_ERROR_PREFIX_TOO_SMALL="エラー: /%dは%d個のサブネットに分割できません（結果が/%dになります）。より大きなネットワークが必要です。"

# Error messages
MSG_ERROR_OCCURRED="エラーが発生しました"
MSG_ABORTING="中断しています..."
MSG_CHECK_LOG="詳細はログファイルを確認してください"


# Success messages
MSG_SUCCESS="成功"
MSG_COMPLETED="完了しました"

# Backup/Restore messages
MSG_BACKING_UP="バックアップを作成しています"
MSG_BACKUP_CREATED="バックアップが作成されました"
MSG_RESTORING="バックアップから復元しています"
MSG_RESTORED="復元が完了しました"

# Progress messages
MSG_PLEASE_WAIT="お待ちください..."
MSG_PROCESSING="処理中..."
MSG_CALCULATING="計算中..."

# Input prompt messages

# SDN (0102_setupNetwork.sh) console messages
MSG_SDN_BACKUP_START="SDN・Firewall設定の初回バックアップを取得します..."
MSG_SDN_RESTORE_EXISTING="既存のバックアップが見つかりました。SDN・Firewall設定をバックアップ状態にリストアします..."
MSG_SDN_RESTORE_DONE="バックアップ状態へのリストアが完了しました"
MSG_SDN_RESTORE_ONLY_DONE="SDN設定をバックアップ状態にリストアしました。"
MSG_SDN_RESTORE_NO_BACKUP="SDN のバックアップがありません。MSL Setup のネットワーク設定は導入されていないため、削除するものはありません。"
MSG_ENV_VERSION_OLD_ENV=".env は、以前の版の 00_configNetwork.sh で作ったものです（ENV_VERSION が %s ではありません）。この版の ./00_configNetwork.sh で作り直してください。"
MSG_ENV_VERSION_OLD_INSTALL="MSL Setup は、このディレクトリから以前の版の MSL Setup で導入されています（SDN のバックアップ（sdn_backup/）の .env の形式が古い）。導入したときの版で ./99_uninstall.sh を実行してから、この版を導入し直してください。何も変更していません。"
MSG_VPN_RECORD_INVALID="VPN サーバーの記録（%s）が壊れています。MSL Setup の VM / CT を確認して、ファイルを削除してください。"
MSG_VPN_SERVER_OTHER_NODE="VPN サーバー（VMID %s）は、ノード %s にあり、このノード（%s）にはありません。何も変更していません。
  このノードに戻してから、もう一度実行してください。Proxmox の画面の VM・CT > Migrate か、ノード %s で:
    %s"
MSG_VPN_TYPE_UNSUPPORTED="VPN_TYPE=%s は、この版ではまだ使えません。何も変更していません。"
MSG_SDN_BACKUP_ENV_MISSING="SDN のバックアップ（sdn_backup/）に .env がありません。以前の版の MSL Setup で導入したか、バックアップが壊れています。導入したときの版で ./01_networkSetup.sh --restore（または ./99_uninstall.sh）を実行してから、この版を使ってください。"
MSG_SDN_HOST_FW_OPTIONS_RESTORE_FAILED="[WARN] ノード %s のホストの Firewall オプションを、インストール前の値（%s）に戻せませんでした。必要であれば Proxmox の GUI で設定してください。"
MSG_SDN_DC_FW_OPTIONS_RESTORE_FAILED="[WARN] データセンターの Firewall オプションを、インストール前の値（%s）に戻せませんでした。必要であれば Proxmox の GUI で設定してください。"

MSG_SDN_APPLY_START="SDN設定を適用します..."
MSG_SDN_IPSET_START="IPSet作成を開始します..."
MSG_SDN_FW_OPTIONS="Datacenter Firewall Optionsを設定します..."
MSG_SDN_FW_OPTIONS_ERROR="Firewall Optionsの設定に失敗しました"
MSG_SDN_FW_RESTORE="Firewall設定をバックアップ状態にリストアします..."

MSG_SDN_CREATING_ZONES="SDNゾーンを作成中..."
MSG_SDN_CREATING_VNETS="SDN VNetを作成中..."
MSG_SDN_CREATING_SUBNETS="SDNサブネットを作成中..."
MSG_SDN_CREATING_IPSET="IPSetを作成中: "
MSG_SDN_DELETING_IN_PROGRESS="バックアップ状態に復元中（追加されたリソースを削除中）..."

MSG_SDN_ROUTE_PERSIST="VPN Pool経路を永続化します..."
MSG_SDN_ROUTE_CONFLICT="VPN Poolネットワークが直接接続されています。カスタム経路追加をスキップします。"
MSG_SDN_ROUTE_SKIP_NO_IFACE="vpndmzvnインターフェースが存在しません。戻り経路設定をスキップします。"

MSG_SDN_DONE="SDN設定が完了しました。"
MSG_SDN_ENV_MISSING=".envファイルが見つかりません。先に ./00_configNetwork.sh を実行してください。"
MSG_SDN_RESERVED_NAMES_IN_USE="MSL Setup の予約名が既に使われています: %s。名前を変更するか削除してから、./01_networkSetup.sh を再実行してください。"
MSG_SDN_CLUSTER_MODE_ENABLED="MSL Setup のクラスタモードが有効です。このスクリプトではなく ./01_networkSetup.sh（または ./01_networkSetup.sh --restore）を実行してください。"

# Usage / argument validation (v2.0)
## (Usage messages are English-only; no JP equivalents by project specification v2.0)

# ============================================================================
# VM Deployment Messages (Phase 2)
# ============================================================================

# VM インベントリ
MSG_VM_INVENTORY_COLLECT="既存VMインベントリを収集中..."
MSG_VM_INVENTORY_NONE="既存VMは見つかりませんでした。"
MSG_VM_INVENTORY_FOUND="%s個の既存VMが見つかりました。"

# VMID 割当
MSG_VM_VMID_SEARCH="%sから利用可能なVMIDを検索中..."
MSG_VM_VMID_ALLOCATED="割り当てられたVMID: %s"

# SSH鍵管理
MSG_VM_SSH_KEY_CHECK="SSHキーを確認中..."
MSG_VM_SSH_KEY_FOUND="既存のSSHキーを使用: %s"
MSG_VM_SSH_KEY_GENERATE="SSHキーが見つかりません。新しいキーを生成中..."
MSG_VM_SSH_KEY_GENERATED="新しいSSHキーを生成しました: %s"

# Cloud-Initイメージ
MSG_VM_IMAGE_DOWNLOAD="AlmaLinux 9.7 cloud-initイメージをダウンロード中..."
MSG_VM_IMAGE_CACHED="キャッシュされたcloud-initイメージを使用します。"
MSG_VM_IMAGE_VERIFY="イメージハッシュを検証中..."
MSG_VM_IMAGE_HASH_OK="イメージハッシュ検証成功。"
MSG_VM_IMAGE_HASH_FAIL="イメージハッシュ検証失敗。再ダウンロードします..."
MSG_VM_IMAGE_STORAGE_MULTIPLE="複数のイメージ格納先が見つかりました。どれを使用しますか?"
MSG_VM_IMAGE_STORAGE_SELECT="選択 (1-%s): "
MSG_VM_IMAGE_STORAGE_INVALID="無効な選択です。もう一度入力してください。"

# VM作成
MSG_VM_CREATE_START="Pritunl VMを作成中 (VMID: %s)..."
MSG_VM_CREATE_SUCCESS="VM作成成功。"
MSG_VM_START="VMを起動中..."

# Cloud-Init
MSG_VM_CLOUDINIT_WAIT="cloud-init完了を待機中 (タイムアウト: %s秒)..."
MSG_VM_CLOUDINIT_DONE="cloud-init完了。"
MSG_VM_CLOUDINIT_TIMEOUT="cloud-initタイムアウト。VMコンソールを確認: qm terminal %s"

# SSHアクセス
MSG_VM_SSH_VERIFY="SSHアクセスを検証中..."
MSG_VM_SSH_OK="SSHアクセス検証成功。"
MSG_VM_SSH_FAIL="%s回のリトライ後、SSHアクセス失敗。"

# ファイルコピーと検証
MSG_VM_COPY_ENV=".envをVMにコピー中..."
MSG_VM_COPY_SCRIPT="検証スクリプトをVMにコピー中..."
MSG_VM_RUN_VALIDATION="VM上でリモート検証を実行中..."
MSG_VM_VALIDATION_OK="VM検証が正常に完了しました。"
MSG_VM_VALIDATION_FAIL="VM検証が失敗しました。詳細はログを確認してください。"
MSG_ICMP_ENABLE_START="検証用に一時的なICMP許可ルールを有効化します..."
MSG_ICMP_ENABLE_OK="ICMPルールを有効化しました (ID: %s)"
MSG_ICMP_ENABLE_SKIP="ICMPルールIDが不足/不正のためスキップ (%s)"
MSG_ICMP_ENABLE_FAIL="ICMPルールの有効化に失敗しました (ID: %s)"
MSG_ICMP_DISABLE_START="一時的なICMP許可ルールを無効化します..."
MSG_ICMP_DISABLE_OK="ICMPルールを無効化しました (ID: %s)"
MSG_ICMP_DISABLE_SKIP="ICMPルールIDが不足/不正のためスキップ (%s)"
MSG_ICMP_DISABLE_FAIL="ICMPルールの無効化に失敗しました (ID: %s)"

# 完了
MSG_VM_DEPLOY_COMPLETE="Pritunl VM展開が正常に完了しました！"
MSG_VM_ACCESS_INFO="VMアクセス情報:\n  VMID: %s\n  SSH: ssh root@%s"

# ============================================================================
# RBAC Self-Care Portal メッセージ (Phase 3.5)
# ============================================================================

# フェーズヘッダー
MSG_SELFCARE_PHASE_TITLE="フェーズ 3.5: RBAC セルフケアポータル セットアップ"
MSG_SELFCARE_PHASE_DESC="VPNユーザーがVM管理を行えるようProxmox RBACを設定します"

# バックアップ/リストア
MSG_SELFCARE_BACKUP_CHECK="既存のRBACバックアップを確認中..."
MSG_SELFCARE_BACKUP_FOUND="バックアップが見つかりました。処理を開始する前にバックアップ状態に復元します..."
MSG_SELFCARE_BACKUP_NOT_FOUND="バックアップが見つかりません。初期バックアップを作成します..."
MSG_SELFCARE_BACKUP_CREATED="初期RBAC状態を ./rbac_backup/ にバックアップしました"
MSG_SELFCARE_RESTORE_START="RBAC設定をバックアップ状態に復元中..."
MSG_SELFCARE_POOL_GUESTS_REMOVED="Pool %s から VM/CT を外しました（VM/CT は削除していません）: %s"
MSG_SELFCARE_POOL_GUEST_RESTORED="VM/CT %s を Pool %s に戻しました"
MSG_SELFCARE_POOL_GUEST_NO_POOL="VM/CT %s は Pool %s に戻しません（PJ 数を減らしたため、この Pool はありません）"
MSG_SELFCARE_POOL_GUEST_FAILED="警告: VM/CT %s を Pool %s に戻せませんでした。手動で戻してください: %s"
MSG_SELFCARE_RESTORE_COMPLETE="復元が正常に完了しました。"
MSG_SELFCARE_RESTORE_ONLY="リストアのみモード: 復元後に終了します。"
MSG_SELFCARE_RESTORE_NO_BACKUP="エラー: バックアップが見つかりません。復元できません。"
MSG_SELFCARE_RESTORE_NOTHING="RBAC のバックアップがありません（セルフケアポータル未設定）。復元する対象はありません。"

# ACL競合チェック
MSG_SELFCARE_ACL_CHECK="ACL競合を確認中..."
MSG_SELFCARE_ACL_CONFLICT="エラー: ACL競合が検出されました。以下のパスが既に存在します:"
MSG_SELFCARE_ACL_OK="ACL競合は検出されませんでした。"

# ストレージ選択
MSG_SELFCARE_STORAGE_TITLE="プロジェクトプール用ストレージ選択"
MSG_SELFCARE_STORAGE_PROMPT="利用可能なストレージ:"
MSG_SELFCARE_STORAGE_INPUT="ストレージ番号を入力 (カンマ区切り, 例: 1,2) またはEnterで全選択: "
MSG_SELFCARE_STORAGE_CONFIRM_TITLE="ストレージ選択を確認:"
MSG_SELFCARE_STORAGE_SELECTED="  ✓ 選択済み"
MSG_SELFCARE_STORAGE_NOT_SELECTED="    未選択"
MSG_SELFCARE_STORAGE_CONFIRM="この設定を全てのプロジェクトに適用しますか？ [Y/n]: "
MSG_SELFCARE_STORAGE_CANCELLED="ストレージ選択がキャンセルされました。"
MSG_SELFCARE_STORAGE_INVALID="エラー: 無効なストレージ番号です。もう一度入力してください。"

# Pool/Group/User作成
MSG_SELFCARE_CREATE_POOLS="%s個のプロジェクトプールを作成中..."
MSG_SELFCARE_CREATE_POOL="プール作成中: %s"
MSG_SELFCARE_CREATE_GROUPS="%s個のプロジェクトグループを作成中..."
MSG_SELFCARE_CREATE_GROUP="グループ作成中: %s"
MSG_SELFCARE_CREATE_USERS="%s個のプロジェクトユーザーを作成中..."
MSG_SELFCARE_CREATE_USER="ユーザー作成中: %s"

# Permission割り当て
MSG_SELFCARE_ASSIGN_PERMS="プールとSDNゾーンにパーミッションを割り当て中..."
MSG_SELFCARE_ASSIGN_POOL_PERM="プールパーミッション割り当て: /pool/%s → %s (PVEAdmin)"
MSG_SELFCARE_ASSIGN_SDN_PERM="SDNパーミッション割り当て: %s → %s (PVEAdmin)"
MSG_SELFCARE_ASSIGN_STORAGE="プールにストレージを割り当て中: %s"

# Firewallルール
MSG_SELFCARE_FW_CREATE="Proxmoxダッシュボードアクセス用ノードファイアウォールルールを追加中..."
MSG_SELFCARE_FW_RULE="ルール追加: vpn_guest_pool → vnetpj%s-gateway:8006"
MSG_SELFCARE_FW_COMPLETE="%s個のファイアウォールルールを追加しました。"

# パスワード表示
MSG_SELFCARE_PASS_TITLE="╔════════════════════════════════════════════════════════════════╗"
MSG_SELFCARE_PASS_HEADER="║  重要: この認証情報を今すぐ安全な場所に保存してください！   ║"
MSG_SELFCARE_PASS_FOOTER="╚════════════════════════════════════════════════════════════════╝"
MSG_SELFCARE_PASS_TABLE_HEADER="プロジェクト | ユーザー名      | パスワード"
MSG_SELFCARE_PASS_TABLE_SEPARATOR="------------|-----------------|----------------------------------"
MSG_SELFCARE_PASS_INSTRUCTION="上記の認証情報を安全な場所にコピーしてください。"
MSG_SELFCARE_PASS_WARN="これらのパスワードは二度と表示されません。"

# 完了
MSG_SELFCARE_COMPLETE="RBACセルフケアポータルのセットアップが正常に完了しました！"
MSG_SELFCARE_SUMMARY="サマリー: %s個のプール、%s個のグループ、%s個のユーザー、%s個のファイアウォールルールを作成しました。"

# エラーメッセージ
MSG_SELFCARE_ERR_POOL_EXISTS="エラー: プール '%s' は既に存在します。"
MSG_SELFCARE_ERR_GROUP_EXISTS="エラー: グループ '%s' は既に存在します。"
MSG_SELFCARE_ERR_USER_EXISTS="エラー: ユーザー '%s' は既に存在します。"
MSG_SELFCARE_ERR_NO_STORAGE="エラー: プール割り当て用のストレージが利用できません。"
MSG_SELFCARE_ERR_CMD_FAILED="エラー: コマンド実行失敗: %s"



# 02_vpnSetup.sh --destroy
MSG_VPN_DESTROY_NONE="02 が作った VPN サーバーの記録がありません。削除するものはありません。"
MSG_VPN_DESTROY_LABEL_PRITUNL="Pritunl の VM"
MSG_VPN_DESTROY_LABEL_NETBIRD="NetBird の CT"
MSG_VPN_DESTROY_CONFIRM="%s（VMID %s）をディスクごと削除します。VPN の利用者は接続できなくなります。よろしいですか？ [y/N]:"
MSG_VPN_DESTROY_CANCELLED="中止しました。何も変更していません。"
MSG_VPN_DESTROY_DONE="%s（VMID %s）を削除しました。もう一度作るときは ./02_vpnSetup.sh を実行してください。"

# ============================================================================
# NetBird（02 の入力、0211_createNetBirdCT.sh）
# ============================================================================
MSG_NB_INPUT_TITLE="NetBird の設定"
MSG_NB_DOMAIN_PROMPT="NetBird サーバーのドメイン名（例: myhome.duckdns.org、netbird.example.com）: "
MSG_NB_DOMAIN_INVALID="ドメイン名が正しくありません: %s"
MSG_NB_CUSTOM_DNS_INFO="独自ドメイン @DOMAIN@: DNS のサービスに次のレコードが要ります（DNS only。プロキシは不可）:
  - IPv4 の着信を受ける（下の質問で y）: @DOMAIN@ と admin.@DOMAIN@ の A = ルーターの公開 IPv4。AAAA は置かない
    - auto: MSL Setup が Cloudflare のトークンで A を作り、公開 IPv4 が変わったときも自動で直します。ご自分では変えないでください
    - manual: 先にご自分で登録してください。MSL Setup は作らず、更新もしません。公開 IPv4 が変わったときは、ご自分で直してください
  - DS-Lite（下の質問で n）: 2 つの名前の AAAA = 新しい CT の IPv6。A は置かない
    - auto: MSL Setup が Cloudflare のトークンで AAAA を作り、CT の IPv6 が変わったときも自動で直します。ご自分では変えないでください
    - manual: 02 が後でアドレスを表示し、登録されるまで待ちます。MSL Setup は更新しません。
      VPN サーバーをセットアップし直すと CT の IPv6 が変わるので、そのときは表示されたアドレスで登録し直してください"
MSG_NB_DOMAIN_APEX_WARN="注意: %s はドメイン全体のようです。NetBird 専用の名前（例: netbird.example.com）を使ってください。
  管理者の端末では、この名前の下のすべての名前を NetBird（NetBird の DNS ゾーン）で解決します。"
MSG_NB_CERT_MODE_INFO="ドメインの TLS の証明書:
  auto  : Let's Encrypt で自動で取得・更新（ドメインが Cloudflare にあること。API トークンが必要）
  manual: ご自分の証明書と鍵のファイル（更新はご自分で行う）"
MSG_NB_CERT_MODE_PROMPT="証明書 [auto/manual]: "
MSG_NB_CF_TOKEN_INFO="Cloudflare の API トークン: ダッシュボードの Settings > Account API tokens > Create token > テンプレート「Edit zone DNS」。
  対象は Specified Domains で使うドメインだけ、権限は DNS Write だけ、有効期限は No expiration。
  トークンは CT の中に保存し、DNS レコードと証明書の更新に使い続けます（PVE ホストには残りません）。
  作り方: https://github.com/zelogx/msl-setup/wiki/NetBird-%E7%89%88%E3%81%AE%E6%BA%96%E5%82%99%3A-Cloudflare-API-%E3%83%88%E3%83%BC%E3%82%AF%E3%83%B3%E3%81%AE%E4%BD%9C%E3%82%8A%E6%96%B9"
MSG_NB_CF_TOKEN_PROMPT="Cloudflare の API トークン（表示されません）: "
MSG_NB_CF_TOKEN_INVALID="Cloudflare の API トークンが正しくありません（英数字と - _ の 30 文字以上）。"
MSG_NB_CERT_FILE_PROMPT="このホスト上の証明書のファイル（PEM、中間証明書を含むもの。ドメインと admin.<ドメイン> の両方に有効なもの）: "
MSG_NB_KEY_FILE_PROMPT="このホスト上の秘密鍵のファイル（PEM）: "
MSG_NB_CERT_UNREADABLE="ファイルを読めません: %s"
MSG_NB_CERT_NOT_PEM="PEM の証明書ではありません: %s"
MSG_NB_KEY_NOT_PEM="PEM の秘密鍵ではありません（または暗号化されています）: %s"
MSG_NB_KEY_MISMATCH="鍵 %s が証明書 %s と対応していません。"
MSG_NB_CERT_NAME_MISSING="証明書が %s に有効ではありません: %s
  1 枚の証明書で、ドメインと admin.<ドメイン> の両方に有効である必要があります（SAN に両方の名前、またはドメインと *.<ドメイン>）。"
MSG_NB_CERT_EXPIRED="証明書 %s は期限が切れています（%s）。"
MSG_NB_CERT_EXPIRES_SOON="注意: 証明書の期限が近づいています（%s）。早めに差し替えてください（手順はセットアップの後の CT の notes）。"
MSG_NB_CERT_NO_CHAIN="注意: %s には証明書が 1 つしかありません。中間証明書を含むもの（証明書の後に中間証明書を続けたもの）を使ってください。
  そうしないと、NetBird のアプリが証明書を検証できません。"
MSG_NB_CERT_OK="証明書は OK です（期限 %s）。"
MSG_NB_DUCKDNS_TOKEN_PROMPT="DuckDNS のトークン（表示されません）: "
MSG_NB_DUCKDNS_TOKEN_INVALID="DuckDNS のトークンが正しくありません（duckdns.org に表示される 36 文字のトークンを入れてください）。"
MSG_NB_IPV4_INBOUND_INFO="お使いのインターネット回線は、IPv4 で外からの着信を受けられますか？
  No : DS-Lite（transix、v6 コネクト、クロスパス など）
  Yes: PPPoE、固定 IP、MAP-E（v6 プラス、OCN バーチャルコネクト など）"
MSG_NB_IPV4_INBOUND_PROMPT="IPv4 で着信を受けられますか？ [y/n]: "
MSG_NB_EMAIL_PROMPT="NetBird の管理者（owner）のメールアドレス（ログインに使います）: "
MSG_NB_EMAIL_INVALID="メールアドレスが正しくありません: %s"
MSG_NB_COUNTRIES_INVALID="MSL_NB_COUNTRIES は、2 文字の国コードをカンマで区切ったもの（例: JP,PH）か none にしてください: %s"
MSG_NB_INPUT_NO_TTY="%s が必要です。端末で実行するか、%s を設定してください。"
MSG_NB_PREV_PRITUNL_DESTROY="前回の VPN サーバーは Pritunl VM（VMID %s）です。先に削除します..."
MSG_NB_PREV_NETBIRD_DESTROY="前回の VPN サーバーは NetBird の CT（CTID %s）です。先に削除します..."
MSG_NB_CT_TITLE="NetBird の CT の作成"
MSG_NB_CT_PREV_FOUND="前回の NetBird の CT（CTID %s）を削除しています..."
MSG_NB_CT_REMOVED="前回の NetBird の CT を削除しました。"
# NetBird のデータの退避（REVIEW_NOTES F-56）
MSG_NB_DATA_SAVED="NetBird のデータ（利用者と端末の登録）を %s に退避しました。
  同じ設定で ./02_vpnSetup.sh を実行すると戻します。秘密情報を含みます。"
MSG_NB_DATA_NOT_SAVED_INCOMPLETE="CT %s は構築が終わっていないため、データを退避しません（nb_data_backup/ にある前回の退避は残します）。"
MSG_NB_DATA_BACKUP_FAILED="エラー: CT %s の NetBird のデータを退避できませんでした。CT は削除していません。ログを確認してください: %s
  データが要らない場合は、先頭に MSL_NB_SKIP_DATA_BACKUP=1 を付けて同じコマンドを実行すると、退避せずに CT を削除します。"
MSG_NB_CT_NONE="削除する NetBird の CT はありません。"
MSG_NB_CT_RECORD_OTHER="記録されている VPN サーバー（VMID %s）は %s のサーバーで、NetBird の CT ではありません。触りません。"
MSG_NB_STORAGE_LABEL_TEMPLATE="CT のテンプレート（vztmpl）"
MSG_NB_STORAGE_LABEL_DISK="CT のディスク（rootdir）"
MSG_NB_STORAGE_MULTIPLE="%s に使えるストレージが複数あります:"
MSG_NB_STORAGE_SELECT="ストレージを選んでください [1-%s]: "
MSG_NB_STORAGE_INVALID="選択が正しくありません。"
MSG_NB_STORAGE_NONE="ノード %s で '%s' に使えるストレージがありません（このノードで有効で、アクティブなものが必要です）。"
MSG_NB_STORAGE_VZTMPL_HINT="ストレージ local に CT のテンプレートを置けるようにするには、次のコマンドを実行してから、やり直してください:
  pvesm set local --content %s,vztmpl"
MSG_NB_STORAGE_AUTO="%s のストレージ: %s"
MSG_NB_STORAGE_ENV_UNUSABLE="ストレージ '%s'（%s）は、ノード %s で '%s' に使えません。"
MSG_NB_TEMPLATE_CHECK="CT のテンプレート（Ubuntu 26.04）を確認しています..."
MSG_NB_TEMPLATE_DOWNLOAD="CT のテンプレート %s を %s にダウンロードしています..."
MSG_NB_TEMPLATE_READY="CT のテンプレート: %s"
MSG_NB_CT_CREATE="NetBird の CT（CTID %s）を作成しています..."
MSG_NB_CT_START="NetBird の CT を起動しています..."
MSG_NB_CT_NETWORK_WAIT="CT のネットワークを待っています..."
MSG_NB_CT_CONFIGURE="CT の中の経路と IP 転送を設定しています..."
MSG_NB_CHECK_TITLE="CT からの到達を確認しています..."
MSG_NB_CHECK_OK="  OK: %s"
MSG_NB_CHECK_FAIL="  NG: %s"
MSG_NB_CHECK_FAILED="到達の確認に失敗しました。CT（CTID %s）は調査のために起動したままにしています: pct enter %s"
MSG_NB_IPV6_REQUIRED="CT の eth0 にグローバル IPv6 アドレスがありません。IPv4 で着信を受けられない回線（DS-Lite）では、NetBird には IPv6 でつなぐので、MainLAN で IPv6（ルーター広告）を有効にしてください。"
MSG_NB_PORT_CHECK="インターネットからのルーターのポートフォワードを確認しています（probe サーバー）..."
MSG_NB_PORT_CHECK_SKIP_DSLITE="ポートフォワードの確認を飛ばします（IPv4 の着信なし）。導入の後に、外から CT の IPv6 アドレスの %s/TCP と %s/UDP に届くことを確かめてください。"
MSG_NB_PORT_CHECK_FAILED="外からの接続を確かめられませんでした（ポートフォワード %s → NetBird の CT）: %s
ルーターのポートフォワード（%s → %s）の設定を確かめてから、./02_vpnSetup.sh を実行し直してください。
ルーターの WAN 側のアドレスが 100.64.x.x（CGNAT）や 192.168.x.x など（ルーターの手前にさらにルーターがある場合）のときは、
ポートフォワードを設定しても外から届きません。その場合は、02 の「IPv4 で着信を受けられますか？」に n と答えて、IPv6 の着信で導入し直してください。"
MSG_NB_PORT_CHECK_UNAVAILABLE="警告: ポートフォワード %s を確認できませんでした（%s）。続けます。導入の後に外から確かめてください。"
MSG_NB_CT_DONE="NetBird の CT を作成しました: CTID %s、MainLAN %s、vpndmzvn %s"
MSG_NB_SRC_UNKNOWN="警告: probe の接続の送信元アドレスを記録できませんでした。導入の後に、CT の /var/log/nginx/netbird.access.log に、利用者の公開アドレスが残ることを確かめてください。"
MSG_NB_SRC_PROBE_IN_LAN="  送信元アドレスは判定していません: probe サーバー %s が LAN の中にあります（%s。送信元 %s）。導入の後に外から接続し、/var/log/nginx/netbird.access.log に公開アドレスが残ることを確かめてください。"
MSG_NB_SRC_ROUTER_GW="警告: ルーターが、ポートフォワードの送信元を自分の LAN 側のアドレス（%s）に書き換えています。
  Nginx はこのアドレスにダッシュボードと API を開けないので、インターネットからは閉じたままですが、
  Nginx と NetBird のログには利用者のアドレスが残りません。"
MSG_NB_SRC_REWRITTEN="ポートフォワードの送信元が %s です。MainLAN のルーター（%s）ではないプライベートアドレスです。
手前にあるルーター（プロバイダーのルーターなど）が送信元を書き換えています。Nginx はプライベートアドレスにダッシュボードと
API を開けるので、このままではインターネットに公開されます。手前のルーターで送信元を書き換えない設定にしてから、
./02_vpnSetup.sh を実行し直してください。"

# NetBird の設定（0212_configureNetBird.sh）
MSG_NB_CFG_TITLE="NetBird の設定"
MSG_NB_CFG_PREPARE="CT を準備しています（OS の更新とパッケージで数分。トークンまたは証明書）..."
MSG_NB_CFG_PUBLIC_IP="公開 IPv4: %s（%s が判定）"
MSG_NB_CFG_PUBLIC_IP_NOT_GLOBAL="%s が判定した公開 IPv4（%s）は、公開アドレスではありません。
CT のネットワークを確かめてから、./02_vpnSetup.sh を実行し直してください。"
MSG_NB_CFG_DUCKDNS="DuckDNS にドメインを登録しています..."
MSG_NB_CFG_DNS_CHECK="ドメインの DNS を確認しています（最大 2 分）..."
MSG_NB_CFG_CERTBOT="certbot を準備しています（保存した証明書が使えないときは、証明書の発行を dry run で確かめます。Let's Encrypt のステージング、1〜2 分）..."
MSG_NB_CFG_STEP_FAILED="NetBird の CT で、ステップ '%s' が失敗しました（CTID %s）。上の出力を確認してください。"
MSG_NB_CFG_DOCKER="CT に Docker を入れています..."
MSG_NB_CFG_SERVER="NetBird のサーバーを準備しています（getting-started.sh。イメージの取得で数分かかります）..."
MSG_NB_CFG_API="NetBird を初期化しています（owner、グループ、ネットワーク、ポリシー）..."
MSG_NB_CFG_RESTORE="退避した NetBird のデータ（利用者、端末、グループ、ネットワーク、ポリシー）を戻しています..."
MSG_NB_RESTORE_YES="同じ設定で退避した NetBird のデータがあるので、戻します（%s）。"
MSG_NB_RESTORE_MISMATCH="%s の NetBird のデータは戻しません。次の設定が、退避したときと違います: %s
  新しく NetBird のサーバーを作ります（利用者と端末の再登録が必要です）。退避は残します。"
MSG_NB_RESTORE_SKIPPED_OPTION="オプション --no-restore により、%s の NetBird のデータは戻さず、新しく NetBird のサーバーを作ります。退避は残します。"
MSG_NB_RESTORE_FAILED="エラー: データの復元に失敗しました。以前のデータは %s/ に残っています。
戻さずに新しく作り直す場合（利用者と端末の再登録が必要です）は、次を実行してください: ./02_vpnSetup.sh --no-restore"
MSG_NB_CFG_CERT="証明書を用意しています（保存した証明書の期限が十分なら再利用、なければ Let's Encrypt から取得。1〜2 分）..."
MSG_NB_CFG_DNS_CHECK_CUSTOM="%s と admin.%s の DNS のレコードを、ネームサーバーで確認しています..."
MSG_NB_CFG_DNS_AAAA_WAIT="今、DNS のサービスで %s と admin.%s の AAAA を %s にしてください（DNS only）。
ネームサーバーがこのアドレスを返すまで、02 は最大 10 分待ちます..."
MSG_NB_CFG_CF_A="Cloudflare の %s と admin.%s の A を、公開 IPv4 にしています..."
MSG_NB_CFG_CF_AAAA="Cloudflare の %s と admin.%s の AAAA を、CT の IPv6（%s）にしています..."
MSG_NB_CFG_CERT_MANUAL="ご自分の証明書を CT に入れています..."
MSG_NB_CFG_CERT_SAVED="次の実行のために証明書を保存しました: %s"
MSG_NB_CFG_CERT_REUSED="保存していた %s の証明書を再利用しました（新しい証明書は取得していません）。"
MSG_NB_CFG_NGINX="Nginx を設定しています..."
MSG_NB_CFG_DASHBOARD_FAILED="このホストから %s（%s 経由）のダッシュボードに接続できません（HTTP %s）。
CT の Nginx を確認してください: pct enter <CTID> の後、systemctl status nginx と nginx -t。"
MSG_NB_CFG_ROUTING_PEER="ルーティングピア（CT の中の NetBird のクライアント）を登録しています..."
MSG_NB_CFG_ADMIN_USER="CT の SSH のログイン（ユーザー msladmin）を設定しています..."
MSG_NB_CFG_PORT_CHECK="インターネット側からの TCP のポートフォワードを確認しています（probe サーバー）..."
MSG_NB_CFG_GUARD="アクセスガード（許可する国と、ログインの失敗が続く接続元の締め出し）を設定しています（RIR の国のデータ、約 50 MB を取得します）..."
MSG_NB_CFG_REBOOT="CT を再起動しています（OS の更新を反映し、NetBird が自動で起動することを確かめます）..."
MSG_NB_CFG_CHECKS="NetBird の設定を確認しています..."
# 公式サイトの運用ガイド（元原稿は docs/OPERATION_GUIDE_jp.md）。NetBird 版は 5 章
MSG_NB_GUIDE_URL="https://www.zelogx.com/ja/documents/operation-guide/#5-netbird-%E7%89%88%E3%81%AE%E9%81%8B%E7%94%A8"
MSG_NB_CFG_NOTES="構成と初期のクレデンシャル（NetBird の owner、SSH）を CT %s の notes に書きました。運用の手順は運用ガイド（5 章）にあります: %s"
MSG_NB_CFG_DONE="%s の NetBird のサーバーの準備ができました。"
MSG_NB_CFG_DONE_RESTORED="NetBird のデータを %s から戻しました。利用者と端末は以前のままです。
  ダッシュボードを開いて、ピア・アクセス制御のポリシー・セットアップキーがあることを確かめてください。"
MSG_NB_CFG_DONE_NO_RESTORE="注意: %s の退避は使っていません。もう一度 ./02_vpnSetup.sh を実行すると、この新しいサーバーのデータでその退避を置き換えます。"
# CT の notes の部品（lib/netbird_ct_notes_jp.md）。@NAME@ は 0212 が置き換える
MSG_NB_NOTES_DNS_DUCKDNS='  - DuckDNS。msl-duckdns-update.timer で更新します。'
MSG_NB_NOTES_DNS_CUSTOM_A='  - ご自分の DNS: @NB_DOMAIN@ と admin.@NB_DOMAIN@ の A レコード = 公開 IPv4、DNS only（プロキシなし）。
  - AAAA レコードは置かないでください（02 で CT を作り直すと IPv6 が変わります）。'
MSG_NB_NOTES_DNS_CF_A='  - Cloudflare: @NB_DOMAIN@ と admin.@NB_DOMAIN@ の A レコード = 公開 IPv4。msl-cloudflare-dns.timer が 5 分ごとに維持します。AAAA レコードは置きません。'
MSG_NB_NOTES_DNS_CF_AAAA='  - Cloudflare: @NB_DOMAIN@ と admin.@NB_DOMAIN@ の AAAA レコード = @V6@（この CT）。msl-cloudflare-dns.timer が維持します。A レコードは置きません。'
MSG_NB_NOTES_DNS_MANUAL_AAAA='  - ご自分の DNS: @NB_DOMAIN@ と admin.@NB_DOMAIN@ の AAAA レコード = @V6@（この CT）、DNS only。
  - 02 で CT を作り直すと IPv6 が変わるので、そのときは更新してください。'
MSG_NB_NOTES_DNS_ROUTER_V6='  - ルーター: @V6@ の TCP @NB_TCP_PORT@ と UDP @NB_UDP_PORT@ への IPv6 の着信を許可してください（前の CT のルールは置き換えます）。'
MSG_NB_NOTES_IPV4_YES='可'
MSG_NB_NOTES_IPV4_NO='不可（DS-Lite。IPv6 で着信）'
MSG_NB_NOTES_OWNER_CHANGE='   - **ログイン後、パスワードを変更してください。**'
MSG_NB_NOTES_OWNER_RESTORED='   - NetBird のデータは前の CT から戻しました。これは前の CT の初期パスワードです。変更していれば、変更後のパスワードを使ってください。'
MSG_NB_NOTES_OWNER_PW_UNKNOWN='（前の CT のパスワード）'
MSG_NB_NOTES_CERT_DUCKDNS='- Let'"'"'s Encrypt（DuckDNS の DNS-01）。両方のホスト名を msl-certbot-renew.timer が自動で更新します。'
MSG_NB_NOTES_CERT_CLOUDFLARE='- Let'"'"'s Encrypt（Cloudflare の DNS-01。トークンを有効なままにしてください）。両方のホスト名を msl-certbot-renew.timer が自動で更新します。'
MSG_NB_NOTES_CERT_MANUAL='- 証明書（manual）
  - **期限: @CERT_END@。** それまでに差し替えてください。
  - Proxmox のホストで（@NB_DOMAIN@ と admin.@NB_DOMAIN@ の両方に有効な 1 枚の証明書）:
    - `pct push @CTID@ <fullchain> /etc/msl-netbird/tls/@NB_DOMAIN@/fullchain.pem --perms 0644`
    - `pct push @CTID@ <key> /etc/msl-netbird/tls/@NB_DOMAIN@/privkey.pem --perms 0600`
  - その後 CT で: `sudo nginx -t && sudo systemctl reload nginx && sudo msl-netbird-check`'
MSG_NB_NOTES_TOO_LONG="CT %s の notes が %s 文字で、Proxmox の上限 %s を超えます。設定は完了していますが、notes は書いていません。初期のパスワードは CT の /etc/msl-netbird/*.password に残しています。"
MSG_NB_DONE="NetBird のセットアップが完了しました。

  ダッシュボード（管理者）: https://admin.%s:%s/
    - インターネット側から開くとき: MSL admins のアカウントで NetBird アプリを接続してから開いてください
    - LAN の中から開くとき: 下の注意を参照してください（ほかの場所からは案内のページが出ます）
    - 初めてログインすると「Get started with NetBird」の画面が出ます。画面の下の「Skip to Dashboard」を選んでください
  owner・SSH:   CT %s の notes（Proxmox の画面: CT %s > 概要 > メモ）
  運用ガイド（5 章。利用者の管理、更新、バックアップ）: %s
  保守（この Proxmox ホストで root で実行）: mslnb status（mslnb help）
  人: ダッシュボードの Users > Invite User で招待します（グループ MSL tenant-XX-users）。招待のリンクは外からも開けます。
      利用者がログインすると、ダッシュボードに NetBird アプリの入れ方と設定（管理 URL）が出ます。
  人の端末は本人のアカウントでつなぎます。セットアップキーは、誰もログインできない機械（サーバーなど）にだけ使います。運用ガイドを参照。
  ダッシュボードの DNS の設定の \"Disable DNS management\" に MSL admins を入れないでください。
  インターネット側から管理者のダッシュボードを開けなくなります（admin.<ドメイン> は NetBird の DNS で CT に解決しています）。"
MSG_NB_DONE_LAN="注意: 家庭用のルーターの多くは、LAN の中から公開 IPv4 に折り返しません（ヘアピン NAT なし）。
  LAN の中の端末から IPv4 でダッシュボードを開くときは、次のようにしてください:
  - LAN 向けの DNS サーバーがある場合: %s と admin.%s -> %s を登録する
  - ない場合: 端末の hosts ファイルに「%s %s admin.%s」を書く"
MSG_NB_DONE_MANUAL_CERT="ご自分の証明書の期限は %s です。それまでに差し替えてください。手順は CT %s の notes にあります。"
# アクセスガードの許可する国（02 の nb_print_guard。REVIEW_NOTES F-45）
MSG_NB_GUARD_SRC_ENV="MSL_NB_COUNTRIES で指定"
MSG_NB_GUARD_SRC_RESTORED="戻したデータから引き継ぎ"
MSG_NB_GUARD_SRC_TIMEZONE="このホストのタイムゾーン %s から判定"
MSG_NB_GUARD_SRC_ADDRESS="公開アドレス %s から判定"
MSG_NB_DONE_GUARD="許可している国: %s（%s）。ほかの国からの NetBird のポートへの接続は断ります。
  国を追加するには: mslnb country add PH（一覧: mslnb country list、国の制限をやめる: mslnb country off）"
MSG_NB_DONE_GUARD_OFF="国の制限: 無効（%s）。有効にするには: mslnb country add JP"
MSG_NB_DONE_GUARD_UNDECIDED="警告: 国の制限は無効です。このホストのタイムゾーンと公開アドレスから国を決められませんでした。
  有効にするには: mslnb country add JP（2 文字の国コード）"
