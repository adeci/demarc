#!/usr/bin/env python3
"""Sends real packets through the router's table inet demarc and checks that each does what the site says.

Run as root of a network namespace of its own (unshare -Urn), which plays the router. Each VLAN, the internet and
the tailnet get a namespace joined to it by a veth whose router end has the name the table matches on. What should
happen is worked out from the site alone, never from the table.
"""

import argparse
import ipaddress
import itertools
import json
import os
import socket
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("router", type=Path, help="JSON of { site, hostName, ssh, tailscale }")
parser.add_argument("table", type=Path, help="the content of table inet demarc")
parser.add_argument("--mutations", type=Path, help="JSON list of { id, find, replace }, each of which must be caught")
args = parser.parse_args()
start = time.monotonic()

facts = json.loads(args.router.read_text())
site, router, ssh, tailscale = facts["site"], facts["hostName"], facts["ssh"], facts["tailscale"]
vlans, hosts = site["lan"]["vlans"], site["lan"]["hosts"]
(uplink,) = site["router"]["uplinks"].values()
table = args.table.read_text()

# Ports the table gives no meaning to.
UDP, TCP = 9, 443
WAN, INTERNET = "198.51.100.1", "198.51.100.2"
ECHO = b"\x08\0\0\0\0\0\0\0"

client = {name: vlan["dhcpPool"]["start"] for name, vlan in vlans.items()}
reached = sorted({host for vlan in vlans.values() for host in vlan["reaches"]["hosts"]})

# Each namespace the router has a veth to: its router end's name and address, prefix length, far addresses, far routes.
links = {
    name: (
        vlan["interface"],
        vlan["gateway"],
        ipaddress.ip_network(vlan["cidr"]).prefixlen,
        [client[name], *(hosts[host]["ip"] for host in reached if hosts[host]["vlan"] == name)],
        [f"default via {vlan['gateway']}"],
    )
    for name, vlan in vlans.items()
}
links["internet"] = (uplink["interface"], WAN, 24, [INTERNET], [f"{vlan['cidr']} via {WAN}" for vlan in vlans.values()])
if tailscale:
    tailnet = ipaddress.ip_network(site["tailnet"]["cidr"])
    TAILNET, PEER = str(tailnet[1]), str(tailnet[2])
    links["tailnet"] = (tailscale["interface"], TAILNET, tailnet.prefixlen, [PEER], [f"default via {TAILNET}"])


@dataclass
class Probe:
    source: str
    address: str
    to: str
    lands: str
    target: str
    proto: str
    port: int
    should: bool
    nat: str | None = None

    def __str__(self) -> str:
        return f"{self.source} -> {self.to} {self.proto} {self.port if self.proto != 'icmp' else 'echo'}"


def reaches(source: str, vlan: str) -> bool:
    but = vlans[source]["reaches"]["everythingBut"]
    return but is not None and vlan not in but


probes = []
for source, vlan in vlans.items():
    anywhere = vlan["reaches"]["everythingBut"] is not None
    online = anywhere or vlan["reaches"]["wan"]
    out = [(other, other, client[other], "udp", UDP, reaches(source, other)) for other in vlans if other != source]
    # Over TCP too, whose answers come back only as established traffic.
    out += [("internet", "internet", INTERNET, proto, port, online, WAN) for proto, port in [("udp", UDP), ("tcp", TCP)]]
    if tailscale:
        out.append(("tailnet", "tailnet", PEER, "udp", UDP, anywhere))
    for host, allowed in vlan["reaches"]["hosts"].items():
        other, address, ports = hosts[host]["vlan"], hosts[host]["ip"], allowed["tcp"]
        out += [(host, other, address, "tcp", port, True) for port in ports]
        # The port above each listed one, where an off-by-one or a range would leak.
        out += [(host, other, address, "tcp", port + 1, reaches(source, other)) for port in ports if port + 1 not in ports]
        out.append((other, other, client[other], "tcp", ports[0], reaches(source, other)))
    services = [("udp", 53, True), ("udp", 67, True), ("tcp", 53, True), ("udp", 123, vlan["ntp"]), ("udp", UDP, False)]
    services += [("tcp", port, vlan["admin"]) for port in ssh] + [("icmp", 0, True)]
    out += [(router, router, vlan["gateway"], proto, port, should) for proto, port, should in services]
    probes += [Probe(source, client[source], *probe) for probe in out]

closed = [("udp", 53), ("tcp", 53)] + [("tcp", port) for port in ssh]
out = [(router, router, WAN, proto, port, False) for proto, port in closed]
if tailscale:
    out.append((router, router, WAN, "udp", tailscale["port"], True))
out += [(other, other, client[other], "udp", UDP, False) for other in vlans]
probes += [Probe("internet", INTERNET, *probe) for probe in out]

if tailscale:
    out = [(other, other, client[other], "udp", UDP, vlan["tailnet"]) for other, vlan in vlans.items()]
    admin = [("udp", UDP)] + [("tcp", port) for port in ssh[:1]]
    out += [(router, router, TAILNET, proto, port, True) for proto, port in admin]
    probes += [Probe("tailnet", PEER, *probe) for probe in out]

# The router itself: over loopback, and out to the internet, whose answers come back only as established traffic.
probes.append(Probe(router, "127.0.0.1", "loopback", router, "127.0.0.1", "udp", UDP, True))
probes.append(Probe(router, WAN, "internet", "internet", INTERNET, "tcp", TCP, True))

