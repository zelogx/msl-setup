#!/usr/bin/env python3
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2026 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: nb_api_init.py
# Purpose: Initialize a new NetBird server through its API for MSL Setup:
#          the owner (with a setup-time PAT), the settings, the groups, the
#          DNS, the posture check, the networks, the policies and the setup
#          key of the routing peer; then check them and revoke the PAT.
#          Run in the NetBird CT by ct_install.sh (step api-init).
#
# Main functions/commands used:
#   - Api: HTTP client of http://127.0.0.1:8081 (urllib)
#   - setup_owner: POST /api/setup (create_pat) -> owner and PAT
#   - init_objects: settings (with the peer login expiration of 30 days,
#     REVIEW_NOTES F-49), Default policy, groups, DNS, posture check,
#     networks / resources / routers, policies, setup key
#   - verify: read everything again and check it
#   - revoke_pat: DELETE the PAT, then check that it answers 404
#
# Dependencies:
#   - python3 (standard library only)
#   - The NetBird server started with NB_SETUP_PAT_ENABLED=true and no user yet
#   - The .env of MSL Setup (VPN_POOL, ML_CIDR, PJALL_CIDR, PJxx_CIDR, NUM_PJ,
#     VPN_DNS_IP, PT_IG_IP)
#
# Usage:
#   python3 nb_api_init.py --env <.env> --conf-dir /etc/msl-netbird --email <owner e-mail>
#                          --domain <domain>
#
# Notes:
#   - The owner password, the PAT and the setup key are never printed. The
#     password and the setup key are written to <conf-dir> (root 0600); the
#     PAT stays in this process only and is revoked at the end (also on
#     failure). A failed revocation is a warning (the PAT expires in 1 day).
#   - The CT is created again when 02 runs again, so this runs only on a new
#     server: no idempotency handling.
#   - Requests and fields: NetBird plan, progress file "0-3" (2026-11-30).
#   - Restored data (REVIEW_NOTES F-56) skips this script: it keeps the
#     settings of the earlier server, the login expiration included (F-58;
#     no notice in v2.2.1, user decision 2026-12-13).
#   - DNS zone (REVIEW_NOTES F-32): the zone <domain> for the peers of MSL
#     admins with one record, admin.<domain> -> PT_IG_IP, so that the
#     dashboard and the API of admin.<domain> reach the CT through NetBird.
#     No record at the apex (NetBird does not override its own management
#     domain; the names without a record are resolved upstream).
################################################################################

import argparse
import ipaddress
import json
import os
import re
import secrets
import string
import sys
import urllib.error
import urllib.request

API = "http://127.0.0.1:8081"
OWNER_NAME = "MSL Admin"
PAT_NAME = "setup-token"
SETUP_KEY_NAME = "MSL routing peer"
PASSWORD_FILE = "owner.password"
SETUP_KEY_FILE = "routing-peer.setupkey"
# Read-only fields of the account settings (rejected by PUT)
READ_ONLY_SETTINGS = ("embedded_idp_enabled", "local_auth_disabled")

G_ADMINS = "MSL admins"
G_ROUTING = "MSL Routing Peers"
# The only network with masquerade (admins to the MainLAN. REVIEW_NOTES F-39)
ADMIN_LAN_NET = "MSL Admin LAN"
DNS_ZONE_NAME = "MSL admin dashboard"
DNS_RECORD_TTL = 300
# Peer login expiration (REVIEW_NOTES F-49, user decision 2026-12-13): the
# peers of people log in again after 30 days (NetBird default: 24 hours).
# The routing peer (setup key) is not affected.
PEER_LOGIN_EXPIRATION = 30 * 86400


class InitError(Exception):
    pass


def log(msg):
    print("[nb_api_init] " + msg, flush=True)


def tenant_ids(num_pj):
    return ["%02d" % i for i in range(1, num_pj + 1)]


def read_env(path):
    env = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            env[k.strip()] = v.strip().strip('"').strip("'")
    return env


