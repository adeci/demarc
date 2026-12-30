# Plugs every host the site names into the booted router and checks it against the site.
# What should happen is worked out here from the site alone, never from what the router was given.
import ipaddress
import shlex

site = facts["site"]
lan, fleet = site["lan"], site["machines"]
networks, hosts, domain = lan["vlans"], lan["hosts"], lan["domain"]
# The router is a host of the LAN when it is an appliance, but not one to plug in.
guests = {name: host for name, host in hosts.items() if name != site["router"]["name"]}
links: dict[str, list[str]] = facts["links"]
INTERNET, NAME = facts["internet"], "demarc.example"

Answer = list[str] | None
problems: list[str] = []
checked: list[str] = []


def inside(space: str, command: str) -> str:
    return f"ip netns exec {space} sh -c {shlex.quote(command)}"


def ask(machine, questions: dict[str, str]) -> dict[str, Answer]:
    """Runs the commands 32 at a time; the words each printed, or None for one that failed."""
    jobs = [f"( {command} ) > $d/{i} 2> /dev/null || rm $d/{i} &" for i, command in enumerate(questions.values())]
    batches = ["\n".join(jobs[i : i + 32]) for i in range(0, len(jobs), 32)]
    collect = "for f in $(ls $d); do echo \"$f $(tr '\\n' ' ' < $d/$f)\"; done"
    printed = machine.succeed("d=$(mktemp -d)\n" + "\nwait\n".join(batches) + f"\nwait\n{collect}")
    answered = {int(line.split()[0]): line.split()[1:] for line in printed.splitlines()}
    return {label: answered.get(i) for i, label in enumerate(questions)}


def expect(label: str, got: Answer, expected: Answer) -> None:
    checked.append(label)
    if got == expected:
        return
    if got is None:
        problems.append(f"{label}: should, but did not")
    elif expected is None:
        problems.append(f"{label}: should not, but did")
    else:
        problems.append(f"{label}: should give {' '.join(expected) or 'nothing'}, gave {' '.join(got) or 'nothing'}")


def check(machine, probes: dict[str, tuple[str, Answer]]) -> None:
    answers = ask(machine, {label: command for label, (command, _) in probes.items()})
    for label, (_, expected) in probes.items():
        expect(label, answers[label], expected)


def plug(space: str, link: str, mac: str | None = None) -> list[str]:
    # Made inside its namespace, where udev never sees it: udev gives every new link of one name the same MAC.
    return [
        f"ip netns add {space}",
        f"ip link add link {link} name eth0 netns {space} {f'address {mac} ' if mac else ''}type macvlan mode bridge",
        f"ip -n {space} link set lo up",
        f"ip -n {space} link set eth0 up",
    ]


def reaches(source: str, other: str) -> bool:
    but = networks[source]["reaches"]["everythingBut"]
    return but is not None and other not in but


def online(source: str) -> bool:
    return networks[source]["reaches"]["everythingBut"] is not None or networks[source]["reaches"]["wan"]


def may(allowed: bool) -> Answer:
    return [] if allowed else None


def ping(address: str) -> str:
    return f"ping -c 1 -W 1 -q {address} > /dev/null"


def named(ports: dict) -> list[tuple[str, int]]:
    """The ports a set of the site names, as (protocol, port)."""
    return [(proto, port) for proto in ("tcp", "udp") for port in ports[proto]]


def knock(address: str, port: int, proto: str = "tcp") -> str:
    """Succeeds when a listener started below takes the connection, or echoes the datagram."""
    if proto == "tcp":
        return f"socat -u /dev/null TCP:{address}:{port},connect-timeout=1"
    return f"echo knock | socat -t 1 - UDP:{address}:{port} | grep -q knock"


