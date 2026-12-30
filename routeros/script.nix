# An appliance's entries as a RouterOS script: a command for each entry in order, for a device with no configuration.
{ lib, site }:
let
  quoted = text: ''"${lib.replaceStrings [ "\\" "\"" "$" "?" ] [ "\\\\" "\\\"" "\\$" "\\?" ] text}"'';

  # A reference is the name the entry it refers to has on the device.
  plainText = value: if value ? reference then value.reference.values.name else toString value;

  scriptValue =
    value:
    if value ? secret then
      "\$${quoted value.secret}"
    else if builtins.isBool value then
      (if value then "yes" else "no")
    else if builtins.isInt value then
      toString value
    else if builtins.isList value then
      quoted (lib.concatMapStringsSep "," plainText value)
    else
      quoted (plainText value);

  # The provider's vlan_ids is RouterOS's vlan-ids.
  kebabCase = builtins.replaceStrings [ "_" ] [ "-" ];

  # A block such as security = { config, passphrase } is security=<config> security.passphrase=<passphrase>.
  scriptArguments =
    values:
    lib.concatStringsSep " " (
      lib.concatLists (
        lib.mapAttrsToList (
          name: value:
          if value == null || value == [ ] then
            [ ]
          else if builtins.isAttrs value && !(value ? reference || value ? secret) then
            [ "${kebabCase name}=${scriptValue value.config}" ]
            ++ lib.mapAttrsToList (inner: value: "${kebabCase name}.${kebabCase inner}=${scriptValue value}") (
              removeAttrs value [ "config" ]
            )
          else
            [ "${kebabCase name}=${scriptValue value}" ]
        ) values
      )
    );

  # The property RouterOS finds a row by, where the provider names the value otherwise.
  rowProperty =
    name:
    {
      numbers = "name";
      factory_name = "default-name";
    }
    .${name} or (kebabCase name);

  # A bridge filters VLANs only once its ports and VLANs are in place, so the script turns that on last.
  filtersVlans = entry: entry.menu == "/interface bridge" && entry.values.vlan_filtering or false;

  scriptCommand =
    entry:
    if entry.find == null then
      "${entry.menu} add ${
        scriptArguments (entry.values // lib.optionalAttrs (filtersVlans entry) { vlan_filtering = false; })
      }"
    else
      "${entry.menu} set ${
        lib.optionalString (entry.find != [ ])
          "[find ${
            lib.concatMapStringsSep " " (
              name: "${rowProperty name}=${scriptValue entry.values.${name}}"
            ) entry.find
          }] "
      }${scriptArguments (removeAttrs entry.values entry.find)}";

  secretsIn =
    value:
    if builtins.isList value then
      lib.concatMap secretsIn value
    else if !builtins.isAttrs value || value ? reference then
      [ ]
    else if value ? secret then
      [ value.secret ]
    else
      lib.concatMap secretsIn (lib.attrValues value);
in
rec {
  # The names of the secrets the entries hold, sorted.
  secretsOf =
    entries: lib.sort lib.lessThan (lib.unique (secretsIn (map (entry: entry.values) entries)));

  # The script of the appliance called name. It expects each of secretsOf entries as a variable of that name, and
  # changes nothing without them.
  scriptOf =
    name: entries:
    let
      appliance = site.appliances.${name};
      model = site.models.${appliance.model};
      fewerThan =
        menu: interfaces: "[:len [/interface ${menu} find]] < ${toString (lib.length interfaces)}";
    in
    lib.concatLines (
      [ "# ${name}, a ${appliance.model}: its whole configuration, for a device with none." ]
      ++ map (
        secret:
        ":if ([:len \$${quoted secret}] = 0) do={ :error ${quoted "${name}: the variable ${secret} is not set"} }"
      ) (secretsOf entries)
      # Interfaces can appear after the script starts.
      ++ [
        "{ :local waited 0; :while ((${fewerThan "ethernet" model.ports})${
          lib.optionalString (model ? radios) " || (${fewerThan "wifi" model.radios})"
        }) do={ :if ($waited = 60) do={ :error ${quoted "${name}: its interfaces did not appear"} }; :delay 1s; :set waited ($waited + 1) } }"
      ]
      ++ map scriptCommand entries
      ++ map (
        entry: "/interface bridge set [find name=${scriptValue entry.values.name}] vlan-filtering=yes"
      ) (lib.filter filtersVlans entries)
    );
}
