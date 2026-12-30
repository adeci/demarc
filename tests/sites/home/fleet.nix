# What this fleet records about each machine beyond its network, the way a site adds fields of its own.
{ lib, ... }:
{
  options.machines = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule {
        options = {
          class = lib.mkOption {
            type = lib.types.enum [
              "nixos"
              "darwin"
            ];
            default = "nixos";
            description = "The system it runs.";
          };
          tags = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "Its tags in the fleet.";
          };
        };
      }
    );
  };
}