def takes(space: str | None, address: str, ports: list[tuple[str, int]], allowed: list[tuple[str, int]]) -> dict:
    """Probes of whether the router takes each port at the address, asked from the namespace or the internet."""
    who = space.split(".")[0] if space else "the internet"
    probes = {}
    for proto, port in ports:
        should = (proto, port) in allowed
        # A UDP service may stay silent, so only that a closed UDP port takes nothing can be told from outside.
        if proto == "tcp" or not should:
            command = f"arrives {proto} {address} {port}"
            probes[f"{who} reaches the router on {proto} {port}"] = (
                inside(space, command) if space else command,
                may(should),
            )
    return probes


def time_from(address: str) -> str:
    """The leap, version and mode byte of the answer to an SNTP request, and its stratum."""
    request = "\\043" + "\\0" * 47
    return f"printf '{request}' | socat - UDP:{address}:123 | od -An -tu1 -N2 | grep ."


tailnet = ipaddress.ip_network(site["tailnet"]["cidr"])
peer = "tailnet.peer" if facts["tailscale"] else None
here = site["tailnet"]["addresses"].get(site["router"]["machine"], str(tailnet[1]))
there = next(str(address) for address in tailnet.hosts() if str(address) != here)

start_all()
internet.wait_for_unit("bind.service")
internet.wait_for_unit("chronyd.service")
wans = start_router()
wan = wans[0]

# A newcomer on each of a VLAN's links, beside the hosts the site names, which are all on its first.
newcomers = {name: [f"{name}.new{n or ''}" for n in range(len(group))] for name, group in links.items() if group}
reserved = {name: host for name, host in guests.items() if host["mac"] or host["clientId"]}

commands = [
    f"ip link set {nic} up" for nic in sorted({link.split(".")[0] for group in links.values() for link in group})
]
for name, spaces in newcomers.items():
    for link, space in zip(links[name], spaces):
        if "." in link:
            commands += [
                f"ip link add link {link.split('.')[0]} name {link} type vlan id {networks[name]['id']}",
                f"ip link set {link} up",
            ]
        commands += plug(space, link)
for name, host in guests.items():
    vlan = networks[host["vlan"]]
    commands += plug(name, links[host["vlan"]][0], host["mac"])
    if name not in reserved:
        prefix = ipaddress.ip_network(vlan["cidr"]).prefixlen
        commands += [
            f"ip -n {name} address add {host['ip']}/{prefix} dev eth0",
            f"ip -n {name} route add default via {vlan['gateway']}",
        ]
if peer:
    commands += ["ip link set tailnet up", *plug(peer, "tailnet")]
    commands += [
        f"ip -n {peer} address add {there}/{tailnet.prefixlen} dev eth0",
        f"ip -n {peer} route add default via {here}",
    ]
clients.succeed(" && ".join(commands))

address: dict[str, str] = {}
with subtest("every host gets its address, and a newcomer one from the pool"):
    requests = {space: inside(space, facts["udhcpc"]) for group in newcomers.values() for space in group}
    for name, host in reserved.items():
        option = f" -x 0x3d:{host['clientId'].replace(':', '')}" if host["clientId"] else ""
        requests[name] = inside(name, facts["udhcpc"] + option)
    leases = ask(clients, requests)
    for name, host in reserved.items():
        gateway = networks[host["vlan"]]["gateway"]
        expect(f"{name} gets its address", leases[name], [host["ip"], gateway, gateway, domain])
    for name, group in newcomers.items():
        gateway, pool = networks[name]["gateway"], networks[name]["dhcpPool"]
        low, high = ipaddress.ip_address(pool["start"]), ipaddress.ip_address(pool["end"])
        for space in group:
            lease = leases[space] or ["0.0.0.0"]
            address[space] = lease[0]
            if not low <= ipaddress.ip_address(lease[0]) <= high:
                problems.append(f"{space} gets an address from {pool['start']} to {pool['end']}: got {lease[0]}")
            expect(f"{space} is told its gateway, name server and domain", lease[1:], [gateway, gateway, domain])

