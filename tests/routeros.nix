{
  pkgs,
  demarc,
  sites,
}:
let
  inherit (pkgs) lib;

  # The home site with everything a fleet can add beside it; the others with only what Terraform needs.
  settings = {
    home = {
      exporter = {
        user = "prometheus";
        secret = "routeros-exporter";
        store = "pass insert --multiline --force routeros/exporter";
      };
      country = "United States";
      fetch = [ "read-secret" ];
    };
    flat.fetch = [ "read-secret" ];
    tagged.fetch = [ "read-secret" ];
  };
  routeros = lib.mapAttrs (
    name: settings: demarc.routeros (settings // { site = demarc.evalSite sites.${name}; })
  ) settings;

  # A file each: the scripts, the Terraform JSON and the secrets each script expects. regenerate.sh rewrites
  # sites/<name>/routeros from them.
  rendered =
    name:
    pkgs.runCommand "demarc-routeros-${name}"
      {
        routeros = builtins.toJSON routeros.${name};
        passAsFile = [ "routeros" ];
        nativeBuildInputs = [ pkgs.jq ];
      }
      ''
        mkdir $out
        jq -S .terraform "$routerosPath" > $out/terraform.json
        jq -S .secrets "$routerosPath" > $out/secrets.json
        for appliance in $(jq -r '.scripts | keys[]' "$routerosPath"); do
          jq -j --arg appliance "$appliance" '.scripts[$appliance]' "$routerosPath" > $out/$appliance.rsc
        done
      '';

  tofu = pkgs.opentofu.withPlugins (providers: [
    providers.terraform-routeros_routeros
    providers.hashicorp_random
    providers.hashicorp_external
  ]);
in
lib.mapAttrs' (
  name: _:
  lib.nameValuePair "routeros-${name}" (
    pkgs.runCommand "demarc-routeros-${name}-check" { passthru.rendered = rendered name; } ''
      diff -r ${./sites + "/${name}/routeros"} ${rendered name}
      touch $out
    ''
  )
) settings
// {
  # The scripts keep the rules a blank device needs, and breaking one of them in any way the check knows is caught.
  routeros-scripts =
    pkgs.runCommand "demarc-routeros-scripts" { nativeBuildInputs = [ pkgs.python3 ]; }
      ''
        python3 ${./routeros/check.py} --mutations ${
          lib.concatMapStringsSep " " (name: "${rendered name}/*.rsc") (lib.attrNames settings)
        }
        touch $out
      '';

  # What the provider's own schema says of each site's Terraform JSON, offline.
  routeros-tofu =
    pkgs.runCommand "demarc-routeros-tofu"
      {
        nativeBuildInputs = [
          tofu
          pkgs.jq
        ];
        config = builtins.toJSON (
          lib.mapAttrs (
            _: routeros:
            routeros.terraform
            // {
              terraform.required_providers = {
                routeros.source = "terraform-routeros/routeros";
                random.source = "hashicorp/random";
                external.source = "hashicorp/external";
              };
            }
          ) routeros
        );
        passAsFile = [ "config" ];
      }
      ''
        export HOME=$TMPDIR
        for site in $(jq -r 'keys[]' "$configPath"); do
          mkdir $site
          jq ".$site" "$configPath" > $site/config.tf.json
          tofu -chdir=$site init -backend=false -input=false
          tofu -chdir=$site validate
        done
        touch $out
      '';
}
