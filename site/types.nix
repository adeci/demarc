# The types the site's fields share: addresses written as text, and the names of what the site declares.
{ lib, site }:
let
  net = import ../lib/net.nix { inherit lib; };
  port = lib.types.ints.between 1 65535;

  text = description: check: lib.types.addCheck lib.types.str check // { inherit description; };
  matches = pattern: value: builtins.match pattern value != null;

  # One of the names given; the error for any other lists them.
  oneOf =
    what: names:
    lib.types.enum names
    // {
      description =
        what + lib.optionalString (names != [ ]) ", one of ${lib.concatStringsSep ", " names}";
    };
in
{
  ipv4 = text "IPv4 address" net.isAddress;
  cidr = text "IPv4 subnet like 10.20.0.0/24" net.isBlock;
  mac = text "MAC address like 00:11:22:aa:bb:cc" (matches "([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}");
  clientId = text "DHCP client id, written as hex bytes like ff:00:1a" (
    matches "[0-9a-fA-F]{2}(:[0-9a-fA-F]{2})*"
  );
  cableEnd = text "cable end, written <name> or <name>:<port>" (end: net.parseCableEnd end != null);

  # The two options of a set that names TCP and UDP ports; `what` ends the sentence "The TCP ports ...".
  ports = what: {
    tcp = lib.mkOption {
      type = lib.types.listOf port;
      default = [ ];
      description = "The TCP ports ${what}.";
    };
    udp = lib.mkOption {
      type = lib.types.listOf port;
      default = [ ];
      description = "The UDP ports ${what}.";
    };
  };

  names = {
    vlan = oneOf "VLAN name" (lib.attrNames site.lan.vlans);
    host = oneOf "LAN host name" (lib.attrNames site.lan.hosts);
    machine = oneOf "machine name" (lib.attrNames site.machines);
    appliance = oneOf "appliance name" (lib.attrNames site.appliances);
    wifi = oneOf "Wi-Fi network name" (lib.attrNames site.wifi);
    model = oneOf "model name" (lib.attrNames site.models);
    routerPort = oneOf "router port" (
      if site.router.machine != null then
        lib.attrNames site.router.ports
      else if site.router.appliance != null then
        site.models.${site.appliances.${site.router.appliance}.model}.ports
      else
        [ ]
    );
  };
}
