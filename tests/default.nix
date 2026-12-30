{
  pkgs,
  demarc,
  example,
}:
let
  inherit (pkgs) lib;

  sites = {
    home = [
      ./sites/home/lan.nix
      ./sites/home/machines.nix
      ./sites/home/fleet.nix
    ];
    flat = [ ./sites/flat/site.nix ];
    small = [ ./sites/small/site.nix ];
    tagged = [ ./sites/tagged/site.nix ];
  };
  home = demarc.evalSite sites.home;

  # What the home site's machine runs beside the router, which the firewall depends on.
  services = {
    services.tailscale.enable = true;
    services.openssh.enable = true;
  };

  simulate =
    arguments:
    demarc.simulate (
      {
        inherit pkgs;
        site = home;
        modules = [ services ];
      }
      // arguments
    );

  # A router given something other than the site.
  given = change: { demarc.site = lib.mkForce (lib.recursiveUpdate home change); };

  # Ways a router can fail the home site, each of which its simulation must notice.
  failures = {
    forwards-nothing.boot.kernel.sysctl."net.ipv4.ip_forward" = lib.mkForce 0;
    hands-out-no-addresses.services.kea.dhcp4.settings.subnet4 = lib.mkForce [ ];
    answers-only-itself.services.unbound.settings.server.interface = lib.mkForce [ "127.0.0.1" ];
    moves-a-reservation = given { lan.hosts.sequoia.ip = "10.10.0.11"; };
    forgets-a-reservation = given { lan.hosts.aero.mac = null; };
    publishes-a-hidden-host = given { lan.hosts.printer.publishDns = true; };
    points-a-name-elsewhere = given { lan.dns.paperless.lan = "leviathan"; };
    answers-the-tailnet-as-the-lan = given { lan.dns.raidho.tailnet = null; };
    gives-guests-the-time = given { lan.vlans.guest.ntp = true; };
    gives-appliances-no-time = given { lan.vlans.mgmt.ntp = false; };
    leaves-a-vlan-off-the-trunk = given {
      router.ports.sfpPlus2.carries.tagged = lib.remove "guest" home.router.ports.sfpPlus2.carries.tagged;
    };
    widens-a-pinhole = given {
      lan.vlans.guest.reaches.hosts.printer.tcp = [
        22
        515
        631
        9100
      ];
    };
    routes-the-tailnet-to-the-vault = given { lan.vlans.vault.tailnet = true; };
    lets-guests-ssh-in = given { lan.vlans.guest.admin = true; };
    keeps-iot-offline = given { lan.vlans.iot.reaches.wan = false; };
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
  routerWith =
    module:
    (pkgs.nixos [
      ../nixos
      {
        demarc.site = home;
        networking.hostName = "janus";
        system.stateVersion = lib.trivial.release;
      }
      services
      module
    ]).config;
  router = routerWith { };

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

  firewallOf =
    router:
    lib.findSingle (check: check.name == "demarc-firewall-janus") null null router.system.checks;
  firewall = firewallOf router;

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
import ./routeros.nix { inherit pkgs demarc sites; }
// import ./diagram.nix { inherit pkgs demarc sites; }
# The template names the one system its check is for.
// lib.optionalAttrs (pkgs.stdenv.hostPlatform.system == "x86_64-linux") {
  simulation-example = example.checks.x86_64-linux.network;
}
// lib.mapAttrs' (name: modules: lib.nameValuePair "site-${name}" (site name modules)) sites
// lib.mapAttrs' (
  name: failure:
  lib.nameValuePair "simulation-notices-a-router-that-${name}" (simulate {
    name = "demarc-simulation-of-a-router-that-${name}";
    modules = [
      services
      failure
    ];
    broken = true;
  })
) failures
// {
  # The template's machine, on the platform its hardware configuration would name.
  example =
    pkgs.writeText "demarc-example-firewall"
      (example.nixosConfigurations.gate.extendModules {
        modules = [ { nixpkgs.hostPlatform = pkgs.stdenv.hostPlatform.system; } ];
      }).config.networking.nftables.tables.demarc.content;

  simulation-home = simulate { };
  simulation-small = simulate {
    site = demarc.evalSite sites.small;
    modules = [ ];
  };
  router-home = pkgs.runCommand "demarc-router-home-check" { passthru = { inherit rendered; }; } ''
    diff -r ${./sites/home/router} ${rendered}
    touch $out
  '';

  reference =
    pkgs.runCommand "demarc-reference"
      {
        inherit (demarc) reference;
        passAsFile = [ "reference" ];
      }
      ''
        diff ${../docs/site.md} "$referencePath"
        touch $out
      '';

  firewall-home = firewall;

  # Rules of the machine's own load beside the site's, and the site's promises still hold.
  firewall-extra-rules = firewallOf (routerWith {
    demarc.router.extraInputRules = ''iifname "wg0" udp dport 53 accept'';
    demarc.router.extraForwardRules = ''
      iifname "wg0" oifname "vlan10" accept
      iifname "vlan10" oifname "wg0" accept
    '';
  });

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
