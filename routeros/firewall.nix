# The router's firewall, rule for rule what nixos/router/firewall.nix gives a NixOS router: who reaches the router,
# what passes from each network to the others and the internet, and what the internet is forwarded.
{ lib, site }:
let
  inherit (import ./entry.nix) addEntry referenceTo keyPart;
  inherit (import ./interfaces.nix { inherit site; }) gatewayInterface;
  inherit (site.lan) vlans hosts;
in
name:
let
  vlanNames = lib.attrNames vlans;
  gatewaysOf =
    picked:
    lib.mapAttrs (vlan: _: referenceTo (gatewayInterface name vlan)) (
      lib.filterAttrs (_: picked) vlans
    );
  # The interface lists the rules match on: each list's interfaces, by the uplink or network each is of.
  interfaceListMembers = {
    wan = lib.mapAttrs (_: uplink: uplink.port) site.router.uplinks;
    lan = gatewaysOf (_: true);
    admin = gatewaysOf (vlan: vlan.admin);
    time = gatewaysOf (vlan: vlan.ntp);
  };
  interfaceList = lib.mapAttrs (
    list: _: addEntry "/interface list" "${name}_${list}" { name = list; }
  ) interfaceListMembers;

  # A rule's comment is the name nixos/router gives the rule's counter.
  filterRule =
    chain: counter: action: values:
    addEntry "/ip firewall filter" "${name}_${counter}" (
      {
        inherit chain action;
        comment = counter;
      }
      // values
    );
  # The rule that lets a list's interfaces reach a service of the router; none for a list without interfaces.
  inputAcceptFromList =
    what: list: protocol: ports:
    lib.optional (interfaceListMembers.${list} != { }) (
      filterRule "input" "input_accept_${what}" "accept" {
        in_interface_list = referenceTo interfaceList.${list};
        inherit protocol;
        dst_port = ports;
      }
    );
  # One { protocol, dst_port } for each protocol the set names ports of.
  portsOf =
    allowed:
    lib.concatMap
      (
        protocol:
        lib.optional (allowed.${protocol} != [ ]) {
          inherit protocol;
          dst_port = lib.concatMapStringsSep "," toString allowed.${protocol};
        }
      )
      [
        "tcp"
        "udp"
      ];
  # An accept rule for each protocol the set names ports of.
  acceptPorts =
    chain: counter: allowed: values:
    map (ports: filterRule chain "${counter}_${ports.protocol}" "accept" (values // ports)) (
      portsOf allowed
    );
  toHost = host: {
    out_interface = referenceTo (gatewayInterface name hosts.${host}.vlan);
    dst_address = hosts.${host}.ip;
  };
  statefulRules = chain: [
    (filterRule chain "${chain}_accept_established_related" "accept" {
      connection_state = "established,related";
    })
    (filterRule chain "${chain}_drop_invalid" "drop" { connection_state = "invalid"; })
  ];
  # Dropped without a log line: SSDP, NAT-PMP/PCP, MikroTik MNDP and IP Cloud, Syncthing, Steam.
  dropRest = chain: [
    (filterRule chain "${chain}_drop_broadcast" "drop" { dst_address_type = "broadcast,multicast"; })
    (filterRule chain "${chain}_drop_chatter" "drop" {
      protocol = "udp";
      dst_port = "1900,5351,5678,15252,21027,27036";
    })
    (filterRule chain "${chain}_log" "log" {
      log_prefix = "${name}-fw ${chain}-drop";
      limit = "6/1m,12:packet";
    })
    (filterRule chain "${chain}_drop_default" "drop" { })
  ];
  # The chain from-<vlan>: what a network reaches.
  chainFrom =
    vlan:
    let
      inherit (vlans.${vlan}) reaches;
      chain = "from-${vlan}";
    in
    lib.concatLists (
      lib.mapAttrsToList (
        host: allowed: acceptPorts chain "forward_accept_${vlan}_to_${host}" allowed (toHost host)
      ) reaches.hosts
    )
    ++ lib.optional reaches.wan (
      filterRule chain "forward_accept_${vlan}_to_wan" "accept" {
        out_interface_list = referenceTo interfaceList.wan;
      }
    )
    ++ lib.optionals (reaches.everythingBut != null) (
      map (
        other:
        filterRule chain "forward_return_${vlan}_to_${other}" "return" {
          out_interface = referenceTo (gatewayInterface name other);
        }
      ) reaches.everythingBut
      ++ [ (filterRule chain "forward_accept_${vlan}" "accept" { }) ]
    );

  interfaceLists = lib.concatLists (
    lib.mapAttrsToList (
      list: interfaces:
      lib.optional (interfaces != { }) interfaceList.${list}
      ++ lib.mapAttrsToList (
        member: interface:
        addEntry "/interface list member" "${name}_${list}_${keyPart member}" {
          list = referenceTo interfaceList.${list};
          inherit interface;
        }
      ) interfaces
    ) interfaceListMembers
  );

  inputChain =
    statefulRules "input"
    ++ [
      (filterRule "input" "input_accept_loopback" "accept" { in_interface = "lo"; })
      (filterRule "input" "input_accept_icmp" "accept" { protocol = "icmp"; })
    ]
    ++ inputAcceptFromList "dhcp_dns" "lan" "udp" "53,67"
    ++ inputAcceptFromList "dns_tcp" "lan" "tcp" "53"
    ++ inputAcceptFromList "ntp" "time" "udp" "123"
    ++ inputAcceptFromList "admin" "admin" "tcp" "22,8728"
    ++ lib.concatMap (
      vlan:
      acceptPorts "input" "input_accept_${vlan}_to_router" vlans.${vlan}.reaches.router {
        in_interface = referenceTo (gatewayInterface name vlan);
      }
    ) vlanNames
    ++ acceptPorts "input" "input_accept_open" site.router.open {
      in_interface_list = referenceTo interfaceList.wan;
    }
    ++ dropRest "input";

  forwardChain =
    statefulRules "forward"
    ++ lib.concatLists (
      lib.mapAttrsToList (
        forward: passed:
        acceptPorts "forward" "forward_accept_forwarded_${forward}" passed (
          toHost passed.host
          // {
            in_interface_list = referenceTo interfaceList.wan;
            connection_nat_state = "dstnat";
          }
        )
      ) site.router.forwards
    )
    ++ map (
      vlan:
      filterRule "forward" "forward_jump_${vlan}" "jump" {
        in_interface = referenceTo (gatewayInterface name vlan);
        jump_target = "from-${vlan}";
      }
    ) (lib.filter (vlan: chainFrom vlan != [ ]) vlanNames)
    ++ dropRest "forward";

  addressTranslation = [
    (addEntry "/ip firewall nat" "${name}_masquerade" {
      chain = "srcnat";
      action = "masquerade";
      out_interface_list = referenceTo interfaceList.wan;
      comment = "postrouting_masquerade";
    })
  ]
  ++ lib.concatLists (
    lib.mapAttrsToList (
      forward: passed:
      map (
        ports:
        addEntry "/ip firewall nat" "${name}_forward_${forward}_${ports.protocol}" (
          {
            chain = "dstnat";
            action = "dst-nat";
            in_interface_list = referenceTo interfaceList.wan;
            dst_address_type = "local";
            to_addresses = hosts.${passed.host}.ip;
            comment = "prerouting_forward_${forward}_${ports.protocol}";
          }
          // ports
        )
      ) (portsOf passed)
    ) site.router.forwards
  );
in
interfaceLists
++ inputChain
++ forwardChain
++ lib.concatMap chainFrom vlanNames
++ addressTranslation
