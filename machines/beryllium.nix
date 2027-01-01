{
  config,
  lib,
  pkgs,
  inputs,
  ...
}: {
  # Machine: beryllium
  # Purpose: per-machine Nix configuration and local overrides for 'beryllium'.
  tp.nix.enable = true;
  system.stateVersion = "24.11";
  tp.hm.home.stateVersion = "24.11";
  nixpkgs = {
    config = {
      permittedInsecurePackages = [
        #"openssl-1.1.1w"
      ];
      packageOverrides = pkgs: {
        intel-vaapi-driver = pkgs.intel-vaapi-driver.override {enableHybridCodec = true;};
      };
    };
  };

  # User account
  tp.username = "beryllium";
  tp.fullName = "beryllium";
  # Jailed AI agent sessions (leash) on Jonathan's laptops; one key per laptop.
  users.users.beryllium.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEja5Mk0/oTHPU+FPLk1AFVn3NoCtOKUY/Z+S36OPSNj leash-lappy386-beryllium"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDZ1/7R6qhhedFd8aaIH1wWKcN/QlqIz03DHpbXYV+LX leash-work-beryllium"
  ];

  # Can view and control the camofox browsers over VNC
  users.users.beryllium.extraGroups = ["camofox"];

  # Boot & disks
  tp.disks = {
    enable = true;
  };
  services.fstrim.enable = true;

  # System features
  tp.system = {
    enable = true;
  };

  # Networking
  networking.hostName = "beryllium";
  tp.networking = {
    enable = true;
    avahi = true; # mDNS
  };
  # Additional networking (VLAN trunk for this host)
  #networking = {
  #  vlans = {
  #    vlan124 = {
  #      id = 124;
  #      interface = "ens18";
  #    };
  #  };
  #  interfaces = {
  #    vlan124.useDHCP = false; # dont get DHCP from existing over trunk
  #  };
  #};

  # Timezone
  # Timezone forced to local region for scheduled tasks and logs
  time = {
    timeZone = lib.mkForce "America/New_York";
  };

  # Services hosted or enabled on this machine (many services live here)
  tp.server = {
    minecraft.enable = false;
    minecraft.broccoli-bloc = false;
    traefik.enable = true;
    vaultwarden.enable = true;
    uptime-kuma.enable = true;
    virtualisation.enable = true;
    virtualisation.containers.enable = true;
    home-assistant.enable = true;
    unifi.enable = true;
    immich.enable = true;
    # Retired in favor of Proxmox's nightly OffSitePBS root-disk snapshot (via qemu-guest-agent)
    backups.client.enable = false;
    jellyfin.enable = true;
    beszel = {
      server.enable = true;
      client = {
        enable = true;
        sshKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINiQASN4BziJ9E1RwymKo5KKri6PBC4UP76YASLDZfrr";
      };
    };
    grafana = {
      enable = false;
    };
    librenms.enable = false;
    matrix.enable = true;
    authentik.enable = true;
    n8n.enable = false;
    searxng.enable = true;
    fesnyng.enable = true;
    oblivigate.enable = true;
    attache.enable = true;
    paseo-relay.enable = true;
    camofox.enable = true;
    syncthing.enable = true;
  };

  tp.rtl-sdr.enable = true;

  # Each Home Assistant update leaves a ~2.5 GB image behind
  virtualisation.podman.autoPrune = {
    enable = true;
    dates = "weekly";
    flags = ["--all"];
  };

  services.journald.settings.Journal.SystemMaxUse = "500M";

  # Lets Proxmox freeze filesystems for consistent backups and shut the VM down cleanly
  services.qemuGuest.enable = true;

  # Text corpus for the family agent, on its own virtual disk that Proxmox leaves
  # out of backups. Formatted by hand once (mkfs.btrfs -L lake on the whole disk).
  # Services that use it should set RequiresMountsFor = "/srv/lake".
  fileSystems."/srv/lake" = {
    device = "/dev/disk/by-label/lake";
    fsType = "btrfs";
    options = ["compress-force=zstd" "noatime" "nofail"];
  };

  services.wyoming.openwakeword = {
    enable = true;
    uri = "tcp://0.0.0.0:10400";
    threshold = 0.5;
    triggerLevel = 1;
    refractorySeconds = 2;
    customModelsDirectories = ["/home/${config.tp.username}/openwakewordmodels"];
    extraArgs = [];
  };

  power.ups = {
    enable = true;
    mode = "standalone";
    package = pkgs.nut.override {withApcModbus = true;};
    # section: The upsd UPS declarations: ups.conf
    # this UPS device is named UPS-1.
    ups."smt1500" = {
      # driver name from https://networkupstools.org/stable-hcl.html
      driver = "apc_modbus";

      # usbhid-ups driver always use value "auto"
      port = "auto";
      directives = [
        "ignorelb"
        "override.battery.charge.low = 20"
      ];
    };

    upsd = {
      listen = [
        {
          address = "127.0.0.1";
          port = 3493;
        }
        {
          address = "::1";
          port = 3493;
        }
        {
          address = "10.15.0.5";
          port = 3493;
        }
      ];
    };

    users."admin" = {
      # A file that contains just the password.
      passwordFile = "/var/secrets/ups-passwd";
      upsmon = "primary";
    };

    # section: The upsmon daemon configuration: upsmon.conf
    upsmon.monitor."smt1500" = {
      system = "smt1500@localhost";
      powerValue = 1;
      user = "admin";
      passwordFile = "/var/secrets/ups-passwd";
      type = "primary";
    };
  };

  networking.firewall = {
    allowedTCPPorts = [
      3493
      10400 # openwakeword
    ];
  };

  # Git identity for home-manager
  tp.hm.programs.git.settings.user.name = "techyporcupine";
  tp.hm.programs.git.settings.user.email = "git@cb-tech.me";

  # Machine-specific packages
  environment.systemPackages = with pkgs; [
    # llama-cpp
    nodejs
  ];

  # Hardware-parameterized LLM packages (commented out by default)
  # services.franken-llama = {
  #   enable = true;
  #   acceleration = "vulkan";
  #   nativeCpu = true;
  #   llguidance = false;
  # };

  # Bootloader + initrd
  boot.loader.systemd-boot.enable = true;

  # Graphics-related packages (VA-API / VDPAU helpers)
  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [
      intel-media-driver # iHD
      intel-vaapi-driver # i965 (legacy)
      libva-vdpau-driver
      libvdpau-va-gl
      vpl-gpu-rt
    ];
    enable32Bit = true;
  };

  # Keep disk swap off (Btrfs on ZFS) and use compressed in-RAM zram instead
  swapDevices = lib.mkForce [];
  zramSwap.enable = true;

  # --- System footer: kernel/initrd/network defaults ---
  # Tunable defaults for kernel/initrd modules and networking. Change only when needed.
  boot.initrd.availableKernelModules = ["xhci_pci" "ahci" "virtio_pci" "virtio_scsi" "usbhid" "usb_storage" "sd_mod" "sr_mod" "rtsx_usb_sdmmc"];
  boot.initrd.kernelModules = [];
  boot.kernelModules = ["kvm-intel"];
  boot.extraModulePackages = [];

  # Enables DHCP on each ethernet and wireless interface. In case of scripted networking
  # (the default) this is the recommended approach. When using systemd-networkd it's
  # still possible to use this option, but it's recommended to use it in conjunction
  # with explicit per-interface declarations with `networking.interfaces.<interface>.useDHCP`.
  networking.useDHCP = lib.mkDefault true;
  # networking.interfaces.enp1s0.useDHCP = lib.mkDefault true;
  # networking.interfaces.wlp2s0.useDHCP = lib.mkDefault true;

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
}
