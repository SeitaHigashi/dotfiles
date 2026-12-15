{ pkgs, ... }:

##############################################################################
# Nemo file manager for the Hyprland laptops (imported by hyprland-irori.nix).
# Nemo is GTK3 (not libadwaita), so it follows the adw-gtk3 / adw-gtk3-dark theme
# that irori's Color mode sets with gsettings. Tried before: Thunar (#25, look
# didn't fit) and Nautilus (#26, libadwaita ignores the GTK theme).
# System-level rather than home-manager: gvfs, the D-Bus FileManager1 service
# and the dconf defaults below are system services.
##############################################################################
let
  nemo = pkgs.nemo-with-extensions.override {
    extensions = [ pkgs.nemo-fileroller ]; # "Extract here" / "Compress..."
  };
in
{
  environment.systemPackages = [
    nemo
    pkgs.file-roller       # archive backend for nemo-fileroller
    pkgs.ffmpegthumbnailer # video thumbnails
  ];
  # org.freedesktop.FileManager1: browsers' "Show in folder" opens Nemo.
  services.dbus.packages = [ nemo ];

  services.gvfs.enable = true; # Trash, sftp:// / smb://, removable media (pulls in udisks2)

  # Nemo's "Open in Terminal" runs the Cinnamon default terminal (gnome-terminal otherwise).
  # A system dconf default, not locked: changing it in Nemo's settings still works.
  programs.dconf.profiles.user.databases = [{
    settings."org/cinnamon/desktop/applications/terminal".exec = "wezterm";
  }];

  # Open folders (xdg-open, portals) in Nemo. Written to /etc/xdg/mimeapps.list,
  # so a per-user ~/.config/mimeapps.list still wins.
  xdg.mime.defaultApplications."inode/directory" = "nemo.desktop";
}
