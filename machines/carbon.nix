{
  config,
  lib,
  pkgs,
  inputs,
  ...
}: {
  # Machine: carbon
  # Purpose: per-machine Nix configuration and local overrides for 'carbon'.
  # Sections: Nix config, user, disks, system, networking, services, graphics, packages, hardware, footer
  # Notes: 'tp.*' is the project's namespace used across machines for per-host settings.
  tp.nix.enable = true;
  system.stateVersion = "24.11";
  tp.hm.home.stateVersion = "24.11";

  # User account
  tp.username = "techyporcupine";
  tp.fullName = "Caleb";

  # Boot & disks
  tp.disks = {
    enable = true;
  };

  # System features
  tp.system = {
    enable = true;
  };

  # Networking
  networking.hostName = "carbon";
  tp.networking = {
    enable = true;
    avahi = true; # mDNS
  };

  services.lldpd.enable = true;
  networking.networkmanager.wifi.powersave = false;
  #networking.networkmanager.wifi.backend = "iwd";

  # Tune IWD frequency band preferences
  #networking.wireless.iwd.settings = {
  #  Rank = {
  #    BandModifier2_4GHz = 0.7;
  #    BandModifier5GHz = 1.0;
  #    BandModifier6GHz = 1.3;
  #  };
  #};

  services.tailscale = {
    # Enable tailscale mesh network
    enable = true;
    useRoutingFeatures = "client";
  };

  services.netbird.enable = true;

  tp.server.virtualisation.enable = true;

  # Graphics
  tp.graphics = {
    enable = true;
    kitty = true;
    sway = true;
    mako = true;
    gtk = true;
    wofi = true;
    waybar = true;
    mangohud = true;
    # test if stuff breaks
    qt = false;
  };

  # Gaming
  tp.gaming = {
    enable = true;
    graphical = true;
  };

  # Git identity for home-manager
  tp.hm.programs.git.settings.user.name = "techyporcupine";
  tp.hm.programs.git.settings.user.email = "git@cb-tech.me";

  # Per-host firewall exceptions (default: none)
  # KOreader port 9090
  networking.firewall.allowedTCPPorts = [9090 9300];

  # Machine-specific packages
  environment.systemPackages = with pkgs; [
    yt-dlp
    blisp
    nodejs
    fw-ectool
    pkgsRocm.blender
    tpm2-tss
    amdgpu_top
    distrobox
    kdePackages.kdenlive
    # handbrake
    calibre-no-speech
    # inputs.companion-satellite.packages.${pkgs.system}.default
    packet
    remmina
    master.esphome
    signal-desktop
    master.opencode
    arduino-ide
    #jetbrains.pycharm
    qrencode
    wireshark
    anki
    ansible
    commet-chat
    ventoy-full-qt
    gparted

    # python packages
    (python3.withPackages (ps:
      with ps; [
        pygame
        pandas
        requests
        beautifulsoup4
        plotly
        matplotlib
        xlsxwriter
        (buildPythonPackage rec {
          pname = "pysimplegui";
          version = "6.4"; # check PyPI for the latest version
          pyproject = true;

          src = fetchPypi {
            inherit pname version;
            hash = "sha256-jbfSqdrcwvT3R/1tErBu/U8nzb8SuobxVUx5zSkFBgI=";
          };

          build-system = [setuptools];
          dependencies = [tkinter];
          doCheck = false;
        })
      ]))
  ];

  nixpkgs.overlays = [
    (final: prev: {
      moodle = prev.moodle.overrideAttrs (oldAttrs: rec {
        version = "5.0.0"; # Specify your target 4.x version
        src = prev.fetchFromGitHub {
          owner = "moodle";
          repo = "moodle";
          rev = "v${version}";
          hash = "sha256-QaMf0IQu7vx8sLl4zQMBpgjxd1AJyPyWiUSYvWFHC8o=";
        };
      });
    })
  ];

  services.moodle.enable = false;
  services.moodle = {
    # Override the virtual host to listen on a custom port (e.g., 8080)
    virtualHost = {
      hostName = "localhost";
    };
    initialPassword = "changeme";
  };

  programs.wireshark.enable = true;

  programs.kdeconnect.enable = true;

  programs.virt-manager.enable = true;
  virtualisation.libvirtd.enable = true;

  programs.ydotool.enable = true;

  virtualisation.virtualbox.host.enable = true;
  users.extraGroups.vboxusers.members = ["user-with-access-to-virtualbox"];

  users.users.${config.tp.username} = {
    extraGroups = ["ydotool"];
  };
  programs.nix-ld.enable = true;

  virtualisation.spiceUSBRedirection.enable = true;

  programs.obs-studio = {
    enable = true;
    plugins = with pkgs.obs-studio-plugins; [
      #distroav
    ];
  };

  hardware.amdgpu.opencl.enable = true;
  nixpkgs.config.rocmSupport = true;

  # Hardware-parameterized LLM packages (commented out by default)
  # services.franken-llama = {
  #   enable = true;
  #   acceleration = "rocm";
  #   nativeCpu = true;
  #   llguidance = false;
  # };

  nixpkgs.config.permittedInsecurePackages = [
    "electron-39.8.10" # bitwarden
    "ventoy-qt5-1.1.18"
  ];

  # Enable PCSCD for Yubikey
  services.pcscd.enable = true;

  hardware.opentabletdriver.enable = true;

  # Printer Drivers
  services.printing.drivers = [
    pkgs.tp.cups-kyodialog
    pkgs.cups-brother-hll2350dw
  ];

  # Enable power-profiles-daemon for power profile management
  services.power-profiles-daemon.enable = true;

  # Enable Thunderbolt (USB4)
  services.hardware.bolt.enable = true;

  # Force use of Zen kernel
  boot.kernelPackages = lib.mkForce pkgs.linuxPackages_zen;

  boot.binfmt.emulatedSystems = ["aarch64-linux"];

  # FIXME: When installing this flake, comment out the following 5 lines until you have rebooted into the new system and decide you want secure boot!
  # boot.loader.systemd-boot.enable = lib.mkForce false;
  # boot.lanzaboote = {
  #   enable = true;
  #   pkiBundle = "/etc/secureboot";
  # };

  boot = {
    # Set resume offset for swapfile and turn off AMD ABM.
    kernelParams = [
      "resume_offset=533760"
      "amdgpu.abmlevel=0"
    ];
    # Specify device to get the resume swapfile from
    resumeDevice = "/dev/disk/by-label/nixos";
  };

  # Enable 6GHz
  hardware.wirelessRegulatoryDatabase = true;
  boot.extraModprobeConfig = ''
    options cfg80211 ieee80211_regdom=US
    options mt7921e disable_aspm=y
  '';

  services.logind.settings.Login.HandleLidSwitch = "suspend-then-hibernate";

  # Set to hibernate after some time
  systemd.sleep.settings.Sleep = {
    HibernateDelaySec = "2days";
  };

  # --- System footer: kernel/initrd/network defaults ---
  # These options set kernel/initrd modules, default networking behavior, and host platform.
  # Edit only if you understand implications for boot or device support.
  boot.initrd.availableKernelModules = ["xhci_pci" "usb_storage" "uas" "sd_mod" "thunderbolt" "nvme"];
  boot.initrd.kernelModules = [];
  boot.kernelModules = ["kvm-amd"];
  boot.extraModulePackages = [];

  hardware.enableRedistributableFirmware = lib.mkDefault true;

  # Enables DHCP on each ethernet and wireless interface. In case of scripted networking
  # (the default) this is the recommended approach. When using systemd-networkd it's
  # still possible to use this option, but it's recommended to use it in conjunction
  # with explicit per-interface declarations with `networking.interfaces.<interface>.useDHCP`.
  networking.useDHCP = lib.mkDefault true;
  # networking.interfaces.eno1.useDHCP = lib.mkDefault true;
  # networking.interfaces.wlp2s0.useDHCP = lib.mkDefault true;

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
  hardware.cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
}
