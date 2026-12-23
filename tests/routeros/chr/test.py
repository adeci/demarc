# Boots every appliance as CHR beside the router's VM, each running its script from blank, and checks that the router
# manages each and that every port hands out what the site says. What should happen is worked out from the site alone.
import datetime
import ipaddress
import os
import shlex
import shutil
import struct
import subprocess

site, out, tmp = plan["site"], os.environ["out"], os.environ["TMPDIR"]
hosts, vlans = site["lan"]["hosts"], site["lan"]["vlans"]
cables = {(cable["appliance"], cable["port"]): cable for cable in site["lan"]["cables"]}
MARKER = "demarc: configured"
problems: list[str] = []


def disk(name: str, script: str) -> str:
    """A copy of the image that runs script once on its first boot: RouterOS's /rw/autorun.scr, on partition 2."""
    path = f"{tmp}/{name}.img"
    shutil.copyfile(plan["image"], path)
    os.chmod(path, 0o644)
    with open(path, "rb") as image:
        (sector,) = struct.unpack_from("<I", image.read(512), 0x1BE + 16 + 8)
    partition = f"{path}?offset={sector * 512}"
    with open(f"{path}.scr", "w") as file:
        file.write(script)
    for request in ("rm /rw/autorun.scr", f"write {path}.scr /rw/autorun.scr", "cat /rw/autorun.scr"):
        written = subprocess.run([plan["debugfs"], "-w", "-R", request, partition], check=True, capture_output=True)
    assert written.stdout == script.encode(), f"{name}: the script is not on its disk"
    return path


def boot(name: str, appliance: dict) -> subprocess.Popen:
    nics = appliance["nics"]
    command = [plan["qemu"], "-name", name, "-machine", "pc,accel=kvm", "-cpu", "host", "-m", str(256 + 8 * len(nics))]
    command += ["-nodefaults", "-display", "none", "-serial", f"file:{out}/{name}.console"]
    command += ["-drive", f"file={disk(name, appliance['script'])},format=raw,if=none,id=disk"]
    command += ["-device", "virtio-blk-pci,drive=disk,addr=0x02"]
    for index, nic in enumerate(nics):
        # RouterOS names NICs in PCI order. With MSI-X, RouterOS on one CPU loses the 27th.
        device = f"virtio-net-pci,netdev=nic{index},mac={nic['mac']},addr={index + 3:#04x},vectors=0"
        command += ["-netdev", f"{nic['netdev']},id=nic{index}", "-device", device]
    return subprocess.Popen(command)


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
chrs = [boot(name, appliance) for name, appliance in plan["appliances"].items()]
ssh = f"sshpass -p {plan['password']} ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null {plan['user']}@"

try:
    with subtest("each appliance runs its script to the end and the router manages it at its address"):
        for name in plan["appliances"]:
            address = site["appliances"][name]["lan"]["ip"]
            router.wait_until_succeeds(f"ping -c 1 -W 1 {address}", timeout=datetime.timedelta(minutes=4))
            ran = router.succeed(f"{ssh}{address} " + shlex.quote(f':put [:len [/log find where message="{MARKER}"]]'))
            if ran.strip() != "1":
                problems.append(f"{name} stopped: {router.succeed(f'{ssh}{address} /log/print')}")
            with open(f"{out}/{name}.rsc", "w") as file:
                file.write(router.succeed(f"{ssh}{address} /export"))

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
