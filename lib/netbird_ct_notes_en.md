# MSL Setup: NetBird Server

- Created: @DATE@
- Created by: MSL Setup
- Operation guide (users, updates, backup, settings not to change): @GUIDE_URL@ (chapter 5)

These notes hold the values of this CT. The initial credentials are recorded only here.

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
@OWNER_CHANGE_NOTE@
   - On the "Get started with NetBird" screen shown the first time, choose "Skip to Dashboard" at the bottom.

## Access

- Admin URL: https://admin.@NB_DOMAIN@:@NB_TCP_PORT@/
  - From outside: connect the NetBird app with an account in MSL admins, then open the URL.
  - From MainLAN: open it directly.
- Management URL for the NetBird app: https://@NB_DOMAIN@:@NB_TCP_PORT@

## Certificate

@CERT_NOTE@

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
  - MSL Admin LAN: @ML_CIDR@ (MSL admins, Masquerade ON)
  - MSL All Tenants: @PJALL_CIDR@ (MSL admins)
  - MSL tenant-XX (MSL tenant-XX-users)
@TENANTS@
- DNS: nameserver group MSL DNS (@VPN_DNS_IP@)
- Admin sources (Nginx): private networks except the router @ML_GW@, plus the LAN IPv6 prefix. Additions: /etc/nginx/msl-netbird-admins.conf
