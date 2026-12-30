# The site's MikroTik router, switches and access points, as RouterOS scripts for blank devices and as Terraform JSON
# for terraform-provider-routeros. Both are rendered from one list of entries for each appliance; entry.nix says what
# an entry is.
{ lib }:
{
  # The site, as demarc.lib.evalSite returns it.
  site,
  # The account Terraform logs in with, and the secret holding its password. The scripts give admin, the one account
  # of a blank device, that password; under another name they add the account with full rights and disable admin.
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
  everyAppliance = import ./every-appliance.nix {
    inherit
      lib
      site
      admin
      exporter
      ;
  };
  router = import ./router.nix { inherit lib site; };
  switch = import ./switch.nix { inherit lib site; };
  accessPoint = import ./access-point.nix { inherit lib site country; };
  inherit (import ./script.nix { inherit lib site; }) scriptOf secretsOf;
  terraformOf = import ./terraform.nix {
    inherit
      lib
      site
      admin
      exporter
      hosturl
      fetch
      ;
  };

  # Each appliance's entries: what every appliance gets, then what its kind of device does.
  entries = lib.mapAttrs (
    name: appliance:
    everyAppliance name
    ++ (
      if name == site.router.appliance then
        router name ++ lib.optionals (appliance.wifi != null) (accessPoint name)
      else if appliance.wifi != null then
        accessPoint name
      else
        # A switch bridges every port but the one it is managed through.
        switch name (lib.remove appliance.managementPort site.models.${appliance.model}.ports)
    )
  ) site.appliances;
in
{
  # Each script expects the secrets secrets.<appliance> names as variables of those names, set before it runs: a line
  # :local "routeros-admin" "<password>" in front of it, with \ " $ ? escaped. Without them it changes nothing.
  scripts = lib.mapAttrs scriptOf entries;
  secrets = lib.mapAttrs (_: secretsOf) entries;

  terraform = terraformOf entries;
}
