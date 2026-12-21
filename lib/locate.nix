# Where a path of the site is written, as file:line.
{ lib }:
{
  options,
  roots,
  schema,
}:
let
  unwrap =
    value:
    if builtins.isAttrs value && value ? _type && value ? content then unwrap value.content else value;

  # The deepest part of `path` that `value` writes.
  walk =
    value: path: found:
    let
      attrs = unwrap value;
      name = lib.head path;
      position = builtins.unsafeGetAttrPos name attrs;
    in
    if path == [ ] || !builtins.isAttrs attrs || !(attrs ? ${name}) then
      found
    else
      walk attrs.${name} (lib.tail path) (
        if position == null then
          found
        else
          {
            depth = found.depth + 1;
            inherit (position) file line;
          }
      );

  # What the definitions of the deepest option on `path` write of the rest.
  fromOptions =
    node: path: depth:
    if lib.isOption node then
      map (
        definition:
        walk definition.value path {
          inherit depth;
          inherit (definition) file;
          line = null;
        }
      ) node.definitionsWithLocations
    else if path != [ ] && node ? ${lib.head path} then
      fromOptions node.${lib.head path} (lib.tail path) (depth + 1)
    else
      [ ];

  fromRoots =
    path:
    map (
      root:
      walk root path {
        depth = 0;
        file = null;
        line = null;
      }
    ) roots;

  short =
    file:
    let
      inStore = builtins.match "/nix/store/[^/]+/(.*)" file;
    in
    if inStore == null then file else lib.head inStore;
in
# `file` is the file of the definition meant, when one is; null otherwise.
file: path:
let
  inRoots = fromRoots path;
  ofTheSite =
    hit:
    hit.file != null
    && !lib.hasPrefix "<" (toString hit.file)
    && !lib.hasPrefix schema (toString hit.file);
  meant = hit: file == null || toString hit.file == toString file;
  # The options are not consulted for what a root writes in full: a field no option declares has none to consult.
  everywhere = lib.filter ofTheSite (
    if lib.any (hit: hit.depth == lib.length path && meant hit) inRoots then
      inRoots
    else
      inRoots ++ fromOptions options path 0
  );
  found = if lib.any meant everywhere then lib.filter meant everywhere else everywhere;
  best = lib.foldl' (
    a: b: if b.depth > a.depth || (b.depth == a.depth && a.line == null) then b else a
  ) (lib.head found) found;
in
if found == [ ] then
  null
else if best.line == null then
  short (toString best.file)
else
  "${short (toString best.file)}:${toString best.line}"
