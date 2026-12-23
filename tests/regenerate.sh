#!/usr/bin/env bash
# Rewrites what the tests compare against from what demarc gives now: each test site as evaluated, the home router's
# files, the reference of fields, and the MikroTiks' scripts and Terraform.
set -euo pipefail
cd "$(dirname "$0")/.."

evaluate() {
  nix eval --json --impure --expr "(builtins.getFlake \"path:$PWD\").lib.evalSite [ $1 ]" | jq -S .
}

evaluate "./tests/sites/home/lan.nix ./tests/sites/home/machines.nix ./tests/sites/home/fleet.nix" >tests/sites/home/evaluated.json
evaluate "./tests/sites/flat/site.nix" >tests/sites/flat/evaluated.json
evaluate "./tests/sites/small/site.nix" >tests/sites/small/evaluated.json
evaluate "./tests/sites/tagged/site.nix" >tests/sites/tagged/evaluated.json

mkdir -p docs
nix eval --raw "path:$PWD#lib.reference" >docs/site.md

rm -rf tests/sites/home/router
cp -r --no-preserve=mode "$(nix build --no-link --print-out-paths "path:$PWD#checks.x86_64-linux.router-home.rendered")" tests/sites/home/router

tests/routeros/regenerate.sh
tests/diagram/regenerate.sh
