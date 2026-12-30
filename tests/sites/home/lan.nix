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
        lan = "sequoia";
      };
      atlas = {
        host = "atlas.example.org";
        tailnet = "sequoia";
      };
      mandate = {
        host = "mandate.example.org";
        tailnet = "lachesis";
      };
      raidho = {
        host = "raidho.example.org";
        lan = "sequoia";
        tailnet = "sequoia";
      };
      underclass = {
        host = "underclass.example.org";
        tailnet = "sequoia";
      };
    };
  };

  router = {
    machine = "janus";
    uplinks.wan.port = "eth4";
    open.udp = [ 51820 ];
    forwards.game = {
      host = "sequoia";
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
    atropos.lan = {
      mac = "52:54:00:00:00:01";
      clientId = "ff:00:00:00:00:00:02:00:00:ab:11:00:00:00:00:00:00:00:01";
      ip = "10.10.0.60";
      vlan = "trusted";
    };

    clotho.lan = {
      mac = "52:54:00:00:00:02";
      clientId = "ff:00:00:00:00:00:02:00:00:ab:11:00:00:00:00:00:00:00:02";
      ip = "10.10.0.61";
      vlan = "trusted";
    };

    lachesis.lan = {
      mac = "52:54:00:00:00:03";
      clientId = "ff:00:00:00:00:00:02:00:00:ab:11:00:00:00:00:00:00:00:03";
      ip = "10.40.0.62";
      vlan = "vault";
    };

    leviathan.lan = {
      mac = "52:54:00:00:00:04";
      ip = "10.10.0.20";
      vlan = "trusted";
      extra.idrac = {
        mac = "52:54:00:00:00:05";
        ip = "10.10.0.21";
      };
    };

    sequoia.lan = {
      mac = "52:54:00:00:00:06";
      ip = "10.10.0.10";
      vlan = "trusted";
    };
  };

  vms = {
    scylla = {
      host = "leviathan";
      lan = {
        mac = "02:00:00:32:00:0a";
        ip = "10.50.0.10";
        vlan = "tenant";
      };
    };

    charybdis = {
      host = "leviathan";
      lan = {
        mac = "02:00:00:32:00:0b";
        ip = "10.50.0.11";
        vlan = "tenant";
      };
    };
  };

  devices = {
    aero.lan = {
      mac = "52:54:00:00:00:07";
      ip = "10.10.0.40";
      vlan = "trusted";
    };

    kat-laptop.lan = {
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
    nexus = {
      model = "CRS328-24P-4S+RM";
      location = "main rack";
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
        ether1.cable = "janus:eth5";
        ether2 = {
          vlan = "mgmt";
          tagged = [
            "trusted"
            "iot"
            "guest"
          ];
          poe = "auto-on";
          cable = "zephyr:ether1";
        };
        ether3 = {
          vlan = "mgmt";
          tagged = [
            "trusted"
            "iot"
            "guest"
          ];
          poe = "auto-on";
          cable = "nimbus:ether1";
        };
        ether4.cable = "kat-laptop";
        ether6.cable = "sequoia";
        ether9.cable = "printer";
        ether10.cable = "leviathan-idrac";
        ether18.cable = "bramble";
        sfp-sfpplus1 = {
          trunk = true;
          cable = "janus:sfpPlus2";
        };
        sfp-sfpplus2 = {
          vlan = "mgmt";
          tagged = [
            "trusted"
            "iot"
            "guest"
            "vault"
          ];
          cable = "axon:sfp-sfpplus1";
        };
        sfp-sfpplus3.cable = "leviathan:eno12399np0";
        sfp-sfpplus4 = {
          vlan = "tenant";
          cable = "leviathan:eno12409np1";
        };
      };
    };

    axon = {
      model = "CRS310-8G+2S+IN";
      location = "upstairs mini rack";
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
          cable = "lachesis";
        };
        ether2.cable = "aero";
        ether3.cable = "clotho";
        ether4 = {
          vlan = "guest";
          label = "malum dock";
        };
        ether5.cable = "atropos";
        ether7.cable = "praxis";
        sfp-sfpplus1.trunk = true;
      };
    };

    zephyr = {
      model = "cAP-ax";
      location = "upstairs";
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

    nimbus = {
      model = "cAP-ax";
      location = "living room ceiling";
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
