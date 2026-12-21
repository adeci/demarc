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

  reservation = {
    mac = field types.mac "Its MAC address, which the router's DHCP server reserves the address for.";
    ip = field types.ipv4 "Its reserved address.";
    vlan = field names.vlan "The VLAN it is on.";
  };

  tailnetAddress = demarc.checked {
    description = "a tailnet address";
    check = address: net.isAddress address && net.inBlock site.tailnet.cidr address;
    explain = _: "is not an address in the tailnet's ${site.tailnet.cidr}";
  };
in
{
  options = {
    machines = lib.mkOption {
      type = types.attrsOf (
        types.record {
          options = {
            tailnet = fieldOr null (types.nullOr tailnetAddress) "Its tailnet address.";
            lan = fieldOr null (types.nullOr (
              types.record (
                { config, ... }:
                {
                  options = reservation // {
                    clientId =
                      fieldOr null (types.nullOr types.clientId)
                        "The DHCP client id it sends; the reservation then matches it instead of the MAC.";
                    extra = lib.mkOption {
                      type = types.attrsOf (
                        types.record {
                          options = reservation // {
                            vlan = fieldOr config.vlan names.vlan "The VLAN the NIC is on; the machine's own unless written.";
                          };
                        }
                      );
                      default = { };
                      description = "Its other NICs, such as a BMC; each is host <machine>-<label>.";
                    };
                  };
                }
              )
            )) "Its reserved address on the LAN; null for a machine that is not on it.";
          };
        }
      );
      default = { };
      description = "The machines the fleet manages.";
    };

    vms = lib.mkOption {
      type = types.attrsOf (
        types.record {
          options = {
            host = field names.machine "The machine it runs on.";
            lan = fieldOr { } (types.record { options = reservation; }) "Its reserved address on the LAN.";
          };
        }
      );
      default = { };
      description = "Virtual machines with their own address on the LAN.";
    };

    devices = lib.mkOption {
      type = types.attrsOf (
        types.record {
          options.lan = fieldOr { } (types.record {
            options = reservation // {
              mac = field (types.nullOr types.mac) "Its MAC address; null for a device given its address by hand, which gets a name but no reservation.";
              publishDns = fieldOr true types.flag "Whether the router answers for <name>.<lan domain>.";
            };
          }) "Its address on the LAN.";
        }
      );
      default = { };
      description = "LAN devices the fleet does not manage, such as a printer.";
    };

    tailnet = {
      domain =
        fieldOr null (types.nullOr types.text)
          "The tailnet's MagicDNS domain; each machine answers as <name>.<domain>. Null without a tailnet.";
      cidr = fieldOr "100.64.0.0/10" types.block "The range every tailnet address is in.";
      addresses = derived (lib.mapAttrs (_: machine: machine.tailnet) (
        lib.filterAttrs (_: machine: machine.tailnet != null) site.machines
      )) "The tailnet address of each machine that has one.";
    };
  };
}
