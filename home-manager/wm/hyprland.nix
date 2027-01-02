{ inputs, config, pkgs, lib, osConfig, ... }:

# Only enable Hyprland related configuration when Hyprland is enabled
lib.mkIf osConfig.programs.hyprland.enable {
  wayland.windowManager.hyprland =  {
    enable = true;
    package = null;
    portalPackage = null;
    # hyprbehind: Spotify / Discord behind the wallpaper, see `drawers` in ./hyprland.lua. While one is
    # showing, every change on the screen costs extra full-screen passes (battery). To leave it out on one
    # host, set `wayland.windowManager.hyprland.plugins = [ ];` in nixos/hosts/<host>.nix next to
    # settings.monitor: ./hyprland.lua then uses the special workspaces.
    plugins = lib.mkDefault [
      # A path, because home-manager would look for lib/libhyprbehind.so. The patch: 0.1.0 leaves stale
      # pixels when a pushed-aside window changes (typing in it). Drop it once upstream redraws those.
      "${inputs.hyprbehind.packages.${pkgs.stdenv.hostPlatform.system}.hyprbehind.overrideAttrs {
        patches = [ ./hyprbehind-full-damage.patch ];
      }}/lib/hyprbehind.so"
      # inputs.hyprland-plugins.packages.${pkgs.stdenv.hostPlatform.system}.hyprexpo
      # inputs.hyprland-plugins.packages.${pkgs.stdenv.hostPlatform.system}.hyprscrolling
    ];
    # Hyprland 0.57 removed hyprland.conf (hyprlang) support and only reads
    # hyprland.lua, so generate Lua instead. The config itself lives in
    # ./hyprland.lua; settings only carry what differs per host, because the
    # Lua settings DSL is clumsier than plain Lua for binds and rules.
    configType = "lua";
    settings = {
      # `local host = { ... }`, read by ./hyprland.lua.
      host._var = {
        # Follows the host's xkb layout: seita-mac-nix = jp, seita-thinkpad = us.
        kb_layout = osConfig.services.xserver.xkb.layout;
        # seita-thinkpad: a Super tap is irori's leader (islands + 2 s for a key: a character starts the
        # launcher search, a second tap starts hint mode). Other hosts keep the launcher on the Super tap.
        super_leader = osConfig.networking.hostName == "seita-thinkpad";
      };
      # 1.6 suits the MacBook Pro's 2560x1600 Retina panel. Hosts override it (mkDefault),
      # e.g. seita-thinkpad (1920x1200 13.3") sets 1.25 in nixos/hosts/seita-thinkpad.nix.
      monitor = lib.mkDefault { output = "eDP-1"; mode = "preferred"; position = "auto"; scale = "1.6"; };
    };
    extraConfig = builtins.readFile ./hyprland.lua;
    # Plugin settings (hyprexpo etc.) also go in ./hyprland.lua when re-enabled,
    # e.g. hl.config({ plugin = { hyprexpo = { columns = 3 } } }).
  };

  home.packages = [
    pkgs.brightnessctl # for Hyprland keybinding
    pkgs.rofi
  ];
}
