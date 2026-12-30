# An access point: every Wi-Fi network the appliance broadcasts, on each of its radios. On its own it bridges each
# network to the VLAN its management port carries tagged; on the router the radios join the router's bridges.
{
  lib,
  site,
  country,
}:
let
  inherit (import ./entry.nix)
    addEntry
    setEntry
    referenceTo
    secretNamed
    keyPart
    ;
  inherit (import ./interfaces.nix { inherit site; }) vlanId filteringBridge gatewayInterface;
  # wpa2-wpa3 is [ "wpa2-psk" "wpa3-psk" ].
  authenticationTypes = security: map (version: "${version}-psk") (lib.splitString "-" security);
in
name:
let
  appliance = site.appliances.${name};
  isRouter = name == site.router.appliance;
  wifiNames = appliance.wifi;
  firstWifi = lib.head wifiNames;
  radios = site.models.${appliance.model}.radios or [ ];
  # Away from the router each Wi-Fi VLAN is tagged on the management port and has a bridge of its own.
  wifiVlans = lib.optionals (!isRouter) (
    lib.unique (map (network: site.wifi.${network}.vlan) wifiNames)
  );
  vlanBridge = lib.genAttrs wifiVlans (
    vlan: addEntry "/interface bridge" "${name}_${vlan}" { name = "bridge-${vlan}"; }
  );
  vlanInterface = lib.genAttrs wifiVlans (
    vlan:
    addEntry "/interface vlan" "${name}_${vlan}" {
      name = "vlan${toString (vlanId vlan)}";
      interface = appliance.managementPort;
      vlan_id = vlanId vlan;
    }
  );

  # A profile of one menu for each network, by the network's name.
  profileOfEachWifi =
    menu: valuesOf:
    lib.genAttrs wifiNames (
      network: addEntry menu "${name}_${network}" ({ name = "${name}-${network}"; } // valuesOf network)
    );
  securityProfile = profileOfEachWifi "/interface wifi security" (network: {
    authentication_types = authenticationTypes site.wifi.${network}.security;
    passphrase = secretNamed site.wifi.${network}.secret;
  });
  # On the router the radios join the bridge holding each network's gateway, tagging what it takes tagged.
  datapathProfile = profileOfEachWifi "/interface wifi datapath" (
    network:
    let
      inherit (site.wifi.${network}) vlan;
    in
    if !isRouter then
      { bridge = referenceTo vlanBridge.${vlan}; }
    else if vlanId vlan == null then
      { bridge = referenceTo (gatewayInterface name vlan); }
    else
      {
        bridge = referenceTo (filteringBridge name);
        vlan_id = vlanId vlan;
      }
  );
  configurationProfile = profileOfEachWifi "/interface wifi configuration" (network: {
    inherit (site.wifi.${network}) ssid;
    inherit country;
    mode = "ap";
    security.config = referenceTo securityProfile.${network};
    datapath.config = referenceTo datapathProfile.${network};
    hide_ssid = site.wifi.${network}.hidden;
  });
  # The first network is on each radio's own interface, the others on virtual interfaces of it.
  radioInterface = lib.genAttrs radios (
    radio:
    setEntry "/interface wifi" "${name}_${radio}" [ "name" ] {
      name = radio;
      disabled = false;
      configuration.config = referenceTo configurationProfile.${firstWifi};
      security = {
        config = referenceTo securityProfile.${firstWifi};
        authentication_types = lib.concatStringsSep "," (
          authenticationTypes site.wifi.${firstWifi}.security
        );
        passphrase = secretNamed site.wifi.${firstWifi}.secret;
      };
      datapath.config = referenceTo datapathProfile.${firstWifi};
    }
  );
in
lib.throwIf (lib.any (vlan: vlan == appliance.lan.vlan || vlanId vlan == null) wifiVlans)
  "demarc.lib.routeros: ${name} broadcasts a network its management port does not carry tagged; that is not supported yet"
  (
    lib.concatMap (vlan: [
      vlanBridge.${vlan}
      vlanInterface.${vlan}
      (addEntry "/interface bridge port" "${name}_${vlan}" {
        bridge = referenceTo vlanBridge.${vlan};
        interface = referenceTo vlanInterface.${vlan};
      })
    ]) wifiVlans
    ++ lib.concatMap (network: [
      securityProfile.${network}
      datapathProfile.${network}
      configurationProfile.${network}
    ]) wifiNames
    ++ map (radio: radioInterface.${radio}) radios
    ++ lib.concatMap (
      radio:
      map (
        network:
        addEntry "/interface wifi" "${name}_${radio}_${network}" {
          name = "${radio}-${network}";
          master_interface = referenceTo radioInterface.${radio};
          disabled = false;
          configuration.config = referenceTo configurationProfile.${network};
        }
      ) (lib.tail wifiNames)
    ) radios
    ++ map (
      mac:
      addEntry "/interface wifi access-list" "${name}_${keyPart mac}" {
        # The provider takes upper case only.
        mac_address = lib.toUpper mac;
        action = "reject";
        comment = "Blocked — Managed by Terraform";
      }
    ) site.wifiBlocked
  )
