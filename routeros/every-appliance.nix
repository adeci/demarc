# What every MikroTik gets, whatever kind of device it is: its name, its accounts, how it is managed, the services it
# closes and the power its ports give.
{
  lib,
  site,
  admin,
  exporter,
}:
let
  inherit (import ./entry.nix)
    addEntry
    setEntry
    referenceTo
    secretNamed
    keyPart
    ;
in
name:
let
  appliance = site.appliances.${name};
  isRouter = name == site.router.appliance;
  managementVlan = site.lan.vlans.${appliance.lan.vlan};
  # The router is managed from the admin networks, any other appliance from its management VLAN.
  managedFrom =
    if isRouter then
      lib.concatMapStringsSep "," (vlan: vlan.cidr) (
        lib.filter (vlan: vlan.admin) (lib.attrValues site.lan.vlans)
      )
    else
      managementVlan.cidr;
  # A blank device has one account: admin, with full rights and no password. A site that names its account otherwise
  # has it added, and admin disabled under the same password, so that no account is left without one.
  adminAccount =
    if admin.user == "admin" then
      [
        (setEntry "/user" null [ "name" ] {
          name = "admin";
          password = secretNamed admin.secret;
        })
      ]
    else
      [
        (addEntry "/user" null {
          name = admin.user;
          group = "full";
          password = secretNamed admin.secret;
        })
        (setEntry "/user" null [ "name" ] {
          name = "admin";
          password = secretNamed admin.secret;
          disabled = true;
        })
      ];
  clientIdOption = addEntry "/ip dhcp-client option" null {
    name = "clientid_name";
    code = 61;
    value = "0x${lib.replaceStrings [ ":" ] [ "" ] appliance.lan.clientId}";
  };
  exporterGroup = addEntry "/user group" "${name}_${exporter.user}" {
    name = exporter.user;
    policy = [
      "api"
      "read"
    ];
    comment = "Prometheus read-only API — Managed by Terraform";
  };
in
lib.throwIf (!isRouter && appliance.managementPort == null)
  "demarc.lib.routeros: ${name} has no managementPort; an appliance managed through its bridge is not supported yet"
  (
    [ (setEntry "/system identity" name [ ] { inherit name; }) ]
    # Management first. Terraform logs in through the account and the DHCP client, so it leaves them alone.
    ++ adminAccount
    ++ lib.optionals (!isRouter) [
      clientIdOption
      (addEntry "/ip dhcp-client" null {
        interface = appliance.managementPort;
        dhcp_options = [
          "hostname"
          (referenceTo clientIdOption)
        ];
        disabled = false;
      })
    ]
    ++ [
      (setEntry "/ip service" "${name}_ssh" [ "numbers" ] {
        numbers = "ssh";
        port = 22;
        address = managedFrom;
      })
      (setEntry "/ip service" "${name}_api" [ "numbers" ] {
        numbers = "api";
        port = 8728;
        address = managedFrom;
      })
      # Autodetection asks MikroTik's cloud, which a management VLAN need not reach.
      (setEntry "/system clock" name [ ] { time_zone_autodetect = false; })
      (setEntry "/system ntp client" name [ ] {
        enabled = true;
        servers = if isRouter then [ "pool.ntp.org" ] else [ managementVlan.gateway ];
      })
      # The device passes its clients' IPv6 without needing its own.
      (setEntry "/ipv6 settings" name [ ] { disable_ipv6 = true; })
    ]
    ++ lib.optionals (exporter != null) [
      exporterGroup
      (addEntry "/user" "${name}_${exporter.user}" {
        name = exporter.user;
        group = referenceTo exporterGroup;
        # Terraform generates the password; the script takes it from the secret Terraform stored it as.
        password = secretNamed exporter.secret // {
          terraform = "\${random_password.routeros_exporter.result}";
        };
        address = if isRouter then managedFrom else "${managementVlan.gateway}/32";
        disabled = false;
        comment = "Prometheus read-only API — Managed by Terraform";
      })
    ]
    ++
      lib.mapAttrsToList
        (
          service: port:
          setEntry "/ip service" "${name}_disable_${keyPart service}" [ "numbers" ] {
            numbers = service;
            inherit port;
            disabled = true;
          }
        )
        {
          api-ssl = 8729;
          ftp = 21;
          telnet = 23;
          winbox = 8291;
          www = 80;
        }
    ++ [
      (setEntry "/tool mac-server" name [ ] { allowed_interface_list = "none"; })
      (setEntry "/tool mac-server mac-winbox" name [ ] { allowed_interface_list = "none"; })
      (setEntry "/tool mac-server ping" name [ ] { enabled = false; })
      (setEntry "/tool bandwidth-server" name [ ] { enabled = false; })
      (setEntry "/ip neighbor discovery-settings" name [ ] { discover_interface_list = "none"; })
    ]
    ++ lib.mapAttrsToList (
      port: settings:
      setEntry "/interface ethernet" "${name}_${keyPart port}" [ "factory_name" ] {
        factory_name = port;
        name = port;
        poe_out = settings.poe;
      }
    ) (lib.filterAttrs (_: settings: settings.poe != null) appliance.ports)
  )
