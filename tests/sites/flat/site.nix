# A second kind of site: the router is a MikroTik, the LAN is one untagged network with a subnet of its own,
# there are three uplinks, and hosts have several NICs.
{
  lan = {
    domain = "lan";

    vlans = {
      lan = {
        cidr = "192.168.88.0/24";
        interface = "bridge1";
        dhcpPool = {
          start = "192.168.88.2";
          end = "192.168.88.254";
          allowReserved = true;
        };
        admin = true;
        reaches.wan = true;
      };

      mgmt = {
        cidr = "192.168.89.0/24";
        interface = "br-mgmt";
        admin = true;
      };
    };
  };

  tailnet.domain = "tailnet.example.org";

  router = {
    appliance = "core";
    uplinks = {
      fibre = {
        port = "sfp-sfpplus1";
        priority = 1;
      };
      copper = {
        port = "ether1";
        priority = 2;
      };
      backup = {
        port = "ether2";
        priority = 3;
      };
    };
  };

  machines = {
    hv1 = {
      tailnet = "100.64.100.47";
      lan = {
        ip = "192.168.88.242";
        mac = "52:54:00:10:00:01";
        vlan = "lan";
        extra = {
          aux = {
            ip = "192.168.88.142";
            mac = "52:54:00:10:00:02";
          };
          bmc = {
            ip = "192.168.88.248";
            mac = "52:54:00:10:00:03";
          };
        };
      };
    };

    hv2 = {
      tailnet = "100.64.100.46";
      lan = {
        ip = "192.168.88.227";
        mac = "52:54:00:10:00:04";
        vlan = "lan";
        extra = {
          aux = {
            ip = "192.168.88.230";
            mac = "52:54:00:10:00:05";
          };
          bmc = {
            ip = "192.168.88.244";
            mac = "52:54:00:10:00:06";
          };
        };
      };
    };

    node3.lan = {
      ip = "192.168.88.82";
      mac = "52:54:00:10:00:07";
      vlan = "lan";
      extra.bmc = {
        ip = "192.168.88.182";
        mac = "52:54:00:10:00:08";
      };
    };

    node4.lan = {
      ip = "192.168.88.81";
      mac = "52:54:00:10:00:09";
      vlan = "lan";
    };

    laptop = { };
    edge1.tailnet = "100.64.100.49";
  };

  devices = {
    pdu1.lan = {
      ip = "192.168.88.246";
      mac = null;
      vlan = "lan";
    };
    pdu2.lan = {
      ip = "192.168.88.247";
      mac = null;
      vlan = "lan";
    };
  };

  appliances = {
    core = {
      model = "CCR2004-16G-2S+";
      location = "main rack";
      lan = {
        ip = "192.168.88.1";
        vlan = "lan";
      };
      vlans = [ "lan" ];
      defaultVlan = "lan";
      ports = {
        ether3.cable = "agg:ether1";
        ether4.cable = "hv1:eno1";
        ether5.cable = "hv1-bmc";
        ether6.cable = "hv2:eno1";
        ether7.cable = "hv2-bmc";
        ether8.cable = "node3-bmc";
        ether9.cable = "pdu1";
        ether10.cable = "pdu2";
        sfp-sfpplus2.cable = "agg:sfp-sfpplus1";
      };
    };

    agg = {
      model = "CRS326-24S+2Q+RM";
      location = "main rack";
      lan = {
        ip = "192.168.88.245";
        vlan = "lan";
      };
      managementPort = "ether1";
      vlans = [ "lan" ];
      defaultVlan = "lan";
      ports = {
        sfp-sfpplus2.cable = "node3";
        sfp-sfpplus3.cable = "node4";
        sfp-sfpplus9.cable = "hv1:enp4s0f0";
        sfp-sfpplus10.cable = "hv1:enp4s0f1";
        sfp-sfpplus19.cable = "hv2:eno5np0";
        sfp-sfpplus20.cable = "hv2:eno6np1";
      };
    };
  };
}
