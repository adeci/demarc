{
  lib,
  config,
  demarc,
  names,
  ...
}:
let
  inherit (demarc)
    field
    fieldOr
    derived
    net
    types
    ;
  site = config;

  host = lan: {
    inherit (lan) ip vlan;
    mac = lan.mac or null;
    clientId = lan.clientId or null;
    publishDns = lan.publishDns or true;
  };
in
{
  options.lan = {
    domain = field types.text "The LAN's DNS domain; each host answers as <name>.<domain>.";

    vlans = lib.mkOption {
      type = types.attrsOf (
        types.record (
          { name, config, ... }:
          {
            options = {
              id = fieldOr null (types.nullOr (
                types.between 1 4094
              )) "Its 802.1Q tag; null for a network that is never tagged.";
              cidr = fieldOr (
                if config.id != null && config.id <= 255 then "10.${toString config.id}.0.0/24" else demarc.missing
              ) (demarc.required types.block) "Its subnet; 10.<id>.0.0/24 unless written, for an id up to 255.";
              gateway = fieldOr (net.host config.cidr 1) types.ipv4 "The router's address on it.";
              dhcpPool = {
                start =
                  fieldOr (net.host config.cidr 100) types.ipv4
                    "The first address the router's DHCP server hands out.";
                end =
                  fieldOr (net.host config.cidr 250) types.ipv4
                    "The last address the router's DHCP server hands out.";
                allowReserved = fieldOr false types.flag "Whether reserved addresses may sit inside the pool.";
              };
              tailnet =
                fieldOr false types.flag
                  "Whether the router advertises it to the tailnet as a subnet route.";
              ownDevices =
                fieldOr true types.flag
                  "Whether its devices are the household's own. Off for guests and tenants: the router publishes none of the names they ask for.";
              admin = fieldOr false types.flag "Whether its clients may ssh into the router.";
              ntp =
                fieldOr (lib.any (appliance: appliance.lan.vlan == name) (lib.attrValues site.appliances))
                  types.flag
                  "Whether the router serves time to it; on where appliances sit, which take theirs from the router.";
              reaches = {
                everythingBut =
                  fieldOr null (types.nullOr (types.listOf names.vlan))
                    "The VLANs its clients do not reach, when they reach everything else through the router: the internet, the tailnet and every other VLAN. Null when they reach only what wan and hosts say.";
                wan = fieldOr false types.flag "Whether its clients reach the internet.";
                hosts = lib.mkOption {
                  type = types.attrsOf (
                    types.record {
                      options.tcp = field (types.listOf (types.between 1 65535)) "The TCP ports its clients reach on the host.";
                    }
                  );
                  default = { };
                  description = "The LAN hosts on other VLANs its clients reach, by host name.";
                };
              };
              interface =
                fieldOr
                  (
                    if lib.any (port: port.vlan == name) (lib.attrValues site.router.ports) then
                      "br-${name}"
                    else if config.id != null then
                      "vlan${toString config.id}"
                    else
                      demarc.missing
                  )
                  (demarc.required types.text)
                  "The router interface holding its gateway: vlan<id>, or the bridge br-<name> when a router port also carries it untagged.";
            };
          }
        )
      );
      default = { };
      description = "The networks the router serves, by name.";
    };

    dns = lib.mkOption {
      type = types.attrsOf (
        types.record {
          options = {
            host = field types.text "The full name.";
            lan =
              fieldOr null (types.nullOr names.host)
                "A LAN host, whose reserved address the name resolves to. With tailnet also set, only for queries from the LAN.";
            tailnet =
              fieldOr null (types.nullOr names.machine)
                "A machine, whose tailnet address the name resolves to. With lan also set, only for queries from the tailnet.";
          };
        }
      );
      default = { };
      description = "Extra names the router answers for, keyed by what they are for.";
    };

    hosts =
      derived
        (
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
          ) site.machines
        )
        "Every address on the LAN by host name, as { mac, clientId, ip, vlan, publishDns }: machines and their other NICs, vms, devices and appliances.";

    cables =
      derived
        (lib.concatLists (
          lib.mapAttrsToList (
            name: appliance:
            lib.mapAttrsToList (port: settings: {
              appliance = name;
              inherit port;
              to = (net.parseCableEnd settings.cable).name;
              toPort = (net.parseCableEnd settings.cable).port;
            }) (lib.filterAttrs (_: settings: settings.cable != null) appliance.ports)
          ) site.appliances
        ))
        "Every cable written on an appliance port, once, as { appliance, port, to, toPort }; toPort is null when the cable names no port there.";
  };
}
