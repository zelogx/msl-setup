################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: lib/netconfig/host.py
# Purpose: Facts of the Proxmox host used for the proposals and the checks:
#          vmbr0 address, default gateway, reachable addresses (ping), local
#          addresses, and the existing networks with where they were found
#
# Main classes:
#   - SystemHost: Reads the facts from this host (ip, pvesh, configuration files)
#   - FakeHost: Fixed facts for tests and tools
#   - host_addresses(): Addresses in use among the detected entries
#   - ExistingNetwork: An existing network and its sources
#
# Notes:
#   - Read only. Every command runs with a timeout (see below); a source that
#     fails or times out is skipped and logged.
#   - Networks configured inside guest OSes are not detected when the guest is
#     stopped (no guest agent, no guest filesystem scan; CLAUDE.md 2.7).
################################################################################

import json
import re
import subprocess
import time
from dataclasses import dataclass, field
from ipaddress import IPv4Address, IPv4Network
from typing import Callable, Dict, Iterable, List, Optional, Sequence, Tuple, Union

# Timeouts (seconds). Change here if commands need more time on a host.
COMMAND_TIMEOUT_SECONDS = 10   # each ip / pvesh command
PING_TIMEOUT_SECONDS = 1       # each ping (ping -W) when proposing the Ingress IP

# Configuration files whose CIDR literals are existing networks
CONFIG_FILES = ("/etc/network/interfaces", "/etc/pve/sdn/vnets.cfg", "/etc/pve/sdn/subnets.cfg")

# VNets created by MSL Setup (same names as MSL_VNET_NAME_REGEX of
# lib/sdn_backup_restore.sh). Guest addresses on them are the tenant networks
# of MSL Setup itself, not existing networks.
MSL_VNET_NAME_RE = re.compile(r"^(vpndmzvn|vnetpj[0-9]{2})$")

# Temporary bridges of mslmigrate (TMP_PREFIX of mslmigrate). During an upgrade
# the tenant guests are on them, so their addresses are tenant networks too.
MIGRATE_BRIDGE_RE = re.compile(r"^vmbrpj[0-9]+$")

Log = Callable[[str, str], None]


def _no_log(level: str, msg: str) -> None:
    pass


@dataclass
class ExistingNetwork:
    """An existing network and where it was found (e.g. "route on vmbr0",
    "VM 101 web01 ipconfig0")."""
    cidr: str
    sources: List[str] = field(default_factory=list)

    @property
    def label(self) -> str:
        """Sources for messages: the first two, then "+N more"."""
        if len(self.sources) <= 2:
            return ", ".join(self.sources)
        return f"{self.sources[0]}, {self.sources[1]}, +{len(self.sources) - 2} more"


def merge_networks(found: Iterable[Tuple[str, str]]) -> List[ExistingNetwork]:
    """Merge (cidr, source) pairs into one list of existing networks.

    CIDRs are normalized to the network address. The same network found in
    several places keeps all the sources; a network contained in a larger one
    is dropped and its sources are added to the larger one. Sorted by address.
    Loopback and /0 networks are ignored.
    """
    by_net: Dict[IPv4Network, List[str]] = {}
    for cidr, source in found:
        try:
            net = IPv4Network(cidr.strip(), strict=False)
        except ValueError:
            continue
        if net.prefixlen == 0 or net.network_address.is_loopback:
            continue
        sources = by_net.setdefault(net, [])
        if source not in sources:
            sources.append(source)

    kept = [n for n in by_net if not any(n != o and n.subnet_of(o) for o in by_net)]
    result = []
    for net in sorted(kept, key=lambda n: (int(n.network_address), n.prefixlen)):
        sources = list(by_net[net])
        for other in sorted(by_net, key=lambda n: (int(n.network_address), n.prefixlen)):
            if other != net and other.subnet_of(net):
                sources += [s for s in by_net[other] if s not in sources]
        result.append(ExistingNetwork(str(net), sources))
    return result