def env_values(env):
    """The values used here, checked."""
    def cidr(key):
        try:
            return str(ipaddress.IPv4Network(env[key]))
        except (KeyError, ValueError):
            raise InitError("%s is missing or not a CIDR in the .env" % key)
    try:
        num_pj = int(env.get("NUM_PJ", ""))
    except ValueError:
        raise InitError("NUM_PJ is missing in the .env")
    if num_pj not in (2, 4, 8, 16):
        raise InitError("NUM_PJ must be 2, 4, 8 or 16")
    try:
        dns = str(ipaddress.IPv4Address(env.get("VPN_DNS_IP", "")))
    except ValueError:
        raise InitError("VPN_DNS_IP is missing or not an IPv4 address in the .env")
    try:
        pt_ig_ip = str(ipaddress.IPv4Address(env.get("PT_IG_IP", "")))
    except ValueError:
        raise InitError("PT_IG_IP is missing or not an IPv4 address in the .env")
    v = {"VPN_POOL": cidr("VPN_POOL"), "ML_CIDR": cidr("ML_CIDR"),
         "PJALL_CIDR": cidr("PJALL_CIDR"), "NUM_PJ": num_pj, "VPN_DNS_IP": dns,
         "PT_IG_IP": pt_ig_ip}
    for t in tenant_ids(num_pj):
        v["PJ%s_CIDR" % t] = cidr("PJ%s_CIDR" % t)
    return v


def write_secret(path, value):
    """Write a secret file (root 0600) without printing it."""
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(value + "\n")
    os.chmod(path, 0o600)


def new_password(length=24):
    """Random password with upper, lower and digit (no shell-special chars)."""
    alphabet = string.ascii_letters + string.digits
    while True:
        pw = "".join(secrets.choice(alphabet) for _ in range(length))
        if any(c.islower() for c in pw) and any(c.isupper() for c in pw) and any(c.isdigit() for c in pw):
            return pw


class Api:
    def __init__(self, base):
        self.base = base
        self.token = None

    def call(self, method, path, body=None, ok=(200, 201, 204), secret_response=False):
        data = None if body is None else json.dumps(body).encode()
        req = urllib.request.Request(self.base + path, data=data, method=method)
        req.add_header("Accept", "application/json")
        if data is not None:
            req.add_header("Content-Type", "application/json")
        if self.token:
            req.add_header("Authorization", "Token " + self.token)
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                status, raw = r.status, r.read()
        except urllib.error.HTTPError as e:
            status, raw = e.code, e.read()
        except (urllib.error.URLError, OSError) as e:
            raise InitError("%s %s: %s" % (method, path, e))
        if status not in ok:
            text = "(response not shown)" if secret_response else raw.decode("utf-8", "replace")[:500]
            raise InitError("%s %s: HTTP %d %s" % (method, path, status, text))
        if not raw:
            return status, None
        try:
            return status, json.loads(raw)
        except ValueError:
            return status, None


def ids(objs):
    """Group objects (or ids) -> ids."""
    out = []
    for o in objs or []:
        out.append(o["id"] if isinstance(o, dict) else o)
    return out


def setup_owner(api, email, conf_dir):
    password = new_password()
    write_secret(os.path.join(conf_dir, PASSWORD_FILE), password)
    _, r = api.call("POST", "/api/setup", {
        "email": email, "password": password, "name": OWNER_NAME,
        "create_pat": True, "pat_expire_in": 1,
    }, secret_response=True)
    user_id = (r or {}).get("user_id")
    pat = (r or {}).get("personal_access_token")
    if not user_id:
        raise InitError("POST /api/setup: no user_id in the response")
    if not pat:
        raise InitError("POST /api/setup: no PAT in the response (NB_SETUP_PAT_ENABLED not in effect?)")
    log("owner created (%s), password in %s/%s (0600)" % (email, conf_dir, PASSWORD_FILE))
    return user_id, pat