spaces = {router: os.open("/proc/thread-self/ns/net", os.O_RDONLY)}


def enter(space: str) -> None:
    os.setns(spaces[space], os.CLONE_NEWNET)


def ip(space: str, commands: list[str]) -> None:
    enter(space)
    subprocess.run(["ip", "-batch", "-"], input="\n".join(commands), text=True, check=True)


for name in links:
    os.unshare(os.CLONE_NEWNET)
    spaces[name] = os.open("/proc/thread-self/ns/net", os.O_RDONLY)
    enter(router)

commands = ["link set lo up"]
for name, (interface, address, prefix, _, _) in links.items():
    commands += [
        f"link add {interface} type veth peer name eth0 netns /proc/{os.getpid()}/fd/{spaces[name]}",
        f"addr add {address}/{prefix} dev {interface}",
        f"link set {interface} up",
    ]
ip(router, [*commands, f"route add default via {INTERNET}"])
Path("/proc/sys/net/ipv4/ip_forward").write_text("1")
for name, (_, _, prefix, addresses, routes) in links.items():
    commands = [f"addr add {address}/{prefix} dev eth0" for address in addresses] + ["link set eth0 up"]
    ip(name, commands + [f"route add {route}" for route in routes])
    # The echo probes use ping sockets, which only the groups in this range may open.
    Path("/proc/sys/net/ipv4/ping_group_range").write_text("0 0")

listeners = {}
for probe in probes:
    if probe.proto != "icmp" and (probe.lands, probe.proto, probe.port) not in listeners:
        enter(probe.lands)
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM if probe.proto == "tcp" else socket.SOCK_DGRAM)
        sock.bind(("0.0.0.0", probe.port))
        if probe.proto == "tcp":
            sock.listen()
        sock.setblocking(False)
        listeners[probe.lands, probe.proto, probe.port] = sock

# Each probe sends from a port never used before, so no connection tracked under an earlier table decides its fate.
targeted = {probe.port for probe in probes}
ports = (port for port in itertools.count(10000) if port not in targeted)


def collect(sent: list[tuple[Probe, int, socket.socket]], seen: dict[tuple, str]) -> None:
    for (space, proto, port), sock in listeners.items():
        while True:
            try:
                if proto == "udp":
                    _, peer = sock.recvfrom(64)
                else:
                    connection, peer = sock.accept()
                    connection.close()
            except BlockingIOError:
                break
            seen[space, proto, port, peer[1]] = peer[0]
    for probe, port, sock in sent:
        if probe.proto == "icmp":
            try:
                sock.recv(64)
            except BlockingIOError:
                continue
            seen[probe.lands, "icmp", 0, port] = probe.target


def check(text: str) -> list[str]:
    enter(router)
    subprocess.run(["nft", "-f", "-"], input=f"flush ruleset\ntable inet demarc {{\n{text}}}\n", text=True, check=True)
    sent = []
    for probe in probes:
        enter(probe.source)
        port = next(ports)
        kind = socket.SOCK_STREAM if probe.proto == "tcp" else socket.SOCK_DGRAM
        sock = socket.socket(socket.AF_INET, kind, socket.IPPROTO_ICMP if probe.proto == "icmp" else 0)
        sock.setblocking(False)
        sock.bind((probe.address, port))
        if probe.proto == "tcp":
            sock.connect_ex((probe.target, probe.port))
        else:
            sock.sendto(ECHO if probe.proto == "icmp" else b"probe", (probe.target, probe.port))
        sent.append((probe, port, sock))
    seen = {}
    deadline = time.monotonic() + 1
    while True:
        collect(sent, seen)
        if time.monotonic() > deadline or all(
            (probe.lands, probe.proto, probe.port, port) in seen for probe, port, _ in sent if probe.should
        ):
            break
        time.sleep(0.002)
    # What should not arrive would have by now, along with what should.
    time.sleep(0.05)
    collect(sent, seen)
    mismatches = []
    for probe, port, sock in sent:
        sock.close()
        source = seen.get((probe.lands, probe.proto, probe.port, port))
        if (source is not None) != probe.should:
            mismatches.append(f"{probe}: should arrive, did not" if probe.should else f"{probe}: should not arrive, did")
        elif probe.nat and source not in (None, probe.nat):
            mismatches.append(f"{probe}: should come from {probe.nat}, came from {source}")
    return mismatches


mismatches = check(table)
if mismatches:
    sys.exit("\n".join(mismatches))
print(f"{router}: {len(probes)} probes as the site says in {time.monotonic() - start:.2f} s")

if args.mutations:
    lines = table.splitlines(keepends=True)
    mutants = [
        (mutation["id"], table.count(mutation["find"]), table.replace(mutation["find"], mutation["replace"]))
        for mutation in json.loads(args.mutations.read_text())
    ]
    mutants += [
        (f"deleted {line.strip()}", 1, "".join(lines[:i] + lines[i + 1 :]))
        for i, line in enumerate(lines)
        if line.split()[-1:] == ["accept"]
    ]
    missed = []
    for name, count, text in mutants:
        caught = check(text) if count == 1 else []
        if caught:
            print(f"{name}: caught by {caught[0]}")
        else:
            missed.append(f"{name}: not caught" if count == 1 else f"{name}: its find occurs {count} times in the table")
    if missed:
        sys.exit("\n".join(missed))
