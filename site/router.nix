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
  inherit (config) router;

  uplinkPorts = lib.mapAttrsToList (_: uplink: uplink.port) router.uplinks;
  tagged = lib.attrNames (lib.filterAttrs (_: vlan: vlan.id != null) site.lan.vlans);

  routerPort = types.name "a router port" (
    if router.machine != null then
      lib.attrNames router.ports
    else if router.appliance != null then
      site.models.${site.appliances.${router.appliance}.model}.ports
    else
      [ ]
  );
in
{
  options.router = {
    machine = fieldOr null (types.nullOr names.machine) "The NixOS machine that routes the LAN.";
    appliance =
      fieldOr null (types.nullOr names.appliance)
        "The appliance that routes the LAN, when no machine does.";
    name = derived (
      if router.machine != null then router.machine else router.appliance
    ) "The router's name, whichever it is.";

    ports = lib.mkOption {
      type = types.attrsOf (
        types.record (
          { name, config, ... }:
          {
            options = {
              interface = field types.text "Its Linux interface name.";
              vlan =
                fieldOr null (types.nullOr names.vlan)
                  "The VLAN it carries untagged, bridged with the router's own interface on that VLAN.";
              tagged = fieldOr [ ] (types.listOf names.vlan) "The VLANs it carries tagged.";
              trunk = fieldOr false types.flag "Whether it carries every VLAN that has an id, tagged.";
              carries = derived (
                if lib.elem name uplinkPorts then
                  net.carried null [ ]
                else
                  net.carried config.vlan (if config.trunk then tagged else config.tagged)
              ) "What it carries, as { untagged, tagged }; nothing on an uplink.";
            };
          }
        )
      );
      default = { };
      description = "A machine router's ports, by the label on its case.";
    };

    uplinks = lib.mkOption {
      type = types.attrsOf (
        types.record (
          { config, ... }:
          {
            options = {
              port = field routerPort "The router port cabled to the provider.";
              priority = fieldOr 1 (types.between 1 255) "Its rank among the uplinks; 1 is preferred.";
              interface = derived (
                if router.machine != null then router.ports.${config.port}.interface else config.port
              ) "The interface the port is on the router.";
            };
          }
        )
      );
      default = { };
      description = "The router's ways out to the internet, by name.";
    };
  };
}
