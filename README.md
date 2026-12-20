# Multiverse Secure Lab (MSL) Setup for Proxmox by Zelogx™

[![GitHub Discussions](https://img.shields.io/badge/GitHub-Discussions-181717?logo=github)](https://github.com/zelogx/msl-setup/discussions)
[![GitHub Wiki](https://img.shields.io/badge/GitHub-Wiki-red)](https://github.com/zelogx/msl-setup/wiki/)
[![Official Site](https://img.shields.io/badge/Official-Site-blue)](https://www.zelogx.com)
[![Release Notes](https://img.shields.io/badge/Release-notes-green)](https://www.zelogx.com/documents/release-notes/)


Zelogx™ MSL Setup (Multiverse Secure Lab Setup) is a setup tool that makes Proxmox multi-tenant (The Multi-tenant Enabler).

- It creates isolated networks for each project or team, on anything from a single Proxmox node to a multi-node cluster. Since v2.0, isolated networks can also span nodes through VXLAN.
- It configures Proxmox SDN and the firewall automatically, turning a plain hypervisor into a collection of multi-tenant-ready virtual spaces.
- It attaches a dedicated VPN to each tenant, so users can securely access their project subnet from anywhere.
- **Since v2.2.0, you can choose NetBird (WireGuard-based ZTNA) as the VPN server.**
  - Only one TCP port and one UDP port need to be opened on the router, no matter how many projects you have.
  - It also works over IPv6 on connections where IPv4 port forwarding is not possible, such as DS-Lite (clients need IPv6 too).
  - The management API is not exposed to the Internet, and the access path for administrators is set up automatically.
  - Certificates (Let's Encrypt) are obtained and renewed automatically (with DuckDNS / Cloudflare).
  - The existing Pritunl option (OpenVPN / WireGuard, with GUI management and MFA) is still available.

It minimizes operational overhead while keeping robustness enforced by mechanisms rather than manual discipline.

> [日本語版はこちら (README_jp.md)](./README_jp.md) <BR>
> Official Web Site is [here](https://www.zelogx.com)

© 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks of the Zelogx Project. All other marks are property of their respective owners.

## 1. Overview

This project builds **completely isolated development environments per project** at Layer 2, accessible securely via VPN.\
It's a blueprint for **low-cost distributed development**, offshore projects, or private team labs.

For the architecture background, design rationale, and engineering principles behind MSL Setup, see [ARCHITECTURE_AND_DESIGN_PRINCIPLES.md](./ARCHITECTURE_AND_DESIGN_PRINCIPLES.md).

Note:  
The following repository contains the **manual setup procedure** corresponding to this setup script.

[MSL Setup Basic](https://github.com/zelogx/proxmox-msl-setup-basic/blob/main/build-instructions.md)

See below for architecture diagram.
With this architecture, VMs/CTs on any node in the cluster can access the same isolated project network, and workloads running on different nodes behave as if they were connected on a single host.  
Even if a node failure occurs, communication can continue through gateway failover.

![Zelogx MSL Setup Network Overview](docs/assets/zelogx-MSL-Setup-cluster2.svg)

<section id="quickstart">

## 2. Quickstart
> Please see [**Environmental Integrity & System Impact Report**](https://github.com/zelogx/msl-setup/wiki/Environmental-Integrity-&-System-Impact-Report) if you hesitate to run.<BR>
> The interactive installer detects overlapping networks and prevents you from selecting addresses that conflict with existing networks inside Proxmox.<BR>
> Please refer to [**Step-by-Step Install instruction**](https://github.com/zelogx/msl-setup/wiki/I-Tried-Installing-a-Multi%E2%80%90Tenant-Enabler-on-My-Home-PVE-%E2%80%93-Installation) also for detail installation steps.


``` bash
# In Corporate edition,
apt install -y unzip
unzip msl-setup-pro-x.x.x_corporate.zip    # change x to correct version number
cd msl-setup

# In MSL Setup (Personal Edition),
apt install -y git
git clone https://github.com/zelogx/msl-setup.git
cd msl-setup

# Phase 0: TUI Network Auto Configuration (VPN server type + Check existing network + Automatic network config)
./00_configNetwork.sh en  # Language: en|jp (default en)

# Phase 1: Network Setup (check config + SDN setup)
./01_networkSetup.sh en   # Language: en|jp (default en)
./01_networkSetup.sh en --restore   # Restore SDN/network config to backup state

# Phase 2: VPN Setup (Pritunl VM or NetBird CT deployment + configuration)
# For NetBird, do the preparation in the Wiki first (DuckDNS or your own domain; see 3.2)
./02_vpnSetup.sh en       # Language: en|jp (default en)
```
> [!NOTE]
> About `02_vpnSetup.sh`
>
> * The VPN server (the Pritunl VM or the NetBird CT) provides remote access to VMs within each tenant. If you prefer to establish access using a different method (such as Tailscale), you can skip running this script. In that case, you are responsible for implementing appropriate security measures for the tenant and MainLAN environment separately.
> * The VM / CT of the VPN server is not automatically registered as an HA resource upon completion of the installation. If you need to manage it with Proxmox HA in a clustered environment, configure Proxmox HA separately.
> * To verify the reachability of the VPN ports (UDP for Pritunl, TCP and UDP for NetBird), an HTTPS request is sent to the public probe API provided by MSL Setup. This is intended to detect during installation whether the VPN server is externally unreachable due to router port forwarding settings or the characteristics of the network connection.
> * The only data sent to the probe is the port number to be checked. Only the source public IP address and its port number are retained in the logs.
> * The probe operates by returning packets (or connecting) only to the global IP address from which the probe request originated. It does not provide any mechanism for sending packets to an arbitrary third-party IP address.
> * The public probe API is operated on a host located in Japan.
> * The NetBird edition also uses DuckDNS or Cloudflare (DNS records) and Let's Encrypt (certificates).
> * `./02_vpnSetup.sh en --destroy` removes only the VPN server made by this script (after a confirmation). The network made by Phase 1 stays. Run `./02_vpnSetup.sh` to create it again.
> * NetBird edition: re-running `./02_vpnSetup.sh` (or `--destroy`) saves the NetBird data (users and devices) to `nb_data_backup/` first, and the next run restores it when the settings are the same. `./02_vpnSetup.sh en --no-restore` creates a new server without it. See chapter 5 of the Operation guide.


```bash
# Phase 3 (Pro Corporate only): RBAC Self-Care Portal Setup
./0301_setupSelfCarePortal.sh en   # Language: en|jp (default en)

# (Optional) Uninstall MSL setup completely
./99_uninstall.sh en   # Language: en|jp (default en)
# Stop the VMs / CTs in the tenants (vnetpjXX) first (see Known Issues)
# This will:
#   1. Delete RBAC settings (Corporate edition only; calls 0301_setupSelfCarePortal.sh --restore)
#   2. Destroy the VPN server (calls 0201_createPritunlVM.sh --destroy or 0211_createNetBirdCT.sh --destroy)
#   3. Restore cluster configuration (calls 0103_clusterSetup.sh --restore)
#   4. Restore network configuration to backup state (calls 0102_setupNetwork.sh --restore)
#   Your hook /etc/pve/mslsetup/msl-gw-hook.local.sh is kept (see 3.5)
#   NetBird edition: the saved data and certificate (nb_data_backup/ and nb_cert_backup/, they contain secrets) are kept, too
#   If you do not reinstall, delete them with the commands shown at the end

# (Optional) Cluster operation commands
# No action is required if the Proxmox cluster was already enabled during the initial setup in v2.0 or later.
# Run `add-node` when adding a new node to the cluster
mslcm enable-cluster        # Promote MSL Setup to a cluster-enabled configuration
mslcm disable-cluster       # Revert MSL Setup to a single-node configuration
mslcm add-node <IP address> # Add a node to the MSL Setup cluster configuration
mslcm del-node <IP address> # Remove a node from the MSL Setup cluster configuration

# (Optional) Tenant DHCP deployment command
# Proxmox SDN (VXLAN zone) does not yet support DHCP,
# so msldhcp deploys a dedicated DHCP CT for each tenant (vnetpjXX).
# This is only required when using guest VM/CT images that do not assume static IP assignment,
# such as VulnHub images.
# Nothing is installed for tenants that do not need DHCP.
msldhcp                     # Interactive mode: select a tenant (VNet) and VMID to create a DHCP CT.
msldhcp --vmid <VMID> --vnet <VNetName>  # Run non-interactively with explicit arguments.

# (NetBird edition) Maintenance of the NetBird server
# Installed by 02_vpnSetup.sh on the node where it created the NetBird CT.
# See chapter 5 of the Operation guide.
mslnb status                # State: versions, certificates, the last daily check, the access guard, the disk
mslnb update                # Update the OS, the NetBird images and certbot (snapshot; rolled back on failure)
mslnb country add PH        # Allow connections from another country (the country of the host's time zone is allowed by 02)
mslnb unban <IP>            # Lift the ban of a source that failed the login too often
```

> [!NOTE]
> **Additional Notes on `msldhcp`:**
>
> * This applies only to VNets that are both in a VXLAN zone and named `vnetpj*`. The DHCP range is automatically configured when `0102_setupNetwork.sh` is executed, so no additional configuration is normally required.
> * The DHCP allocation range can be viewed and modified under `Datacenter > SDN > VNets > (Target VNet) > Subnets > DHCP Ranges`.
>   By default, the available address range within the subnet is assigned, excluding two addresses: the gateway address (the last address) and the address immediately preceding it, which is reserved for the DHCP server CT.
>   For example, for `172.19.16.0/24`, the DHCP range is `172.19.16.1-172.19.16.252`, `.253` is reserved for the DHCP server CT, and `.254` is reserved for the gateway.
> * If multiple CT rootfs/template storage locations are available, you will be prompted to select one interactively.
> * No debug user is created. To inspect the contents of the CT, use `pct exec <VMID> -- bash`.

</section>

---

## 3. Get started

All open-source components --- reproducible setup from scratch.

### 3.1. Requirements

- Proxmox VE 9.0+ host(s)
- Internet router (for port forwarding VPN traffic)
- Packages `jq` and `python3-urwid` (installed automatically by `00_configNetwork.sh` if missing)
- NetBird edition only: a domain (DuckDNS or your own), and a TCP port and a UDP port of the NetBird CT reachable from the Internet (IPv4 port forwarding, or IPv6 on lines such as DS-Lite)

### 3.2. Choosing a VPN server

Choose Pritunl or NetBird in `00_configNetwork.sh`. To change it later, uninstall and start again.

| | Pritunl edition | NetBird edition |
|---|---|---|
| Connection | VPN (OpenVPN / WireGuard) | ZTNA (WireGuard-based) |
| Ports to forward on the router | UDP × projects × 2 | 1 TCP + 1 UDP |
| Static routes on the router | `PJALL_CIDR` and `VPN_POOL` | `PJALL_CIDR` only |
| DS-Lite etc. (no IPv4 port forwarding) | Not supported | Works over IPv6 (clients need IPv6 too) |
| Domain and certificate | Not needed | A domain is required (with DuckDNS or Cloudflare, the certificate is issued and renewed automatically) |
| Remote access for administrators | Set it up yourself | Set up automatically (the management API is not exposed to the Internet) |

- Fewer preparations, or you want OpenVPN → Pritunl edition
- A DS-Lite line, fewer ports, or remote access for administrators included → NetBird edition

See the [Wiki](https://github.com/zelogx/msl-setup/wiki/Choosing-a-VPN-Server:-Pritunl-vs-NetBird) for a detailed comparison.
The values to set on the router (port forwarding and static routes) are shown at the end of `01_networkSetup.sh` and `02_vpnSetup.sh`.

#### Before choosing NetBird

NetBird requires a domain name (if you do not have one, you can get one for free with DuckDNS).
Prepare one of the following before running `02_vpnSetup.sh`.

| Your situation | Method | Server certificate |
|---|---|---|
| You do not have a domain | DuckDNS (free) | Issued and renewed automatically |
| Your own domain is managed at Cloudflare | Cloudflare | Issued and renewed automatically |
| Your own domain is managed elsewhere | Manual | Obtained and renewed by you |

→ [NetBird Prerequisites (detailed steps)](https://github.com/zelogx/msl-setup/wiki/NetBird-Prerequisites)

### 3.3. Upgrade

Direct upgrade from v1.x is not supported.
To install v2.x, uninstall v1.x first by running `./99_uninstall.sh`, then proceed with the v2.x installation.

If v2.1.4 or earlier is installed, run `./01_networkSetup.sh --restore` (or `./99_uninstall.sh`) **with that version** before using this version.
This version restores with the settings saved at install (`sdn_backup/.env`), which older versions do not save, so `00_configNetwork.sh` and `01_networkSetup.sh` stop with an error on an installation made by an older version.

**Updating from v2.2.0 or later**: replace the files in the directory you installed from. The settings saved at install (`.env`, `sdn_backup/`, and so on) are in that directory, so do not install from a new one. Check the release notes for what to run after that; an installation that works does not need to be set up again.

```bash
# Personal edition (git clone)
cd msl-setup && git pull

# zip file: extract it over the directory msl-setup
# (v2.2.3 and earlier made a directory with the version in its name. Rename it once:)
mv msl-setup-pro-2.2.x_corporate msl-setup    # only if your directory has such a name
unzip -o msl-setup-pro-x.x.x_corporate.zip
```

`cat VERSION` and the first lines of the scripts show the version of the files.

**Do not do this with v2.1.4 or earlier installed**: it overwrites the old `99_uninstall.sh`, which you need first.

To upgrade from v2.0.0 – v2.1.4 and keep the NICs of your tenant VMs / CTs, use the MSL migration helper `mslmigrate` (beta). It also shows which of your own firewall rules are missing after the upgrade. Follow [Upgrading from an Older Version](https://github.com/zelogx/msl-setup/wiki/Upgrading-from-an-Older-Version-%28MSL-Migration-Helper-beta%29) in the Wiki, and do not update the files of the old version before it is uninstalled.

### 3.4. Network addresses

MSL Setup proposes the network addresses automatically and rejects values that overlap with existing networks. It cannot detect every existing network (for example, an IP set inside a stopped VM), so make sure that the proposed addresses do not overlap with existing networks.
For the meaning of each item and the AUTO / CUSTOM modes, see [Network Addresses (00_configNetwork.sh)](https://github.com/zelogx/msl-setup/wiki/Network-Addresses-%2800_configNetwork.sh%29) in the Wiki.

### 3.5. Extension point: user gateway hook (`msl-gw-hook.local.sh`)

You can add your own commands when the gateways are attached or detached (for example, a route to a network behind a VM in a tenant) by editing `/etc/pve/mslsetup/msl-gw-hook.local.sh` (kept on uninstall).
See [Extension Point: User Hook](https://github.com/zelogx/msl-setup/wiki/Extension-Point:-User-Hook-%28msl%E2%80%90gw%E2%80%90hook.local.sh%29) in the Wiki for details.

## 4. Known Issues

- **Network diagram theme behavior**  
    The color scheme of SVG-based network diagrams does **not** follow the Proxmox GUI theme (Light/Dark).  
    Instead, it respects the OS / browser `prefers-color-scheme` setting.  
    As a result, when your OS or browser is set to light mode, the diagram may appear with light-theme colors even if the Proxmox GUI is using the dark theme (and vice versa).

- **The firewall rule table in the network diagram may differ from the actual rules**  
    The diagram always shows the DNS allow rules for `DNS_IP1`, even when it is a public IP address (MSL Setup adds them only for DNS servers with a private IP address), and does not show the rules for `DNS_IP2`. Check the actual rules in Datacenter → Firewall of the Proxmox GUI.

- **Firewall rules whose comment starts with `MSLSetup` are managed by MSL Setup**  
    MSL Setup identifies the Datacenter firewall rules it created by their comment, and deletes them on re-run, restore, and uninstall.  
    Do not edit the comment of these rules, and do not use comments starting with `MSLSetup` for your own rules. A renamed rule will not be removed by MSL Setup, and your own rule with a matching comment may be deleted.

- **Re-run, restore, and uninstall set the firewall options back to their values before MSL Setup**  
    On the first run, MSL Setup backs up the Datacenter / host firewall options as they were before MSL Setup, and the settings (`.env`) used for the install. Every re-run of `01_networkSetup.sh`, `01_networkSetup.sh --restore`, and `99_uninstall.sh` first restores that state: the SDN objects that MSL Setup creates are deleted (zones `vpndmz` / `devpjNN`, VNets `vpndmzvn` / `vnetpjNN` and their subnets, IPSets `devpjs` / `mainlan` / `vpn_guest_pool` / `all_private_ip` / `vxlan_peers`), and the Datacenter / host firewall options are set back to the backed-up values. The objects are removed with the settings saved at install, so editing `.env` afterwards does not change what is removed. If the firewall options cannot be set back, a warning is shown and the rest continues; set them in the Proxmox GUI if needed.  
    Zones, VNets, subnets, and IPSets with other names are kept. Do not use the names above for your own objects. If you change the Datacenter / host firewall options while MSL Setup is installed, set them again after a re-run or restore. The backup is deleted after a successful restore / uninstall, and the next run takes a new one.

- **Stop the VMs / CTs in the tenants before restore and uninstall**  
    If `01_networkSetup.sh --restore` or `99_uninstall.sh` is run while VMs / CTs connected to a tenant (`vnetpjNN`) are running, the bridge and the gateway address of that tenant remain on the host, and `00_configNetwork.sh` then reports an overlap with an existing network. Stop those VMs / CTs first. If it has already happened, stop them and run `ifreload -a` on the node. `mslmigrate export` (see 3.3) also stops them for an upgrade.

- **Error when recreating a Pritunl VM (Pritunl edition)**
   When reinstalling after manually detaching a disk from the VM, an orphan volume may remain (the workaround is now shown in the error message).

## 5. Why This Design Still Matters

Public clouds deliver global scale and strong SLAs — no argument there.
But when the goal is controlled, secure, and cost-efficient team development, a well-designed on-prem environment still has a place.

This architecture proves that small software teams, SaaS startups, and serious home-lab engineers can build isolated, compliant, production-grade development labs without burning money or giving up autonomy.

Security, performance, and independence don’t have to be trade-offs.
They can coexist — by design.

---


## 6. Troubleshooting: UDP port forwarding validation failed (Pritunl edition)

If the port forwarding check of the NetBird edition fails, follow the message shown (the forwarding to check, and what to do with CGNAT or a router behind another router).

During `02_vpnSetup.sh`, you may encounter an error such as:

```bash
ERROR: UDP port forwarding validation failed
```
This check sends an HTTPS request to the public probe API used by MSL Setup and verifies reachability to the specified VPN UDP ports by having the probe return UDP packets only to the source global IP address of that request.

In other words, this is not a mechanism that can send packets arbitrarily to third-party hosts on the Internet.  
It is a limited connectivity check designed only to confirm whether the specified ports are reachable at the source global IP address that sent the HTTPS request.

This means that the specified UDP ports for the VPN server could not be reached from outside.  
In most cases, this is **not** an MSL Setup bug. It is usually caused by **router settings, ISP/network restrictions, or network path issues**.

### Checklist

1. **Verify the router port forwarding settings**
   - The expected UDP ports and destination IP are shown at the end of `01_networkSetup.sh`
   - Make sure the configured UDP ports are forwarded to the mainlan-side IP of the Pritunl VM

2. **If the `01_networkSetup.sh` console log is no longer available**
   - Run `00_configNetwork.sh`: it opens in the read-only mode and shows the applied settings (the UDP ports and the Pritunl mainlan-side IP). No uninstall is needed

```bash
./00_configNetwork.sh
```

3. **If you want to change the port numbers and restart from scratch**
   - Re-run from `00_configNetwork.sh`

```bash
./99_uninstall.sh
./00_configNetwork.sh
```

4. **If the port forwarding settings look correct but it still fails**
   - Your router may not support forwarding to an IP in another network segment
   - If Proxmox is not directly connected under the router, forwarding may fail depending on the topology
   - Some Internet environments such as IPoE / MAP-E / DS-Lite / ND Proxy may restrict available ports

5. **Re-run after fixing the issue**
   - After making corrections, run:

```bash
./02_vpnSetup.sh
```

### If you do not need the VPN server

To delete the VPN server (after a confirmation; the network made by Phase 1 stays):

```bash
./02_vpnSetup.sh en --destroy
```

### If you want to skip this validation temporarily

Create the following file, then run `02_vpnSetup.sh` again:

```bash
touch /root/demo
./02_vpnSetup.sh
```

### Notes

Even if this validation fails, the **VM itself may already be deployed and still running**.  
You can inspect it manually if needed:

```bash
ssh root@<Pritunl-VM-IP>
ping <GW IP Address>
```

### Security & Design Choices (FAQ)

For the VXLAN gateway failover, VM hopping prevention, and why Proxmox API tokens are not used, see [Security and Design Choices (FAQ)](https://github.com/zelogx/msl-setup/wiki/Security-and-Design-Choices-%28FAQ%29) in the Wiki.
