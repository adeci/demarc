{ pkgs, demarc }:
let
  inherit (pkgs) lib;

  sites = {
    home = [
      ./sites/home/lan.nix
      ./sites/home/machines.nix
      ./sites/home/fleet.nix
    ];
    flat = [ ./sites/flat/site.nix ];
  };

  # Each site evaluates to what its evaluated.json records; regenerate.sh rewrites those.
  site =
    name: modules:
    pkgs.runCommand "demarc-site-${name}"
      {
        evaluated = builtins.toJSON (demarc.evalSite modules);
        passAsFile = [ "evaluated" ];
        nativeBuildInputs = [ pkgs.jq ];
      }
      ''
        diff <(jq -S . ${./sites + "/${name}/evaluated.json"}) <(jq -S . "$evaluatedPath")
        touch $out
      '';

  # The home site's router as NixOS, with the services whose state the firewall depends on.
  router =
    (pkgs.nixos [
      ../nixos
      {
        demarc.site = demarc.evalSite sites.home;
        networking.hostName = "janus";
        services.tailscale.enable = true;
        services.openssh.enable = true;
        system.stateVersion = lib.trivial.release;
      }
    ]).config;

  # What the router module renders for the home site, a file each; regenerate.sh rewrites sites/home/router from it.
  rendered =
    pkgs.runCommand "demarc-router-home"
      {
        router = builtins.toJSON {
          firewall = router.networking.nftables.tables.demarc.content;
          kea = router.services.kea.dhcp4.settings;
          unbound = router.services.unbound.settings;
          chrony = router.services.chrony.extraConfig;
          tailscale = router.services.tailscale.extraUpFlags;
          # nixpkgs' Tailscale module writes one of its own.
          networkd = lib.mapAttrs (_: unit: unit.text) (
            removeAttrs router.systemd.network.units [ "50-tailscale.network" ]
          );
        };
        passAsFile = [ "router" ];
        nativeBuildInputs = [ pkgs.jq ];
      }
      ''
        mkdir -p $out/networkd
        jq -r .firewall "$routerPath" > $out/firewall.nft
        jq -r .chrony "$routerPath" > $out/chrony.conf
        for file in kea unbound tailscale; do
          jq -S ".$file" "$routerPath" > $out/$file.json
        done
        for unit in $(jq -r '.networkd | keys[]' "$routerPath"); do
          jq -r --arg unit "$unit" '.networkd[$unit]' "$routerPath" > $out/networkd/$unit
        done
      '';

  firewall = lib.findSingle (
    check: check.name == "demarc-firewall-janus"
  ) null null router.system.checks;

  source = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ../lib
      ../site
      ./mistakes
      ./sites
    ];
  };
in
lib.mapAttrs' (name: modules: lib.nameValuePair "site-${name}" (site name modules)) sites
// {
  router-home = pkgs.runCommand "demarc-router-home-check" { passthru = { inherit rendered; }; } ''
    diff -r ${./sites/home/router} ${rendered}
    touch $out
  '';

  firewall-home = firewall;

  # The same check, made to catch a firewall that breaks a promise.
  firewall-mutations = firewall.override { mutations = ./firewall-mutations.json; };

  mistakes =
    pkgs.runCommand "demarc-mistakes"
      {
        nativeBuildInputs = [
          pkgs.nix
          pkgs.python3
        ];
      }
      ''
        export NIX_STATE_DIR=$TMPDIR/state NIX_STORE_DIR=$TMPDIR/store NIX_CONF_DIR=$TMPDIR/etc HOME=$TMPDIR
        nix-store --init
        python3 ${source}/tests/mistakes/run.py --nixpkgs-lib ${
          builtins.path {
            path = pkgs.path + "/lib";
            name = "nixpkgs-lib";
          }
        }
        touch $out
      '';
}
