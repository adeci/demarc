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

  port =
    applianceName: appliance:
    types.record (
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
          vlan =
            fieldOr appliance.defaultVlan (types.nullOr names.vlan)
              "The VLAN it carries untagged; the appliance's defaultVlan unless written.";
          tagged = fieldOr [ ] (types.listOf names.vlan) "The VLANs it also carries, tagged.";
          trunk =
            fieldOr false types.flag
              "Whether it carries every VLAN the switch bridges, tagged; on the management port the appliance's own VLAN stays untagged.";
          carries =
            derived
              (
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
                  net.carried (if bridged config.vlan then config.vlan else null) (lib.filter bridged config.tagged)
              )
              "What it carries, as { untagged, tagged }: only VLANs the switch bridges, and on the management port the appliance's own VLAN untagged with its Wi-Fi VLANs tagged.";
          poe = fieldOr null (types.nullOr (
            types.oneOf [
              "auto-on"
              "forced-on"
              "off"
            ]
          )) "Its PoE output; the firmware's default when null.";
          cable =
            fieldOr null (types.nullOr names.cableEnd)
              "Where its cable leads: a host (\"nas\"), a host's NIC (\"nas:eno1\"), another appliance's port (\"switch:ether1\") or a router port by its label (\"gw:lan\"). Write each cable once, at either end.";
          label =
            fieldOr
              (
                if config.cable == null then
                  if incoming == null then null else "${incoming.appliance} ${incoming.port}"
                else if leadsTo.port == null then
                  leadsTo.name
                else
                  "${leadsTo.name} ${leadsTo.port}"
              )
              (types.nullOr types.text)
              "The port's comment on the appliance: where its cable leads, unless written.";
        };
      }
    );
in
{
  options = {
    models = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          freeformType = lib.types.attrsOf lib.types.raw;
          options.ports = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            description = "Its ports, as the firmware names them.";
          };
        }
      );
      description = "Appliance hardware by model. The built-in ones are in lib/models.nix; add your own here.";
    };

    appliances = lib.mkOption {
      type = types.attrsOf (
        types.record (
          { name, config, ... }:
          {
            options = {
              model = field names.model "Its hardware model.";
              location = fieldOr null (types.nullOr types.text) "Where it is installed.";
              lan = fieldOr { } (types.record {
                options = {
                  ip = field types.ipv4 "Its management address.";
                  vlan = field names.vlan "The VLAN it is managed on.";
                  clientId = derived (net.textClientId name) "The DHCP client id it sends: its name, so a replacement unit gets the same address.";
                };
              }) "Its management address, which the router reserves for its client id.";
              managementPort =
                fieldOr null (types.nullOr types.text)
                  "The port it is managed through, kept out of its bridge; null when it is managed through the bridge.";
              vlans =
                fieldOr [ ] (types.listOf names.vlan)
                  "The VLANs a switch bridges; empty on an access point.";
              defaultVlan =
                fieldOr null (types.nullOr names.vlan)
                  "The VLAN a switch port carries untagged unless the port names another.";
              wifi = fieldOr null (types.nullOr (
                types.nonEmptyListOf names.wifi
              )) "The Wi-Fi networks an access point broadcasts; null on a switch.";
              ports = lib.mkOption {
                type = types.attrsOf (port name config);
                description = "Its ports, by the firmware's name for each.";
              };
            };

            config.ports = lib.genAttrs site.models.${config.model}.ports (_: { });
          }
        )
      );
      default = { };
      description = "The switches and access points, with what each port carries and is cabled to.";
    };

    wifi = lib.mkOption {
      type = types.attrsOf (
        types.record (
          { config, ... }:
          {
            options = {
              ssid = field types.text "The network name clients see.";
              vlan = field names.vlan "The VLAN its clients join.";
              security = fieldOr "wpa2-wpa3" (types.oneOf [
                "wpa2"
                "wpa3"
                "wpa2-wpa3"
              ]) "The WPA versions clients may use.";
              hidden = fieldOr false types.flag "Whether access points hide the SSID.";
              secret =
                fieldOr "wifi-${lib.toLower config.ssid}" types.text
                  "The name of the secret holding its passphrase.";
            };
          }
        )
      );
      default = { };
      description = "The Wi-Fi networks; each access point lists the ones it broadcasts.";
    };

    wifiBlocked =
      fieldOr [ ] (types.listOf types.mac)
        "MAC addresses no access point lets onto any Wi-Fi network.";
  };

  config.models = import ../lib/models.nix;
}
