{ pkgs, ... }:

##############################################################################
# Thunar file manager for the Hyprland laptops (imported by hyprland-irori.nix).
# System-level rather than home-manager: Thunar leans on system services that a
# user profile can't provide (D-Bus/systemd units from the package, gvfs for
# trash and mounts, tumbler for thumbnails, xfconf for its settings).
##############################################################################
{
  programs.thunar = {
    enable = true; # also turns on programs.xfconf (Thunar keeps its preferences there)
    plugins = with pkgs; [
      thunar-archive-plugin # "Extract here" / "Create archive" (uses file-roller below)
      thunar-volman         # automount and open removable drives
    ];
  };

  services.gvfs.enable = true;   # Trash, network places (sftp://, smb://), removable media
  services.tumbler.enable = true; # thumbnail D-Bus service

  environment.systemPackages = with pkgs; [
    file-roller       # archive backend for thunar-archive-plugin
    ffmpegthumbnailer # video thumbnails for tumbler
  ];

  # Open folders (xdg-open, browser "Show in folder", portals) in Thunar. Written to
  # /etc/xdg/mimeapps.list, so a per-user ~/.config/mimeapps.list still wins.
  xdg.mime.defaultApplications."inode/directory" = "thunar.desktop";
}
