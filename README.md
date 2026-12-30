# demarc

One description of a home network, in Nix. From it a NixOS machine or a MikroTik becomes the router, the switches and access points get their configuration, every machine can read the network's facts, and the router is booted in VMs with every host plugged in and held to what you wrote.

![A site drawn by demarc: a router, two switches, two access points and their cables](tests/sites/home/diagram.svg)

Status: new, and still changing shape. It has reproduced one real home network's router configuration and passes its own simulations, on NixOS and on RouterOS in VMs. Nobody runs it in production yet, and nothing it renders has run on a real MikroTik.

## Is it for you

demarc earns its keep when one description has several readers: a NixOS router, managed switches and access points, the other machines that need the network's facts, and a test. If all you want is a NixOS router, it is more than you need: a module you write yourself, or [nixos-nftables-firewall](https://github.com/thelegy/nixos-nftables-firewall) for the firewall, is smaller, can say more, and is all in front of you. For a picture of a whole fleet, [nix-topology](https://github.com/oddlama/nix-topology) draws more; demarc's is a map of ports and cables.

## A site

```nix
# network.nix
{
  lan = {
    domain = "home.arpa";

    vlans = {
      home = {
        id = 10;
        cidr = "10.10.0.0/24"; # the router at .1, DHCP from .100 to .250
        admin = true; # its clients may ssh into the router
        reaches.everythingBut = [ ]; # the internet and every other VLAN
      };
      guest = {
        id = 30;
        cidr = "10.30.0.0/24";
        reaches = {
          wan = true;
          hosts.printer.tcp = [ 631 ];
        };
      };
    };
  };

  router = {
    machine = "gate";
    uplinks.wan.port = "wan";
    ports = {
      wan.interface = "enp1s0";
      lan = {
        interface = "enp2s0";
        trunk = true;
      };
    };
  };

  machines = {
    gate = { };
    nas.lan = {
      ip = "10.10.0.10";
      mac = "52:54:00:00:00:01";
      vlan = "home";
    };
  };

  devices.printer.lan = {
    ip = "10.10.0.20";
    mac = "52:54:00:00:00:02";
    vlan = "home";
  };
}
```

Every field is in [docs/site.md](docs/site.md). The site is a set of ordinary module options, so a field of the wrong type or a field that does not exist is reported the way NixOS reports one. What no single field can say is checked across the whole site, and reported where it was written:

```
error: the site has 2 problems:
  lan.vlans.guest.reaches.hosts.pritner (network.nix:17): pritner is not a LAN host
  machines.nas.lan.ip (network.nix:38): 10.30.0.10 is outside home's 10.10.0.0/24
```

## Who reaches what

A network reaches nothing through the router until the site says so. Everything below is a field of the site, so the router, the firewall check, the simulation and the picture all read the same thing.

```nix
lan.vlans.home.reaches = {
  everythingBut = [ "cameras" ]; # the internet, the tailnet and every VLAN but these
  router.tcp = [ 9100 ]; # a port on the router itself, beside its DNS and DHCP
};

lan.vlans.guest.reaches = {
  wan = true; # the internet
  hosts.printer = {
    tcp = [ 631 ]; # a host on another VLAN, by port
    udp = [ 161 ];
  };
};

router.open.udp = [ 51820 ]; # a port on the router itself, from the internet
router.forwards.game = {
  host = "nas"; # passed on from the router's own address to a LAN host, to the same port
  tcp = [ 25565 ];
};
```

## Using it

`nix flake init -t github:adeci/demarc` writes the first site above and this flake:

```nix
{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  inputs.demarc.url = "github:adeci/demarc";
  inputs.demarc.inputs.nixpkgs.follows = "nixpkgs";

  outputs =
    { nixpkgs, demarc, ... }:
    let
      site = demarc.lib.evalSite [ ./network.nix ];
    in
    {
      nixosConfigurations.gate = nixpkgs.lib.nixosSystem {
        modules = [
          demarc.nixosModules.default
          { demarc.site = site; }
          ./gate.nix
          # ./hardware-configuration.nix
        ];
      };

      checks.x86_64-linux.network = demarc.lib.simulate {
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
        inherit site;
        modules = [ ./gate.nix ];
      };
    };
}
```

