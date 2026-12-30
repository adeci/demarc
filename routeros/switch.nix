# A switch: one bridge that filters VLANs, over the ports it is given. The router bridges its tagged networks the same
# way, over the ports that carry them.
{ lib, site }:
let
  inherit (import ./entry.nix) addEntry referenceTo keyPart;
  inherit (import ./interfaces.nix { inherit site; }) vlanId filteringBridge;
in
name: bridgedPorts:
let
  appliance = site.appliances.${name};
  inherit (appliance) managementPort ports;
  bridge = filteringBridge name;
  # The management port stays out of the bridge. The VLANs it carries tagged join the bridge through VLAN interfaces
  # of it.
  uplinkVlans = lib.optionals (managementPort != null) (
    lib.filter (vlan: vlanId vlan != null) ports.${managementPort}.carries.tagged
  );
  uplinkInterface = lib.genAttrs uplinkVlans (
    vlan:
    addEntry "/interface vlan" "${name}_uplink_${vlan}" {
      name = "${managementPort}-v${toString (vlanId vlan)}";
      interface = managementPort;
      vlan_id = vlanId vlan;
    }
  );
  bridgePort =
    key: values:
    addEntry "/interface bridge port" "${name}_${key}" (
      {
        bridge = referenceTo bridge;
        ingress_filtering = true;
      }
      // values
    );
in
[ bridge ]
++ map (vlan: uplinkInterface.${vlan}) uplinkVlans
++ map (
  port:
  bridgePort (keyPart port) {
    interface = port;
    pvid = vlanId ports.${port}.carries.untagged;
    frame_types =
      if ports.${port}.carries.tagged == [ ] then
        "admit-only-untagged-and-priority-tagged"
      else if ports.${port}.carries.untagged == null then
        "admit-only-vlan-tagged"
      else
        "admit-all";
    comment = ports.${port}.label;
  }
) bridgedPorts
++ map (
  vlan:
  bridgePort "uplink_${vlan}" {
    interface = referenceTo uplinkInterface.${vlan};
    pvid = vlanId vlan;
    frame_types = "admit-only-untagged-and-priority-tagged";
  }
) uplinkVlans
++ map (
  vlan:
  addEntry "/interface bridge vlan" "${name}_${vlan}" {
    bridge = referenceTo bridge;
    vlan_ids = [ (vlanId vlan) ];
    tagged = [ "bridge" ] ++ lib.filter (port: lib.elem vlan ports.${port}.carries.tagged) bridgedPorts;
    untagged =
      lib.filter (port: ports.${port}.carries.untagged == vlan) bridgedPorts
      ++ lib.optional (lib.elem vlan uplinkVlans) (referenceTo uplinkInterface.${vlan});
  }
) (lib.filter (vlan: vlanId vlan != null) appliance.vlans)
