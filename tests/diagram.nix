{
  pkgs,
  demarc,
  sites,
}:
# Each site's diagram is what its diagram.svg records, well-formed, and has nothing outside the picture or on top of
# something else; diagram/regenerate.sh rewrites those.
pkgs.lib.mapAttrs' (
  name: modules:
  pkgs.lib.nameValuePair "diagram-${name}" (
    pkgs.runCommand "demarc-diagram-${name}"
      {
        diagram = demarc.diagram (demarc.evalSite modules);
        passAsFile = [ "diagram" ];
        nativeBuildInputs = [ pkgs.python3 ];
      }
      ''
        diff ${./sites + "/${name}/diagram.svg"} "$diagramPath"
        python3 ${./diagram/check.py} "$diagramPath"
        touch $out
      ''
  )
) sites