nixpkgs is demarc's only input, and nothing is built while Nix evaluates.

## What the module does

Import `demarc.nixosModules.default` on every machine and set `demarc.site`.

On the machine the site names as router it configures:

- systemd-networkd: the uplink by DHCP, a VLAN device for each tagged network, a bridge where a port carries a network untagged, the gateway address on each;
- nftables: one table, `inet demarc`, with what each network reaches, the ports the site opens and forwards, NAT to the uplink and a named counter per rule. It is a table of its own, so reloading it leaves Tailscale's and anyone else's alone;
- Kea: a pool and the reservations for each network;
- Unbound: a validating resolver that answers for `<host>.<domain>` and the names in `lan.dns`, with their tailnet addresses for queries from the tailnet;
- chrony, for the networks with `ntp` on;
- Tailscale's subnet routes, for the networks with `tailnet` on, when `services.tailscale` is enabled.

The firewall is the site's, not NixOS's. `networking.firewall` is turned off on the router, so `allowedTCPPorts`, a service's `openFirewall` and the rest of its options do nothing there; a port is opened by saying so in the site. Three things come from the machine and not the site: ssh is let in from the `admin` networks on the ports `services.openssh` listens on, Tailscale's port is open on the uplink when `services.tailscale` is enabled, and the router answers ping on every interface, the uplink included.

What the site cannot say goes in two options, as nftables rules tried after the site's and before the rest is dropped:

```nix
demarc.router.extraInputRules = ''iifname "wg0" udp dport 53 accept'';
demarc.router.extraForwardRules = ''
  iifname "wg0" oifname "vlan10" accept
  iifname "vlan10" oifname "wg0" accept
'';
```

The site knows nothing of them, so the checks below still hold the router to what the site says: a rule here that lets guests into `home` fails the build.

On every machine, router or not:

- `config.demarc.site`: the whole site;
- `config.demarc.host`: this machine's reservation, `{ ip, mac, clientId, vlan, publishDns }`, or null;
- `config.demarc.vlan`: the network it is on, or null.

## Proof

Two things check the router against the site, and both work out what should happen from the site alone, not from the configuration demarc rendered.

**At build time.** Building the router's system sends real packets through its firewall table in network namespaces and fails unless each fares as the site says. A newcomer on every network, every host the site lets someone reach, the internet and a tailnet peer each try all the others and the router, on the ports the site names there, the port on either side of each, and ping, ssh, HTTP, HTTPS, DNS and NTP besides: about 1250 packets for the site in the picture. It needs no KVM and takes a fraction of a second. `demarc.router.checkFirewall = false` turns it off on a builder that cannot create user namespaces.

It does not see IPv6, connection states, or any nftables table but `inet demarc`.

**In VMs.** `demarc.lib.simulate { pkgs, site, modules }` is a NixOS test of three machines: the router, booted with your modules beside demarc's; an internet with a signed DNS root, a time server and a DHCP server for each uplink; and one machine holding a network namespace for every host in the site and a newcomer on each network. Switches and access points are not in it: each network is a wire. A router that is a MikroTik is RouterOS CHR instead, MikroTik's build for VMs, running its script from blank; MikroTik's licence does not allow redistributing CHR, so you pass its disk image as `chr`. It checks that

- each host is leased its reserved address, and a newcomer one from the pool, with the right gateway, name server and domain;
- each network resolves every published name, no unpublished one, the `lan.dns` names and a signed name from the internet, and each address resolves back to its name;
- each network reaches exactly the networks, hosts and ports the site says, and the internet from the router's address;
- the networks with `ntp` get the time from the router and the others do not;
- from the internet the router answers ping, takes the ports the site opens, passes on the ports it forwards, and nothing else gets in;
- with several uplinks, the internet is reached from the next one while the preferred one's gateway is silent, and from the preferred one again once it answers.

