# The interfaces more than one kind of device refers to, each as the entry that makes it.
{ site }:
let
  inherit (import ./entry.nix) addEntry referenceTo;
  inherit (site.lan) vlans;
in
rec {
  # A VLAN's id: null for a network without one, and for no VLAN.
  vlanId = vlan: if vlan == null then null else vlans.${vlan}.id;

  # The one bridge of an appliance that filters VLANs.
  filteringBridge =
    name:
    addEntry "/interface bridge" name {
      name = "bridge";
      vlan_filtering = true;
    };

  # The router's interface in a network, which holds the network's gateway address: a VLAN interface of the filtering
  # bridge for a network with an id, a bridge of its own for one without.
  gatewayInterface =
    name: vlan:
    if vlanId vlan == null then
      addEntry "/interface bridge" "${name}_${vlan}" { name = vlans.${vlan}.interface; }
    else
      addEntry "/interface vlan" "${name}_${vlan}" {
        name = vlans.${vlan}.interface;
        interface = referenceTo (filteringBridge name);
        vlan_id = vlanId vlan;
      };
}
