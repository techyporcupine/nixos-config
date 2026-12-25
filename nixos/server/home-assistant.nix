{
  pkgs,
  config,
  lib,
  inputs,
  ...
}: let
  cfg = config.tp.server.home-assistant;
in {
  options.tp.server.home-assistant = {
    enable = lib.mkEnableOption "Enable Home Assistant";
  };

  config = lib.mkIf cfg.enable {
    virtualisation.oci-containers.containers = {
      homeassistant = {
        volumes = ["/home/${config.tp.username}/hass:/config" "/home/${config.tp.username}/hass-ssh:/root/.ssh" "/run/dbus:/run/dbus:ro"];
        environment.TZ = "America/New_York";
        image = "ghcr.io/home-assistant/home-assistant:stable";
        extraOptions = [
          "--network=host"
          "--pull=newer"
          #"--device=/dev/ttyUSB0"
          "--cap-add=NET_ADMIN"
          "--cap-add=NET_RAW"
        ];
      };
      voice-support = {
        image = "ghcr.io/ohf-voice/app-voice-support-standalone:latest";
        autoStart = true;
        ports = ["0.0.0.0:10900:10900"];
        volumes = ["/home/${config.tp.username}/voice-support:/data"];
        extraOptions = [
          "--pull=newer"
        ];
      };
      rtlamr2mqtt = {
        image = "docker.io/allangood/rtlamr2mqtt:latest";
        autoStart = true;
        volumes = ["/home/${config.tp.username}/rtlamr/rtlamr2mqtt.yaml:/etc/rtlamr2mqtt.yaml:ro"];
        extraOptions = [
          "--device=/dev/bus/usb"
          "--pull=newer"
        ];
      };
      rethink = {
        image = "rethink:local";
        autoStart = true;
        ports = [
          "10.15.16.41:443:443" # ThinQ2 HTTPS provisioning
          "10.15.16.41:8883:8883" # ThinQ2 MQTTS (steady-state data)
          "10.15.16.41:44401:44401" # management (optional)
        ];
        volumes = [
          "/home/${config.tp.username}/rethink:/app/data"
        ];
        extraOptions = [
          #"--pull=newer"
          "--pull=never"
        ];
      };
    };
    systemd.tmpfiles.rules = [
      "d /home/${config.tp.username}/voice-support 0755 root root -"
      "d /home/${config.tp.username}/rtlamr 0755 root root -"
      "d /home/${config.tp.username}/rethink 0755 ${config.tp.username} ${config.tp.username} -"
    ];
    environment.systemPackages = with pkgs; [
      net-snmp
    ];
    services.traefik.dynamicConfigOptions.http = {
      routers = {
        homeassistantext = {
          rule = "Host(`home.cb-tech.me`)";
          service = "homeassistant";
          entrypoints = ["websecure"];
          tls.domains = [{main = "home.cb-tech.me";}];
          tls.certResolver = "cloudflare";
        };
        z2m = {
          rule = "Host(`z2m.local.cb-tech.me`)";
          service = "z2m";
          entrypoints = ["websecure"];
          middlewares = ["internal-whitelist"];
          tls.domains = [{main = "local.cb-tech.me";} {sans = ["*.local.cb-tech.me"];}];
          tls.certResolver = "cloudflare";
        };
      };
      services.homeassistant = {loadBalancer.servers = [{url = "http://localhost:8124";}];};
      services.z2m = {loadBalancer.servers = [{url = "http://localhost:8091";}];};
    };
    # All the fun networking config
    systemd.network.networks."30-vlan16-iot" = {
      # Blocking routes and dns on vlan16 so routing issues dont happen.
      matchConfig.Name = "ens19";
      networkConfig.DHCP = "ipv4";
      dhcpV4Config = {
        UseRoutes = false;
        UseDNS = false;
      };
    };
    systemd.network.networks."40-vlan8-thread" = {
      # Set up v108 so it only does v6 routing (gonna be used for Thread)
      matchConfig.Name = "ens20";
      networkConfig = {
        DHCP = "no";
        IPv6AcceptRA = true;
        LinkLocalAddressing = "ipv6";
      };
      ipv6AcceptRAConfig = {
        UseGateway = false; # prevents a second IPv6 default route
        UseDNS = false;
      };
    };
    boot.kernel.sysctl = {
      "net.ipv6.conf.ens20.accept_ra" = 2;
      "net.ipv6.conf.ens20.accept_ra_rt_info_max_plen" = 64;
      "net.ipv6.conf.ens20.accept_ra_defrtr" = 0;
    };
    networking.firewall = {
      allowedTCPPorts = [
        1883
      ];
      interfaces."ens18" = {
        allowedTCPPorts = [
          # Homekit
          51827
          # Z2M
          8091
          # Matter
          5540
          # Schluter
          9533
          # Temp ports
          8124
          10900 # voice-support
        ];
        allowedUDPPorts = [
          # Homekit
          5353
          # Matter
          5540
        ];
      };
      #interfaces."vlan124" = {
      #  allowedTCPPorts = [
      #    # Homekit
      #    51827
      #    # Matter
      #    8482
      #    5540
      #  ];
      #  allowedUDPPorts = [
      #    # Homekit
      #    5353
      #    # Matter
      #    5540
      #  ];
      #};
    };
  };
}
