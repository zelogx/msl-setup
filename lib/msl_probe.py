#!/usr/bin/env python3
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2026 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: msl_probe.py
# Purpose: Client of the probe API (msl-setup-probe.zelogx.com): the
#          reachability of TCP / UDP ports from the Internet (router
#          port forwards), run on the VPN server (NetBird CT)
#
# Main functions:
#   - get_token(): A token and the public IP (client_ip) of this host
#   - check_tcp(): The probe server connects to <public IP>:<port> and sends
#                  "ZELOGX"; this host listens on the port and receives it
#   - check_udp(): The probe server sends "ZELOGX" to the UDP ports
#   - main(): Command line (one JSON line on stdout)
#
# Dependencies:
#   - python3 3.9+ (standard library only: also runs on AlmaLinux 9)
#
# Usage:
#   python3 msl_probe.py tcp <port> [-6] [--connect-only]
#     --connect-only: do not listen; OK when the probe server could connect
#     (a port already used by a server of this host, e.g. Nginx; which host
#     answered is not verified)
#   python3 msl_probe.py udp <port> [<port> ...] [-6]
#   Exit code: 0 = OK, 1 = not reachable (see "result" / "message"),
#              2 = error (the probe API failed, the port is in use, ...)
#
# Notes:
#   - A token is bound to the requester's IP and is valid for 5-10 seconds, so
#     a new token is taken right before EVERY probe request (get_token ->
#     udp_probe -> get_token -> tcp_probe), never shared between probes.
#     The listener is opened before the token is taken.
#   - The token and the probe are requested with the same address family
#     (IPv4 by default; -6 for IPv6). client_ip (the source address seen
#     by the probe server) is shown in the messages only.
#   - The probe API limits the requests per source IP, get_token included:
#     5 at once, then one per 10 seconds (6 per minute), answered with HTTP 503
#     (checked on 2026-11-30). A rate-limited request (503 or 429) is retried
#     up to RATE_LIMIT_RETRIES times after RATE_LIMIT_WAIT_SECONDS (with a new
#     token for a probe).
#   - The data sent is documented in docs/wiki/GITHUB_WIKI_DATA_SENT_*.md:
#     the magic word, the token and the port numbers. No domain name is sent.
#   - The certificate of the probe API is not verified (as curl -k of
#     lib/probe.sh): the probe server has no certificate of a public CA
#     (user decision 2026-12-06, REVIEW_NOTES F-41). Its answers decide only
#     whether the checks pass; client_ip is shown and logged, not used for DNS.
#   - MSL_PROBE_URL replaces the URL of the probe API (tests).
#   - Messages are English (logged by the caller on the host).
################################################################################

import argparse
import http.client
import json
import os
import select
import socket
import ssl
import sys
import time
import urllib.parse
from typing import Dict, List, Optional, Tuple

PROBE_URL = os.environ.get("MSL_PROBE_URL", "https://msl-setup-probe.zelogx.com")
MAGIC = "ZELOGX"
HTTP_TIMEOUT_SECONDS = 20       # the TCP probe waits up to 5 s for the connection
ACCEPT_TIMEOUT_SECONDS = 5      # after the tcp_probe answer
UDP_WAIT_SECONDS = 5            # after the udp_probe answer
# A retry sends two requests (get_token and the probe): wait for two slots
RATE_LIMIT_WAIT_SECONDS = 21
RATE_LIMIT_RETRIES = 3
RATE_LIMITED = (429, 503)


class ProbeError(Exception):
    """The probe API could not be used (exit code 2)."""


################################################################################
# Function: _connection
# Description: HTTP(S) connection to the probe API that connects with the given
#              address family only (AF_INET / AF_INET6)
################################################################################
def _connection(family: int) -> http.client.HTTPConnection:
    url = urllib.parse.urlsplit(PROBE_URL)
    host = url.hostname or ""
    port = url.port or (443 if url.scheme == "https" else 80)
    base = http.client.HTTPSConnection if url.scheme == "https" else http.client.HTTPConnection

    class FamilyConnection(base):  # type: ignore[misc, valid-type]
        def connect(self) -> None:
            last_error: Optional[OSError] = None
            for af, kind, proto, _, addr in socket.getaddrinfo(host, port, family, socket.SOCK_STREAM):
                sock = socket.socket(af, kind, proto)
                sock.settimeout(self.timeout)
                try:
                    sock.connect(addr)
                except OSError as exc:
                    sock.close()
                    last_error = exc
                    continue
                if url.scheme == "https":
                    sock = self._context.wrap_socket(sock, server_hostname=host)
                self.sock = sock
                return
            raise last_error or OSError(f"no address of {host} for the address family")

    if url.scheme == "https":
        return FamilyConnection(host, port, timeout=HTTP_TIMEOUT_SECONDS,
                                context=ssl._create_unverified_context())
    return FamilyConnection(host, port, timeout=HTTP_TIMEOUT_SECONDS)


