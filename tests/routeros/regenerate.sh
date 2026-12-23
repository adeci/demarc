#!/usr/bin/env bash
# Rewrites the RouterOS scripts, Terraform JSON and secret names recorded for the test sites from what demarc renders now.
set -euo pipefail
cd "$(dirname "$0")/../.."

for site in home flat tagged; do
  rm -rf "tests/sites/$site/routeros"
  cp -r --no-preserve=mode "$(nix build --no-link --print-out-paths "path:$PWD#checks.x86_64-linux.routeros-$site.rendered")" "tests/sites/$site/routeros"
done
