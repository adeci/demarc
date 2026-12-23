#!/usr/bin/env bash
# Rewrites what the tests compare against, each test site's evaluated.json and the home router's files, from what they are now.
set -euo pipefail
cd "$(dirname "$0")/.."

evaluate() {
  nix eval --json --impure --expr "(builtins.getFlake \"path:$PWD\").lib.evalSite [ $1 ]" | jq -S .
}

evaluate "./tests/sites/home/lan.nix ./tests/sites/home/machines.nix ./tests/sites/home/fleet.nix" >tests/sites/home/evaluated.json
evaluate "./tests/sites/flat/site.nix" >tests/sites/flat/evaluated.json
evaluate "./tests/sites/small/site.nix" >tests/sites/small/evaluated.json

rm -rf tests/sites/home/router
cp -r --no-preserve=mode "$(nix build --no-link --print-out-paths "path:$PWD#checks.x86_64-linux.router-home.rendered")" tests/sites/home/router
