{ lib, config, ... }:
let
  inherit (lib) mkOption types;
  inherit (import ./types.nix { inherit lib site; })
    ipv4
    mac
    cableEnd
    names
    ;
  net = import ../lib/net.nix { inherit lib; };
  site = config;

  model = {
    freeformType = types.attrsOf types.raw;
    options.ports = mkOption {
      type = types.listOf types.str;
      description = "Its ports, as the firmware names them.";
    };
  };

  appliance =
    { name, config, ... }:
    {
      options = {
        model = mkOption {
          type = names.model;
          description = "Its hardware model.";
        };
        location = mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "Where it is installed.";
        };
        lan = mkOption {
          type = types.submodule {
            options = {
              ip = mkOption {
                type = ipv4;
                description = "Its management address.";
              };
              vlan = mkOption {
                type = names.vlan;
                description = "The VLAN it is managed on.";
              };
              clientId = mkOption {
                type = types.raw;
                readOnly = true;
                description = "The DHCP client id it sends: its name, so a replacement unit gets the same address.";
                default = net.textClientId name;
              };
            };
          };
          description = "Its management address, which the router reserves for its client id.";
        };
        managementPort = mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "The port it is managed through, kept out of its bridge; null when it is managed through the bridge.";
        };
        vlans = mkOption {
          type = types.listOf names.vlan;
          default = [ ];
          description = "The VLANs a switch bridges; empty on an access point.";
        };
        defaultVlan = mkOption {
          type = types.nullOr names.vlan;
          default = null;
          description = "The VLAN a switch port carries untagged unless the port names another.";
        };
        wifi = mkOption {
          type = types.nullOr (types.nonEmptyListOf names.wifi);
          default = null;
          description = "The Wi-Fi networks an access point broadcasts; null on a switch.";
        };
        ports = mkOption {
          type = types.attrsOf (types.submodule (port name config));
          description = "Its ports, by the firmware's name for each.";
        };
      };

      config.ports = lib.genAttrs site.models.${config.model}.ports (_: { });
    };

  port =
    applianceName: appliance:
    { name, config, ... }:
    let
      leadsTo = net.parseCableEnd config.cable;
      incoming = lib.findFirst (
        cable: cable.to == applianceName && cable.toPort == name
      ) null site.lan.cables;
      isUplink =
        site.router.appliance == applianceName
        && lib.any (uplink: uplink.port == name) (lib.attrValues site.router.uplinks);
      bridged = vlan: lib.elem vlan appliance.vlans;
    in
    {
      options = {
        vlan = mkOption {
          type = types.nullOr names.vlan;
          default = appliance.defaultVlan;
          defaultText = lib.literalMD "the appliance's defaultVlan";
          description = "The VLAN it carries untagged.";
        };
        tagged = mkOption {
          type = types.listOf names.vlan;
          default = [ ];
          description = "The VLANs it also carries, tagged.";
        };
        trunk = mkOption {
          type = types.bool;
          default = false;
          description = "Whether it carries every VLAN the switch bridges, tagged; on the management port the appliance's own VLAN stays untagged.";
        };
        carries = mkOption {
          type = types.raw;
          readOnly = true;
          description = "What it carries, as { untagged, tagged }: only VLANs the switch bridges, and on the management port the appliance's own VLAN untagged with its Wi-Fi VLANs tagged.";
          default =
            if isUplink then
              net.carried null [ ]
            else if name == appliance.managementPort then
              net.carried appliance.lan.vlan (
                if appliance.wifi != null then
                  map (network: site.wifi.${network}.vlan) appliance.wifi
                else
                  lib.optionals config.trunk appliance.vlans
              )
            else if config.trunk then
              net.carried null appliance.vlans
            else
              net.carried (if bridged config.vlan then config.vlan else null) (lib.filter bridged config.tagged);
        };
        poe = mkOption {
          type = types.nullOr (
            types.enum [
              "auto-on"
              "forced-on"
              "off"
            ]
          );
          default = null;
          description = "Its PoE output; the firmware's default when null.";
        };
        cable = mkOption {
          type = types.nullOr cableEnd;
          default = null;
          description = "Where its cable leads: a host (\"nas\"), a host's NIC (\"nas:eno1\"), another appliance's port (\"switch:ether1\") or a router port by its label (\"gw:lan\"). Write each cable once, at either end.";
        };
        label = mkOption {
          type = types.nullOr types.str;
          default =
            if config.cable == null then
              if incoming == null then null else "${incoming.appliance} ${incoming.port}"
            else if leadsTo.port == null then
              leadsTo.name
            else
              "${leadsTo.name} ${leadsTo.port}";
          defaultText = lib.literalMD "where its cable leads";
          description = "The port's comment on the appliance.";
        };
      };
    };

  wifiNetwork =
    { config, ... }:
    {
      options = {
        ssid = mkOption {
          type = types.str;
          description = "The network name clients see.";
        };
        vlan = mkOption {
          type = names.vlan;
          description = "The VLAN its clients join.";
        };
        security = mkOption {
          type = types.enum [
            "wpa2"
            "wpa3"
            "wpa2-wpa3"
          ];
          default = "wpa2-wpa3";
          description = "The WPA versions clients may use.";
        };
        hidden = mkOption {
          type = types.bool;
          default = false;
          description = "Whether access points hide the SSID.";
        };
        secret = mkOption {
          type = types.str;
          default = "wifi-${lib.toLower config.ssid}";
          defaultText = lib.literalMD "`wifi-<ssid>`, in lower case";
          description = "The name of the secret holding its passphrase.";
        };
      };
    };
in
{
  options = {
    models = mkOption {
      type = types.attrsOf (types.submodule model);
      description = "Appliance hardware by model. The built-in ones are in lib/models.nix; add your own here.";
    };

    appliances = mkOption {
      type = types.attrsOf (types.submodule appliance);
      default = { };
      description = "The switches and access points, with what each port carries and is cabled to.";
    };

    wifi = mkOption {
      type = types.attrsOf (types.submodule wifiNetwork);
      default = { };
      description = "The Wi-Fi networks; each access point lists the ones it broadcasts.";
    };

    wifiBlocked = mkOption {
      type = types.listOf mac;
      default = [ ];
      description = "MAC addresses no access point lets onto any Wi-Fi network.";
    };
  };

  config.models = import ../lib/models.nix;
}
