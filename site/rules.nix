# What must hold across the site that no single field's type can say.
# Each rule is { at, ok, message }: the paths it is about, whether it holds, and what to say when it does not.
{ lib, config, ... }:
let
  net = import ../lib/net.nix { inherit lib; };
  inherit (config.lan) cables hosts vlans;
  inherit (config) appliances models router;

  rule = at: ok: message: {
    inherit ok message;
    at = lib.toList at;
  };

  # A value and the path that holds it; usedOnce gives a rule for each value, broken when two paths hold it.
  use = path: value: { inherit path value; };
  usedOnce =
    what: uses:
    lib.mapAttrsToList (
      value: same:
      rule (map (use: use.path) same) (lib.length same == 1) "${what} ${value} is used more than once"
    ) (lib.groupBy (use: toString use.value) uses);

  pairs =
    list: lib.concatLists (lib.imap0 (i: a: map (b: { inherit a b; }) (lib.drop (i + 1) list)) list);

  describe =
    carried:
    if carried.untagged == null && carried.tagged == [ ] then
      "nothing"
    else
      lib.concatStringsSep " and " (
        lib.optional (carried.untagged != null) "${carried.untagged} untagged"
        ++ lib.optional (carried.tagged != [ ]) "${lib.concatStringsSep "+" carried.tagged} tagged"
      );

  # Where each LAN host's reservation is written.
  reservedAt =
    lib.mapAttrs (name: _: "devices.${name}.lan") config.devices
    // lib.mapAttrs (name: _: "vms.${name}.lan") config.vms
    // lib.mapAttrs (name: _: "appliances.${name}.lan") appliances
    // lib.concatMapAttrs (
      name: machine:
      lib.optionalAttrs (machine.lan != null) (
        {
          ${name} = "machines.${name}.lan";
        }
        // lib.mapAttrs' (
          label: _: lib.nameValuePair "${name}-${label}" "machines.${name}.lan.extra.${label}"
        ) machine.lan.extra
      )
    ) config.machines;

  everyHost = check: lib.mapAttrsToList (name: check reservedAt.${name}) hosts;

  cablePath = cable: "appliances.${cable.appliance}.ports.${cable.port}.cable";
  leadsTo = cable: if cable.toPort == null then cable.to else "${cable.to}:${cable.toPort}";
  leadsToHost = cable: !(appliances ? ${cable.to}) && cable.to != router.machine;

  leadsToExistingPort =
    cable:
    if appliances ? ${cable.to} then
      lib.elem cable.toPort models.${appliances.${cable.to}.model}.ports
    else if cable.to == router.machine then
      cable.toPort != null && router.ports ? ${cable.toPort}
    else
      true;

  # What the far end of a cable carries; null when that cannot be known (a named NIC, a host off the LAN).
  carriedWhereItLeads =
    cable:
    if appliances ? ${cable.to} then
      appliances.${cable.to}.ports.${cable.toPort}.carries
    else if cable.to == router.machine then
      router.ports.${cable.toPort}.carries
    else if cable.toPort == null && hosts ? ${cable.to} then
      net.carried hosts.${cable.to}.vlan [ ]
    else
      null;

  # Each port the set at a path names, as a use of "tcp 443" and the like.
  portUses =
    at: set:
    map (port: use "${at}.tcp" "tcp ${toString port}") set.tcp
    ++ map (port: use "${at}.udp" "udp ${toString port}") set.udp;
  namesNoPort = set: set.tcp == [ ] && set.udp == [ ];

  # Names that become part of an interface, a chain or a DNS name.
  plainName =
    at: name:
    rule at (
      builtins.match "[A-Za-z0-9]([A-Za-z0-9_-]*[A-Za-z0-9])?" name != null
    ) "a name here is letters, digits, - and _, and starts and ends with a letter or digit";

  # A rule that binds only a NixOS router, for what one does not do yet.
  onMachine = ok: router.machine == null || ok;
  routerPortsTagging =
    name: lib.attrNames (lib.filterAttrs (_: port: lib.elem name port.carries.tagged) router.ports);

  theRouter = [
    (rule
      [
        "router.machine"
        "router.appliance"
      ]
      ((router.machine == null) != (router.appliance == null))
      "the site needs a machine or an appliance as its router, and not both"
    )
    (rule "router.uplinks" (onMachine (
      lib.length (lib.attrNames router.uplinks) == 1
    )) "a machine router takes exactly one uplink for now")
  ];

  aMikroTikRouter =
    let
      appliance = appliances.${router.appliance};
      at = "appliances.${router.appliance}";
      own = vlans.${appliance.lan.vlan}.gateway;
    in
    lib.optionals (router.appliance != null) (
      [
        (rule "router.uplinks" (router.uplinks != { }) "${router.appliance} needs an uplink")
        (rule "${at}.lan.ip" (appliance.lan.ip == own)
          "${appliance.lan.ip} is not ${appliance.lan.vlan}'s gateway ${own}, the router's own address there"
        )
        (rule "${at}.managementPort" (appliance.managementPort == null)
          "${router.appliance} routes the site, so it is managed from the admin networks, not through a port"
        )
        (rule "lan.vlans" (lib.any (vlan: vlan.admin) (
          lib.attrValues vlans
        )) "${router.appliance} is managed from the admin networks, and none is admin")
      ]
      ++ lib.mapAttrsToList (
        name: vlan:
        rule "lan.vlans.${name}.tailnet" (
          !vlan.tailnet
        ) "${router.appliance} runs RouterOS, which routes no tailnet"
      ) vlans
      ++ map (
        network:
        rule "${at}.wifi" (lib.elem config.wifi.${network}.vlan appliance.vlans)
          "${router.appliance} does not bridge ${config.wifi.${network}.vlan}, which ${network} joins; see ${at}.vlans"
      ) (lib.optionals (appliance.wifi != null) appliance.wifi)
      ++ lib.mapAttrsToList (
        port: settings:
        let
          inherit (settings) carries;
        in
        rule "${at}.ports.${port}" (
          lib.all (vlan: vlans.${vlan}.id != null) carries.tagged
          && (carries.tagged == [ ] || carries.untagged == null || vlans.${carries.untagged}.id != null)
        ) "${port} carries ${describe carries}; a network without an id needs a router port to itself"
      ) appliance.ports
    );

  theVlans =
    usedOnce "VLAN id" (
      lib.concatLists (
        lib.mapAttrsToList (
          name: vlan: lib.optional (vlan.id != null) (use "lan.vlans.${name}.id" vlan.id)
        ) vlans
      )
    )
    ++ lib.concatLists (
      lib.mapAttrsToList (
        name: vlan:
        let
          pool = vlan.dhcpPool;
          inside = net.inBlock vlan.cidr;
          tagging = routerPortsTagging name;
        in
        [
          (rule "lan.vlans.${name}.gateway" (inside vlan.gateway)
            "${vlan.gateway} is outside ${name}'s ${vlan.cidr}"
          )
          (rule "lan.vlans.${name}.dhcpPool" (
            inside pool.start && inside pool.end && net.toNumber pool.start <= net.toNumber pool.end
          ) "${pool.start}-${pool.end} is not a range inside ${name}'s ${vlan.cidr}")
          (rule "lan.vlans.${name}.interface" (onMachine (
            lib.stringLength vlan.interface <= 15
          )) "${vlan.interface} is longer than the 15 characters an interface name may have")
          (rule "lan.vlans.${name}" (onMachine (
            tagging != [ ] || lib.any (port: port.carries.untagged == name) (lib.attrValues router.ports)
          )) "no router port carries ${name}, so ${toString router.machine} cannot serve it")
          (rule (map (label: "router.ports.${label}") tagging) (onMachine (
            lib.length tagging <= 1
          )) "${name} is tagged on more than one router port; a machine router takes its tag on one for now")
        ]
      ) vlans
    )
    ++ map (
      pair:
      rule
        [
          "lan.vlans.${pair.a}.cidr"
          "lan.vlans.${pair.b}.cidr"
        ]
        (!net.overlap vlans.${pair.a}.cidr vlans.${pair.b}.cidr)
        "${vlans.${pair.a}.cidr} and ${vlans.${pair.b}.cidr} overlap"
    ) (pairs (lib.attrNames vlans))
    ++ lib.concatLists (
      lib.mapAttrsToList (
        name: vlan:
        lib.concatLists (
          lib.mapAttrsToList (
            host: reached:
            let
              at = "lan.vlans.${name}.reaches.hosts.${host}";
            in
            [
              (rule at (hosts ? ${host}) "${host} is not a LAN host")
              (rule at (!namesNoPort reached) "names no port of ${host} to reach")
            ]
          ) vlan.reaches.hosts
        )
      ) vlans
    )
    ++ lib.mapAttrsToList (name: _: plainName "lan.vlans.${name}" name) vlans;

  fromTheInternet =
    lib.concatLists (
      lib.mapAttrsToList (name: forward: [
        (plainName "router.forwards.${name}" name)
        (rule "router.forwards.${name}" (
          !namesNoPort forward
        ) "names no port to pass on to ${forward.host}")
      ]) router.forwards
    )
    ++ usedOnce "port" (
      portUses "router.open" router.open
      ++ lib.concatLists (lib.mapAttrsToList (name: portUses "router.forwards.${name}") router.forwards)
    );

  theHosts =
    usedOnce "name" (
      lib.mapAttrsToList (name: _: use "devices.${name}" name) config.devices
      ++ lib.mapAttrsToList (name: _: use "vms.${name}" name) config.vms
      ++ lib.mapAttrsToList (name: _: use "appliances.${name}" name) appliances
      ++ lib.concatLists (
        lib.mapAttrsToList (
          name: machine:
          [ (use "machines.${name}" name) ]
          ++ lib.mapAttrsToList (label: _: use "machines.${name}.lan.extra.${label}" "${name}-${label}") (
            machine.lan.extra or { }
          )
        ) config.machines
      )
    )
    ++ lib.mapAttrsToList (name: _: plainName (lib.removeSuffix ".lan" reservedAt.${name}) name) hosts
    ++ everyHost (
      at: host:
      rule "${at}.ip" (net.inBlock vlans.${host.vlan}.cidr
        host.ip
      ) "${host.ip} is outside ${host.vlan}'s ${vlans.${host.vlan}.cidr}"
    )
    ++ everyHost (
      at: host:
      let
        pool = vlans.${host.vlan}.dhcpPool;
        address = net.toNumber host.ip;
      in
      rule "${at}.ip" (
        pool.allowReserved || address < net.toNumber pool.start || address > net.toNumber pool.end
      ) "${host.ip} is inside ${host.vlan}'s DHCP pool ${pool.start}-${pool.end}"
    )
    ++ everyHost (
      at: host:
      rule "${at}.ip" (
        host.ip != vlans.${host.vlan}.gateway || at == "appliances.${toString router.appliance}.lan"
      ) "${host.ip} is ${host.vlan}'s gateway"
    )
    ++ usedOnce "address" (everyHost (at: host: use "${at}.ip" host.ip))
    ++ usedOnce "MAC" (
      lib.concatLists (
        everyHost (at: host: lib.optional (host.mac != null) (use "${at}.mac" (lib.toLower host.mac)))
      )
      ++ map (mac: use "wifiBlocked" (lib.toLower mac)) config.wifiBlocked
    )
    ++ usedOnce "DHCP client id" (
      lib.concatLists (
        everyHost (
          at: host: lib.optional (host.clientId != null) (use "${at}.clientId" (lib.toLower host.clientId))
        )
      )
    );

  theTailnet =
    usedOnce "tailnet address" (
      lib.mapAttrsToList (name: use "machines.${name}.tailnet") config.tailnet.addresses
    )
    ++ lib.mapAttrsToList (
      name: address:
      rule "machines.${name}.tailnet" (net.inBlock config.tailnet.cidr address)
        "${address} is outside the tailnet's ${config.tailnet.cidr}"
    ) config.tailnet.addresses;

  theDnsNames =
    usedOnce "name" (
      lib.mapAttrsToList (name: record: use "lan.dns.${name}.host" record.host) config.lan.dns
    )
    ++ lib.concatLists (
      lib.mapAttrsToList (name: record: [
        (rule "lan.dns.${name}.host" (
          !lib.any (host: record.host == "${host}.${config.lan.domain}") (lib.attrNames hosts)
        ) "${record.host} is already a host's own name on the LAN")
        (rule "lan.dns.${name}" (record.lan != null || record.tailnet != null) "needs lan, tailnet or both")
        (rule "lan.dns.${name}.tailnet" (
          record.tailnet == null || config.tailnet.addresses ? ${record.tailnet}
        ) "${toString record.tailnet} has no tailnet address")
      ]) config.lan.dns
    );

  theAppliances = lib.concatLists (
    lib.mapAttrsToList (
      name: appliance:
      let
        has = port: lib.elem port models.${appliance.model}.ports;
        bridged = vlan: lib.elem vlan appliance.vlans;
        at = "appliances.${name}";
        portsInBridge = removeAttrs appliance.ports (
          lib.optional (appliance.managementPort != null) appliance.managementPort
        );
      in
      lib.mapAttrsToList (
        port: _: rule "${at}.ports.${port}" (has port) "a ${appliance.model} has no port ${port}"
      ) appliance.ports
      ++ lib.optional (appliance.managementPort != null) (
        rule "${at}.managementPort" (has appliance.managementPort)
          "a ${appliance.model} has no port ${appliance.managementPort}"
      )
      ++ lib.optionals (appliance.vlans != [ ]) (
        [
          (rule "${at}.defaultVlan" (
            appliance.defaultVlan == null || bridged appliance.defaultVlan
          ) "${name} does not bridge ${toString appliance.defaultVlan}; see ${at}.vlans")
        ]
        ++ lib.concatLists (
          lib.mapAttrsToList (
            port: settings:
            map
              (
                vlan:
                rule [
                  "${at}.ports.${port}"
                  "${at}.vlans"
                ] (bridged vlan) "${name} does not bridge ${vlan}, which ${port} carries"
              )
              (
                lib.optional (settings.vlan != null && settings.vlan != appliance.defaultVlan) settings.vlan
                ++ settings.tagged
              )
          ) portsInBridge
        )
      )
    ) appliances
  );

  theCables =
    let
      toHosts = lib.filter leadsToHost cables;
      hostsWithoutNic = lib.unique (
        map (cable: cable.to) (lib.filter (cable: cable.toPort == null) toHosts)
      );
    in
    map (
      cable:
      rule (cablePath cable) (
        config.machines ? ${cable.to} || hosts ? ${cable.to}
      ) "${cable.to} is no machine, host or appliance"
    ) cables
    ++ map (
      cable:
      rule (cablePath cable) (leadsToExistingPort cable) (
        if cable.toPort == null then
          "${cable.to} needs a port"
        else if appliances ? ${cable.to} then
          "${cable.to}, a ${appliances.${cable.to}.model}, has no port ${cable.toPort}"
        else
          "${cable.to} has no port ${cable.toPort} in router.ports"
      )
    ) cables
    ++ usedOnce "port" (
      lib.mapAttrsToList (
        name: uplink: use "router.uplinks.${name}.port" "${toString router.name}:${uplink.port}"
      ) router.uplinks
      ++ lib.concatMap (
        cable:
        [ (use "appliances.${cable.appliance}.ports.${cable.port}" "${cable.appliance}:${cable.port}") ]
        ++ lib.optional (cable.toPort != null) (use (cablePath cable) (leadsTo cable))
      ) cables
    )
    ++ map (
      host:
      let
        its = lib.filter (cable: cable.to == host) toHosts;
      in
      rule (map cablePath its) (
        lib.length its == 1
      ) "${host} has more than one cable, so each must name its NIC"
    ) hostsWithoutNic
    ++ map (
      cable:
      let
        here = appliances.${cable.appliance}.ports.${cable.port}.carries;
        there = carriedWhereItLeads cable;
      in
      rule "appliances.${cable.appliance}.ports.${cable.port}" (
        there == null || here == there
      ) "carries ${describe here}, but ${leadsTo cable} carries ${describe there}"
    ) (lib.filter leadsToExistingPort cables);

  theRouterPorts =
    usedOnce "interface" (
      lib.mapAttrsToList (label: port: use "router.ports.${label}.interface" port.interface) router.ports
    )
    ++ lib.concatLists (
      lib.mapAttrsToList (
        label: port:
        let
          isUplink = lib.any (uplink: uplink.port == label) (lib.attrValues router.uplinks);
          plug = "${toString router.machine}:${label}";
        in
        [
          (rule "router.ports.${label}" (
            !isUplink || (port.vlan == null && port.tagged == [ ] && !port.trunk)
          ) "${plug} is an uplink, so it carries no VLAN")
          # Cables are written on appliance ports, so a site without appliances has none to write.
          (rule "router.ports.${label}" (
            port.carries == net.carried null [ ]
            || appliances == { }
            || lib.any (cable: cable.to == router.machine && cable.toPort == label) cables
          ) "${plug} carries ${describe port.carries} but has no cable")
        ]
      ) router.ports
    );
in
{
  rules = lib.concatLists [
    theRouter
    aMikroTikRouter
    theVlans
    fromTheInternet
    theHosts
    theTailnet
    theDnsNames
    theAppliances
    theCables
    theRouterPorts
  ];
}
