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
        #ports = [
        #  "10.15.16.41:443:443" # ThinQ2 HTTPS provisioning
        #  "10.15.16.41:8883:8883" # ThinQ2 MQTTS (steady-state data)
        #  "10.15.16.41:44401:44401" # management (optional)
        #];
        volumes = [
          "/home/${config.tp.username}/rethink:/app/data"
        ];
        extraOptions = [
          #"--pull=newer"
          "--pull=never"
          "--network=iot_macvlan"
          "--ip=10.15.16.41"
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
    boot.kernel.sysctl."net.ipv6.conf.ens19.disable_ipv6" = 1;
    networking.networkmanager.unmanaged = ["interface-name:ens19"];

    systemd.services.podman-rethink = {
      after = ["init-podman-iot-macvlan.service"];
      requires = ["init-podman-iot-macvlan.service"];
    };

    systemd.services.init-podman-iot-macvlan = {
      description = "Create Podman macvlan network for VLAN 16";
      after = ["network-online.target"];
      wants = ["network-online.target"];
      wantedBy = ["multi-user.target"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      path = [pkgs.podman pkgs.iproute2];
      script = ''
        ip link set ens19 up
        if ! podman network exists iot_macvlan; then
          podman network create \
            -d macvlan \
            --subnet=10.15.16.0/24 \
            --gateway=10.15.16.1 \
            -o parent=ens19 \
            iot_macvlan
        fi
      '';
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
