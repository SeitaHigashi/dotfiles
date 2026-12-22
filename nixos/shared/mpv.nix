{ pkgs, lib, ... }:

##############################################################################
# mpv video player with the ModernZ on-screen controller, for the Hyprland
# laptops (imported by hyprland-irori.nix). ModernZ turns mpv's own OSC off itself.
# It draws its own UI, so it doesn't follow irori's GTK theme; colours can be set
# with programs.mpv.scriptOpts.modernz.
##############################################################################
{
  home-manager.users.seita.programs.mpv = {
    enable = true;
    scripts = [
      pkgs.mpvScripts.modernz
      pkgs.mpvScripts.thumbfast # seekbar preview thumbnails, picked up by ModernZ
    ];
    config = {
      hwdec = "auto"; # mpv decodes in software by default; falls back to it when unsupported
      # ModernZ raises subtitles above its bar; keep that shifted position out of saved resume state.
      watch-later-options-remove = "sub-pos";
    };
  };

  # Open videos in mpv. System-level like nemo.nix, so ~/.config/mimeapps.list still wins.
  xdg.mime.defaultApplications = lib.genAttrs [
    "video/mp4"
    "video/x-m4v"
    "video/x-matroska"
    "video/webm"
    "video/quicktime"
    "video/x-msvideo"
    "video/vnd.avi"
    "video/mpeg"
    "video/mp2t"
    "video/ogg"
    "video/x-flv"
    "video/x-ms-wmv"
    "video/3gpp"
  ] (_: "mpv.desktop");
}
