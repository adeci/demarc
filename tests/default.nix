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
