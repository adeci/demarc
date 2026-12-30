{
  pkgs,
  site,
  modules ? [ ],
  # For a router made to break what the site says: the problem the test must report, which it then passes only by
  # reporting.
  broken ? null,
  # A disk image of RouterOS CHR, which plays a router that is an appliance. MikroTik's licence allows no
  # redistribution, so the caller fetches it.
  chr ? null,
  # The script such a router runs, where it should differ from the one demarc renders.
  script ? null,
  name ? "demarc-simulation-${site.router.name}",
}:
let
  inherit (pkgs) lib;
  appliance =
    if site.router.appliance == null then null else site.appliances.${site.router.appliance};
  uplinks = lib.sortOn (uplink: uplink.priority) (lib.attrValues site.router.uplinks);
  # A NIC of CHR's stands in for the radios on each Wi-Fi network the router broadcasts.
  radios = map (network: {
    interface = "wlan-${network}";
    carries = {
      untagged = site.wifi.${network}.vlan;
      tagged = [ ];
    };
  }) (if appliance == null || appliance.wifi == null then [ ] else appliance.wifi);
  lanPorts =
    lib.filter (port: port.carries.untagged != null || port.carries.tagged != [ ]) (
      if appliance == null then
        lib.attrValues site.router.ports
      else
        lib.mapAttrsToList (interface: port: {
          inherit interface;
          inherit (port) carries;
        }) appliance.ports
    )
    ++ radios;

  # A wire for each uplink, preferred first, one for each LAN port, and one standing in for the tailnet.
  wires = lib.listToAttrs (
    lib.imap1 (number: port: lib.nameValuePair port.interface number) (uplinks ++ lanPorts)
  );
  tailnetWire = lib.length uplinks + lib.length lanPorts + 1;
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

  # Each uplink's provider, the internet's NIC towards it, and the address it leases a router that is an appliance.
  provider = number: "198.51.${toString (99 + number)}.1";
  wan = number: "wan${lib.optionalString (number > 1) (toString number)}";
  leased = number: "198.51.${toString (99 + number)}.2";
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

  standIn = import ./chr.nix { inherit pkgs; };
  # CHR's NICs, one for each of the model's ports and radios' stand-ins, on the wire of the port.
  hex = number: lib.fixedWidthString 2 "0" (lib.toLower (lib.toHexString number));
  nics = lib.imap1 (number: port: {
    name = port;
    mac = "02:00:00:00:00:${hex number}";
    wire = wires.${port} or null;
  }) (site.models.${appliance.model}.ports ++ map (radio: radio.interface) radios);
  mac = port: (lib.findFirst (nic: nic.name == port) null nics).mac;
  routeros = import ../routeros { inherit lib; } { site = standIn.site site; };

  # What the internet and the clients probe with.
  probing = [
    pkgs.dnsutils
    pkgs.socat
    (pkgs.writers.writePython3Bin "arrives" { flakeIgnore = [ "E501" ]; } (
      builtins.readFile ./arrives.py
    ))
  ];
in
assert lib.assertMsg (
  appliance == null || chr != null
) "demarc: simulating a router that is an appliance takes chr, a RouterOS CHR disk image";
pkgs.testers.runNixOSTest {
  inherit name;

  nodes = {
    internet = {
      virtualisation.interfaces = lib.listToAttrs (
        lib.imap1 (number: _: lib.nameValuePair (wan number) { vlan = number; }) uplinks
      );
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
      systemd.network.networks = lib.listToAttrs (
        lib.imap1 (
          number: uplink:
          lib.nameValuePair "10-${wan number}" {
            matchConfig.Name = wan number;
            address = [ "${provider number}/24" ] ++ lib.optional (number == 1) "${internet}/32";
            networkConfig.DHCPServer = true;
            # RouterOS forwards what it cannot answer to the name server its uplink is given.
            dhcpServerConfig.DNS = [ (provider number) ];
            dhcpServerStaticLeases = lib.optional (appliance != null) {
              MACAddress = mac uplink.interface;
              Address = leased number;
            };
          }
        ) uplinks
      );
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
      environment.systemPackages = probing;
    };

    # Every host on the LAN and the tailnet, a network namespace each.
    clients = {
      virtualisation.interfaces =
        lib.listToAttrs (
          map (port: lib.nameValuePair (nic port) { vlan = wires.${port.interface}; }) lanPorts
        )
        // {
          tailnet.vlan = tailnetWire;
        };
      networking.useDHCP = false;
      environment.systemPackages = probing;
    };
  }
  // lib.optionalAttrs (appliance == null) {
    router =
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
  };

  testScript =
    { nodes, ... }:
    let
      router =
        if appliance == null then
          let
            inherit (nodes.router.services) tailscale openssh;
          in
          {
            uplink = (lib.head uplinks).interface;
            admin = lib.optionals openssh.enable openssh.ports;
            tailscale = if tailscale.enable then tailscale.interfaceName else null;
            validates = true;
          }
        else
          {
            uplinks = lib.imap1 (number: _: leased number) uplinks;
            admin = [
              22
              8728
            ];
            tailscale = null;
            # RouterOS hands on answers without validating them, so it vouches for no signed name.
            validates = false;
            chr = standIn.tools chr // {
              script = standIn.script {
                secrets = routeros.secrets.${site.router.appliance};
                inherit nics;
                script = if script == null then routeros.scripts.${site.router.appliance} else script;
                # The stand-ins join the bridge as the radios would.
                after = map (
                  radio:
                  let
                    vlan = site.lan.vlans.${radio.carries.untagged};
                  in
                  if vlan.id == null then
                    ''/interface bridge port add bridge="${vlan.interface}" interface="${radio.interface}"''
                  else
                    ''/interface bridge port add bridge="bridge" interface="${radio.interface}" pvid=${toString vlan.id}''
                ) radios;
              };
              nics = map (nic: { inherit (nic) mac wire; }) nics;
            };
          };
    in
    ''
      import json

      facts = json.loads(${
        builtins.toJSON (
          builtins.toJSON (
            {
              inherit
                links
                internet
                broken
                ;
              provider = provider 1;
              # Only what the driver reads: a site may hold fields of its own that are not data.
              site = {
                inherit (site) lan machines tailnet;
                router = {
                  inherit (site.router)
                    machine
                    name
                    open
                    forwards
                    ;
                };
              };
              udhcpc = "${lib.getExe' pkgs.busybox "udhcpc"} -i eth0 -n -q -t 5 -T 1 -s ${lease}";
            }
            // router
          )
        )
      })
    ''
    + (
      if appliance == null then
        builtins.readFile ./nixos.py
      else
        builtins.readFile ./chr.py + builtins.readFile ./routeros.py
    )
    + builtins.readFile ./driver.py;
}
