# The home site's switches and access points as RouterOS CHR, MikroTik's build for x86 VMs, each running its demarc
# script from blank, cabled to the site's router as the site says. Whoever builds it fetches CHR from MikroTik, whose
# licence allows no redistribution, so it is no flake check:
#   nix build --eval-store auto --store ssh-ng://<a machine with KVM> -f tests/routeros/chr -L
{
  lock ? builtins.fromJSON (builtins.readFile ../../../flake.lock),
  pkgs ? import (builtins.fetchTree lock.nodes.nixpkgs.locked) {
    system = "x86_64-linux";
    config.allowUnfreePredicate = package: builtins.match "routeros-chr.*" package.name != null;
  },
}:
let
  inherit (pkgs) lib;
  demarc = import ../../../lib { inherit lib; };
  site = demarc.evalSite [
    ../../sites/home/lan.nix
    ../../sites/home/machines.nix
    ../../sites/home/fleet.nix
  ];
  names = lib.attrNames site.appliances;

  image = pkgs.runCommand "routeros-chr-7.22.1.img" {
    src = pkgs.fetchurl {
      url = "https://download.mikrotik.com/routeros/7.22.1/chr-7.22.1.img.zip";
      hash = "sha256-aNsT1w9/OOdDVb6/PG9jzThOiujbqcWffhqmlGfDSNU=";
    };
    nativeBuildInputs = [ pkgs.unzip ];
    meta.license = lib.licenses.unfree;
  } "unzip -p $src > $out";

  admin = {
    user = "admin";
    secret = "routeros-admin";
  };
  # CHR has neither radios nor PoE.
  routeros = demarc.routeros {
    inherit admin;
    site = site // {
      models = lib.mapAttrs (_: model: removeAttrs model [ "radios" ]) site.models;
      appliances = lib.mapAttrs (
        _: appliance:
        appliance // { ports = lib.mapAttrs (_: port: port // { poe = null; }) appliance.ports; }
      ) site.appliances;
    };
    exporter = {
      user = "prometheus";
      secret = "routeros-exporter";
      store = "true";
    };
    country = "United States";
  };
  password = secret: "demarc-${secret}";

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

  # Ahead of the script, its secrets as a deployer adds them, and what makes CHR a blank device of the model: its port
  # names, and no DHCP client of CHR's own. After it, the stand-ins join the bridges the radios' networks would.
  quote = text: ''"${text}"'';
  script =
    name:
    lib.concatLines (
      map (secret: ":local ${quote secret} ${quote (password secret)}") routeros.secrets.${name}
      ++ [
        "{ :local waited 0; :while ([:len [/interface ethernet find]] < ${toString (lib.length (nics name))}) do={ :delay 1s; :set waited ($waited + 1); :if ($waited = 120) do={ :error \"too few NICs\" } } }"
      ]
      ++ map (
        nic:
        "/interface ethernet set [find mac-address=${quote (lib.toUpper nic.mac)}] name=${quote "chr-${nic.name}"}"
      ) (nics name)
      ++ map (
        nic: "/interface ethernet set [find name=${quote "chr-${nic.name}"}] name=${quote nic.name}"
      ) (nics name)
      ++ [ "/ip dhcp-client remove [find]" ]
    )
    + routeros.scripts.${name}
    + lib.concatLines (
      map (
        network:
        "/interface bridge port add bridge=${quote "bridge-${site.wifi.${network}.vlan}"} interface=${quote "wlan-${network}"}"
      ) (networks name)
      ++ [ '':log info "demarc: configured"'' ]
    );

  plan = {
    inherit site;
    image = "${image}";
    qemu = lib.getExe' pkgs.qemu_test "qemu-system-x86_64";
    debugfs = lib.getExe' pkgs.e2fsprogs "debugfs";
    udhcpc = "${lib.getExe' pkgs.busybox "udhcpc"} -n -q -t 4 -T 2 -s ${pkgs.writeShellScript "lease" ''[ "$1" = bound ] && echo "$interface $ip"''}";
    inherit (admin) user;
    password = password admin.secret;
    appliances = lib.genAttrs names (name: {
      script = script name;
      nics = nics name;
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
  ''
  + builtins.readFile ./test.py;
}
