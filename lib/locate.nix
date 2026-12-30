# Where a path of the site is written, as file:line; the file alone when the line is not known, null when nothing writes it.
{ lib }:
options: path:
let
  # mkIf, mkDefault and the like wrap what they hold.
  unwrap =
    value:
    if builtins.isAttrs value && value ? _type && value ? content then unwrap value.content else value;

  # The option the path leads into, and the rest of the path, which lies inside that option's value.
  into =
    node: rest:
    if lib.isOption node then
      {
        option = node;
        inherit rest;
      }
    else if rest != [ ] && node ? ${lib.head rest} then
      into node.${lib.head rest} (lib.tail rest)
    else
      null;

  # How far along `rest` one definition's value goes, and where its last step is written.
  follow =
    value: rest: reached:
    let
      attrs = unwrap value;
      name = lib.head rest;
      position = builtins.unsafeGetAttrPos name attrs;
    in
    if rest == [ ] || !builtins.isAttrs attrs || !(attrs ? ${name}) then
      reached
    else
      follow attrs.${name} (lib.tail rest) {
        depth = reached.depth + 1;
        file = position.file or reached.file;
        line = position.line or null;
      };

  target = into options path;
  written = map (
    definition:
    follow definition.value target.rest {
      depth = 0;
      inherit (definition) file;
      line = null;
    }
  ) target.option.definitionsWithLocations;
  deepest = lib.foldl' (a: b: if b.depth > a.depth then b else a) (lib.head written) written;

  # A file in the store is shown as it is called in its repository.
  relative =
    file:
    let
      inStore = builtins.match "/nix/store/[^/]+/(.*)" file;
    in
    if inStore == null then file else lib.head inStore;
in
if target == null || written == [ ] then
  null
else
  relative (toString deepest.file)
  + lib.optionalString (deepest.line != null) ":${toString deepest.line}"