Whether a UDP port on the router itself is open cannot be told from outside, since a service may stay silent; the simulation checks only that a closed one takes nothing.

demarc's own tests run the simulation for three sites, and then against fifteen routers that each fail their site in one way, such as a moved reservation or a pinhole that also lets ssh through; it must notice every one. The firewall check is likewise run against the firewall with each of its accepting rules deleted and with twenty-five holes cut in it, and the site check against sixty-eight mistakes in a site.

The tailnet in a simulation is a wire with Tailscale's interface name on it, not Tailscale.

## MikroTiks

A site also names its MikroTik switches and access points, and the router when it is one: each one's model, its ports with what they carry and where their cables lead, and the Wi-Fi networks. demarc checks both ends of every cable agree, and `demarc.lib.routeros { site; }` renders each appliance's whole configuration from one model of it, two ways:

- `scripts.<appliance>`: a RouterOS script for a blank device. It brings management back first and turns VLAN filtering on last; a router's lets nothing in from its uplinks before its firewall is whole. It adds everything and so runs once: to run it again the device is reset first.
- `terraform`: JSON for terraform-provider-routeros, for devices kept under Terraform. It does not take over a device its script configured: for that each resource has to be imported, which demarc does not write for you yet.

No secret enters the Nix store. A script takes its secrets as RouterOS variables, named in `secrets.<appliance>`, and stops before changing anything if one is missing; Terraform reads them through a command you name.

A MikroTik router does what the NixOS router does, with the differences under Limits.

demarc's tests hold the scripts to the rules a blank device needs and validate the Terraform against the provider's schema; the Terraform has never been applied to a device. On request, `nix build -f tests/routeros/chr appliances` boots the home site's scripts on CHR cabled to its simulated router as the site says, and checks every port hands a client the address the site gives it; `flat` and `tagged` simulate those sites with CHR as the router, and `drops-a-reservation`, `widens-a-pinhole` and `forgets-nat` are routers their simulation must notice. None of them is a flake check, since each needs CHR, and CHR has no radios, so no Wi-Fi is exercised.

## The picture

`demarc.lib.diagram site` is the site as an SVG document, drawn in Nix with nothing else: every device with its ports, each cable with what it carries, the VLANs with what they reach, the Wi-Fi networks and the hosts without a cable. The one at the top is `tests/sites/home`.

```nix
packages.x86_64-linux.network = pkgs.writeText "network.svg" (demarc.lib.diagram site);
```

## Fields of your own

A site is evaluated by the module system, so a fleet adds what it records beside the network as one more module:

```nix
{ lib, ... }:
{
  options.machines = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule {
        options.tags = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = "Its tags in the fleet.";
        };
      }
    );
  };
}
```

```nix
site = demarc.lib.evalSite [ ./network.nix ./fleet.nix ];
```

## Limits

- IPv4 only. The router gives the LAN no IPv6 and its firewall is not checked for it.
- An uplink takes its address by DHCP: no PPPoE, no static address.
- A NixOS router has one uplink.
- A forward goes to the same port it came in on, and is not reached by the router's outside address from inside the LAN.
- Tailscale is the only VPN the site knows; any other is rules of your own.
- A MikroTik router does not validate DNSSEC, gives the tailnet no answers of its own and routes no tailnet. It refuses the names of the site's unpublished hosts, but asks upstream for any other name in the domain.
- A switch or access point is configured only when it has a management port of its own, and an access point only for networks tagged on that port.
- RouterOS is the only appliance firmware.

## Working on it

`nix flake check` runs every check, the eighteen simulations among them, which need KVM. The RouterOS simulations are not among them and run as above. `tests/regenerate.sh` rewrites the recorded results after a change that is meant to alter them.

MIT licensed.
