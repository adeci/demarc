# A fourth kind of site: the router is a MikroTik hAP ax² holding three tagged networks that each reach something
# else, with a trunk to the rest of the house, an access port for each network, and Wi-Fi for two of them.
{
  lan = {
    domain = "home.arpa";

    vlans = {
      home = {
        id = 10;
        cidr = "10.10.0.0/24";
        admin = true;
        reaches = {
          everythingBut = [ ];
          router.tcp = [ 8291 ];
        };
      };

      things = {
        id = 20;
        cidr = "10.20.0.0/24";
        reaches.wan = true;
      };

      guest = {
        id = 30;
        cidr = "10.30.0.0/24";
        reaches = {
          wan = true;
          hosts.printer = {
            tcp = [ 631 ];
            udp = [ 161 ];
          };
        };
      };
    };

    dns.wiki = {
      host = "wiki.example.org";
      lan = "nas";
    };
  };

  router = {
    appliance = "gate";
    uplinks.isp.port = "ether1";
    open.udp = [ 13231 ];
    forwards.wiki = {
      host = "nas";
      tcp = [ 443 ];
    };
  };

  machines.nas.lan = {
    ip = "10.10.0.10";
    mac = "52:54:00:20:00:01";
    clientId = "01:02:03:04:05:06:07";
    vlan = "home";
  };

  devices.printer.lan = {
    ip = "10.20.0.20";
    mac = "52:54:00:20:00:02";
    vlan = "things";
  };

  wifi = {
    home = {
      ssid = "Home";
      vlan = "home";
    };
    guest = {
      ssid = "Guest";
      vlan = "guest";
    };
  };

  appliances.gate = {
    model = "C52iG-5HaxD2HaxD";
    location = "hall";
    lan = {
      ip = "10.10.0.1";
      vlan = "home";
    };
    vlans = [
      "home"
      "things"
      "guest"
    ];
    defaultVlan = "home";
    wifi = [
      "home"
      "guest"
    ];
    ports = {
      ether2.trunk = true;
      ether3.cable = "nas";
      ether4 = {
        vlan = "things";
        cable = "printer";
      };
      ether5.vlan = "guest";
    };
  };
}
