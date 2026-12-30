# The site's MikroTik router, switches and access points, as RouterOS scripts for blank devices and as Terraform JSON
# for terraform-provider-routeros, both from one model of each device's configuration: its menu entries, in order.
{ lib }:
{
  # The site, as demarc.lib.evalSite returns it.
  site,
  # The account the scripts set a password on and Terraform logs in with, and the secret holding its password.
  admin ? {
    user = "admin";
    secret = "routeros-admin";
  },
  # A read-only API account the router's metrics exporter logs in with, or null for none: { user, secret, store }.
  # Terraform generates its password and pipes it into the command store; the scripts take it from the secret.
  exporter ? null,
  # The access points' regulatory country as RouterOS names it, such as "United States"; RouterOS's default when null.
  country ? null,
  # The URL Terraform reaches an appliance's API at, by its name.
  hosturl ? name: "api://${site.appliances.${name}.lan.ip}:8728",
  # The command, as a list, that prints the secret named after it as {"secret": ...}; Terraform reads each secret
  # through it as data.external.<secret>.
  fetch ? throw "demarc.lib.routeros: its terraform needs fetch, the command that reads a secret",
}:
let
  inherit (site.lan) vlans;
  inherit (site) appliances;

  safeName = builtins.replaceStrings [ "." "-" ":" ] [ "_" "_" "_" ];
  id = vlan: if vlan == null then null else vlans.${vlan}.id;

  # A menu's resource in terraform-provider-routeros, such as routeros_interface_bridge_port for /interface bridge port.
  resource =
    menu:
    {
      "/user" = "routeros_system_user";
      "/user group" = "routeros_system_user_group";
      "/tool mac-server mac-winbox" = "routeros_tool_mac_server_winbox";
      "/ip dns static" = "routeros_ip_dns_record";
    }
    .${menu}
      or "routeros_${lib.replaceStrings [ "/interface wifi" "/" " " "-" ] [ "wifi" "" "_" "_" ] menu}";

  # An entry of a menu, with its settings as the provider names them. Terraform manages it as the resource called
  # name; a null name leaves it to the script. An entry the script adds has no key; one it sets has the setting that
  # finds its row as key, null in a menu without rows.
  add = menu: name: attrs: { inherit menu name attrs; };
  set =
    key: menu: name: attrs:
    add menu name attrs // { inherit key; };

  # A value that is another entry's name, or a secret's.
  reference = entry: { inherit entry; };
  secret = name: {
    secret = name;
    terraform = "\${sensitive(data.external.${name}.result.secret)}";
  };

  # wpa2-wpa3 is [ "wpa2-psk" "wpa3-psk" ].
  authentication = security: map (version: "${version}-psk") (lib.splitString "-" security);

  # The bridge that filters VLANs; on the router, a network with an id has its gateway on a VLAN interface of it, and
  # one without a bridge of its own.
  filteringBridge =
    name:
    add "/interface bridge" name {
      name = "bridge";
      vlan_filtering = true;
    };
  gateway =
    name: vlan:
    if id vlan == null then
      add "/interface bridge" "${name}_${vlan}" { name = vlans.${vlan}.interface; }
    else
      add "/interface vlan" "${name}_${vlan}" {
        name = vlans.${vlan}.interface;
        interface = reference (filteringBridge name);
        vlan_id = id vlan;
      };

  device =
    name: appliance:
    let
      routes = name == site.router.appliance;
      management = vlans.${appliance.lan.vlan};
      # The router is managed from the admin networks, any other appliance from its management VLAN.
      from =
        if routes then
          lib.concatMapStringsSep "," (vlan: vlan.cidr) (lib.filter (vlan: vlan.admin) (lib.attrValues vlans))
        else
          management.cidr;
      option = add "/ip dhcp-client option" null {
        name = "clientid_name";
        code = 61;
        value = "0x${lib.replaceStrings [ ":" ] [ "" ] appliance.lan.clientId}";
      };
      group = add "/user group" "${name}_${exporter.user}" {
        name = exporter.user;
        policy = [
          "api"
          "read"
        ];
        comment = "Prometheus read-only API — Managed by Terraform";
      };
      service =
        key: service: port: attrs:
        set "numbers" "/ip service" "${name}_${key}" (
          {
            numbers = service;
            inherit port;
          }
          // attrs
        );
    in
    lib.throwIf (!routes && appliance.managementPort == null)
      "demarc.lib.routeros: ${name} has no managementPort; an appliance managed through its bridge is not supported yet"
      (
        [
          (set null "/system identity" name { inherit name; })
          # Management first. Terraform logs in through the account and the DHCP client, so it leaves them alone.
          (set "name" "/user" null {
            name = admin.user;
            password = secret admin.secret;
          })
        ]
        ++ lib.optionals (!routes) [
          option
          (add "/ip dhcp-client" null {
            interface = appliance.managementPort;
            dhcp_options = [
              "hostname"
              (reference option)
            ];
            disabled = false;
          })
        ]
        ++ [
          (service "ssh" "ssh" 22 { address = from; })
          (service "api" "api" 8728 { address = from; })
          # Autodetection asks MikroTik's cloud, which a management VLAN need not reach.
          (set null "/system clock" name { time_zone_autodetect = false; })
          (set null "/system ntp client" name {
            enabled = true;
            servers = if routes then [ "pool.ntp.org" ] else [ management.gateway ];
          })
          # The device passes its clients' IPv6 without needing its own.
          (set null "/ipv6 settings" name { disable_ipv6 = true; })
        ]
        ++ lib.optionals (exporter != null) [
          group
          (add "/user" "${name}_${exporter.user}" {
            name = exporter.user;
            group = reference group;
            password = {
              inherit (exporter) secret;
              terraform = "\${random_password.routeros_exporter.result}";
            };
            address = if routes then from else "${management.gateway}/32";
            disabled = false;
            comment = "Prometheus read-only API — Managed by Terraform";
          })
        ]
        ++ lib.mapAttrsToList (key: port: service "disable_${safeName key}" key port { disabled = true; }) {
          api-ssl = 8729;
          ftp = 21;
          telnet = 23;
          winbox = 8291;
          www = 80;
        }
        ++ [
          (set null "/tool mac-server" name { allowed_interface_list = "none"; })
          (set null "/tool mac-server mac-winbox" name { allowed_interface_list = "none"; })
          (set null "/tool mac-server ping" name { enabled = false; })
          (set null "/tool bandwidth-server" name { enabled = false; })
          (set null "/ip neighbor discovery-settings" name { discover_interface_list = "none"; })
        ]
        ++ lib.mapAttrsToList (
          port: settings:
          set "factory_name" "/interface ethernet" "${name}_${safeName port}" {
            factory_name = port;
            name = port;
            poe_out = settings.poe;
          }
        ) (lib.filterAttrs (_: settings: settings.poe != null) appliance.ports)
        ++ (
          if routes then
            router name appliance ++ lib.optionals (appliance.wifi != null) (accessPoint name appliance)
          else if appliance.wifi == null then
            switch name appliance (lib.remove appliance.managementPort site.models.${appliance.model}.ports)
          else
            accessPoint name appliance
        )
      );

  # A bridge that filters VLANs, with members as its ports.
  switch =
    name: appliance: members:
    let
      inherit (appliance) managementPort ports;
      # The VLANs the management port carries tagged join the bridge through sub-interfaces of it.
      uplinks = lib.optionals (managementPort != null) (
        lib.filter (vlan: id vlan != null) ports.${managementPort}.carries.tagged
      );
      bridge = filteringBridge name;
      uplink = lib.genAttrs uplinks (
        vlan:
        add "/interface vlan" "${name}_uplink_${vlan}" {
          name = "${managementPort}-v${toString (id vlan)}";
          interface = managementPort;
          vlan_id = id vlan;
        }
      );
      member =
        key: attrs:
        add "/interface bridge port" "${name}_${key}" (
          {
            bridge = reference bridge;
            ingress_filtering = true;
          }
          // attrs
        );
    in
    [ bridge ]
    ++ map (vlan: uplink.${vlan}) uplinks
    ++ map (
      port:
      member (safeName port) {
        interface = port;
        pvid = id ports.${port}.carries.untagged;
        frame_types =
          if ports.${port}.carries.tagged == [ ] then
            "admit-only-untagged-and-priority-tagged"
          else if ports.${port}.carries.untagged == null then
            "admit-only-vlan-tagged"
          else
            "admit-all";
        comment = ports.${port}.label;
      }
    ) members
    ++ map (
      vlan:
      member "uplink_${vlan}" {
        interface = reference uplink.${vlan};
        pvid = id vlan;
        frame_types = "admit-only-untagged-and-priority-tagged";
      }
    ) uplinks
    ++ map (
      vlan:
      add "/interface bridge vlan" "${name}_${vlan}" {
        bridge = reference bridge;
        vlan_ids = [ (id vlan) ];
        tagged = [ "bridge" ] ++ lib.filter (port: lib.elem vlan ports.${port}.carries.tagged) members;
        untagged =
          lib.filter (port: ports.${port}.carries.untagged == vlan) members
          ++ lib.optional (lib.elem vlan uplinks) (reference uplink.${vlan});
      }
    ) (lib.filter (vlan: id vlan != null) appliance.vlans);

  # The router, as nixos/router configures one, but for what README.md says RouterOS cannot do.
  router =
    name: appliance:
    let
      inherit (appliance) ports;
      inherit (site.lan) domain hosts;
      networks = lib.attrNames vlans;
      tagged = lib.filter (vlan: id vlan != null) networks;
      used = lib.filter (
        port: ports.${port}.carries.untagged != null || ports.${port}.carries.tagged != [ ]
      ) site.models.${appliance.model}.ports;
      # A port that carries only a network without an id is a port of that network's own bridge.
      own = port: ports.${port}.carries.tagged == [ ] && id ports.${port}.carries.untagged == null;
      pool = lib.genAttrs networks (
        vlan:
        add "/ip pool" "${name}_${vlan}" {
          name = vlan;
          ranges = [ "${vlans.${vlan}.dhcpPool.start}-${vlans.${vlan}.dhcpPool.end}" ];
        }
      );
      server = lib.genAttrs networks (
        vlan:
        add "/ip dhcp-server" "${name}_${vlan}" {
          name = vlan;
          interface = reference (gateway name vlan);
          address_pool = reference pool.${vlan};
        }
      );
      list = lib.mapAttrs (key: _: add "/interface list" "${name}_${key}" { name = key; }) members;
      members = {
        wan = lib.mapAttrs (_: uplink: uplink.port) site.router.uplinks;
        lan = gateways (_: true);
        admin = gateways (vlan: vlan.admin);
        time = gateways (vlan: vlan.ntp);
      };
      gateways =
        picked: lib.mapAttrs (vlan: _: reference (gateway name vlan)) (lib.filterAttrs (_: picked) vlans);
      # Comments name each rule as nixos/router names its counter.
      filter =
        chain: counter: action: attrs:
        add "/ip firewall filter" "${name}_${counter}" (
          {
            inherit chain action;
            comment = counter;
          }
          // attrs
        );
      accept =
        what: interfaces: protocol: port:
        lib.optional (members.${interfaces} != { }) (
          filter "input" "input_accept_${what}" "accept" {
            in_interface_list = reference list.${interfaces};
            inherit protocol;
            dst_port = port;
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
        chain: counter: allowed: attrs:
        map (ports: filter chain "${counter}_${ports.protocol}" "accept" (attrs // ports)) (
          portsOf allowed
        );
      toHost = host: {
        out_interface = reference (gateway name hosts.${host}.vlan);
        dst_address = hosts.${host}.ip;
      };
      common = chain: [
        (filter chain "${chain}_accept_established_related" "accept" {
          connection_state = "established,related";
        })
        (filter chain "${chain}_drop_invalid" "drop" { connection_state = "invalid"; })
      ];
      # Dropped without a log line: SSDP, NAT-PMP/PCP, MikroTik MNDP and IP Cloud, Syncthing, Steam.
      dropRest = chain: [
        (filter chain "${chain}_drop_broadcast" "drop" { dst_address_type = "broadcast,multicast"; })
        (filter chain "${chain}_drop_chatter" "drop" {
          protocol = "udp";
          dst_port = "1900,5351,5678,15252,21027,27036";
        })
        (filter chain "${chain}_log" "log" {
          log_prefix = "${name}-fw ${chain}-drop";
          limit = "6/1m,12:packet";
        })
        (filter chain "${chain}_drop_default" "drop" { })
      ];
      zone =
        vlan:
        let
          inherit (vlans.${vlan}) reaches;
          to = what: "forward_accept_${vlan}_to_${what}";
        in
        lib.concatLists (
          lib.mapAttrsToList (
            host: allowed: acceptPorts "from-${vlan}" (to host) allowed (toHost host)
          ) reaches.hosts
        )
        ++ lib.optional reaches.wan (
          filter "from-${vlan}" (to "wan") "accept" { out_interface_list = reference list.wan; }
        )
        ++ lib.optionals (reaches.everythingBut != null) (
          map (
            other:
            filter "from-${vlan}" "forward_return_${vlan}_to_${other}" "return" {
              out_interface = reference (gateway name other);
            }
          ) reaches.everythingBut
          ++ [ (filter "from-${vlan}" "forward_accept_${vlan}" "accept" { }) ]
        );
      reserved = lib.filterAttrs (
        host: settings: host != name && (settings.mac != null || settings.clientId != null)
      ) hosts;
      names = lib.mapAttrs' (
        _: record:
        lib.nameValuePair record.host (
          if record.lan != null then hosts.${record.lan}.ip else site.machines.${record.tailnet}.tailnet
        )
      ) site.lan.dns;
    in
    map (gateway name) (lib.filter (vlan: id vlan == null) networks)
    ++ map (
      port:
      add "/interface bridge port" "${name}_${safeName port}" {
        bridge = reference (gateway name ports.${port}.carries.untagged);
        interface = port;
        comment = ports.${port}.label;
      }
    ) (lib.filter own used)
    ++ lib.optionals (tagged != [ ]) (switch name appliance (lib.filter (port: !own port) used))
    ++ map (gateway name) tagged
    ++ lib.mapAttrsToList (
      vlan: settings:
      add "/ip address" "${name}_${vlan}" {
        address = "${settings.gateway}/${lib.last (lib.splitString "/" settings.cidr)}";
        interface = reference (gateway name vlan);
      }
    ) vlans
    ++ lib.concatMap (vlan: [
      pool.${vlan}
      server.${vlan}
      (add "/ip dhcp-server network" "${name}_${vlan}" {
        address = vlans.${vlan}.cidr;
        inherit (vlans.${vlan}) gateway;
        dns_server = [ vlans.${vlan}.gateway ];
        inherit domain;
      })
    ]) networks
    # A reservation by client id matches whatever MAC asks; the provider wants one all the same.
    ++ lib.mapAttrsToList (
      host: settings:
      add "/ip dhcp-server lease" "${name}_${safeName host}" {
        address = settings.ip;
        mac_address = if settings.mac == null then "00:00:00:00:00:00" else lib.toUpper settings.mac;
        client_id = settings.clientId;
        server = reference server.${settings.vlan};
        comment = host;
      }
    ) reserved
    ++ [ (set null "/ip dns" name { allow_remote_requests = true; }) ]
    # Static NXDOMAIN entries overrule every other entry of their domain, so the unpublished hosts are refused one by
    # one and other names in the domain go upstream.
    ++ lib.mapAttrsToList (
      host: settings:
      add "/ip dns static" "${name}_${safeName host}_${safeName domain}" {
        name = "${host}.${domain}";
        type = if settings.publishDns then "A" else "NXDOMAIN";
        address = if settings.publishDns then settings.ip else null;
      }
    ) hosts
    # By a pattern, which unlike a name answers no reverse lookups.
    ++ lib.mapAttrsToList (
      host: address:
      add "/ip dns static" "${name}_${safeName host}" {
        regexp = "^${lib.escapeRegex host}$";
        type = "A";
        inherit address;
      }
    ) names
    ++ lib.optional (members.time != { }) (set null "/system ntp server" name { enabled = true; })
    ++ lib.concatLists (
      lib.mapAttrsToList (
        key: interfaces:
        lib.optional (interfaces != { }) list.${key}
        ++ lib.mapAttrsToList (
          member: interface:
          add "/interface list member" "${name}_${key}_${safeName member}" {
            list = reference list.${key};
            inherit interface;
          }
        ) interfaces
      ) members
    )
    ++ common "input"
    ++ [
      (filter "input" "input_accept_loopback" "accept" { in_interface = "lo"; })
      (filter "input" "input_accept_icmp" "accept" { protocol = "icmp"; })
    ]
    ++ accept "dhcp_dns" "lan" "udp" "53,67"
    ++ accept "dns_tcp" "lan" "tcp" "53"
    ++ accept "ntp" "time" "udp" "123"
    ++ accept "admin" "admin" "tcp" "22,8728"
    ++ lib.concatMap (
      vlan:
      acceptPorts "input" "input_accept_${vlan}_to_router" vlans.${vlan}.reaches.router {
        in_interface = reference (gateway name vlan);
      }
    ) networks
    ++ acceptPorts "input" "input_accept_open" site.router.open {
      in_interface_list = reference list.wan;
    }
    ++ dropRest "input"
    ++ common "forward"
    ++ lib.concatLists (
      lib.mapAttrsToList (
        forward: passed:
        acceptPorts "forward" "forward_accept_forwarded_${forward}" passed (
          toHost passed.host
          // {
            in_interface_list = reference list.wan;
            connection_nat_state = "dstnat";
          }
        )
      ) site.router.forwards
    )
    ++ map (
      vlan:
      filter "forward" "forward_jump_${vlan}" "jump" {
        in_interface = reference (gateway name vlan);
        jump_target = "from-${vlan}";
      }
    ) (lib.filter (vlan: zone vlan != [ ]) networks)
    ++ dropRest "forward"
    ++ lib.concatMap zone networks
    ++ [
      (add "/ip firewall nat" "${name}_masquerade" {
        chain = "srcnat";
        action = "masquerade";
        out_interface_list = reference list.wan;
        comment = "postrouting_masquerade";
      })
    ]
    ++ lib.concatLists (
      lib.mapAttrsToList (
        forward: passed:
        map (
          ports:
          add "/ip firewall nat" "${name}_forward_${forward}_${ports.protocol}" (
            {
              chain = "dstnat";
              action = "dst-nat";
              in_interface_list = reference list.wan;
              dst_address_type = "local";
              to_addresses = hosts.${passed.host}.ip;
              comment = "prerouting_forward_${forward}_${ports.protocol}";
            }
            // ports
          )
        ) (portsOf passed)
      ) site.router.forwards
    )
    # Each uplink's default route weighs its priority and lapses while its gateway stops answering pings.
    ++ lib.mapAttrsToList (
      uplink: settings:
      add "/ip dhcp-client" "${name}_${uplink}" {
        interface = settings.port;
        default_route_distance = settings.priority;
        check_gateway = "ping";
        disabled = false;
        comment = uplink;
      }
    ) site.router.uplinks;

  accessPoint =
    name: appliance:
    let
      routes = name == site.router.appliance;
      networks = appliance.wifi;
      primary = lib.head networks;
      wifi = network: site.wifi.${network};
      radios = site.models.${appliance.model}.radios or [ ];
      # On an access point each Wi-Fi VLAN is tagged on the management port and has a bridge of its own.
      tagged = lib.optionals (!routes) (lib.unique (map (network: (wifi network).vlan) networks));
      bridge = lib.genAttrs tagged (
        vlan: add "/interface bridge" "${name}_${vlan}" { name = "bridge-${vlan}"; }
      );
      subinterface = lib.genAttrs tagged (
        vlan:
        add "/interface vlan" "${name}_${vlan}" {
          name = "vlan${toString (id vlan)}";
          interface = appliance.managementPort;
          vlan_id = id vlan;
        }
      );
      profile =
        menu: attrs:
        lib.genAttrs networks (
          network: add menu "${name}_${network}" ({ name = "${name}-${network}"; } // attrs network)
        );
      security = profile "/interface wifi security" (network: {
        authentication_types = authentication (wifi network).security;
        passphrase = secret (wifi network).secret;
      });
      # On the router the radios join the bridge holding each network's gateway, tagging what it takes tagged.
      datapath = profile "/interface wifi datapath" (
        network:
        let
          inherit (wifi network) vlan;
        in
        if !routes then
          { bridge = reference bridge.${vlan}; }
        else if id vlan == null then
          { bridge = reference (gateway name vlan); }
        else
          {
            bridge = reference (filteringBridge name);
            vlan_id = id vlan;
          }
      );
      configuration = profile "/interface wifi configuration" (network: {
        inherit (wifi network) ssid;
        inherit country;
        mode = "ap";
        security.config = reference security.${network};
        datapath.config = reference datapath.${network};
        hide_ssid = (wifi network).hidden;
      });
      # The first network on each radio's main interface, the others on virtual interfaces of it.
      main = lib.genAttrs radios (
        radio:
        set "name" "/interface wifi" "${name}_${radio}" {
          name = radio;
          disabled = false;
          configuration.config = reference configuration.${primary};
          security = {
            config = reference security.${primary};
            authentication_types = lib.concatStringsSep "," (authentication (wifi primary).security);
            passphrase = secret (wifi primary).secret;
          };
          datapath.config = reference datapath.${primary};
        }
      );
    in
    lib.throwIf (lib.any (vlan: vlan == appliance.lan.vlan || id vlan == null) tagged)
      "demarc.lib.routeros: ${name} broadcasts a network its management port does not carry tagged; that is not supported yet"
      (
        lib.concatMap (vlan: [
          bridge.${vlan}
          subinterface.${vlan}
          (add "/interface bridge port" "${name}_${vlan}" {
            bridge = reference bridge.${vlan};
            interface = reference subinterface.${vlan};
          })
        ]) tagged
        ++ lib.concatMap (network: [
          security.${network}
          datapath.${network}
          configuration.${network}
        ]) networks
        ++ map (radio: main.${radio}) radios
        ++ lib.concatMap (
          radio:
          map (
            network:
            add "/interface wifi" "${name}_${radio}_${network}" {
              name = "${radio}-${network}";
              master_interface = reference main.${radio};
              disabled = false;
              configuration.config = reference configuration.${network};
            }
          ) (lib.tail networks)
        ) radios
        ++ map (
          mac:
          add "/interface wifi access-list" "${name}_${safeName mac}" {
            # The provider takes upper case only.
            mac_address = lib.toUpper mac;
            action = "reject";
            comment = "Blocked — Managed by Terraform";
          }
        ) site.wifiBlocked
      );

  entries = lib.mapAttrs device appliances;

  quote = text: ''"${lib.replaceStrings [ "\\" "\"" "$" "?" ] [ "\\\\" "\\\"" "\\$" "\\?" ] text}"'';

  word = value: if value ? entry then value.entry.attrs.name else toString value;

  scriptValue =
    value:
    if value ? secret then
      "\$${quote value.secret}"
    else if builtins.isBool value then
      (if value then "yes" else "no")
    else if builtins.isInt value then
      toString value
    else if builtins.isList value then
      quote (lib.concatMapStringsSep "," word value)
    else
      quote (word value);

  kebab = builtins.replaceStrings [ "_" ] [ "-" ];

  # A block such as security = { config, passphrase } is security=<config> security.passphrase=<passphrase>.
  arguments =
    attrs:
    lib.concatStringsSep " " (
      lib.concatLists (
        lib.mapAttrsToList (
          key: value:
          if value == null || value == [ ] then
            [ ]
          else if builtins.isAttrs value && !(value ? entry || value ? secret) then
            [ "${kebab key}=${scriptValue value.config}" ]
            ++ lib.mapAttrsToList (inner: value: "${kebab key}.${kebab inner}=${scriptValue value}") (
              removeAttrs value [ "config" ]
            )
          else
            [ "${kebab key}=${scriptValue value}" ]
        ) attrs
      )
    );

  # A bridge filters VLANs only once its ports and VLANs are in place, so the script turns that on last.
  filtering = entry: entry.menu == "/interface bridge" && entry.attrs.vlan_filtering or false;

  # The property a row is found by, where the provider names it otherwise.
  property =
    key:
    {
      numbers = "name";
      factory_name = "default-name";
    }
    .${key} or (kebab key);

  command =
    entry:
    if entry ? key then
      "${entry.menu} set ${
        lib.optionalString (entry.key != null)
          "[find ${property entry.key}=${scriptValue entry.attrs.${entry.key}}] "
      }${arguments (removeAttrs entry.attrs (lib.optional (entry.key != null) entry.key))}"
    else
      "${entry.menu} add ${
        arguments (entry.attrs // lib.optionalAttrs (filtering entry) { vlan_filtering = false; })
      }";

  secretsOf =
    value:
    if builtins.isList value then
      lib.concatMap secretsOf value
    else if !builtins.isAttrs value || value ? entry then
      [ ]
    else if value ? secret then
      [ value.secret ]
    else
      lib.concatMap secretsOf (lib.attrValues value);

  secrets = lib.mapAttrs (
    _: entries: lib.sort lib.lessThan (lib.unique (secretsOf (map (entry: entry.attrs) entries)))
  ) entries;

  script =
    name: entries:
    let
      appliance = appliances.${name};
      model = site.models.${appliance.model};
      count = menu: things: "[:len [/interface ${menu} find]] < ${toString (lib.length things)}";
    in
    lib.concatLines (
      [ "# ${name}, a ${appliance.model}: its whole configuration, for a device with none." ]
      ++ map (
        secret:
        ":if ([:len \$${quote secret}] = 0) do={ :error ${quote "${name}: the variable ${secret} is not set"} }"
      ) secrets.${name}
      # Interfaces can appear after the script starts.
      ++ [
        "{ :local waited 0; :while ((${count "ethernet" model.ports})${
          lib.optionalString (model ? radios) " || (${count "wifi" model.radios})"
        }) do={ :if ($waited = 60) do={ :error ${quote "${name}: its interfaces did not appear"} }; :delay 1s; :set waited ($waited + 1) } }"
      ]
      ++ map command entries
      ++ map (
        entry: "/interface bridge set [find name=${scriptValue entry.attrs.name}] vlan-filtering=yes"
      ) (lib.filter filtering entries)
    );

  terraformValue =
    value:
    if builtins.isList value then
      map terraformValue value
    else if !builtins.isAttrs value then
      value
    else if value ? entry then
      "\${${resource value.entry.menu}.${value.entry.name}.name}"
    else if value ? secret then
      value.terraform
    else
      lib.mapAttrs (_: terraformValue) value;

  # Each resource as { name, value, entry }.
  managed = lib.concatLists (
    lib.mapAttrsToList (
      appliance: entries:
      map (entry: {
        inherit entry;
        inherit (entry) name;
        value = lib.filterAttrs (_: value: value != null) (terraformValue entry.attrs) // {
          provider = "routeros.${appliance}";
        };
      }) (lib.filter (entry: entry.name != null) entries)
    ) entries
  );

  fetched = lib.unique (
    lib.concatMap (
      appliance:
      [ admin.secret ]
      ++ map (network: site.wifi.${network}.secret) (
        lib.optionals (appliance.wifi != null) appliance.wifi
      )
    ) (lib.attrValues appliances)
  );
