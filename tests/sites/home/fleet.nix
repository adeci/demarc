# What this fleet records beyond its network, the way a site adds fields of its own.
{ lib, ... }:
{
  options.lan.vlans = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule {
        options.ownDevices = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Whether its devices are the household's own; this fleet's monitoring leaves the others alone.";
        };
      }
    );
  };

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
