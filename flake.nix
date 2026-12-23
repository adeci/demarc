{
  description = "One description of a home network: a NixOS router, its switches and access points, and the tests that prove them";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      inherit (nixpkgs) lib;
      forSystems = lib.genAttrs [
        "x86_64-linux"
        "aarch64-linux"
      ];
    in
    {
      lib = import ./lib { inherit lib; };

      nixosModules.default = ./nixos;

      templates.default = {
        path = ./example;
        description = "A NixOS router and its network, described once and booted in VMs";
      };

      checks = forSystems (
        system:
        import ./tests {
          pkgs = nixpkgs.legacyPackages.${system};
          demarc = self.lib;
          # The template as someone who took it has it.
          example = (import ./example/flake.nix).outputs {
            inherit nixpkgs;
            demarc = self;
          };
        }
      );

      formatter = forSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);
    };
}
