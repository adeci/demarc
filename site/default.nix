{
  lib,
  config,
  demarc,
  ...
}:
let
  inherit (demarc) types;
  inherit (lib) attrNames;
in
{
  imports = [
    ./lan.nix
    ./router.nix
    ./hosts.nix
    ./appliances.nix
    ./rules.nix
  ];

  options.rules = lib.mkOption {
    type = lib.types.listOf lib.types.attrs;
    default = [ ];
    internal = true;
    description = "What must hold across the site, each as { ok, at, message }; at lists the paths the message is about.";
  };

  config._module.args.names = {
    vlan = types.name "a VLAN" (attrNames config.lan.vlans);
    host = types.name "a LAN host" (attrNames config.lan.hosts);
    machine = types.name "a machine" (attrNames config.machines);
    appliance = types.name "an appliance" (attrNames config.appliances);
    wifi = types.name "a Wi-Fi network" (attrNames config.wifi);
    model = types.name "a known model" (attrNames config.models);
    cableEnd = types.cableEnd (lib.unique (attrNames config.machines ++ attrNames config.lan.hosts));
  };
}
