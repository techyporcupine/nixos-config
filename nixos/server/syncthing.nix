{
  pkgs,
  config,
  lib,
  ...
}: let
  cfg = config.tp.server.syncthing;
  stateDir = "/var/lib/syncthing";
  # Only the attache user can reach this socket. There is no web page.
  socket = "${stateDir}/gui.sock";

  # Everyone who has a home directory in the lake gets a syncthing directory beside it
  makeDirs = pkgs.writeShellScript "syncthing-make-dirs" ''
    for home in ${cfg.lakeDir}/*/home; do
      dir=$(dirname "$home")/syncthing
      if [[ -d $home && ! -e $dir ]]; then
        install -d -o root -g lake -m 2775 "$dir"
      fi
    done
  '';

  # Offers each person's syncthing directory as a folder named MEMBER-syncthing.
  # Folders that exist are left alone, so changes made with "syncthing cli" last.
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
        curl -sS --unix-socket ${socket} --retry 30 --retry-delay 1 --retry-connrefused \
          -H "@$RUNTIME_DIRECTORY/headers" "$@"
      }

      url=http://localhost/rest/config/folders
      shopt -s nullglob
      for dir in ${cfg.lakeDir}/*/syncthing; do
        member=''${dir#${cfg.lakeDir}/}
        member=''${member%%/*}
        id="$member-syncthing"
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
    enable = lib.mkEnableOption "Syncthing for each person's directory in the data lake";
    lakeDir = lib.mkOption {
      type = lib.types.str;
      default = "/srv/lake";
      description = "Directory that contains MEMBER/home for each person.";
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
      # Atty writes to the synced directories. One shared account means each can always
      # change the other's files.
      user = "attache";
      group = "lake";
      dataDir = stateDir;
      configDir = stateDir;
      guiAddress = "unix://${socket}";
      openDefaultPorts = true;
      # Devices and folders name people, and this repository is public. They are kept in stateDir.
      overrideDevices = false;
      overrideFolders = false;
      settings = {
        # Lets "syncthing cli" find the socket. It does not understand the unix:// form.
        gui.address = socket;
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

    services.attache.settings.sandbox = {
      writable_paths = ["${cfg.lakeDir}/{member}/syncthing"];
      # Syncthing's private key, API key and socket
      hidden_paths = ["${stateDir}/"];
    };

    systemd.services.syncthing-dirs = {
      description = "Create each person's Syncthing directory";
      wantedBy = ["multi-user.target"];
      before = ["attache.service"];
      unitConfig.RequiresMountsFor = cfg.lakeDir;
      serviceConfig = {
        Type = "oneshot";
        ExecStart = makeDirs;
      };
    };

    # Its sandbox makes a directory writable only if the directory exists when it starts
    systemd.services.attache-cron = {
      wants = ["syncthing-dirs.service"];
      after = ["syncthing-dirs.service"];
    };

    systemd.services.syncthing = {
      unitConfig.RequiresMountsFor = cfg.lakeDir;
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

    systemd.services.syncthing-folders = {
      description = "Offer each person's directory in Syncthing";
      wantedBy = ["multi-user.target"];
      requires = ["syncthing.service"];
      unitConfig.RequiresMountsFor = cfg.lakeDir;
      # syncthing-init sets the defaults that new folders get
      after = ["syncthing.service" "syncthing-init.service" "syncthing-dirs.service"];
      serviceConfig = {
        Type = "oneshot";
        User = config.services.syncthing.user;
        Group = "lake";
        RuntimeDirectory = "syncthing-folders";
        RuntimeDirectoryMode = "0700";
        ExecStart = lib.getExe addFolders;
      };
    };
  };
}
