{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.demarc) site;
  inherit (site.lan) vlans hosts;
  inherit (site.router) open forwards;
  cfg = config.demarc.router;
  inherit (config.services) tailscale openssh;
  wan = (lib.head (lib.attrValues site.router.uplinks)).interface;

  oneOf =
    items: if lib.length items == 1 then lib.head items else "{ ${lib.concatStringsSep ", " items} }";
  interfaces = names: oneOf (map (name: ''"${name}"'') names);
  gatewaysOf = picked: map (vlan: vlan.interface) (lib.filter picked (lib.attrValues vlans));
  gateways = gatewaysOf (_: true);
  timed = gatewaysOf (vlan: vlan.ntp);
  admin = gatewaysOf (vlan: vlan.admin);
  routed = gatewaysOf (vlan: vlan.tailnet);

  # One match for each protocol the set names ports of.
  portsOf =
    allowed:
    lib.optional (allowed.tcp != [ ]) "tcp dport ${oneOf (map toString allowed.tcp)}"
    ++ lib.optional (allowed.udp != [ ]) "udp dport ${oneOf (map toString allowed.udp)}";
  toHost = name: ''oifname "${vlans.${hosts.${name}.vlan}.interface}" ip daddr ${hosts.${name}.ip}'';
  lines = text: lib.filter (line: line != "") (lib.splitString "\n" text);

  # Dropped without a log line: SSDP, NAT-PMP/PCP, MikroTik MNDP and IP Cloud, Syncthing, Steam.
  chatter = "{ 1900, 5351, 5678, 15252, 21027, 27036 }";

  rule = chain: verdict: what: match: {
    inherit chain verdict match;
    counter = "${chain}_${verdict}_${lib.replaceStrings [ "-" ] [ "_" ] what}";
  };
  input = rule "input";
  forward = rule "forward";

  dropRest = chain: [
    (rule chain "drop" "default" "fib daddr type { broadcast, multicast }")
    (rule chain "drop" "default" "udp dport ${chatter}")
    ''limit rate 6/minute burst 12 packets log prefix "${config.networking.hostName}-fw ${chain}-drop " level info''
    (rule chain "drop" "default" "")
  ];

  zone =
    name: vlan:
    let
      inherit (vlan.reaches) everythingBut;
    in
    lib.optional (everythingBut != null) (
      forward "accept" name (
        lib.optionalString (everythingBut != [ ])
          "oifname != ${interfaces (map (other: vlans.${other}.interface) everythingBut)}"
      )
    )
    ++ lib.optional vlan.reaches.wan (forward "accept" "${name}_to_wan" ''oifname "${wan}"'')
    ++ lib.concatLists (
      lib.mapAttrsToList (
        host: allowed:
        map (ports: forward "accept" "${name}_to_${host}" "${toHost host} ${ports}") (portsOf allowed)
      ) vlan.reaches.hosts
    );

  chains = {
    input = [
      "type filter hook input priority filter; policy drop;"
      (input "accept" "established_related" "ct state established,related")
      (input "drop" "invalid" "ct state invalid")
      (input "accept" "loopback" "iif lo")
      (input "accept" "icmp" "ip protocol icmp")
      (input "accept" "dhcp_dns" "iifname ${interfaces gateways} udp dport { 53, 67 }")
      (input "accept" "dhcp_dns" "iifname ${interfaces gateways} tcp dport 53")
    ]
    ++ lib.optional (timed != [ ]) (input "accept" "ntp" "iifname ${interfaces timed} udp dport 123")
    ++ lib.optionals tailscale.enable [
      (input "accept" "tailscale_direct_udp" ''iifname "${wan}" udp dport ${toString tailscale.port}'')
      (input "accept" "tailnet_admin" ''iifname "${tailscale.interfaceName}"'')
    ]
    ++ lib.optional (openssh.enable && admin != [ ]) (
      input "accept" "ssh_admin"
        "iifname ${interfaces admin} tcp dport ${oneOf (map toString openssh.ports)}"
    )
    ++ lib.concatLists (
      lib.mapAttrsToList (
        name: vlan:
        map (ports: input "accept" "${name}_to_router" ''iifname "${vlan.interface}" ${ports}'') (
          portsOf vlan.reaches.router
        )
      ) vlans
    )
    ++ map (ports: input "accept" "open" ''iifname "${wan}" ${ports}'') (portsOf open)
    ++ lines cfg.extraInputRules
    ++ dropRest "input";

    forward = [
      "type filter hook forward priority filter; policy drop;"
      (forward "accept" "established_related" "ct state established,related")
      (forward "drop" "invalid" "ct state invalid")
    ]
    ++ lib.optional (tailscale.enable && routed != [ ]) (
      forward "accept" "tailscale_to_local"
        ''iifname "${tailscale.interfaceName}" oifname ${interfaces routed}''
    )
    ++ lib.concatLists (
      lib.mapAttrsToList (
        name: passed:
        map (
          ports:
          forward "accept" "forwarded_${name}"
            ''iifname "${wan}" ct status dnat ${toHost passed.host} ${ports}''
        ) (portsOf passed)
      ) forwards
    )
    ++ lib.mapAttrsToList (name: vlan: ''iifname "${vlan.interface}" jump from-${name}'') vlans
    ++ lines cfg.extraForwardRules
    ++ dropRest "forward";

    postrouting = [
      "type nat hook postrouting priority srcnat;"
      ''oifname "${wan}" masquerade''
    ];
  }
  // lib.optionalAttrs (forwards != { }) {
    prerouting = [
      "type nat hook prerouting priority dstnat;"
    ]
    ++ lib.concatLists (
      lib.mapAttrsToList (
        _: passed:
        map (
          ports: ''iifname "${wan}" fib daddr type local ${ports} dnat ip to ${hosts.${passed.host}.ip}''
        ) (portsOf passed)
      ) forwards
    );
  }
  // lib.mapAttrs' (name: vlan: lib.nameValuePair "from-${name}" (zone name vlan)) vlans;

  text =
    entry:
    if lib.isString entry then
      entry
    else
      lib.concatStringsSep " " (
        lib.optional (entry.match != "") entry.match ++ [ "counter name ${entry.counter} ${entry.verdict}" ]
      );

  counters = lib.unique (
    lib.concatLists (
      lib.mapAttrsToList (
        chain: entries:
        map (entry: {
          family = "inet";
          table = "demarc";
          name = entry.counter;
          inherit chain;
          action = entry.verdict;
        }) (lib.filter lib.isAttrs entries)
      ) chains
    )
  );
