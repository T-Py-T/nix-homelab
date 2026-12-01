# Evaluation check for the general host's service wiring. It runs during
# `nix flake check --no-build`: a wrong value throws while the check's
# derivation is evaluated, so nothing needs to be built.
#
# Sources: Homepage rendered only five fixed categories, so the Arr and
# Smart Home services never appeared; LIVEKIT_FULL_ACCESS_HOMESERVERS held the
# Matrix client URL instead of the Matrix server name.
{
  pkgs,
  lib,
  host,
}:
let
  cfg = host.config;

  # Homepage sections as { category = [ service names ]; }.
  sections = lib.foldl' (
    acc: section: acc // lib.mapAttrs (_: map (e: builtins.head (builtins.attrNames e))) section
  ) { } cfg.services.homepage-dashboard.services;
  section = name: lib.sort lib.lessThan (sections.${name} or [ ]);

  livekitFullAccess = cfg.systemd.services.lk-jwt-service.environment.LIVEKIT_FULL_ACCESS_HOMESERVERS;
in
assert lib.assertMsg (
  section "Arr" == [
    "Bazarr"
    "Jellyseerr"
    "Lidarr"
    "Prowlarr"
    "Radarr"
    "Sonarr"
  ]
) "Homepage Arr section lists ${toString (section "Arr")}";
assert lib.assertMsg (
  section "Smart Home" == [
    "Home Assistant"
    "RaspberryMatic"
  ]
) "Homepage Smart Home section lists ${toString (section "Smart Home")}";
assert lib.assertMsg (livekitFullAccess == "home.lan")
  "LIVEKIT_FULL_ACCESS_HOMESERVERS is ${livekitFullAccess}, expected the Matrix server name home.lan";
pkgs.runCommand "service-wiring" { } "touch $out"
