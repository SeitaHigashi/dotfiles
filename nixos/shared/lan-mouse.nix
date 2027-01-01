# lan-mouse (software KVM) as a user service, shared by seita-mac-nix and seita-thinkpad.
# The package is upstream main pinned in ../flake.nix. Way back: use pkgs.lan-mouse again.
{ inputs, pkgs, ... }:
let
  lan-mouse = inputs.lan-mouse.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
{
  networking.firewall.allowedUDPPorts = [ 4242 ]; # shares this host's keyboard/mouse with the other PC

  # lan-mouse receives keyboard/mouse from another PC through Wayland's virtual-input protocols (Deskflow
  # needs the RemoteDesktop portal, which xdg-desktop-portal-hyprland does not implement). No HM module in
  # the locked home-manager, so the daemon is a plain user service. ~/.config/lan-mouse/config.toml (clients,
  # authorized fingerprints) and the TLS cert are left unmanaged: they hold per-machine pairing state.
  home-manager.users.seita = {
    home.packages = [ lan-mouse ];
    systemd.user.services.lan-mouse = {
      Unit = {
        Description = "lan-mouse daemon (software KVM)";
        PartOf = [ "hyprland-session.target" ];
        After = [ "hyprland-session.target" ];
      };
      Service = {
        ExecStart = "${lan-mouse}/bin/lan-mouse daemon";
        Restart = "on-failure";
        RestartSec = 3;
      };
      Install.WantedBy = [ "hyprland-session.target" ];
    };
    # Screen edges are captured through the portal. If it crashes (seen during a nixos-rebuild switch), lan-mouse
    # stops capturing and never retries, so the pointer can't leave this host. Runs on each portal (re)start.
    systemd.user.services.lan-mouse-enable-capture = {
      Unit = {
        Description = "Re-enable lan-mouse input capture after a portal restart";
        After = [ "xdg-desktop-portal-hyprland.service" ];
      };
      Service = {
        Type = "oneshot";
        ExecStart = "-${lan-mouse}/bin/lan-mouse cli enable-capture"; # "-": lan-mouse may not run yet
      };
      Install.WantedBy = [ "xdg-desktop-portal-hyprland.service" ];
    };
  };
}
