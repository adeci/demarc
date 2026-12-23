{
  pkgs,
  demarc,
  sites,
}:
let
  inherit (pkgs) lib;

  # The home site with everything a fleet can add beside it; the flat site's switch with only what Terraform needs.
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
        python3 ${./routeros/check.py} --mutations ${rendered "home"}/*.rsc ${rendered "flat"}/*.rsc
        touch $out
      '';

  # What the provider's own schema says of the home site's Terraform JSON, offline.
  routeros-tofu =
    pkgs.runCommand "demarc-routeros-tofu"
      {
        nativeBuildInputs = [ tofu ];
        config = builtins.toJSON (
          routeros.home.terraform
          // {
            terraform.required_providers = {
              routeros.source = "terraform-routeros/routeros";
              random.source = "hashicorp/random";
              external.source = "hashicorp/external";
            };
          }
        );
        passAsFile = [ "config" ];
      }
      ''
        export HOME=$TMPDIR
        cp "$configPath" config.tf.json
        tofu init -backend=false -input=false
        tofu validate
        touch $out
      '';
}