in
{
  options.demarc.router.counters = lib.mkOption {
    type = lib.types.raw;
    readOnly = true;
    default = counters;
    defaultText = lib.literalMD "one for each kind of packet the firewall accepts or drops";
    description = "The named counters the router's firewall keeps, each as `{ family, table, name, chain, action }`, for an exporter to read.";
  };

  options.demarc.router.extraInputRules = lib.mkOption {
    type = lib.types.lines;
    default = "";
    example = ''iifname "wg0" udp dport 53 accept'';
    description = "nftables rules for traffic to the router itself, tried after the site's rules and before what is left is dropped. The site knows nothing of them, so the firewall check and the simulation still hold the router to what the site says.";
  };

  options.demarc.router.extraForwardRules = lib.mkOption {
    type = lib.types.lines;
    default = "";
    example = ''iifname "wg0" oifname "vlan10" accept'';
    description = "nftables rules for traffic through the router, tried after the site's rules and before what is left is dropped. The site knows nothing of them, so the firewall check and the simulation still hold the router to what the site says.";
  };

  options.demarc.router.checkFirewall = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Whether building the system sends packets through the firewall in network namespaces and fails unless each fares as the site says. Takes a builder that lets a build create user namespaces; no KVM.";
  };

  config = lib.mkIf config.demarc.router.enable {
    networking.firewall.enable = false;
    networking.nftables.enable = true;
    # One table of its own, never `ruleset`: that flushes every table on each load, Tailscale's included.
    networking.nftables.tables.demarc = {
      family = "inet";
      content =
        lib.concatMapStrings (counter: "counter ${counter.name} {\n  packets 0 bytes 0\n}\n") counters
        + lib.concatStrings (
          lib.mapAttrsToList (
            name: entries: "chain ${name} {\n${lib.concatMapStrings (entry: "  ${text entry}\n") entries}}\n"
          ) chains
        );
    };

    system.checks = lib.optional config.demarc.router.checkFirewall (
      pkgs.buildPackages.callPackage ./firewall-check.nix {
        # Only what the check reads: a site may hold fields of its own that are not data.
        site = {
          lan = { inherit (site.lan) vlans hosts; };
          router = { inherit (site.router) uplinks open forwards; };
          tailnet = { inherit (site.tailnet) cidr; };
        };
        inherit (config.networking) hostName;
        table = config.networking.nftables.tables.demarc.content;
        ssh = lib.optionals openssh.enable openssh.ports;
        tailscale =
          if tailscale.enable then
            {
              inherit (tailscale) port;
              interface = tailscale.interfaceName;
            }
          else
            null;
      }
    );
  };
}