with subtest("the router answers for the LAN's names and validates the internet's"):
    dig = "dig +short +time=2 +tries=1"
    records = lan["dns"].values()
    names = {f"{name}.{domain}": [host["ip"]] if host["publishDns"] else [] for name, host in hosts.items()}
    names |= {r["host"]: [hosts[r["lan"]]["ip"] if r["lan"] else fleet[r["tailnet"]]["tailnet"]] for r in records}
    names[NAME] = [INTERNET]
    probes: dict[str, tuple[str, Answer]] = {}
    for name, (space, *_) in newcomers.items():
        server = f"@{networks[name]['gateway']}"
        for asked, answer in names.items():
            probes[f"{name} asks for {asked}"] = (inside(space, f"{dig} {server} {asked}"), answer)
        probes[f"{name} asks for {NAME} over TCP"] = (inside(space, f"{dig} +tcp {server} {NAME}"), [INTERNET])
        signed = f"dig +time=2 +tries=1 {server} {NAME} | grep '^;; flags' | grep -ow ad"
        probes[f"{name} is told {NAME} is signed"] = (inside(space, signed), ["ad"] if facts["validates"] else None)
    for name, host in hosts.items():
        answer = [f"{name}.{domain}."] if host["publishDns"] else []
        probes[f"{host['vlan']} asks whose {host['ip']} is"] = (
            inside(newcomers[host["vlan"]][0], f"{dig} @{networks[host['vlan']]['gateway']} -x {host['ip']}"),
            answer,
        )
    # Split DNS sends the tailnet's queries to the gateway of a VLAN it is routed to.
    routed = [vlan["gateway"] for vlan in networks.values() if vlan["tailnet"]]
    if peer and routed and site["tailnet"]["domain"]:
        for r in records:
            answer = [fleet[r["tailnet"]]["tailnet"] if r["tailnet"] else hosts[r["lan"]]["ip"]]
            probes[f"the tailnet asks for {r['host']}"] = (inside(peer, f"{dig} @{routed[0]} {r['host']}"), answer)
    check(clients, probes)

forwards, opened = site["router"]["forwards"], named(site["router"]["open"])
# Every port of the router some network reaches: each network is tried on all of them.
served = sorted({pair for vlan in networks.values() for pair in named(vlan["reaches"]["router"])})

with subtest("each network reaches what the site says and nothing else"):
    probes = {}
    listeners = {(passed["host"], proto, port) for passed in forwards.values() for proto, port in named(passed)}
    # Where the internet will try ssh.
    listeners |= {(group[0], "tcp", 22) for group in newcomers.values()}
    for name, (space, *others) in newcomers.items():
        vlan, reach = networks[name], networks[name]["reaches"]
        for other, (far, *_) in newcomers.items():
            if other != name:
                probes[f"{name} reaches {other}"] = (inside(space, ping(address[far])), may(reaches(name, other)))
        for same in others:
            probes[f"{space} reaches {same} on another of the router's ports"] = (
                inside(space, ping(address[same])),
                [],
            )
        whoami = f"socat -u TCP:{INTERNET}:7,connect-timeout=1 -"
        probes[f"{name} reaches the internet from the router's address"] = (
            inside(space, whoami),
            [wan] if online(name) else None,
        )
        for host, allowed in reach["hosts"].items():
            target, ports = hosts[host], named(allowed)
            beside, through = newcomers[target["vlan"]][0], reaches(name, target["vlan"])
            # The ports named, the one above each, where an off-by-one or a range would leak, and ssh.
            above = [(proto, port + 1) for proto, port in ports if port < 65535]
            for proto, port in sorted({*ports, *above, ("tcp", 22)}):
                listeners.add((host, proto, port))
                probes[f"{name} reaches {host} on {proto} {port}"] = (
                    inside(space, knock(target["ip"], port, proto)),
                    may(through or (proto, port) in ports),
                )
            proto, port = ports[0]
            listeners.add((beside, proto, port))
            probes[f"{name} reaches {target['vlan']} on {proto} {port}"] = (
                inside(space, knock(address[beside], port, proto)),
                may(through),
            )
        for port in facts["admin"]:
            probes[f"{name} reaches the router's admin port {port}"] = (
                inside(space, knock(vlan["gateway"], port)),
                may(vlan["admin"]),
            )
        probes |= takes(space, vlan["gateway"], served, named(reach["router"]))
        probes[f"{name} gets the time from the router"] = (
            inside(space, time_from(vlan["gateway"])),
            ["36", "2"] if vlan["ntp"] else None,
        )
        if peer:
            probes[f"the tailnet reaches {name}"] = (inside(peer, ping(address[space])), may(vlan["tailnet"]))
    if listeners:
        listen = {
            "tcp": "socat -u TCP-LISTEN:{},fork,reuseaddr /dev/null > /dev/null 2>&1 &",
            "udp": "socat UDP-LISTEN:{},fork,reuseaddr PIPE > /dev/null 2>&1 &",
        }
        clients.succeed(*(inside(space, listen[proto].format(port)) for space, proto, port in listeners))
        listening = (
            inside(space, f"ss -Hln{proto[0]} 'sport = :{port}' | grep -q .") for space, proto, port in listeners
        )
        clients.wait_until_succeeds(" && ".join(listening), timeout=30)
    check(clients, probes)

