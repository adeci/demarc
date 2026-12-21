{ lib, dir }:
builtins.isAttrs (
  (import ../../lib { inherit lib; }).evalSite [
    (dir + "/lan.nix")
    (dir + "/machines.nix")
    ../sites/home/fleet.nix
  ]
)
