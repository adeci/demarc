#!/usr/bin/env python3
"""Sends real packets through the router's table inet demarc and checks that each fares as the site says.

Run as root of a network namespace of its own (unshare -Urn), which plays the router. Each VLAN, the internet and
the tailnet get a namespace joined to it by a veth whose router end has the name the table matches on.

Every place tries every other, and the router, on the ports the site names there, the port on each side of those,
and a few common ones. Whether a packet should arrive is decided in allowed(), from the site alone and never from
the table.
"""

import argparse
import ipaddress
import itertools
import json
import os
import resource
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
site, ROUTER, ssh, tailscale = facts["site"], facts["hostName"], facts["ssh"], facts["tailscale"]
vlans, hosts = site["lan"]["vlans"], site["lan"]["hosts"]
(uplink,) = site["router"]["uplinks"].values()
table = args.table.read_text()

WAN, INTERNET = "198.51.100.1", "198.51.100.2"
ECHO = b"\x08\0\0\0\0\0\0\0"

Port = tuple[str, int]
PING: Port = ("icmp", 0)
# Tried everywhere, whatever the site says of them.
COMMON: list[Port] = [PING, ("tcp", 22), ("tcp", 80), ("tcp", 443), ("udp", 9), ("udp", 53), ("udp", 123)]


def named(ports: dict) -> list[Port]:
    """The ports a set of the site names."""
    return [(proto, number) for proto in ("tcp", "udp") for number in ports[proto]]


def beside(ports: list[Port]) -> list[Port]:
    """The ports and the one on each side of each, where an off-by-one or a range would leak."""
    return [(proto, near) for proto, number in ports for near in (number - 1, number, number + 1) if 1 <= near <= 65535]


@dataclass(frozen=True)
class Place:
    """Somewhere a packet starts from or is sent to: a name to print, a namespace and an address in it."""

    name: str
    space: str
    address: str


def newcomer(vlan: dict) -> str:
    """An address on the VLAN that no host has: from its DHCP pool when one is free there."""
    taken = {vlan["gateway"], *(host["ip"] for host in hosts.values())}
    pool = range(int(ipaddress.ip_address(vlan["dhcpPool"]["start"])), int(ipaddress.ip_address(vlan["dhcpPool"]["end"])) + 1)
    candidates = itertools.chain(map(ipaddress.ip_address, pool), ipaddress.ip_network(vlan["cidr"]).hosts())
    return next(str(address) for address in candidates if str(address) not in taken)


# What the internet may ask of the router's own address: the router's open ports, and those passed on to a host.
opened = named(site["router"]["open"]) + ([("udp", tailscale["port"])] if tailscale else [])
forwarded: dict[str, list[Port]] = {}
for passed in site["router"]["forwards"].values():
    forwarded.setdefault(passed["host"], []).extend(named(passed))

# A newcomer on each VLAN, each host the site lets someone reach, the internet and a tailnet peer.
pinholed = {host for vlan in vlans.values() for host in vlan["reaches"]["hosts"]}
servers = {name: Place(name, hosts[name]["vlan"], hosts[name]["ip"]) for name in sorted(pinholed | set(forwarded))}
internet = Place("internet", "internet", INTERNET)
places = [*(Place(name, name, newcomer(vlan)) for name, vlan in vlans.items()), *servers.values(), internet]
if tailscale:
    tailnet = ipaddress.ip_network(site["tailnet"]["cidr"])
    TAILNET = str(tailnet[1])
    places.append(Place("tailnet", "tailnet", str(tailnet[2])))


def router_facing(space: str) -> Place:
    """The router, at its address on the link to the namespace."""
    address = WAN if space == "internet" else TAILNET if space == "tailnet" else vlans[space]["gateway"]
    return Place(ROUTER, ROUTER, address)


def router_takes(source: Place, port: Port) -> bool:
    """Whether the router itself answers the source on the port."""
    if port == PING or source.space == "tailnet":
        return True
    if source.space == "internet":
        return port in opened
    vlan = vlans[source.space]
    served = [("udp", 53), ("tcp", 53), ("udp", 67), *named(vlan["reaches"]["router"])]
    if vlan["ntp"]:
        served.append(("udp", 123))
    if vlan["admin"]:
        served += [("tcp", number) for number in ssh]
    return port in served