in
{
  # Each script expects the secrets secrets.<appliance> names as variables of those names, set before it runs: a line
  # :local "routeros-admin" "<password>" in front of it, with \ " $ ? escaped. Without them it changes nothing.
  scripts = lib.mapAttrs script entries;
  inherit secrets;

  terraform = {
    provider.routeros = lib.mapAttrsToList (name: _: {
      alias = name;
      hosturl = hosturl name;
      username = admin.user;
      password = (secret admin.secret).terraform;
      insecure = true;
    }) appliances;

    resource =
      lib.mapAttrs (_: lib.listToAttrs) (lib.groupBy (item: resource item.entry.menu) managed)
      // lib.optionalAttrs (site.router.appliance != null) {
        # Terraform adds rules in no particular order; this puts the router's firewall in the script's.
        routeros_move_items.${site.router.appliance} = {
          provider = "routeros.${site.router.appliance}";
          resource_path = "/ip/firewall/filter";
          sequence = map (entry: "\${routeros_ip_firewall_filter.${entry.name}.id}") (
            lib.filter (entry: entry.menu == "/ip firewall filter") entries.${site.router.appliance}
          );
        };
      }
      // lib.optionalAttrs (exporter != null) {
        random_password.routeros_exporter = {
          length = 32;
          special = false;
        };
        terraform_data.routeros_exporter_password = {
          input = "\${random_password.routeros_exporter.result}";
          # Off the command line, which other local processes can read.
          provisioner.local-exec = {
            environment.EXPORTER_PASSWORD = "\${sensitive(self.input)}";
            command = ''
              printf '%s\n' "$EXPORTER_PASSWORD" | ${exporter.store}
            '';
          };
        };
      };

    # The provider cannot find a radio by itself; Terraform adopts each by import.
    import = map (item: {
      to = "routeros_wifi.${item.name}";
      id = item.entry.attrs.name;
      inherit (item.value) provider;
    }) (lib.filter (item: item.entry.menu == "/interface wifi" && item.entry ? key) managed);

    data.external = lib.genAttrs fetched (name: {
      program = fetch ++ [ name ];
    });
  };
}
