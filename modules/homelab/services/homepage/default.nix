{
  config,
  lib,
  ...
}:
# ============================================================================
# SERVICE: Homepage dashboard
#
# A single landing page that automatically lists every enabled homelab
# service, grouped by the `homepage.category` each service declares. Adding a
# new service with homepage metadata makes it show up here with no extra work.
# ============================================================================
let
  service = "homepage-dashboard";
  cfg = config.homelab.services.homepage;
  homelab = config.homelab;
  hl = config.homelab.services;

  # Enabled services that declare homepage metadata.
  listed = lib.attrsets.filterAttrs (
    _name: value: lib.isAttrs value && (value.enable or false) && value ? homepage
  ) hl;

  servicesInCategory =
    category: lib.attrsets.filterAttrs (_name: value: value.homepage.category == category) listed;

  # Every category an enabled service declares gets a section, so a module
  # with a new category (Arr, Smart Home) is never silently dropped. These
  # lead in this order; any others follow alphabetically.
  preferredOrder = [
    "Observability"
    "AI"
    "Media"
    "Downloads"
    "Services"
  ];
  usedCategories = lib.unique (lib.mapAttrsToList (_name: value: value.homepage.category) listed);
  categories =
    builtins.filter (c: builtins.elem c usedCategories) preferredOrder
    ++ lib.sort lib.lessThan (lib.subtractLists preferredOrder usedCategories);
in
{
  options.homelab.services.homepage = {
    enable = lib.mkEnableOption "Enable ${service}";

    listenPort = lib.mkOption {
      type = lib.types.port;
      default = 8082;
    };

    url = lib.mkOption {
      type = lib.types.str;
      default = homelab.baseDomain;
      description = "Homepage is served at the bare base domain by default.";
    };
    monitoredServices = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "homepage-dashboard" ];
    };
  };

  config = lib.mkIf cfg.enable {
    services.homepage-dashboard = {
      enable = true;
      listenPort = cfg.listenPort;
      environmentFiles = [
        (builtins.toFile "homepage.env" "HOMEPAGE_ALLOWED_HOSTS=${cfg.url}")
      ];

      settings = {
        title = "Homelab";
        headerStyle = "clean";
        statusStyle = "dot";
        hideVersion = true;
      };

      services = lib.lists.forEach categories (
        category:
        let
          entries = servicesInCategory category;
        in
        {
          "${category}" = lib.attrsets.mapAttrsToList (name: _: {
            "${hl.${name}.homepage.name}" = {
              icon = hl.${name}.homepage.icon;
              description = hl.${name}.homepage.description;
              href = "https://${hl.${name}.url}";
              siteMonitor = "https://${hl.${name}.url}";
            };
          }) entries;
        }
      );
    };

    services.caddy.virtualHosts."${cfg.url}".extraConfig = ''
      ${homelab.mkCaddyTls}
      reverse_proxy http://127.0.0.1:${toString cfg.listenPort}
    '';
  };
}
