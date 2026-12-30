# demarc

One description of a home network, in Nix. From it a NixOS machine or a MikroTik becomes the router, the switches and access points get their configuration, every machine can read the network's facts, and the whole network is booted in VMs and held to what you wrote.

![A site drawn by demarc: a router, two switches, two access points and their cables](tests/sites/home/diagram.svg)

Status: new. It reproduces one real home network's router configuration and passes its own simulations, on NixOS and on RouterOS in VMs; nobody runs it in production yet, and nothing has run on a real MikroTik.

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

## Using it

`nix flake init -t github:adeci/demarc` writes the site above and this flake:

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
- nftables: one table, `inet demarc`, with what each network reaches, the pinholes, NAT to the uplink and a named counter per rule. It is a table of its own, so reloading it leaves Tailscale's and anyone else's alone;
- Kea: a pool and the reservations for each network;
- Unbound: a validating resolver that answers for `<host>.<domain>` and the names in `lan.dns`, with their tailnet addresses for queries from the tailnet;
- chrony, for the networks with `ntp` on;
- Tailscale's subnet routes, for the networks with `tailnet` on, when `services.tailscale` is enabled.

The firewall's ssh and Tailscale rules follow `services.openssh` and `services.tailscale` as the machine has them. Everything is set through ordinary NixOS options, so the machine's own modules add to it or override it the usual way.

On every machine, router or not:

- `config.demarc.site`: the whole site;
- `config.demarc.host`: this machine's reservation, `{ ip, mac, clientId, vlan, publishDns }`, or null;
- `config.demarc.vlan`: the network it is on, or null.

## Proof

Two things check the router against the site, and both work out what should happen from the site alone, not from the configuration demarc rendered.

**At build time.** Building the router's system sends real packets through its firewall table in network namespaces, one probe for each thing the site says may or may not happen, and fails unless every one fares as the site says. It needs no KVM and takes a fraction of a second. `demarc.router.checkFirewall = false` turns it off on a builder that cannot create user namespaces.

**In VMs.** `demarc.lib.simulate { pkgs, site, modules }` is a NixOS test of three machines: the router, booted with your modules beside demarc's; an internet with a signed DNS root, a time server and a DHCP server for each uplink; and one machine holding a network namespace for every host in the site and a newcomer on each network. A router that is a MikroTik is RouterOS CHR instead, MikroTik's build for VMs, running its script from blank; MikroTik's licence does not allow redistributing CHR, so you pass its disk image as `chr`. It checks that

- each host is leased its reserved address, and a newcomer one from the pool, with the right gateway, name server and domain;
- each network resolves every published name, no unpublished one, the `lan.dns` names and a signed name from the internet, and each address resolves back to its name;
- each network reaches exactly the networks, hosts and ports the site says, and the internet from the router's address;
- the networks with `ntp` get the time from the router and the others do not;
- nothing gets in from the internet;
- with several uplinks, the internet is reached from the next one while the preferred one's gateway is silent, and from the preferred one again once it answers.

demarc's own tests run the simulation for three sites, and then against fifteen routers that each fail their site in one way, such as a moved reservation or a widened pinhole; it must notice every one.

The tailnet in a simulation is a wire with Tailscale's interface name on it, not Tailscale.

## MikroTiks

A site also names its MikroTik switches and access points, and the router when it is one: each one's model, its ports with what they carry and where their cables lead, and the Wi-Fi networks. demarc checks both ends of every cable agree, and `demarc.lib.routeros { site; }` renders each appliance's whole configuration from one model of it, two ways:

- `scripts.<appliance>`: a RouterOS script for a blank device. It brings management back first and turns VLAN filtering on last; a router's lets nothing in from its uplinks before its firewall is whole.
- `terraform`: JSON for terraform-provider-routeros, for devices kept under Terraform.

No secret enters the Nix store. A script takes its secrets as RouterOS variables, named in `secrets.<appliance>`, and stops before changing anything if one is missing; Terraform reads them through a command you name.

A MikroTik router does what the NixOS router does, with the differences under Limits.

demarc's tests hold the scripts to the rules a blank device needs and validate the Terraform against the provider's schema. On request, `nix build -f tests/routeros/chr appliances` boots the home site's scripts on CHR cabled to its simulated router as the site says, and checks every port hands a client the address the site gives it; `flat` and `tagged` simulate those sites with CHR as the router, and `drops-a-reservation`, `widens-a-pinhole` and `forgets-nat` are routers their simulation must notice. None of them is a flake check, since each needs CHR.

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

- IPv4 only.
- A NixOS router has one uplink.
- A MikroTik router does not validate DNSSEC, gives the tailnet no answers of its own and routes no tailnet. It refuses the names of the site's unpublished hosts, but asks upstream for any other name in the domain.
- A switch or access point is configured only when it has a management port of its own, and an access point only for networks tagged on that port.
- RouterOS is the only appliance firmware.

## Working on it

`nix flake check` runs everything; the simulations need KVM. `tests/regenerate.sh` rewrites the recorded results after a change that is meant to alter them.

MIT licensed.
