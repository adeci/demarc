{
  lib,
  runCommand,
  python3,
  iproute2,
  nftables,
  util-linux,
  site,
  table,
  hostName,
  ssh,
  tailscale,
  mutations ? null,
}:
runCommand "demarc-firewall-${hostName}${lib.optionalString (mutations != null) "-mutations"}"
  {
    nativeBuildInputs = [
      python3
      iproute2
      nftables
      util-linux
    ];
    router = builtins.toJSON {
      inherit
        site
        hostName
        ssh
        tailscale
        ;
    };
    inherit table;
    passAsFile = [
      "router"
      "table"
    ];
  }
  ''
    unshare -Urn python3 ${./firewall-check.py} "$routerPath" "$tablePath" ${
      lib.optionalString (mutations != null) "--mutations ${mutations}"
    }
    touch $out
  ''
