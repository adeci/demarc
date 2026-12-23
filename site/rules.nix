# What must hold across the site that no single field's type can say.
{
  lib,
  config,
  demarc,
  ...
}:
let
  inherit (demarc) net;
  inherit (config.lan) cables hosts vlans;
  inherit (config) appliances models router;

  rule = at: ok: message: {
    inherit ok message;
    at = lib.toList at;
  };

  held = path: value: { inherit path value; };

  usedOnce =
    what: holders:
    lib.mapAttrsToList (
      value: same:
      rule (map (holder: holder.path) same) (
        lib.length same == 1
      ) "${what} ${value} is used more than once"
    ) (lib.groupBy (holder: toString holder.value) holders);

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

  describe =
    carried:
    if carried.untagged == null && carried.tagged == [ ] then
      "nothing"
    else
      lib.concatStringsSep " and " (
        lib.optional (carried.untagged != null) "${carried.untagged} untagged"
        ++ lib.optional (carried.tagged != [ ]) "${lib.concatStringsSep "+" carried.tagged} tagged"
      );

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

  pairs =
    list: lib.concatLists (lib.imap0 (i: a: map (b: { inherit a b; }) (lib.drop (i + 1) list)) list);

  # What a NixOS router does not do yet.
  onMachine = ok: router.machine == null || ok;
  taggedOn =
    name: lib.attrNames (lib.filterAttrs (_: port: lib.elem name port.carries.tagged) router.ports);
