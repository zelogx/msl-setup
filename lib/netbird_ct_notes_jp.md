# MSL Setup: NetBird サーバー

- 作成日時: @DATE@
- 作成者: MSL Setup

本文は運用ガイドを兼ねています。初期のクレデンシャルはここにしか記録されていません。

## 最初に行うこと

1. CT に SSH でログインし、パスワードを変更します。
   - コマンド: `ssh msladmin@@PT_IG_IP@`（MainLAN からのみ）
   - 初期パスワード: `@ADMIN_PASSWORD@`
   - **初回ログイン時に変更を求められるので、変更してからログインし直してください。**
   - root ではログインできません。管理作業は sudo で行います。
2. NetBird ダッシュボードにログインし、パスワードを変更します。
   - URL: 次の章の「管理者用の URL」
   - アカウント: owner（@OWNER_EMAIL@）
   - 初期パスワード: `@OWNER_PASSWORD@`
   - **ログイン後、パスワードを変更してください。**
   - 初回に表示される「Get started with NetBird」の画面では、画面下部の「Skip to Dashboard」を選びます。

## NetBird ダッシュボードへの管理者アクセス

- 管理者用の URL: https://admin.@NB_DOMAIN@:@NB_TCP_PORT@/
  - 外部から開く場合: MSL admins に属するアカウントで NetBird アプリを接続してから開きます。
    - NetBird の DNS ゾーン @NB_DOMAIN@ により、admin.@NB_DOMAIN@ が @PT_IG_IP@ に解決されます。
  - MainLAN から開く場合: そのまま開けます。
  - それ以外の場所からは案内ページが表示されます。
- 注意点
  - https://@NB_DOMAIN@:@NB_TCP_PORT@/ はダッシュボードとして使わないでください（ブラウザーがローカルネットワークへのアクセス許可を求めてきます）。
  - MSL admins を Settings > DNS の「Disable DNS management for these groups」に入れないでください（上記の名前解決が効かなくなります）。
- NetBird アプリに設定する Management URL: https://@NB_DOMAIN@:@NB_TCP_PORT@
- 02_vpnSetup.sh でサーバーを作り直した後は、アプリの既存プロファイルがログイン後に 1 回失敗することがあります。その場合はもう一度 Connect を押してください。

## VPN 利用者の管理

- VPN ユーザーの登録方法
  1. Users > Invite User で招待します（ロール: User、グループ: なし）。
  2. 招待リンクを**本人だけに安全な方法で**送ります。
     - **リンクを入手した人は誰でも受諾できます。**
     - 本人宛ての DM・メールで送ってください。共有チャンネルは不可です。
     - 開いた URL を外部に送信するブラウザー機能（Chrome の「検索とブラウジングを改善」など）からも読まれる可能性があります。
  3. 本人がリンクを開いてパスワードを設定します。「Go to login」を押すと、アプリの入手先と Management URL が表示されます。アプリにも同じアカウントでログインします。
  4. 本人から（同じ安全な方法で）パスワード設定済みの連絡を受けたら、グループ MSL tenant-XX-users を付与します。
     - 付与した時点で、そのテナントに接続できるようになります。
     - 招待が受諾済みなのに本人が設定していないと言う場合は、第三者が受諾した可能性があります。そのユーザーをブロックし、招待し直してください。
- 管理者の追加
  - グループ MSL admins に入れます。外部から MainLAN、すべてのテナント、管理者用ダッシュボードにアクセスできるようになります。
- 利用の停止
  - ユーザー: グループから外すか、ブロック・削除します。
  - 機械: ピアを削除します。
- サーバーなど機械の登録（**非推奨**）
  - セットアップキーで登録したピアは、ユーザー単位で止められません。人が使う端末は、本人のアカウントで接続してください。
  - ログインする人がいない機械（サーバーなど）に限り、次の設定のセットアップキーを使います。
    - One-off
    - 短い有効期限
    - Auto-assigned groups: MSL tenant-XX-users

## 変更してはいけない設定（隔離とアクセス制御がこれらに依存しています）

