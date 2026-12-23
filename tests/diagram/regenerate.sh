#!/usr/bin/env bash
# Rewrites each test site's diagram.svg from what demarc.lib.diagram draws now.
set -euo pipefail
cd "$(dirname "$0")/../.."

draw() {
  nix eval --raw --impure --expr "let demarc = (builtins.getFlake \"path:$PWD\").lib; in demarc.diagram (demarc.evalSite [ $2 ])" >"tests/sites/$1/diagram.svg"
}

draw home "./tests/sites/home/lan.nix ./tests/sites/home/machines.nix ./tests/sites/home/fleet.nix"
draw flat "./tests/sites/flat/site.nix"
draw small "./tests/sites/small/site.nix"
draw tagged "./tests/sites/tagged/site.nix"
