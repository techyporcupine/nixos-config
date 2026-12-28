{
  config,
  lib,
  pkgs,
  inputs,
  ...
}: let
  cfg = config.tp.server.attache;
  camofoxCfg = config.tp.server.camofox;
  camofoxUnits = map (n: "camofox-${toString n}.service") (lib.genList (i: i + 1) camofoxCfg.instances);
  oblivigatePort = config.services.oblivigate.proxyPort;
  fesnyngPort = config.tp.server.fesnyng.port;
  noProxyList = "localhost,127.0.0.1,::1,10.15.0.11";
  promptsDir = "/run/attache-prompts";
  scriptsDir = "/var/cache/attache-scripts";

  # What Atty's scripts can use. Common libraries are here so that fewer have to be downloaded.
  scriptTools = [
    (pkgs.python3.withPackages (ps: [
      ps.beautifulsoup4
      ps.icalendar
      ps.lxml
      ps.openpyxl
      ps.pip
      ps.pypdf
      ps.python-dateutil
      ps.pyyaml
      ps.requests
    ]))
    pkgs.nodejs
    pkgs.go
    pkgs.cargo
    pkgs.rustc
    pkgs.gcc
    pkgs.bashInteractive
    pkgs.coreutils
    pkgs.curl
    pkgs.diffutils
    pkgs.duckdb
    pkgs.fd
    pkgs.findutils
    pkgs.gawk
    pkgs.gnugrep
    pkgs.gnused
    pkgs.gnutar
    pkgs.gzip
    pkgs.jq
    pkgs.ripgrep
    pkgs.sqlite
  ];
