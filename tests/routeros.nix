{
  pkgs,
  demarc,
  sites,
}:
let
  inherit (pkgs) lib;

  # The home site with everything a fleet can add beside it, the flat site with an account that is not admin, and
  # the tagged site with only what Terraform needs.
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
    flat = {
      admin = {
        user = "alex";
        secret = "routeros-admin";
      };
      fetch = [ "read-secret" ];
    };
    tagged.fetch = [ "read-secret" ];
  };
  routeros = lib.mapAttrs (
    name: settings: demarc.routeros (settings // { site = demarc.evalSite sites.${name}; })
  ) settings;

  # The tagged site with names Terraform takes no part of as they are: an SSID with spaces, whose secret is named
  # after it, a secret in a directory, and an access point whose name starts with a digit.
  awkward = demarc.routeros {
    site = demarc.evalSite (
      sites.tagged
      ++ [
        {
          wifi.home.ssid = lib.mkForce "My Home WiFi";
          appliances."1st-floor" = {
            model = "cAP-ax";
            location = "first floor";
            lan = {
              ip = "10.10.0.2";
              vlan = "home";
            };
            managementPort = "ether1";
            wifi = [ "guest" ];
          };
          appliances.gate.ports.ether2 = {
            trunk = lib.mkForce false;
            tagged = [ "guest" ];
            cable = "1st-floor:ether1";
          };
        }
      ]
    );
    admin = {
      user = "admin";
      secret = "routeros/admin";
    };
    fetch = [ "read-secret" ];
  };

  # The tagged site with two entries of a menu that used to share a key, of which Terraform kept one: a rule to a
  # host called wan beside the rule to the internet, and a name of the site's that a host has in the domain already.
  namesakes = demarc.routeros {
    site = demarc.evalSite (
      sites.tagged
      ++ [
        {
          devices.wan.lan = {
            ip = "10.10.0.30";
            mac = "52:54:00:20:00:03";
            vlan = "home";
          };
          lan.vlans.things.reaches.hosts.wan.tcp = [ 80 ];
          lan.dns.nas = {
            host = "nas.home.arpa";
            lan = "nas";
          };
        }
      ]
    );
    fetch = [ "read-secret" ];
  };

  # The tagged site with two things Terraform would know by one name, each of which must be refused.
  refused =
    lib.mapAttrs
      (
        _: module:
        demarc.routeros {
          site = demarc.evalSite (sites.tagged ++ [ module ]);
          fetch = [ "read-secret" ];
        }
      )
      {
        "two secrets spelled alike" = {
          wifi.home.secret = "wifi/home";
          wifi.guest.secret = "wifi home";
        };
        "two hosts spelled alike" = {
          devices.tv-den.lan = {
            ip = "10.10.0.31";
            mac = "52:54:00:20:00:04";
            vlan = "home";
          };
          devices.tv_den.lan = {
            ip = "10.10.0.32";
            mac = "52:54:00:20:00:05";
            vlan = "home";
          };
        };
      };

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

  # Every static DNS entry and firewall rule the script adds is a resource of its own in the Terraform.
  routeros-namesakes =
    pkgs.runCommand "demarc-routeros-namesakes"
      {
        script = namesakes.scripts.gate;
        resources = builtins.toJSON namesakes.terraform.resource;
        passAsFile = [
          "script"
          "resources"
        ];
        nativeBuildInputs = [ pkgs.jq ];
      }
      ''
        agree() {
          added=$(grep -c "^$1 add " "$scriptPath")
          managed=$(jq ".$2 | length" "$resourcesPath")
          if [ "$added" != "$managed" ]; then
            echo "the script adds $added entries to $1, of which Terraform manages $managed"
            exit 1
          fi
        }
        agree "/ip dns static" routeros_ip_dns_record
        agree "/ip firewall filter" routeros_ip_firewall_filter
        touch $out
      '';

  # A site that would give two things one name in Terraform still has its scripts, and no Terraform with one of the
  # two missing.
  routeros-refused = pkgs.runCommand "demarc-routeros-refused" { } (
    lib.concatStrings (
      lib.mapAttrsToList (
        name: routeros:
        builtins.deepSeq routeros.scripts (
          lib.optionalString (builtins.tryEval (builtins.deepSeq routeros.terraform null)).success ''
            echo "the site with ${name} has Terraform all the same"
            exit 1
          ''
        )
      ) refused
    )
    + "touch $out"
  );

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
          ) (routeros // { inherit awkward namesakes; })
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
