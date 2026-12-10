{ inputs, config, pkgs, ... }:
{
  imports =
    [ # Include the results of the hardware scan.
      ./seita-mac-nix-hardware.nix
      ../user.nix
      ../commons
      inputs.hyprland.nixosModules.default
      # DMS replaced by the irori Quickshell shell (2026-12-09). Way back: uncomment these two
      # imports, programs.dms-greeter and programs.dank-material-shell below, drop the tuigreet
      # greetd block, and restore the dms bindr in home-manager/wm/hyprland.nix.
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
  services.greetd = {
    enable = true;
    settings.default_session.command = "${pkgs.tuigreet}/bin/tuigreet --time --remember --cmd Hyprland";
  };

  nix.settings = {
    substituters = ["https://hyprland.cachix.org"];
    trusted-substituters = ["https://hyprland.cachix.org"];
    trusted-public-keys = ["hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc="];
  };

  programs.hyprland = {
    enable = true;
    package = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland;
    # make sure to also set the portal package, so that they are in sync
    portalPackage = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.xdg-desktop-portal-hyprland;
    # withUWSM = true;
  };

  # The flake Hyprland is built against its own nixpkgs; its libgbm (26.0.x) cannot load the
  # system mesa's GBM backend (26.3.x) and Hyprland aborts with "CBackend::create() failed"
  # (measured in a VM of this config, 2026-12-09). Align the driver with Hyprland's nixpkgs
  # (Hyprland wiki's fix). Way back: delete these two lines once the inputs share one nixpkgs.
  hardware.graphics.package = inputs.hyprland.inputs.nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system}.mesa;
  hardware.graphics.package32 = inputs.hyprland.inputs.nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system}.pkgsi686Linux.mesa;

  # Runtime tools the irori Quickshell shell calls; missing ones fail
  # silently (no screenshot, empty clipboard history). hyprlock via its module for the PAM service.
  programs.hyprlock.enable = true;
  # The shell's QML, pinned by the irori flake input: `nix flake update irori` + switch to pull
  # new commits; `qs` (autostarted in home-manager/wm/hyprland.nix) reads ~/.config/quickshell.
  home-manager.users.seita.xdg.configFile."quickshell".source = "${inputs.irori}/quickshell";
  # irori plugins: linked into ~/.config/irori/plugins/<id>; switch them on in Settings > Plugins
  # (Nix only installs them). The Spotify Client ID is entered in the plugin's panel, never here.
  home-manager.users.seita = {
    imports = [ inputs.irori.homeManagerModules.default ];
    programs.irori.plugins = [
      inputs.irori-spotify.packages.${pkgs.stdenv.hostPlatform.system}.default
    ];
  };
  # spotifyd (librespot): a Spotify Connect speaker without the Spotify app, so irori-spotify's
  # Devices tab can send playback here. Logged in once with OAuth (no password, nothing in this repo):
  #   spotifyd authenticate   # opens a browser; writes ~/.cache/spotifyd/oauth/credentials.json
  #   systemctl --user start spotifyd
  # LAN discovery is off (no mDNS / open port); the unit only starts once that credentials file exists,
  # so it never restart-loops before login. MPRIS lets irori follow it locally without API calls.
  home-manager.users.seita.xdg.configFile."spotifyd/spotifyd.conf".text = ''
    [global]
    device_name = "seita-mac-nix (spotifyd)"
    device_type = "computer"
    backend = "pulseaudio"
    bitrate = 320
    cache_path = "/home/seita/.cache/spotifyd"
    no_audio_cache = true
    use_mpris = true
    disable_discovery = true
  '';
  systemd.user.services.spotifyd = {
    description = "Spotify Connect speaker (spotifyd)";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" "pipewire-pulse.service" ];
    unitConfig.ConditionPathExists = "%h/.cache/spotifyd/oauth/credentials.json";
    serviceConfig = {
      ExecStart = "${pkgs.spotifyd}/bin/spotifyd --no-daemon --config-path %h/.config/spotifyd/spotifyd.conf";
      Restart = "on-failure";
      RestartSec = 30;
    };
  };

  # Feeds the shell's clipboard history panel (irori's dev VM runs this from its hyprland.conf exec-once).
  systemd.user.services.cliphist = {
    description = "Clipboard history (wl-paste -> cliphist)";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.wl-clipboard}/bin/wl-paste --watch ${pkgs.cliphist}/bin/cliphist store";
      Restart = "on-failure";
    };
  };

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

    # irori shell runtime (see programs.hyprlock above); quickshell came from DMS before
    quickshell
    grim slurp wf-recorder     # capture
    cliphist wl-clipboard      # clipboard history
    hyprsunset brightnessctl   # night light, brightness
    awww matugen               # wallpaper picker + colors (swww was renamed awww)
    libsecret libnotify curl   # secret-tool (Notion token), notify-send, calendar sync
    cava                       # audio visualizer (services/Visualizer.qml)
    spotifyd                   # `spotifyd authenticate` (the speaker itself is the user service above)
    qt6.qtimageformats         # WebP artwork (media player, irori-spotify playlist covers)
  ];
  # irori's ThemeSync writes qt5ct/qt6ct color schemes; Qt apps read them through qtct.
  qt = { enable = true; platformTheme = "qt5ct"; };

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