def init_settings(api, v):
    _, accounts = api.call("GET", "/api/accounts")
    if not accounts:
        raise InitError("GET /api/accounts: no account")
    acc = accounts[0]
    settings = dict(acc.get("settings") or {})
    for k in READ_ONLY_SETTINGS:
        settings.pop(k, None)
    settings["network_range"] = v["VPN_POOL"]
    settings["groups_propagation_enabled"] = True
    settings["ipv6_enabled_groups"] = []
    settings["peer_login_expiration_enabled"] = True
    settings["peer_login_expiration"] = PEER_LOGIN_EXPIRATION
    api.call("PUT", "/api/accounts/%s" % acc["id"], {"settings": settings})
    log("settings: network range %s, group propagation on, IPv6 overlay off, peer login expiration %d days"
        % (v["VPN_POOL"], PEER_LOGIN_EXPIRATION // 86400))
    return acc["id"]


def disable_default_policy(api):
    _, policies = api.call("GET", "/api/policies")
    found = [p for p in policies or [] if p.get("name") == "Default"]
    if not found:
        log("no Default policy (nothing to disable)")
        return
    for p in found:
        rules = []
        for r in p.get("rules") or []:
            rule = {k: r[k] for k in ("id", "name", "description", "enabled", "action",
                                      "bidirectional", "protocol", "ports", "port_ranges")
                    if k in r and r[k] is not None}
            rule["sources"] = ids(r.get("sources"))
            rule["destinations"] = ids(r.get("destinations"))
            rules.append(rule)
        api.call("PUT", "/api/policies/%s" % p["id"], {
            "name": p["name"], "description": p.get("description", ""), "enabled": False,
            "source_posture_checks": ids(p.get("source_posture_checks")), "rules": rules,
        })
    log("Default policy disabled")


def create_group(api, name):
    _, g = api.call("POST", "/api/groups", {"name": name})
    return g["id"]


def init_objects(api, user_id, v, conf_dir):
    """Create the MSL objects. Returns a dict of the created ids."""
    tenants = tenant_ids(v["NUM_PJ"])
    init_settings(api, v)
    disable_default_policy(api)

    # Groups, and the owner in MSL admins
    g = {G_ADMINS: create_group(api, G_ADMINS), G_ROUTING: create_group(api, G_ROUTING)}
    for t in tenants:
        name = "MSL tenant-%s-users" % t
        g[name] = create_group(api, name)
    api.call("PUT", "/api/users/%s" % user_id,
             {"role": "owner", "auto_groups": [g[G_ADMINS]], "is_blocked": False})
    log("groups: %d created, owner in %s" % (len(g), G_ADMINS))

    # DNS for the admins and the tenant users
    api.call("POST", "/api/dns/nameservers", {
        "name": "MSL DNS", "description": "Created by MSL Setup",
        "nameservers": [{"ip": v["VPN_DNS_IP"], "ns_type": "udp", "port": 53}],
        "enabled": True, "groups": [g[G_ADMINS]] + [g["MSL tenant-%s-users" % t] for t in tenants],
        "primary": True, "domains": [], "search_domains_enabled": False,
    })
    log("nameserver group MSL DNS: %s" % v["VPN_DNS_IP"])

    # DNS zone for the admins: admin.<domain> -> the CT (F-32)
    _, zone = api.call("POST", "/api/dns/zones", {
        "name": DNS_ZONE_NAME, "domain": v["DOMAIN"], "enabled": True,
        "enable_search_domain": False, "distribution_groups": [g[G_ADMINS]],
    })
    api.call("POST", "/api/dns/zones/%s/records" % zone["id"], {
        "name": "admin." + v["DOMAIN"], "type": "A", "content": v["PT_IG_IP"], "ttl": DNS_RECORD_TTL,
    })
    log("DNS zone %s (%s): admin.%s A %s" % (v["DOMAIN"], G_ADMINS, v["DOMAIN"], v["PT_IG_IP"]))

    # Posture check: peers in the MainLAN do not get the admin routes
    _, pc = api.call("POST", "/api/posture-checks", {
        "name": "MSL At MainLan", "description": "Created by MSL Setup: block peers in the MainLAN",
        "checks": {"peer_network_range_check": {"ranges": [v["ML_CIDR"]], "action": "deny"}},
    })
    posture_id = pc["id"]
    log("posture check MSL At MainLan: %s" % v["ML_CIDR"])

    # Networks, resources and routers. Masquerade only for MSL Admin LAN
    # (admins to the MainLAN: the MainLAN sees PT_IG_IP and answers on the
    # MainLAN, no static route on the router. REVIEW_NOTES F-39). The tenant
    # networks are pure routing (the source address is kept)
    nets = [(ADMIN_LAN_NET, "MSL MainLan", v["ML_CIDR"]),
            ("MSL All Tenants", "MSL All tenants", v["PJALL_CIDR"])]
    nets += [("MSL tenant-%s" % t, "MSL vnetpj%s" % t, v["PJ%s_CIDR" % t]) for t in tenants]
    res = {}
    for net_name, res_name, cidr in nets:
        _, n = api.call("POST", "/api/networks", {"name": net_name, "description": "Created by MSL Setup"})
        _, r = api.call("POST", "/api/networks/%s/resources" % n["id"], {
            "name": res_name, "description": "Created by MSL Setup", "address": cidr,
            "enabled": True, "groups": [],
        })
        api.call("POST", "/api/networks/%s/routers" % n["id"], {
            "peer_groups": [g[G_ROUTING]], "metric": 9999, "masquerade": net_name == ADMIN_LAN_NET,
            "enabled": True,
        })
        res[res_name] = r["id"]
    log("networks: %d created (metric 9999; masquerade on for %s only)" % (len(nets), ADMIN_LAN_NET))

    # Policies (one direction, all protocols)
    def policy(name, source, dest_resource=None, dest_group=None, posture=False):
        rule = {"name": name, "description": "Created by MSL Setup", "enabled": True,
                "action": "accept", "bidirectional": False, "protocol": "all", "sources": [source]}
        if dest_resource:
            rule["destinationResource"] = {"id": dest_resource, "type": "subnet"}
        else:
            rule["destinations"] = [dest_group]
        api.call("POST", "/api/policies", {
            "name": name, "description": "Created by MSL Setup", "enabled": True,
            "source_posture_checks": [posture_id] if posture else [], "rules": [rule],
        })
    for t in tenants:
        policy("MSL vnetpj%s Access" % t, g["MSL tenant-%s-users" % t], dest_resource=res["MSL vnetpj%s" % t])
    policy("MSL Routing Peers", g[G_ADMINS], dest_group=g[G_ROUTING])
    policy("MSL MainLan Access", g[G_ADMINS], dest_resource=res["MSL MainLan"], posture=True)
    policy("MSL All tenants Access", g[G_ADMINS], dest_resource=res["MSL All tenants"], posture=True)
    log("policies: %d created" % (len(tenants) + 3))

    # Setup key of the routing peer (one use, 1 day: the minimum)
    _, k = api.call("POST", "/api/setup-keys", {
        "name": SETUP_KEY_NAME, "type": "one-off", "expires_in": 86400,
        "auto_groups": [g[G_ROUTING]], "usage_limit": 1, "ephemeral": False,
    }, secret_response=True)
    if not k or not k.get("key"):
        raise InitError("POST /api/setup-keys: no key in the response")
    write_secret(os.path.join(conf_dir, SETUP_KEY_FILE), k["key"])
    log("setup key of the routing peer in %s/%s (0600, one use, 1 day)" % (conf_dir, SETUP_KEY_FILE))
    return {"groups": g, "resources": res, "posture": posture_id}


def verify(api, user_id, v, created):
    """Read the objects again and check them."""
    tenants = tenant_ids(v["NUM_PJ"])
    errors = []

    _, accounts = api.call("GET", "/api/accounts")
    s = accounts[0].get("settings") or {}
    if s.get("network_range") != v["VPN_POOL"]:
        errors.append("network_range is %s, expected %s" % (s.get("network_range"), v["VPN_POOL"]))
    if s.get("groups_propagation_enabled") is not True:
        errors.append("groups_propagation_enabled is not true")
    if s.get("ipv6_enabled_groups"):
        errors.append("ipv6_enabled_groups is not empty")
    if s.get("peer_login_expiration_enabled") is not True or s.get("peer_login_expiration") != PEER_LOGIN_EXPIRATION:
        errors.append("peer login expiration is %s / %s, expected on / %d s"
                      % (s.get("peer_login_expiration_enabled"), s.get("peer_login_expiration"), PEER_LOGIN_EXPIRATION))

    _, groups = api.call("GET", "/api/groups")
    names = sorted(x["name"] for x in groups if x["name"].startswith("MSL "))
    want = sorted(created["groups"])
    if names != want:
        errors.append("groups %s, expected %s" % (names, want))

    _, users = api.call("GET", "/api/users")
    owner = [u for u in users if u["id"] == user_id]
    if not owner or created["groups"][G_ADMINS] not in ids(owner[0].get("auto_groups")):
        errors.append("the owner is not in %s" % G_ADMINS)

    _, zones = api.call("GET", "/api/dns/zones")
    zone = [z for z in zones or [] if (z.get("domain") or "").lower().rstrip(".") == v["DOMAIN"]]
    want_rec = [("admin." + v["DOMAIN"], "A", v["PT_IG_IP"])]
    if len(zone) != 1:
        errors.append("%d DNS zones %s (expected 1)" % (len(zone), v["DOMAIN"]))
    else:
        z = zone[0]
        recs = [((r.get("name") or "").lower().rstrip("."), r.get("type"), r.get("content"))
                for r in z.get("records") or []]
        if z.get("enabled") is not True or ids(z.get("distribution_groups")) != [created["groups"][G_ADMINS]]:
            errors.append("DNS zone %s: enabled=%s, not for %s only" % (v["DOMAIN"], z.get("enabled"), G_ADMINS))
        if recs != want_rec:
            errors.append("DNS zone %s: records %s, expected %s" % (v["DOMAIN"], recs, want_rec))

    _, networks = api.call("GET", "/api/networks")
    msl_nets = [n for n in networks if n["name"].startswith("MSL ")]
    if len(msl_nets) != len(tenants) + 2:
        errors.append("%d networks, expected %d" % (len(msl_nets), len(tenants) + 2))
    for n in msl_nets:
        _, routers = api.call("GET", "/api/networks/%s/routers" % n["id"])
        _, resources = api.call("GET", "/api/networks/%s/resources" % n["id"])
        if len(routers) != 1 or len(resources) != 1:
            errors.append("%s: %d routers, %d resources (expected 1 and 1)" % (n["name"], len(routers), len(resources)))
            continue
        r = routers[0]
        if r.get("masquerade") is not (n["name"] == ADMIN_LAN_NET) or r.get("metric") != 9999 \
                or ids(r.get("peer_groups")) != [created["groups"][G_ROUTING]]:
            errors.append("%s: router masquerade=%s metric=%s" % (n["name"], r.get("masquerade"), r.get("metric")))
        log("  network %-18s %-18s %s masquerade=%s" % (n["name"], resources[0]["name"],
                                                       resources[0].get("address"), r.get("masquerade")))

    _, policies = api.call("GET", "/api/policies")
    for p in policies:
        if p["name"] == "Default" and p.get("enabled"):
            errors.append("the Default policy is enabled")
    msl_pol = [p for p in policies if p["name"].startswith("MSL ")]
    if len(msl_pol) != len(tenants) + 3 or not all(p.get("enabled") for p in msl_pol):
        errors.append("%d MSL policies (expected %d, all enabled)" % (len(msl_pol), len(tenants) + 3))
    for p in sorted(msl_pol, key=lambda x: x["name"]):
        log("  policy  %-24s posture checks=%d" % (p["name"], len(p.get("source_posture_checks") or [])))

    if errors:
        raise InitError("check failed: " + "; ".join(errors))
    log("check OK: settings, %d groups, DNS zone, %d networks, %d policies, Default disabled"
        % (len(names), len(msl_nets), len(msl_pol)))


def revoke_pat(api, user_id):
    """Revoke the setup PAT and check that it no longer works (404)."""
    try:
        _, tokens = api.call("GET", "/api/users/%s/tokens" % user_id)
        tid = [t["id"] for t in tokens or [] if t.get("name") == PAT_NAME]
        if not tid:
            raise InitError("no token named %s" % PAT_NAME)
        api.call("DELETE", "/api/users/%s/tokens/%s" % (user_id, tid[0]))
        status, _ = api.call("GET", "/api/accounts", ok=(200, 401, 403, 404))
        if status == 200:
            raise InitError("the PAT still works after the revocation")
        log("setup PAT revoked (the API answers %d)" % status)
        return True
    except InitError as e:
        log("WARNING: could not revoke the setup PAT: %s (it expires in 1 day)" % e)
        return False
    finally:
        api.token = None


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--env", required=True)
    p.add_argument("--conf-dir", required=True)
    p.add_argument("--email", required=True)
    p.add_argument("--domain", required=True)
    p.add_argument("--api", default=API)
    a = p.parse_args()

    api = Api(a.api)
    user_id = None
    try:
        v = env_values(read_env(a.env))
        if not re.fullmatch(r"[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+", a.domain):
            raise InitError("bad domain %s" % a.domain)
        v["DOMAIN"] = a.domain.lower()
        if not os.path.isdir(a.conf_dir):
            raise InitError("%s does not exist" % a.conf_dir)
        user_id, api.token = setup_owner(api, a.email, a.conf_dir)
        created = init_objects(api, user_id, v, a.conf_dir)
        verify(api, user_id, v, created)
    except (InitError, OSError, KeyError, TypeError, IndexError) as e:
        log("ERROR: %s: %s" % (type(e).__name__, e))
        if api.token:
            revoke_pat(api, user_id)
        return 1
    revoke_pat(api, user_id)
    return 0


if __name__ == "__main__":
    sys.exit(main())
