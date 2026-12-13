# MSL Setup: NetBird サーバー

- 作成日時: @DATE@
- 作成者: MSL Setup
- 運用ガイド（5 章。利用者の管理、更新、バックアップ、変更してはいけない設定）: @GUIDE_URL@

この notes には、この CT の値を記録しています。初期のクレデンシャルはここにしか記録されていません。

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
@OWNER_CHANGE_NOTE@
   - 初回に表示される「Get started with NetBird」の画面では、画面下部の「Skip to Dashboard」を選びます。

## アクセス

- 管理者用の URL: https://admin.@NB_DOMAIN@:@NB_TCP_PORT@/
  - 外部から開く場合: MSL admins に属するアカウントで NetBird アプリを接続してから開きます。
  - MainLAN から開く場合: そのまま開けます。
- NetBird アプリに設定する Management URL: https://@NB_DOMAIN@:@NB_TCP_PORT@

## 証明書

@CERT_NOTE@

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
  - MSL Admin LAN: @ML_CIDR@（MSL admins。Masquerade ON）
  - MSL All Tenants: @PJALL_CIDR@（MSL admins）
  - MSL tenant-XX（MSL tenant-XX-users）
@TENANTS@
- DNS: ネームサーバーのグループ MSL DNS（@VPN_DNS_IP@）
- 管理者の送信元（Nginx）: ルーター @ML_GW@ を除くプライベートネットワークと、LAN の IPv6 プレフィックス。追加: /etc/nginx/msl-netbird-admins.conf
