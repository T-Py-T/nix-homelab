{
  lib,
  config,
  ...
}:
# ============================================================================
# SERVICE: Plausible
#
# Privacy-friendly web analytics.
#
# NOTE: `secretKeybaseFile` is read at runtime from
# /run/secrets/plausible-secret-keybase by default; provision it before
# activation.
# ============================================================================
let
  service = "plausible";
  cfg = config.homelab.services.${service};
  hl = config.homelab;
in
{
  options.homelab.services.${service} = {
    enable = lib.mkEnableOption "Enable ${service}";

    url = lib.mkOption {
      type = lib.types.str;
      default = "numbers.${hl.baseDomain}";
    };
    secretKeybaseFile = lib.mkOption {
      type = lib.types.path;
      default = "/run/secrets/plausible-secret-keybase";
      description = ''
        Runtime file holding Plausible's secret key base: at least 64
        characters, for example from `openssl rand -base64 64`. Provision it
        outside the Nix store before activation.
      '';
    };

    homepage.name = lib.mkOption {
      type = lib.types.str;
      default = "Plausible";
    };
    homepage.description = lib.mkOption {
      type = lib.types.str;
      default = "Open-source web analytics platform";
    };
    homepage.icon = lib.mkOption {
      type = lib.types.str;
      default = "plausible.svg";
    };
    homepage.category = lib.mkOption {
      type = lib.types.str;
      default = "Observability";
    };
  };

  config = lib.mkIf cfg.enable {
    homelab.secretFiles."homelab.services.plausible.secretKeybaseFile" = cfg.secretKeybaseFile;

    services.plausible = {
      enable = true;
      server = {
        baseUrl = "https://${cfg.url}";
        secretKeybaseFile = cfg.secretKeybaseFile;
      };
    };

    services.caddy.virtualHosts."${cfg.url}".extraConfig = ''
      ${hl.mkCaddyTls}
      reverse_proxy http://${config.services.plausible.server.listenAddress}:${toString config.services.plausible.server.port}
    '';
  };
}
