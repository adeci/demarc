{ lib, config, ... }:
let
  inherit (lib) mkOption types;
  inherit (import ./types.nix { inherit lib site; })
    ipv4
    cidr
    mac
    clientId
    names
    ;
  site = config;

  reservation = {
    mac = mkOption {
      type = mac;
      description = "Its MAC address, which the router's DHCP server reserves the address for.";
    };
    ip = mkOption {
      type = ipv4;
      description = "Its reserved address.";
    };
    vlan = mkOption {
      type = names.vlan;
      description = "The VLAN it is on.";
    };
  };

  machine.options = {
    tailnet = mkOption {
      type = types.nullOr ipv4;
      default = null;
      description = "Its tailnet address.";
    };
    lan = mkOption {
      type = types.nullOr (types.submodule machineLan);
      default = null;
      description = "Its reserved address on the LAN; null for a machine that is not on it.";
    };
  };

  machineLan =
    { config, ... }:
    {
      options = reservation // {
        clientId = mkOption {
          type = types.nullOr clientId;
          default = null;
          description = "The DHCP client id it sends; the reservation then matches it instead of the MAC.";
        };
        extra = mkOption {
          type = types.attrsOf (
            types.submodule {
              options = reservation // {
                vlan = mkOption {
                  type = names.vlan;
                  default = config.vlan;
                  defaultText = lib.literalMD "the machine's own";
                  description = "The VLAN the NIC is on.";
                };
              };
            }
          );
          default = { };
          description = "Its other NICs, such as a BMC; each is host <machine>-<label>.";
        };
      };
    };

  vm.options = {
    host = mkOption {
      type = names.machine;
      description = "The machine it runs on.";
    };
    lan = mkOption {
      type = types.submodule { options = reservation; };
      description = "Its reserved address on the LAN.";
    };
  };

  device.options.lan = mkOption {
    type = types.submodule {
      options = reservation // {
        mac = mkOption {
          type = types.nullOr mac;
          default = null;
          description = "Its MAC address; null for a device given its address by hand, which gets a name but no reservation.";
        };
        publishDns = mkOption {
          type = types.bool;
          default = true;
          description = "Whether the router answers for <name>.<lan domain>.";
        };
      };
    };
    description = "Its address on the LAN.";
  };
in
{
  options = {
    machines = mkOption {
      type = types.attrsOf (types.submodule machine);
      default = { };
      description = "The machines the fleet manages.";
    };

    vms = mkOption {
      type = types.attrsOf (types.submodule vm);
      default = { };
      description = "Virtual machines with their own address on the LAN.";
    };

    devices = mkOption {
      type = types.attrsOf (types.submodule device);
      default = { };
      description = "LAN devices the fleet does not manage, such as a printer.";
    };

    tailnet = {
      domain = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "The tailnet's MagicDNS domain; each machine answers as <name>.<domain>. Null without a tailnet.";
      };
      cidr = mkOption {
        type = cidr;
        default = "100.64.0.0/10";
        description = "The range every tailnet address is in.";
      };
      addresses = mkOption {
        type = types.raw;
        readOnly = true;
        description = "The tailnet address of each machine that has one.";
        default = lib.mapAttrs (_: machine: machine.tailnet) (
          lib.filterAttrs (_: machine: machine.tailnet != null) site.machines
        );
      };
    };
  };
}
