{ pkgs, lib, ... }:

##############################################################################
# Default applications for the Hyprland laptops (imported by hyprland-irori.nix).
# Folders are set in nemo.nix. Xviewer / Xreader are GTK3 like Nemo, so they follow
# irori's GTK theme; Loupe / Papers / gThumb 4 are libadwaita and ignore it.
##############################################################################
{
  environment.systemPackages = [
    pkgs.xviewer # images
    pkgs.xreader # PDF
  ];

  home-manager.users.seita.programs.brave.enable = true; # per-host flags: hosts/seita-thinkpad.nix

  # nvim's desktop entry is Terminal=true, and GLib (Nemo, xdg-open) doesn't know WezTerm:
  # it asks xdg-terminal-exec first, which opens the terminal named here.
  xdg.terminal-exec = {
    enable = true;
    settings.default = [ "org.wezfurlong.wezterm.desktop" ];
  };

  # Written to /etc/xdg/mimeapps.list like nemo.nix, so ~/.config/mimeapps.list still wins.
  xdg.mime.defaultApplications =
    let
      open = app: types: lib.genAttrs types (_: app);
    in
    lib.mkMerge [
      (open "xviewer.desktop" [
        "image/png"
        "image/jpeg"
        "image/gif"
        "image/webp"
        "image/avif"
        "image/heif"
        "image/bmp"
        "image/tiff"
        "image/svg+xml"
        "image/vnd.microsoft.icon"
      ])
      (open "xreader.desktop" [ "application/pdf" ])
      (open "brave-browser.desktop" [
        "x-scheme-handler/http"
        "x-scheme-handler/https"
        "text/html"
        "application/xhtml+xml"
      ])
      # Neovim 0.13 renamed its desktop file; the first one installed wins.
      (open [ "nvim.desktop" "org.neovim.nvim.desktop" ] [
        "text/plain"
        "text/markdown"
        "text/csv"
        "text/x-log"
        "text/x-python"
        "text/x-lua"
        "text/x-csrc"
        "text/x-chdr"
        "text/x-c++src"
        "text/x-c++hdr"
        "text/rust"
        "text/css"
        "text/javascript"
        "application/json"
        "application/xml"
        "application/yaml"
        "application/toml"
        "application/x-shellscript"
      ])
      (open "org.gnome.FileRoller.desktop" [
        "application/zip"
        "application/x-7z-compressed"
        "application/vnd.rar"
        "application/x-tar"
        "application/x-compressed-tar"
        "application/x-bzip2-compressed-tar"
        "application/x-xz-compressed-tar"
        "application/x-zstd-compressed-tar"
        "application/gzip"
        "application/x-bzip2"
        "application/x-xz"
        "application/zstd"
      ])
      (open "mpv.desktop" [
        "audio/mpeg"
        "audio/mp4"
        "audio/aac"
        "audio/flac"
        "audio/ogg"
        "audio/x-vorbis+ogg"
        "audio/x-opus+ogg"
        "audio/x-wav"
        "audio/vnd.wave"
        "audio/x-aiff"
        "audio/x-ms-wma"
      ])
    ];
}
