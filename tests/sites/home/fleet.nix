# What this fleet records about each machine beyond its network, the way a site adds fields of its own.
{ lib, demarc, ... }:
{
  options.machines = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule {
        options = {
          class = demarc.fieldOr "nixos" (demarc.types.oneOf [
            "nixos"
            "darwin"
          ]) "The system it runs.";
          tags = demarc.fieldOr [ ] (demarc.types.listOf demarc.types.text) "Its tags in the fleet.";
        };
      }
    );
  };
}
