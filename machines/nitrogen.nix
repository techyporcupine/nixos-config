{
  config,
  lib,
  pkgs,
  ...
}: {
  # Machine: nitrogen
  # Purpose: per-machine Nix configuration and local overrides for 'nitrogen'.
  tp.nix.enable = true;
  system.stateVersion = "25.05";
  tp.hm.home.stateVersion = "25.05";
  nixpkgs = {
    config = {
      permittedInsecurePackages = [
        #"openssl-1.1.1w"
      ];
      #packageOverrides = pkgs: {
      #  vaapiIntel = pkgs.vaapiIntel.override {enableHybridCodec = true;};
      #};
    };
  };

  # User account
  tp.username = "nitrogen";
  tp.fullName = "nitrogen";
  # Jailed AI agent sessions (leash) on Jonathan's laptops; one key per laptop.
  users.users.nitrogen.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILC9ekqrKsOueknJeWSFJsZQ3MuLuRK4ZJA6ETWF2h5J leash-lappy386-nitrogen"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILXgxorqtGMdNCfyKr5zjt8XwGPFmBMJOP4rBJGDf9Ii leash-work-nitrogen"
  ];

  # Boot & disks
  tp.disks = {
    enable = true;
  };

  # System features
  tp.system = {
    enable = true;
  };

  # Disable desktop/unnecessary services on this headless server
  services.pipewire.enable = lib.mkForce false;
  security.rtkit.enable = lib.mkForce false;
  hardware.bluetooth.enable = lib.mkForce false;
  services.automatic-timezoned.enable = lib.mkForce false;
  services.upower.enable = lib.mkForce false;

  # Networking
  networking.hostName = "nitrogen";
  tp.networking = {
    enable = true;
    avahi = true; # mDNS
  };

  # Server/client services
  tp.server = {
    llama-server = {
      enable = true;
      smartProxy = let
        # Qwen 3.8 27B's template only accepts low, medium, high (-> xhigh), and xhigh.
        qwen38ParamMap = {
          "chat_template_kwargs.reasoning_effort" = {
            minimal = "low";
            max = "xhigh";
          };
          reasoning_effort = {
            minimal = "low";
            max = "xhigh";
          };
          "reasoning.effort" = {
            minimal = "low";
            max = "xhigh";
          };
        };
      in {
        enable = true;
        candidates = ["smart-glimmer" "smart-qwen" "smart-pi" "smart-pi-think" "inkling" "medium"];
        fallback = "smart-glimmer";
        # Muse Glimmer 1.5's template only accepts low, medium, high, and xhigh. The server turns thinking off for
        # none and off in the request body, but passes a template kwarg straight to the template, which rejects it.
        paramMap."smart-glimmer" = let
          efforts = {
            minimal = "low";
            max = "xhigh";
          };
        in {
          "chat_template_kwargs.reasoning_effort" =
            efforts
            // {
              none = "low";
              off = "low";
            };
          reasoning_effort = efforts;
          "reasoning.effort" = efforts;
        };
        paramMap."smart-qwen" = qwen38ParamMap;
        # smart-pi is RL-trained with thinking disabled; keep clients from turning it back on.
        paramMap."smart-pi" = {
          "chat_template_kwargs.enable_thinking" = {
            "true" = false;
          };
        };
        paramMap."smart-pi-think" = qwen38ParamMap;
        # Qwen 4's template only accepts off, low, high, and xhigh.
        paramMap.medium = {
          "chat_template_kwargs.reasoning_effort" = {
            none = "off";
            minimal = "low";
            medium = "low";
            max = "xhigh";
          };
          reasoning_effort = {
            none = "off";
            minimal = "low";
            medium = "low";
            max = "xhigh";
          };
          "reasoning.effort" = {
            none = "off";
            minimal = "low";
            medium = "low";
            max = "xhigh";
          };
        };
      };
    };
    beszel = {
      client = {
        enable = true;
        sshKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINiQASN4BziJ9E1RwymKo5KKri6PBC4UP76YASLDZfrr";
      };
    };
  };

  # Cap HIP hardware compute queues per llama-server child so four resident models
  # plus Kokoro and Frigate stay below the MI50's 24-queue KFD limit (20/24).
  # Exceeding 24 queues triggers runlist oversubscription and pins the GPU at 100% / 50W idle.
  systemd.user.services.llama-server.environment = {
    GPU_MAX_HW_QUEUES = "2";
  };

  # Hardware-parameterized LLM packages
  # Dual GPU: NVIDIA RTX 3080 Ti (sm_86) + AMD Instinct MI50 (gfx906)
  # Uses dynamic backend loading (GGML_BACKEND_DL) for runtime GPU selection
  services.franken-llama = {
    enable = true;
    acceleration = "dual";
    nativeCpu = true;
    llguidance = true;

    # GPU architecture targets
    cudaCapabilities = ["75" "86"]; # GTX 1650 (sm_75 / Turing), RTX 3080 Ti (sm_86 / Ampere)
    rocmTargets = ["gfx906"]; # MI50 (Vega 20)
  };

  # Graphics (NVIDIA)
  tp.graphics.nvidia.enable = true;

  # Custom GPU Optimization Service for both NVIDIA RTX 3080 Ti and AMD Instinct MI50
  systemd.services.gpu-optimization = {
    description = "Optimize GPU power limits and performance settings";
    wantedBy = ["multi-user.target"];

    # Packaged tools made available to the service shell script environment
    path = [
      config.hardware.nvidia.package # Provides nvidia-smi
      pkgs.pciutils # Provides lspci
      (pkgs.callPackage ../nixos/pkgs/upp.nix {}) # Provides sibradzic's upp tool
      pkgs.gawk # Provides awk
    ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "/home/${config.tp.username}/nixos-config/nixos/graphics/gpu-optimize.sh";
    };
  };

  # GPU Fan Controller for AMD MI50 (reads temp, controls motherboard fan header)
  systemd.services.gpu-fan-control = {
    description = "AMD MI50 GPU Fan Controller";
    after = ["multi-user.target"];
    wantedBy = ["multi-user.target"]; # uncomment to auto-start

    serviceConfig = {
      Type = "simple";
      ExecStart = "${pkgs.callPackage ../nixos/graphics/gpu-fan-control {}}/bin/gpu-fan-control /home/${config.tp.username}/nixos-config/nixos/graphics/gpu-fan-control/gpu-fan-control.conf";
      Restart = "always";
      RestartSec = "5s";
    };
  };

  networking.firewall = {
    allowedTCPPorts = [
      8080
      # frigate web
      8971
      # rtsp/webrtc
      8554
      8555
      # wyoming
      10300
      10301
      10302
    ];
    allowedUDPPorts = [
      # webrtc
      8555
    ];
  };

  # Git identity for home-manager
  tp.hm.programs.git.settings.user.name = "techyporcupine";
  tp.hm.programs.git.settings.user.email = "git@cb-tech.me";

  # Machine-specific packages
  environment.systemPackages = with pkgs; [
    llama-cpp
    python3Packages.huggingface-hub
    rocmPackages.rocminfo
    rocmPackages.rocm-smi
    amdgpu_top
    (pkgs.callPackage ../nixos/pkgs/upp.nix {})
    (pkgs.callPackage ../nixos/graphics/amd {})
  ];

  # Virtualisation & containers (podman backend + OCI container entries)
  virtualisation = {
    podman = {
      enable = true;

      # Create a `docker` alias for podman, to use it as a drop-in replacement
      dockerCompat = true;

      # Required for containers under podman-compose to be able to talk to each other.
      defaultNetwork.settings.dns_enabled = true;
    };
    oci-containers = {
      backend = "podman";
      containers = {
        frigate = let
          # Use standard cached rocblas since it already includes gfx906 targets.
          # If a custom gfx906-only build is needed again, uncomment below:
          # customRocblas = pkgs.rocmPackages.rocblas.override {
          #   gpuTargets = ["gfx906"];
          # };
          customRocblas = pkgs.rocmPackages.rocblas;
        in {
          image = "ghcr.io/blakeblackshear/frigate:0.18.2-rocm";
          autoStart = true;
          extraOptions = [
            "--network=host"
            "--pull=newer"
            "--privileged"
            "--shm-size=512m"
            "--stop-timeout=30"
            "--cap-add=CAP_PERFMON"
            "--device=/dev/kfd"
            "--device=/dev/dri"
            "--group-add=303" # render group for GPU
            "--group-add=26" # video group for GPU
          ];
          # Map your hardware devices
          devices = [
            "/dev/dri/renderD128:/dev/dri/renderD128"
          ];
          # Map your ports
          #ports = [
          #  "8971:8971"
          #  "8554:8554"
          #  "8555:8555/tcp"
          #  "8555:8555/udp"
          #];
          # Set environment variables
          environment = {
            FRIGATE_RTSP_PASSWORD = "password";
            HSA_OVERRIDE_GFX_VERSION = "9.0.6";
            ROCBLAS_TENSILE_LIBPATH = "${customRocblas}/lib/rocblas/library";
            # Decode on the Intel iGPU. Video jobs on the MI50 get timed out
            # and reset while LLM prefill keeps that card busy.
            LIBVA_DRIVER_NAME = "iHD";
          };
          # Map your volumes
          volumes = [
            "/etc/localtime:/etc/localtime:ro"
            "/home/nitrogen/frigate/config:/config"
            "/mnt/Storage/frigate/media:/media/frigate"
            "${customRocblas}/lib/rocblas/library:${customRocblas}/lib/rocblas/library:ro"
          ];
        };
        wyoming_openai = {
          image = "ghcr.io/roryeckel/wyoming_openai:latest";
          autoStart = true;
          ports = ["0.0.0.0:10300:10300"];
          environment = {
            WYOMING_URI = "tcp://0.0.0.0:10300";
            WYOMING_LOG_LEVEL = "INFO";
            WYOMING_LANGUAGES = "en";
            TTS_OPENAI_URL = "http://10.15.0.11:8880/v1";
            TTS_STREAMING_MODELS = "kokoro";
            TTS_MODELS = "kokoro";
            TTS_BACKEND = "KOKORO_FASTAPI";
            TTS_SPEED = "1.2";
            TTS_STREAMING_MIN_WORDS = "5";
            TTS_STREAMING_MAX_CHARS = "70";
          };
        };
        faster-whisper = {
          image = "lscr.io/linuxserver/faster-whisper:latest";
          autoStart = true;
          ports = ["0.0.0.0:10301:10300"];
          volumes = ["/home/${config.tp.username}/whisper:/config"];
          environment = {
            PUID = "1000";
            PGID = "1000";
            TZ = "Etc/UTC";
            WHISPER_BEAM = "5"; #optional
            WHISPER_LANG = "en"; #optional
            WHISPER_MODEL = "small.en"; #optional
          };
        };
        stt-nemo = {
          image = "ghcr.io/tboby/wyoming-onnx-asr:latest";
          autoStart = true;
          ports = ["0.0.0.0:10302:10300"];
          volumes = ["/home/${config.tp.username}/nemo:/data"];
          cmd = [
            "--uri"
            "tcp://0.0.0.0:10300"
            "--model-en"
            "nemo-parakeet-tdt-0.6b-v3"
            "--model-multilingual"
            "nemo-parakeet-tdt-0.6b-v3"
            "--model-dir"
            "/data"
            "--device"
            "cpu"
          ];
        };
      };
    };
  };

  # Native Kokoro TTS (replaces ghcr.io/remsky/kokoro-fastapi-rocm container)
  services.kokoro = {
    enable = true;
    port = 8880;
    useGpu = true;
    openFirewall = true;
  };

  # Disable global CUDA support to prevent rebuilds of standard cached packages (opencv, ffmpeg)
  nixpkgs.config.cudaSupport = false;

  fileSystems."/mnt/Storage" = {
    device = "/dev/disk/by-label/Storage";
    fsType = "ext4";
    options = [
      "defaults"
      "noatime" # Don't update "last accessed" timestamps
      "nobarrier" # Skip the "wait for platter" signal (huge speed boost)
      "commit=30" # Group writes into 5-minute chunks
      "data=writeback" # Don't journal the data, only the file structure
    ];
  };

  boot.kernel.sysctl = {
    # Keep the 8GB RAM free for system/apps
    "vm.dirty_background_ratio" = 1;
    "vm.dirty_ratio" = 5;
    # Optimize for large sequential writes
    "vm.swappiness" = 10;
  };

  boot.loader.systemd-boot.enable = true;

  # Enable AMDGPU Overdrive feature mask for overclocking/undervolting support on the AMD Instinct MI50
  boot.kernelParams = ["amdgpu.ppfeaturemask=0xfffd7fff"];

  # Graphics-related packages (VA-API / VDPAU helpers)
  hardware.graphics = {
    enable = true;
    # extraPackages = with pkgs; [
    #   intel-media-driver # iHD
    #   vaapiIntel # i965 (legacy)
    #   vaapiVdpau
    #   libvdpau-va-gl
    # ];
    # enable32Bit = true;
  };

  # --- System footer: kernel/initrd/network defaults ---
  # Tunable defaults for kernel/initrd modules and networking. Edit only when required for boot/device support.
  boot.initrd.availableKernelModules = ["xhci_pci" "ahci" "usbhid" "usb_storage" "sd_mod" "sr_mod" "rtsx_usb_sdmmc"];
  boot.initrd.kernelModules = [];
  boot.kernelModules = ["kvm-intel" "nct6775"];
  boot.extraModulePackages = [];

  # Default: enable DHCP on interfaces unless overridden per-interface
  networking.useDHCP = lib.mkDefault true;
  # networking.interfaces.enp1s0.useDHCP = lib.mkDefault true;
  # networking.interfaces.wlp2s0.useDHCP = lib.mkDefault true;

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
  hardware.enableRedistributableFirmware = lib.mkDefault true;
}
