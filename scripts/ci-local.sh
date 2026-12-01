#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

if ! command -v nix >/dev/null 2>&1; then
  echo "nix is required on PATH" >&2
  exit 1
fi

export NIX_CONFIG="${NIX_CONFIG:-experimental-features = nix-command flakes}"

# Evaluate every host and check; --no-build alone would only evaluate the
# treefmt check, so a badly formatted file would still pass.
nix flake check --no-build --print-build-logs

# Build the treefmt check: it fails when any tracked file is not formatted.
system="$(nix eval --impure --raw --expr builtins.currentSystem)"
nix build ".#checks.${system}.treefmt" --no-link --print-build-logs