def allowed(source: Place, target: Place, port: Port) -> bool:
    """Whether the site lets the source reach the target on the port. Everything this check expects comes from here."""
    if target.space == ROUTER:
        return router_takes(source, port)
    if source.space == "internet":
        return False
    if source.space == "tailnet":
        return target.space in vlans and vlans[target.space]["tailnet"]
    reach = vlans[source.space]["reaches"]
    everything = reach["everythingBut"] is not None
    if target.space == "internet":
        return everything or reach["wan"]
    if target.space == "tailnet":
        return everything
    if everything and target.space not in reach["everythingBut"]:
        return True
    return target.name in reach["hosts"] and port in named(reach["hosts"][target.name])


# The ports the site names in each namespace: the router's own, and those of the hosts on each VLAN.
mentioned: dict[str, list[Port]] = {ROUTER: [("udp", 53), ("tcp", 53), ("udp", 67), ("udp", 123), *opened]}
mentioned[ROUTER] += [("tcp", number) for number in ssh]
for vlan in vlans.values():
    mentioned[ROUTER] += named(vlan["reaches"]["router"])
    for host, pinhole in vlan["reaches"]["hosts"].items():
        mentioned.setdefault(hosts[host]["vlan"], []).extend(named(pinhole))
for host, ports in forwarded.items():
    mentioned.setdefault(hosts[host]["vlan"], []).extend(ports)


def tried(space: str) -> list[Port]:
    return sorted({*COMMON, *beside(mentioned.get(space, []))})


@dataclass
class Probe:
    source: Place
    target: Place
    port: Port
    should: bool
    # The address it is sent to, when not the target's own, and the address it should arrive from, when not the source's.
    dialed: str | None = None
    nat: str | None = None

    def __str__(self) -> str:
        proto, number = self.port
        return f"{self.source.name} -> {self.target.name} {proto}{'' if self.port == PING else f' {number}'}"


probes = []
for source in places:
    for target in [*(place for place in places if place.space != source.space), router_facing(source.space)]:
        nat = WAN if source.space in vlans and target == internet else None
        probes += [Probe(source, target, port, allowed(source, target, port), nat=nat) for port in tried(target.space)]
# What the internet asks of the router's own address and a host answers.
for host, ports in forwarded.items():
    probes += [Probe(internet, servers[host], port, port in ports, dialed=WAN) for port in beside(ports)]
# The router itself: over loopback, and out to the internet, whose answers come back only as established traffic.
loopback = Place(ROUTER, ROUTER, "127.0.0.1")
probes.append(Probe(loopback, loopback, ("udp", 9), True))
probes.append(Probe(Place(ROUTER, ROUTER, WAN), internet, ("tcp", 443), True))

# Each namespace the router has a veth to: its router end's name, address and prefix length, and the far end's routes.
links = {
    name: (vlan["interface"], vlan["gateway"], ipaddress.ip_network(vlan["cidr"]).prefixlen, [f"default via {vlan['gateway']}"])
    for name, vlan in vlans.items()
}
# The internet sends the router whatever it is asked to, as a neighbour on the uplink could.
links["internet"] = (uplink["interface"], WAN, 24, [f"default via {WAN}"])
if tailscale:
    links["tailnet"] = (tailscale["interface"], TAILNET, tailnet.prefixlen, [f"default via {TAILNET}"])

# Every probe keeps a socket open until it is judged.
limit = resource.getrlimit(resource.RLIMIT_NOFILE)[1]
resource.setrlimit(resource.RLIMIT_NOFILE, (limit, limit))

spaces = {ROUTER: os.open("/proc/thread-self/ns/net", os.O_RDONLY)}


def enter(space: str) -> None:
    os.setns(spaces[space], os.CLONE_NEWNET)


def ip(space: str, commands: list[str]) -> None:
    enter(space)
    subprocess.run(["ip", "-batch", "-"], input="\n".join(commands), text=True, check=True)


for name in links:
    os.unshare(os.CLONE_NEWNET)
    spaces[name] = os.open("/proc/thread-self/ns/net", os.O_RDONLY)
    enter(ROUTER)

commands = ["link set lo up"]
for name, (interface, address, prefix, _) in links.items():
    commands += [
        f"link add {interface} type veth peer name eth0 netns /proc/{os.getpid()}/fd/{spaces[name]}",
        f"addr add {address}/{prefix} dev {interface}",
        f"link set {interface} up",
    ]
ip(ROUTER, [*commands, f"route add default via {INTERNET}"])
Path("/proc/sys/net/ipv4/ip_forward").write_text("1")
for name, (_, _, prefix, routes) in links.items():
    commands = [f"addr add {place.address}/{prefix} dev eth0" for place in places if place.space == name]
    ip(name, [*commands, "link set eth0 up", *(f"route add {route}" for route in routes)])
    # The echo probes use ping sockets, which only the groups in this range may open.
    Path("/proc/sys/net/ipv4/ping_group_range").write_text("0 0")


