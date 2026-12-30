{ lib }:
let
  evaluate =
    modules:
    lib.evalModules {
      class = "demarc";
      modules = [ ../site ] ++ modules;
    };

  evalSite =
    modules:
    let
      eval = evaluate modules;
      site = removeAttrs eval.config [ "rules" ];

      whereWritten = import ./locate.nix { inherit lib; } eval.options;
      located =
        path:
        let
          where = whereWritten (lib.splitString "." path);
        in
        path + lib.optionalString (where != null) " (${where})";

      broken = lib.filter (rule: !rule.ok) eval.config.rules;
      problem = rule: "  ${lib.concatMapStringsSep ", " located rule.at}: ${rule.message}\n";
      count = "${toString (lib.length broken)} problem${lib.optionalString (lib.length broken > 1) "s"}";
    in
    # The whole site is evaluated first, so a field of the wrong type is reported before a rule reads it.
    builtins.deepSeq site (
      lib.throwIf (broken != [ ]) "the site has ${count}:\n${lib.concatMapStrings problem broken}" site
    );
in
{
  net = import ./net.nix { inherit lib; };

  # The site the modules describe, every worked-out value included; throws when it has a problem.
  inherit evalSite;

  # Every field a site can have, as Markdown.
  reference = import ./reference.nix { inherit lib; } (evaluate [ ]).options;

  # A VM test of { pkgs, site, modules, chr }: the site's router, booted with the modules beside demarc's or, when it is
  # a MikroTik, as RouterOS CHR from the disk image chr, an internet, and every host plugged in; it passes when
  # addresses, names, time, reach and failover are as the site says.
  simulate = import ../simulation;

  # RouterOS for the site's MikroTiks, from { site, admin, exporter, country, hosturl, fetch }:
  # { scripts.<appliance>, secrets.<appliance>, terraform }.
  routeros = import ../routeros { inherit lib; };

  # The site drawn, as an SVG document: every device, port and cable, the VLANs and the Wi-Fi networks.
  diagram = import ../diagram { inherit lib; };
}
