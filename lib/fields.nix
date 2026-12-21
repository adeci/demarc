# Option types whose errors say where the wrong value is written, and the helpers the site's options are declared with.
{
  lib,
  net,
  locate,
}:
let
  show = lib.generators.toPretty { multiline = false; };

  atIn =
    file: loc:
    let
      path = lib.filter (part: !lib.hasPrefix "[definition " part) loc;
      where = locate file path;
    in
    lib.concatStringsSep "." path + lib.optionalString (where != null) " (${where})";
  at = atIn null;

  suggest =
    wrong: names:
    let
      close = lib.filter (lib.strings.levenshteinAtMost 2 wrong) names;
    in
    if builtins.isString wrong && close != [ ] then
      "did you mean ${lib.concatStringsSep " or " close}?"
    else
      "expected one of ${lib.concatStringsSep ", " names}";

  reject =
    {
      loc,
      defs,
      check,
      explain,
    }:
    let
      wrong = lib.filter (def: !check def.value) defs;
    in
    lib.throwIf (wrong != [ ])
      "${atIn (lib.head wrong).file loc}: ${show (lib.head wrong).value} ${explain (lib.head wrong).value}";

  checked =
    {
      description,
      check,
      explain ? _: "is not ${description}",
    }:
    lib.mkOptionType {
      name = "demarc";
      inherit description;
      descriptionClass = "noun";
      merge =
        loc: defs:
        reject {
          inherit
            loc
            defs
            check
            explain
            ;
        } (lib.options.mergeEqualOption loc defs);
    };

  # A type with parts replaced, and still so once the module system has rebuilt it around its submodules.
  override =
    parts: type:
    type
    // parts type
    // {
      substSubModules = modules: override parts (type.substSubModules modules);
    };

  # A module-system type, its outer shape checked here so the error is one of ours.
  shaped =
    description: check:
    override (type: {
      check = _: true;
      merge =
        loc: defs:
        reject {
          inherit loc defs check;
          explain = _: "is not ${description}";
        } (type.merge loc defs);
    });

  missing = {
    _demarcMissing = true;
  };
  isMissing = value: builtins.isAttrs value && value ? _demarcMissing;

  required = override (type: {
    check = value: isMissing value || type.check value;
    merge =
      loc: defs:
      lib.throwIf (lib.any (def: isMissing def.value) defs) "${at loc} is missing" (type.merge loc defs);
  });

  # The type of what a record does not declare: nothing.
  noOtherFields =
    options:
    lib.mkOptionType {
      name = "noOtherFields";
      description = "no other fields";
      merge =
        loc: defs:
        let
          declared =
            fields:
            lib.attrNames (
              lib.filterAttrs (name: field: name != "_module" && !(field.internal or false)) fields
            );
          undeclared =
            fields: path: value:
            lib.concatLists (
              lib.mapAttrsToList (
                name: inner:
                if fields ? ${name} then
                  undeclared fields.${name} (path ++ [ name ]) inner
                else
                  [
                    {
                      path = path ++ [ name ];
                      expected = declared fields;
                    }
                  ]
              ) value
            );
          first = lib.head (lib.concatMap (def: undeclared options loc def.value) defs);
        in
        throw "${at first.path}: there is no field ${lib.last first.path} here; ${suggest (lib.last first.path) first.expected}";
    };

  record =
    module:
    shaped "a set of fields" builtins.isAttrs (
      lib.types.submodule {
        imports = [
          module
          (
            { options, ... }:
            {
              config._module.freeformType = noOtherFields options;
            }
          )
        ];
      }
    );

  matching = pattern: value: builtins.isString value && builtins.match pattern value != null;
in
{
  inherit
    at
    checked
    missing
    net
    noOtherFields
    required
    suggest
    ;

  field =
    type: description:
    lib.mkOption {
      type = required type;
      default = missing;
      defaultText = lib.literalMD "required";
      inherit description;
    };

  fieldOr =
    default: type: description:
    lib.mkOption { inherit default type description; };

  derived =
    value: description:
    lib.mkOption {
      type = lib.types.raw;
      readOnly = true;
      default = value;
      defaultText = lib.literalMD "derived";
      inherit description;
    };

  types = {
    inherit record;
    inherit (lib.types) nullOr;

    text = checked {
      description = "a string";
      check = builtins.isString;
    };

    flag = checked {
      description = "true or false";
      check = builtins.isBool;
    };

    between =
      low: high:
      checked {
        description = "a whole number from ${toString low} to ${toString high}";
        check = value: builtins.isInt value && value >= low && value <= high;
      };

    ipv4 = checked {
      description = "an IPv4 address";
      check = net.isAddress;
    };

    block = checked {
      description = "an IPv4 subnet like 10.20.0.0/24";
      check = net.isBlock;
    };

    mac = checked {
      description = "a MAC address like 00:11:22:aa:bb:cc";
      check = matching "([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}";
    };

    clientId = checked {
      description = "a DHCP client id, written as hex bytes like ff:00:1a";
      check = matching "[0-9a-fA-F]{2}(:[0-9a-fA-F]{2})*";
    };

    oneOf =
      values:
      checked {
        description = "one of ${lib.concatStringsSep ", " values}";
        check = value: lib.elem value values;
      };

    name =
      what: names:
      checked {
        description = "the name of ${what}";
        check = value: lib.elem value names;
        explain = value: "is not ${what}; ${suggest value names}";
      };

    cableEnd =
      names:
      checked {
        description = "a cable end, written <name> or <name>:<port>";
        check = value: net.parseCableEnd value != null && lib.elem (net.parseCableEnd value).name names;
        explain =
          value:
          if net.parseCableEnd value == null then
            "is not a cable end, written <name> or <name>:<port>"
          else
            "leads to no machine, host or appliance; ${suggest (net.parseCableEnd value).name names}";
      };

    listOf = elem: shaped "a list" builtins.isList (lib.types.listOf elem);

    nonEmptyListOf =
      elem:
      shaped "a list with at least one entry" (value: builtins.isList value && value != [ ]) (
        lib.types.listOf elem
      );

    attrsOf = elem: shaped "a set of named entries" builtins.isAttrs (lib.types.attrsOf elem);
  };
}
