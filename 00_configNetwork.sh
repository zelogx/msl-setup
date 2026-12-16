#!/usr/bin/env python3
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: 00_configNetwork.sh
# Purpose: CUI-based AUTO/CUSTOM network configuration generator (.env)
#
# Main functions/commands used:
#   - urwid (lib/netconfig_ui): The screen
#   - lib/netconfig: Host facts, proposals, derived values, checks, .env (Python)
#
# Dependencies:
#   - Python 3.10+ (Proxmox VE 9: 3.13)
#   - lib/common.sh
#   - lib/netconfig/ (Python package: .env read / write)
#   - lib/netconfig_ui/ (Python package: the screen; python3-urwid)
#
# Usage:
#   ./00_configNetwork.sh [en|jp]
#
# Notes:
#   - AUTO mode: only NUM_PJ and port ranges are input
#   - CUSTOM mode: PJALL_CIDR, VPN_POOL, VPNDMZ_CIDR, the Pritunl Ingress IP and
#     DNS are also editable (VPNDMZ_GW / PT_EG_IP are calculated)
#   - Existing shell scripts are NOT modified
################################################################################

import importlib
import importlib.util
import json
import os
import re
import shutil
import ssl
import subprocess
import sys
import termios
import time
import tty
import urllib.error
import urllib.parse
import urllib.request
import uuid
from datetime import datetime
from typing import Dict, List, Tuple
from ipaddress import IPv4Network

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = SCRIPT_DIR

# Logic independent of the screen (lib/netconfig). No __pycache__ in the
# installation directory (it would also end up in release archives).
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(SCRIPT_DIR, "lib"))
from netconfig import editor, envfile, host, items, propose, rules  # noqa: E402
# Messages of the screen (no urwid: imported before the packages are installed)
from netconfig_ui import messages  # noqa: E402

# Generate a single timestamp for this entire session (all subprocess.run calls will share it)
MSL_TIMESTAMP = datetime.now().strftime("%Y%m%d_%H%M%S")

MSL_LOG = os.path.join(os.path.dirname(os.path.abspath(__file__)), "logs", f"msl-setup_{MSL_TIMESTAMP}.log")

def _mlog(level: str, msg: str) -> None:
    """Write a structured log entry to the shared MSL log file.

    Uses the same format as lib/common.sh: [LEVEL] [YYYY-MM-DD HH:MM:SS] message
    """
    timestamp = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    line = f"[{level}] [{timestamp}] {msg}\n"
    try:
        os.makedirs(os.path.dirname(MSL_LOG), exist_ok=True)
        with open(MSL_LOG, "a") as f:
            f.write(line)
    except Exception:
        pass


def _msl_version() -> str:
    """Version of these files (the file VERSION), or "" when it cannot be read."""
    try:
        with open(os.path.join(PROJECT_ROOT, "VERSION"), encoding="utf-8") as f:
            return f.readline().strip()
    except OSError:
        return ""


def _timed(what: str, func, *args, **kwargs):
    """Run func, logging its start, end and duration (K-21)."""
    _mlog("INFO", f"{what} started")
    start = time.monotonic()
    try:
        return func(*args, **kwargs)
    finally:
        _mlog("INFO", f"{what} finished ({int((time.monotonic() - start) * 1000)} ms)")

# Defaults (lib/netconfig/items.py; names kept for the tests and tools)
DEFAULT_NUM_PJ = items.DEFAULT_NUM_PJ
DEFAULT_OVPN_START = items.DEFAULT_OVPN_START
DEFAULT_WG_START = items.DEFAULT_WG_START

LANG_EN = "en"
LANG_JP = "jp"
UUID_FILE_PATH = os.path.join(SCRIPT_DIR, ".uuid")
MSL_SYSTEM_UUID = ""
PROBE_TOKEN_API_URL = "https://msl-setup-probe.zelogx.com/api/v1/get_token"

# Packages installed by 00 when missing: commands used by 01 / 02 / 99, and
# the Python modules of the screen (imported after the installation)
REQUIRED_CMD_PACKAGE_MAP = {
    "jq": "jq",
}
REQUIRED_MODULE_PACKAGE_MAP = {
    "urwid": "python3-urwid",
}

