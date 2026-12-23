# RouterOS CHR, MikroTik's build for x86 VMs, standing in for a site's appliances: what chr.py runs it with.
{ pkgs }:
let
  inherit (pkgs) lib;
  quote = text: ''"${text}"'';
  password = secret: "demarc-${secret}";
in
{
  # What each secret holds.
  inherit password;

  # The image, as the caller fetched it, and the tools chr.py boots it with.
  tools = image: {
    inherit image;
    qemu = lib.getExe' pkgs.qemu_test "qemu-system-x86_64";
    debugfs = lib.getExe' pkgs.e2fsprogs "debugfs";
  };

  # The site as CHR can hold it, without radios or PoE.
  site =
    site:
    site
    // {
      models = lib.mapAttrs (_: model: removeAttrs model [ "radios" ]) site.models;
      appliances = lib.mapAttrs (
        _: appliance:
        appliance // { ports = lib.mapAttrs (_: port: port // { poe = null; }) appliance.ports; }
      ) site.appliances;
    };

  # What CHR's first boot runs: the secrets as a deployer adds them, then what makes CHR a blank device of the model,
  # its NICs named as the model's ports by their MACs and no DHCP client of CHR's own, then the script and after, then
  # the line in its log that chr_configured waits for.
  script =
    {
      secrets,
      nics,
      script,
      after ? [ ],
    }:
    lib.concatLines (
      map (secret: ":local ${quote secret} ${quote (password secret)}") secrets
      ++ [
        "{ :local waited 0; :while ([:len [/interface ethernet find]] < ${toString (lib.length nics)}) do={ :delay 1s; :set waited ($waited + 1); :if ($waited = 120) do={ :error \"too few NICs\" } } }"
      ]
      ++ map (
        nic:
        "/interface ethernet set [find mac-address=${quote (lib.toUpper nic.mac)}] name=${quote "chr-${nic.name}"}"
      ) nics
      ++ map (
        nic: "/interface ethernet set [find name=${quote "chr-${nic.name}"}] name=${quote nic.name}"
      ) nics
      ++ [ "/ip dhcp-client remove [find]" ]
    )
    + script
    + lib.concatLines (after ++ [ '':log info "demarc: configured"'' ]);
}
