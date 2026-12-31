{
  pkgs,
  nixosSystem,
}:
# ============================================================================
# CHECK: Caddy reverse_proxy upstreams follow configured service ports
#
# Intent: overriding a service's port (or address) must update its Caddy
# reverse_proxy target rather than pointing at a stale hardcoded default.
# Covers Sonarr, Radarr, Lidarr, Prowlarr, Deluge, Navidrome, and Uptime Kuma.
# Evaluates at check time so `nix flake check --no-build` catches drift.
# ============================================================================
let
  inherit (pkgs) lib;

  host = nixosSystem {
    modules = [
      ../modules/homelab
      {
        nixpkgs.hostPlatform = pkgs.stdenv.hostPlatform.system;
        system.stateVersion = "25.11";
        fileSystems."/" = {
          device = "nodev";
          fsType = "ext4";
        };
        boot.loader.grub.device = "nodev";
        homelab = {
          enable = true;
          baseDomain = "home.lan";
          services = {
            enable = true;
            sonarr.enable = true;
            radarr.enable = true;
            lidarr.enable = true;
            prowlarr.enable = true;
            deluge.enable = true;
            navidrome.enable = true;
            uptime-kuma = {
              enable = true;
              listenPort = 3999;
            };
          };
        };

        services.sonarr.settings.server.port = 18989;
        services.radarr.settings.server.port = 17878;
        services.lidarr.settings.server.port = 18686;
        services.prowlarr.settings.server.port = 19696;
        services.deluge.web.port = 18112;
        services.navidrome.settings = {
          Address = "127.0.0.2";
          Port = 14533;
        };
      }
    ];
  };

  cfg = host.config;
  vhosts = cfg.services.caddy.virtualHosts;

  hasProxyLine =
    vhost: target:
    lib.elem "reverse_proxy ${target}" (lib.splitString "\n" vhosts.${vhost}.extraConfig);

  failedAssertions = lib.filter (a: !(a.assertion or false)) cfg.assertions;
in
assert lib.assertMsg (failedAssertions == [ ])
  "custom-port host failed assertions: ${toString (map (a: a.message) failedAssertions)}";
assert lib.assertMsg (hasProxyLine "sonarr.home.lan" "http://127.0.0.1:18989")
  "Sonarr Caddy upstream did not follow services.sonarr.settings.server.port (got: ${
    vhosts."sonarr.home.lan".extraConfig
  })";
assert lib.assertMsg (hasProxyLine "radarr.home.lan" "http://127.0.0.1:17878")
  "Radarr Caddy upstream did not follow services.radarr.settings.server.port (got: ${
    vhosts."radarr.home.lan".extraConfig
  })";
assert lib.assertMsg (hasProxyLine "lidarr.home.lan" "http://127.0.0.1:18686")
  "Lidarr Caddy upstream did not follow services.lidarr.settings.server.port (got: ${
    vhosts."lidarr.home.lan".extraConfig
  })";
assert lib.assertMsg (hasProxyLine "prowlarr.home.lan" "http://127.0.0.1:19696")
  "Prowlarr Caddy upstream did not follow services.prowlarr.settings.server.port (got: ${
    vhosts."prowlarr.home.lan".extraConfig
  })";
assert lib.assertMsg (hasProxyLine "deluge.home.lan" "http://127.0.0.1:18112")
  "Deluge Caddy upstream did not follow services.deluge.web.port (got: ${
    vhosts."deluge.home.lan".extraConfig
  })";
assert lib.assertMsg (hasProxyLine "music.home.lan" "http://127.0.0.2:14533")
  "Navidrome Caddy upstream did not follow services.navidrome.settings (got: ${
    vhosts."music.home.lan".extraConfig
  })";
assert lib.assertMsg
  (
    cfg.services.uptime-kuma.settings.PORT == "3999"
    && hasProxyLine "uptime.home.lan" "http://127.0.0.1:3999"
  )
  "Uptime Kuma Caddy upstream did not follow homelab.services.uptime-kuma.listenPort (got: ${
    vhosts."uptime.home.lan".extraConfig
  })";
pkgs.runCommand "caddy-upstreams" { } "touch $out"