def host_addresses(found: Iterable[Tuple[str, str]]) -> List[str]:
    """Addresses in use among (cidr, source) pairs: entries that name a host
    (192.168.77.60/24 of an interface, a /32 of the ARP table, ip= of a guest),
    not a network (192.168.77.0/24 of a route). Sorted, without duplicates."""
    used = set()
    for cidr, _ in found:
        try:
            addr = IPv4Address(cidr.split("/")[0].strip())
            net = IPv4Network(cidr.strip(), strict=False)
        except ValueError:
            continue
        if net.prefixlen == 32 or addr != net.network_address:
            used.add(addr)
    return [str(a) for a in sorted(used)]


def overlapping(cidr: str, existing: Iterable[Union[ExistingNetwork, str]]) -> Optional[ExistingNetwork]:
    """The first existing network that overlaps cidr, or None."""
    try:
        target = IPv4Network(cidr.strip(), strict=False)
    except ValueError:
        return None
    for item in existing:
        net = item if isinstance(item, ExistingNetwork) else ExistingNetwork(item)
        try:
            if target.overlaps(IPv4Network(net.cidr, strict=False)):
                return net
        except ValueError:
            continue
    return None


class SystemHost:
    """Facts read from this Proxmox host."""

    def __init__(self, log: Log = _no_log,
                 run: Optional[Callable[[Sequence[str]], str]] = None,
                 read_file: Optional[Callable[[str], str]] = None) -> None:
        """run / read_file can be replaced in tests (command -> stdout, path -> text)."""
        self.log = log
        self._run = run or self._run_command
        self._read_file = read_file or self._read_text
        self._existing: Optional[List[ExistingNetwork]] = None
        self._found: List[Tuple[str, str]] = []

    @staticmethod
    def _run_command(args: Sequence[str]) -> str:
        res = subprocess.run(list(args), capture_output=True, text=True, check=False,
                             timeout=COMMAND_TIMEOUT_SECONDS)
        if res.returncode != 0:
            raise RuntimeError(f"rc={res.returncode}: {res.stderr.strip()}")
        return res.stdout

    @staticmethod
    def _read_text(path: str) -> str:
        with open(path, "r", encoding="utf-8", errors="ignore") as f:
            return f.read()

    def _output(self, args: Sequence[str], what: str) -> Optional[str]:
        """stdout of a command, or None (logged) if it fails or times out."""
        try:
            return self._run(args)
        except subprocess.TimeoutExpired:
            self.log("WARN", f"{what}: '{' '.join(args)}' timed out after {COMMAND_TIMEOUT_SECONDS}s; skipped")
        except Exception as exc:  # noqa: BLE001
            self.log("WARN", f"{what}: '{' '.join(args)}' failed ({exc}); skipped")
        return None

    # --- vmbr0, gateway, local addresses -----------------------------------

    def vmbr0_ipv4(self) -> List[str]:
        """IPv4 addresses of vmbr0 with prefix (e.g. ["192.168.77.60/24"])."""
        out = self._output(["ip", "-4", "-o", "addr", "show", "dev", "vmbr0", "scope", "global"], "vmbr0") or ""
        return re.findall(r"\binet\s+(\d+\.\d+\.\d+\.\d+/\d+)", out)

    def default_gateway(self) -> str:
        """Gateway of the first default route, or ""."""
        out = self._output(["ip", "-4", "route", "show", "default"], "default route") or ""
        m = re.search(r"\bvia\s+(\d+\.\d+\.\d+\.\d+)", out)
        return m.group(1) if m else ""

    def local_ipv4_addresses(self) -> List[str]:
        """IPv4 addresses (without prefix) of this node."""
        out = self._output(["ip", "-4", "-o", "addr", "show"], "local addresses") or ""
        return [a.split("/")[0] for a in re.findall(r"\binet\s+(\d+\.\d+\.\d+\.\d+/\d+)", out)]

    def is_reachable(self, ip: str) -> bool:
        """True if the address answers one ping."""
        try:
            res = subprocess.run(["ping", "-c", "1", "-W", str(PING_TIMEOUT_SECONDS), ip],
                                 capture_output=True, check=False, timeout=PING_TIMEOUT_SECONDS + 5)
            return res.returncode == 0
        except (OSError, subprocess.TimeoutExpired):
            return False

    # --- existing networks ----------------------------------------------------

    def existing_networks(self) -> List[ExistingNetwork]:
        """Existing networks with their sources (detected once, then cached)."""
        if self._existing is None:
            found: List[Tuple[str, str]] = []
            for what, source in (("routes", self._from_routes), ("interfaces", self._from_interfaces),
                                 ("configuration files", self._from_config_files), ("ARP", self._from_arp),
                                 ("VM / CT settings", self._from_guests)):
                # Start, end and duration of each source (K-21)
                self.log("INFO", f"Detecting existing networks ({what}) started")
                start = time.monotonic()
                found += source()
                self.log("INFO", f"Detecting existing networks ({what}) finished "
                                 f"({int((time.monotonic() - start) * 1000)} ms)")
            self._found = found
            self._existing = merge_networks(found)
            self.log("INFO", f"Existing networks ({len(self._existing)}): "
                             + "; ".join(f"{n.cidr} [{', '.join(n.sources)}]" for n in self._existing))
        return list(self._existing)

    def used_ipv4_addresses(self) -> List[str]:
        """Addresses in use found by the detection of the existing networks
        (interfaces, ARP, VM / CT configurations, configuration files)."""
        self.existing_networks()
        return host_addresses(self._found)

    def _from_routes(self) -> List[Tuple[str, str]]:
        found = []
        for line in (self._output(["ip", "-4", "-o", "route", "show"], "routes") or "").splitlines():
            parts = line.split()
            if not parts or not re.match(r"^\d+\.\d+\.\d+\.\d+/\d+$", parts[0]):
                continue
            dev = parts[parts.index("dev") + 1] if "dev" in parts[:-1] else "?"
            found.append((parts[0], f"route on {dev}"))
        return found

    def _from_interfaces(self) -> List[Tuple[str, str]]:
        found = []
        for line in (self._output(["ip", "-4", "-o", "addr", "show"], "interface addresses") or "").splitlines():
            m = re.match(r"^\d+:\s+(\S+)\s+inet\s+(\d+\.\d+\.\d+\.\d+/\d+)", line)
            if m:
                found.append((m.group(2), f"interface {m.group(1)}"))
        return found

    def _from_config_files(self) -> List[Tuple[str, str]]:
        found = []
        for path in CONFIG_FILES:
            try:
                text = self._read_file(path)
            except FileNotFoundError:
                continue
            except Exception as exc:  # noqa: BLE001
                self.log("WARN", f"config file {path}: {exc}; skipped")
                continue
            for cidr in re.findall(r"\b\d+\.\d+\.\d+\.\d+/\d+\b", text):
                found.append((cidr, f"file {path}"))
        return found

    def _from_arp(self) -> List[Tuple[str, str]]:
        """Private addresses in the ARP table (not INCOMPLETE / FAILED), as /32."""
        found = []
        for line in (self._output(["ip", "-4", "neighbor", "show"], "ARP") or "").splitlines():
            parts = line.split()
            if not parts or "INCOMPLETE" in parts or "FAILED" in parts:
                continue
            try:
                addr = IPv4Address(parts[0])
            except ValueError:
                continue
            if not addr.is_private:
                continue
            dev = parts[parts.index("dev") + 1] if "dev" in parts[:-1] else "?"
            found.append((f"{addr}/32", f"ARP {addr} on {dev}"))
        return found

    def _from_guests(self) -> List[Tuple[str, str]]:
        """ip= of the VM / CT configurations (cloud-init ipconfigN, LXC netN).

        Addresses of NICs on an MSL VNet (bridge vnetpjNN / vpndmzvn), or on a
        temporary bridge of mslmigrate (vmbrpjNN, upgrade in progress), are
        skipped: they are the tenant networks of MSL Setup (kept in the guest
        configuration after a restore), not existing networks.
        """
        found = []
        out = self._output(["pvesh", "get", "/cluster/resources", "--type", "vm", "--output-format", "json"],
                           "VM/CT list")
        try:
            guests = json.loads(out) if out else []
        except ValueError:
            self.log("WARN", "VM/CT list: invalid JSON; skipped")
            guests = []
        for guest in guests if isinstance(guests, list) else []:
            vmid, node, kind = guest.get("vmid"), guest.get("node"), guest.get("type")
            if vmid is None or not node or kind not in ("qemu", "lxc"):
                continue
            name = guest.get("name", "")
            what = f"{'VM' if kind == 'qemu' else 'CT'} {vmid}" + (f" {name}" if name else "")
            out = self._output(["pvesh", "get", f"/nodes/{node}/{kind}/{vmid}/config", "--output-format", "json"],
                               what)
            try:
                config = json.loads(out) if out else {}
            except ValueError:
                continue
            if not isinstance(config, dict):
                continue
            for key, value in config.items():
                if not isinstance(value, str):
                    continue
                m = re.search(r"ip=(\d+\.\d+\.\d+\.\d+(/\d+)?)", value)
                if not m:
                    continue
                # The bridge of the NIC: in netN itself (LXC), or in the netN
                # paired with ipconfigN (VM)
                nic = config.get("net" + key[len("ipconfig"):], "") if key.startswith("ipconfig") else value
                bridge = re.search(r"(?:^|,)bridge=([^,]+)", nic if isinstance(nic, str) else "")
                if bridge and MSL_VNET_NAME_RE.match(bridge.group(1)):
                    self.log("INFO", f"{what} {key}: on MSL VNet {bridge.group(1)}; not an existing network")
                    continue
                if bridge and MIGRATE_BRIDGE_RE.match(bridge.group(1)):
                    self.log("INFO", f"{what} {key}: on {bridge.group(1)} of mslmigrate; not an existing network")
                    continue
                cidr = m.group(1) if m.group(2) else f"{m.group(1)}/32"
                found.append((cidr, f"{what} {key}"))
        return found


