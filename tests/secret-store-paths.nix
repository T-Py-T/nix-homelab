{
  pkgs,
  nixosSystem,
}:
# ============================================================================
# CHECK: secret settings reject Nix store files
#
# Intent: no secret setting may point into the Nix store, where any local user
# can read it; evaluation must fail instead. The host below sets Paperless's
# admin password the way the old placeholder default did, with
# pkgs.writeText, and the check passes only if the homelab assertion rejects
# exactly that setting. It runs at evaluation time, so
# `nix flake check --no-build` sees it.
# ============================================================================
let
  inherit (pkgs) lib;

  host = nixosSystem {
    modules = [
      ../modules/homelab
      {
        nixpkgs.hostPlatform = pkgs.stdenv.hostPlatform.system;
        system.stateVersion = "25.11";
        homelab = {
          enable = true;
          services.paperless = {
            enable = true;
            passwordFile = pkgs.writeText "paperless-admin-password" "changeme";
          };
        };
      }
    ];
  };

  failedMessages = map (a: a.message) (builtins.filter (a: !a.assertion) host.config.assertions);
  expected = "homelab.services.paperless.passwordFile points into the Nix store";
in
assert lib.assertMsg (builtins.any (lib.hasPrefix expected) failedMessages)
  "expected an assertion starting with '${expected}', got: ${builtins.toJSON failedMessages}";
pkgs.runCommand "secret-store-paths" { } "touch $out"
