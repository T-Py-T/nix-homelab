{
  lib,
  pkgs,
  config,
  ...
}:
# ============================================================================
# SERVICE: Forgejo Actions runner (+ Attic binary cache)
#
# A CI runner registered against a Forgejo instance, plus an Attic binary cache
# to speed up Nix-based CI. Both are optional building blocks for a self-hosted
# CI setup.
#
# NixOS runs the runner through `services.forgejo-runner`, which connects with
# a UUID and token pair instead of registering itself. Create the pair in
# Forgejo (Site administration > Actions > Runners, or
# `forgejo forgejo-cli actions register`), set `uuid`, and put only the token
# in `tokenFile`. A runner registered by the old `services.gitea-actions-runner`
# keeps both values in /var/lib/gitea-runner/default/.runner.
#
# NOTE: `atticTokenFile` is read at runtime from /run/secrets/attic-token.env
# by default; provision it before activation.
# ============================================================================
let
  service = "forgejo-runner";
  cfg = config.homelab.services.${service};
  hl = config.homelab;
in
{
  imports = [
    (lib.mkRemovedOptionModule [ "homelab" "services" service "runnerName" ] ''
      Forgejo runners no longer report a name; Forgejo shows the name given
      when the runner's UUID and token pair was created.
    '')
  ];

  options.homelab.services.${service} = {
    enable = lib.mkEnableOption "Enable ${service}";

    forgejoUrl = lib.mkOption {
      type = lib.types.str;
      default = "git.${hl.baseDomain}";
      example = "git.foo.bar";
    };
    monitoredServices = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "forgejo-runner-default" ];
    };
    uuid = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "c9e50be9-a7c3-4aee-ba35-624c4ff8c519";
      description = "UUID of the runner, from its UUID and token pair in Forgejo.";
    };
    tokenFile = lib.mkOption {
      type = lib.types.nullOr lib.types.externalPath;
      default = null;
      example = "/run/secrets/forgejo-runner-token";
      description = ''
        Runtime file holding only the runner token from its UUID and token
        pair. The file must be provisioned separately and must not be stored
        in the Nix store.
      '';
    };
    atticTokenFile = lib.mkOption {
      type = lib.types.path;
      default = "/run/secrets/attic-token.env";
      description = ''
        Runtime EnvironmentFile with ATTIC_SERVER_TOKEN_RS256_SECRET_BASE64,
        the base64 RS256 key Attic signs tokens with. Provision it outside the
        Nix store before activation.
      '';
    };
    atticUrl = lib.mkOption {
      type = lib.types.str;
      default = "cache.${hl.baseDomain}";
    };
    atticPort = lib.mkOption {
      type = lib.types.port;
      # Not Attic's upstream 8080: SABnzbd already listens there on the same host.
      default = 8090;
      description = "Local port the Attic binary cache listens on behind Caddy.";
    };
  };

  config = lib.mkIf cfg.enable {
    homelab.secretFiles."homelab.services.forgejo-runner.tokenFile" = cfg.tokenFile;
    homelab.secretFiles."homelab.services.forgejo-runner.atticTokenFile" = cfg.atticTokenFile;

    assertions = [
      {
        assertion = cfg.uuid != null && cfg.tokenFile != null;
        message = "homelab.services.forgejo-runner.uuid and tokenFile must be set when the Forgejo runner is enabled";
      }
    ];

    virtualisation.podman.enable = true;

    services.atticd = {
      enable = true;
      environmentFile = cfg.atticTokenFile;
      settings = {
        listen = "127.0.0.1:${toString cfg.atticPort}";
        allowed-hosts = [ cfg.atticUrl ];
        api-endpoint = "https://${cfg.atticUrl}/";
        jwt = { };
      };
    };

    services.caddy.virtualHosts."${cfg.atticUrl}".extraConfig = ''
      ${hl.mkCaddyTls}
      reverse_proxy http://${toString config.services.atticd.settings.listen}
      request_body {
        max_size 50GB
      }
    '';

    services.forgejo-runner.instances.default = {
      enable = true;
      settings = {
        server.connections.default = {
          url = "https://${cfg.forgejoUrl}";
          inherit (cfg) uuid;
        };
        runner = {
          capacity = 2;
          labels = [
            "debian-latest:docker://node:current-trixie"
            "buildah:docker://quay.io/containers/buildah:latest"
          ];
        };
      };
      secrets.server.connections.default.token_url = cfg.tokenFile;
      hostPackages = with pkgs; [
        nodejs
        buildah
        fuse-overlayfs
        bash
        coreutils
        curl
        gawk
        gitMinimal
        gnused
        wget
      ];
    };
  };
}
