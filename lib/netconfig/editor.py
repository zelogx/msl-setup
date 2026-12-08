################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: lib/netconfig/editor.py
# Purpose: State and operations of the configuration editor of
#          00_configNetwork.sh, independent of the screen
#
# Main functions:
#   - Editor.recalculate(): Proposals (AUTO) or the user's values (CUSTOM)
#     with all the derived values
#   - Editor.load_env() / apply_reference_values(): Values of a .env
#   - Editor.set_custom() / set_auto(): Mode switch (Q-09)
#   - Editor.change_num_pj(): Project count (Q-05, R-04, R-05, K-27)
#   - Editor.set_vpn_type(): VPN server type (Pritunl / NetBird)
#   - Editor.set_port() / set_nb_port() / set_field(): An edited start port
#     (Pritunl) / port (NetBird) / CUSTOM item
#   - Editor.check_before_save() / save(): The SAVE button
#
# Notes:
#   - Moved from TUIApp of 00_configNetwork.sh (work D of the refactor)
#     without changing the behavior. Nothing is drawn and nothing waits for
#     a key: confirmations are asked by the screen, errors are returned as
#     text (messages of the screen, given as the dict of one language)
################################################################################

from typing import Callable, Dict, List, Optional, Tuple

from . import derive, envfile, items, propose, rules


