{
  pkgs,
  nixosSystem,
}:
# ============================================================================
# CHECK: secret settings reject Nix store files
#
# Intent: no secret setting may point into the Nix store, where any local user
# can read it; evaluation must fail instead. The first host sets Paperless's
# admin password the way the old placeholder default did, with
# pkgs.writeText, and reading the setting must fail. The second host keeps the
# /run/secrets default, and reading it must succeed, so the first failure is
# the store-path rejection and not a broken host. It runs at evaluation time,
# so `nix flake check --no-build` sees it.
# ============================================================================
let
  inherit (pkgs) lib;

  paperlessPasswordFile =
    extra:
    (nixosSystem {
      modules = [
        ../modules/homelab
        {
          nixpkgs.hostPlatform = pkgs.stdenv.hostPlatform.system;
          system.stateVersion = "25.11";
          homelab = {
            enable = true;
            services.paperless = {
              enable = true;
            }
            // extra;
          };
        }
      ];
    }).config.homelab.services.paperless.passwordFile;

  # tryEval catches the module system's type-check throw. toString forces the
  # value without deepSeq, which would walk a whole derivation if one slipped
  # through and overflow the stack instead of failing the check.
  read = file: builtins.tryEval (toString file);
  storeFile = read (paperlessPasswordFile {
    passwordFile = pkgs.writeText "paperless-admin-password" "changeme";
  });
  runtimeFile = read (paperlessPasswordFile { });
in
assert lib.assertMsg (!storeFile.success) "a pkgs.writeText secret file was accepted";
assert lib.assertMsg (
  runtimeFile.success && runtimeFile.value == "/run/secrets/paperless-admin-password"
) "the /run/secrets default did not evaluate";
pkgs.runCommand "secret-store-paths" { } "touch $out"