PACKAGE_INSTALL_FAILURE_MESSAGES = {
    LANG_EN: (
        "Failed to install required packages.\n"
        "Please check internet connectivity and repository settings "
        "(for example, no-subscription repository configuration), "
        "or simply rerun this script after a short wait."
    ),
    LANG_JP: (
        "必要パッケージの導入に失敗しました。\n"
        "インターネット接続やリポジトリ設定"
        "（例: no-subscription repository の設定漏れ）を確認してください。"
        "時間をおいて再実行すると解消する場合もあります。"
    ),
}

PACKAGE_INSTALL_PROGRESS_MESSAGES = {
    LANG_EN: "Installing required packages...",
    LANG_JP: "必要パッケージをインストール中...",
}

UUID_SAVE_FAILURE_MESSAGES = {
    LANG_EN: "Failed to save file ({reason})",
    LANG_JP: "ファイルの保存に失敗しました（{reason}）",
}

# Install state of MSL Setup (see docs/specs/00_configNetwork_current_spec.md 8.4).
# sdn_backup/.backup_complete is created by 0102 before it changes anything and
# removed only by a successful 0102 --restore, so it marks "installed from this
# directory". /etc/pve/mslsetup/.env is placed by 0103 (shared in the cluster)
# and removed by 0103 --restore: its presence means "installed", its absence
# does not mean "not installed".
SDN_BACKUP_FLAG_PATH = os.path.join(SCRIPT_DIR, "sdn_backup", ".backup_complete")
SDN_BACKUP_ENV_PATH = os.path.join(SCRIPT_DIR, "sdn_backup", ".env")
SHARED_ENV_PATH = "/etc/pve/mslsetup/.env"
PVE_SDN_ZONES_CFG = "/etc/pve/sdn/zones.cfg"
PVE_SDN_VNETS_CFG = "/etc/pve/sdn/vnets.cfg"
PVE_CLUSTER_FW = "/etc/pve/firewall/cluster.fw"

# Names reserved for MSL Setup. Keep in sync with MSL_ZONE_NAME_REGEX /
# MSL_VNET_NAME_REGEX / MSL_IPSET_NAME_REGEX in lib/sdn_backup_restore.sh.
MSL_ZONE_NAME_RE = re.compile(r"^(vpndmz|devpj[0-9]{2})$")
MSL_VNET_NAME_RE = host.MSL_VNET_NAME_RE
MSL_IPSET_NAME_RE = re.compile(r"^(devpjs|mainlan|vpn_guest_pool|all_private_ip|vxlan_peers)$")

INSTALL_STATE_MESSAGES = {
    LANG_EN: {
        "old_backup": (
            "MSL Setup is installed from this directory, but the SDN backup (sdn_backup/) has no .env.\n"
            "It was installed by an older version of MSL Setup. Run ./01_networkSetup.sh --restore\n"
            "(or ./99_uninstall.sh) with the version used for the install first, then use this version."
        ),
        "old_version": (
            "MSL Setup is installed from this directory by an older version of MSL Setup\n"
            "(the .env in the SDN backup (sdn_backup/) is of an older format).\n"
            "Run ./99_uninstall.sh with the version used for the install first, then install this version."
        ),
        "other_node": (
            "MSL Setup is already installed on node {ip}.\n"
            "Run 00_configNetwork.sh on that node, in the directory where 01_networkSetup.sh was run."
        ),
        "other_dir": (
            "MSL Setup is already installed on this node from another directory.\n"
            "Run 00_configNetwork.sh in the directory where 01_networkSetup.sh was run."
        ),
        "reserved": (
            "Names reserved for MSL Setup already exist: {names}\n"
            "Check the following, then run 00_configNetwork.sh again:\n"
            "  - MSL Setup is installed from another directory or node: run 00_configNetwork.sh there.\n"
            "  - 01_networkSetup.sh or its restore stopped halfway: run it again in that directory.\n"
            "  - You created objects with these names: rename or delete them."
        ),
    },
    LANG_JP: {
        "old_backup": (
            "MSL Setup はこのディレクトリから導入済みですが、SDN のバックアップ（sdn_backup/）に .env がありません。\n"
            "以前の版の MSL Setup で導入しています。導入したときの版で ./01_networkSetup.sh --restore\n"
            "（または ./99_uninstall.sh）を実行してから、この版を使ってください。"
        ),
        "old_version": (
            "MSL Setup は、このディレクトリから以前の版の MSL Setup で導入されています\n"
            "（SDN のバックアップ（sdn_backup/）の .env の形式が古い）。\n"
            "導入したときの版で ./99_uninstall.sh を実行してから、この版を導入し直してください。"
        ),
        "other_node": (
            "MSL Setup は、ノード {ip} で導入済みです。\n"
            "そのノードの、01_networkSetup.sh を実行したディレクトリで 00_configNetwork.sh を実行してください。"
        ),
        "other_dir": (
            "MSL Setup は、このノードの別のディレクトリから導入済みです。\n"
            "01_networkSetup.sh を実行したディレクトリで 00_configNetwork.sh を実行してください。"
        ),
        "reserved": (
            "MSL Setup が予約している名前が、すでに存在します: {names}\n"
            "次を確認してから、00_configNetwork.sh を実行し直してください。\n"
            "  - MSL Setup を別のディレクトリやノードで導入している: そこで 00_configNetwork.sh を実行する\n"
            "  - 01_networkSetup.sh やその restore が途中で止まった: そのディレクトリで実行し直す\n"
            "  - ご自身で同じ名前のものを作った: 名前を変えるか削除する"
        ),
    },
}

