{ pkgs, ... }:

##############################################################################
# Nautilus (GNOME Files) for the Hyprland laptops (imported by hyprland-irori.nix).
# System-level rather than home-manager: outside GNOME, Nautilus needs gvfs (trash,
# mounts, network places), dconf for its settings (programs.dconf is on in
# hyprland-irori.nix) and the extension dir that nautilus-open-any-terminal sets.
# Thunar was tried in #25 and reverted (its look didn't fit).
##############################################################################
{
  environment.systemPackages = with pkgs; [
    nautilus
    ffmpegthumbnailer # video thumbnails (Nautilus reads share/thumbnailers)
  ];

  services.gvfs.enable = true;        # Trash, sftp:// / smb://, removable media (pulls in udisks2)
  services.gnome.sushi.enable = true; # Space-bar quick preview

  # "Open in Terminal" in the context menu, with WezTerm.
  programs.nautilus-open-any-terminal = {
    enable = true;
    terminal = "wezterm";
  };

  # Open folders (xdg-open, browser "Show in folder", portals) in Nautilus. Written to
  # /etc/xdg/mimeapps.list, so a per-user ~/.config/mimeapps.list still wins.
  xdg.mime.defaultApplications."inode/directory" = "org.gnome.Nautilus.desktop";
}
