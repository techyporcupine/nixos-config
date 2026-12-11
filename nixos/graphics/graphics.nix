{
  pkgs,
  config,
  lib,
  inputs,
  ...
}: let
  cfg = config.tp.graphics;
in {
  options.tp.graphics = {
    enable = lib.mkEnableOption "TP's graphics stack";
  };

  config = lib.mkIf cfg.enable {
    tp.rtl-sdr.enable = true;

    # Graphical applications
    environment.systemPackages = with pkgs; [
      firefox-bin
      spotify
      xeyes
      vlc
      crosspipe
      gimp
      slack
      (vscode-with-extensions.override {
        vscodeExtensions = with vscode-extensions;
          [
            bbenoist.nix
            ms-python.python
            ms-vscode-remote.remote-ssh
            catppuccin.catppuccin-vsc
            catppuccin.catppuccin-vsc-icons
            esbenp.prettier-vscode
            kamadorueda.alejandra
            continue.continue
            github.copilot
            github.copilot-chat
          ]
          ++ pkgs.vscode-utils.extensionsFromVscodeMarketplace [
            {
              name = "Pymakr";
              publisher = "pycom";
              version = "2.22.5";
              sha256 = "sha256-gRvTbeXhvYtcnwaLOULawlUtRCxc9YG0sdVN9ihjKbk=";
            }
          ];
      })
      zed-editor
      chromium
      super-slicer-beta
      prusa-slicer
      libreoffice-stable
      audacity
      pavucontrol
      scrcpy
      yubioath-flutter
      webcord
      inkscape
    ];

    # Globally enable Wayland in electron apps
    environment.sessionVariables.NIXOS_OZONE_WL = "1";

    # FONTS CONFIG
    fonts.packages = with pkgs; [
      rPackages.fontawesome
      iosevka
      inconsolata
      roboto-mono
      nerd-fonts.fira-code
    ];

    # X11/Wayland Configuration
    services.xserver = {
      enable = true;
    };

    # Enable GVFS for Android filesystem mounting
    services.gvfs.enable = true;

    # Enable CUPS to print docs
    services.printing.enable = true;
  };
}
