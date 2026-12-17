{ inputs, config, lib, pkgs, ... }:

##############################################################################
# Hyprland desktop with the irori Quickshell shell, shared by the laptops
# (seita-mac-nix, seita-thinkpad). Moved verbatim out of hosts/seita-mac-nix.nix
# on 2026-12-12; nothing here is host-specific. Keyboard layout comes from each
# host's services.xserver.xkb.layout (home-manager/wm/hyprland.nix reads it).
##############################################################################
let
  # irori runs as a systemd user service (home-manager's programs.quickshell) instead of a Hyprland
  # autostart, so `nixos-rebuild switch` restarts it: the restart triggers put the shell's QML, the
  # plugins and the quickshell package in the unit, and home-manager's sd-switch restarts units that
  # changed. A switch that changes none of them leaves the running shell alone.
  # Started by hyprland-session.target (home-manager's Hyprland systemd integration, as cliphist);
  # PartOf stops it with the session, so it doesn't crash-loop after Hyprland exits.
  irori-service = { config, ... }: {
    programs.quickshell = {
      enable = true;
      systemd = { enable = true; target = "hyprland-session.target"; };
    };
    systemd.user.services.quickshell.Unit = {
      PartOf = [ "hyprland-session.target" ];
      X-Restart-Triggers = map toString ([
        "${inputs.irori}/quickshell"
        config.programs.quickshell.package
      ] ++ config.programs.irori.plugins);
    };
    # The service only sees the systemd user environment: hand it all of Hyprland's (fcitx5's
    # QT_IM_MODULE / XMODIFIERS, QT_QPA_PLATFORMTHEME for qtct, ...) as `qs` from hyprland.lua had.
    wayland.windowManager.hyprland.systemd.variables = [ "--all" ];
  };
in
{
  imports = [ ./nemo.nix ]; # file manager (Nemo + gvfs)

  # No inputs.hyprland.nixosModules.default: Hyprland 0.57's flake no longer provides it
  # (nixpkgs' programs.hyprland below, with the flake's package).

  services.greetd = {
    enable = true;
    # start-hyprland (Hyprland >= 0.53) is the supported launcher: it supervises Hyprland and
    # offers safe mode after a crash; starting `Hyprland` directly shows a watchdog warning.
    settings.default_session.command = "${pkgs.tuigreet}/bin/tuigreet --time --remember --cmd ${config.programs.hyprland.package}/bin/start-hyprland";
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
  # new commits; `qs` (the quickshell user service, irori-service above) reads ~/.config/quickshell.
  home-manager.users.seita.xdg.configFile."quickshell".source = "${inputs.irori}/quickshell";
  # irori plugins: linked into ~/.config/irori/plugins/<id>; switch them on in Settings > Plugins
  # (Nix only installs them). The Spotify Client ID is entered in the plugin's panel, never here;
  # claude-usage reads Claude Code's own login (~/.claude/.credentials.json); ai (irori-agent) talks to
  # llama-swap on the tailnet, its API key (if any) goes in the keyring from its Settings page.
  home-manager.users.seita = {
    imports = [ inputs.irori.homeManagerModules.default irori-service ];
    programs.irori.plugins = [
      inputs.irori-spotify.packages.${pkgs.stdenv.hostPlatform.system}.default
      inputs.irori-claude-usage.packages.${pkgs.stdenv.hostPlatform.system}.default
      inputs.irori-lyrics.packages.${pkgs.stdenv.hostPlatform.system}.default
      inputs.irori-agent.packages.${pkgs.stdenv.hostPlatform.system}.default
    ];
  };
  # Battery for irori's right island, Control Center and low battery mode (services/Battery.qml reads
  # UPower over D-Bus). Without the daemon the shell sees no battery and hides those parts, as on a desktop.
  services.upower.enable = true;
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

  environment.systemPackages = with pkgs; [
    # irori shell runtime (see programs.hyprlock above); quickshell came from DMS before
    quickshell
    grim slurp wf-recorder     # capture
    cliphist wl-clipboard      # clipboard history
    hyprsunset brightnessctl   # night light, brightness
    awww matugen               # wallpaper picker + colors (swww was renamed awww)
    libsecret libnotify curl   # secret-tool (Notion token), notify-send, calendar sync
    cava                       # audio visualizer (services/Visualizer.qml)
    playerctl                  # media keys in hyprland.lua, irori-agent now_playing tool
    qt6.qtimageformats         # WebP artwork (media player, irori-spotify playlist covers)
    adw-gtk3 glib              # Color mode: GTK3 light/dark theme, gsettings (see the end of this file)
  ];
  # irori's ThemeSync writes qt5ct/qt6ct color schemes; Qt apps read them through qtct.
  qt = { enable = true; platformTheme = "qt5ct"; };

  # irori Color mode (Settings > Appearance, "App color scheme" target): the shell switches dark/light
  # at runtime with `gsettings` (color-scheme, and gtk-theme adw-gtk3 / adw-gtk3-dark for GTK3 apps).
  # Browsers / Electron / libadwaita read color-scheme from the portal's Settings interface, which the
  # gtk backend serves; dconf stores it. home-manager/home.nix pins a GTK theme for the other hosts:
  # a pinned theme would reset gtk-theme on every switch and make gtk-4.0/gtk.css a read-only link
  # that irori's GTK colours can't be written over, so these hosts leave the theme to irori.
  xdg.portal.extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
  programs.dconf.enable = true;
  # gsettings needs the org.gnome.desktop.interface schema on XDG_DATA_DIRS, else "No schemas installed"
  # (found in irori's dev VM: Color mode could not set color-scheme / gtk-theme).
  environment.sessionVariables.XDG_DATA_DIRS = [ "${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}" ];
  home-manager.users.seita.gtk = {
    theme = lib.mkForce null;
    gtk4.theme = lib.mkForce null;
    # Without an icon theme, GTK3 apps outside GNOME (Nemo, Thunar) fall back to bare hicolor and
    # draw missing / old-style icons, which is most of why they looked dated. Adwaita matches adw-gtk3
    # and its symbolic icons follow irori's light/dark switch. home-manager also writes it to dconf
    # (org/gnome/desktop/interface icon-theme), which GTK3 reads on Wayland; irori doesn't touch this key.
    iconTheme = {
      package = pkgs.adwaita-icon-theme;
      name = "Adwaita";
    };
    # GTK's default UI font is Cantarell, which isn't installed; name the fontconfig sans explicitly.
    font = {
      name = "Noto Sans CJK JP";
      size = 11;
    };
  };
}