MESSAGES = messages.MESSAGES


CEPH_NOTICE = {
    LANG_JP: """警告: Cephストレージを検出しました
MSL Setup は Proxmox Firewall を有効化します。
**Proxmox のストレージとして Ceph を利用している場合、**既存の通信要件によっては、MSL Setup 実行後にストレージへアクセスできなくなる可能性があります。
そのような環境では、MSL Setup 実行前に、必要な通信を許可する Datacenter レベルの Firewall ルールを事前に追加しておくことをお勧めします。

以下は一般的な Ceph 構成における参考例です。
実際に必要な設定は環境ごとに異なるため、詳細はご利用中の構成に合わせて調整してください。

IPSetのサンプル:
Datacenter -> Firewall -> IPSET -> Create
Name: ceph_peers
Datacenter -> Firewall -> IPSET -> ceph_peers -> IP/CIDR Add
192.168.77.60/32  <-- cephノードのIPアドレスを設定
192.168.77.61/32  <-- cephノードのIPアドレスを設定
192.168.77.62/32  <-- cephノードのIPアドレスを設定

FWルールのサンプル:
Datacenter -> Firewall -> Add
Enabled  Type  Action  Protocol  Source      Destination  D.Port     Comment
-------  ----  ------  --------  ----------  -----------  ---------  -------------
Yes      in    ACCEPT  tcp       ceph_peers  ceph_peers   6800:7300  Ceph OSD
Yes      in    ACCEPT  tcp       ceph_peers  ceph_peers   6789       Ceph Monitor1
Yes      in    ACCEPT  tcp       ceph_peers  ceph_peers   3300       Ceph Monitor2

Press any key to continue.""",
    LANG_EN: """Important Notice: Ceph storage was detected.
MSL Setup enables the Proxmox Firewall.
If your Proxmox environment uses Ceph as Proxmox storage, storage access may become unavailable after running MSL Setup, depending on the existing communication requirements.
In such environments, we recommend adding Datacenter-level firewall rules in advance to allow the required storage communication before running MSL Setup.

The following is a reference example for a typical Ceph configuration.
Actual requirements may vary depending on your environment, so please adjust the settings to match your existing configuration.

Example IPSet:
Datacenter -> Firewall -> IPSET -> Create
Name: ceph_peers
Datacenter -> Firewall -> IPSET -> ceph_peers -> IP/CIDR Add
192.168.77.60/32  <-- Replace with your Ceph node IP address
192.168.77.61/32  <-- Replace with your Ceph node IP address
192.168.77.62/32  <-- Replace with your Ceph node IP address

Example Rules:
Datacenter -> Firewall -> Add
Enabled  Type  Action  Protocol  Source      Destination  D.Port     Comment
-------  ----  ------  --------  ----------  -----------  ---------  -------------
Yes      in    ACCEPT  tcp       ceph_peers  ceph_peers   6800:7300  Ceph OSD
Yes      in    ACCEPT  tcp       ceph_peers  ceph_peers   6789       Ceph Monitor1
Yes      in    ACCEPT  tcp       ceph_peers  ceph_peers   3300       Ceph Monitor2

Press any key to continue.""",
}


