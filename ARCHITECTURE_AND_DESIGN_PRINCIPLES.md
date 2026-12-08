# ARCHITECTURE AND DESIGN PRINCIPLES

## What You Get
### Engineer’s Perspective

On a single Proxmox VE server or across a Proxmox cluster:

- Fully isolated Layer 2 project networks with dedicated VPN-secured access.
- Safe remote exposure of each project environment to teammates without putting your existing corporate or home LAN at risk.
- A zero-trust design in which no traffic other than VPN tunnels and DNS queries traverses the existing LAN (this applies to traffic from tenant users; for the administrator path in the NetBird edition, see [Administrator Path (NetBird)](#administrator-path-netbird)).
- A choice of VPN server: Pritunl or NetBird (since v2.2.0).
- With Pritunl: automated VPN client provisioning, including user assignment, client certificate generation, and user management through the Pritunl GUI.
- With Pritunl: per-project VPN server control from the GUI, with support for both OpenVPN and WireGuard.
- With NetBird: invite a user and assign a tenant group, and that user can reach only that tenant. The router needs only one TCP port and one UDP port, regardless of the number of projects.
- No enterprise-grade network equipment supporting VLAN, ECMP, or BGP is required.
- **Corporate Edition only:** A self-care portal that enables project members, including VPN users, to manage VMs, snapshots, and backups within their own project network without administrator assistance.

### Manager's Perspective

- Grant access **only to what each partner/freelancer needs**, preventing cross-project leaks by design.
- Build a **private development cloud** for small/mid-size software firms or startups.
- Scalable from a single Proxmox node to a multi-node cluster, allowing low-cost adoption first and expansion later as needed.
- Safer, faster, and cheaper than giving developers full cloud freedom.
- Entirely open-source — all you need is **one small server (even a NUC)** and \~¥1,000/month for electricity.
- No vendor lock-in, no subscription required.

> Enterprise-grade solutions with similar capabilities are typically positioned at a significantly higher cost range.\
> This achieves the same goal for (almost) zero cost.

## Motivation

### The Problem: The "Flat Network" Trap in Proxmox

When I needed to share my Proxmox development environment with team members over VPN, I ran into a familiar set of problems:

- **Visibility vs. Privacy**: A typical VPN setup tends to expose too much. I wanted each team member to see their own project VMs, but not my personal lab, other clients' environments, or the host infrastructure.
- **Management Overhead**: Manually issuing, revoking, and organizing VPN profiles for multiple users across multiple projects does not scale. It’s tedious and error-prone.
- **The Isolation Gap**: Proxmox is powerful, but achieving true L2 isolation between “tenants” while still keeping VPN access simple usually means hand-rolling SDN + firewall rules. Repeating that setup reliably is hard.

### The Solution: Building the "Multiverse"

I went looking for a tool that could:

- Spin up a secure, isolated "bubble" (a tenant) per project
- Attach a dedicated VPN gateway to that bubble
- Handle the boilerplate around VPN profile management

I couldn’t find it.

So I built **Zelogx MSL Setup**.

Zelogx turns Proxmox VE into a multi-tenant lab platform.
From a single node to a cluster, it enables isolated project networks that can scale seamlessly across multiple hosts while maintaining strict tenant isolation.
It’s aimed at engineers who need to give secure, isolated access to specific resources without exposing the rest of their infrastructure.

## Architecture Benefits

### High Availability, Scalability, and Maintainability
- With floating VTEP, even if the node hosting the VXLAN gateway fails, the gateway can be automatically taken over by another node.
- The VPN gateway (Pritunl VM / NetBird CT) can also be configured for HA by combining shared storage with Proxmox HA as needed. However, client reconnection is required when a node failure occurs.
- With Proxmox HA, connectivity to isolated networks can be maintained even when a VM / CT fails over to another node.
- This makes it possible to achieve a configuration that is easier to operate continuously, even without dedicated enterprise-grade networking equipment.

## Engineering Principles

### Pre-configuration over Runtime Overhead

Zelogx MSL Setup is designed as a **pre-configuration tool**.

- **No MSL-specific long-running daemons**: All SDN objects, isolation rules, VPN gateways, and the related settings required in a cluster environment are provisioned up front.
- **Stable after setup**: Once the setup is complete, the configuration is applied directly to Proxmox. There is no separate Zelogx service whose failure would change the security characteristics of the isolated network.
- **Rely on existing components**: Runtime behavior is delegated to existing components such as Proxmox, Pritunl, NetBird, and keepalived, keeping the configuration simple and maintainable.

> Exception: `msldhcp` (optional, installed only for tenants that need DHCP) places a systemd path unit on the host that re-exports the tenant's DHCP settings when the Proxmox SDN configuration changes. It takes no part in tenant isolation; if it stops, only updates to the DHCP settings stop being propagated.

> Exception: In the NetBird edition, the CT runs timers (DuckDNS updates, maintenance of Cloudflare DNS records, and certificate renewal). They belong to the VPN gateway itself and take no part in the host's isolation settings. If they stop, isolation is unchanged; only name updates and certificate renewal stop.

### VPN Gateway (Pritunl VM / NetBird CT)

The VPN server type, Pritunl or NetBird, is chosen in `00_configNetwork.sh`.

- Both VPN gateways sit in the same position: `PT_IG_IP` on the MainLAN side and `PT_EG_IP` on the vpndmzvn side.
- The Proxmox side (SDN, firewall, and the return route to `VPN_POOL`) is the same for both types. Only the inside of the VPN gateway and the ports opened on the router differ.
- Traffic to tenants is not NATed (pure routing). A tenant VM sees the user's VPN address as the source.

| Item | Pritunl | NetBird |
| --- | --- | --- |
| Form | VM | CT |
| Unit per project | Server and Organization | Group, Network, and Policy |
| Ports opened on the router | 2 UDP ports per project | 1 TCP port and 1 UDP port |
| User onboarding | Profiles distributed from the GUI | Invitation; users set their own password and log in |
| Admin UI | Pritunl web UI | NetBird dashboard, not exposed to the internet |

### Pritunl Automation (VPN Provisioning)

The VPN side is fully automated, without any web UI automation.

During the VPN setup phase, MSL Setup:

1. Boots the Pritunl VM via cloud-init.
2. Waits for the Pritunl service to become ready.
3. Registers the required **Servers** (OpenVPN / WireGuard, one per project) directly in Pritunl's MongoDB, using a helper that runs inside the VM.
4. Uses the Pritunl HTTP API (logged in with the initial administrator account) to:
   - Create **Organizations** for projects.
   - **Attach Organizations to Servers**
   - **Start** the configured Servers

No web UI automation is involved.

From the Proxmox host’s perspective, the Pritunl VM is treated as a black box VPN gateway:
- Proxmox SDN and nftables handle routing and isolation.
- Pritunl’s own API is used only inside that VM to define tunnel endpoints and access control.

### NetBird Automation (VPN Provisioning)

The NetBird edition is also automated without any web UI automation.

During the VPN setup phase, MSL Setup:

1. Creates the CT and checks that the router's port forwarding reaches it.
2. Registers the name with DuckDNS or Cloudflare and tests certificate issuance (dry run).
3. Builds a self-hosted NetBird server with the official script, adjusts its configuration, and starts it.
4. Uses the API to create groups, networks, policies, and posture checks (the token used for initialization is revoked when done).
5. Obtains a Let's Encrypt certificate and configures Nginx.
6. Registers the CT itself as the routing peer.

From the Proxmox host’s perspective, the NetBird CT is treated as a black box VPN gateway, just like the Pritunl VM.

Only client connections (gRPC and relay), login, and invitation acceptance are exposed to the internet. The dashboard and the management API are available only from the LAN and to administrators connected through NetBird.

### Tenant Isolation Layers (NetBird)

In the NetBird edition, tenant isolation is enforced by four layers:

1. Route distribution: a user's device never receives routes to other tenants.
2. WireGuard AllowedIPs on the client: addresses of other tenants do not enter the tunnel.
3. Forwarding rules on the routing peer, and blocking of access to the CT itself: this is the actual boundary against a modified client.
4. The Proxmox firewall: the final boundary, shared with the Pritunl edition.

Layers 1 and 2 work on the user's device. Layers 3 and 4 cannot be changed by the user.

### Administrator Path (NetBird)

- Administrators are limited to the `MSL admins` group.
- Administrators outside reach MainLAN and the tenants through NetBird. When they are inside the LAN, a posture check withholds those routes, so they use the LAN routes.
- Only traffic to MainLAN is masqueraded (MainLAN devices see `PT_IG_IP` as the source). Source tracking is meant for tenant users' traffic, so administrator traffic is out of its scope. Administrators can be identified through NetBird policies and the dashboard logs. As a result, no static route for `VPN_POOL` is needed on the router.
- Traffic to tenants stays purely routed, even for administrators.
- In the Pritunl edition, VPN clients are not routed to MainLAN.

## Comparison: Alternatives for personal / small office Proxmox multi-tenant setups

Several approaches exist for building multi-tenant environments on Proxmox.
The following table summarizes the practical differences.

| Method                 | Learning Curve | Network Isolation | Automation      | Individual-Friendly |
| ---------------------- | -------------- | ----------------- | --------------- | ------------------- |
| RBAC + Resource Pools  | **Medium**     | None              | GUI only        | Limited             |
| SDN + OPNsense         | **Very High**  | Strong            | Manual setup    | Partial             |
| **MSL Setup Basic**    | **Low**        | Strong            | Manual (Guided) setup | Excellent          |
| **MSL Setup Personal** | **Extremely Low** | Strong            | Fully automated | Excellent           |

For a deeper explanation of each approach, see the [Proxmox Multi-tenant Guide](https://github.com/zelogx/msl-setup/wiki/Proxmox-Multi%E2%80%90tenant-Guide).

## Target Audience

- “We already let our developers freely spin up AWS instances and build fast, distributed development environments. Costs and security? Well… when someone asks about that, management at a small software house just looks over at the person in charge for help.”
- “I already have my own development/lab environment at home, so I spin up VMs there and develop aggressively. Other team members? I assume they’re each figuring things out in their own way.”  
  Environments like this often lack any consistent security policy or operational control.
- “These days I use WSL and run Linux VMs on my Windows PC. Security if I lose my PC? BitLocker should take care of it… probably.”  
  Everyone develops in different environments, and integration testing ends up taking much longer than it should.
- “Even in large enterprises, sure. The servers are in a server room with strict physical access control. Basically, no personal data is stored in the development environment. We also have NDAs with everyone, of course. And naturally, access is only allowed through VDI. But the root password is the same on every VM. And they’re all on the same segment, so if someone really wanted to log into another VM… they probably could.”  
  Organizations like this still tolerate multiple project VMs sharing the same flat network.
- “Likewise in large enterprises, each project that needs it has its own VPN. If someone can log into one VM, could they get into others too? I haven’t checked, but I don’t think so. We’ve never had that kind of incident so far. Plus, we conduct security training twice a year.”  
  In organizations like this, security still depends more on habit and trust than on enforced mechanisms.

MSL Setup addresses these issues by introducing per-project isolation, dedicated VPN access, and built-in structural guardrails on top of Proxmox.

