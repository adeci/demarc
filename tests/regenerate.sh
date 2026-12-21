#!/usr/bin/env bash
# Rewrites each test site's evaluated.json from what the site evaluates to now.
set -euo pipefail
cd "$(dirname "$0")/.."

evaluate() {
  nix eval --json --impure --expr "(builtins.getFlake \"path:$PWD\").lib.evalSite [ $1 ]" | jq -S .
}

evaluate "./tests/sites/home/lan.nix ./tests/sites/home/machines.nix ./tests/sites/home/fleet.nix" >tests/sites/home/evaluated.json
evaluate "./tests/sites/flat/site.nix" >tests/sites/flat/evaluated.json
