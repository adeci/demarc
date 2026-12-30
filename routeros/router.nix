# The router, as nixos/router configures one, but for what README.md says RouterOS cannot do: a gateway in every
# network, DHCP with the site's reservations, DNS with the site's names, time, the firewall and the uplinks.
{ lib, site }:
let
  inherit (import ./entry.nix)
    addEntry
    setEntry
    referenceTo
    keyPart
    ;
  inherit (import ./interfaces.nix { inherit site; }) vlanId gatewayInterface;
  switch = import ./switch.nix { inherit lib site; };
  firewall = import ./firewall.nix { inherit lib site; };
  inherit (site.lan) vlans domain hosts;
in
name:
let
  appliance = site.appliances.${name};
  inherit (appliance) ports;
  vlanNames = lib.attrNames vlans;
  vlansWithId = lib.filter (vlan: vlanId vlan != null) vlanNames;
  portsInUse = lib.filter (
    port: ports.${port}.carries.untagged != null || ports.${port}.carries.tagged != [ ]
  ) site.models.${appliance.model}.ports;
  # A port that carries only a network without an id is a port of that network's own bridge.
  isOnOwnBridge =
    port: ports.${port}.carries.tagged == [ ] && vlanId ports.${port}.carries.untagged == null;

  dhcpPool = lib.genAttrs vlanNames (
    vlan:
    addEntry "/ip pool" "${name}_${vlan}" {
      name = vlan;
      ranges = [ "${vlans.${vlan}.dhcpPool.start}-${vlans.${vlan}.dhcpPool.end}" ];
    }
  );
  dhcpServer = lib.genAttrs vlanNames (
    vlan:
    addEntry "/ip dhcp-server" "${name}_${vlan}" {
      name = vlan;
      interface = referenceTo (gatewayInterface name vlan);
      address_pool = referenceTo dhcpPool.${vlan};
    }
  );
  reservedHosts = lib.filterAttrs (
    host: settings: host != name && (settings.mac != null || settings.clientId != null)
  ) hosts;
  # The address of each name the site adds to the domain's own.
  extraNames = lib.mapAttrs' (
    _: record:
    lib.nameValuePair record.host (
      if record.lan != null then hosts.${record.lan}.ip else site.machines.${record.tailnet}.tailnet
    )
  ) site.lan.dns;
in
map (gatewayInterface name) (lib.filter (vlan: vlanId vlan == null) vlanNames)
++ map (
  port:
  addEntry "/interface bridge port" "${name}_${keyPart port}" {
    bridge = referenceTo (gatewayInterface name ports.${port}.carries.untagged);
    interface = port;
    comment = ports.${port}.label;
  }
) (lib.filter isOnOwnBridge portsInUse)
++ lib.optionals (vlansWithId != [ ]) (
  switch name (lib.filter (port: !isOnOwnBridge port) portsInUse)
)
++ map (gatewayInterface name) vlansWithId
++ lib.mapAttrsToList (
  vlan: settings:
  addEntry "/ip address" "${name}_${vlan}" {
    address = "${settings.gateway}/${lib.last (lib.splitString "/" settings.cidr)}";
    interface = referenceTo (gatewayInterface name vlan);
  }
) vlans
++ lib.concatMap (vlan: [
  dhcpPool.${vlan}
  dhcpServer.${vlan}
  (addEntry "/ip dhcp-server network" "${name}_${vlan}" {
    address = vlans.${vlan}.cidr;
    inherit (vlans.${vlan}) gateway;
    dns_server = [ vlans.${vlan}.gateway ];
    inherit domain;
  })
]) vlanNames
# A reservation by client id matches whatever MAC asks; the provider wants one all the same.
++ lib.mapAttrsToList (
  host: settings:
  addEntry "/ip dhcp-server lease" "${name}_${keyPart host}" {
    address = settings.ip;
    mac_address = if settings.mac == null then "00:00:00:00:00:00" else lib.toUpper settings.mac;
    client_id = settings.clientId;
    server = referenceTo dhcpServer.${settings.vlan};
    comment = host;
  }
) reservedHosts
++ [ (setEntry "/ip dns" name [ ] { allow_remote_requests = true; }) ]
# Static NXDOMAIN entries overrule every other entry of their domain, so the unpublished hosts are refused one by
# one and other names in the domain go upstream.
++ lib.mapAttrsToList (
  host: settings:
  addEntry "/ip dns static" "${name}_${keyPart host}_${keyPart domain}" {
    name = "${host}.${domain}";
    type = if settings.publishDns then "A" else "NXDOMAIN";
    address = if settings.publishDns then settings.ip else null;
  }
) hosts
# By a pattern, which unlike a name answers no reverse lookups.
++ lib.mapAttrsToList (
  host: address:
  addEntry "/ip dns static" "${name}_${keyPart host}" {
    regexp = "^${lib.escapeRegex host}$";
    type = "A";
    inherit address;
  }
) extraNames
++ lib.optional (lib.any (vlan: vlan.ntp) (lib.attrValues vlans)) (
  setEntry "/system ntp server" name [ ] { enabled = true; }
)
++ firewall name
# Each uplink's default route weighs its priority and lapses while its gateway stops answering pings.
++ lib.mapAttrsToList (
  uplink: settings:
  addEntry "/ip dhcp-client" "${name}_${uplink}" {
    interface = settings.port;
    default_route_distance = settings.priority;
    check_gateway = "ping";
    disabled = false;
    comment = uplink;
  }
) site.router.uplinks