################################################################################
# Function: _post
# Description: POST JSON to the probe API; (HTTP status, JSON body or {})
################################################################################
def _post(path: str, payload: Dict, family: int) -> Tuple[int, Dict]:
    conn = _connection(family)
    try:
        conn.request("POST", urllib.parse.urlsplit(PROBE_URL).path.rstrip("/") + path,
                     body=json.dumps(payload), headers={"Content-Type": "application/json"})
        response = conn.getresponse()
        text = response.read().decode("utf-8", "replace")
    except (OSError, http.client.HTTPException) as exc:
        raise ProbeError(f"probe API {path}: {exc}") from None
    finally:
        conn.close()
    try:
        body = json.loads(text) if text else {}
    except ValueError:
        body = {}
    return response.status, body if isinstance(body, dict) else {}


################################################################################
# Function: get_token
# Description: A new token and the public IP (client_ip) of this host. Retried
#              after RATE_LIMIT_WAIT_SECONDS when rate limited.
################################################################################
def get_token(family: int = socket.AF_INET) -> Tuple[str, str]:
    for attempt in range(RATE_LIMIT_RETRIES + 1):
        status, body = _post("/api/v1/get_token", {"magic": MAGIC}, family)
        if status in RATE_LIMITED and attempt < RATE_LIMIT_RETRIES:
            time.sleep(RATE_LIMIT_WAIT_SECONDS)
            continue
        if status != 200 or not body.get("token"):
            raise ProbeError(f"probe API get_token: HTTP {status} {body}")
        return str(body["token"]), str(body.get("client_ip", ""))
    raise ProbeError("probe API get_token: rate limited")


################################################################################
# Function: _probe
# Description: Take a new token right before the probe request and send it
#              (the token is valid for 5-10 seconds only). When rate limited,
#              wait and retry with another new token. (body, client_ip)
################################################################################
def _probe(path: str, payload: Dict, family: int) -> Tuple[Dict, str]:
    for attempt in range(RATE_LIMIT_RETRIES + 1):
        token, client_ip = get_token(family)
        status, body = _post(path, dict(payload, magic=MAGIC, token=token), family)
        if status in RATE_LIMITED and attempt < RATE_LIMIT_RETRIES:
            time.sleep(RATE_LIMIT_WAIT_SECONDS)
            continue
        if status != 200 or body.get("status") != "ok":
            raise ProbeError(f"probe API {path}: HTTP {status} {body}")
        return body, client_ip
    raise ProbeError(f"probe API {path}: rate limited")


################################################################################
# Function: _listen
# Description: Socket bound to the port on all addresses of the family
################################################################################
def _listen(kind: int, port: int, family: int) -> socket.socket:
    sock = socket.socket(family, kind)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    if family == socket.AF_INET6:
        sock.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1)
    try:
        sock.bind(("::" if family == socket.AF_INET6 else "0.0.0.0", port))
    except OSError as exc:
        sock.close()
        proto = "TCP" if kind == socket.SOCK_STREAM else "UDP"
        raise ProbeError(f"cannot listen on {proto} port {port}: {exc} (is it used by another program?)") from None
    if kind == socket.SOCK_STREAM:
        sock.listen(1)
    return sock


