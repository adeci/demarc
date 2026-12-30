# Boots every appliance as CHR beside the router's VM, each running its script from blank, and checks that the router
# manages each and that every port hands out what the site says. What should happen is worked out from the site alone.
import ipaddress

site, out = plan["site"], os.environ["out"]
hosts, vlans = site["lan"]["hosts"], site["lan"]["vlans"]
cables = {(cable["appliance"], cable["port"]): cable for cable in site["lan"]["cables"]}
problems: list[str] = []


def expected(end: dict) -> tuple[str, str | None, dict | None]:
    """What is at a port, the VLAN a DHCP client there lands in, and the host whose reservation it gets, if any."""
    if end["network"]:
        wifi = site["wifi"][end["network"]]
        return f"a client of {wifi['ssid']} at {end['appliance']}", wifi["vlan"], None
    at = f"{end['appliance']} {end['port']}"
    vlan = site["appliances"][end["appliance"]]["ports"][end["port"]]["carries"]["untagged"]
    cable = cables.get((end["appliance"], end["port"]))
    if cable is None:
        return at, vlan, None
    host = hosts.get(cable["to"]) if cable["toPort"] is None else None
    reserved = host is not None and host["vlan"] == vlan and bool(host["mac"] or host["clientId"])
    return f"{cable['to']} at {at}", vlan, host if reserved else None


router.start()
router.wait_for_unit("kea-dhcp4-server.service")
chrs = [chr_boot(name, appliance["script"], appliance["nics"]) for name, appliance in plan["appliances"].items()]
login = "ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o NumberOfPasswordPrompts=1"
ssh = f"sshpass -p {plan['password']} {login} {plan['user']}@"

try:
    with subtest("each appliance runs its script to the end and the router manages it at its address"):
        for name in plan["appliances"]:
            chr_configured(name)
            with open(f"{out}/{name}.rsc", "w") as file:
                file.write(chr_run(name, "/export"))
            address = site["appliances"][name]["lan"]["ip"]
            router.wait_until_succeeds(f"{ssh}{address} :put ok", timeout=120)
            # The account a blank device has, which the site's stands in for, lets no one in.
            for password in (plan["password"], ""):
                router.fail(f"sshpass -p '{password}' {login} -o ConnectTimeout=10 admin@{address} :put ok")

    with subtest("every port, and every Wi-Fi network, gives a DHCP client the address the site says"):
        commands = []
        for end in plan["ends"]:
            nic, (_, _, host) = end["name"], expected(end)
            commands += [f"ip netns add {nic}", f"ip link set {nic} netns {nic}"]
            if host and host["mac"]:
                commands.append(f"ip -n {nic} link set {nic} address {host['mac']}")
            option = f" -x 0x3d:{host['clientId'].replace(':', '')}" if host and host["clientId"] else ""
            commands.append(f"ip -n {nic} link set {nic} up")
            commands.append(f"(ip netns exec {nic} {plan['udhcpc']} -i {nic}{option} || true) &")
        leases = dict(line.split() for line in router.succeed("\n".join([*commands, "wait"])).splitlines())
        for end in plan["ends"]:
            label, vlan, host = expected(end)
            got = leases.get(end["name"])
            if host:
                wanted, ok = host["ip"], got == host["ip"]
            elif vlan:
                pool = vlans[vlan]["dhcpPool"]
                address = ipaddress.ip_address(got or "0.0.0.0")
                wanted = f"an address from {pool['start']} to {pool['end']}"
                ok = ipaddress.ip_address(pool["start"]) <= address <= ipaddress.ip_address(pool["end"])
            else:
                wanted, ok = "no address", got is None
            print(f"{label}: {got or 'no address'}")
            if not ok:
                problems.append(f"{label} should get {wanted}, got {got or 'no address'}")
finally:
    for process in chrs:
        process.kill()

assert not problems, "\n".join(problems)
print(f"{len(plan['appliances'])} appliances and {len(plan['ends'])} ports as the site says")
