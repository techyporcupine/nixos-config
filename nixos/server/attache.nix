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
  pi = inputs.nix-ai-tools.packages.${pkgs.stdenv.hostPlatform.system}.pi;
  oblivigatePort = config.services.oblivigate.proxyPort;
  fesnyngPort = config.tp.server.fesnyng.port;
  noProxyList = "localhost,127.0.0.1,::1,10.15.0.11";
  promptsDir = "/run/attache-prompts";
  skillsDir = "/run/attache-skills";
  scriptsDir = "/var/cache/attache-scripts";
  cronDir = "${scriptsDir}/cron";

  # nextRun LINE SINCE prints when a one-time crontab line is first due after SINCE, in seconds.
  # It fails for lines that do not name one exact date.
  nextRun = ''
    nextRun() {
      local m h d mo w cmd y t
      read -r m h d mo w cmd <<< "$1"
      [[ "$m $h $d $mo $w" =~ ^[0-9]+\ [0-9]+\ [0-9]+\ [0-9]+\ \*$ ]] || return 1
      [[ $cmd =~ \#[[:space:]]*once[[:space:]]*$ ]] || return 1
      y=$(date -d "@$2" +%Y)
      for y in "$y" $((y + 1)); do
        t=$(date -d "$y-$mo-$d $h:$m" +%s 2>/dev/null) || continue
        if ((t > $2)); then echo "$t"; return; fi
      done
      return 1
    }
  '';

  # A record in this directory holds the crontab line of a one-time job that has not finished.
  runningDir = "${cronDir}/running";

  # Start one-time jobs again that were interrupted, then ones that were missed.
  # Every one-time job was still due when the crontab last changed, so one that should have run
  # since then was missed, for example during a reboot.
  cronStart = pkgs.writeShellScript "attache-cron-start" ''
    ${nextRun}
    since=$(stat -c %Y ${cronDir}/crontab)
    for record in ${runningDir}/*; do
      [[ -f $record ]] || continue
      line=$(<"$record")
      # A line still in the crontab was stopped before it started.
      if [[ -z $line ]] || grep -qxF -- "$line" ${cronDir}/crontab; then
        rm -f "$record"
      else
        /etc/attache/cron-shell --resume "$record"
      fi
    done
    mapfile -t lines < ${cronDir}/crontab
    for line in "''${lines[@]}"; do
      due=$(nextRun "$line" "$since") || continue
      if ((due <= $(date +%s))); then
        echo "$(date '+%F %T') missed at $(date -d "@$due" '+%F %T'), starting late" >> ${cronDir}/cron.log
        read -r _ _ _ _ _ job <<< "$line"
        /etc/attache/cron-shell -c "$job"
      fi
    done
    exec ${lib.getExe pkgs.supercronic} -quiet -inotify ${cronDir}/crontab
  '';

  notifyUser = pkgs.writeShellScriptBin "notify-user" ''
    exec ${lib.getExe config.services.attache.package} notify-user "$@"
  '';

  # supercronic runs each scheduled job as: cronShell -c COMMAND
  cronShell = pkgs.writeShellScript "attache-cron-shell" ''
    set -o pipefail
    log=${cronDir}/cron.log
    record=
    if [[ -n $(find "$log" -size +10M 2>/dev/null) ]]; then mv "$log" "$log.1"; fi

    if [[ $1 == --resume ]]; then
      record=$2
      read -r first _ _ _ _ job < "$record"
      if [[ $first == @* ]]; then read -r _ job < "$record"; fi
      echo "$(date '+%F %T') interrupted by a restart, starting again" >> "$log"
    else
      read -r job <<< "$2"
    fi

    if [[ -z $record && $job =~ \#[[:space:]]*once$ ]]; then
      exec 9>>${cronDir}/.lock
      ${pkgs.util-linux}/bin/flock 9
      now=$(date +%s)
      since=$(stat -c %Y ${cronDir}/crontab)
      mapfile -t lines < ${cronDir}/crontab
      # Several lines can have the same command. The one that is due has the latest past date.
      found=
      foundAt=-1
      for i in "''${!lines[@]}"; do
        read -r m h d mo w cmd <<< "''${lines[i]}"
        if [[ $m == @* ]]; then read -r m cmd <<< "''${lines[i]}"; fi
        [[ $cmd == "$job" ]] || continue
        at=$((now - 3600))
        if [[ "$m $h $d $mo $w" =~ ^[0-9]+\ [0-9]+\ [0-9]+\ [0-9]+\ \*$ ]]; then
          at=0
          y=$(date +%Y)
          for y in "$y" $((y - 1)); do
            t=$(date -d "$y-$mo-$d $h:$m" +%s 2>/dev/null) || continue
            if ((t <= now)); then at=$t; break; fi
          done
        fi
        if ((at > foundAt)); then found=$i foundAt=$at; fi
      done
      if [[ -n $found ]]; then
        mkdir -p ${runningDir}
        record=$(mktemp ${runningDir}/XXXXXX)
        printf '%s\n' "''${lines[found]}" > "$record"
        sync "$record"
        unset "lines[found]"
        if ! printf '%s\n' "''${lines[@]}" | CRONTAB_LOCKED=1 ${crontab}/bin/crontab -; then
          rm -f "$record"
          echo "$(date '+%F %T') not started, could not remove one-time job: $job" >> "$log"
          exit 1
        fi
        # Keep the old time, so that a restart still notices other jobs due at the same moment.
        touch -d "@$since" ${cronDir}/crontab
      fi
      exec 9>&-
    fi

    echo "$(date '+%F %T') start: $job" >> "$log"
    # Detached, because after an edit supercronic starts nothing until running jobs finish.
    if [[ -z $record ]]; then
      exec ${pkgs.util-linux}/bin/setsid -f bash -c "$job" >> "$log" 2>&1 < /dev/null
    fi
    # A restart kills the job and this shell together. The pause lets the shell be killed too,
    # before it can remove the record.
    # shellcheck disable=SC2016
    exec ${pkgs.util-linux}/bin/setsid -f bash -c \
      'bash -c "$1"; if (($? > 128)); then sleep 2; fi; rm -f "$2"' \
      attache-once "$job" "$record" >> "$log" 2>&1 < /dev/null
  '';

  # Checks a crontab before installing it, because supercronic exits when it reads a bad line.
  crontab = pkgs.writeShellScriptBin "crontab" ''
    set -euo pipefail
    ${nextRun}
    file=${cronDir}/crontab
    case ''${1-} in
      -l) grep -v '^SHELL=' "$file" || true; exit ;;
      -r) set -- /dev/null ;;
      "" | -) set -- /dev/stdin ;;
      -*) echo "usage: crontab FILE | crontab - | crontab -l | crontab -r" >&2; exit 2 ;;
    esac
    new=$(mktemp ${cronDir}/.crontab.XXXXXX)
    trap 'rm -f "$new"' EXIT
    { echo "SHELL=/etc/attache/cron-shell"; grep -v '^SHELL=' "$1" || true; } > "$new"
    # A sixth field would be a year, and supercronic loops forever once that year has passed.
    if grep -nE '^[[:space:]]*([0-9*][^[:space:]]*[[:space:]]+){5}[0-9*/,-]+[[:space:]]' "$new" >&2; then
      echo "crontab: use exactly five time fields: minute hour day month weekday" >&2
      exit 1
    fi
    if ! out=$(${lib.getExe pkgs.supercronic} -test "$new" 2>&1); then
      echo "crontab: not installed: $out" >&2
      exit 1
    fi
    if [[ -z ''${CRONTAB_LOCKED-} ]]; then
      exec 9>>${cronDir}/.lock
      ${pkgs.util-linux}/bin/flock 9
    fi
    cp "$file" "$file.previous"
    cat "$new" > "$file"
    if [[ -z ''${CRONTAB_LOCKED-} ]]; then
      while IFS= read -r line; do
        if due=$(nextRun "$line" "$(date +%s)"); then
          echo "One-time job will run $(date -d "@$due" '+%A %F at %H:%M'): $line"
        fi
      done < "$new"
    fi
  '';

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
    pkgs.uv
    pkgs.nodejs
    pkgs.pnpm
    pkgs.go
    pkgs.cargo
    pkgs.rustc
    pkgs.gcc
    pkgs.bashInteractive
    crontab
    notifyUser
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
    (pkgs.callPackage ../pkgs/hab {})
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
    skillsSource = lib.mkOption {
      type = lib.types.str;
      default = "${config.users.users.${config.tp.username}.home}/nixos-config/nixos/server/attache-skills";
      defaultText = lib.literalMD "`nixos/server/attache-skills` in the main user's `~/nixos-config` checkout";
      description = "Directory of agent skills on the host, shared by everyone. Edits apply without a rebuild.";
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
        # pi needs a token for the proxy, but only scripts use Home Assistant.
        "attache.pi".rules = [];
        # A package that a script downloads gets the same access.
        "attache.scripts".rules = import ./ha-access.nix;
      };
      tokens = {
        "attache-scripts" = {
          grants = ["attache.scripts"];
          # Scheduled jobs keep the token that was current when attache-cron started.
          ttl = "365d";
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
      # Attaché's tests check what this version of pi sends to the model server.
      package = inputs.attache.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
        env = (old.env or {}) // {ATTACHE_TEST_PI = lib.getExe pi;};
      });
      # Must define ATTACHE_OIDC_CLIENT_SECRET (and ATTACHE_HA_VOICE_TOKEN) as 0600 root:root.
      # When camofox is enabled, also load its environment file for CAMOFOX_ACCESS_KEY (stripped before spawning pi).
      environmentFile =
        ["/var/secrets/attache-env"]
        ++ lib.optionals camofoxCfg.enable [camofoxCfg.environmentFile];
      extraPath = [
        pi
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
          skills_dir = skillsDir;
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
              # Sockets that would let a script see any person's browser or, by asking systemd
              # for a user session, start programs outside the sandbox.
              "/nix/var/nix/daemon-socket/"
              "/run/dbus/"
            ]
            ++ lib.optionals camofoxCfg.enable (map (n: "/run/camofox-${toString n}/") (lib.genList (i: i + 1) camofoxCfg.instances));
          proxy_token_file = "/run/oblivigate/tokens/attache-scripts";
          env = {
            PATH = lib.makeBinPath scriptTools;
            HOME = "${scriptsDir}/home";
            TMPDIR = "${scriptsDir}/tmp";
            HA_URL = "https://home.cb-tech.me";
            HAB_URL = "https://home.cb-tech.me";
            # oblivigate replaces this with the real token, which nothing here can read.
            HAB_TOKEN = "placeholder";
            HAB_SKIP_UPDATE_CHECK = "1";
            ATTACHE_NOTIFY_SOCKET = "/var/lib/attache/runtime/notify.sock";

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
            # pnpm counts minutes, and skips install scripts by default.
            pnpm_config_minimum_release_age = "10080";
            UV_EXCLUDE_NEWER = "7 days";
            UV_NO_BUILD = "1";
            UV_PYTHON_DOWNLOADS = "never";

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
              # smart-proxy turns an effort that the loaded model lacks into the closest one it has.
              compat = {
                supportsDeveloperRole = false;
                thinkingFormat = "chat-template";
                chatTemplateKwargs = {
                  enable_thinking."$var" = "thinking.enabled";
                  reasoning_effort."$var" = "thinking.effort";
                  preserve_thinking = true;
                };
              };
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
              context_window = 131072;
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
      "d ${cronDir} 0750 attache attache -"
      "f ${cronDir}/crontab 0640 attache attache -"
      # attache-cron's sandbox hides the sockets of conversations, but only if this exists when it starts.
      "d /var/lib/attache/runtime 0750 attache attache -"
      "d /var/lib/attache/runtime/conversations 0700 attache attache -"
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

    environment.etc."attache/cron-shell".source = cronShell;

    # Runs the crontab that Atty edits. The scheduler itself is inside the sandbox, so its jobs are too.
    # Separate from attache.service, so restarting Attaché does not stop a long job.
    systemd.services.attache-cron = {
      description = "Scheduled jobs for Attaché";
      wantedBy = ["multi-user.target"];
      after = ["oblivigate.service" "attache.service"];
      wants = ["oblivigate.service"];
      unitConfig.RequiresMountsFor = "/srv/lake";
      path = [pkgs.bash pkgs.bubblewrap];
      serviceConfig = {
        User = "attache";
        Group = "attache";
        LoadCredential = "members.json:/var/secrets/attache-members.json";
        ExecStart = lib.escapeShellArgs [
          (lib.getExe config.services.attache.package)
          "jail-shell"
          "--config"
          ((pkgs.formats.json {}).generate "attache.json" config.services.attache.settings)
          "--cwd"
          cronDir
          "--"
          cronStart
        ];
        Restart = "always";
        RestartSec = 10;
        ReadWritePaths = ["/srv/lake"];
        CacheDirectory = baseNameOf scriptsDir;
        CacheDirectoryMode = "0750";
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        ProtectClock = true;
        LockPersonality = true;
        RestrictRealtime = true;
        UMask = "0027";
        OOMPolicy = "continue";
        OOMScoreAdjust = 500;
        CPUWeight = 50;
      };
    };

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
        # Scripts may use whatever is free. Under pressure, other services get the processor first,
        # and running out of memory stops a script rather than all of Attaché.
        OOMPolicy = "continue";
        CPUWeight = 50;
        # A bind mount, because the attache user cannot follow a symlink into a private home directory.
        # The leading "-" lets Attaché start with its default prompts if the checkout is missing.
        BindReadOnlyPaths = [
          "-${cfg.promptsSource}:${promptsDir}"
          "-${cfg.skillsSource}:${skillsDir}"
        ];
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
