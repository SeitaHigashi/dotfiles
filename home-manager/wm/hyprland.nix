{ inputs, config, pkgs, lib, osConfig, ... }:

# Only enable Hyprland related configuration when Hyprland is enabled
lib.mkIf osConfig.programs.hyprland.enable {
  wayland.windowManager.hyprland =  {
    enable = true;
    package = null;
    portalPackage = null;
    plugins = [
      # inputs.hyprland-plugins.packages.${pkgs.stdenv.hostPlatform.system}.hyprexpo
      # inputs.hyprland-plugins.packages.${pkgs.stdenv.hostPlatform.system}.hyprscrolling
    ];
    # Hyprland 0.57 removed hyprland.conf (hyprlang) support and only reads
    # hyprland.lua, so generate Lua instead. The config itself lives in
    # ./hyprland.lua; settings stay empty because the Lua settings DSL is
    # clumsier than plain Lua for binds and rules.
    configType = "lua";
    extraConfig = builtins.readFile ./hyprland.lua;
    # Plugin settings (hyprexpo etc.) also go in ./hyprland.lua when re-enabled,
    # e.g. hl.config({ plugin = { hyprexpo = { columns = 3 } } }).
  };

  home.packages = [
    pkgs.brightnessctl # for Hyprland keybinding
    pkgs.rofi
  ];
}