- 名前が MSL・msl で始まるものを**削除・改名しないでください**。
  - 対象: グループ、Networks とリソース、ポリシー、posture check、ネームサーバーのグループ、DNS ゾーン @NB_DOMAIN@、セットアップキー
  - ピア netbird-msl（この CT）も同様です。
  - それ以外（グループ All、ポリシー Default など）は NetBird 標準のものです。
- ポリシー Default を有効にしないでください（全ピアが相互に通信できてしまいます）。
- テナントの Networks（MSL All Tenants、MSL tenant-XX）の Masquerade を ON にしないでください。
- owner を MSL admins から外さないでください。

## 更新手順（msladmin で実行）

- OS、Docker、NetBird クライアント
  - `sudo apt update && sudo apt full-upgrade`
  - 再起動を求められたら CT を再起動してください。
- NetBird サーバーとダッシュボード
  - `cd /opt/netbird && sudo docker compose pull && sudo docker compose up -d`
  - **`down -v` はデータが消えるため使わないでください。**
  - 更新後、`sudo docker compose logs netbird-server | grep -E 'Exposed address|STUN'` で、ポートが @NB_TCP_PORT@ であることと `STUN: disabled` を確認します。
@CERT_NOTE@
- 更新のたびに `sudo msl-netbird-check` を実行し、NG が 0 件で終わることを確認してください。

## バックアップ

- この CT を vzdump でバックアップしてください。
- バックアップには NetBird のデータと暗号鍵、TLS の秘密鍵が含まれるため、外部に出さないでください。
- ./02_vpnSetup.sh を再実行すると CT が作り直され、NetBird のユーザーとピアはすべて失われます。

## CT 内の主なファイル

- /opt/netbird: docker compose 一式
- Nginx 設定
  - /etc/nginx/sites-available/netbird
  - /etc/nginx/snippets/msl-netbird-common.conf
  - /etc/nginx/msl-netbird-admins.conf（管理者の送信元）
- /etc/msl-netbird: @CONF_NOTE@

## ネットワーク構成

- ドメイン: @NB_DOMAIN@
@DNS_NOTE@
  - IPv4 の着信: @IPV4_INBOUND@
- ポート
  - TCP @NB_TCP_PORT@: Nginx（management、signal、relay、ログイン、ダッシュボード）
  - UDP @NB_UDP_PORT@: ルーティングピアの WireGuard
- CT のインターフェース
  - eth0: @PT_IG_IP@（MainLAN）
  - eth1: @PT_EG_IP@（vpndmzvn）
- Network Range（VPN プール）: @VPN_POOL@
- Networks
  - ルーティングピア: グループ MSL Routing Peers（= この CT）
  - ポリシー Default: 無効
  - MSL Admin LAN（@ML_CIDR@）と MSL All Tenants（@PJALL_CIDR@）
    - 利用できるのは MSL admins のみです。
    - MainLAN 内からは使えません（posture check MSL At MainLan）。
  - MSL tenant-XX（リソース MSL vnetpjXX）
    - 利用できるのは MSL tenant-XX-users のみです。
@TENANTS@
  - Masquerade
    - MSL Admin LAN: ON。MainLAN 側からは管理者の通信の送信元が @PT_IG_IP@ に見えます。どの管理者かは NetBird ダッシュボードで特定します。ルーターへの static route は不要です。
    - テナント: OFF（送信元 IP を保つため）
- DNS: ネームサーバーのグループ MSL DNS（@VPN_DNS_IP@）を、MSL admins とテナントの利用者に配布しています。

## 外部公開の範囲（Nginx、private management plane）

- 管理者の送信元（Nginx で制限）
  - 管理者用ダッシュボードと管理系の API には、管理者の送信元からしか届きません。それ以外の送信元には案内ページが表示され、API は応答しません。
  - 管理者の送信元: ルーター @ML_GW@ を除くプライベートネットワークと、LAN の IPv6 プレフィックス
  - 変更方法: /etc/nginx/msl-netbird-admins.conf に行を足し（値 1 が allow、0 が deny）、次を実行します。
    - `sudo nginx -t && sudo systemctl reload nginx && sudo msl-netbird-check`
