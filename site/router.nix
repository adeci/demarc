{ lib, config, ... }:
let
  inherit (lib) mkOption types;
  inherit (import ./types.nix { inherit lib site; }) ports names;
  net = import ../lib/net.nix { inherit lib; };
  site = config;
  inherit (config) router;

  uplinkPorts = lib.mapAttrsToList (_: uplink: uplink.port) router.uplinks;
  vlansWithId = lib.attrNames (lib.filterAttrs (_: vlan: vlan.id != null) site.lan.vlans);

  port =
    { name, config, ... }:
    {
      options = {
        interface = mkOption {
          type = types.str;
          description = "Its Linux interface name.";
        };
        vlan = mkOption {
          type = types.nullOr names.vlan;
          default = null;
          description = "The VLAN it carries untagged, bridged with the router's own interface on that VLAN.";
        };
        tagged = mkOption {
          type = types.listOf names.vlan;
          default = [ ];
          description = "The VLANs it carries tagged.";
        };
        trunk = mkOption {
          type = types.bool;
          default = false;
          description = "Whether it carries every VLAN that has an id, tagged.";
        };
        carries = mkOption {
          type = types.raw;
          readOnly = true;
          description = "What it carries, as { untagged, tagged }; nothing on an uplink.";
          default =
            if lib.elem name uplinkPorts then
              net.carried null [ ]
            else
              net.carried config.vlan (if config.trunk then vlansWithId else config.tagged);
        };
      };
    };

  uplink =
    { config, ... }:
    {
      options = {
        port = mkOption {
          type = names.routerPort;
          description = "The router port cabled to the provider.";
        };
        priority = mkOption {
          type = types.ints.between 1 255;
          default = 1;
          description = "Its rank among the uplinks; 1 is preferred.";
        };
        interface = mkOption {
          type = types.raw;
          readOnly = true;
          description = "The interface the port is on the router.";
          default = if router.machine != null then router.ports.${config.port}.interface else config.port;
        };
      };
    };
in
{
  options.router = {
    machine = mkOption {
      type = types.nullOr names.machine;
      default = null;
      description = "The NixOS machine that routes the LAN.";
    };
    appliance = mkOption {
      type = types.nullOr names.appliance;
      default = null;
      description = "The appliance that routes the LAN, when no machine does.";
    };
    name = mkOption {
      type = types.raw;
      readOnly = true;
      description = "The router's name, whichever it is.";
      default = if router.machine != null then router.machine else router.appliance;
    };

    ports = mkOption {
      type = types.attrsOf (types.submodule port);
      default = { };
      description = "A machine router's ports, by the label on its case.";
    };

    uplinks = mkOption {
      type = types.attrsOf (types.submodule uplink);
      default = { };
      description = "The router's ways out to the internet, by name.";
    };

    open = ports "on the router itself that the internet reaches";

    forwards = mkOption {
      type = types.attrsOf (
        types.submodule {
          options = ports "passed on" // {
            host = mkOption {
              type = names.host;
              description = "The LAN host the ports lead to.";
            };
          };
        }
      );
      default = { };
      description = "Ports the router passes on from the internet to a LAN host, by what they are for.";
    };
  };
}