in {
  options.tp.server.attache = {
    enable = lib.mkEnableOption "Attaché household AI agent gateway and web chat application";
    port = lib.mkOption {
      type = lib.types.port;
      default = 8085;
      description = "Loopback port Attaché listens on.";
    };
    host = lib.mkOption {
      type = lib.types.str;
      default = "attache.local.cb-tech.me";
      description = "HTTPS hostname served by Traefik for Attaché.";
    };
    smartProxyUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://10.15.0.11:5349";
      description = "Base URL of nitrogen's smart-proxy router.";
    };
    oidcIssuerUrl = lib.mkOption {
      type = lib.types.str;
      default = "https://auth.cb-tech.me/application/o/attache/";
      description = "Authentik OpenID Connect issuer URL for Attaché.";
    };
    oidcClientId = lib.mkOption {
      type = lib.types.str;
      default = "attache";
      description = "Authentik OpenID Connect client ID for Attaché.";
    };
    promptsSource = lib.mkOption {
      type = lib.types.str;
      default = "${config.users.users.${config.tp.username}.home}/nixos-config/nixos/server/attache-prompts";
      defaultText = lib.literalMD "`nixos/server/attache-prompts` in the main user's `~/nixos-config` checkout";
      description = "Directory of prompt files on the host. Edits apply without a rebuild.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.services.oblivigate.enable && oblivigatePort != null;
        message = "tp.server.attache requires tp.server.oblivigate.enable with a non-null proxyPort.";
      }
    ];

    services.oblivigate = {
      grants = {
        "attache.gateway".rules = [
          {
            host = "home.cb-tech.me";
            methods = ["POST"];
            paths = [
              "/api/services/assist_satellite/announce"
              "/api/services/assist_satellite/start_conversation"
              "/api/services/select/select_option"
              "/api/services/script/attache_end_listening"
              # Phones with the Home Assistant app. Paths match by prefix.
              "/api/services/notify/mobile_app_"
            ];
          }
          {
            # Attaché speaks status phrases only while the satellite is idle.
            host = "home.cb-tech.me";
            methods = ["GET"];
            paths = ["/api/states/assist_satellite."];
          }
        ];
        "attache.pi".rules = [
          {
            host = "home.cb-tech.me";
            methods = ["*"];
          }
        ];
        # Atty's scripts can read everything in Home Assistant and call any service, but not
        # change its configuration. Downloaded packages in a script get the same access.
        "attache.scripts".rules = [
          {
            host = "home.cb-tech.me";
            methods = ["GET"];
            paths = ["/api/"];
          }
          {
            host = "home.cb-tech.me";
            methods = ["POST"];
            paths = ["/api/services/" "/api/template"];
          }
        ];
      };
      tokens = {
        "attache-scripts" = {
          grants = ["attache.scripts"];
          ttl = "30d";
          group = "attache";
        };
        "attache-gateway" = {
          grants = ["attache.gateway"];
          ttl = "30d";
          group = "attache";
        };
        "attache-pi" = {
          grants = ["attache.pi"];
          ttl = "30d";
          group = "attache";
        };
      };
    };

    services.attache = {
      enable = true;
      # Must define ATTACHE_OIDC_CLIENT_SECRET (and ATTACHE_HA_VOICE_TOKEN) as 0600 root:root.
      # When camofox is enabled, also load its environment file for CAMOFOX_ACCESS_KEY (stripped before spawning pi).
      environmentFile =
        ["/var/secrets/attache-env"]
        ++ lib.optionals camofoxCfg.enable [camofoxCfg.environmentFile];
      extraPath = [
        inputs.nix-ai-tools.packages.${pkgs.stdenv.hostPlatform.system}.pi
        pkgs.bash
        pkgs.bubblewrap
        pkgs.ripgrep
        pkgs.fd
        pkgs.duckdb
        pkgs.sqlite
      ];
      settings = {
        listen = "127.0.0.1:${toString cfg.port}";
        external_url = "https://${cfg.host}";
        state_dir = "/var/lib/attache";
        prompts_dir = promptsDir;

        oidc = {
          issuer_url = cfg.oidcIssuerUrl;
          client_id = cfg.oidcClientId;
          client_secret_env = "ATTACHE_OIDC_CLIENT_SECRET";
          redirect_uri = "https://${cfg.host}/auth/callback";
          scopes = ["openid" "profile" "email"];
        };

        # Member names and OIDC username mappings live privately in /var/secrets/attache-members.json,
        # delivered via systemd LoadCredential as $CREDENTIALS_DIRECTORY/members.json.
        members = {
          agent_dir_template = "/var/lib/attache/members/{member}/pi-agent";
          household_agent_dir = "/var/lib/attache/household-agent";
        };

        pi = {
          binary = "pi";
          idle_timeout = "15m";
          tools = "read,bash,edit,write,grep,find,ls";
          provider = "nitrogen";
          model = "smart";
          api_key = "local";
          base_url = "${cfg.smartProxyUrl}/v1";
          proxy_url = "http://127.0.0.1:${toString oblivigatePort}";
          proxy_token_file = "/run/oblivigate/tokens/attache-pi";
          ca_file = "/run/oblivigate/ca.pem";
          ca_bundle_file = "/run/oblivigate/ca-bundle.pem";
          no_proxy = noProxyList;
        };

        sandbox = {
          enabled = true;
          writable_paths = [
            "/srv/lake/{member}/home/documents"
            "/srv/lake/{member}/home/memory"
            "/srv/lake/shared/documents"
            "/srv/lake/shared/memory"
            scriptsDir
          ];
          hidden_paths =
            [
              "/var/secrets"
              "/run/credentials"
              # Sockets that would let a script control host services or the shared browsers.
              "/nix/var/nix/daemon-socket/"
              "/run/dbus/"
            ]
            ++ lib.optionals camofoxCfg.enable (map (n: "/run/camofox-${toString n}/") (lib.genList (i: i + 1) camofoxCfg.instances));
          command_timeout = "15m";
          proxy_token_file = "/run/oblivigate/tokens/attache-scripts";
          env = {
            PATH = lib.makeBinPath scriptTools;
            HOME = "${scriptsDir}/home";
            TMPDIR = "${scriptsDir}/tmp";
            HA_URL = "https://home.cb-tech.me";

            # Public certificate authorities plus oblivigate's own, which it uses for Home Assistant.
            SSL_CERT_FILE = "/run/oblivigate/ca-bundle.pem";
            NIX_SSL_CERT_FILE = "/run/oblivigate/ca-bundle.pem";
            REQUESTS_CA_BUNDLE = "/run/oblivigate/ca-bundle.pem";
            NODE_EXTRA_CA_CERTS = "/run/oblivigate/ca.pem";
            NODE_USE_ENV_PROXY = "1";

            # Lets compiled Python packages from PyPI find the libraries they expect.
            LD_LIBRARY_PATH = lib.makeLibraryPath [pkgs.stdenv.cc.cc.lib pkgs.zlib];

            # Hijacked releases are usually found within days, so install only versions at least
            # a week old, and do not run code from a package while installing it.
            npm_config_min_release_age = "7";
            npm_config_ignore_scripts = "true";
            PIP_UPLOADED_PRIOR_TO = "P7D";
            PIP_ONLY_BINARY = ":all:";
            PIP_REQUIRE_VIRTUALENV = "1";
            PIP_DISABLE_PIP_VERSION_CHECK = "1";

            # Go modules only through the public proxy, which verifies checksums. Cargo has no age setting yet.
            GOPROXY = "https://proxy.golang.org";
            GOTOOLCHAIN = "local";
            GOVCS = "*:off";
          };
        };

        transcripts = {
          member_dir_template = "/srv/lake/{member}/home/conversations";
          household_dir = "/srv/lake/shared/conversations";
        };

        models = {
          smart_proxy_url = cfg.smartProxyUrl;
          default_shared = "medium";
          title_model = "fast";
          title_url = cfg.smartProxyUrl;
          providers = [
            {
              id = "nitrogen";
              name = "Nitrogen";
              base_url = "${cfg.smartProxyUrl}/v1";
              api = "openai-completions";
              api_key = "local";
            }
          ];
          catalog = [
            {
              alias = "medium";
              display_name = "Medium";
              synonyms = ["default" "everyday"];
              provider = "nitrogen";
              model_id = "smart";
              preset = "medium";
              kind = "shared";
              supports_images = true;
              reasoning = true;
              context_window = 131072;
            }
            {
              alias = "smart-pi-think";
              display_name = "Smart";
              synonyms = ["smart" "thinking"];
              provider = "nitrogen";
              model_id = "smart";
              preset = "smart-pi-think";
              kind = "shared";
              supports_images = false;
              reasoning = true;
              context_window = 131072;
              provider_thinking_map = {
                off = "none";
              };
              compat = {
                thinkingFormat = "chat-template";
              };
            }
            {
              alias = "smart-pi";
              display_name = "Smart-no-think";
              synonyms = ["no think" "smart no think"];
              provider = "nitrogen";
              model_id = "smart";
              preset = "smart-pi";
              kind = "shared";
              supports_images = false;
              reasoning = false;
              context_window = 131072;
            }
            {
              alias = "smart-glimmer";
              display_name = "Glimmer";
              synonyms = ["glimmer"];
              provider = "nitrogen";
              model_id = "smart";
              preset = "smart-glimmer";
              kind = "shared";
              supports_images = true;
              reasoning = true;
              context_window = 131072;
            }
            {
              alias = "fast";
              display_name = "Fast";
              synonyms = ["quick"];
              provider = "nitrogen";
              model_id = "fast";
              kind = "conversation";
              supports_images = false;
              reasoning = false;
              context_window = 131072;
            }
          ];
        };

        group_decision = {
          url = cfg.smartProxyUrl;
          model = "d1-2b";
          post_atty_threshold = 0.6;
          general_threshold = 0.9;
          debounce = "2s";
          timeout = "2s";
        };

        voice = {
          token_env = "ATTACHE_HA_VOICE_TOKEN";
          end_listening_script = "script.attache_end_listening";
          proxy_url = "http://127.0.0.1:${toString oblivigatePort}";
          proxy_token_file = "/run/oblivigate/tokens/attache-gateway";
          model_swap_delay = "3s";
          live_spill_timeout = "60s";
          busy_cooldown = "30s";
        };

        home_assistant = {
          url = "https://home.cb-tech.me";
        };

        web_search = {
          url = "http://127.0.0.1:${toString fesnyngPort}";
          mode = "tavily";
        };
      }
      // lib.optionalAttrs camofoxCfg.enable {
        browser = {
          access_key_env = "CAMOFOX_ACCESS_KEY";
          # camofox instance N listens on camofoxCfg.basePort + N; Attaché uses base_port + instance - 1.
          base_port = camofoxCfg.basePort + 1;
          vnc_socket_template = "/run/camofox-{instance}/vnc.sock";
          drive_disconnect_expiry = "5m";
          keep_alive_interval = "60s";
        };
      };
    };

    systemd.tmpfiles.rules = [
      "d ${scriptsDir}/home 0750 attache attache -"
      "d ${scriptsDir}/tmp 0750 attache attache 7d"
    ];

    # Shared group for writable family data lake directories under /srv/lake.
    users.groups.lake = {};
    users.users =
      {
        attache.extraGroups = ["lake"] ++ lib.optionals camofoxCfg.enable ["camofox"];
      }
      // lib.optionalAttrs (config.tp.username != null) {
        ${config.tp.username}.extraGroups = ["lake" "attache"];
      };

    # Lets the main user manage Attaché's files as their owner, without a password or root.
    security.sudo.extraRules = lib.mkIf (config.tp.username != null) [
      {
        users = [config.tp.username];
        runAs = "attache";
        commands = [
          {
            command = "ALL";
            options = ["NOPASSWD"];
          }
        ];
      }
    ];

    systemd.services.attache = {
      after = ["oblivigate.service"] ++ lib.optionals camofoxCfg.enable camofoxUnits;
      wants = ["oblivigate.service"];
      unitConfig.RequiresMountsFor = "/srv/lake";
      environment = {
        SSL_CERT_FILE = "/run/oblivigate/ca-bundle.pem";
        NO_PROXY = noProxyList;
        no_proxy = noProxyList;
      };
      serviceConfig = {
        LoadCredential = "members.json:/var/secrets/attache-members.json";
        ReadWritePaths = ["/var/lib/attache" "/srv/lake"];
        CacheDirectory = baseNameOf scriptsDir;
        CacheDirectoryMode = "0750";
        # Limits for Attaché, its agents and their scripts together. With "continue", running out
        # of memory kills the largest script instead of stopping Attaché.
        MemoryHigh = "3G";
        MemoryMax = "4G";
        MemorySwapMax = "1G";
        OOMPolicy = "continue";
        TasksMax = 1024;
        CPUQuota = "400%";
        CPUWeight = 50;
        # A bind mount, because the attache user cannot follow a symlink into a private home directory.
        # The leading "-" lets Attaché start with its default prompts if the checkout is missing.
        BindReadOnlyPaths = ["-${cfg.promptsSource}:${promptsDir}"];
      };
    };

    services.traefik.dynamicConfigOptions.http = {
      routers.attache = {
        rule = "Host(`${cfg.host}`)";
        service = "attache";
        entrypoints = ["websecure"];
        middlewares = ["internal-whitelist"];
        tls.domains = [{main = "local.cb-tech.me";} {sans = ["*.local.cb-tech.me"];}];
        tls.certResolver = "cloudflare";
      };
      services.attache.loadBalancer = {
        servers = [{url = "http://127.0.0.1:${toString cfg.port}";}];
        responseForwarding.flushInterval = "-1";
      };
    };
  };
}
