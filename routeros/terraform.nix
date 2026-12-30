# Every appliance's entries as Terraform JSON for terraform-provider-routeros: a provider for each appliance, a
# resource for each entry that has a key, and each secret as a data source.
{
  lib,
  site,
  admin,
  exporter,
  hosturl,
  fetch,
}:
let
  # The provider's resource for each menu whose entries Terraform manages.
  resourceType = {
    "/interface bridge" = "routeros_interface_bridge";
    "/interface bridge port" = "routeros_interface_bridge_port";
    "/interface bridge vlan" = "routeros_interface_bridge_vlan";
    "/interface ethernet" = "routeros_interface_ethernet";
    "/interface list" = "routeros_interface_list";
    "/interface list member" = "routeros_interface_list_member";
    "/interface vlan" = "routeros_interface_vlan";
    "/interface wifi" = "routeros_wifi";
    "/interface wifi access-list" = "routeros_wifi_access_list";
    "/interface wifi configuration" = "routeros_wifi_configuration";
    "/interface wifi datapath" = "routeros_wifi_datapath";
    "/interface wifi security" = "routeros_wifi_security";
    "/ip address" = "routeros_ip_address";
    "/ip dhcp-client" = "routeros_ip_dhcp_client";
    "/ip dhcp-server" = "routeros_ip_dhcp_server";
    "/ip dhcp-server lease" = "routeros_ip_dhcp_server_lease";
    "/ip dhcp-server network" = "routeros_ip_dhcp_server_network";
    "/ip dns" = "routeros_ip_dns";
    "/ip dns static" = "routeros_ip_dns_record";
    "/ip firewall filter" = "routeros_ip_firewall_filter";
    "/ip firewall nat" = "routeros_ip_firewall_nat";
    "/ip neighbor discovery-settings" = "routeros_ip_neighbor_discovery_settings";
    "/ip pool" = "routeros_ip_pool";
    "/ip service" = "routeros_ip_service";
    "/ipv6 settings" = "routeros_ipv6_settings";
    "/system clock" = "routeros_system_clock";
    "/system identity" = "routeros_system_identity";
    "/system ntp client" = "routeros_system_ntp_client";
    "/system ntp server" = "routeros_system_ntp_server";
    "/tool bandwidth-server" = "routeros_tool_bandwidth_server";
    "/tool mac-server" = "routeros_tool_mac_server";
    "/tool mac-server mac-winbox" = "routeros_tool_mac_server_winbox";
    "/tool mac-server ping" = "routeros_tool_mac_server_ping";
    "/user" = "routeros_system_user";
    "/user group" = "routeros_system_user_group";
  };

  # Where Terraform has a secret from: data.external.<secret>, which runs the fetch command.
  fetchedSecret = name: "\${sensitive(data.external.${name}.result.secret)}";
  fetchedSecrets = lib.unique (
    lib.concatMap (
      appliance:
      [ admin.secret ]
      ++ map (network: site.wifi.${network}.secret) (
        lib.optionals (appliance.wifi != null) appliance.wifi
      )
    ) (lib.attrValues site.appliances)
  );

  terraformValue =
    value:
    if builtins.isList value then
      map terraformValue value
    else if !builtins.isAttrs value then
      value
    else if value ? reference then
      "\${${resourceType.${value.reference.menu}}.${value.reference.key}.name}"
    else if value ? secret then
      value.terraform or (fetchedSecret value.secret)
    else
      lib.mapAttrs (_: terraformValue) value;
in
# Each appliance's entries, by the appliance's name.
entriesOf:
let
  # The entries Terraform manages, each with the appliance it is on.
  managed = lib.concatLists (
    lib.mapAttrsToList (
      appliance: entries:
      map (entry: { inherit appliance entry; }) (lib.filter (entry: entry.key != null) entries)
    ) entriesOf
  );
  providerOf = appliance: "routeros.${appliance}";
  resourceOf =
    { appliance, entry }:
    lib.nameValuePair entry.key (
      lib.filterAttrs (_: value: value != null) (terraformValue entry.values)
      // {
        provider = providerOf appliance;
      }
    );
in
{
  provider.routeros = lib.mapAttrsToList (name: _: {
    alias = name;
    hosturl = hosturl name;
    username = admin.user;
    password = fetchedSecret admin.secret;
    insecure = true;
  }) site.appliances;

  resource =
    lib.mapAttrs (_: same: lib.listToAttrs (map resourceOf same)) (
      lib.groupBy (item: resourceType.${item.entry.menu}) managed
    )
    // lib.optionalAttrs (site.router.appliance != null) {
      # Terraform adds rules in no particular order; this puts the router's firewall in the script's.
      routeros_move_items.${site.router.appliance} = {
        provider = providerOf site.router.appliance;
        resource_path = "/ip/firewall/filter";
        sequence = map (entry: "\${routeros_ip_firewall_filter.${entry.key}.id}") (
          lib.filter (entry: entry.menu == "/ip firewall filter") entriesOf.${site.router.appliance}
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
  import = map (
    { appliance, entry }:
    {
      to = "routeros_wifi.${entry.key}";
      id = entry.values.name;
      provider = providerOf appliance;
    }
  ) (lib.filter ({ entry, ... }: entry.menu == "/interface wifi" && entry.find != null) managed);

  data.external = lib.genAttrs fetchedSecrets (name: {
    program = fetch ++ [ name ];
  });
}
