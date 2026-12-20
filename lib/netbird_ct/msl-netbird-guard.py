#!/usr/bin/env python3
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2026 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: msl-netbird-guard.py
# Purpose: Access guard of the NetBird CT (REVIEW_NOTES F-44, F-45): the
#          nftables table inet msl_guard in front of the NetBird port (TCP:
#          Nginx, UDP: the WireGuard of the routing peer) with three kinds of
#          sets: the exempt sources (always pass), the ban (fail2ban, with a
#          timeout) and the allowed countries (new connections only). The
#          country data comes from the delegation files of the five RIRs.
#          Installed as /usr/local/sbin/msl-netbird-guard by ct_install.sh;
#          internal: used by mslnb on the Proxmox host (pct exec), by
#          msl-netbird-guard.service (load at boot), by
#          msl-netbird-guard-update.timer (refresh, monthly), by
#          msl-netbird-guard-cut.timer (cut, daily) and the stop of
#          msl-netbird-guard.service (cut), by fail2ban (ban, unban,
#          is-exempt) and by msl-netbird-check (check).
#
# Main functions/commands used:
#   - fetch:   download the five RIR files (the NRO file for a registry that
#              fails), check each against its summary lines, write the
#              ranges of every country to DATA_DIR (replaced as a whole)
#   - load:    (re)build the table from GUARD_ENV, GUARD_CONF and DATA_DIR
#              in one nft -f transaction; the ban sets and the counters stay
#   - refresh: fetch, then load (the timer)
#   - setup:   decide the allowed countries of a new CT (given, restored,
#              time zone, public address) and write GUARD_CONF
#   - country: list | add <CC>... | del <CC>... | on | off
#   - ban <ip> <seconds> / unban <ip> / is-exempt <ip>: for fail2ban
#   - cut [--reason daily|stop|rebuild]: take the counters out and set them
#              to 0 (nft reset counters, one step), add a line to HISTORY
#   - history: the counts per day (30 days) and per month (11 months)
#   - status / check: for mslnb status and msl-netbird-check
#   - lookup <ip>: the country of an address in DATA_DIR
#
# Dependencies:
#   - python3 (standard library only), nft (nftables), fail2ban-client
#   - GUARD_ENV (NB_TCP_PORT, NB_UDP_PORT, PT_IG_IP, VPN_POOL; written by
#     ct_install.sh step guard)
#
# Usage:
#   msl-netbird-guard <fetch|load|refresh|status|check|history>
#   msl-netbird-guard cut [--reason daily|stop|rebuild]
#   msl-netbird-guard setup [--countries "JP PH"|none] [--timezone <tz>]
#                           [--restored <guard.conf>]
#   msl-netbird-guard country <list|add CC...|del CC...|on|off>
#   msl-netbird-guard <ban <ip> <seconds>|unban <ip>|is-exempt <ip>|lookup <ip>>
#
# Notes:
#   - Order of the rules (only the NetBird ports): exempt -> ban -> established
#     -> countries. The ban is before "established" so that a banned source
#     cannot go on over a kept-alive connection; the countries apply to new
#     connections only, so a change of the list does not cut connections.
#   - TCP: reject with tcp reset; UDP: drop (as WireGuard, which does not
#     answer packets it cannot authenticate). Named counters per kind.
#   - A failed or short download keeps the previous data (each file must
#     have as many records as its summary lines say). Without data for the
#     allowed countries the country rules are not loaded (fail open; the
#     daily check reports it as NG) rather than locking everyone out.
#   - Not nftables.service: its /etc/nftables.conf starts with flush
#     ruleset, which would remove the rules of Docker and NetBird.
#   - Counts (REVIEW_NOTES F-71): the counters hold the packets since the
#     last cut. HISTORY has a line per cut (from, to, reason and the four
#     counts), the lines of the last HISTORY_DAYS days; from is the later of
#     the last to and the boot of the CT. A cut after a boot that did not
#     follow a stop or a rebuild line is marked after-unclean-stop (the
#     packets of that time were lost). A day is the date of from.
#   - Exempt: private, loopback, link-local and ULA addresses, PT_IG_IP,
#     VPN_POOL, and the /64 of the global IPv6 of eth0 (the LAN).
#   - Messages in English on stdout only (standalone, CLAUDE.md 5.2).
################################################################################

import datetime
import fcntl
import ipaddress
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

CONF_DIR = "/etc/msl-netbird"
GUARD_ENV = CONF_DIR + "/guard.env"
GUARD_CONF = CONF_DIR + "/guard.conf"
STATE_DIR = "/var/lib/msl-netbird/guard"
DATA_DIR = STATE_DIR + "/data"
DATA_META = DATA_DIR + "/meta.json"
TABLE = "msl_guard"
FAMILY = "inet"
JAIL = "msl-netbird-login"
ZONE_TAB = "/usr/share/zoneinfo/zone.tab"
ZONEINFO = "/usr/share/zoneinfo"
TZDATA_ZI = ZONEINFO + "/tzdata.zi"
PUBLIC_IPV4_FILE = "/run/msl-netbird/public-ipv4"
# The counts per cut (REVIEW_NOTES F-71): kept with the NetBird data by 0211
HISTORY_FILE = STATE_DIR + "/history.tsv"
HISTORY_LOCK = STATE_DIR + "/history.lock"
HISTORY_DAYS = 365
HISTORY_HEADER = "# from\tto\treason\tcountry_tcp\tcountry_udp\tban_tcp\tban_udp"
CUT_REASONS = ("daily", "stop", "rebuild")
UNCLEAN_MARK = "after-unclean-stop"

RIR_URLS = {
    "apnic": "https://ftp.apnic.net/stats/apnic/delegated-apnic-extended-latest",
    "arin": "https://ftp.arin.net/pub/stats/arin/delegated-arin-extended-latest",
    "ripencc": "https://ftp.ripe.net/pub/stats/ripencc/delegated-ripencc-extended-latest",
    "lacnic": "https://ftp.lacnic.net/pub/stats/lacnic/delegated-lacnic-extended-latest",
    "afrinic": "https://ftp.afrinic.net/pub/stats/afrinic/delegated-afrinic-extended-latest",
}
NRO_URL = "https://ftp.ripe.net/pub/stats/ripencc/nro-stats/latest/nro-delegated-stats"
USED_STATUS = ("allocated", "assigned")
HTTP_TIMEOUT = 60
HTTP_TRIES = 3
# The data is refreshed monthly (user decision 2026-12-13): WARN when older
DATA_WARN_DAYS = 45
# A country list that resolves to fewer entries than this is not loaded
MIN_COUNTRIES = 150
NFT_CHUNK = 2000

