# The router as RouterOS: CHR on the test's wires, running its demarc script from blank.
import datetime

CHR = facts["chr"]


def start_router() -> list[str]:
    """Boots the router, waits until it serves the LAN, and returns its uplinks' addresses, preferred first."""
    nics = [
        {
            "mac": nic["mac"],
            "netdev": "vde,sock=" + os.environ[f"QEMU_VDE_SOCKET_{nic['wire']}"]
            if nic["wire"]
            else f"hubport,hubid={n}",
        }
        for n, nic in enumerate(CHR["nics"])
    ]
    chr_boot("router", CHR["script"], nics)
    chr_configured("router")
    # CHR boots up to a second off the internet's clock and never steps it, so it would serve time as unsynchronised.
    before = time.time_ns()
    ahead = int(internet.succeed("date +%s%N")) - (before + time.time_ns()) // 2
    chr_agent("router", "guest-set-time", time=time.time_ns() + ahead)
    for address in facts["uplinks"]:
        internet.wait_until_succeeds(f"ping -c 1 -W 1 {address}", timeout=60)
    if any(vlan["ntp"] for vlan in networks.values()):
        synchronized = ":put [/system ntp client get status]"
        retry(
            lambda _: chr_run("router", synchronized).strip() == "synchronized", timeout=datetime.timedelta(minutes=2)
        )
    return facts["uplinks"]
