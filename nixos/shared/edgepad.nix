{ inputs, pkgs, ... }:

##############################################################################
# Touchpad edge gestures (edgepad, trial 2026-12-21, seita-thinkpad only).
# No volume / brightness on purpose (the keyboard has keys for them). Key actions go through a
# virtual keyboard, so Hyprland's own binds (XF86Audio*) and irori's launcher/clipboard IPC apply.
# If the pointer misbehaves: systemctl --user stop edgepad.service
##############################################################################
let
  # Hyprland 0.57 Lua config: `hyprctl dispatch X` runs hl.dispatch(X).
  ws = d: [ "hyprctl" "dispatch" "hl.dsp.focus({ workspace = \"${d}\" })" ];
  qs = c: [ "qs" "ipc" "call" c "toggle" ];
in
{
  imports = [ inputs.edgepad.nixosModules.default ];
  services.edgepad.enable = true;

  home-manager.users.seita = {
    imports = [ inputs.edgepad.homeManagerModules.default ];
    services.edgepad = {
      enable = true;
      gestures = [
        # top edge: media
        { zone = "top"; direction = "tap"; action.key = "KEY_PLAYPAUSE"; }
        { zone = "top"; direction = "left"; action.key = "KEY_PREVIOUSSONG"; }
        { zone = "top"; direction = "right"; action.key = "KEY_NEXTSONG"; }
        # bottom edge: workspaces + launcher
        { zone = "bottom"; direction = "left"; action = ws "e-1"; }
        { zone = "bottom"; direction = "right"; action = ws "e+1"; }
        { zone = "bottom"; direction = "tap"; action = qs "launcher"; }
        # side edges: irori panels
        { zone = "left"; direction = "tap"; action = qs "clipboard"; }
        { zone = "right"; direction = "tap"; action = qs "overview"; }
      ];
    };
  };
}
