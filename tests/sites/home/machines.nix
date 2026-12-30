{
  tailnet = {
    domain = "example.ts.net";
  };

  machines = {
    notebook = {
      tags = [
        "fleet"
        "wifi-preload"
        "portable"
      ];
      tailnet = "100.64.0.1";
    };

    node1 = {
      tags = [ "fleet" ];
      tailnet = "100.64.0.2";
    };

    mini = {
      tags = [ "fleet" ];
      tailnet = "100.64.0.3";
    };

    installer = {
      tags = [
        "fleet-ephemeral"
        "wifi-preload"
      ];
    };

    node2 = {
      tags = [ "fleet" ];
      tailnet = "100.64.0.4";
    };

    vps = {
      tags = [ "fleet" ];
      tailnet = "100.64.0.5";
    };

    mac = {
      class = "darwin";
      tags = [ "fleet" ];
      tailnet = "100.64.0.6";
    };

    macbook = {
      class = "darwin";
      tags = [
        "fleet"
        "portable"
      ];
      tailnet = "100.64.0.7";
    };

    edge = {
      tags = [ "fleet" ];
      tailnet = "100.64.0.8";
    };

    tablet = {
      tags = [
        "fleet"
        "portable"
      ];
      tailnet = "100.64.0.9";
    };

    node3 = {
      tags = [ "fleet" ];
      tailnet = "100.64.0.10";
    };

    hv = {
      tags = [ "fleet" ];
      tailnet = "100.64.0.11";
    };

    netbook = {
      tags = [
        "fleet"
        "wifi-preload"
        "portable"
      ];
      tailnet = "100.64.0.12";
    };

    laptop = {
      tags = [
        "fleet"
        "wifi-preload"
        "portable"
      ];
      tailnet = "100.64.0.13";
    };

    handheld = {
      tags = [
        "fleet"
        "wifi-preload"
        "portable"
      ];
      tailnet = "100.64.0.14";
    };

    nas = {
      tags = [ "fleet" ];
      tailnet = "100.64.0.15";
    };
  };
}
