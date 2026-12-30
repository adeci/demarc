# RouterOS CHR, MikroTik's build for x86 VMs, as the test sites' MikroTiks, each running its demarc script from
# blank: the home site's switches and access points cabled to its NixOS router, the routers of the flat and tagged
# sites in their simulations, and three broken routers their simulation must notice. Whoever builds them fetches CHR
# from MikroTik, whose licence allows no redistribution, so they are no flake checks:
#   nix build --eval-store auto --store ssh-ng://<a machine with KVM> -f tests/routeros/chr <name> -L
{
  lock ? builtins.fromJSON (builtins.readFile ../../../flake.lock),
  pkgs ? import (builtins.fetchTree lock.nodes.nixpkgs.locked) {
    system = "x86_64-linux";
    config.allowUnfreePredicate = package: builtins.match "routeros-chr.*" package.name != null;
  },
}:
let
  inherit (pkgs) lib;
  demarc = import ../../../lib { inherit lib; };
  standIn = import ../../../simulation/chr.nix { inherit pkgs; };

  image = pkgs.runCommand "routeros-chr-7.22.1.img" {
    src = pkgs.fetchurl {
      url = "https://download.mikrotik.com/routeros/7.22.1/chr-7.22.1.img.zip";
      hash = "sha256-aNsT1w9/OOdDVb6/PG9jzThOiujbqcWffhqmlGfDSNU=";
    };
    nativeBuildInputs = [ pkgs.unzip ];
    meta.license = lib.licenses.unfree;
  } "unzip -p $src > $out";

  simulate =
    file: arguments:
    demarc.simulate (
      {
        inherit pkgs;
        site = demarc.evalSite [ file ];
        chr = image;
      }
      // arguments
    );

  # The tagged site's router with its script changed from one thing to another, and the problem that must report.
  breaks =
    name: from: to: noticed:
    let
      script =
        (demarc.routeros { site = standIn.site (demarc.evalSite [ ../../sites/tagged/site.nix ]); })
        .scripts.gate;
    in
    assert lib.hasInfix from script;
    simulate ../../sites/tagged/site.nix {
      name = "demarc-routeros-${name}";
      broken = noticed;
      script = lib.replaceStrings [ from ] [ to ] script;
    };
in
{
  appliances = import ./appliances.nix {
    inherit
      pkgs
      demarc
      standIn
      image
      ;
  };
  flat = simulate ../../sites/flat/site.nix { };
  tagged = simulate ../../sites/tagged/site.nix { };
  drops-a-reservation = breaks "drops-a-reservation" ''
    /ip dhcp-server lease add address="10.10.0.10" client-id="01:02:03:04:05:06:07" comment="nas" mac-address="52:54:00:20:00:01" server="home"
  '' "" "nas gets its address: should give 10.10.0.10";
  widens-a-pinhole =
    breaks "widens-a-pinhole" ''dst-port="631"'' ''dst-port="631-632"''
      "guest reaches printer on tcp 632: should not, but did";
  forgets-nat = breaks "forgets-nat" ''
    /ip firewall nat add action="masquerade" chain="srcnat" comment="postrouting_masquerade" out-interface-list="wan"
  '' "" "guest reaches the internet from the router's address: should, but did not";
}
