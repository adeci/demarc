{ config, lib, ... }:
let
  inherit (config.demarc) site;
  inherit (site) lan machines tailnet;
  inherit (lan) hosts;
  vlans = lib.attrValues lan.vlans;
  gateways = map (vlan: vlan.interface) vlans;
  onTailnet = tailnet.domain != null;

  # A VLAN without a tag still needs a subnet id that stays the same as others come and go.
  subnetId =
    name: vlan:
    if vlan.id != null then
      vlan.id
    else
      4096 + lib.fromHexString (lib.substring 0 6 (builtins.hashString "sha256" name));

  names = lib.mapAttrs' (
    _: record:
    lib.nameValuePair record.host (
      if record.lan != null then hosts.${record.lan}.ip else machines.${record.tailnet}.tailnet
    )
  ) lan.dns;
  # A name with both answers gives queries from the tailnet, which arrive by split DNS, its tailnet address.
  tailnetNames = lib.mapAttrs' (
    _: record: lib.nameValuePair record.host machines.${record.tailnet}.tailnet
  ) (lib.filterAttrs (_: record: record.lan != null && record.tailnet != null) lan.dns);
  published = lib.filterAttrs (_: host: host.publishDns) hosts;
  transparent = lib.mapAttrsToList (name: _: ''"${name}." transparent'');
  addresses = lib.mapAttrsToList (name: ip: ''"${name}. A ${ip}"'');
in
{
  config = lib.mkIf config.demarc.router.enable {
    services.resolved.enable = false;
    networking.nameservers = [ "127.0.0.1" ];

    services.kea.dhcp4 = {
      enable = true;
      settings = {
        interfaces-config.interfaces = gateways;
        lease-database = {
          type = "memfile";
          persist = true;
          name = "/var/lib/kea/kea-leases4.csv";
        };
        subnet4 = lib.mapAttrsToList (name: vlan: {
          id = subnetId name vlan;
          inherit (vlan) interface;
          subnet = vlan.cidr;
          pools = [ { pool = "${vlan.dhcpPool.start} - ${vlan.dhcpPool.end}"; } ];
          option-data = [
            {
              name = "routers";
              data = vlan.gateway;
            }
            {
              name = "domain-name-servers";
              data = vlan.gateway;
            }
            {
              name = "domain-name";
              data = lan.domain;
            }
          ];
          reservations = lib.concatLists (
            lib.mapAttrsToList (
              hostname: host:
              lib.optional (host.vlan == name && (host.clientId != null || host.mac != null)) (
                {
                  ip-address = host.ip;
                  inherit hostname;
                }
                // (if host.clientId != null then { client-id = host.clientId; } else { hw-address = host.mac; })
              )
            ) hosts
          );
        }) lan.vlans;
      };
    };

    services.unbound = {
      enable = true;
      settings = {
        server = {
          interface = [ "127.0.0.1" ] ++ map (vlan: vlan.gateway) vlans;
          access-control = [
            "127.0.0.0/8 allow"
          ]
          ++ lib.optional onTailnet "${tailnet.cidr} allow"
          ++ map (vlan: "${vlan.cidr} allow") vlans;
          access-control-view = lib.mkIf onTailnet [ "${tailnet.cidr} tailnet" ];
          local-zone = [ ''"${lan.domain}." static'' ] ++ transparent names;
          local-data =
            lib.mapAttrsToList (name: host: ''"${name}.${lan.domain}. A ${host.ip}"'') published
            ++ addresses names;
          local-data-ptr = lib.mapAttrsToList (name: host: ''"${host.ip} ${name}.${lan.domain}"'') published;
          domain-insecure = [ lan.domain ] ++ lib.attrNames names;
          do-ip6 = false;
          prefer-ip6 = false;
        };

        view = lib.mkIf onTailnet [
          {
            name = "tailnet";
            view-first = true;
            local-zone = transparent tailnetNames;
            local-data = addresses tailnetNames;
          }
        ];

        # resolved is off, so the router's own lookups of tailnet names go to MagicDNS; Tailscale's tailnets share ts.net.
        forward-zone = lib.mkIf onTailnet [
          {
            name = if lib.hasSuffix ".ts.net" tailnet.domain then "ts.net." else "${tailnet.domain}.";
            forward-addr = [ "100.100.100.100" ];
          }
        ];
      };
    };

    systemd.services.router-lan-online = {
      description = "Wait for the router's LAN interfaces";
      after = [ "systemd-networkd.service" ];
      requires = [ "systemd-networkd.service" ];
      before = [ "kea-dhcp4-server.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${config.systemd.package}/lib/systemd/systemd-networkd-wait-online ${
          lib.concatMapStringsSep " " (interface: "--interface=${interface}:routable") gateways
        } --timeout=30";
      };
    };

    systemd.services.kea-dhcp4-server = {
      after = [
        "router-lan-online.service"
        "unbound.service"
      ];
      wants = [
        "router-lan-online.service"
        "unbound.service"
      ];
      serviceConfig.RestartSec = "5s";
    };
  };
}
