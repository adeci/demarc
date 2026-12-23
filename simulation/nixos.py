# The router as NixOS: the router VM, with demarc's router module.
def start_router() -> list[str]:
    """Waits until the router serves the LAN, and returns its uplink's address."""
    router.wait_for_unit("multi-user.target")
    router.wait_until_succeeds(f"ip route show default | grep -q 'via {facts['provider']} '")
    wan = json.loads(router.succeed(f"ip -j -4 address show dev {facts['uplink']}"))[0]["addr_info"][0]["local"]
    # The router takes its time from the internet a while after boot. Whether it then serves it is checked below.
    if any(vlan["ntp"] for vlan in networks.values()):
        router.execute("chronyc waitsync 60 0 0 1")
    if peer:
        router.succeed(
            f"ip address add {here}/{tailnet.prefixlen} dev {facts['tailscale']}",
            f"ip link set {facts['tailscale']} up",
        )
    return [wan]
