{ lib }:
let
  net = import ./net.nix { inherit lib; };

  # What a module writes, when it is plain data and not options or a function.
  written =
    module:
    let
      value = if builtins.isPath module || builtins.isString module then import module else module;
    in
    if !builtins.isAttrs value then
      [ ]
    else if value ? config then
      lib.optional (builtins.isAttrs value.config) value.config
    else if value ? options then
      [ ]
    else
      [
        (removeAttrs value [
          "_class"
          "_file"
          "disabledModules"
          "freeformType"
          "imports"
          "key"
        ])
      ];

  evaluate =
    modules:
    let
      evalWith =
        modules:
        lib.evalModules {
          class = "demarc";
          modules = [ ../site ] ++ modules;
          specialArgs.demarc = fields;
        };
      eval = evalWith modules;
      roots = lib.concatMap written modules;

      fields = import ./fields.nix {
        inherit lib net;
        locate = import ./locate.nix { inherit lib; } {
          inherit (eval) options;
          inherit roots;
          schema = toString ../site;
        };
      };

      # The top level is checked here: the module system reports a field it does not know without a line.
      declared = (evalWith (lib.filter (module: written module == [ ]) modules)).options;
      known = lib.attrNames (
        lib.filterAttrs (name: option: name != "_module" && !(option.internal or false)) declared
      );
      unknown = lib.filter (name: !(declared ? ${name})) (lib.concatMap lib.attrNames roots);

      site = removeAttrs eval.config [
        "_module"
        "rules"
      ];

      broken = lib.filter (rule: !rule.ok) eval.config.rules;
      describe =
        rule:
        "${
          lib.concatMapStringsSep ", " (path: fields.at (lib.splitString "." path)) rule.at
        }: ${rule.message}";
    in
    {
      inherit (eval) options;
      site =
        lib.throwIf (unknown != [ ])
          "${
            fields.at [ (lib.head unknown) ]
          }: there is no field ${lib.head unknown} here; ${fields.suggest (lib.head unknown) known}"
          (
            builtins.deepSeq site (
              lib.throwIf (broken != [ ]) "the site has ${toString (lib.length broken)} problem${
                lib.optionalString (lib.length broken > 1) "s"
              }:\n${lib.concatMapStrings (rule: "  ${describe rule}\n") broken}" site
            )
          );
    };
in
{
  inherit net;

  # The site the modules describe, every derived value included; throws when it has a problem.
  evalSite = modules: (evaluate modules).site;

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