EXEMPT_FIXED = ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "127.0.0.0/8",
                "169.254.0.0/16", "::1/128", "fc00::/7", "fe80::/10")
COUNTERS = ("ban_tcp", "ban_udp", "country_tcp", "country_udp")
CC_RE = re.compile(r"^[A-Z]{2}$")


class GuardError(Exception):
    pass


def log(msg):
    print("[msl-netbird-guard] " + msg, flush=True)


# ---------------------------------------------------------------------------
# Files
# ---------------------------------------------------------------------------

def read_kv(path):
    d = {}
    try:
        with open(path, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                d[k.strip()] = v.strip().strip('"')
    except FileNotFoundError:
        pass
    return d


def write_atomic(path, text, mode=0o600):
    d = os.path.dirname(path)
    os.makedirs(d, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=d, prefix=".tmp-")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(text)
    os.chmod(tmp, mode)
    os.replace(tmp, path)


def guard_env():
    env = read_kv(GUARD_ENV)
    for k in ("NB_TCP_PORT", "NB_UDP_PORT", "PT_IG_IP", "VPN_POOL"):
        if not env.get(k):
            raise GuardError("%s is not set in %s" % (k, GUARD_ENV))
    for k in ("NB_TCP_PORT", "NB_UDP_PORT"):
        if not env[k].isdigit():
            raise GuardError("%s in %s is not a port: %s" % (k, GUARD_ENV, env[k]))
    return env


def read_conf():
    """GUARD_CONF: FILTER (on|off), COUNTRIES (space separated), SOURCE."""
    c = read_kv(GUARD_CONF)
    countries = [x for x in c.get("COUNTRIES", "").split() if CC_RE.match(x)]
    return {"FILTER": "on" if c.get("FILTER") == "on" and countries else "off",
            "COUNTRIES": countries, "SOURCE": c.get("SOURCE", "")}


def write_conf(conf):
    write_atomic(GUARD_CONF,
                 "# MSL Setup: access guard of the NetBird CT. Change it with mslnb country\n"
                 "# on the Proxmox host (it reloads the rules); kept when 02 restores the data.\n"
                 "FILTER=%s\nCOUNTRIES=%s\nSOURCE=%s\n"
                 % (conf["FILTER"], " ".join(conf["COUNTRIES"]), conf["SOURCE"]))


def data_meta():
    try:
        with open(DATA_META, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def country_ranges(cc, version):
    """The merged ranges of a country (list of (first, last) ints)."""
    out = []
    try:
        with open(os.path.join(DATA_DIR, "%s.v%d" % (cc, version)), encoding="ascii") as f:
            for line in f:
                a, _, b = line.strip().partition("-")
                if a:
                    out.append((int(a), int(b or a)))
    except FileNotFoundError:
        pass
    return out


def data_countries():
    names = set()
    try:
        for n in os.listdir(DATA_DIR):
            m = re.match(r"^([A-Z]{2})\.v[46]$", n)
            if m:
                names.add(m.group(1))
    except FileNotFoundError:
        pass
    return names


# ---------------------------------------------------------------------------
# Ranges
# ---------------------------------------------------------------------------

def merge(ranges):
    """Sort and merge overlapping or adjacent (first, last) ranges."""
    out = []
    for a, b in sorted(ranges):
        if out and a <= out[-1][1] + 1:
            if b > out[-1][1]:
                out[-1][1] = b
        else:
            out.append([a, b])
    return [(a, b) for a, b in out]


def range_text(version, a, b):
    cls = ipaddress.IPv4Address if version == 4 else ipaddress.IPv6Address
    if a == b:
        return str(cls(a))
    return "%s-%s" % (cls(a), cls(b))


def net_range(net):
    return (int(net.network_address), int(net.broadcast_address))


def global_ipv6():
    """The stable global IPv6 address of eth0 (not temporary, not ULA), or None."""
    try:
        out = subprocess.run(["ip", "-6", "-o", "addr", "show", "dev", "eth0", "scope", "global"],
                             capture_output=True, text=True, timeout=10).stdout
    except (OSError, subprocess.SubprocessError):
        return None
    for line in out.splitlines():
        parts = line.split()
        if "temporary" in parts or "deprecated" in parts or "inet6" not in parts:
            continue
        try:
            a = ipaddress.IPv6Address(parts[parts.index("inet6") + 1].split("/")[0])
        except (ValueError, IndexError):
            continue
        if a.is_global:
            return a
    return None


def lan_ipv6_net():
    """The /64 of global_ipv6 (the LAN), or None."""
    a = global_ipv6()
    return ipaddress.IPv6Network("%s/64" % a, strict=False) if a else None


def exempt_networks(env):
    nets = [ipaddress.ip_network(n) for n in EXEMPT_FIXED]
    nets.append(ipaddress.ip_network(env["PT_IG_IP"] + "/32"))
    nets.append(ipaddress.ip_network(env["VPN_POOL"], strict=False))
    v6 = lan_ipv6_net()
    if v6:
        nets.append(v6)
    return nets


# ---------------------------------------------------------------------------
# fetch
# ---------------------------------------------------------------------------

def http_lines(url):
    """The lines of a URL (text), with retries. MSL_NB_GUARD_TEST=fail (every
    download fails) or short (every file cut in half): tests of the refresh
    that keeps the previous data (not documented)."""
    test = os.environ.get("MSL_NB_GUARD_TEST", "")
    if test == "fail":
        raise GuardError("%s: forced failure (MSL_NB_GUARD_TEST=fail)" % url)
    last = None
    for i in range(HTTP_TRIES):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "msl-netbird-guard"})
            with urllib.request.urlopen(req, timeout=HTTP_TIMEOUT) as r:
                data = r.read()
            lines = data.decode("ascii", "replace").splitlines()
            return lines[:len(lines) // 2] if test == "short" else lines
        except (urllib.error.URLError, OSError, ValueError) as e:
            last = e
            if i + 1 < HTTP_TRIES:
                time.sleep(5 * (i + 1))
    raise GuardError("%s: %s" % (url, last))


def parse_delegated(lines, registries=None):
    """Parse a delegated-extended file. Returns (records, summary, counted):
    records: list of (registry, cc, version, first, last) of the used ones
    (allocated / assigned) of the wanted registries (None: all); summary:
    {type: count} of the summary lines; counted: {type: count} of all the
    records of the file (to compare with the summary)."""
    records, summary, counted = [], {}, {}
    for line in lines:
        if not line or line.startswith("#"):
            continue
        f = line.split("|")
        if len(f) >= 6 and f[1] == "*" and f[5] == "summary":
            summary[f[2]] = int(f[4])
            continue
        if len(f) < 7 or f[2] not in ("ipv4", "ipv6", "asn"):
            continue   # the header line (version|registry|serial|...)
        counted[f[2]] = counted.get(f[2], 0) + 1
        if f[2] == "asn" or f[6] not in USED_STATUS:
            continue
        if registries is not None and f[0] not in registries:
            continue
        cc = f[1].upper()
        if not CC_RE.match(cc):
            continue
        try:
            if f[2] == "ipv4":
                first = int(ipaddress.IPv4Address(f[3]))
                last = first + int(f[4]) - 1
                records.append((f[0], cc, 4, first, last))
            else:
                net = ipaddress.IPv6Network("%s/%s" % (f[3], f[4]), strict=False)
                records.append((f[0], cc, 6) + net_range(net))
        except ValueError:
            continue
    return records, summary, counted


def complete(summary, counted):
    """Every type of the summary has as many records (not cut short)."""
    if not summary.get("ipv4") or not summary.get("ipv6"):
        return False
    return all(counted.get(t, 0) == n for t, n in summary.items())


def cmd_fetch(_args=None):
    records, sources, missing = [], {}, []
    for reg, url in RIR_URLS.items():
        try:
            recs, summary, counted = parse_delegated(http_lines(url))
            if not complete(summary, counted):
                raise GuardError("incomplete: summary %s, records %s" % (summary, counted))
            records += [r for r in recs if r[0] == reg]
            sources[reg] = url
        except GuardError as e:
            log("WARNING: %s: %s" % (reg, e))
            missing.append(reg)
    if missing:
        log("Taking %s from the NRO file..." % ", ".join(missing))
        recs, summary, counted = parse_delegated(http_lines(NRO_URL), set(missing))
        if not complete(summary, counted):
            raise GuardError("NRO file incomplete: summary %s, records %s" % (summary, counted))
        got = {r[0] for r in recs}
        if got != set(missing):
            raise GuardError("NRO file has no records of %s" % ", ".join(sorted(set(missing) - got)))
        records += recs
        for reg in missing:
            sources[reg] = NRO_URL

    by = {}
    for _reg, cc, v, a, b in records:
        by.setdefault((cc, v), []).append((a, b))
    countries = {cc for cc, _v in by}
    if len(countries) < MIN_COUNTRIES:
        raise GuardError("only %d countries in the data (expected %d or more)" % (len(countries), MIN_COUNTRIES))

    os.makedirs(STATE_DIR, exist_ok=True)
    new = tempfile.mkdtemp(dir=STATE_DIR, prefix="data.new-")
    counts = {4: 0, 6: 0}
    for (cc, v), ranges in sorted(by.items()):
        m = merge(ranges)
        counts[v] += len(m)
        with open(os.path.join(new, "%s.v%d" % (cc, v)), "w", encoding="ascii") as f:
            f.write("".join("%d-%d\n" % (a, b) for a, b in m))
    meta = {"fetched": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "sources": sources, "countries": len(countries), "ranges_v4": counts[4], "ranges_v6": counts[6]}
    with open(os.path.join(new, "meta.json"), "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=1)
    os.chmod(new, 0o755)
    old = DATA_DIR + ".old"
    shutil.rmtree(old, ignore_errors=True)
    if os.path.isdir(DATA_DIR):
        os.rename(DATA_DIR, old)
    os.rename(new, DATA_DIR)
    shutil.rmtree(old, ignore_errors=True)
    log("Country data: %d countries, %d IPv4 / %d IPv6 ranges (%s)"
        % (len(countries), counts[4], counts[6],
           "RIR files" if not missing else "NRO file for " + ", ".join(missing)))
    return 0


# ---------------------------------------------------------------------------
# nftables
# ---------------------------------------------------------------------------

def nft(args, stdin=None, check=True):
    p = subprocess.run(["nft"] + args, input=stdin, capture_output=True, text=True)
    if check and p.returncode != 0:
        raise GuardError("nft %s: %s" % (" ".join(args[:3]), (p.stderr or p.stdout).strip()[:500]))
    return p


def nft_json(args):
    p = nft(["-j"] + args, check=False)
    if p.returncode != 0:
        return None
    try:
        return json.loads(p.stdout)
    except ValueError:
        return None


def table_exists():
    return nft(["list", "table", FAMILY, TABLE], check=False).returncode == 0


def set_elements(name):
    """Number of elements of a set, or None when it does not exist."""
    j = nft_json(["list", "set", FAMILY, TABLE, name])
    if j is None:
        return None
    for o in j.get("nftables", []):
        if "set" in o:
            return len(o["set"].get("elem") or [])
    return None


def counter_packets(name):
    j = nft_json(["list", "counter", FAMILY, TABLE, name])
    for o in (j or {}).get("nftables", []):
        if "counter" in o:
            return o["counter"].get("packets", 0)
    return None


def add_elements(lines, name, version, ranges):
    texts = [range_text(version, a, b) for a, b in ranges]
    for i in range(0, len(texts), NFT_CHUNK):
        lines.append("add element %s %s %s { %s }" % (FAMILY, TABLE, name, ", ".join(texts[i:i + NFT_CHUNK])))


def allowed_ranges(conf):
    """The merged ranges of the allowed countries, or (None, None, reason)
    when the country rules must not be loaded."""
    if conf["FILTER"] != "on":
        return None, None, "off"
    if not os.path.isfile(DATA_META):
        return None, None, "no country data in %s" % DATA_DIR
    v4, v6, empty = [], [], []
    for cc in conf["COUNTRIES"]:
        r4, r6 = country_ranges(cc, 4), country_ranges(cc, 6)
        if not r4 and not r6:
            empty.append(cc)
        v4 += r4
        v6 += r6
    if empty:
        return None, None, "no data for %s" % " ".join(empty)
    return merge(v4), merge(v6), ""


def build_ruleset(env, conf):
    """The nft script (one transaction). Returns (script, v4, v6, reason)."""
    tcp, udp = env["NB_TCP_PORT"], env["NB_UDP_PORT"]
    ex4, ex6 = [], []
    for n in exempt_networks(env):
        (ex4 if n.version == 4 else ex6).append(net_range(n))
    v4, v6, reason = allowed_ranges(conf)
    t = "%s %s" % (FAMILY, TABLE)
    L = ["add table " + t]
    for name, typ, flags in (("exempt_v4", "ipv4_addr", "interval"), ("exempt_v6", "ipv6_addr", "interval"),
                             ("allow_v4", "ipv4_addr", "interval"), ("allow_v6", "ipv6_addr", "interval"),
                             ("ban_v4", "ipv4_addr", "timeout"), ("ban_v6", "ipv6_addr", "timeout")):
        L.append("add set %s %s { type %s; flags %s; }" % (t, name, typ, flags))
    for c in COUNTERS:
        L.append("add counter %s %s" % (t, c))
    L.append("add chain %s input { type filter hook input priority -10; policy accept; }" % t)
    L.append("add chain %s guard" % t)
    for name in ("input", "guard"):
        L.append("flush chain %s %s" % (t, name))
    for name in ("exempt_v4", "exempt_v6", "allow_v4", "allow_v6"):
        L.append("flush set %s %s" % (t, name))
    L.append("add rule %s input tcp dport %s jump guard" % (t, tcp))
    L.append("add rule %s input udp dport %s jump guard" % (t, udp))
    g = "add rule %s guard " % t
    L += [g + "ip saddr @exempt_v4 accept",
          g + "ip6 saddr @exempt_v6 accept",
          g + 'meta l4proto tcp ip saddr @ban_v4 counter name "ban_tcp" reject with tcp reset',
          g + 'meta l4proto tcp ip6 saddr @ban_v6 counter name "ban_tcp" reject with tcp reset',
          g + 'meta l4proto udp ip saddr @ban_v4 counter name "ban_udp" drop',
          g + 'meta l4proto udp ip6 saddr @ban_v6 counter name "ban_udp" drop',
          g + "ct state established,related accept"]
    if v4 is not None:
        L += [g + 'meta l4proto tcp ip saddr != @allow_v4 counter name "country_tcp" reject with tcp reset',
              g + 'meta l4proto tcp ip6 saddr != @allow_v6 counter name "country_tcp" reject with tcp reset',
              g + 'meta l4proto udp ip saddr != @allow_v4 counter name "country_udp" drop',
              g + 'meta l4proto udp ip6 saddr != @allow_v6 counter name "country_udp" drop']
    add_elements(L, "exempt_v4", 4, merge(ex4))
    add_elements(L, "exempt_v6", 6, merge(ex6))
    if v4 is not None:
        add_elements(L, "allow_v4", 4, v4)
        add_elements(L, "allow_v6", 6, v6)
    return "\n".join(L) + "\n", v4, v6, reason


def cmd_load(_args=None):
    env, conf = guard_env(), read_conf()
    script, v4, v6, reason = build_ruleset(env, conf)
    nft(["-f", "-"], stdin=script)
    if v4 is None:
        if reason == "off":
            log("Loaded table %s %s: exempt and ban; countries: off" % (FAMILY, TABLE))
        else:
            log("WARNING: loaded table %s %s without the country rules: %s" % (FAMILY, TABLE, reason))
            return 1
    else:
        log("Loaded table %s %s: allowed countries %s (%d IPv4 / %d IPv6 ranges)"
            % (FAMILY, TABLE, " ".join(conf["COUNTRIES"]), len(v4), len(v6)))
    return 0


def cmd_refresh(_args=None):
    cmd_fetch()
    return cmd_load()


# ---------------------------------------------------------------------------
# ban / unban / is-exempt (fail2ban)
# ---------------------------------------------------------------------------

def parse_ip(text):
    try:
        return ipaddress.ip_address(text)
    except ValueError:
        raise GuardError("not an IP address: %s" % text)


def is_exempt(ip):
    try:
        env = guard_env()
    except GuardError:
        env = None
    if env:
        nets = exempt_networks(env)
    else:
        nets = [ipaddress.ip_network(n) for n in EXEMPT_FIXED]
    return any(ip.version == n.version and ip in n for n in nets)


def cmd_is_exempt(args):
    if len(args) != 1:
        raise GuardError("usage: is-exempt <ip>")
    return 0 if is_exempt(parse_ip(args[0])) else 1


def cmd_ban(args):
    if len(args) != 2 or not args[1].lstrip("-").isdigit():
        raise GuardError("usage: ban <ip> <seconds>")
    ip, secs = parse_ip(args[0]), int(args[1])
    if is_exempt(ip):
        log("Not banned: %s is exempt" % ip)
        return 0
    if secs <= 0:
        secs = 86400
    name = "ban_v%d" % ip.version
    t = "%s %s %s" % (FAMILY, TABLE, name)
    # add, delete, add: sets the new timeout also when it is already there
    nft(["-f", "-"], stdin="add element %s { %s }\ndelete element %s { %s }\nadd element %s { %s timeout %ds }\n"
        % (t, ip, t, ip, t, ip, secs))
    log("Banned %s for %d s" % (ip, secs))
    return 0


def cmd_unban(args):
    if len(args) != 1:
        raise GuardError("usage: unban <ip>")
    ip = parse_ip(args[0])
    name = "ban_v%d" % ip.version
    was = nft(["get", "element", FAMILY, TABLE, name, "{ %s }" % ip], check=False).returncode == 0
    t = "%s %s %s" % (FAMILY, TABLE, name)
    # add, delete: no error when it is not there
    nft(["-f", "-"], stdin="add element %s { %s }\ndelete element %s { %s }\n" % (t, ip, t, ip))
    log(("Unbanned %s" if was else "%s was not banned") % ip)
    return 0


def banned():
    out = []
    for name in ("ban_v4", "ban_v6"):
        j = nft_json(["list", "set", FAMILY, TABLE, name])
        for o in (j or {}).get("nftables", []):
            if "set" in o:
                for e in o["set"].get("elem") or []:
                    if isinstance(e, dict) and "elem" in e:
                        out.append((str(e["elem"].get("val")), e["elem"].get("expires")))
                    else:
                        out.append((str(e), None))
    return out


# ---------------------------------------------------------------------------
# setup (ct_install.sh step guard)
# ---------------------------------------------------------------------------

def parse_countries(text):
    """'JP, ph' -> ['JP', 'PH']; 'none' -> []; error on a bad code."""
    if text.strip().lower() == "none":
        return []
    out = []
    for x in re.split(r"[\s,]+", text.strip().upper()):
        if not x:
            continue
        if not CC_RE.match(x):
            raise GuardError("not a two-letter country code: %s" % x)
        if x not in out:
            out.append(x)
    return out


def tz_links():
    """The links of tzdata.zi ("L <target> <alias>"): alias -> target. Debian
    and Ubuntu ship the old aliases (Japan, US/Eastern, ...) as files only in
    tzdata-legacy, so the link lines are read instead of the files."""
    links = {}
    try:
        with open(TZDATA_ZI, encoding="utf-8") as f:
            for line in f:
                p = line.split()
                if len(p) == 3 and p[0] == "L":
                    links[p[2]] = p[1]
    except OSError:
        pass
    return links


def timezone_country(tz):
    """The country of a time zone name (zone.tab; an alias such as Japan is
    resolved through the links of tzdata.zi or of /usr/share/zoneinfo), or
    None (e.g. UTC)."""
    if not tz or ".." in tz:
        return None
    names, links, name = {tz}, tz_links(), tz
    for _ in range(5):
        name = links.get(name)
        if not name:
            break
        names.add(name)
    real = os.path.realpath(os.path.join(ZONEINFO, tz))
    if real.startswith(ZONEINFO + "/"):
        names.add(real[len(ZONEINFO) + 1:])
    try:
        with open(ZONE_TAB, encoding="utf-8") as f:
            for line in f:
                if line.startswith("#"):
                    continue
                p = line.rstrip("\n").split("\t")
                if len(p) >= 3 and p[2] in names:
                    return p[0]
    except OSError:
        pass
    return None


def lookup(ip):
    v = ip.version
    n = int(ip)
    for cc in sorted(data_countries()):
        for a, b in country_ranges(cc, v):
            if a <= n <= b:
                return cc
    return None


def cmd_lookup(args):
    if len(args) != 1:
        raise GuardError("usage: lookup <ip>")
    cc = lookup(parse_ip(args[0]))
    print(cc or "")
    return 0 if cc else 1


def public_addresses():
    """The public IPv4 detected by DuckDNS / Cloudflare (until the reboot of
    the setup) and the global IPv6 of the CT."""
    out = []
    try:
        with open(PUBLIC_IPV4_FILE, encoding="ascii") as f:
            out.append(("ipv4", f.read().strip()))
    except OSError:
        pass
    v6 = global_ipv6()
    if v6:
        out.append(("ipv6", str(v6)))
    return out


def check_known(countries):
    known = data_countries()
    unknown = [c for c in countries if c not in known]
    if unknown:
        raise GuardError("no address ranges for %s in the country data (two-letter codes of ISO 3166-1, e.g. JP)"
                         % " ".join(unknown))


def cmd_setup(args):
    """Decide the allowed countries of a new CT and write GUARD_CONF:
    --countries (MSL_NB_COUNTRIES; 'none': off), else --restored (the
    guard.conf of the restored data), else the time zone of the host, else
    the public IPv4 / the IPv6 of the CT, else off with a warning."""
    opts = {"--countries": None, "--timezone": "", "--restored": ""}
    i = 0
    while i < len(args):
        if args[i] not in opts or i + 1 >= len(args):
            raise GuardError("usage: setup [--countries <list>] [--timezone <tz>] [--restored <file>]")
        opts[args[i]] = args[i + 1]
        i += 2
    conf = None
    if opts["--countries"] is not None and opts["--countries"].strip():
        cs = parse_countries(opts["--countries"])
        check_known(cs)
        conf = {"FILTER": "on" if cs else "off", "COUNTRIES": cs, "SOURCE": "env"}
    elif opts["--restored"] and os.path.isfile(opts["--restored"]):
        old = read_kv(opts["--restored"])
        cs = [c for c in old.get("COUNTRIES", "").split() if CC_RE.match(c)]
        known = data_countries()
        if all(c in known for c in cs):
            conf = {"FILTER": "on" if old.get("FILTER") == "on" and cs else "off", "COUNTRIES": cs,
                    "SOURCE": "restored"}
        else:
            log("WARNING: the restored guard.conf has countries without data (%s): decided again" % " ".join(cs))
    if conf is None:
        cc = timezone_country(opts["--timezone"])
        if cc and cc in data_countries():
            conf = {"FILTER": "on", "COUNTRIES": [cc], "SOURCE": "timezone " + opts["--timezone"]}
    if conf is None:
        for kind, addr in public_addresses():
            try:
                cc = lookup(ipaddress.ip_address(addr))
            except ValueError:
                cc = None
            if cc:
                conf = {"FILTER": "on", "COUNTRIES": [cc], "SOURCE": "%s %s" % (kind, addr)}
                break
    if conf is None:
        conf = {"FILTER": "off", "COUNTRIES": [], "SOURCE": "none"}
        log("WARNING: the country could not be decided (time zone '%s', no public address in the data): "
            "the country restriction is off" % opts["--timezone"])
    write_conf(conf)
    log("Allowed countries: %s (source: %s)"
        % (" ".join(conf["COUNTRIES"]) if conf["FILTER"] == "on" else "off", conf["SOURCE"]))
    return 0


# ---------------------------------------------------------------------------
# country (mslnb country)
# ---------------------------------------------------------------------------

def print_list(conf):
    meta = data_meta() or {}
    print("Country restriction: %s" % conf["FILTER"])
    print("Allowed countries:   %s" % (" ".join(conf["COUNTRIES"]) or "(none)"))
    for cc in conf["COUNTRIES"]:
        print("  %s: %d IPv4 / %d IPv6 ranges" % (cc, len(country_ranges(cc, 4)), len(country_ranges(cc, 6))))
    print("Decided by:          %s" % (conf["SOURCE"] or "?"))
    print("Country data:        %s (%s countries)" % (meta.get("fetched", "none"), meta.get("countries", "?")))


def cmd_country(args):
    if not args:
        raise GuardError("usage: country <list|add CC...|del CC...|on|off>")
    sub, rest = args[0], args[1:]
    conf = read_conf()
    if sub == "list":
        print_list(conf)
        return 0
    if sub in ("add", "del"):
        if not rest:
            raise GuardError("usage: country %s <CC>..." % sub)
        cs = parse_countries(" ".join(rest))
        if not cs:
            raise GuardError("usage: country %s <CC>..." % sub)
        if sub == "add":
            check_known(cs)
            new = conf["COUNTRIES"] + [c for c in cs if c not in conf["COUNTRIES"]]
            conf = {"FILTER": "on", "COUNTRIES": new, "SOURCE": "mslnb"}
        else:
            absent = [c for c in cs if c not in conf["COUNTRIES"]]
            if absent:
                raise GuardError("not in the allowed countries: %s" % " ".join(absent))
            new = [c for c in conf["COUNTRIES"] if c not in cs]
            if not new:
                raise GuardError("the last allowed country cannot be removed (to stop the country "
                                 "restriction: mslnb country off)")
            conf = {"FILTER": conf["FILTER"], "COUNTRIES": new, "SOURCE": "mslnb"}
    elif sub == "on":
        if not conf["COUNTRIES"]:
            raise GuardError("no allowed country: add one first (mslnb country add <CC>)")
        conf = {"FILTER": "on", "COUNTRIES": conf["COUNTRIES"], "SOURCE": "mslnb"}
    elif sub == "off":
        raw = read_kv(GUARD_CONF).get("COUNTRIES", "").split()
        conf = {"FILTER": "off", "COUNTRIES": [c for c in raw if CC_RE.match(c)], "SOURCE": "mslnb"}
    else:
        raise GuardError("usage: country <list|add CC...|del CC...|on|off>")
    if conf["FILTER"] == "on":
        _v4, _v6, reason = allowed_ranges(conf)
        if reason:
            raise GuardError("not changed: %s" % reason)
    old = None
    try:
        with open(GUARD_CONF, encoding="utf-8") as f:
            old = f.read()
    except OSError:
        pass
    write_conf(conf)
    try:
        if cmd_load() != 0:
            raise GuardError("the country rules were not loaded")
    except GuardError:
        if old is not None:
            write_atomic(GUARD_CONF, old)
            cmd_load()
        raise
    print_list(conf)
    return 0


# ---------------------------------------------------------------------------
# status / check
# ---------------------------------------------------------------------------

def fail2ban_state():
    """(running, jail_ok, currently banned by the jail or None)"""
    try:
        p = subprocess.run(["fail2ban-client", "status", JAIL], capture_output=True, text=True, timeout=20)
    except (OSError, subprocess.SubprocessError):
        return False, False, None
    if p.returncode != 0:
        running = subprocess.run(["systemctl", "is-active", "-q", "fail2ban"]).returncode == 0
        return running, False, None
    m = re.search(r"Currently banned:\s*(\d+)", p.stdout)
    return True, True, int(m.group(1)) if m else None


def data_age_days():
    meta = data_meta()
    if not meta:
        return None, None
    try:
        t = datetime.datetime.strptime(meta["fetched"], "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=datetime.timezone.utc)
    except (KeyError, ValueError):
        return None, None
    return (datetime.datetime.now(datetime.timezone.utc) - t).days, t.astimezone().strftime("%Y-%m-%d %H:%M %Z")


# ---------------------------------------------------------------------------
# counts per cut (REVIEW_NOTES F-71)
# ---------------------------------------------------------------------------

def now_local():
    return datetime.datetime.now().astimezone().replace(microsecond=0)


def boot_time():
    """The boot of the CT (/proc/uptime: per container with lxcfs)."""
    with open("/proc/uptime", encoding="ascii") as f:
        up = float(f.read().split()[0])
    return (now_local() - datetime.timedelta(seconds=up)).replace(microsecond=0)


def read_history():
    """The lines of HISTORY_FILE as dicts (from and to as datetimes); bad
    lines are skipped."""
    rows = []
    try:
        f = open(HISTORY_FILE, encoding="utf-8")
    except FileNotFoundError:
        return rows
    with f:
        for line in f:
            if not line.strip() or line.startswith("#"):
                continue
            p = line.rstrip("\n").split("\t")
            if len(p) != 7:
                continue
            try:
                rows.append({"from": datetime.datetime.fromisoformat(p[0]),
                             "to": datetime.datetime.fromisoformat(p[1]), "reason": p[2],
                             "country_tcp": int(p[3]), "country_udp": int(p[4]),
                             "ban_tcp": int(p[5]), "ban_udp": int(p[6])})
            except ValueError:
                continue
    return rows


def write_history(rows):
    os.makedirs(STATE_DIR, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".history.", dir=STATE_DIR)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(HISTORY_HEADER + "\n")
            for r in rows:
                f.write("%s\t%s\t%s\t%d\t%d\t%d\t%d\n" % (
                    r["from"].isoformat(), r["to"].isoformat(), r["reason"],
                    r["country_tcp"], r["country_udp"], r["ban_tcp"], r["ban_udp"]))
            f.flush()
            os.fsync(f.fileno())
        os.chmod(tmp, 0o644)
        os.replace(tmp, HISTORY_FILE)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def counts_text(c):
    return "countries TCP %d / UDP %d, ban TCP %d / UDP %d" % (
        c["country_tcp"], c["country_udp"], c["ban_tcp"], c["ban_udp"])


def sum_counts(rows):
    out = {n: 0 for n in COUNTERS}
    for r in rows:
        for n in COUNTERS:
            out[n] += r[n]
    return out


def current_counts():
    """The counters now (since the last cut); None when the table is gone."""
    c = {n: counter_packets(n) for n in COUNTERS}
    return None if any(v is None for v in c.values()) else c


def last_cut_time(rows):
    """Start of the counters now: the later of the last to and the boot."""
    boot = boot_time()
    return max(rows[-1]["to"], boot) if rows else boot


def cmd_cut(args):
    reason = "daily"
    if args:
        if len(args) != 2 or args[0] != "--reason" or args[1] not in CUT_REASONS:
            raise GuardError("usage: cut [--reason %s]" % "|".join(CUT_REASONS))
        reason = args[1]
    os.makedirs(STATE_DIR, exist_ok=True)
    with open(HISTORY_LOCK, "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if not table_exists():
            raise GuardError("table %s %s is not loaded: nothing counted" % (FAMILY, TABLE))
        rows = read_history()
        boot = boot_time()
        start = last_cut_time(rows)
        mark = bool(rows) and rows[-1]["reason"].split(",")[0] not in ("stop", "rebuild") and boot > rows[-1]["to"]
        # One step: the values before the reset, the counters at 0 after it
        j = nft_json(["reset", "counters", "table", FAMILY, TABLE])
        c = {}
        for o in (j or {}).get("nftables", []):
            if "counter" in o and o["counter"].get("name") in COUNTERS:
                c[o["counter"]["name"]] = int(o["counter"].get("packets", 0))
        if len(c) != len(COUNTERS):
            raise GuardError("nft reset counters: the counters %s were not read" % " ".join(COUNTERS))
        end = now_local()
        row = {"from": start, "to": end, "reason": reason + ("," + UNCLEAN_MARK if mark else "")}
        row.update(c)
        keep_from = end - datetime.timedelta(days=HISTORY_DAYS)
        rows = [r for r in rows if r["to"] >= keep_from] + [row]
        write_history(rows)
    log("INFO counted %s - %s (%s): %s" % (start.isoformat(), end.isoformat(), row["reason"], counts_text(c)))
    return 0


def day_totals(rows):
    """{date: counts} by the date of from."""
    out = {}
    for r in rows:
        d = r["from"].date()
        t = out.setdefault(d, {n: 0 for n in COUNTERS})
        for n in COUNTERS:
            t[n] += r[n]
    return out


def last_30_days(rows, today):
    first = today - datetime.timedelta(days=29)
    return [r for r in rows if r["from"].date() >= first]


def check_counts_line():
    """The INFO line of the counts for cmd_check: the day before and the
    counters since the last cut."""
    rows = read_history()
    yesterday = now_local().date() - datetime.timedelta(days=1)
    cur = current_counts()
    y = day_totals(rows).get(yesterday)
    return ("INFO access guard: stopped on %s: %s; since the last cut (%s): %s; banned now %d"
            % (yesterday.isoformat(), counts_text(y) if y else "no record",
               last_cut_time(rows).strftime("%Y-%m-%d %H:%M"), counts_text(cur) if cur else "table not loaded",
               len(banned())))


def cmd_history(_args=None):
    rows = read_history()
    today = now_local().date()
    cur = current_counts()
    since = last_cut_time(rows)
    if rows:
        print("Records since %s (%d lines, kept %d days)" % (rows[0]["from"].strftime("%Y-%m-%d %H:%M"), len(rows), HISTORY_DAYS))
    else:
        print("No records yet (the first cut is at 00:05)")
    print("Since the last cut (%s): %s" % (since.strftime("%Y-%m-%d %H:%M"),
                                          counts_text(cur) if cur else "table %s %s not loaded" % (FAMILY, TABLE)))
    fmt = "  %-10s %9s %9s %9s %9s%s"
    days = day_totals(rows)
    if cur:
        t = days.setdefault(since.date(), {n: 0 for n in COUNTERS})
        for n in COUNTERS:
            t[n] += cur[n]
    marks = {r["from"].date() for r in rows if UNCLEAN_MARK in r["reason"]}
    print("Per day (last 30 days; a day is from its 00:05 to the 00:05 of the next day):")
    print(fmt % ("date", "cntry TCP", "cntry UDP", "ban TCP", "ban UDP", ""))
    first = today - datetime.timedelta(days=29)
    if rows:
        first = max(first, rows[0]["from"].date())
    d = first
    while d <= today:
        t = days.get(d, {n: 0 for n in COUNTERS})
        note = "  (after an unclean stop: part not counted)" if d in marks else ""
        print(fmt % (d.isoformat(), t["country_tcp"], t["country_udp"], t["ban_tcp"], t["ban_udp"], note))
        d += datetime.timedelta(days=1)
    older = [r for r in rows if r["from"].date() < today - datetime.timedelta(days=29)]
    if older:
        months = {}
        for r in older:
            k = r["from"].strftime("%Y-%m")
            t = months.setdefault(k, {n: 0 for n in COUNTERS})
            for n in COUNTERS:
                t[n] += r[n]
        print("Per month (before the last 30 days; up to 11 months):")
        print(fmt % ("month", "cntry TCP", "cntry UDP", "ban TCP", "ban UDP", ""))
        for k in sorted(months, reverse=True)[:11]:
            t = months[k]
            print(fmt % (k, t["country_tcp"], t["country_udp"], t["ban_tcp"], t["ban_udp"], ""))
    return 0


def cmd_status(_args=None):
    conf = read_conf()
    days, when = data_age_days()
    if conf["FILTER"] == "on":
        print("  countries:      %s (decided by: %s)" % (" ".join(conf["COUNTRIES"]), conf["SOURCE"] or "?"))
    else:
        print("  countries:      off%s" % ((" (kept: %s)" % " ".join(conf["COUNTRIES"])) if conf["COUNTRIES"] else ""))
    if table_exists():
        print("  ranges loaded:  %s IPv4 / %s IPv6" % (set_elements("allow_v4"), set_elements("allow_v6")))
    else:
        print("  ranges loaded:  table %s %s not loaded" % (FAMILY, TABLE))
    print("  country data:   %s" % ("%s (%d days ago)" % (when, days) if when else "none"))
    rows = read_history()
    today = now_local().date()
    cur = current_counts()
    print("  stopped since the last cut (%s): %s"
          % (last_cut_time(rows).strftime("%Y-%m-%d %H:%M"), counts_text(cur) if cur else "table not loaded"))
    t = sum_counts(last_30_days(rows, today) + ([cur] if cur else []))
    print("  stopped in the last 30 days: %s (%s; mslnb guard history)"
          % (counts_text(t), "records since %s" % rows[0]["from"].strftime("%Y-%m-%d") if rows else "no records yet"))
    running, jail_ok, f2b = fail2ban_state()
    b = banned()
    print("  banned now:     %d%s" % (len(b), (" (" + ", ".join(ip for ip, _ in b[:10]) + (" ..." if len(b) > 10 else "") + ")") if b else ""))
    print("  fail2ban:       %s" % ("running, jail %s" % JAIL if jail_ok else ("running, jail %s missing" % JAIL if running else "not running")))
    return 0


def cmd_check(_args=None):
    """Lines 'OK|WARN|NG|INFO <text>' for msl-netbird-check."""
    try:
        env = guard_env()
    except GuardError as e:
        print("NG   access guard: %s" % e)
        return 0
    conf = read_conf()
    if not table_exists():
        print("NG   access guard: table %s %s is not loaded (systemctl status msl-netbird-guard)" % (FAMILY, TABLE))
        return 0
    ruleset = nft(["list", "table", FAMILY, TABLE], check=False).stdout
    hook = re.search(r"hook input priority", ruleset) and \
        re.search(r"tcp dport %s jump guard" % env["NB_TCP_PORT"], ruleset) and \
        re.search(r"udp dport %s jump guard" % env["NB_UDP_PORT"], ruleset)
    if hook:
        print("OK   access guard: table %s %s on TCP %s and UDP %s" % (FAMILY, TABLE, env["NB_TCP_PORT"], env["NB_UDP_PORT"]))
    else:
        print("NG   access guard: the rules of table %s %s are not complete (systemctl restart msl-netbird-guard)" % (FAMILY, TABLE))
    pt = ipaddress.ip_address(env["PT_IG_IP"])
    j = nft_json(["list", "set", FAMILY, TABLE, "exempt_v4"])
    ok_pt = ok_lo = False
    for o in (j or {}).get("nftables", []):
        for e in (o.get("set") or {}).get("elem") or []:
            a = b = None
            if isinstance(e, str):
                a = b = ipaddress.ip_address(e)
            elif isinstance(e, dict) and "prefix" in e:
                n = ipaddress.ip_network("%s/%s" % (e["prefix"]["addr"], e["prefix"]["len"]))
                a, b = n.network_address, n.broadcast_address
            elif isinstance(e, dict) and "range" in e:
                a, b = (ipaddress.ip_address(x) for x in e["range"])
            if a is None:
                continue
            ok_pt = ok_pt or a <= pt <= b
            ok_lo = ok_lo or a <= ipaddress.ip_address("127.0.0.2") <= b
    if ok_pt and ok_lo:
        print("OK   access guard: %s and 127.0.0.0/8 are exempt" % pt)
    else:
        print("NG   access guard: %s or 127.0.0.0/8 is not in the exempt set (systemctl restart msl-netbird-guard)" % pt)
    if conf["FILTER"] == "on":
        v4, v6, reason = allowed_ranges(conf)
        if reason:
            print("NG   access guard: countries %s not loaded: %s" % (" ".join(conf["COUNTRIES"]), reason))
        else:
            n4, n6 = set_elements("allow_v4"), set_elements("allow_v6")
            has_rule = 'counter name "country_tcp"' in ruleset
            if has_rule and n4 == len(v4) and n6 == len(v6) and n4 + n6 > 0:
                print("OK   access guard: countries %s (%d IPv4 / %d IPv6 ranges)" % (" ".join(conf["COUNTRIES"]), n4, n6))
            else:
                print("NG   access guard: countries %s: loaded %s / %s ranges, expected %d / %d (systemctl restart msl-netbird-guard)"
                      % (" ".join(conf["COUNTRIES"]), n4, n6, len(v4), len(v6)))
    elif conf["SOURCE"] == "none":
        print("WARN access guard: the country restriction is off (the country could not be decided at the setup; mslnb country add <CC>)")
    else:
        print("INFO access guard: the country restriction is off (mslnb country on)")
    days, when = data_age_days()
    if days is None:
        print("NG   access guard: no country data (mslnb country update)")
    elif days > DATA_WARN_DAYS:
        print("WARN access guard: country data of %s, %d days old (see systemctl status msl-netbird-guard-update; mslnb country update)"
              % (when, days))
    else:
        print("OK   access guard: country data of %s (%d days old)" % (when, days))
    running, jail_ok, _n = fail2ban_state()
    if jail_ok:
        print("OK   fail2ban: jail %s" % JAIL)
    else:
        print("NG   fail2ban: %s (systemctl status fail2ban)" % ("jail %s missing" % JAIL if running else "not running"))
    print(check_counts_line())
    return 0


COMMANDS = {
    "fetch": cmd_fetch, "load": cmd_load, "refresh": cmd_refresh, "setup": cmd_setup,
    "country": cmd_country, "ban": cmd_ban, "unban": cmd_unban, "is-exempt": cmd_is_exempt,
    "lookup": cmd_lookup, "status": cmd_status, "check": cmd_check,
    "cut": cmd_cut, "history": cmd_history,
}


def main(argv):
    if len(argv) < 2 or argv[1] not in COMMANDS:
        print("Usage: msl-netbird-guard <%s> ... (internal: use mslnb on the Proxmox host)" % "|".join(COMMANDS))
        return 2
    try:
        return COMMANDS[argv[1]](argv[2:])
    except GuardError as e:
        log("ERROR: %s" % e)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
