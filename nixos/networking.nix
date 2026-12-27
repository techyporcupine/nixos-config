# Network configuration module
# Configures NetworkManager, firewall rules, Avahi mDNS, and network utilities
{
  pkgs,
  config,
  lib,
  ...
}: let
  cfg = config.tp.networking;
in {
  options.tp.networking = {
    enable = lib.mkEnableOption "TP's network stack";
    avahi = lib.mkEnableOption "Avahi";
  };

  config = lib.mkIf cfg.enable {
    networking = {
      # NetworkManager for easier WiFi/network management (vs manual ifconfig)
      networkmanager.enable = true;
    };

    # Avahi: mDNS/DNS-SD implementation (discovers .local hostnames)
    services.avahi = lib.mkIf cfg.avahi {
      enable = true;
      # Enable mDNS name resolution in NSS (allows resolving .local addresses)
      nssmdns4 = true;
      nssmdns6 = true;
      # Open firewall for mDNS traffic (UDP port 5353)
      openFirewall = true;
    };

    # fix nscd so it doesn't get stopped. Potentially move to systemd-resolved to fix for sure?
    systemd.services.nscd.unitConfig = {
      StartLimitIntervalSec = 0;
    };

    # Workaround for nixpkgs#554650: the unit's sandbox lacks CAP_DAC_OVERRIDE,
    # so avahi cannot unlink its own stale PID file after an unclean stop and
    # then fails forever on "File exists". The "+" prefix runs this rm with
    # full privileges outside the sandbox. Drop once upstream fixes the unit.
    systemd.services.avahi-daemon.serviceConfig.ExecStartPre =
      lib.mkIf cfg.avahi "+${pkgs.coreutils}/bin/rm -f /run/avahi-daemon/pid";

    environment.systemPackages = with pkgs; [
      wirelesstools
      inetutils
      dig
    ];
  };
}
