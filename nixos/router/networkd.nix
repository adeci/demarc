{ config, lib, ... }:
let
  inherit (config.demarc) site;
  inherit (site.lan) vlans;
  uplinks = lib.attrValues site.router.uplinks;
  ports = lib.filter (port: !lib.any (uplink: uplink.interface == port.interface) uplinks) (
    lib.attrValues site.router.ports
  );
  carries = port: port.carries.untagged != null || port.carries.tagged != [ ];

  untagged = name: lib.any (port: port.carries.untagged == name) ports;
  tagged = name: lib.any (port: lib.elem name port.carries.tagged) ports;
  # Bridged with a port that carries it untagged, a VLAN's gateway is on the bridge and its tag on a device beside it.
  tagDevice =
    name: if untagged name then "vlan${toString vlans.${name}.id}" else vlans.${name}.interface;
  prefix = vlan: lib.last (lib.splitString "/" vlan.cidr);

  noIpv6 = {
    LinkLocalAddressing = "no";
    IPv6AcceptRA = false;
  };
  mayBeDown = {
    linkConfig.RequiredForOnline = "no";
    networkConfig = noIpv6;
  };
  units = build: names: lib.listToAttrs (map build names);
in
{
  config = lib.mkIf config.demarc.router.enable {
    networking.useNetworkd = true;
    networking.useDHCP = false;

    boot.kernel.sysctl = {
      "net.ipv4.ip_forward" = 1;
      "net.ipv6.conf.all.forwarding" = 0;
    };

    systemd.network.netdevs =
      units (name: {
        name = "10-${vlans.${name}.interface}";
        value.netdevConfig = {
          Name = vlans.${name}.interface;
          Kind = "bridge";
        };
      }) (lib.filter untagged (lib.attrNames vlans))
      // units (name: {
        name = "20-${tagDevice name}";
        value = {
          netdevConfig = {
            Name = tagDevice name;
            Kind = "vlan";
          };
          vlanConfig.Id = vlans.${name}.id;
        };
      }) (lib.filter tagged (lib.attrNames vlans));

    systemd.network.networks =
      lib.mapAttrs' (
        name: uplink:
        lib.nameValuePair "10-${name}" {
          matchConfig.Name = uplink.interface;
          networkConfig = noIpv6 // {
            DHCP = "ipv4";
          };
          dhcpV4Config.UseDNS = false;
        }
      ) site.router.uplinks
      // units (port: {
        name = "20-${port.interface}";
        value = {
          matchConfig.Name = port.interface;
          linkConfig.RequiredForOnline = if port.carries.tagged != [ ] then "carrier" else "no";
          networkConfig =
            noIpv6
            // lib.optionalAttrs (port.carries.tagged != [ ]) { VLAN = map tagDevice port.carries.tagged; }
            // lib.optionalAttrs (port.carries.untagged != null) {
              Bridge = vlans.${port.carries.untagged}.interface;
            };
        };
      }) (lib.filter carries ports)
      // units (name: {
        name = "20-${tagDevice name}-bridge";
        value = lib.recursiveUpdate mayBeDown {
          matchConfig.Name = tagDevice name;
          networkConfig.Bridge = vlans.${name}.interface;
        };
      }) (lib.filter (name: untagged name && tagged name) (lib.attrNames vlans))
      // lib.mapAttrs' (
        _: vlan:
        lib.nameValuePair "30-${vlan.interface}" (
          mayBeDown
          // {
            matchConfig.Name = vlan.interface;
            address = [ "${vlan.gateway}/${prefix vlan}" ];
          }
        )
      ) vlans
      // units (port: {
        name = "90-spare-${port.interface}";
        value = mayBeDown // {
          matchConfig.Name = port.interface;
        };
      }) (lib.filter (port: !carries port) ports);
  };
}
