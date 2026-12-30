{ lib, ... }:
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
}
