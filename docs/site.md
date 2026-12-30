# The site

Every field a site can have. A name in angle brackets stands for a name you choose.
This file is written by `tests/regenerate.sh` from the schema in `site/`.

## appliances

- `appliances`: The switches and access points, with what each port carries and is cabled to.
- `appliances.<name>.defaultVlan` (null or VLAN name; `null` unless written): The VLAN a switch port carries untagged unless the port names another.
- `appliances.<name>.lan`: Its management address, which the router reserves for its client id.
- `appliances.<name>.lan.clientId` (worked out, not written): The DHCP client id it sends: its name, so a replacement unit gets the same address.
- `appliances.<name>.lan.ip` (IPv4 address; required): Its management address.
- `appliances.<name>.lan.vlan` (VLAN name; required): The VLAN it is managed on.
- `appliances.<name>.location` (null or string; `null` unless written): Where it is installed.
- `appliances.<name>.managementPort` (null or string; `null` unless written): The port it is managed through, kept out of its bridge; null when it is managed through the bridge.
- `appliances.<name>.model` (model name, one of C52iG-5HaxD2HaxD, CCR2004-16G-2S+, CRS305-1G-4S+IN, CRS310-8G+2S+IN, CRS326-24S+2Q+RM, CRS328-24P-4S+RM, cAP-ax; required): Its hardware model.
- `appliances.<name>.ports`: Its ports, by the firmware's name for each.
- `appliances.<name>.ports.<name>.cable` (null or cable end, written <name> or <name>:<port>; `null` unless written): Where its cable leads: a host ("nas"), a host's NIC ("nas:eno1"), another appliance's port ("switch:ether1") or a router port by its label ("gw:lan"). Write each cable once, at either end.
- `appliances.<name>.ports.<name>.carries` (worked out, not written): What it carries, as { untagged, tagged }: only VLANs the switch bridges, and on the management port the appliance's own VLAN untagged with its Wi-Fi VLANs tagged.
- `appliances.<name>.ports.<name>.label` (null or string; unless written, where its cable leads): The port's comment on the appliance.
- `appliances.<name>.ports.<name>.poe` (null or one of "auto-on", "forced-on", "off"; `null` unless written): Its PoE output; the firmware's default when null.
- `appliances.<name>.ports.<name>.tagged` (list of VLAN name; `[ ]` unless written): The VLANs it also carries, tagged.
- `appliances.<name>.ports.<name>.trunk` (boolean; `false` unless written): Whether it carries every VLAN the switch bridges, tagged; on the management port the appliance's own VLAN stays untagged.
- `appliances.<name>.ports.<name>.vlan` (null or VLAN name; unless written, the appliance's defaultVlan): The VLAN it carries untagged.
- `appliances.<name>.vlans` (list of VLAN name; `[ ]` unless written): The VLANs a switch bridges; empty on an access point.
- `appliances.<name>.wifi` (null or (non-empty (list of Wi-Fi network name)); `null` unless written): The Wi-Fi networks an access point broadcasts; null on a switch.

## devices

- `devices`: LAN devices the fleet does not manage, such as a printer.
- `devices.<name>.lan`: Its address on the LAN.
- `devices.<name>.lan.ip` (IPv4 address; required): Its reserved address.
- `devices.<name>.lan.mac` (null or MAC address like 00:11:22:aa:bb:cc; `null` unless written): Its MAC address; null for a device given its address by hand, which gets a name but no reservation.
- `devices.<name>.lan.publishDns` (boolean; `true` unless written): Whether the router answers for \<name>.\<lan domain>.
- `devices.<name>.lan.vlan` (VLAN name; required): The VLAN it is on.

## lan

- `lan.cables` (worked out, not written): Every cable written on an appliance port, once, as { appliance, port, to, toPort }; toPort is null when the cable names no port there.
- `lan.dns`: Extra names the router answers for, keyed by what they are for.
- `lan.dns.<name>.host` (string; required): The full name.
- `lan.dns.<name>.lan` (null or LAN host name; `null` unless written): A LAN host, whose reserved address the name resolves to. With tailnet also set, only for queries from the LAN.
- `lan.dns.<name>.tailnet` (null or machine name; `null` unless written): A machine, whose tailnet address the name resolves to. With lan also set, only for queries from the tailnet.
- `lan.domain` (string; required): The LAN's DNS domain; each host answers as \<name>.\<domain>.
- `lan.hosts` (worked out, not written): Every address on the LAN by host name, as { mac, clientId, ip, vlan, publishDns }: machines and their other NICs, vms, devices and appliances.
- `lan.vlans`: The networks the router serves, by name.
- `lan.vlans.<name>.admin` (boolean; `false` unless written): Whether its clients may ssh into the router.
- `lan.vlans.<name>.cidr` (IPv4 subnet like 10.20.0.0/24; required): Its subnet.
- `lan.vlans.<name>.dhcpPool.allowReserved` (boolean; `false` unless written): Whether reserved addresses may sit inside the pool.
- `lan.vlans.<name>.dhcpPool.end` (IPv4 address; unless written, the 250th address of cidr): The last address the router's DHCP server hands out.
- `lan.vlans.<name>.dhcpPool.start` (IPv4 address; unless written, the 100th address of cidr): The first address the router's DHCP server hands out.
- `lan.vlans.<name>.gateway` (IPv4 address; unless written, the first address of cidr): The router's address on it.
- `lan.vlans.<name>.id` (null or integer between 1 and 4094 (both inclusive); `null` unless written): Its 802.1Q tag; null for a network that is never tagged.
- `lan.vlans.<name>.interface` (string; unless written, `vlan<id>`, or the bridge `br-<name>` when a router port also carries it untagged): The router interface holding its gateway.
- `lan.vlans.<name>.ntp` (boolean; unless written, on where appliances sit, which take their time from the router): Whether the router serves time to it.
- `lan.vlans.<name>.ownDevices` (boolean; `true` unless written): Whether its devices are the household's own. Off for guests and tenants: the router publishes none of the names they ask for.
- `lan.vlans.<name>.reaches.everythingBut` (null or (list of VLAN name); `null` unless written): The VLANs its clients do not reach, when they reach everything else through the router: the internet, the tailnet and every other VLAN. Null when they reach only what wan and hosts say.
- `lan.vlans.<name>.reaches.hosts`: The LAN hosts on other VLANs its clients reach, by host name.
- `lan.vlans.<name>.reaches.hosts.<name>.tcp` (list of integer between 1 and 65535 (both inclusive); `[ ]` unless written): The TCP ports its clients reach on the host.
- `lan.vlans.<name>.reaches.hosts.<name>.udp` (list of integer between 1 and 65535 (both inclusive); `[ ]` unless written): The UDP ports its clients reach on the host.
- `lan.vlans.<name>.reaches.router.tcp` (list of integer between 1 and 65535 (both inclusive); `[ ]` unless written): The TCP ports its clients reach on the router itself, beside its DNS and DHCP.
- `lan.vlans.<name>.reaches.router.udp` (list of integer between 1 and 65535 (both inclusive); `[ ]` unless written): The UDP ports its clients reach on the router itself, beside its DNS and DHCP.
- `lan.vlans.<name>.reaches.wan` (boolean; `false` unless written): Whether its clients reach the internet.
- `lan.vlans.<name>.tailnet` (boolean; `false` unless written): Whether the router advertises it to the tailnet as a subnet route.

## machines

- `machines`: The machines the fleet manages.
- `machines.<name>.lan`: Its reserved address on the LAN; null for a machine that is not on it.
- `machines.<name>.lan.clientId` (null or DHCP client id, written as hex bytes like ff:00:1a; `null` unless written): The DHCP client id it sends; the reservation then matches it instead of the MAC.
- `machines.<name>.lan.extra`: Its other NICs, such as a BMC; each is host \<machine>-\<label>.
- `machines.<name>.lan.extra.<name>.ip` (IPv4 address; required): Its reserved address.
- `machines.<name>.lan.extra.<name>.mac` (MAC address like 00:11:22:aa:bb:cc; required): Its MAC address, which the router's DHCP server reserves the address for.
- `machines.<name>.lan.extra.<name>.vlan` (VLAN name; unless written, the machine's own): The VLAN the NIC is on.
- `machines.<name>.lan.ip` (IPv4 address; required): Its reserved address.
- `machines.<name>.lan.mac` (MAC address like 00:11:22:aa:bb:cc; required): Its MAC address, which the router's DHCP server reserves the address for.
- `machines.<name>.lan.vlan` (VLAN name; required): The VLAN it is on.
- `machines.<name>.tailnet` (null or IPv4 address; `null` unless written): Its tailnet address.

## models

- `models`: Appliance hardware by model. The built-in ones are in lib/models.nix; add your own here.
- `models.<name>.ports` (list of string; `[ ]` unless written): Its ports, as the firmware names them.

## router

- `router.appliance` (null or appliance name; `null` unless written): The appliance that routes the LAN, when no machine does.
- `router.forwards`: Ports the router passes on from the internet to a LAN host, by what they are for.
- `router.forwards.<name>.host` (LAN host name; required): The LAN host the ports lead to.
- `router.forwards.<name>.tcp` (list of integer between 1 and 65535 (both inclusive); `[ ]` unless written): The TCP ports passed on.
- `router.forwards.<name>.udp` (list of integer between 1 and 65535 (both inclusive); `[ ]` unless written): The UDP ports passed on.
- `router.machine` (null or machine name; `null` unless written): The NixOS machine that routes the LAN.
- `router.name` (worked out, not written): The router's name, whichever it is.
- `router.open.tcp` (list of integer between 1 and 65535 (both inclusive); `[ ]` unless written): The TCP ports on the router itself that the internet reaches.
- `router.open.udp` (list of integer between 1 and 65535 (both inclusive); `[ ]` unless written): The UDP ports on the router itself that the internet reaches.
- `router.ports`: A machine router's ports, by the label on its case.
- `router.ports.<name>.carries` (worked out, not written): What it carries, as { untagged, tagged }; nothing on an uplink.
- `router.ports.<name>.interface` (string; required): Its Linux interface name.
- `router.ports.<name>.tagged` (list of VLAN name; `[ ]` unless written): The VLANs it carries tagged.
- `router.ports.<name>.trunk` (boolean; `false` unless written): Whether it carries every VLAN that has an id, tagged.
- `router.ports.<name>.vlan` (null or VLAN name; `null` unless written): The VLAN it carries untagged, bridged with the router's own interface on that VLAN.
- `router.uplinks`: The router's ways out to the internet, by name.
- `router.uplinks.<name>.interface` (worked out, not written): The interface the port is on the router.
- `router.uplinks.<name>.port` (router port; required): The router port cabled to the provider.
- `router.uplinks.<name>.priority` (integer between 1 and 255 (both inclusive); `1` unless written): Its rank among the uplinks; 1 is preferred.

## tailnet

- `tailnet.addresses` (worked out, not written): The tailnet address of each machine that has one.
- `tailnet.cidr` (IPv4 subnet like 10.20.0.0/24; `"100.64.0.0/10"` unless written): The range every tailnet address is in.
- `tailnet.domain` (null or string; `null` unless written): The tailnet's MagicDNS domain; each machine answers as \<name>.\<domain>. Null without a tailnet.

## vms

- `vms`: Virtual machines with their own address on the LAN.
- `vms.<name>.host` (machine name; required): The machine it runs on.
- `vms.<name>.lan`: Its reserved address on the LAN.
- `vms.<name>.lan.ip` (IPv4 address; required): Its reserved address.
- `vms.<name>.lan.mac` (MAC address like 00:11:22:aa:bb:cc; required): Its MAC address, which the router's DHCP server reserves the address for.
- `vms.<name>.lan.vlan` (VLAN name; required): The VLAN it is on.

## wifi

- `wifi`: The Wi-Fi networks; each access point lists the ones it broadcasts.
- `wifi.<name>.hidden` (boolean; `false` unless written): Whether access points hide the SSID.
- `wifi.<name>.secret` (string; unless written, `wifi-<ssid>`, in lower case): The name of the secret holding its passphrase.
- `wifi.<name>.security` (one of "wpa2", "wpa3", "wpa2-wpa3"; `"wpa2-wpa3"` unless written): The WPA versions clients may use.
- `wifi.<name>.ssid` (string; required): The network name clients see.
- `wifi.<name>.vlan` (VLAN name; required): The VLAN its clients join.

## wifiBlocked

- `wifiBlocked` (list of MAC address like 00:11:22:aa:bb:cc; `[ ]` unless written): MAC addresses no access point lets onto any Wi-Fi network.
