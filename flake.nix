{
  description = "techyporcupine's NixOS Config!";

  # Dependencies: package sources, modules, and overlays
  inputs = {
    # Main package repository (unstable channel)
    #nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    nixpkgs.url = "github:nixos/nixpkgs/1e69be93f90631933f1b6cb823bc985c152d2575";
    # Additional package channels for stable/testing packages
    nixpkgs-stable.url = "github:nixos/nixpkgs/nixos-25.11";
    nixpkgs-staging.url = "github:nixos/nixpkgs/staging-next";
    nixpkgs-tp.url = "github:techyporcupine/nixpkgs/patch-1";
    nixpkgs-master.url = "github:nixos/nixpkgs/master";

    # Wayland compositor with eye candy effects
    swayfx = {
      url = "git+https://github.com/WillPower3309/swayfx";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Minecraft server management
    nix-minecraft = {
      url = "github:Infinidoge/nix-minecraft";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Catppuccin theme
    catppuccin.url = "github:catppuccin/nix";

    # Declarative disk partitioning
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Hardware-specific configurations
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware/master";
    };

    # Custom llama-cpp packaging flake (local path for development)
    franken-llama = {
      url = "github:bowmanjd/franken-llama";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Search router across free search API allowances (beryllium)
    fesnyng = {
      url = "github:bowmanjd/fesnyng";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Credential-injecting HTTPS proxy (beryllium)
    oblivigate = {
      url = "github:bowmanjd/oblivigate";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Standalone Go gateway and web chat application for pi --mode rpc (beryllium)
    attache = {
      url = "github:bowmanjd/attache";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Prebuilt Camoufox browser for tp.server.camofox. Used as plain source to
    # avoid locking its many other inputs.
    camoufox-nix = {
      url = "github:maximoffua/camoufox-nix";
      flake = false;
    };

    # AI coding tools (supplies the static Paseo web UI served alongside paseo-relay)
    nix-ai-tools = {
      url = "github:numtide/nix-ai-tools";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Kokoro TTS standalone flake
    kokoro-flake = {
      url = "github:bowmanjd/kokoro-flake";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.nixpkgs-torch.follows = "nixpkgs-torch";
    };

    # Pinned nixpkgs for PyTorch ROCm builds — kept separate to avoid 2+ hour
    # rebuilds every time the main nixpkgs is updated.
    # To update torch: change the commit hash below, then `nix flake update nixpkgs-torch`
    nixpkgs-torch.url = "github:NixOS/nixpkgs/8c91a71d13451abc40eb9dae8910f972f979852f";

    # Secure boot support
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v0.4.1";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Latest versions of specific packages
    waybar = {
      url = "github:Alexays/Waybar/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hypridle = {
      url = "github:hyprwm/hypridle/main";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hyprpaper = {
      url = "github:hyprwm/hyprpaper/main";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # User environment management
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager-stable = {
      url = "github:nix-community/home-manager/release-24.11";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };
  };

  # System configurations and build outputs
  outputs = {
    self,
    nixpkgs,
    ...
  } @ inputs: let
    inherit (self) outputs;
    inherit (nixpkgs) lib;

    # Overlay to access stable packages alongside unstable
    overlay-stable = final: prev: {
      stable = import inputs.nixpkgs-stable {
        system = final.system;
        config.allowUnfree = true;
      };
    };
    # Custom fork overlay
    overlay-tp = final: prev: {
      tp = import inputs.nixpkgs-tp {
        system = final.system;
        config.allowUnfree = true;
      };
    };
    # Staging packages overlay
    overlay-staging = final: prev: {
      staging = import inputs.nixpkgs-staging {
        system = final.system;
        config.allowUnfree = true;
      };
    };
    # Master branch overlay
    overlay-master = final: prev: {
      master = import inputs.nixpkgs-master {
        system = final.system;
        config.allowUnfree = true;
      };
    };

    # Common overlays for all systems
    baseOverlays = [
      overlay-stable
      overlay-tp
      overlay-staging
      overlay-master
    ];

    # Overlays for hosts that may use llama-cpp
    # Note: The franken-llama NixOS module (in commonModules) applies the
    # configured overlay when services.franken-llama.enable = true.
    # This list only includes base overlays; llama-cpp packages come from the module.
    llamaOverlays = baseOverlays;

    # Common modules for all systems
    commonModules = [
      inputs.disko.nixosModules.disko
      ./nixos
      inputs.home-manager.nixosModules.home-manager
      inputs.catppuccin.nixosModules.catppuccin
      inputs.franken-llama.nixosModules.default
      inputs.fesnyng.nixosModules.default
      inputs.oblivigate.nixosModules.default
      inputs.attache.nixosModules.default
      inputs.kokoro-flake.nixosModules.default
    ];

    # Helper function to create system configurations
    mkSystem = {
      hostname,
      overlays ? baseOverlays,
      extraModules ? [],
      homeManagerUser ? null,
    }:
      inputs.nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs outputs;};
        modules =
          [
            # Apply package overlays
            ({
              config,
              pkgs,
              ...
            }: {
              nixpkgs.overlays = overlays;
            })
            # Machine-specific configuration
            ./machines/${hostname}.nix
            ./disko/${hostname}-disko.nix
          ]
          ++ commonModules
          ++ extraModules
          ++ (
            if homeManagerUser != null
            then [
              {
                home-manager.useGlobalPkgs = true;
                home-manager.useUserPackages = true;
                home-manager.extraSpecialArgs = {inherit inputs outputs;};
                home-manager.users.${homeManagerUser}.imports = [
                  inputs.catppuccin.homeModules.catppuccin
                ];
              }
            ]
            else [
              {
                home-manager.useGlobalPkgs = true;
                home-manager.useUserPackages = true;
                home-manager.extraSpecialArgs = {inherit inputs outputs;};
              }
            ]
          );
      };
  in {
    # Machine configurations - switch with `nh os switch ./`
    nixosConfigurations = {
      # Framework laptop
      carbon = mkSystem {
        hostname = "carbon";
        overlays = llamaOverlays;
        homeManagerUser = "techyporcupine";
        extraModules = [
          inputs.nixos-hardware.nixosModules.framework-13-7040-amd
          inputs.lanzaboote.nixosModules.lanzaboote
        ];
      };

      # Proxmox VM: self-hosted services hub
      beryllium = mkSystem {
        hostname = "beryllium";
        overlays = llamaOverlays;
      };

      # Server
      helium = mkSystem {
        hostname = "helium";
      };

      # Desktop workstation
      boron = mkSystem {
        hostname = "boron";
        overlays = llamaOverlays;
        extraModules = [
          inputs.lanzaboote.nixosModules.lanzaboote
        ];
      };

      # Server with LLM support
      nitrogen = mkSystem {
        hostname = "nitrogen";
        overlays = llamaOverlays ++ [inputs.kokoro-flake.overlays.default];
        extraModules = [
          inputs.lanzaboote.nixosModules.lanzaboote
        ];
      };

      # Additional server
      lithium = mkSystem {
        hostname = "lithium";
      };
    };
  };
}
