{
  lan = {
    domain = "home.arpa";

    vlans = {
      home = {
        id = 10;
        cidr = "10.10.0.0/24";
        admin = true;
        reaches.everythingBut = [ ];
      };
      guest = {
        id = 30;
        cidr = "10.30.0.0/24";
        reaches = {
          wan = true;
          hosts.printer.tcp = [ 631 ];
        };
      };
    };
  };

  router = {
    machine = "gate";
    uplinks.wan.port = "wan";
    ports = {
      wan.interface = "enp1s0";
      lan = {
        interface = "enp2s0";
        trunk = true;
      };
    };
  };

  machines = {
    gate = { };
    nas.lan = {
      ip = "10.10.0.10";
      mac = "52:54:00:00:00:01";
      vlan = "home";
    };
  };

  devices.printer.lan = {
    ip = "10.10.0.20";
    mac = "52:54:00:00:00:02";
    vlan = "home";
  };
}
