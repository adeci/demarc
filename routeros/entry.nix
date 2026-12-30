# What a MikroTik is configured with is a list of entries, in the order a blank device takes them. The files named
# after a kind of device make the entries; script.nix and terraform.nix each render the same list.
#
# An entry is a row of a RouterOS menu, or the settings of a menu that has no rows:
#
#   {
#     menu = "/ip service";
#     key = "gate_ssh";
#     find = [ "numbers" ];
#     values = {
#       numbers = "ssh";
#       port = 22;
#     };
#   }
#
#   menu    The RouterOS menu, as its command line names it.
#   key     The entry's name as a Terraform resource, which a reference to the entry goes by; terraform.nix spells
#           it as Terraform takes a name. null leaves the entry to the script: Terraform does not manage it.
#   find    null for an entry a blank device lacks, which the script adds. Otherwise the device has it already and
#           the script sets it: find lists the values its row is found by, and is [ ] in a menu without rows.
#   values  Its settings, named and typed as terraform-provider-routeros takes them; script.nix turns each into
#           RouterOS's own. null leaves a setting alone.
#
# Beside strings, numbers, booleans and lists of them, a value can be:
#
#   referenceTo entry    the name of another entry, which comes earlier in the list;
#   secretNamed name     a secret, which neither output holds: the script expects it in a variable of that name,
#                        Terraform reads it through the fetch command;
#   { config = ...; }    a block of the provider's, such as a radio's security: the profile the settings come from
#                        as config, beside the settings that overrule the profile's.
{
  addEntry = menu: key: values: {
    inherit menu key values;
    find = null;
  };

  setEntry = menu: key: find: values: {
    inherit
      menu
      key
      find
      values
      ;
  };

  referenceTo = entry: { reference = entry; };

  secretNamed = name: { secret = name; };

  # A port, host or address as part of a key: sfp-sfpplus1 is sfp_sfpplus1.
  keyPart = builtins.replaceStrings [ "." "-" ":" ] [ "_" "_" "_" ];
}
