{
  config,
  lib,
  ...
}: let
  cfg = config.tp.server.oblivigate;
in {
  options.tp.server.oblivigate = {
    enable = lib.mkEnableOption "oblivigate credential-injecting HTTPS proxy";
    proxyPort = lib.mkOption {
      type = lib.types.port;
      default = 8119;
      description = "Loopback TCP port for the oblivigate HTTPS forward proxy.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.oblivigate = {
      enable = true;
      proxyPort = cfg.proxyPort;
      # Must define HA_TOKEN (and any future hosted API keys) as 0600 root:root.
      environmentFile = "/var/secrets/oblivigate-env";
      defaultGrants = [];
      anonymousGrants = [];
      hosts."home.cb-tech.me" = {
        secret_name = "home_assistant";
        header_name = "Authorization";
        header_value = "Bearer {secret}";
        websocket_auth = builtins.toJSON {
          type = "auth";
          access_token = "{secret}";
        };
      };
      secrets.home_assistant = "env:HA_TOKEN";
    };
  };
}