with subtest("only what the site opens gets in from the internet"):
    internet.succeed(*(f"ip route add {vlan['cidr']} via {wan}" for vlan in networks.values()))
    probes = {"the internet pings the router": (ping(wan), [])}
    for name, (space, *_) in newcomers.items():
        probes[f"the internet reaches {name}"] = (ping(address[space]), None)
        probes[f"the internet reaches {name} on tcp 22"] = (knock(address[space], 22), None)
    probes["the internet is answered by the router's name server"] = (
        f"dig +short +time=1 +tries=1 @{wan} {NAME}",
        None,
    )
    probes |= {
        f"the internet reaches the router's admin port {port}": (knock(wan, port), None) for port in facts["admin"]
    }
    probes |= takes(None, wan, sorted(set(served + opened)), opened)
    for passed in forwards.values():
        for proto, port in named(passed):
            probes[f"the internet reaches {passed['host']} on {proto} {port}"] = (knock(wan, port, proto), [])
            probes[f"the internet reaches {passed['host']} on {proto} {port + 1}"] = (knock(wan, port + 1, proto), None)
    check(internet, probes)

if len(wans) > 1:
    with subtest("the router moves to the next uplink while the preferred one's gateway is silent, and back"):
        space = next(newcomers[name][0] for name in newcomers if online(name))
        whoami = inside(space, f"socat -u TCP:{INTERNET}:7,connect-timeout=1 -")

        def turns(label: str, address: str) -> None:
            until = f'until [ "$({whoami})" = {address} ]; do sleep 2; done'
            clients.execute(f"timeout 90 sh -c {shlex.quote(until)}")
            expect(label, clients.execute(whoami)[1].split(), [address])

        chain = "{ type filter hook ingress device wan priority 0; policy drop; }"
        internet.succeed("nft add table netdev silence", f"nft add chain netdev silence wan '{chain}'")
        turns(f"{space} reaches the internet from {wans[1]} while {wan}'s gateway is silent", wans[1])
        internet.succeed("nft delete table netdev silence")
        turns(f"{space} reaches the internet from {wan} again once its gateway answers", wan)

if facts["broken"]:
    noticed = [problem for problem in problems if facts["broken"] in problem]
    assert noticed, f"the router is broken, and {facts['broken']!r} is not among what was noticed:\n" + "\n".join(problems)
    print(f"noticed: {noticed[0]}")
else:
    assert not problems, "\n".join(problems)
    print(f"{len(checked)} checks as the site says")