################################################################################
# Function: check_tcp
# Description: Listen on the TCP port, then (new token) tcp_probe: the probe
#              server connects to <public IP>:<port> and sends MAGIC.
#              result: "ok", "not_connected" (reason: timeout / refused /
#              unreachable) or "not_received" (the server connected, but not
#              to this host: the port forward goes to another device).
#              connect_only: no listener (the port is used by a server of this
#              host); "ok" when the probe server could connect.
################################################################################
def check_tcp(port: int, family: int = socket.AF_INET, connect_only: bool = False) -> Dict:
    if connect_only:
        body, client_ip = _probe("/api/v1/tcp_probe", {"port": port}, family)
        result = {"check": "tcp", "port": port, "client_ip": client_ip, "connect_only": True}
        if body.get("connected"):
            return dict(result, result="ok", message=f"the probe server connected to {client_ip}:{port}/tcp")
        reason = body.get("reason") or "unknown"
        return dict(result, result="not_connected", reason=reason,
                    message=f"the probe server could not connect to {client_ip}:{port}/tcp ({reason})")
    server = _listen(socket.SOCK_STREAM, port, family)
    try:
        body, client_ip = _probe("/api/v1/tcp_probe", {"port": port}, family)
        result = {"check": "tcp", "port": port, "client_ip": client_ip}
        if not body.get("connected"):
            reason = body.get("reason") or "unknown"
            return dict(result, result="not_connected", reason=reason,
                        message=f"the probe server could not connect to {client_ip}:{port}/tcp ({reason})")
        server.settimeout(ACCEPT_TIMEOUT_SECONDS)
        data = b""
        try:
            conn, _ = server.accept()
            with conn:
                conn.settimeout(ACCEPT_TIMEOUT_SECONDS)
                while MAGIC.encode() not in data and len(data) < 64:
                    chunk = conn.recv(64)
                    if not chunk:
                        break
                    data += chunk
        except OSError:
            pass
        if MAGIC.encode() in data:
            return dict(result, result="ok", message=f"{client_ip}:{port}/tcp reaches this host")
        return dict(result, result="not_received",
                    message=(f"the probe server connected to {client_ip}:{port}/tcp, but this host did not "
                             "receive it: the port forward may go to another device"))
    finally:
        server.close()


################################################################################
# Function: check_udp
# Description: Listen on the UDP ports, then (new token) udp_probe: the probe
#              server sends MAGIC three times to each port. A port is OK when
#              one of them is received within UDP_WAIT_SECONDS.
################################################################################
def check_udp(ports: List[int], family: int = socket.AF_INET) -> Dict:
    sockets: Dict[int, socket.socket] = {}
    try:
        for port in ports:
            sockets[port] = _listen(socket.SOCK_DGRAM, port, family)
        _, client_ip = _probe("/api/v1/udp_probe", {"ports": ports}, family)
        received = set()
        deadline = time.monotonic() + UDP_WAIT_SECONDS
        while len(received) < len(ports):
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                break
            waiting = [s for p, s in sockets.items() if p not in received]
            readable, _, _ = select.select(waiting, [], [], remaining)
            for sock in readable:
                data, _ = sock.recvfrom(1024)
                if MAGIC.encode() in data:
                    received.add(sock.getsockname()[1])
        missing = [p for p in ports if p not in received]
        result = {"check": "udp", "ports": ports, "client_ip": client_ip, "missing": missing}
        if missing:
            return dict(result, result="not_received",
                        message=f"no probe packet on UDP port(s) {missing} of {client_ip}")
        return dict(result, result="ok", message=f"UDP port(s) {ports} of {client_ip} reach this host")
    finally:
        for sock in sockets.values():
            sock.close()


################################################################################
# Function: main
# Description: Command line; prints one JSON line
################################################################################
def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Probe API client of MSL Setup")
    sub = parser.add_subparsers(dest="command", required=True)
    for name in ("tcp", "udp"):
        p = sub.add_parser(name)
        p.add_argument("-6", dest="ipv6", action="store_true", help="use IPv6 (default: IPv4)")
        if name == "tcp":
            p.add_argument("port", type=int)
            p.add_argument("--connect-only", action="store_true",
                           help="do not listen; OK if the probe server can connect")
        elif name == "udp":
            p.add_argument("ports", type=int, nargs="+")
    args = parser.parse_args(argv)
    family = socket.AF_INET6 if args.ipv6 else socket.AF_INET
    for port in ([args.port] if args.command == "tcp" else getattr(args, "ports", [])):
        if not 1024 <= port <= 65535:
            print(json.dumps({"check": args.command, "result": "error", "message": f"port {port} not in 1024-65535"}))
            return 2
    try:
        if args.command == "tcp":
            result = check_tcp(args.port, family, args.connect_only)
        else:
            result = check_udp(args.ports, family)
    except ProbeError as exc:
        print(json.dumps({"check": args.command, "result": "error", "message": str(exc)}))
        return 2
    print(json.dumps(result))
    return 0 if result["result"] == "ok" else 1


if __name__ == "__main__":
    sys.exit(main())
