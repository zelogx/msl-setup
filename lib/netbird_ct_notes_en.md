# MSL Setup: NetBird Server

- Created: @DATE@
- Created by: MSL Setup

These notes also serve as the operations guide. The initial credentials are recorded only here.

## First Steps

1. Log in to the CT over SSH and change the password.
   - Command: `ssh msladmin@@PT_IG_IP@` (from MainLAN only)
   - Initial password: `@ADMIN_PASSWORD@`
   - **You will be asked to change the password at first login. Change it, then log in again.**
   - root login is disabled. Use sudo for administrative tasks.
2. Log in to the NetBird dashboard and change the password.
   - URL: see "Admin URL" in the next section
   - Account: owner (@OWNER_EMAIL@)
   - Initial password: `@OWNER_PASSWORD@`
   - **Change the password after logging in.**
   - On the "Get started with NetBird" screen shown the first time, choose "Skip to Dashboard" at the bottom.

## Admin Access to the NetBird Dashboard

- Admin URL: https://admin.@NB_DOMAIN@:@NB_TCP_PORT@/
  - From outside: connect the NetBird app with an account in MSL admins, then open the URL.
    - The NetBird DNS zone @NB_DOMAIN@ resolves admin.@NB_DOMAIN@ to @PT_IG_IP@.
  - From MainLAN: open it directly.
  - From anywhere else, an information page is shown.
- Notes
  - Do not use https://@NB_DOMAIN@:@NB_TCP_PORT@/ as the dashboard (the browser will ask for permission to access the local network).
  - Do not add MSL admins to "Disable DNS management for these groups" under Settings > DNS (the name resolution above would stop working).
- Management URL for the NetBird app: https://@NB_DOMAIN@:@NB_TCP_PORT@
- After the server is rebuilt with 02_vpnSetup.sh, an existing profile in the app may fail once after login. If so, press Connect again.

## Managing VPN Users

- Registering a VPN user
  1. Invite the user from Users > Invite User (role: User, groups: none).
  2. Send the invite link **only to that person, through a secure channel**.
     - **Anyone who obtains the link can accept it.**
     - Send it by direct message or email to the person. Do not use shared channels.
     - Browser features that send visited URLs to an outside service (such as Chrome's "Make searches and browsing better") may also expose it.
  3. The user opens the link and sets a password. Pressing "Go to login" shows where to get the app and the Management URL. The user logs in to the app with the same account.
  4. Once the user confirms (through the same secure channel) that the password is set, add the group MSL tenant-XX-users.
     - The user can reach that tenant as soon as the group is added.
     - If the invite shows as accepted but the user says they have not set a password, a third party may have accepted it. Block that user and invite again.
- Adding an administrator
  - Add the user to the group MSL admins. They can then reach MainLAN, all tenants and the admin dashboard from outside.
- Revoking access
  - Users: remove them from the group, or block or delete them.
  - Machines: delete the peer.
- Registering machines such as servers (**not recommended**)
  - Peers registered with a setup key cannot be stopped per user. People's devices should connect with their own accounts.
  - Only for machines that no one logs in to (such as servers), use a setup key with these settings:
    - One-off
    - Short expiration
    - Auto-assigned groups: MSL tenant-XX-users

## Settings Not to Change (isolation and access control depend on them)

- **Do not delete or rename** anything whose name starts with MSL or msl.
  - This covers: groups, Networks and resources, policies, posture checks, nameserver groups, the DNS zone @NB_DOMAIN@, and setup keys
  - The same applies to the peer netbird-msl (this CT).
  - Everything else (the group All, the policy Default, etc.) is NetBird's default.
- Do not enable the policy Default (all peers would be able to reach each other).
- Do not turn on Masquerade for the tenant Networks (MSL All Tenants, MSL tenant-XX).
- Do not remove the owner from MSL admins.

## Updating (run as msladmin)

- OS, Docker, NetBird client
  - `sudo apt update && sudo apt full-upgrade`
  - Reboot the CT if prompted.
- NetBird server and dashboard
  - `cd /opt/netbird && sudo docker compose pull && sudo docker compose up -d`
  - **Do not use `down -v`. It deletes the data.**
  - After updating, run `sudo docker compose logs netbird-server | grep -E 'Exposed address|STUN'` and check that the port is @NB_TCP_PORT@ and that it shows `STUN: disabled`.
@CERT_NOTE@
- After every update, run `sudo msl-netbird-check` and confirm it finishes with 0 NG.

## Backup

- Back up this CT with vzdump.
- The backup contains NetBird data, encryption keys and TLS private keys. Do not take it outside.
- Re-running ./02_vpnSetup.sh rebuilds the CT, and all NetBird users and peers are lost.

## Key Files in the CT

- /opt/netbird: docker compose setup
- Nginx configuration
  - /etc/nginx/sites-available/netbird
  - /etc/nginx/snippets/msl-netbird-common.conf
  - /etc/nginx/msl-netbird-admins.conf (admin source addresses)
- /etc/msl-netbird: @CONF_NOTE@

## Network Configuration

- Domain: @NB_DOMAIN@
@DNS_NOTE@
  - Inbound IPv4: @IPV4_INBOUND@
- Ports
  - TCP @NB_TCP_PORT@: Nginx (management, signal, relay, login, dashboard)
  - UDP @NB_UDP_PORT@: WireGuard for the routing peer
- CT interfaces
  - eth0: @PT_IG_IP@ (MainLAN)
  - eth1: @PT_EG_IP@ (vpndmzvn)
- Network Range (VPN pool): @VPN_POOL@
- Networks
  - Routing peer: group MSL Routing Peers (= this CT)
  - Policy Default: disabled
  - MSL Admin LAN (@ML_CIDR@) and MSL All Tenants (@PJALL_CIDR@)
    - Available to MSL admins only.
    - Not usable from inside MainLAN (posture check MSL At MainLan).
  - MSL tenant-XX (resource MSL vnetpjXX)
    - Available to MSL tenant-XX-users only.
@TENANTS@
  - Masquerade
    - MSL Admin LAN: ON. On the MainLAN side, admin traffic appears to come from @PT_IG_IP@. Identify the admin in the NetBird dashboard. No static route on the router is needed.
    - Tenants: OFF (to keep the source IP)
- DNS: the nameserver group MSL DNS (@VPN_DNS_IP@) is distributed to MSL admins and tenant users.

## External Exposure (Nginx, private management plane)

- Admin sources (restricted by Nginx)
  - The admin dashboard and management API are reachable only from admin sources. Other sources see the information page, and the API does not respond.
  - Admin sources: private networks except the router @ML_GW@, plus the LAN IPv6 prefix
  - To change: add a line to /etc/nginx/msl-netbird-admins.conf (value 1 = allow, 0 = deny), then run:
    - `sudo nginx -t && sudo systemctl reload nginx && sudo msl-netbird-check`
