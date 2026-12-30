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

  # A name as Terraform takes one: letters, digits, underscores and hyphens, starting with a letter or an underscore.
  # The site's names are free: an SSID has spaces, a secret a directory, an appliance a digit in front.
  terraformName =
    name:
    let
      spelled = lib.stringAsChars (
        character: if builtins.match "[A-Za-z0-9_-]" character == null then "_" else character
      ) name;
    in
    if builtins.match "[A-Za-z_].*" spelled == null then "_${spelled}" else spelled;

  # The things by their Terraform names, each found with nameOf. Terraform keeps one thing under a name, so two under
  # one are an error, which shows each with shown.
  byTerraformName =
    what: nameOf: shown: things:
    lib.mapAttrs (
      name: same:
      lib.throwIf (lib.length same > 1) "demarc.lib.routeros: the ${what} ${
        lib.concatMapStringsSep " and " shown same
      } would both be ${name} in Terraform; rename one of them in the site" (lib.head same)
    ) (lib.groupBy (thing: terraformName (nameOf thing)) things);

  # Where Terraform has a secret from: data.external.<secret>, which runs the fetch command.
  fetchedSecret = name: "\${sensitive(data.external.${terraformName name}.result.secret)}";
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
      "\${${resourceType.${value.reference.menu}}.${terraformName value.reference.key}.name}"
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
  providerOf = appliance: "routeros.${terraformName appliance}";
  resourceOf =
    { appliance, entry }:
    lib.filterAttrs (_: value: value != null) (terraformValue entry.values)
    // {
      provider = providerOf appliance;
    };
in
{
  provider.routeros = lib.mapAttrsToList (alias: name: {
    inherit alias;
    hosturl = hosturl name;
    username = admin.user;
    password = fetchedSecret admin.secret;
    insecure = true;
  }) (byTerraformName "appliances" lib.id builtins.toJSON (lib.attrNames site.appliances));

  resource =
    lib.mapAttrs (
      type: same:
      lib.mapAttrs (_: resourceOf) (
        byTerraformName "${type} entries" (item: item.entry.key) (
          item: "${item.entry.key} ${builtins.toJSON (resourceOf item)}"
        ) same
      )
    ) (lib.groupBy (item: resourceType.${item.entry.menu}) managed)
    // lib.optionalAttrs (site.router.appliance != null) {
      # Terraform adds rules in no particular order; this puts the router's firewall in the script's.
      routeros_move_items.${terraformName site.router.appliance} = {
        provider = providerOf site.router.appliance;
        resource_path = "/ip/firewall/filter";
        sequence = map (entry: "\${routeros_ip_firewall_filter.${terraformName entry.key}.id}") (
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
      to = "routeros_wifi.${terraformName entry.key}";
      id = entry.values.name;
      provider = providerOf appliance;
    }
  ) (lib.filter ({ entry, ... }: entry.menu == "/interface wifi" && entry.find != null) managed);

  # The fetch command is given the secret's own name, whatever Terraform calls it.
  data.external = lib.mapAttrs (_: secret: { program = fetch ++ [ secret ]; }) (
    byTerraformName "secrets" lib.id builtins.toJSON fetchedSecrets
  );
}