def ping(place: Place, address: str) -> socket.socket:
    enter(place.space)
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_ICMP)
    sock.bind((place.address, 0))
    sock.sendto(ECHO, (address, 0))
    return sock


# Before any table is loaded, each address asks for the router's and is answered, so that no probe is lost while a
# neighbour is still being looked up.
for sock in [ping(place, router_facing(place.space).address) for place in places]:
    sock.settimeout(2)
    sock.recv(64)
    sock.close()

listeners = {}
for probe in probes:
    key = (probe.target.space, *probe.port)
    if probe.port != PING and key not in listeners:
        enter(probe.target.space)
        proto, number = probe.port
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM if proto == "tcp" else socket.SOCK_DGRAM)
        sock.bind(("0.0.0.0", number))
        if proto == "tcp":
            sock.listen()
        sock.setblocking(False)
        listeners[key] = sock

# Each probe sends from a port of its own, which tells its arrival from any other's.
targeted = {number for probe in probes for _, number in [probe.port]}
own = [number for number in range(10000, 65536) if number not in targeted]
assert len(probes) <= len(own), f"{len(probes)} probes are more than there are ports to send them from"

Sent = list[tuple[Probe, int, socket.socket]]


def send(probe: Probe, port: int) -> tuple[Probe, int, socket.socket]:
    proto, number = probe.port
    address = probe.dialed or probe.target.address
    if probe.port == PING:
        return probe, 0, ping(probe.source, address)
    enter(probe.source.space)
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM if proto == "tcp" else socket.SOCK_DGRAM)
    sock.setblocking(False)
    sock.bind((probe.source.address, port))
    if proto == "tcp":
        sock.connect_ex((address, number))
    else:
        sock.sendto(b"probe", (address, number))
    return probe, port, sock


def collect(sent: Sent, seen: dict[tuple, str]) -> None:
    """Notes what has arrived: for each listener's port and the port it came from, the address it came from."""
    for (space, proto, number), sock in listeners.items():
        while True:
            try:
                if proto == "udp":
                    _, peer = sock.recvfrom(64)
                else:
                    connection, peer = sock.accept()
                    connection.close()
            except BlockingIOError:
                break
            seen[space, proto, number, peer[1]] = peer[0]
    for index, (probe, _, sock) in enumerate(sent):
        if probe.port == PING:
            try:
                sock.recv(64)
            except BlockingIOError:
                continue
            seen["echo", index] = probe.source.address


def check(text: str) -> list[str]:
    """Loads the table and sends every probe; what did not fare as the site says."""
    enter(ROUTER)
    subprocess.run(["nft", "-f", "-"], input=f"flush ruleset\ntable inet demarc {{\n{text}}}\n", text=True, check=True)
    # No connection tracked under an earlier table decides a probe's fate.
    subprocess.run(["conntrack", "--flush"], check=True, capture_output=True)
    sent = [send(probe, port) for probe, port in zip(probes, own)]
    for _, _, sock in sent:
        sock.setblocking(False)

    def arrived(index: int) -> str | None:
        probe, port, _ = sent[index]
        return seen.get(("echo", index) if probe.port == PING else (probe.target.space, *probe.port, port))

    seen: dict[tuple, str] = {}
    deadline = time.monotonic() + 1
    while True:
        collect(sent, seen)
        if time.monotonic() > deadline or all(arrived(i) for i, (probe, _, _) in enumerate(sent) if probe.should):
            break
        time.sleep(0.002)
    # What should not arrive would have by now, along with what should.
    time.sleep(0.05)
    collect(sent, seen)
    mismatches = []
    for index, (probe, _, sock) in enumerate(sent):
        sock.close()
        source = arrived(index)
        if (source is not None) != probe.should:
            mismatches.append(f"{probe}: should arrive, did not" if probe.should else f"{probe}: should not arrive, did")
        # Where an echo arrived from is not seen: only its answer is.
        elif probe.nat and probe.port != PING and source not in (None, probe.nat):
            mismatches.append(f"{probe}: should come from {probe.nat}, came from {source}")
    return mismatches


mismatches = check(table)
if mismatches:
    sys.exit("\n".join(mismatches))
print(f"{ROUTER}: {len(probes)} probes as the site says in {time.monotonic() - start:.2f} s")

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
