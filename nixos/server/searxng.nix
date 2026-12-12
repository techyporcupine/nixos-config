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
        search = {
          formats = ["html" "json"];
          default_lang = "en-US";
        };
        ui.static_use_hash = true;
        # Merged by name into the default engine list
        engines = lib.mapAttrsToList (name: value: {inherit name;} // value) {
          # Our IP gets a CAPTCHA on every query
          duckduckgo.disabled = true;
          # Wikimedia rejects this build's user agent; fixed upstream in searxng#6870
          wikidata.disabled = true;
          bing.disabled = false;
          # Breaks ties with Bing so Google CSE results lead the top of the list
          "google cse".weight = 1.1;
          # Brave cloaks result URLs against scrapers; upstream marked it inactive in searxng#6971
          brave.disabled = true;
          # News engines that fail on every query from our IP
          "google news".disabled = true;
          reuters.disabled = true;
          # Tor-only engines that fail to load without a Tor proxy
          ahmia.inactive = true;
          torch.inactive = true;
        };
      };
      configureUwsgi = true;
      uwsgiConfig = {
        http = "127.0.0.1:${toString cfg.port}";
        disable-logging = true;
        processes = 2;
        threads = 4;
      };
    };

    # uWSGI hosts only SearXNG on this machine
    systemd.services.uwsgi.serviceConfig.MemoryMax = "512M";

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
