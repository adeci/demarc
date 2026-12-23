# The smallest site: a two-port machine, one cable to the provider and one to an unmanaged switch.
{
  lan = {
    domain = "home.arpa";
    vlans.home = {
      cidr = "192.168.1.0/24";
      admin = true;
      reaches.wan = true;
    };
  };

  router = {
    machine = "gate";
    uplinks.wan.port = "wan";
    ports = {
      wan.interface = "enp1s0";
      lan = {
        interface = "enp2s0";
        vlan = "home";
      };
    };
  };

  machines = {
    gate = { };
    nas.lan = {
      ip = "192.168.1.10";
      mac = "52:54:00:20:00:01";
      vlan = "home";
    };
  };

  devices.printer.lan = {
    ip = "192.168.1.20";
    mac = null;
    vlan = "home";
  };
}
