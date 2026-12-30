{
  lan = {
    domain = "lan";

    vlans = {
      trusted = {
        id = 10;
        cidr = "10.10.0.0/24";
        tailnet = true;
        admin = true;
        reaches = {
          everythingBut = [ "mgmt" ];
          router.tcp = [ 9100 ];
        };
      };
      iot = {
        id = 20;
        cidr = "10.20.0.0/24";
        reaches.wan = true;
      };
      guest = {
        id = 30;
        cidr = "10.30.0.0/24";
        ownDevices = false;
        reaches = {
          wan = true;
          hosts.printer = {
            tcp = [
              515
              631
              9100
            ];
            udp = [ 161 ];
          };
        };
      };
      vault = {
        id = 40;
        cidr = "10.40.0.0/24";
        reaches.wan = true;
      };
      tenant = {
        id = 50;
        cidr = "10.50.0.0/24";
        ownDevices = false;
        reaches.wan = true;
      };
      mgmt = {
        id = 99;
        cidr = "10.99.0.0/24";
        admin = true;
      };
    };

    dns = {
      paperless = {
        host = "paperless.example.org";
        lan = "nas";
      };
      wiki = {
        host = "wiki.example.org";
        tailnet = "nas";
      };
      auth = {
        host = "auth.example.org";
        tailnet = "node3";
      };
      cloud = {
        host = "cloud.example.org";
        lan = "nas";
        tailnet = "nas";
      };
      forum = {
        host = "forum.example.org";
        tailnet = "nas";
      };
    };
  };

  router = {
    machine = "edge";
    uplinks.wan.port = "eth4";
    open.udp = [ 51820 ];
    forwards.game = {
      host = "nas";
      tcp = [ 25565 ];
      udp = [ 25565 ];
    };
    ports = {
      eth1.interface = "enp6s0";
      eth2.interface = "enp7s0";
      eth3.interface = "enp4s0";
      eth4.interface = "enp5s0";
      eth5 = {
        interface = "enp8s0";
        vlan = "mgmt";
      };
      sfpPlus1.interface = "eno2";
      sfpPlus2 = {
        interface = "eno1";
        trunk = true;
      };
      sfpPlus3.interface = "eno3";
      sfpPlus4.interface = "eno4";
    };
  };

  machines = {
    node1.lan = {
      mac = "52:54:00:00:00:01";
      clientId = "ff:00:00:00:00:00:02:00:00:ab:11:00:00:00:00:00:00:00:01";
      ip = "10.10.0.60";
      vlan = "trusted";
    };

    node2.lan = {
      mac = "52:54:00:00:00:02";
      clientId = "ff:00:00:00:00:00:02:00:00:ab:11:00:00:00:00:00:00:00:02";
      ip = "10.10.0.61";
      vlan = "trusted";
    };

    node3.lan = {
      mac = "52:54:00:00:00:03";
      clientId = "ff:00:00:00:00:00:02:00:00:ab:11:00:00:00:00:00:00:00:03";
      ip = "10.40.0.62";
      vlan = "vault";
    };

    hv.lan = {
      mac = "52:54:00:00:00:04";
      ip = "10.10.0.20";
      vlan = "trusted";
      extra.bmc = {
        mac = "52:54:00:00:00:05";
        ip = "10.10.0.21";
      };
    };

    nas.lan = {
      mac = "52:54:00:00:00:06";
      ip = "10.10.0.10";
      vlan = "trusted";
    };
  };

  vms = {
    vm1 = {
      host = "hv";
      lan = {
        mac = "02:00:00:32:00:0a";
        ip = "10.50.0.10";
        vlan = "tenant";
      };
    };

    vm2 = {
      host = "hv";
      lan = {
        mac = "02:00:00:32:00:0b";
        ip = "10.50.0.11";
        vlan = "tenant";
      };
    };
  };

  devices = {
    desktop.lan = {
      mac = "52:54:00:00:00:07";
      ip = "10.10.0.40";
      vlan = "trusted";
    };

    laptop2.lan = {
      mac = "52:54:00:00:00:08";
      ip = "10.10.0.41";
      vlan = "trusted";
    };

    printer.lan = {
      mac = "52:54:00:00:00:09";
      ip = "10.10.0.50";
      vlan = "trusted";
      publishDns = false;
    };
  };

  appliances = {
    sw1 = {
      model = "CRS328-24P-4S+RM";
      location = "rack";
      lan = {
        ip = "10.99.0.2";
        vlan = "mgmt";
      };
      managementPort = "ether1";
      vlans = [
        "trusted"
        "iot"
        "guest"
        "vault"
        "tenant"
        "mgmt"
      ];
      defaultVlan = "trusted";
      ports = {
        ether1.cable = "edge:eth5";
        ether2 = {
          vlan = "mgmt";
          tagged = [
            "trusted"
            "iot"
            "guest"
          ];
          poe = "auto-on";
          cable = "ap1:ether1";
        };
        ether3 = {
          vlan = "mgmt";
          tagged = [
            "trusted"
            "iot"
            "guest"
          ];
          poe = "auto-on";
          cable = "ap2:ether1";
        };
        ether4.cable = "laptop2";
        ether6.cable = "nas";
        ether9.cable = "printer";
        ether10.cable = "hv-bmc";
        ether18.cable = "mini";
        sfp-sfpplus1 = {
          trunk = true;
          cable = "edge:sfpPlus2";
        };
        sfp-sfpplus2 = {
          vlan = "mgmt";
          tagged = [
            "trusted"
            "iot"
            "guest"
            "vault"
          ];
          cable = "sw2:sfp-sfpplus1";
        };
        sfp-sfpplus3.cable = "hv:eno12399np0";
        sfp-sfpplus4 = {
          vlan = "tenant";
          cable = "hv:eno12409np1";
        };
      };
    };

    sw2 = {
      model = "CRS310-8G+2S+IN";
      location = "office";
      lan = {
        ip = "10.99.0.3";
        vlan = "mgmt";
      };
      managementPort = "sfp-sfpplus1";
      vlans = [
        "trusted"
        "iot"
        "guest"
        "vault"
        "mgmt"
      ];
      defaultVlan = "trusted";
      ports = {
        ether1 = {
          vlan = "vault";
          cable = "node3";
        };
        ether2.cable = "desktop";
        ether3.cable = "node2";
        ether4 = {
          vlan = "guest";
          label = "desk dock";
        };
        ether5.cable = "node1";
        ether7.cable = "laptop";
        sfp-sfpplus1.trunk = true;
      };
    };

    ap1 = {
      model = "cAP-ax";
      location = "landing";
      lan = {
        ip = "10.99.0.5";
        vlan = "mgmt";
      };
      managementPort = "ether1";
      wifi = [
        "main"
        "guest"
        "iot"
      ];
    };

    ap2 = {
      model = "cAP-ax";
      location = "lounge ceiling";
      lan = {
        ip = "10.99.0.6";
        vlan = "mgmt";
      };
      managementPort = "ether1";
      wifi = [
        "main"
        "guest"
        "iot"
      ];
    };
  };

  wifi = {
    main = {
      ssid = "Home";
      vlan = "trusted";
    };

    guest = {
      ssid = "Guests";
      vlan = "guest";
    };

    iot = {
      ssid = "Things";
      vlan = "iot";
      hidden = true;
    };
  };

  wifiBlocked = [
    "52:54:00:00:00:0a"
  ];
}
