{ config, lib, ... }:
let
  inherit (config.demarc) site;
  vlans = lib.attrValues site.lan.vlans;
  routes = "--advertise-routes=${
    lib.concatMapStringsSep "," (vlan: vlan.cidr) (lib.filter (vlan: vlan.tailnet) vlans)
  }";
in
{
  imports = [
    ./networkd.nix
    ./firewall.nix
    ./dhcp-dns.nix
  ];

  options.demarc.router.enable = lib.mkOption {
    type = lib.types.bool;
    default = site.router.machine == config.networking.hostName;
    defaultText = lib.literalExpression "config.demarc.site.router.machine == config.networking.hostName";
    description = "Whether this machine routes the site's LAN: its VLANs' gateways, firewall, DHCP, DNS and time.";
  };

  config = lib.mkIf config.demarc.router.enable {
    services.chrony = lib.mkIf (lib.any (vlan: vlan.ntp) vlans) {
      enable = true;
      extraConfig = lib.concatMapStringsSep "\n" (vlan: "allow ${vlan.cidr}") (
        lib.filter (vlan: vlan.ntp) vlans
      );
    };

    services.tailscale = lib.mkIf (lib.any (vlan: vlan.tailnet) vlans) {
      extraUpFlags = [ routes ];
      extraSetFlags = [ routes ];
      useRoutingFeatures = "server";
    };
  };
}