class Editor:
    """Values being edited: VPN type, mode, project count, ports and the configuration.

    The ports of both VPN types are kept, so switching the type back and forth
    does not lose them; only the ones of the current type are in the
    configuration (derive.apply_derived)."""

    def __init__(self, runner, lang: str, msg: Dict[str, str],
                 log: Optional[Callable[[str, str], None]] = None) -> None:
        """runner: proposals, existing networks and the .env writer
        (ConfigRunner of 00_configNetwork.sh)."""
        self.runner = runner
        self.lang = lang
        self.msg = msg
        self.log = log or (lambda level, text: None)
        self.mode = "AUTO"
        self.num_pj = items.DEFAULT_NUM_PJ
        self.ovpn_start = items.DEFAULT_OVPN_START
        self.wg_start = items.DEFAULT_WG_START
        self.vpn_type = items.VPN_TYPE_CHOICES[0]
        self.nb_tcp_port = items.DEFAULT_NB_TCP_PORT
        self.nb_udp_port = items.DEFAULT_NB_UDP_PORT
        self.config: Dict[str, str] = {}
        self.last_good_config: Dict[str, str] = {}
        self.custom_keys = [key for key, _, _ in items.CUSTOM_FIELDS]

    def recalculate(self) -> str:
        """Proposals (AUTO) or the user's values (CUSTOM) with all the derived
        values; "" or the error (the last good configuration is kept).
        propose.NoFreeNetwork / NoFreeAddress are raised (00 exits, K-06)."""
        try:
            if self.mode == "CUSTOM":
                # CUSTOM keeps the user's values (no proposal of parent CIDRs):
                # the detected values with the CUSTOM fields restored
                saved = {key: self.config[key] for key in self.custom_keys if key in self.config}
                new_config = self.runner.base_config()
                new_config.update(saved)
            else:
                # AUTO: parent CIDRs sized for NUM_PJ (2026-10-25)
                new_config = self.runner.compute_config(self.num_pj, self.ovpn_start, self.wg_start)
            self.config = new_config
            self.last_good_config = dict(new_config)
            self.apply_derived()
        except (propose.NoFreeNetwork, propose.NoFreeAddress):
            raise
        except Exception as exc:  # noqa: BLE001
            if self.last_good_config:
                self.config = dict(self.last_good_config)
            return str(exc)
        return ""

    def apply_derived(self) -> None:
        """VPN type, ports and the derived values (lib/netconfig/derive.py)."""
        self.config["VPN_TYPE"] = self.vpn_type
        if self.vpn_type == "netbird":
            self.config["NB_TCP_PORT"] = str(self.nb_tcp_port)
            self.config["NB_UDP_PORT"] = str(self.nb_udp_port)
        derive.apply_derived(self.config, self.num_pj, self.ovpn_start, self.wg_start)

    def existing_networks(self) -> List:
        """Existing networks for the checks (empty if detection fails)."""
        try:
            return self.runner.existing_networks()
        except Exception:  # noqa: BLE001
            return []

    def load_env(self, path: str) -> Tuple[bool, str]:
        """Load the configuration from a .env: (True, "") or (False, reason).

        The mode comes from CONFIG_MODE (no CONFIG_MODE: CUSTOM). AUTO takes the
        project count and the ports and calculates the rest; CUSTOM also keeps
        the editable items of the .env (a missing DNS_IP2 stays empty, a missing
        VPN_DNS_IP gets the default).
        """
        try:
            values = envfile.read_env(path)
            loaded = envfile.parse_loaded(values, self.lang)
        except (OSError, ValueError) as exc:
            self.log("WARN", f"Failed to load {path}: {exc}")
            return (False, str(exc))
        mode, num_pj = loaded.mode, loaded.num_pj
        self.mode, self.num_pj, self.ovpn_start, self.wg_start = mode, num_pj, loaded.ovpn_start, loaded.wg_start
        self.vpn_type, self.nb_tcp_port, self.nb_udp_port = loaded.vpn_type, loaded.nb_tcp_port, loaded.nb_udp_port
        if mode == "CUSTOM":
            for key in self.custom_keys:
                self.config[key] = values.get(key, "")
            if not self.config.get("VPN_DNS_IP"):
                self.config["VPN_DNS_IP"] = items.DEFAULT_VPN_DNS_IP
        self.log("INFO", f"Loaded {path} (VPN {self.vpn_type}, mode {mode}, {num_pj} projects)")
        error = self.recalculate()
        return (not error, error)

    def apply_reference_values(self, values: Dict[str, str]) -> None:
        """Show the values of a .env as they are (reference mode)."""
        self.config.update(values)
        if values.get("VPN_TYPE") in items.VPN_TYPE_CHOICES:
            self.vpn_type = values["VPN_TYPE"]
        for attr, key in (("num_pj", "NUM_PJ"), ("ovpn_start", "PF_ST_OV"), ("wg_start", "PF_ST_WG"),
                          ("nb_tcp_port", "NB_TCP_PORT"), ("nb_udp_port", "NB_UDP_PORT")):
            try:
                setattr(self, attr, int(values.get(key, "")))
            except ValueError:
                pass
        self.mode = "AUTO" if values.get("CONFIG_MODE") == "auto" else "CUSTOM"

    def set_vpn_type(self, vpn_type: str) -> None:
        """Switch the VPN server type. The networks do not change (VPN_POOL has
        the same size for both, Q-7); only the ports and pools of the type do."""
        self.vpn_type = vpn_type
        self.apply_derived()
        self.log("INFO", f"VPN type: {vpn_type}")

    def set_custom(self) -> None:
        """AUTO -> CUSTOM keeps the values."""
        self.mode = "CUSTOM"

    def set_auto(self) -> str:
        """CUSTOM -> AUTO (confirmed by the user): every value except the
        project count and the ports is proposed again (Q-09). "" or the error
        (no free network of the size; the mode stays CUSTOM)."""
        error = self.auto_proposal_error(self.num_pj, self.ovpn_start, self.wg_start)
        if error:
            return error
        self.mode = "AUTO"
        return self.recalculate()

    def auto_proposal_error(self, num_pj: int, ovpn_start: int, wg_start: int) -> str:
        """"" if AUTO can propose the parent CIDRs for num_pj, else the error."""
        try:
            self.runner.compute_config(num_pj, ovpn_start, wg_start)
        except propose.NoFreeNetwork as exc:
            self.log("WARN", str(exc))
            return self.msg["no_free_network"].format(key=exc.key, size=exc.prefix)
        return ""

    def change_num_pj(self, new_num_pj: int) -> Tuple[str, str]:
        """Change the project count: ("", warning) or (error, "") if it cannot
        be changed. The warning tells that the WireGuard ports were moved.

        - The WireGuard ports move right after the OpenVPN ports only when the
          two ranges would overlap (Q-05); the ports must fit (R-13, R-14)
        - CUSTOM: PJALL_CIDR and VPN_POOL must be large enough (R-04, R-05);
          otherwise the error shows the smallest size and a free example (K-27).
          AUTO: the parent CIDRs are proposed again, sized for the new count
          (an error if no free network of the size is found).
        """
        wg_start = self.wg_start
        ovpn_range = range(self.ovpn_start, self.ovpn_start + new_num_pj)
        # NetBird has one TCP and one UDP port whatever the project count
        pritunl = self.vpn_type != "netbird"
        adjusted = pritunl and bool(set(ovpn_range) & set(range(wg_start, wg_start + new_num_pj)))
        if adjusted:
            wg_start = self.ovpn_start + new_num_pj
        error = ""
        ok, msg = rules.check_ports(new_num_pj, self.ovpn_start, wg_start, self.lang) if pritunl else (True, "")
        if not ok:
            # Not adjusted (e.g. past 65535): the error of the current values
            error = rules.check_ports(new_num_pj, self.ovpn_start, self.wg_start, self.lang)[1] or msg
        elif self.mode == "CUSTOM":
            trial = dict(self.config)
            derive.apply_derived(trial, new_num_pj, self.ovpn_start, wg_start)
            problem = rules.size_problem(trial, new_num_pj)
            if problem:
                error = rules.check_sizes(trial, new_num_pj, self.lang)[1]
                example = self.free_network_example(problem[0], problem[2])
                if example:
                    error += " " + rules.message(self.lang, "free_example", cidr=example)
        else:
            error = self.auto_proposal_error(new_num_pj, self.ovpn_start, wg_start)
        if error:
            return (error, "")
        self.num_pj = new_num_pj
        self.wg_start = wg_start
        error = self.recalculate()
        if error:
            return (error, "")
        warning = (self.msg["port_adjusted"].format(start=wg_start, end=wg_start + new_num_pj - 1)
                   if adjusted else "")
        return ("", warning)

    def free_network_example(self, key: str, prefix: int) -> str:
        """A free /prefix network for key, found as AUTO finds its proposals
        (also avoiding ML_CIDR and the other parent CIDRs), or ""."""
        avoid = list(self.existing_networks()) + [self.config.get("ML_CIDR", "")]
        avoid += [self.config.get(k, "") for k in rules.PARENT_KEYS if k != key]
        preferred = propose.default_network_cidrs(self.num_pj)[key]
        return propose.find_free_network(prefix, [a for a in avoid if a],
                                         ranges=propose.search_order(preferred)) or ""

    def set_port(self, which: str, value: int) -> str:
        """Set the OpenVPN ("ovpn") or WireGuard ("wg") start port; "" or the
        error (R-13, R-14; the previous value is kept)."""
        attr = "ovpn_start" if which == "ovpn" else "wg_start"
        previous = getattr(self, attr)
        setattr(self, attr, value)
        ok, error = rules.check_ports(self.num_pj, self.ovpn_start, self.wg_start, self.lang)
        if not ok:
            setattr(self, attr, previous)
            return error
        self.apply_derived()
        return ""

    def set_nb_port(self, which: str, value: int) -> str:
        """Set the NetBird TCP ("tcp") or UDP ("udp") port; "" or the error
        (R-15; the previous value is kept)."""
        attr = f"nb_{which}_port"
        previous = getattr(self, attr)
        setattr(self, attr, value)
        ok, error = rules.check_nb_ports(self.nb_tcp_port, self.nb_udp_port, self.lang)
        if not ok:
            setattr(self, attr, previous)
            return error
        self.apply_derived()
        return ""

    def check_field(self, key: str, value: str) -> Tuple[bool, str]:
        """Check a CUSTOM item and the items depending on it (Q-10, lib/netconfig/rules.py)."""
        cfg = self.config or self.last_good_config
        return rules.check_change(key, value, cfg, self.existing_networks(),
                                  self.num_pj, self.ovpn_start, self.wg_start, self.lang)

    def set_field(self, key: str, value: str) -> Tuple[bool, str]:
        """Set a CUSTOM item if it passes the checks, with the derived values."""
        ok, error = self.check_field(key, value)
        if ok:
            self.config[key] = value.strip()
            self.apply_derived()
        return (ok, error)

    def ingress_ip_in_use(self, ip: str) -> bool:
        """Q-03: a changed Ingress IP may be in use (address found by the
        detection, or answers ping). False for the current value."""
        if ip == self.config.get("PT_IG_IP", ""):
            return False
        host = self.runner.host
        in_use = ip in host.used_ipv4_addresses() or host.is_reachable(ip)
        if in_use:
            self.log("WARN", f"PT_IG_IP {ip} may be in use; asking the user")
        return in_use

    def check_before_save(self, custom: bool) -> str:
        """All checks of SAVE; "" or the error. AUTO runs them too, as a
        self-check of the calculation (Q-09)."""
        ok, error = rules.check_before_save(
            self.config, self.existing_networks(), self.num_pj, self.ovpn_start, self.wg_start,
            True, self.custom_keys, self.lang)
        if ok:
            return ""
        return error if custom else self.msg["auto_check_failed"].format(error=error)

    def save(self, custom: bool) -> None:
        """Write the .env with CONFIG_MODE (raises on failure)."""
        self.config["CONFIG_MODE"] = "custom" if custom else "auto"
        self.runner.generate_env(self.config)

    def display_value(self, key: str, cfg: Optional[Dict[str, str]] = None) -> str:
        """Value shown in the preview; "(none)" for an empty optional item (DNS_IP2)."""
        cfg = self.config if cfg is None else cfg
        value = cfg.get(key, "") if cfg else ""
        if not value and key in rules.OPTIONAL_KEYS and key in cfg:
            return self.msg["value_none"]
        return value
