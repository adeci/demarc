{
  lib,
  dir,
  site,
}:
builtins.isAttrs (
  (import ../../lib { inherit lib; }).evalSite (
    map (file: dir + "/${file}") (lib.attrNames (builtins.readDir dir))
    ++ lib.optional (site == "home") ../sites/home/fleet.nix
  )
)
