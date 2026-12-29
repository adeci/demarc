# A test site with each mistake made, as the files a person would have written.
{ lib }:
let
  sites = {
    home = {
      "lan.nix" = import ../sites/home/lan.nix;
      "machines.nix" = import ../sites/home/machines.nix;
    };
    tagged."site.nix" = import ../sites/tagged/site.nix;
  };

  setAt =
    path: value: attrs:
    if path == [ ] then
      value
    else
      (if builtins.isAttrs attrs then attrs else { })
      // {
        ${lib.head path} = setAt (lib.tail path) value (attrs.${lib.head path} or { });
      };

  removeAt =
    path: attrs:
    if lib.length path == 1 then
      removeAttrs attrs path
    else
      attrs // { ${lib.head path} = removeAt (lib.tail path) attrs.${lib.head path}; };

  make =
    mistake:
    let
      written = sites.${mistake.site or "home"};
      path = lib.splitString "." mistake.path;
      depth =
        file:
        lib.last (
          lib.filter (length: lib.hasAttrByPath (lib.take length path) written.${file}) (
            lib.range 0 (lib.length path)
          )
        );
      file = lib.foldl' (best: file: if depth file > depth best then file else best) (lib.head (
        lib.attrNames written
      )) (lib.attrNames written);
    in
    written
    // {
      ${file} =
        if mistake.op == "set" then
          setAt path mistake.value written.${file}
        else
          removeAt path written.${file};
    };

  text = data: lib.generators.toPretty { } data + "\n";
in
map (mistake: {
  inherit (mistake) id;
  site = mistake.site or "home";
  files = lib.mapAttrs (_: text) (make mistake);
}) (lib.importJSON ./mistakes.json)
