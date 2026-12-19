{ inputs, config, lib, pkgs, ... }:

##############################################################################
# Hyprland desktop with the irori Quickshell shell, shared by the laptops
# (seita-mac-nix, seita-thinkpad). Moved verbatim out of hosts/seita-mac-nix.nix
# on 2026-12-12; nothing here is host-specific. Keyboard layout comes from each
# host's services.xserver.xkb.layout (home-manager/wm/hyprland.nix reads it).
##############################################################################
{
  imports = [ ./nemo.nix ]; # file manager (Nemo + gvfs)

  options.local.idleSuspendCommand = lib.mkOption {
    type = lib.types.str;
    default = "systemctl suspend";
    description = "Command hypridle runs after 15 min idle on battery (the ThinkPad uses suspend-then-hibernate).";
  };

  config = {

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
  # irori plugins: linked into ~/.config/irori/plugins/<id>; switch them on in Settings > Plugins
  # (Nix only installs them). The Spotify Client ID is entered in the plugin's panel, never here;
  # claude-usage reads Claude Code's own login (~/.claude/.credentials.json); ai (irori-agent) talks to
  # llama-swap on the tailnet, its API key (if any) goes in the keyring from its Settings page;
  # nature-remo keeps its Nature Remo token in the keyring too (secret-tool, from its panel's gear).
  # The shell itself: irori's home-manager module links its QML (pinned by the irori flake input:
  # `nix flake update irori` + switch to pull new commits) at ~/.config/quickshell and runs it as the
  # user service irori.service on hyprland-session.target (home-manager's Hyprland integration, as
  # cliphist). A switch restarts it only when the QML, a plugin or Quickshell changed.
  home-manager.users.seita = {
    imports = [ inputs.irori.homeManagerModules.default ];
    programs.irori.enable = true;
    # The service sees only the systemd user environment: hand it all of Hyprland's (fcitx5's
    # QT_IM_MODULE / XMODIFIERS, QT_QPA_PLATFORMTHEME for qtct, ...) as `qs` from hyprland.lua had.
    wayland.windowManager.hyprland.systemd.variables = [ "--all" ];
    programs.irori.plugins = [
      inputs.irori-spotify.packages.${pkgs.stdenv.hostPlatform.system}.default
      inputs.irori-claude-usage.packages.${pkgs.stdenv.hostPlatform.system}.default
      inputs.irori-lyrics.packages.${pkgs.stdenv.hostPlatform.system}.default
      inputs.irori-agent.packages.${pkgs.stdenv.hostPlatform.system}.default
      inputs.irori-nature-remo.packages.${pkgs.stdenv.hostPlatform.system}.default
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
    socat                      # irori MCP server bridge (Claude plugin spawns it; must be on PATH)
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

  ############################################################################
  # Secret Service (org.freedesktop.secrets) for libsecret clients: irori's Notion calendar
  # token (`secret-tool store service qs-notion`) failed to save without one (2026-12-13).
  # The login keyring is unlocked by greetd's PAM with the login password; the daemon is
  # D-Bus activated, so nothing extra runs until a client asks.
  ############################################################################
  services.gnome.gnome-keyring.enable = true;
  security.pam.services.greetd.enableGnomeKeyring = true;

  ############################################################################
  # Bluetooth: earbuds / headsets (meetings) and mice. irori's control center only toggles
  # the adapter (Quickshell.Bluetooth), so blueman provides pairing (blueman-manager);
  # `bluetoothctl` works too. Codecs: PipeWire ships SBC/AAC/aptX/LDAC; below adds SBC-XQ,
  # mSBC (wideband mic for calls) and the HFP roles so a call can switch to the mic profile.
  # No HSP roles (WirePlumber default): with hsp_ag on, the WF-1000XM5 looped connect/drop
  # on "Headset Voice gateway" during Discord calls and the mic kept cutting out.
  ############################################################################
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings.General.Experimental = true; # battery level of connected devices in BlueZ/UPower
  };
  services.blueman.enable = true;
  services.pipewire.wireplumber.extraConfig."10-bluez" = {
    "monitor.bluez.properties" = {
      "bluez5.enable-sbc-xq" = true;
      "bluez5.enable-msbc" = true;
      "bluez5.enable-hw-volume" = true;
      "bluez5.roles" = [ "a2dp_sink" "a2dp_source" "bap_sink" "bap_source" "hfp_hf" "hfp_ag" ];
    };
  };

  home-manager.users.seita = {
    # Screen-share picker: xdg-desktop-portal-hyprland asks irori which screen / window to share
    # (irori's scripts/irori-share-picker; without irori running it falls back to hyprland-share-picker).
    # xdph reads this at start: restart xdg-desktop-portal-hyprland after a switch that changes it.
    xdg.configFile."hypr/xdph.conf".text = ''
      screencopy {
        custom_picker_binary = /home/seita/.config/quickshell/scripts/irori-share-picker
      }
    '';

    # hypridle (system user unit, already enabled) exited at every login for lack of a config,
    # so the screen never dimmed, blanked or locked. irori's Stay Awake tile and Brave video
    # playback hold idle inhibitors, which hypridle honours. hyprlock uses its packaged default
    # config. Idle suspend only on battery: on AC the machine stays up for SSH sessions.
    # Hyprland 0.57's Lua config runs `hyprctl dispatch X` as `hl.dispatch(X)`, so `dpms on` is
    # `hl.dsp.dpms({ action = "on" })`; a script keeps the Lua braces out of the hyprlang file.
    xdg.configFile."hypr/hypridle.conf".text = let
      dpms = pkgs.writeShellScript "dpms" ''hyprctl dispatch "hl.dsp.dpms({ action = \"$1\" })"'';
    in ''
      general {
        lock_cmd = pidof hyprlock || hyprlock
        before_sleep_cmd = loginctl lock-session
        after_sleep_cmd = ${dpms} on
      }
      listener {
        timeout = 150
        on-timeout = brightnessctl -s set 10%
        on-resume = brightnessctl -r
      }
      listener {
        timeout = 300
        on-timeout = loginctl lock-session
      }
      listener {
        timeout = 330
        on-timeout = ${dpms} off
        on-resume = ${dpms} on
      }
      listener {
        timeout = 900
        on-timeout = systemd-ac-power || ${config.local.idleSuspendCommand}
      }
    '';
  };
  };
}
