# Multiverse Secure Lab (MSL) Setup – The Multi-tenant Enabler for Proxmox by Zelogx™

[![GitHub Discussions](https://img.shields.io/badge/GitHub-Discussions-181717?logo=github)](https://github.com/zelogx/msl-setup/discussions)
[![GitHub Wiki](https://img.shields.io/badge/GitHub-Wiki-red)](https://github.com/zelogx/msl-setup/wiki/)
[![Official Site](https://img.shields.io/badge/オフィシャル-サイト-blue)](https://www.zelogx.com/ja/)
[![Release Notes](https://img.shields.io/badge/リリース-ノート-green)](https://www.zelogx.com/ja/documents/release-notes/)

Zelogx™ MSL Setup（Multiverse Secure Lab Setup）は、Proxmox をマルチテナント化するセットアップツール（The Multi-tenant Enabler）です。

- 案件やチームごとに隔離されたネットワークを、1 台の Proxmox から複数ノードのクラスタまで作れます。v2.0 からは、VXLAN でノードをまたぐ隔離ネットワークも使えます。
- Proxmox SDN とファイアウォールを自動で設定し、素のハイパーバイザーを「マルチテナント対応の仮想空間の集合」に変えます。
- テナント専用の VPN を自動で組み合わせるので、利用者はどこからでも、プロジェクト単位のサブネットに安全にアクセスできます。
- **v2.2.0 から、VPN サーバーに NetBird（WireGuard ベースの ZTNA）を選べるようになりました。**
  - ルーターで開けるポートは TCP 1 個と UDP 1 個だけです。PJ が増えても変わりません。
  - DS-Lite など、IPv4 のポートフォワードができない回線でも、IPv6 で使えます（クライアントにも IPv6 が必要です）。
  - 管理用の API はインターネットに出さず、管理者の経路も自動で用意します。
  - 証明書（Let's Encrypt）の取得と更新も自動です（DuckDNS / Cloudflare の場合）。
  - 従来の Pritunl（OpenVPN / WireGuard、GUI での管理と MFA）も引き続き選べます。

運用の手間を最小限に抑えつつ、仕組みで堅牢性を維持します。

このリポジトリは、その Personal Edition を提供します。

Refer to README.md for English documents.
> [English: README.md](./README.md) <BR>
> Official Web Site is [here](https://www.zelogx.com)

なお、以下のリポジトリは本セットアップスクリプトの手動構築手順です。
[MSL Setup Basic JP](https://github.com/zelogx/proxmox-msl-setup-basic/blob/main/build-instructions_jp.md)

## 1. 概要

プロジェクトごとに完全に分離された L2 レベルの開発環境を構築し、VPN 経由で安全にアクセスできるようにします。
低コストの分散開発、オフショア案件、またはチーム向けプライベートラボのためのプラットフォームです。

MSL Setup のアーキテクチャの背景、設計思想、設計ポリシーについては、[ARCHITECTURE_AND_DESIGN_PRINCIPLES_jp.md](./ARCHITECTURE_AND_DESIGN_PRINCIPLES_jp.md) を参照してください。

以下はアーキテクチャ図。
このアーキテクチャでは、クラスタ環境において、どのノード上の VM/CT でも同じプロジェクトの隔離ネットワークに参加でき、別ノードで動作する VM/CT 同士も、あたかも単一ノード上で接続されているかのように通信できます。  
さらに、ノード障害が発生した場合でも、ゲートウェイフェイルオーバーにより通信を継続できます。
![Zelogx MSL Setup Network Overview](docs/assets/zelogx-MSL-Setup-cluster2.svg)

<section id="quickstart">

## 2. Quickstart

> [**既存環境への影響はほとんどの場合ありません**](https://github.com/zelogx/msl-setup/wiki/%E6%97%A2%E5%AD%98%E7%92%B0%E5%A2%83%E3%81%B8%E3%81%AE%E5%BD%B1%E9%9F%BF%E3%81%AB%E3%81%A4%E3%81%84%E3%81%A6)も参照してください。<BR>
> また対話式インストーラは重複ネットワーク検出機能があり、Proxmox内の既設ネットワークと重複するアドレスは指定できない仕組みです。<BR>
> [インストール方法解説記事](https://github.com/zelogx/msl-setup/wiki/%E8%87%AA%E5%AE%85%E3%81%AEPVE%E3%81%AB%E3%83%9E%E3%83%AB%E3%83%81%E3%83%86%E3%83%8A%E3%83%B3%E3%83%88%E5%8C%96%E3%83%84%E3%83%BC%E3%83%AB%E3%82%92%E5%85%A5%E3%82%8C%E3%81%A6%E3%81%BF%E3%81%BE%E3%81%97%E3%81%9F%E3%80%82%E3%82%A4%E3%83%B3%E3%82%B9%E3%83%88%E3%83%BC%E3%83%AB%E7%B7%A8)<BR>

rootでPVEへSSHログイン。

```bash

# Corporate editionの場合
# Downloadしたzipファイルをscpなどで置いてください。
apt install -y unzip
unzip msl-setup-pro-x.x.x_corporate.zip    # change x to correct version number
cd msl-setup

# Personal editionの場合
apt install -y git
git clone https://github.com/zelogx/msl-setup.git
cd msl-setup

# Phase 0: TUI 自動ネットワーク設定 (VPN サーバーの種類の選択、既設ネットワーク確認とネットワークアドレス設定)
./00_configNetwork.sh jp  # 言語: en|jp (省略時 en)

# Phase 1: ネットワークセットアップ (設定確認 + SDN構築)
./01_networkSetup.sh jp   # 言語: en|jp (省略時 en)
./01_networkSetup.sh jp --restore   # SDN/ネットワーク設定をバックアップ状態へ復元
# Phase 1 完了後、ルーター設定を実施してください（ポートフォワード、静的ルート）
# Phase 1 終了時に表示される指示に従ってください

# Phase 2: (任意) VPN セットアップ (Pritunl の VM か NetBird の CT の展開 + 設定)
# NetBird 版は、先に Wiki の準備（DuckDNS か独自ドメイン）を済ませてください（4.2 を参照）
./02_vpnSetup.sh jp   # 言語: en|jp (デフォルトen)
```

> [!NOTE]
> **`02_vpnSetup.sh`について**
> - VPN サーバー（Pritunl の VM / NetBird の CT）は、外部から各テナント内のVMにアクセスするための機能です。(tailscaleなど)異なる方法でアクセス経路を作りたい場合などは、本スクリプトの実行をスキップ可能です。その場合、テナント、MainLanのセキュリティの確保は、別途適切に実施する必要があります。
> - インストール完了時点では、VPN サーバーの VM / CT は自動的に HA リソースとして登録されません。クラスタ運用で HA 管理が必要な場合は、別途 Proxmox HA の設定を行ってください。
> - VPN 用のポート（Pritunl 版は UDP、NetBird 版は TCP と UDP）の到達性確認のため、MSL Setup の公開プローブ API に対して HTTPS リクエストを送信します。ルータのポートフォワード設定や回線仕様により VPN サーバへ外部到達できない状態を、インストール時点で早期検出するためのものです。
> - 送信されるデータはプローブ先のポート番号のみです。送信元のパブリックIPアドレスとそのポート番号のみログとして保持されます。
> - プローブリクエスト送信元のグローバル IP アドレスに対してのみパケットを返す（接続する）方式で動作し、任意の第三者 IP アドレスを指定して送信する仕組みではありません。  
> - この公開プローブ API は日本国内のホスト上で運用しています。
> - NetBird 版は、このほかに DuckDNS か Cloudflare（DNS レコード）と Let's Encrypt（証明書）を使います。
> - `./02_vpnSetup.sh jp --destroy` で、本スクリプトが作成した VPN サーバーだけを削除できます（確認があります）。フェーズ 1 のネットワークは残ります。作り直すときは `./02_vpnSetup.sh` を実行してください。
> - NetBird 版: `./02_vpnSetup.sh` の再実行（または `--destroy`）は、先に NetBird のデータ（利用者と端末）を `nb_data_backup/` に退避し、次の実行で設定が同じなら戻します。戻さずに新しく作る場合は `./02_vpnSetup.sh jp --no-restore` です。運用ガイドの 5 章を参照してください。


```bash
# Phase 3 (Corporate エディション専用): RBAC Self-Care ポータルセットアップ
./0301_setupSelfCarePortal.sh jp   # 言語: en|jp (省略時 en)

# (任意) MSLセットアップを完全にアンインストール
./99_uninstall.sh jp   # 言語: en|jp (省略時 en)
# 先にテナント（vnetpjXX）の VM・CT を停止してください（既知の問題を参照）
# 利用者のフック /etc/pve/mslsetup/msl-gw-hook.local.sh は残ります（4.5 を参照）
# NetBird 版: データと証明書の退避（nb_data_backup/ と nb_cert_backup/。秘密情報を含みます）も残ります
# 再インストールしない場合は、最後に表示されるコマンドで削除してください

# (任意）クラスタ運用コマンド
# v2.0以降の初期セットアップ時に既にProxmoxクラスタ状態だった場合は投入不要
# 新たにノードを追加した場合は`add-node`を実行してください
mslcm enable-cluster        # MSL Setupをクラスタ対応に昇格する
mslcm disable-cluster       # MSL Setupをシングルノードに降格する
mslcm add-node <IPアドレス> # MSL Setupのクラスタ設定にノードを追加する
mslcm del-node <IPアドレス> # MSL Setupのクラスタ設定からノードを削除する

# (任意）テナントDHCP配布コマンド
# ProxmoxのSDN(VXLAN zone)はまだDHCPをサポートしていないため、
# msldhcpは各テナント(vnetpjXX)専用のDHCP配布用CTをデプロイします
# VulnHubイメージなど、静的IP割り当てを前提としないゲストVM/CTを使う場合にのみ必要です
# DHCPが不要なテナントには何もインストールされません
msldhcp                     # 対話形式でテナント(VNet)とVMIDを選択し、DHCP配布用CTを作成する
msldhcp --vmid <VMID> --vnet <VNet名>  # 非対話で指定して実行する場合

# （NetBird 版）NetBird サーバーの保守コマンド
# 02_vpnSetup.sh が NetBird の CT を作ったノードに入ります
# 運用ガイドの 5 章を参照してください
mslnb status                # 状態（版、証明書、直近の日次の確認、アクセスガード、ディスク）を表示する
mslnb update                # OS・NetBird のイメージ・certbot を更新する（スナップショットを取り、失敗したら戻す）
mslnb country add PH        # ほかの国からの接続を許可する（02 はホストのタイムゾーンの国を許可する）
mslnb unban <IP>            # ログインの失敗が続いて締め出された送信元を戻す

```

> [!NOTE]
> **msldhcpについての補足:**
> - 対象は「VXLAN zoneかつvnetpj*」のVNetのみです。DHCP Rangeは`0102_setupNetwork.sh`実行時に自動設定されるため、通常は追加設定なしでそのまま使えます。
> - DHCP配布レンジは Datacenter > SDN > VNets > (対象VNet) > Subnets > DHCP Ranges で確認・変更できます。
>   デフォルトではサブネット内の使用可能アドレスのうち、ゲートウェイ(最終アドレス)とDHCP配布用CT用(その1つ前)の
>   2つを除いた範囲が割り当てられます(例: 172.19.16.0/24なら172.19.16.1-172.19.16.252、
>   .253はCT用、.254はゲートウェイ)。
> - CT rootfs/templateストレージが複数ある環境では、対話形式で選択を求められます。
> - デバッグ用ユーザーは作成されません。CT内を確認する場合は `pct exec <VMID> -- bash` を使用してください。
</section>


---

## 3. セキュリティと設計上の選択（FAQ）

VXLAN ゲートウェイのフェイルオーバー、VM ホッピングの防止、API トークンを使わない理由などは、Wiki の [セキュリティと設計上の選択（FAQ）](https://github.com/zelogx/msl-setup/wiki/%E3%82%BB%E3%82%AD%E3%83%A5%E3%83%AA%E3%83%86%E3%82%A3%E3%81%A8%E8%A8%AD%E8%A8%88%E4%B8%8A%E3%81%AE%E9%81%B8%E6%8A%9E%EF%BC%88FAQ%EF%BC%89) を参照してください。

## 4. 開始方法

### 4.1. 必要要件

- Proxmox VE 9.0+ host(s)
- Internet router (for port forwarding VPN traffic)
- パッケージ `jq`・`python3-urwid`（無ければ `00_configNetwork.sh` が自動でインストールします）
- NetBird 版のみ: ドメイン（DuckDNS か、独自ドメイン）と、インターネットから NetBird の CT に届く TCP・UDP のポート（IPv4 のポートフォワード、または DS-Lite などでは IPv6）

### 4.2. VPN サーバーの選び方

`00_configNetwork.sh` で Pritunl と NetBird から選びます。後から変えるには、アンインストールしてやり直す必要があります。

| | Pritunl 版 | NetBird 版 |
|---|---|---|
| 接続の方式 | VPN（OpenVPN / WireGuard） | ZTNA（WireGuard ベース） |
| ルーターで転送するポート | UDP × PJ 数 × 2 | TCP 1 個 + UDP 1 個 |
| ルーターの static route | `PJALL_CIDR` と `VPN_POOL` の 2 つ | `PJALL_CIDR` だけ |
| DS-Lite など（IPv4 のポートフォワードができない回線） | 使えません | IPv6 で使えます（クライアントにも IPv6 が必要です） |
| ドメインと証明書 | 不要 | ドメインが必須（DuckDNS と Cloudflare なら証明書は自動で取得・更新） |
| 管理者の外部からのアクセス | 自分で設定 | 自動で設定（管理用の API は外に公開しない） |

- 準備を少なく始めたい、OpenVPN を使いたい → Pritunl 版
- DS-Lite の回線、ポートを増やしたくない、管理者の経路もまとめて用意したい → NetBird 版

詳しい比較は [Wiki](https://github.com/zelogx/msl-setup/wiki/VPN-%E3%82%B5%E3%83%BC%E3%83%90%E3%83%BC%E3%81%AE%E9%81%B8%E3%81%B3%E6%96%B9:-Pritunl-%E7%89%88%E3%81%A8-NetBird-%E7%89%88%E3%81%AE%E6%AF%94%E8%BC%83) を参照してください。
ルーターに設定する値（ポートフォワード・static route）は、`01_networkSetup.sh` と `02_vpnSetup.sh` の最後に表示されます。

#### NetBird を選ぶ場合の事前準備

NetBird にはドメイン名が必須です（持っていなくても無償の DuckDNS で用意できます）。
`02_vpnSetup.sh` の実行前に、以下のいずれかを準備してください。

| ご自分の状況 | 方法 | サーバー証明書 |
|---|---|---|
| ドメインを持っていない | DuckDNS（無償） | 自動で取得・更新 |
| 独自ドメインを Cloudflare で管理している | Cloudflare | 自動で取得・更新 |
| 独自ドメインを Cloudflare 以外で管理している | 手動（manual） | ご自身で取得・更新 |

→ [NetBird 版の事前準備（詳しい手順）](https://github.com/zelogx/msl-setup/wiki/NetBird-%E7%89%88%E3%81%AE%E4%BA%8B%E5%89%8D%E6%BA%96%E5%82%99)

### 4.3. アップグレード

v1.xからのアップグレードには対応してません。
v2.xをインストールする場合はv1.xを./99_uninstall.shでアンインストール後にv2.xをインストールしてください。

v2.1.4 以前の版を導入している場合は、この版を使う前に、**導入したときの版で** `./01_networkSetup.sh --restore`（または `./99_uninstall.sh`）を実行してください。
この版は、導入したときに保存した設定（`sdn_backup/.env`）でリストアします。以前の版はこれを保存していないので、以前の版で導入した環境では、`00_configNetwork.sh` と `01_networkSetup.sh` がエラーで止まります。

**v2.2.0 以降からの更新**: インストールしたディレクトリのファイルを差し替えてください。導入したときの設定（`.env`、`sdn_backup/` など）がそのディレクトリにあるので、別のディレクトリに置かないでください。その後に実行するものは、リリースノートを参照してください。動いている環境を作り直す必要はありません。

```bash
# Personal 版（git clone）
cd msl-setup && git pull

# zip ファイル: ディレクトリ msl-setup に上書きで展開する
# （v2.2.3 以前の zip は、版の入った名前のディレクトリを作りました。一度だけ名前を変えてください）
mv msl-setup-pro-2.2.x_corporate msl-setup    # そのような名前の場合だけ
unzip -o msl-setup-pro-x.x.x_corporate.zip
```

ファイルの版は、`cat VERSION` か、スクリプトの最初の表示で確認できます。

**v2.1.4 以前を導入している場合は、この方法で更新しないでください。** 先に必要な旧版の `99_uninstall.sh` が上書きされます。

v2.0.0〜v2.1.4 から、テナントの VM・CT の NIC の設定を保ったままアップグレードするには、MSL migration helper `mslmigrate`（β）を使ってください。アップグレードの後に無くなった、ご自身のファイアウォールルールも確認できます。手順は Wiki の[旧版からのアップグレード](https://github.com/zelogx/msl-setup/wiki/%E6%97%A7%E7%89%88%E3%81%8B%E3%82%89%E3%81%AE%E3%82%A2%E3%83%83%E3%83%97%E3%82%B0%E3%83%AC%E3%83%BC%E3%83%89%EF%BC%88MSL-migration-helper-%CE%B2%EF%BC%89)を参照してください。旧版のファイルは、アンインストールが終わるまで更新しないでください。

### 4.4. ネットワークアドレス

MSL Setup はネットワークアドレスを自動で提案し、既設ネットワークと重なる値は入力できないようにしています。ただし、すべての既設ネットワークを検出できるわけではない（停止中の VM の中で設定した IP など）ので、提案されたアドレスが既設ネットワークと重ならないことは確かめてください。
各項目の意味と AUTO / CUSTOM の違いは、Wiki の [ネットワークアドレスの設定（00_configNetwork.sh）](https://github.com/zelogx/msl-setup/wiki/%E3%83%8D%E3%83%83%E3%83%88%E3%83%AF%E3%83%BC%E3%82%AF%E3%82%A2%E3%83%89%E3%83%AC%E3%82%B9%E3%81%AE%E8%A8%AD%E5%AE%9A%EF%BC%8800_configNetwork.sh%EF%BC%89) を参照してください。

### 4.5. 拡張ポイント: ユーザーフック（`msl-gw-hook.local.sh`）

ゲートウェイの付け外しのときに独自の処理（例: テナント内の VM の先にあるネットワークへの経路）を追加できます。`/etc/pve/mslsetup/msl-gw-hook.local.sh` を編集します（アンインストールしても残ります）。
詳しくは Wiki の [拡張ポイント: ユーザーフック](https://github.com/zelogx/msl-setup/wiki/%E6%8B%A1%E5%BC%B5%E3%83%9D%E3%82%A4%E3%83%B3%E3%83%88:-%E3%83%A6%E3%83%BC%E3%82%B6%E3%83%BC%E3%83%95%E3%83%83%E3%82%AF%EF%BC%88msl%E2%80%90gw%E2%80%90hook.local.sh%EF%BC%89) を参照してください。

## 5. 既知の問題 (Known Issues)

- **ネットワーク図のテーマ連動について**  
   SVGベースのネットワーク図の配色は、ProxmoxのGUIテーマ（Light/Dark）には**連動しません**。  
   代わりに、OS／ブラウザ側の `prefers-color-scheme` 設定に従って描画されます。  
   そのため、OSやブラウザがライトテーマの場合は、Proxmox GUIをダークテーマにしていても図はライトテーマ相当の配色で表示される場合があります（その逆も同様です）。

- **ネットワーク図のファイアウォールルールの表は、実際のルールと一部異なる場合があります**  
   図には、`DNS_IP1` がパブリック IP の場合も、`DNS_IP1` への DNS の許可ルールが表示されます（MSL Setup がこのルールを作るのは、プライベート IP の DNS サーバだけです）。また、`DNS_IP2` へのルールは表示されません。実際のルールは、Proxmox の GUI の Datacenter → Firewall で確認してください。

- **コメントが `MSLSetup` で始まるファイアウォールルールは MSL Setup が管理します**  
   MSL Setup は、自身が作成した Datacenter のファイアウォールルールをコメントで識別し、再実行・リストア・アンインストール時に削除します。  
   これらのルールのコメントは変更しないでください。また、ご自身で追加するルールには `MSLSetup` で始まるコメントを使用しないでください。コメントを変更したルールは MSL Setup では削除されず、一致するコメントを付けた独自ルールは削除される場合があります。

- **再実行・リストア・アンインストールで、ファイアウォールのオプションは MSL Setup の導入前の値に戻ります**  
   MSL Setup は初回実行時に、導入前の Datacenter / ホストのファイアウォールのオプションと、導入に使った設定（`.env`）をバックアップします。`01_networkSetup.sh` の再実行、`01_networkSetup.sh --restore`、`99_uninstall.sh` はいずれも、最初にその状態へ戻します。MSL Setup が作成する SDN オブジェクト（Zone `vpndmz` / `devpjNN`、VNet `vpndmzvn` / `vnetpjNN` とその Subnet、IPSet `devpjs` / `mainlan` / `vpn_guest_pool` / `all_private_ip` / `vxlan_peers`）は削除され、Datacenter / ホストのファイアウォールのオプションはバックアップ時の値に戻ります。削除は導入したときに保存した設定で行うので、後から `.env` を編集しても、削除の対象は変わりません。ファイアウォールのオプションを戻せなかったときは警告を表示して先に進むので、必要であれば Proxmox の GUI で設定してください。  
   これ以外の名前の Zone・VNet・Subnet・IPSet は削除されません。ご自身で作成するものには、上記の名前を使わないでください。MSL Setup の導入中に Datacenter / ホストのファイアウォールのオプションを変更した場合は、再実行・リストアの後に設定し直してください。バックアップはリストア・アンインストールの成功後に削除され、次回の実行時に取り直されます。

- **リストア・アンインストールの前に、テナントの VM・CT を停止してください**  
   テナント（`vnetpjNN`）につながる VM・CT を起動したまま `01_networkSetup.sh --restore` や `99_uninstall.sh` を実行すると、そのテナントのブリッジとゲートウェイのアドレスがホストに残り、その後の `00_configNetwork.sh` で既設ネットワークとの重複として扱われます。先にそれらの VM・CT を停止してください。既に残ってしまった場合は、VM・CT を停止してから、そのノードで `ifreload -a` を実行してください。アップグレードのときは、`mslmigrate export`（4.3 を参照）でも停止できます。

- **Pritunl VM再作成時のエラー（Pritunl 版）**
   手動でVMからディスクをデタッチした状態での再インストール時、orphan volumeが残ることがある（対処法はエラーメッセージに表示するようにしました）

## 6. あとがき

適切に設計されたパブリッククラウドは強いし、
冗長電源、空調、マルチAZ、SLA、責任分界、フィジカルセキュリティ…など叶わない点はあります。
ある意味自由を奪ってセキュリティとコストの自由度を担保してみた結果、こうなったという一例です。

なお、この記事は家庭LABおじさんも出来るレベルで記載してますが、中小ソフトハウス、少人数SaaS開発、SIer、SES会社向けです。

## 7. トラブルシューティング: UDP port forwarding validation failed（Pritunl 版）

NetBird 版でポートフォワードの確認に失敗した場合は、表示される案内（確かめる転送の設定、CGNAT や二重ルーターの場合の対処）に従ってください。

このチェックでは、MSL Setup の公開プローブ API に対して HTTPS リクエストを送信し、そのリクエストを送った元のグローバル IP アドレスに対してのみ UDP パケットを返すことで、指定した VPN 用 UDP ポートの到達性を確認します。

つまり、インターネット上の第三者ホストへ任意に送信する仕組みではなく、
「HTTPS リクエストを送信した元のグローバル IP アドレスに対して、指定ポートへ到達できるか」を確認するための限定的な疎通確認です。

`02_vpnSetup.sh` の実行中に、以下のようなエラーで停止する場合があります。

```bash
ERROR: UDP port forwarding validation failed
```

これは、**VPN サーバ用に指定した UDP ポートへ外部から正しく到達できない** 場合に表示されます。  
多くの場合、MSL Setup 自体の不具合ではなく、**ルータ設定・回線仕様・ネットワーク経路** の問題です。

### 確認項目

1. **ルータのポートフォワード設定を確認する**
   - 正しいポート番号と転送先 IP は、`01_networkSetup.sh` 実行完了時のコンソールログに表示されます
   - 設定した UDP ポートが、Pritunl VM の mainlan 側 IP に向いていることを確認してください

2. **01_networkSetup.sh のログが残っていない場合**
   - `00_configNetwork.sh` を実行すると参照モードで開き、適用中の設定（UDP ポートと Pritunl の mainlan 側 IP）を確認できます。アンインストールは不要です

```bash
./00_configNetwork.sh jp
```

3. **ポート番号を変更して最初からやり直したい場合**
   - `00_configNetwork.sh` から再実行してください

```bash
./99_uninstall.sh jp
./00_configNetwork.sh jp
```

4. **ポートフォワード設定は正しいはずなのに失敗する場合**
   - ルータが別セグメント先 IP へのポートフォワードに対応していない可能性があります
   - Proxmox がルータ直下にいない場合、途中経路で転送できない構成もあります
   - IPoE / MAP-E / DS-Lite / ND Proxy などの環境では、使用できるポートに制限がある場合があります

5. **修正後の再実行**
   - 修正後に再度以下を実行してください

```bash
./02_vpnSetup.sh jp
```

### VPN サーバが不要な場合

VPN サーバーを削除するには、以下を実行してください（確認があります。フェーズ 1 のネットワークは残ります）。

```bash
./02_vpnSetup.sh jp --destroy
```

### ルータ設定は後で行うため、このチェックを一時的にスキップしたい場合

以下のファイルを配置してから、再度 `02_vpnSetup.sh` を実行してください。

```bash
touch /root/demo
./02_vpnSetup.sh jp
```

### 補足

このチェックで失敗した場合でも、**VM 自体はデプロイ済みで起動したまま** になっていることがあります。  
必要に応じて、以下のような確認が可能です。

```bash
ssh root@<Pritunl-VM-IP>
ping <GW IP Adress>
```