{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  inputs.demarc.url = "github:adeci/demarc";
  inputs.demarc.inputs.nixpkgs.follows = "nixpkgs";

  outputs =
    { nixpkgs, demarc, ... }:
    let
      site = demarc.lib.evalSite [ ./network.nix ];
    in
    {
      nixosConfigurations.gate = nixpkgs.lib.nixosSystem {
        modules = [
          demarc.nixosModules.default
          { demarc.site = site; }
          ./gate.nix
          # ./hardware-configuration.nix
        ];
      };

      # The network booted in VMs and held to network.nix: nix build .#checks.x86_64-linux.network
      checks.x86_64-linux.network = demarc.lib.simulate {
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
        inherit site;
        modules = [ ./gate.nix ];
      };
    };
}