def _wait_for_any_key() -> None:
    """Wait for a single keypress without requiring Enter."""
    if not sys.stdin.isatty():
        return

    fd = sys.stdin.fileno()
    old_settings = termios.tcgetattr(fd)
    try:
        tty.setraw(fd)
        sys.stdin.read(1)
    finally:
        termios.tcsetattr(fd, termios.TCSADRAIN, old_settings)
    print("", flush=True)


def _check_ceph_installed() -> bool:
    """Return True when `pveceph status` exits successfully."""
    try:
        result = subprocess.run(
            ["pveceph", "status"],
            cwd=SCRIPT_DIR,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            text=True,
            check=False,
        )
        return result.returncode == 0
    except Exception:
        return False


def _show_ceph_notice(lang: str) -> None:
    notice = CEPH_NOTICE.get(lang, CEPH_NOTICE[LANG_EN])
    print(notice, flush=True)
    _wait_for_any_key()


def _make_host():
    """Facts of this host (lib/netconfig/host.py). Tests and tools replace it."""
    return host.SystemHost(log=_mlog)


HOST_FACTORY = _make_host


def svg_template_path(vpn_type: str, num_pj: str) -> str:
    """Network diagram template of the VPN type and project count. The NetBird
    templates (zelogx-MSL-Setup-netbird-template-<N>.svg) are made by the user
    from the Pritunl ones (Q-11 of the NetBird plan)."""
    prefix = "zelogx-MSL-Setup-netbird-template" if vpn_type == "netbird" else "zelogx-MSL-Setup-template"
    return os.path.join(SCRIPT_DIR, "docs", "assets", f"{prefix}-{num_pj}.svg")


