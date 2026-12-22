{
  pkgs,
  config,
  lib,
  inputs,
  ...
}: let
  cfg = config.tp.server.paseo-relay;
  webUiDir = "${inputs.nix-ai-tools.packages.${pkgs.stdenv.hostPlatform.system}.paseo}/libexec/paseo/packages/server/dist/server/web-ui";
in {
  options.tp.server.paseo-relay = {
    enable = lib.mkEnableOption "Paseo E2EE relay and static web UI";
    relayPort = lib.mkOption {
      type = lib.types.port;
      default = 4100;
      description = "Loopback port the paseo-relay container publishes.";
    };
    webUiPort = lib.mkOption {
      type = lib.types.port;
      default = 4101;
      description = "Loopback port the static Paseo web UI listens on.";
    };
  };

  config = lib.mkIf cfg.enable {
    virtualisation.oci-containers.containers.paseo-relay = {
      image = "ghcr.io/getpaseo/paseo-relay:latest";
      autoStart = true;
      extraOptions = [
        "--pull=newer"
      ];
      ports = ["127.0.0.1:${toString cfg.relayPort}:4000"];
    };

    systemd.services.paseo-web-ui = {
      description = "Static web UI for Paseo";
      wantedBy = ["multi-user.target"];
      after = ["network.target"];
      serviceConfig = {
        DynamicUser = true;
        ExecStart = "${pkgs.static-web-server}/bin/static-web-server --host 127.0.0.1 --port ${toString cfg.webUiPort} --root ${webUiDir} --page-fallback ${webUiDir}/index.html --compression-static=true --cache-control-headers=false";
        Restart = "on-failure";
        RestartSec = 5;
      };
    };

    services.traefik.dynamicConfigOptions.http = {
      routers = {
        paseo-relay = {
          rule = "Host(`paseo-relay.local.cb-tech.me`)";
          service = "paseo-relay";
          entrypoints = ["websecure"];
          middlewares = ["internal-whitelist"];
          tls.domains = [{main = "local.cb-tech.me";} {sans = ["*.local.cb-tech.me"];}];
          tls.certResolver = "cloudflare";
        };
        paseo = {
          rule = "Host(`paseo.local.cb-tech.me`)";
          service = "paseo";
          entrypoints = ["websecure"];
          middlewares = ["internal-whitelist"];
          tls.domains = [{main = "local.cb-tech.me";} {sans = ["*.local.cb-tech.me"];}];
          tls.certResolver = "cloudflare";
        };
      };
      services = {
        paseo-relay = {loadBalancer.servers = [{url = "http://127.0.0.1:${toString cfg.relayPort}";}];};
        paseo = {loadBalancer.servers = [{url = "http://127.0.0.1:${toString cfg.webUiPort}";}];};
      };
    };
  };
}
