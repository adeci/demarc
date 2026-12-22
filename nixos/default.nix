{ config, lib, ... }:
let
  inherit (config.demarc) site host;
in
{
  imports = [ ./router ];

  options.demarc = {
    site = lib.mkOption {
      type = lib.types.raw;
      description = "The site this machine is part of, as `demarc.lib.evalSite` returns it.";
    };

    host = lib.mkOption {
      type = lib.types.raw;
      readOnly = true;
      default = site.lan.hosts.${config.networking.hostName} or null;
      defaultText = lib.literalExpression "config.demarc.site.lan.hosts.\${config.networking.hostName} or null";
      description = "This machine's reservation on the LAN, as `{ ip, mac, clientId, vlan, publishDns }`; null when it has none.";
    };

    vlan = lib.mkOption {
      type = lib.types.raw;
      readOnly = true;
      default = if host == null then null else site.lan.vlans.${host.vlan};
      defaultText = lib.literalExpression "config.demarc.site.lan.vlans.\${config.demarc.host.vlan}";
      description = "The VLAN this machine is on, as the site describes it; null when it is not on the LAN.";
    };
  };
}
