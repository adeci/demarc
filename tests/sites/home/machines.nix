{
  tailnet = {
    domain = "example.ts.net";
  };

  machines = {
    aegis = {
      tags = [
        "fleet"
        "wifi-preload"
        "portable"
      ];
      tailnet = "100.64.0.1";
    };

    atropos = {
      tags = [ "fleet" ];
      tailnet = "100.64.0.2";
    };

    bramble = {
      tags = [ "fleet" ];
      tailnet = "100.64.0.3";
    };

    chrysalis = {
      tags = [
        "fleet-ephemeral"
        "wifi-preload"
      ];
    };

    clotho = {
      tags = [ "fleet" ];
      tailnet = "100.64.0.4";
    };

    conduit = {
      tags = [ "fleet" ];
      tailnet = "100.64.0.5";
    };

    daedalus = {
      class = "darwin";
      tags = [ "fleet" ];
      tailnet = "100.64.0.6";
    };

    icarus = {
      class = "darwin";
      tags = [
        "fleet"
        "portable"
      ];
      tailnet = "100.64.0.7";
    };

    janus = {
      tags = [ "fleet" ];
      tailnet = "100.64.0.8";
    };

    kasha = {
      tags = [
        "fleet"
        "portable"
      ];
      tailnet = "100.64.0.9";
    };

    lachesis = {
      tags = [ "fleet" ];
      tailnet = "100.64.0.10";
    };

    leviathan = {
      tags = [ "fleet" ];
      tailnet = "100.64.0.11";
    };

    modus = {
      tags = [
        "fleet"
        "wifi-preload"
        "portable"
      ];
      tailnet = "100.64.0.12";
    };

    praxis = {
      tags = [
        "fleet"
        "wifi-preload"
        "portable"
      ];
      tailnet = "100.64.0.13";
    };

    proteus = {
      tags = [
        "fleet"
        "wifi-preload"
        "portable"
      ];
      tailnet = "100.64.0.14";
    };

    sequoia = {
      tags = [ "fleet" ];
      tailnet = "100.64.0.15";
    };
  };
}
