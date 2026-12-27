{
  config,
  lib,
  pkgs,
  inputs,
  ...
}: let
  cfg = config.tp.server.camofox;
  camoufox = pkgs.callPackage "${inputs.camoufox-nix}/packages/camoufox-bin/package.nix" {};
  camofox-browser = pkgs.callPackage ../pkgs/camofox-browser {inherit camoufox;};

  instances = lib.genList (i: i + 1) cfg.instances;
  forInstances = f: lib.listToAttrs (map (n: let v = f n; in lib.nameValuePair v.name v.value) instances);

  name = n: "camofox-${toString n}";
  display = n: ":${toString (100 + n)}";
  runDir = n: "/run/${name n}";

  hardening = {
    NoNewPrivileges = true;
    ProtectSystem = "strict";
    ProtectHome = true;
    PrivateDevices = true;
    ProtectKernelTunables = true;
    ProtectKernelModules = true;
    ProtectControlGroups = true;
    UMask = "0077";
    Slice = "camofox.slice";
    OOMScoreAdjust = 800;
  };
in {
  options.tp.server.camofox = {
    enable = lib.mkEnableOption "numbered, independent camofox-browser instances, each with its own sign-ins and VNC display";
    instances = lib.mkOption {
      type = lib.types.ints.between 1 20;
      default = 5;
      description = "How many instances to run, numbered from 1.";
    };
    basePort = lib.mkOption {
      type = lib.types.port;
      default = 9400;
      description = "Instance N serves its REST API on loopback port basePort + N.";
    };
    resolution = lib.mkOption {
      type = lib.types.strMatching "[0-9]+x[0-9]+";
      default = "1280x800";
      description = "Size of each display and of the browser windows on it.";
    };
    environmentFile = lib.mkOption {
      type = lib.types.str;
      default = "/var/secrets/camofox-env";
      description = "Must define CAMOFOX_ACCESS_KEY, CAMOFOX_API_KEY and CAMOFOX_ADMIN_KEY.";
    };
    memoryHigh = lib.mkOption {
      type = lib.types.str;
      default = "2560M";
      description = "Memory at which all instances together are slowed down.";
    };
    memoryMax = lib.mkOption {
      type = lib.types.str;
      default = "3G";
      description = "Hard memory limit for all instances together.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Members of the camofox group can open every instance's VNC socket
    users.groups = {camofox = {};} // forInstances (n: lib.nameValuePair (name n) {});
    users.users = forInstances (n:
      lib.nameValuePair (name n) {
        isSystemUser = true;
        group = name n;
      });

    systemd.slices.camofox.sliceConfig = {
      MemoryHigh = cfg.memoryHigh;
      MemoryMax = cfg.memoryMax;
    };

    systemd.services =
      forInstances (n:
        lib.nameValuePair "camofox-display-${toString n}" {
          description = "Virtual display and VNC socket for camofox-browser instance ${toString n}";
          wantedBy = ["multi-user.target"];
          path = [pkgs.xauth pkgs.util-linux];
          # The cookie keeps other local users off the display
          preStart = ''
            rm -f ${runDir n}/xauthority
            touch ${runDir n}/xauthority
            xauth -f ${runDir n}/xauthority add ${display n} . "$(mcookie)"
          '';
          postStart = ''
            for _ in $(seq 50); do
              [ -S ${runDir n}/vnc.sock ] && [ -S /tmp/.X11-unix/X${toString (100 + n)} ] && exit 0
              sleep 0.1
            done
            exit 1
          '';
          serviceConfig =
            hardening
            // {
              User = name n;
              Group = "camofox";
              RuntimeDirectory = name n;
              RuntimeDirectoryMode = "0750";
              # The display socket and its lock file
              ReadWritePaths = ["/tmp"];
              ExecStart = lib.concatStringsSep " " [
                "${pkgs.tigervnc}/bin/Xvnc ${display n}"
                "-auth ${runDir n}/xauthority"
                "-geometry ${cfg.resolution} -depth 24"
                "-nolisten tcp"
                "-rfbport -1"
                "-rfbunixpath ${runDir n}/vnc.sock"
                "-rfbunixmode 432" # 0660 in decimal
                "-SecurityTypes None"
                "-AlwaysShared"
                "-AcceptSetDesktopSize=0"
                # Share only copied text, not text that is merely selected
                "-SendPrimary=0"
              ];
              Restart = "always";
              RestartSec = 2;
            };
        })
      // forInstances (n: let
        displayUnit = "camofox-display-${toString n}.service";
      in
        lib.nameValuePair (name n) {
          description = "camofox-browser instance ${toString n}";
          wantedBy = ["multi-user.target"];
          bindsTo = [displayUnit];
          after = [displayUnit "network.target"];
          environment = {
            NODE_ENV = "production";
            # Rebuilt on every start: upstream refuses a cache left by another browser version
            HOME = "/tmp";
            DISPLAY = display n;
            XAUTHORITY = "${runDir n}/xauthority";
            CAMOFOX_PORT = toString (cfg.basePort + n);
            CAMOFOX_BIND_HOST = "127.0.0.1";
            CAMOFOX_PROFILE_DIR = "/var/lib/camofox/${toString n}";
            CAMOFOX_WINDOW = cfg.resolution;
            CAMOFOX_PREWARM = "0";
            CAMOFOX_CRASH_REPORT_ENABLED = "false";
          };
          serviceConfig =
            hardening
            // {
              ExecStart = lib.getExe camofox-browser;
              EnvironmentFile = cfg.environmentFile;
              User = name n;
              Group = name n;
              StateDirectory = "camofox/${toString n}";
              StateDirectoryMode = "0700";
              # In-memory /tmp keeps the browser cache out of disk backups
              PrivateTmp = "disconnected";
              BindReadOnlyPaths = ["/tmp/.X11-unix"];
              # Upstream sums the memory of every Firefox process it can see and
              # restarts its browser past a limit, so hide the other instances
              ProtectProc = "invisible";
              # Only signal the server: it saves sign-ins before closing Firefox
              KillMode = "mixed";
              TimeoutStopSec = 60;
              Restart = "always";
              RestartSec = 5;
            };
        });
  };
}
