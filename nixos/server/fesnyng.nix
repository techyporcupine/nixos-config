{
  config,
  lib,
  ...
}: let
  cfg = config.tp.server.fesnyng;
  searxng = config.tp.server.searxng;
in {
  options.tp.server.fesnyng = {
    enable = lib.mkEnableOption "fesnyng, a search router across free search API allowances";
    port = lib.mkOption {
      type = lib.types.port;
      default = 5335;
      description = "Loopback port fesnyng listens on.";
    };
    embedUrl = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = "http://10.15.0.11:5349/v1/embeddings";
      description = "Embeddings endpoint used to pick relevant passages from fetched pages; null ranks by keywords only.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.fesnyng = {
      enable = true;
      # Must define EXA_API_KEY, TAVILY_API_KEY and BRAVE_API_KEY
      environmentFile = "/var/secrets/fesnyng-env";
      settings = {
        listen = "127.0.0.1:${toString cfg.port}";
        excerpts = lib.optionalAttrs (cfg.embedUrl != null) {
          embed_url = cfg.embedUrl;
          embed_model = "embeddinggemma-2";
        };
        # Budgets sit about 10% under each free allowance: Exa's $10 at
        # $0.007 a search, Tavily's 1,000 credits, Brave's $5 at $5 per 1,000.
        providers =
          [
            {
              type = "exa";
              api_key_env = "EXA_API_KEY";
              monthly_budget = 1280;
            }
            {
              type = "tavily";
              api_key_env = "TAVILY_API_KEY";
              monthly_budget = 900;
            }
            {
              type = "brave_llm_context";
              api_key_env = "BRAVE_API_KEY";
              monthly_budget = 900;
            }
          ]
          ++ lib.optional searxng.enable {
            name = "searxng";
            type = "searxng";
            url = "http://127.0.0.1:${toString searxng.port}/search";
            fallback = true;
            # SearXNG returns one-line snippets; build excerpts from the pages.
            fetch_pages = true;
          };
      };
    };

    services.traefik.dynamicConfigOptions.http = {
      routers = {
        fesnyng = {
          rule = "Host(`fesnyng.local.cb-tech.me`)";
          service = "fesnyng";
          entrypoints = ["websecure"];
          middlewares = ["internal-whitelist"];
          tls.domains = [{main = "local.cb-tech.me";} {sans = ["*.local.cb-tech.me"];}];
          tls.certResolver = "cloudflare";
        };
      };
      services.fesnyng = {loadBalancer.servers = [{url = "http://127.0.0.1:${toString cfg.port}";}];};
    };
  };
}
