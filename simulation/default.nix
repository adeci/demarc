{
  pkgs,
  site,
  modules ? [ ],
  # Whether the router is expected to break what the site says: the test then passes only by noticing.
  broken ? false,
  name ? "demarc-simulation-${site.router.machine}",
}:
let
  inherit (pkgs) lib;
  uplink = lib.head (lib.attrValues site.router.uplinks);
  lanPorts = lib.filter (port: port.carries.untagged != null || port.carries.tagged != [ ]) (
    lib.attrValues site.router.ports
  );

  # A wire for the uplink, one for each LAN port, and one standing in for the tailnet.
  wires =
    lib.listToAttrs (lib.imap1 (number: port: lib.nameValuePair port.interface (number + 1)) lanPorts)
    // {
      ${uplink.interface} = 1;
    };
  tailnetWire = lib.length lanPorts + 2;
  nic = port: "port${toString wires.${port.interface}}";

  # Where each VLAN can be plugged into, as links on the machine playing every client.
  links = lib.mapAttrs (
    name: vlan:
    lib.concatMap (
      port:
      lib.optional (port.carries.untagged == name) (nic port)
      ++ lib.optional (lib.elem name port.carries.tagged) "${nic port}.${toString vlan.id}"
    ) lanPorts
  ) site.lan.vlans;

  provider = "198.51.100.1";
  internet = "203.0.113.1";

  # A signed root zone in which every name is the internet's one host.
  root = pkgs.runCommand "demarc-simulation-root" { nativeBuildInputs = [ pkgs.ldns.examples ]; } ''
    cat > zone <<EOF
    . 3600 IN SOA a.root-servers.net. nobody.invalid. 1 1800 900 604800 86400
    . 3600 IN NS a.root-servers.net.
    * 3600 IN A ${internet}
    EOF
    key=$(ldns-keygen -a ECDSAP256SHA256 -k .)
    mkdir $out
    ldns-signzone -i 20200101 -e 20800101 -f $out/zone zone $key
    cp $key.ds $out/trust-anchor
  '';

  lease = pkgs.writeShellScript "demarc-simulation-lease" ''
    [ "$1" = bound ] || exit 0
    ip address add "$ip/$mask" dev "$interface"
    ip route add default via "$router"
    echo "$ip $router $dns $domain"
  '';
in
assert lib.assertMsg (
  site.router.machine != null
) "demarc: only a site whose router is a NixOS machine can be simulated yet";
pkgs.testers.runNixOSTest {
  inherit name;

  nodes.router =
    { config, ... }:
    let
      inherit (config.services) tailscale;
    in
    {
      imports = [ ../nixos ] ++ modules;
      demarc.site = site;
      networking.hostName = site.router.machine;

      virtualisation.interfaces =
        lib.mapAttrs (_: number: { vlan = number; }) wires
        // lib.optionalAttrs tailscale.enable { ${tailscale.interfaceName}.vlan = tailnetWire; };

      # The tailnet is a wire with Tailscale's interface name on it, not Tailscale.
      systemd.services = lib.mkIf tailscale.enable (
        lib.genAttrs [ "tailscaled" "tailscaled-set" "tailscaled-autoconnect" ] (_: {
          enable = false;
        })
      );

      # The simulated internet has a root of its own.
      services.unbound.enableRootTrustAnchor = false;
      services.unbound.settings.server.trust-anchor-file = "${root}/trust-anchor";
    };

  nodes.internet = {
    virtualisation.interfaces.wan.vlan = wires.${uplink.interface};
    networking = {
      useNetworkd = true;
      useDHCP = false;
      firewall.enable = false;
      # Every root server is this machine.
      nftables.enable = true;
      nftables.tables.roots = {
        family = "ip";
        content = ''
          chain prerouting {
            type nat hook prerouting priority dstnat;
            meta l4proto { tcp, udp } th dport 53 redirect
          }
        '';
      };
    };
    systemd.network.networks."10-wan" = {
      matchConfig.Name = "wan";
      address = [
        "${provider}/24"
        "${internet}/32"
      ];
      networkConfig.DHCPServer = true;
    };
    services.bind = {
      enable = true;
      zones.".".master = true;
      zones.".".file = "${root}/zone";
    };
    services.chrony = {
      enable = true;
      servers = [ ];
      extraConfig = ''
        local stratum 1
        allow
      '';
    };
    # Tells whoever connects the address it came from, which shows what the router's NAT did.
    systemd.services.whoami = {
      wantedBy = [ "multi-user.target" ];
      serviceConfig.ExecStart = "${lib.getExe pkgs.socat} TCP-LISTEN:7,fork,reuseaddr SYSTEM:'echo $$SOCAT_PEERADDR'";
    };
    environment.systemPackages = [
      pkgs.dnsutils
      pkgs.socat
    ];
  };

  # Every host on the LAN and the tailnet, a network namespace each.
  nodes.clients = {
    virtualisation.interfaces =
      lib.listToAttrs (
        map (port: lib.nameValuePair (nic port) { vlan = wires.${port.interface}; }) lanPorts
      )
      // {
        tailnet.vlan = tailnetWire;
      };
    networking.useDHCP = false;
    environment.systemPackages = [
      pkgs.dnsutils
      pkgs.socat
    ];
  };

  testScript =
    { nodes, ... }:
    let
      inherit (nodes.router.services) tailscale openssh;
    in
    ''
      import json

      facts = json.loads(${
        builtins.toJSON (
          builtins.toJSON {
            inherit
              links
              provider
              internet
              broken
              ;
            # Only what the driver reads: a site may hold fields of its own that are not data.
            site = {
              inherit (site) lan machines tailnet;
              router = { inherit (site.router) machine; };
            };
            uplink = uplink.interface;
            ssh = lib.optionals openssh.enable openssh.ports;
            tailscale = if tailscale.enable then tailscale.interfaceName else null;
            udhcpc = "${lib.getExe' pkgs.busybox "udhcpc"} -i eth0 -n -q -t 5 -T 1 -s ${lease}";
          }
        )
      })
    ''
    + builtins.readFile ./driver.py;
}
