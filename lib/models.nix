# Appliance hardware by model: its ports as the firmware names them, and what a backend needs to know about it.
let
  numbered = prefix: count: builtins.genList (i: "${prefix}${toString (i + 1)}") count;
  ether = numbered "ether";
  sfpPlus = numbered "sfp-sfpplus";
  qsfpPlus = cage: numbered "qsfpplus${toString cage}-" 4;
in
{
  "CRS328-24P-4S+RM" = {
    arch = "arm";
    ports = ether 24 ++ sfpPlus 4;
  };

  "CRS310-8G+2S+IN" = {
    arch = "arm";
    ports = ether 8 ++ sfpPlus 2;
  };

  "CRS326-24S+2Q+RM" = {
    arch = "arm";
    ports = ether 1 ++ sfpPlus 24 ++ qsfpPlus 1 ++ qsfpPlus 2;
  };

  "CRS305-1G-4S+IN" = {
    arch = "arm";
    ports = ether 1 ++ sfpPlus 4;
  };

  "CCR2004-16G-2S+" = {
    arch = "arm64";
    ports = ether 16 ++ sfpPlus 2;
  };

  # hAP ax².
  C52iG-5HaxD2HaxD = {
    arch = "arm64";
    extraPackages = [ "wifi-qcom" ];
    ports = ether 5;
    radios = [
      "wifi1"
      "wifi2"
    ];
  };

  cAP-ax = {
    arch = "arm64";
    extraPackages = [ "wifi-qcom" ];
    ports = ether 2;
    radios = [
      "wifi1"
      "wifi2"
    ];
  };
}
