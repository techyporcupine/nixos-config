{
  pkgs,
  config,
  lib,
  ...
}: let
  cfg = config.tp.server.syncthing;
  stateDir = "/var/lib/syncthing";
  guiAddress = "127.0.0.1:${toString cfg.port}";

  # Offers each person's documents directory as a folder named MEMBER-documents.
  # Folders that exist are left alone, so changes made in the web UI last.
  addFolders = pkgs.writeShellApplication {
    name = "syncthing-add-folders";
    runtimeInputs = [pkgs.curl pkgs.jq pkgs.libxml2];
    text = ''
      umask 0077
      {
        printf 'X-API-Key: '
        xmllint --xpath 'string(configuration/gui/apikey)' ${stateDir}/config.xml
      } > "$RUNTIME_DIRECTORY/headers"

      api() {
        curl -sS --noproxy '*' --retry 30 --retry-delay 1 --retry-connrefused \
          -H "@$RUNTIME_DIRECTORY/headers" "$@"
      }

      url=http://${guiAddress}/rest/config/folders
      shopt -s nullglob
      for dir in ${cfg.lakeDir}/*/home/documents; do
        member=''${dir#${cfg.lakeDir}/}
        member=''${member%%/*}
        id="$member-documents"
        status=$(api -o /dev/null -w '%{http_code}' "$url/$id")
        case $status in
          200) ;;
          404)
            jq -n --arg id "$id" --arg path "$dir" '{id: $id, label: $id, path: $path}' \
              | api --fail-with-body --json @- "$url"
            echo "added folder $id at $dir"
            ;;
          *)
            echo "unexpected status $status for folder $id" >&2
            exit 1
            ;;
        esac
      done
    '';
  };
in {
  options.tp.server.syncthing = {
    enable = lib.mkEnableOption "Syncthing for each person's documents in the data lake";
    port = lib.mkOption {
      type = lib.types.port;
      default = 8384;
      description = "Loopback port of the web UI.";
    };
    host = lib.mkOption {
      type = lib.types.str;
      default = "sync.local.cb-tech.me";
      description = "Hostname of the web UI.";
    };
    lakeDir = lib.mkOption {
      type = lib.types.str;
      default = "/srv/lake";
      description = "Directory that contains MEMBER/home/documents for each person.";
    };
    guiPasswordFile = lib.mkOption {
      type = lib.types.str;
      default = "/var/secrets/syncthing-gui-password";
      description = "File with the web UI password. Syncthing does not start without it.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.tp.server.attache.enable;
        message = "tp.server.syncthing runs as the attache user, so it needs tp.server.attache.";
      }
    ];

    services.syncthing = {
      enable = true;
      # Attaché writes to the same directories. One shared account means each can always
      # change the other's files.
      user = "attache";
      group = "lake";
      dataDir = stateDir;
      configDir = stateDir;
      inherit guiAddress;
      guiPasswordFile = "/run/credentials/syncthing-init.service/gui-password";
      openDefaultPorts = true;
      # Devices and folders name people, and this repository is public. They are kept in stateDir.
      overrideDevices = false;
      overrideFolders = false;
      settings = {
        gui.user = "admin";
        options = {
          # Devices connect directly, at home or over a VPN
          globalAnnounceEnabled = false;
          relaysEnabled = false;
          natEnabled = false;
          urAccepted = -1;
        };
        defaults.folder = {
          ignorePerms = true;
          versioning = {
            type = "staggered";
            params.maxAge = toString (90 * 24 * 60 * 60);
          };
        };
      };
    };

    # Atty must not read Syncthing's private key or API key
    services.attache.settings.sandbox.hidden_paths = ["${stateDir}/"];

    systemd.services.syncthing = {
      unitConfig = {
        RequiresMountsFor = cfg.lakeDir;
        # Without a password, anyone who can reach the web UI could change what is synced
        AssertPathExists = cfg.guiPasswordFile;
      };
      serviceConfig = {
        StateDirectory = baseNameOf stateDir;
        StateDirectoryMode = "0700";
        UMask = "0027";
        ProtectSystem = "strict";
        ProtectHome = true;
        ReadWritePaths = [cfg.lakeDir];
        InaccessiblePaths = [
          "-/var/lib/attache"
          "-/var/cache/attache-scripts"
          "-/run/oblivigate"
        ];
      };
    };

    systemd.services.syncthing-init.serviceConfig.LoadCredential = "gui-password:${cfg.guiPasswordFile}";

    systemd.services.syncthing-folders = {
      description = "Offer each person's documents in Syncthing";
      wantedBy = ["multi-user.target"];
      requires = ["syncthing.service"];
      # syncthing-init sets the defaults that new folders get
      after = ["syncthing.service" "syncthing-init.service"];
      serviceConfig = {
        Type = "oneshot";
        User = "attache";
        Group = "lake";
        RuntimeDirectory = "syncthing-folders";
        RuntimeDirectoryMode = "0700";
        ExecStart = lib.getExe addFolders;
      };
    };

    services.traefik.dynamicConfigOptions.http = {
      routers.syncthing = {
        rule = "Host(`${cfg.host}`)";
        service = "syncthing";
        entrypoints = ["websecure"];
        middlewares = ["internal-whitelist"];
        tls.domains = [{main = "local.cb-tech.me";} {sans = ["*.local.cb-tech.me"];}];
        tls.certResolver = "cloudflare";
      };
      services.syncthing.loadBalancer = {
        servers = [{url = "http://${guiAddress}";}];
        # Syncthing on a loopback address refuses requests for any other hostname
        passHostHeader = false;
      };
    };
  };
}
