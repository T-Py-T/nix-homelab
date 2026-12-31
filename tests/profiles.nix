{
  pkgs,
  nixosSystem,
}:
# ============================================================================
# CHECK: profile selection, override precedence, and Caddy ACME TLS directive
#
# Intent: invalid profile or service names must trigger evaluation assertions,
# explicit per-service enable = false must override an enabled profile, and
# enabling ACME must clear mkCaddyTls while leaving internal TLS as default.
# Evaluates at check time so `nix flake check --no-build` sees it.
# ============================================================================
let
  inherit (pkgs) lib;

  mkHomelab =
    extra:
    nixosSystem {
      modules = [
        ../modules/homelab
        {
          nixpkgs.hostPlatform = pkgs.stdenv.hostPlatform.system;
          system.stateVersion = "25.11";
          homelab = {
            enable = true;
            services.enable = true;
          };
        }
        extra
      ];
    };

  failedAssertions = system: lib.filter (a: !(a.assertion or false)) system.config.assertions;

  unknownProfileFailed = failedAssertions (mkHomelab {
    homelab.services.enabledProfiles = [ "not-a-real-profile" ];
  });

  unknownServiceFailed = failedAssertions (mkHomelab {
    homelab.services.profiles.broken = [ "not-a-real-service" ];
    homelab.services.enabledProfiles = [ "broken" ];
  });

  overrideHost = mkHomelab {
    homelab.services.enabledProfiles = [ "core" ];
    homelab.services.grafana.enable = false;
  };

  defaultTlsHost = mkHomelab { };

  acmeTlsHost = mkHomelab {
    homelab.reverseProxy.acme.enable = true;
  };
in
assert lib.assertMsg (lib.any (
  a: lib.hasInfix "unknown profile" (lib.toLower a.message)
) unknownProfileFailed) "unknown profile in enabledProfiles did not trigger a failed assertion";
assert lib.assertMsg (lib.any (
  a: lib.hasInfix "unknown service" (lib.toLower a.message)
) unknownServiceFailed) "unknown service in profiles did not trigger a failed assertion";
assert lib.assertMsg (
  !overrideHost.config.homelab.services.grafana.enable
  && overrideHost.config.homelab.services.prometheus.enable
) "explicit homelab.services.grafana.enable = false did not override the core profile";
assert lib.assertMsg (
  defaultTlsHost.config.homelab.mkCaddyTls == "tls internal"
  && acmeTlsHost.config.homelab.mkCaddyTls == ""
) "homelab.mkCaddyTls should be \"tls internal\" by default and empty when ACME is enabled";
pkgs.runCommand "profiles" { } "touch $out"
