{ inputs, config, pkgs, ... }:
{
  imports =
    [ # Include the results of the hardware scan.
      ./seita-mac-nix-hardware.nix
      ../user.nix
      ../commons
      # Hyprland + irori shell, greetd, cliphist, shell runtime packages (shared with seita-thinkpad)
      ../shared/hyprland-irori.nix
      ../shared/lan-mouse.nix
      # DMS replaced by the irori Quickshell shell (2026-12-09). Way back: uncomment these two
      # imports, programs.dms-greeter and programs.dank-material-shell below, drop the tuigreet
      # greetd block (now in ../shared/hyprland-irori.nix), and restore the dms SUPER_L bind in home-manager/wm/hyprland.lua.
      # inputs.dms.nixosModules.dank-material-shell
      # inputs.dank-greeter.nixosModules.default
    ];

  # Bootloader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  zramSwap = {
    enable = true;
    memoryPercent = 100; # Use 100% of RAM for zram
  };

  networking.hostName = "seita-mac-nix"; # Define your hostname.
  # networking.wireless.enable = true;  # Enables wireless support via wpa_supplicant.

  # Enable networking
  networking.networkmanager.enable = true;

  # Enable the X11 windowing system.
  services.xserver.enable = true;

  # Enable the GNOME Desktop Environment.
  services.desktopManager.cosmic.enable = true;

  # programs.dms-greeter = {
  #   enable = true;
  #   compositor.name = "hyprland";  # Or "hyprland" or "sway"
  # };

  # programs.dank-material-shell = {
  #   enable = true;
  #   systemd = {
  #     enable = true;             # Systemd service for auto-start
  #     restartIfChanged = true;   # Auto-restart dms.service when dank-material-shell changes
  #   };
  # };

  # Configure keymap in X11
  services.xserver.xkb = {
    layout = "jp";
    variant = "";
  };

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    # For wine
    wineWow64Packages.stable # 32+64-bit via wow64 (wineWowPackages is deprecated and not in cache.nixos.org)
    winetricks # winetricks (all versions)
    wineWow64Packages.waylandFull # native wayland support (unstable)

    # irori shell runtime packages: ../shared/hyprland-irori.nix
  ];

  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true;
    dedicatedServer.openFirewall = true;
    localNetworkGameTransfers.openFirewall = true;
  };

  nix.settings.allowed-users = [ "*" ];

  networking.firewall = {
    enable = true;
    allowedTCPPortRanges = [
      { from = 1714; to = 1746; }
    ];
    allowedUDPPortRanges = [
      { from = 1714; to = 1746; }
    ];
  };

  services.tailscale = {
    enable = true;
    useRoutingFeatures = "client";
    extraUpFlags = [
      "--accept-routes"
    ];
    extraSetFlags = [
      "--operator=seita"
    ];
  };
  networking.firewall.checkReversePath = "loose";

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "24.05"; # Did you read the comment?

}