in
{
  rules = lib.concatLists [
    [
      (rule "router" (
        (router.machine == null) != (router.appliance == null)
      ) "needs a machine or an appliance, and not both")
      (rule "router.uplinks" (onMachine (
        lib.length (lib.attrNames router.uplinks) == 1
      )) "a machine router takes exactly one uplink for now")
    ]

    (lib.optionals (router.appliance != null && appliances ? ${router.appliance}) (
      let
        appliance = appliances.${router.appliance};
        at = "appliances.${router.appliance}";
        own = vlans.${appliance.lan.vlan}.gateway;
      in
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
    ))

    (usedOnce "VLAN id" (
      lib.concatLists (
        lib.mapAttrsToList (
          name: vlan: lib.optional (vlan.id != null) (held "lan.vlans.${name}.id" vlan.id)
        ) vlans
      )
    ))

    (lib.concatLists (
      lib.mapAttrsToList (
        name: vlan:
        let
          pool = vlan.dhcpPool;
          inside = net.inBlock vlan.cidr;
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
            taggedOn name != [ ] || lib.any (port: port.carries.untagged == name) (lib.attrValues router.ports)
          )) "no router port carries ${name}, so ${toString router.machine} cannot serve it")
          (rule (map (label: "router.ports.${label}") (taggedOn name)) (onMachine (
            lib.length (taggedOn name) <= 1
          )) "${name} is tagged on more than one router port; a machine router takes its tag on one for now")
        ]
      ) vlans
    ))

    (map (
      pair:
      rule
        [
          "lan.vlans.${pair.a}.cidr"
          "lan.vlans.${pair.b}.cidr"
        ]
        (
          (vlans.${pair.a}.id != null && vlans.${pair.a}.id == vlans.${pair.b}.id)
          || !net.overlap vlans.${pair.a}.cidr vlans.${pair.b}.cidr
        )
        "${vlans.${pair.a}.cidr} and ${vlans.${pair.b}.cidr} overlap"
    ) (pairs (lib.attrNames vlans)))

    (lib.concatLists (
      lib.mapAttrsToList (
        name: vlan:
        map (
          host:
          rule "lan.vlans.${name}.reaches.hosts.${host}" (
            hosts ? ${host}
          ) "${host} is not a LAN host; ${demarc.suggest host (lib.attrNames hosts)}"
        ) (lib.attrNames vlan.reaches.hosts)
      ) vlans
    ))

    (usedOnce "name" (
      lib.mapAttrsToList (name: _: held "devices.${name}" name) config.devices
      ++ lib.mapAttrsToList (name: _: held "vms.${name}" name) config.vms
      ++ lib.mapAttrsToList (name: _: held "appliances.${name}" name) appliances
      ++ lib.concatLists (
        lib.mapAttrsToList (
          name: machine:
          [ (held "machines.${name}" name) ]
          ++ lib.mapAttrsToList (label: _: held "machines.${name}.lan.extra.${label}" "${name}-${label}") (
            machine.lan.extra or { }
          )
        ) config.machines
      )
    ))

    (everyHost (
      at: host:
      rule "${at}.ip" (net.inBlock vlans.${host.vlan}.cidr
        host.ip
      ) "${host.ip} is outside ${host.vlan}'s ${vlans.${host.vlan}.cidr}"
    ))

    (everyHost (
      at: host:
      let
        pool = vlans.${host.vlan}.dhcpPool;
        address = net.toNumber host.ip;
      in
      rule "${at}.ip" (
        pool.allowReserved || address < net.toNumber pool.start || address > net.toNumber pool.end
      ) "${host.ip} is inside ${host.vlan}'s DHCP pool ${pool.start}-${pool.end}"
    ))

    (everyHost (
      at: host:
      rule "${at}.ip" (
        host.ip != vlans.${host.vlan}.gateway || at == "appliances.${toString router.appliance}.lan"
      ) "${host.ip} is ${host.vlan}'s gateway"
    ))

    (usedOnce "address" (everyHost (at: host: held "${at}.ip" host.ip)))

    (usedOnce "MAC" (
      lib.concatLists (
        everyHost (at: host: lib.optional (host.mac != null) (held "${at}.mac" (lib.toLower host.mac)))
      )
      ++ map (mac: held "wifiBlocked" (lib.toLower mac)) config.wifiBlocked
    ))

    (usedOnce "DHCP client id" (
      lib.concatLists (
        everyHost (
          at: host: lib.optional (host.clientId != null) (held "${at}.clientId" (lib.toLower host.clientId))
        )
      )
    ))

    (usedOnce "tailnet address" (
      lib.mapAttrsToList (name: held "machines.${name}.tailnet") config.tailnet.addresses
    ))

    (lib.mapAttrsToList (
      name: record:
      rule "lan.dns.${name}" (record.lan != null || record.tailnet != null) "needs lan, tailnet or both"
    ) config.lan.dns)

    (usedOnce "name" (
      lib.mapAttrsToList (name: record: held "lan.dns.${name}.host" record.host) config.lan.dns
    ))

    (lib.concatLists (
      lib.mapAttrsToList (
        name: record:
        lib.optional (record.tailnet != null) (
          rule "lan.dns.${name}.tailnet" (
            config.tailnet.addresses ? ${record.tailnet}
          ) "${record.tailnet} has no tailnet address"
        )
      ) config.lan.dns
    ))

    (lib.concatLists (
      lib.mapAttrsToList (
        name: appliance:
        let
          has = port: lib.elem port models.${appliance.model}.ports;
          bridged = vlan: lib.elem vlan appliance.vlans;
          at = "appliances.${name}";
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
            lib.mapAttrsToList
              (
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
              )
              (
                removeAttrs appliance.ports (
                  lib.optional (appliance.managementPort != null) appliance.managementPort
                )
              )
          )
        )
      ) appliances
    ))

    (map (
      cable:
      rule (cablePath cable) (leadsToExistingPort cable) (
        if cable.toPort == null then
          "${cable.to} needs a port"
        else if appliances ? ${cable.to} then
          "${cable.to}, a ${appliances.${cable.to}.model}, has no port ${cable.toPort}"
        else
          "${cable.to} has no port ${cable.toPort} in router.ports"
      )
    ) cables)

    (usedOnce "port" (
      lib.mapAttrsToList (
        name: uplink: held "router.uplinks.${name}.port" "${toString router.name}:${uplink.port}"
      ) router.uplinks
      ++ lib.concatMap (
        cable:
        [ (held "appliances.${cable.appliance}.ports.${cable.port}" "${cable.appliance}:${cable.port}") ]
        ++ lib.optional (cable.toPort != null) (held (cablePath cable) (leadsTo cable))
      ) cables
    ))

    (
      let
        toHosts = lib.filter leadsToHost cables;
        withoutNic = lib.unique (map (cable: cable.to) (lib.filter (cable: cable.toPort == null) toHosts));
      in
      map (
        host:
        let
          its = lib.filter (cable: cable.to == host) toHosts;
        in
        rule (map cablePath its) (
          lib.length its == 1
        ) "${host} has more than one cable, so each must name its NIC"
      ) withoutNic
    )

    (usedOnce "interface" (
      lib.mapAttrsToList (label: port: held "router.ports.${label}.interface" port.interface) router.ports
    ))

    (lib.concatLists (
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
    ))

    (map (
      cable:
      let
        here = appliances.${cable.appliance}.ports.${cable.port}.carries;
        there = carriedWhereItLeads cable;
      in
      rule "appliances.${cable.appliance}.ports.${cable.port}" (
        there == null || here == there
      ) "carries ${describe here}, but ${leadsTo cable} carries ${describe there}"
    ) (lib.filter leadsToExistingPort cables))
  ];
}
