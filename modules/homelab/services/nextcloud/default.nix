{
  config,
  lib,
  pkgs,
  ...
}:
# ============================================================================
# SERVICE: Nextcloud
#
# File storage and collaboration. The NixOS module runs an internal nginx
# (here on 127.0.0.1:8009) which Caddy reverse-proxies to; TLS is terminated
# at Caddy, so `https`/`overwriteprotocol` are set accordingly.
#
# NixOS no longer creates an admin account at install time. After the first
# activation, create one with:
#   nextcloud-occ user:add <username>
#   nextcloud-occ group:adduser admin <username>
# ============================================================================
let
  service = "nextcloud";
  cfg = config.homelab.services.${service};
  hl = config.homelab;
  port = 8009;
  adminRemoved = ''
    NixOS no longer creates the Nextcloud admin account. After the first
    activation, run nextcloud-occ user:add <username> and
    nextcloud-occ group:adduser admin <username>.
  '';
in
{
  imports = [
    (lib.mkRemovedOptionModule [ "homelab" "services" service "admin" "username" ] adminRemoved)
    (lib.mkRemovedOptionModule [ "homelab" "services" service "admin" "passwordFile" ] adminRemoved)
  ];

  options.homelab.services.${service} = {
    enable = lib.mkEnableOption "Enable ${service}";

    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "${hl.mounts.data}/Nextcloud";
    };
    url = lib.mkOption {
      type = lib.types.str;
      default = "cloud.${hl.baseDomain}";
    };
    monitoredServices = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "phpfpm-nextcloud" ];
    };
    homepage.name = lib.mkOption {
      type = lib.types.str;
      default = "Nextcloud";
    };
    homepage.description = lib.mkOption {
      type = lib.types.str;
      default = "Enterprise File Storage and Collaboration";
    };
    homepage.icon = lib.mkOption {
      type = lib.types.str;
      default = "nextcloud.svg";
    };
    homepage.category = lib.mkOption {
      type = lib.types.str;
      default = "Services";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.tmpfiles.rules = [
      "d ${cfg.dataDir} 0775 nextcloud ${hl.group} - -"
    ];

    services.nginx.virtualHosts."nix-nextcloud".listen = [
      {
        addr = "127.0.0.1";
        inherit port;
      }
    ];

    fileSystems."${config.services.nextcloud.home}/data" = {
      device = cfg.dataDir;
      fsType = "none";
      options = [ "bind" ];
    };

    services.nextcloud = {
      enable = true;
      hostName = "nix-nextcloud";
      package = pkgs.nextcloud33;
      database.createLocally = true;
      configureRedis = true;
      maxUploadSize = "16G";
      https = true;
      autoUpdateApps.enable = true;
      extraAppsEnable = true;
      extraApps = with config.services.nextcloud.package.packages.apps; {
        inherit
          calendar
          contacts
          notes
          tasks
          ;
      };
      settings = {
        overwriteprotocol = "https";
        default_phone_region = "US";
      };
      config = {
        dbtype = "pgsql";
      };
    };

    services.caddy.virtualHosts."${cfg.url}".extraConfig = ''
      ${hl.mkCaddyTls}
      reverse_proxy http://127.0.0.1:${toString port}
    '';
  };
}
