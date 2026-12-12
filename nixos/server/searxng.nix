{
  pkgs,
  config,
  lib,
  inputs,
  ...
}: let
  cfg = config.tp.server.searxng;
in {
  options.tp.server.searxng = {
    enable = lib.mkEnableOption "Enable SearXNG";
    port = lib.mkOption {
      type = lib.types.port;
      default = 5334;
      description = "Loopback port SearXNG listens on.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.searx = {
      enable = true;
      # Must define SEARXNG_SECRET_KEY
      environmentFile = "/var/secrets/searxng-env";
      settings = {
        use_default_settings = true;
        server = {
          port = cfg.port;
          bind_address = "127.0.0.1";
          secret_key = "$SEARXNG_SECRET_KEY";
          limiter = false;
          public_instance = false;
        };
        search.formats = ["html" "json"];
        ui.static_use_hash = true;
      };
    };

    systemd.services.searx.serviceConfig.MemoryMax = "512M";

    services.traefik.dynamicConfigOptions.http = {
      routers = {
        searxng = {
          rule = "Host(`search.local.cb-tech.me`)";
          service = "searxng";
          entrypoints = ["websecure"];
          middlewares = ["internal-whitelist"];
          tls.domains = [{main = "local.cb-tech.me";} {sans = ["*.local.cb-tech.me"];}];
          tls.certResolver = "cloudflare";
        };
      };
      services.searxng = {loadBalancer.servers = [{url = "http://127.0.0.1:${toString cfg.port}";}];};
    };
  };
}
