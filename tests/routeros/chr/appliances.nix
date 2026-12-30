# The home site's switches and access points as CHR, cabled to the site's router as the site says.
{
  pkgs,
  demarc,
  standIn,
  image,
}:
let
  inherit (pkgs) lib;
  site = demarc.evalSite [
    ../../sites/home/lan.nix
    ../../sites/home/machines.nix
    ../../sites/home/fleet.nix
  ];
  names = lib.attrNames site.appliances;

  # Not admin, so that each script adds the account and closes the one a blank device has.
  admin = {
    user = "alex";
    secret = "routeros-admin";
  };
  routeros = demarc.routeros {
    inherit admin;
    site = standIn.site site;
    exporter = {
      user = "prometheus";
      secret = "routeros-exporter";
      store = "true";
    };
    country = "United States";
  };

  networks = name: lib.optionals (site.appliances.${name}.wifi != null) site.appliances.${name}.wifi;

  # Every appliance's ports, and on an access point one per Wi-Fi network standing in for its radios, numbered.
  ports = lib.imap0 (index: port: port // { inherit index; }) (
    lib.concatMap (
      name:
      map (port: {
        appliance = name;
        inherit port;
        network = null;
      }) site.models.${site.appliances.${name}.model}.ports
      ++ map (network: {
        appliance = name;
        port = "wlan-${network}";
        inherit network;
      }) (networks name)
    ) names
  );

  at = cable: port: cable.appliance == port.appliance && cable.port == port.port;
  joins =
    cable: a: b:
    at cable a && cable.to == b.appliance && cable.toPort == b.port;
  # The appliance port at the other end of a port's cable; every other port is cabled to a NIC of the router's VM,
  # named after the router's port where the site cables it to the router.
  across =
    port:
    lib.findFirst (
      other: lib.any (cable: joins cable port other || joins cable other port) site.lan.cables
    ) null ports;
  router =
    port: lib.findFirst (cable: at cable port && cable.to == site.router.machine) null site.lan.cables;
  open = map (port: port // { router = router port; }) (lib.filter (port: across port == null) ports);

  # A cable is two UDP sockets on the loopback, which pass VLAN tags: 20000 + n at port n, 30000 + n at the VM.
  dgram =
    local: remote:
    "dgram,local.type=inet,local.host=127.0.0.1,local.port=${toString local},remote.type=inet,remote.host=127.0.0.1,remote.port=${toString remote}";
  hex = number: lib.fixedWidthString 2 "0" (lib.toLower (lib.toHexString number));
  mac =
    side: port: "02:0${toString side}:00:00:${hex (port.index / 256)}:${hex (lib.mod port.index 256)}";

  nics =
    name:
    map (port: {
      name = port.port;
      mac = mac 0 port;
      netdev = dgram (20000 + port.index) (
        if across port == null then 30000 + port.index else 20000 + (across port).index
      );
    }) (lib.filter (port: port.appliance == name) ports);
  vm = map (port: {
    name =
      if port.router == null then
        "e${toString port.index}"
      else
        site.router.ports.${port.router.toPort}.interface;
    mac = mac 1 port;
    netdev = dgram (30000 + port.index) (20000 + port.index);
  }) open;

  plan = {
    inherit site;
    chr = standIn.tools image;
    udhcpc = "${lib.getExe' pkgs.busybox "udhcpc"} -n -q -t 4 -T 2 -s ${pkgs.writeShellScript "lease" ''[ "$1" = bound ] && echo "$interface $ip"''}";
    inherit (admin) user;
    password = standIn.password admin.secret;
    appliances = lib.genAttrs names (name: {
      # The stand-ins for the radios join the bridges the radios' networks would.
      script = standIn.script {
        secrets = routeros.secrets.${name};
        nics = nics name;
        script = routeros.scripts.${name};
        after = map (
          network:
          ''/interface bridge port add bridge="bridge-${site.wifi.${network}.vlan}" interface="wlan-${network}"''
        ) (networks name);
      };
      nics = map (nic: { inherit (nic) mac netdev; }) (nics name);
    });
    ends = lib.filter (port: port.router == null) (
      lib.zipListsWith (port: nic: port // { inherit (nic) name; }) open vm
    );
  };
in
pkgs.testers.runNixOSTest {
  name = "demarc-routeros-chr";
  globalTimeout = 1200;

  nodes.router = {
    imports = [ ../../../nixos ];
    demarc.site = site;
    networking.hostName = site.router.machine;
    virtualisation.vlans = [ ];
    virtualisation.memorySize = 1536;
    # Eight NICs to a PCI slot, from a slot the VM's own devices do not reach.
    virtualisation.qemu.options = lib.imap0 (
      index: nic:
      "-netdev ${nic.netdev},id=${nic.name} -device virtio-net-pci,netdev=${nic.name},mac=${nic.mac},addr=0x${hex (20 + index / 8)}.${toString (lib.mod index 8)}${
        lib.optionalString (lib.mod index 8 == 0) ",multifunction=on"
      }"
    ) vm;
    systemd.network.links = lib.listToAttrs (
      map (
        nic:
        lib.nameValuePair "10-${nic.name}" {
          matchConfig.PermanentMACAddress = nic.mac;
          linkConfig.Name = nic.name;
        }
      ) vm
    );
    environment.systemPackages = [ pkgs.sshpass ];
  };

  testScript = ''
    import json

    plan = json.loads(${builtins.toJSON (builtins.toJSON plan)})
    CHR = plan["chr"]
  ''
  + builtins.readFile ../../../simulation/chr.py
  + builtins.readFile ./test.py;
}