class FakeHost:
    """Fixed facts for tests and tools.

    facts: {"vmbr0": "192.168.77.60/24", "gateway": "192.168.77.254",
            "existing": ["192.168.77.0/24", ...] or [[cidr, source], ...],
            "reachable": ["192.168.77.60", ...],
            "used": ["192.168.77.50", ...]}   (optional; added to the host
            addresses among "existing", as SystemHost finds them)
    """

    def __init__(self, facts: Dict, log: Log = _no_log) -> None:
        self.facts = facts
        self.log = log

    def vmbr0_ipv4(self) -> List[str]:
        return [self.facts["vmbr0"]] if self.facts.get("vmbr0") else []

    def default_gateway(self) -> str:
        return self.facts.get("gateway", "")

    def local_ipv4_addresses(self) -> List[str]:
        return [a.split("/")[0] for a in self.vmbr0_ipv4()]

    def is_reachable(self, ip: str) -> bool:
        return ip in self.facts.get("reachable", [])

    def _found(self) -> List[Tuple[str, str]]:
        found = []
        for item in self.facts.get("existing", []):
            cidr, source = (item, "fixed") if isinstance(item, str) else (item[0], item[1])
            found.append((cidr, source))
        return found

    def existing_networks(self) -> List[ExistingNetwork]:
        return merge_networks(self._found())

    def used_ipv4_addresses(self) -> List[str]:
        return host_addresses(self._found() + [(f"{a}/32", "used") for a in self.facts.get("used", [])])
