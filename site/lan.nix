{ lib, config, ... }:
let
  inherit (lib) mkOption types;
  inherit (import ./types.nix { inherit lib site; }) ipv4 cidr names;
  net = import ../lib/net.nix { inherit lib; };
  site = config;

  vlan =
    { name, config, ... }:
    {
      options = {
        id = mkOption {
          type = types.nullOr (types.ints.between 1 4094);
          default = null;
          description = "Its 802.1Q tag; null for a network that is never tagged.";
        };
        cidr = mkOption {
          type = cidr;
          description = "Its subnet.";
        };
        gateway = mkOption {
          type = ipv4;
          default = net.host config.cidr 1;
          defaultText = lib.literalMD "the first address of cidr";
          description = "The router's address on it.";
        };
        dhcpPool = {
          start = mkOption {
            type = ipv4;
            default = net.host config.cidr 100;
            defaultText = lib.literalMD "the 100th address of cidr";
            description = "The first address the router's DHCP server hands out.";
          };
          end = mkOption {
            type = ipv4;
            default = net.host config.cidr 250;
            defaultText = lib.literalMD "the 250th address of cidr";
            description = "The last address the router's DHCP server hands out.";
          };
          allowReserved = mkOption {
            type = types.bool;
            default = false;
            description = "Whether reserved addresses may sit inside the pool.";
          };
        };
        tailnet = mkOption {
          type = types.bool;
          default = false;
          description = "Whether the router advertises it to the tailnet as a subnet route.";
        };
        ownDevices = mkOption {
          type = types.bool;
          default = true;
          description = "Whether its devices are the household's own. Off for guests and tenants: the router publishes none of the names they ask for.";
        };
        admin = mkOption {
          type = types.bool;
          default = false;
          description = "Whether its clients may ssh into the router.";
        };
        ntp = mkOption {
          type = types.bool;
          default = lib.any (appliance: appliance.lan.vlan == name) (lib.attrValues site.appliances);
          defaultText = lib.literalMD "on where appliances sit, which take their time from the router";
          description = "Whether the router serves time to it.";
        };
        reaches = {
          everythingBut = mkOption {
            type = types.nullOr (types.listOf names.vlan);
            default = null;
            description = "The VLANs its clients do not reach, when they reach everything else through the router: the internet, the tailnet and every other VLAN. Null when they reach only what wan and hosts say.";
          };
          wan = mkOption {
            type = types.bool;
            default = false;
            description = "Whether its clients reach the internet.";
          };
          hosts = mkOption {
            type = types.attrsOf (
              types.submodule {
                options.tcp = mkOption {
                  type = types.nonEmptyListOf (types.ints.between 1 65535);
                  description = "The TCP ports its clients reach on the host.";
                };
              }
            );
            default = { };
            description = "The LAN hosts on other VLANs its clients reach, by host name.";
          };
        };
        interface = mkOption {
          type = types.str;
          default =
            if lib.any (port: port.vlan == name) (lib.attrValues site.router.ports) then
              "br-${name}"
            else if config.id != null then
              "vlan${toString config.id}"
            else
              throw "lan.vlans.${name} has no id and no router port carries it untagged, so its interface has to be written";
          defaultText = lib.literalMD "`vlan<id>`, or the bridge `br-<name>` when a router port also carries it untagged";
          description = "The router interface holding its gateway.";
        };
      };
    };

  dnsRecord.options = {
    host = mkOption {
      type = types.str;
      description = "The full name.";
    };
    lan = mkOption {
      type = types.nullOr names.host;
      default = null;
      description = "A LAN host, whose reserved address the name resolves to. With tailnet also set, only for queries from the LAN.";
    };
    tailnet = mkOption {
      type = types.nullOr names.machine;
      default = null;
      description = "A machine, whose tailnet address the name resolves to. With lan also set, only for queries from the tailnet.";
    };
  };

  host = lan: {
    inherit (lan) ip vlan;
    mac = lan.mac or null;
    clientId = lan.clientId or null;
    publishDns = lan.publishDns or true;
  };
in
{
  options.lan = {
    domain = mkOption {
      type = types.str;
      description = "The LAN's DNS domain; each host answers as <name>.<domain>.";
    };

    vlans = mkOption {
      type = types.attrsOf (types.submodule vlan);
      default = { };
      description = "The networks the router serves, by name.";
    };

    dns = mkOption {
      type = types.attrsOf (types.submodule dnsRecord);
      default = { };
      description = "Extra names the router answers for, keyed by what they are for.";
    };

    hosts = mkOption {
      type = types.raw;
      readOnly = true;
      description = "Every address on the LAN by host name, as { mac, clientId, ip, vlan, publishDns }: machines and their other NICs, vms, devices and appliances.";
      default =
        lib.mapAttrs (_: device: host device.lan) site.devices
        // lib.mapAttrs (_: vm: host vm.lan) site.vms
        // lib.mapAttrs (_: appliance: host appliance.lan) site.appliances
        // lib.concatMapAttrs (
          name: machine:
          lib.optionalAttrs (machine.lan != null) (
            {
              ${name} = host machine.lan;
            }
            // lib.mapAttrs' (label: nic: lib.nameValuePair "${name}-${label}" (host nic)) machine.lan.extra
          )
        ) site.machines;
    };

    cables = mkOption {
      type = types.raw;
      readOnly = true;
      description = "Every cable written on an appliance port, once, as { appliance, port, to, toPort }; toPort is null when the cable names no port there.";
      default = lib.concatLists (
        lib.mapAttrsToList (
          name: appliance:
          lib.mapAttrsToList (port: settings: {
            appliance = name;
            inherit port;
            to = (net.parseCableEnd settings.cable).name;
            toPort = (net.parseCableEnd settings.cable).port;
          }) (lib.filterAttrs (_: settings: settings.cable != null) appliance.ports)
        ) site.appliances
      );
    };
  };
}