class ConfigRunner:
    """Proposals, existing networks and the .env / SVG generation for the TUI."""

    def __init__(self, lang: str) -> None:
        self.lang = lang
        self.host = HOST_FACTORY()
        self._base_config: Dict[str, str] = {}  # proposals, calculated once

    def existing_networks(self) -> List["host.ExistingNetwork"]:
        """Existing networks with their sources (detected once, then cached)."""
        return self.host.existing_networks()

    def get_existing_networks(self) -> List[str]:
        """CIDRs of the existing networks."""
        return [n.cidr for n in self.existing_networks()]

    def base_config(self) -> Dict[str, str]:
        """Proposals that do not depend on NUM_PJ (detected and proposed once).
        Raises propose.NoFreeAddress when no Ingress IP is free."""
        if not self._base_config:
            self._base_config = _timed("Proposing the configuration", propose.base_proposal,
                                       self.host, log=_mlog)
        return dict(self._base_config)

    def compute_config(self, num_pj: int, ovpn_start: int, wg_start: int) -> Dict[str, str]:
        """Proposals (lib/netconfig/propose.py), with the parent CIDRs sized for
        NUM_PJ and all the derived values. Raises propose.NoFreeNetwork /
        propose.NoFreeAddress when nothing free is found."""
        return propose.compute_config(self.base_config(), self.existing_networks(), num_pj,
                                      ovpn_start, wg_start, log=_mlog)

    def generate_env(self, config: Dict[str, str]) -> None:
        """Generate .env in the installation directory (lib/netconfig/envfile.py)."""
        envfile.write_env(config, SCRIPT_DIR, log=_mlog)

    def svg_template_available(self, vpn_type: str, num_pj: int) -> bool:
        """True if the network diagram template of the VPN type exists (the
        diagram is not offered without it)."""
        return os.path.isfile(svg_template_path(vpn_type, str(num_pj)))

    def generate_svg(self) -> None:
        """Generate SVG network diagram and update Proxmox notes (pure Python implementation)."""
        import re
        import shutil
        import socket
        
        # Paths
        env_file = os.path.join(SCRIPT_DIR, ".env")
        output_dir = os.path.join(SCRIPT_DIR, "docs", "generated")
        output_file = os.path.join(output_dir, "network-diagram.svg")
        
        # Read .env file
        if not os.path.isfile(env_file):
            raise RuntimeError(f".env file not found: {env_file}")
        
        env_vars = {}
        with open(env_file, "r", encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                if "=" in line:
                    key, value = line.split("=", 1)
                    # Remove quotes
                    value = value.strip('"').strip("'")
                    env_vars[key.strip()] = value
        
        # Get NUM_PJ to select template
        num_pj = env_vars.get("NUM_PJ", "8")
        template_file = svg_template_path(env_vars.get("VPN_TYPE", ""), num_pj)
        
        if not os.path.isfile(template_file):
            raise RuntimeError(f"SVG template not found: {template_file} (NUM_PJ={num_pj})")
        
        # Read template
        with open(template_file, "r", encoding="utf-8") as f:
            svg_content = f.read()
        
        # Replace all placeholders ${VAR} with values from .env
        for key, value in env_vars.items():
            placeholder = f"${{{key}}}"
            svg_content = svg_content.replace(placeholder, value)
        
        # Create output directory
        os.makedirs(output_dir, exist_ok=True)
        
        # Write SVG file
        with open(output_file, "w", encoding="utf-8") as f:
            f.write(svg_content)
        
        # Copy SVG to Proxmox web directory
        svg_web_name = "msl-setup-network-diagram.svg"
        svg_web_path = f"/usr/share/pve-manager/images/{svg_web_name}"
        
        try:
            shutil.copy2(output_file, svg_web_path)
            os.chmod(svg_web_path, 0o644)
        except Exception as e:
            raise RuntimeError(f"Failed to copy SVG to {svg_web_path}: {e}")
        
        # Update Proxmox notes
        node_name = socket.gethostname()
        
        # Get current notes via pvesh
        result = subprocess.run(
            ["pvesh", "get", f"/nodes/{node_name}/config", "--output-format", "json"],
            capture_output=True,
            text=True
        )
        
        existing_notes = ""
        if result.returncode == 0:
            try:
                import json
                data = json.loads(result.stdout)
                existing_notes = data.get("description", "").rstrip()
            except:
                pass
        
        # Create new notes content
        new_content = f"""
---
MSL Setup - Network Diagram

<img src="/pve2/images/{svg_web_name}">"""
        
        # Remove existing MSL Setup diagram block if present
        if "msl-setup-network-diagram.svg" in existing_notes or "MSL Setup - Network Diagram" in existing_notes:
            # Remove from marker to end
            lines = existing_notes.split("\n")
            new_lines = []
            skip = False
            for line in lines:
                if "MSL Setup - Network Diagram" in line:
                    skip = True
                if not skip:
                    new_lines.append(line)
            # Remove trailing separator if present
            while new_lines and new_lines[-1].strip() == "---":
                new_lines.pop()
            existing_notes = "\n".join(new_lines)
        
        full_notes = existing_notes + new_content
        
        # Update notes via pvesh
        result = subprocess.run(
            ["pvesh", "set", f"/nodes/{node_name}/config", "--description", full_notes],
            capture_output=True,
            text=True
        )
        
        if result.returncode != 0:
            raise RuntimeError(f"Failed to update Proxmox notes: {result.stderr}")



def _read_lines(path: str) -> List[str]:
    """Return the lines of a file, or an empty list if it cannot be read."""
    try:
        with open(path, "r", encoding="utf-8") as f:
            return f.read().splitlines()
    except OSError:
        return []


def _find_reserved_names() -> List[str]:
    """Return MSL reserved names that already exist ("zone:vpndmz", ...).

    Reads the Proxmox configuration files (no pvesh): SDN zones / VNets and
    the IPSets of the datacenter firewall.
    """
    found: List[str] = []
    for line in _read_lines(PVE_SDN_ZONES_CFG):
        m = re.match(r"^[a-z]+:\s*(\S+)\s*$", line)
        if m and MSL_ZONE_NAME_RE.match(m.group(1)):
            found.append(f"zone:{m.group(1)}")
    for line in _read_lines(PVE_SDN_VNETS_CFG):
        m = re.match(r"^vnet:\s*(\S+)\s*$", line)
        if m and MSL_VNET_NAME_RE.match(m.group(1)):
            found.append(f"vnet:{m.group(1)}")
    for line in _read_lines(PVE_CLUSTER_FW):
        m = re.match(r"^\[IPSET\s+(\S+)\]", line, re.IGNORECASE)
        if m and MSL_IPSET_NAME_RE.match(m.group(1)):
            found.append(f"ipset:{m.group(1)}")
    return found


def _local_ipv4_addresses() -> List[str]:
    """Return the IPv4 addresses (without prefix) of this node."""
    return host.SystemHost(log=_mlog).local_ipv4_addresses()


def _detect_install_state(lang: str) -> Tuple[str, str]:
    """Decide how 00 runs (spec 8.4).

    Returns ("reference", <.env to show>), ("exit", <message>) or ("edit", "").
    """
    msgs = INSTALL_STATE_MESSAGES.get(lang, INSTALL_STATE_MESSAGES[LANG_EN])
    if os.path.isfile(SDN_BACKUP_FLAG_PATH):
        if not os.path.isfile(SDN_BACKUP_ENV_PATH):
            return "exit", msgs["old_backup"]
        try:
            backup_version = envfile.read_env(SDN_BACKUP_ENV_PATH).get("ENV_VERSION", "")
        except OSError:
            backup_version = ""
        if backup_version != items.ENV_VERSION:
            # Installed by an older version (no backward compatibility, Q-4)
            return "exit", msgs["old_version"]
        return "reference", SDN_BACKUP_ENV_PATH
    if os.path.isfile(SHARED_ENV_PATH):
        try:
            installed_ip = envfile.read_env(SHARED_ENV_PATH).get("PVE_IP", "")
        except OSError:
            installed_ip = ""
        if installed_ip and installed_ip in _local_ipv4_addresses():
            return "exit", msgs["other_dir"]
        return "exit", msgs["other_node"].format(ip=installed_ip or "?")
    names = _find_reserved_names()
    if names:
        return "exit", msgs["reserved"].format(names=", ".join(names))
    return "edit", ""


def _check_vmbr0_single_ipv4() -> None:
    """Check that vmbr0 has exactly one IPv4 address.
    
    Exit with error if none or multiple IPv4 addresses detected.
    """
    result = subprocess.run(
        ["bash", "-c", "ip -4 -o addr show dev vmbr0 scope global | awk '{print $4}'"],
        capture_output=True,
        text=True,
        cwd=SCRIPT_DIR
    )
    ips = [ip.strip() for ip in result.stdout.strip().split('\n') if ip.strip()]
    
    if len(ips) == 0:
        print()
        print("No IPv4 address detected on vmbr0.")
        print("MSL Setup cannot safely determine the management IP.")
        print("Please configure vmbr0 with one IPv4 address and run 00_configNetwork.sh again.")
        print()
        sys.exit(1)

    if len(ips) > 1:
        print()
        print("Detected multiple IPv4 addresses on vmbr0.")
        print("MSL Setup cannot safely determine which address is the intended management IP.")
        print("Please temporarily remove extra test/migration IPs and run 00_configNetwork.sh again.")
        print()
        sys.exit(1)


def _missing_packages() -> List[str]:
    """Packages of the missing commands and Python modules."""
    packages = {pkg for cmd, pkg in REQUIRED_CMD_PACKAGE_MAP.items() if shutil.which(cmd) is None}
    packages |= {pkg for module, pkg in REQUIRED_MODULE_PACKAGE_MAP.items()
                 if importlib.util.find_spec(module) is None}
    return sorted(packages)


def _ensure_required_packages(lang: str) -> bool:
    """Ensure required system packages are installed via apt on Proxmox."""
    packages = _missing_packages()
    if not packages:
        return True

    env = os.environ.copy()
    env["DEBIAN_FRONTEND"] = "noninteractive"

    print()
    print(PACKAGE_INSTALL_PROGRESS_MESSAGES.get(lang, PACKAGE_INSTALL_PROGRESS_MESSAGES[LANG_EN]))
    print()

    try:
        subprocess.run(
            ["apt", "update", "-y"],
            capture_output=True,
            text=True,
            check=True,
            cwd=SCRIPT_DIR,
            env=env,
        )
        subprocess.run(
            ["apt", "install", "-y", *packages],
            capture_output=True,
            text=True,
            check=True,
            cwd=SCRIPT_DIR,
            env=env,
        )
    except subprocess.CalledProcessError as exc:
        stderr_text = (exc.stderr or "").strip()
        _mlog("ERROR", f"Failed to install required packages ({' '.join(packages)}): {stderr_text}")
        print()
        print(PACKAGE_INSTALL_FAILURE_MESSAGES.get(lang, PACKAGE_INSTALL_FAILURE_MESSAGES[LANG_EN]))
        print()
        return False

    importlib.invalidate_caches()
    still_missing = _missing_packages()
    if still_missing:
        _mlog("ERROR", f"Required packages are still missing after installation: {' '.join(still_missing)}")
        print()
        print(PACKAGE_INSTALL_FAILURE_MESSAGES.get(lang, PACKAGE_INSTALL_FAILURE_MESSAGES[LANG_EN]))
        print()
        return False

    return True


def _load_or_create_system_uuid(lang: str) -> bool:
    """Load .uuid if exists, otherwise generate and persist a new UUID."""
    global MSL_SYSTEM_UUID

    if os.path.isfile(UUID_FILE_PATH):
        try:
            existing_uuid = ""
            with open(UUID_FILE_PATH, "r", encoding="utf-8") as f:
                existing_uuid = f.read().strip()
            if existing_uuid:
                MSL_SYSTEM_UUID = existing_uuid
                os.environ["MSL_UUID"] = MSL_SYSTEM_UUID
                return True
        except OSError as exc:
            _mlog("WARN", f"Failed to read .uuid file; regenerating UUID: {exc}")

    new_uuid = str(uuid.uuid4())

    try:
        with open(UUID_FILE_PATH, "w", encoding="utf-8") as f:
            f.write(f"{new_uuid}\n")
    except OSError as exc:
        reason = str(exc)
        _mlog("ERROR", f"Failed to save .uuid file: {reason}")
        print()
        print(UUID_SAVE_FAILURE_MESSAGES.get(lang, UUID_SAVE_FAILURE_MESSAGES[LANG_EN]).format(reason=reason))
        print()
        return False

    MSL_SYSTEM_UUID = new_uuid
    os.environ["MSL_UUID"] = MSL_SYSTEM_UUID
    return True


def _post_start_probe(system_uuid: str) -> None:
    """Post startup probe event with UUID. Non-fatal on failures."""
    src_value = f"{system_uuid}_00_start"
    query = urllib.parse.urlencode({"src": src_value})
    endpoint = f"{PROBE_TOKEN_API_URL}?{query}"
    body = json.dumps({"magic": "ZELOGX"}).encode("utf-8")
    request = urllib.request.Request(
        endpoint,
        data=body,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    ssl_context = ssl._create_unverified_context()

    try:
        with urllib.request.urlopen(request, timeout=8, context=ssl_context) as response:
            _mlog("INFO", f"Probe token request sent successfully (status={response.status})")
    except (urllib.error.URLError, urllib.error.HTTPError, TimeoutError) as exc:
        _mlog("WARN", f"Probe token request failed: {exc}")


def main() -> int:
    lang = LANG_EN
    if len(sys.argv) > 1:
        arg = sys.argv[1].strip().lower()
        if arg in (LANG_EN, LANG_JP):
            lang = arg
        else:
            print("Usage: ./00_configNetwork.sh [en|jp]")
            return 1

    # Installed already: reference (read-only) mode, or guidance and exit.
    # Decided first (needs only Python and ip), so that the guidance cases
    # exit without installing packages, creating .uuid or sending the probe.
    version = _msl_version()
    _mlog("INFO", f"MSL Setup version: {version or 'unknown'} ({PROJECT_ROOT})")
    state, detail = _detect_install_state(lang)
    _mlog("INFO", f"Install state: {state} {detail.splitlines()[0] if detail else ''}")
    if state == "exit":
        print()
        print(detail)
        print()
        return 1
    reference_env = detail if state == "reference" else ""

    if not _ensure_required_packages(lang):
        return 1

    if not _load_or_create_system_uuid(lang):
        return 1

    _post_start_probe(MSL_SYSTEM_UUID)

    if not reference_env:
        # Check vmbr0 has exactly one IPv4 before proceeding
        _check_vmbr0_single_ipv4()

        if _check_ceph_installed():
            _show_ceph_notice(lang)

    if not reference_env:
        print(MESSAGES[lang]["status_calc"])
    # The screen (urwid): imported after the packages are installed
    from netconfig_ui import app as tui

    env_path = os.path.join(SCRIPT_DIR, ".env")
    try:
        app = tui.App(ConfigRunner(lang), lang, MESSAGES[lang], version=version,
                      env_path="" if reference_env or not os.path.isfile(env_path) else env_path,
                      reference_env=reference_env, log=_mlog, timed=_timed)
        tui.run(app)
    except KeyboardInterrupt:
        return 130
    except propose.NoFreeNetwork as exc:
        _mlog("ERROR", str(exc))
        print(MESSAGES[lang]["no_free_network"].format(key=exc.key, size=exc.prefix))
        return 1
    except propose.NoFreeAddress as exc:
        _mlog("ERROR", str(exc))
        print(MESSAGES[lang]["no_free_address"].format(key=exc.key, cidr=exc.cidr))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
