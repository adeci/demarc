{ lib }:
options:
let
  fields = lib.filter (field: !field.internal && !lib.hasInfix "_module" field.name) (
    lib.optionAttrSetToDocList options
  );

  # A field that holds other fields has only its description to show.
  holds = field: lib.hasInfix "submodule" field.type;

  # A field's type and, when that is one fixed value, what it is when not written.
  kind =
    field:
    let
      default = builtins.tryEval (field.default.text or null);
    in
    if field.readOnly then
      "worked out, not written"
    else if
      !default.success || default.value == null || lib.hasInfix "_demarcMissing" default.value
    then
      field.type
    else if default.value == "required" then
      "${field.type}; required"
    else
      "${field.type}; `${default.value}` unless written";

  escape = lib.replaceStrings [ "<" ] [ "\\<" ];

  line =
    field:
    "- `${field.name}`${
      lib.optionalString (!holds field) " (${kind field})"
    }: ${escape field.description}";

  sections = lib.groupBy (field: lib.head (lib.splitString "." field.name)) fields;
in
''
  # The site

  Every field a site can have. A name in angle brackets stands for a name you choose.
  This file is written by `tests/regenerate.sh` from the schema in `site/`.
''
+ lib.concatStrings (
  lib.mapAttrsToList (
    name: fields: "\n## ${name}\n\n${lib.concatMapStrings (field: "${line field}\n") fields}"
  ) sections
)
