{ config, lib, pkgs, ... }:

##############################################################################
# Orca server (stablyai/orca headless runtime, `orca-ide serve`). Other Orca
# desktop/mobile clients on the tailnet pair with it (Settings -> Remote Orca
# Servers) and drive projects, worktrees, terminals and agents on this host,
# with this host's PATH and credentials.
#
# Package: ../pkgs/orca-server.nix (unpatched upstream bundle; needs
# programs.nix-ld, see configuration.nix).
# Docs: docs/services/orca-server.md (pairing, ops), docs/network.md (port).
#
# Way back (disable): comment out ./modules/orca-server.nix in flake.nix.
# That also drops the orca-ide CLI and closes 6768 on tailscale0.
##############################################################################

let
  m = import ../machine.nix;
  orca = pkgs.callPackage ../pkgs/orca-server.nix { };
  port = 6768; # Orca's own default serve port
in
{
  environment.systemPackages = [ orca ];

  ############################################################################
  # Declarative equivalent of what `orca-ide serve service install` would
  # write to ~/.config/systemd/user/orca-serve.service (taken from its
  # --dry-run output on 2026-11-21): same flags and restart policy, but as a
  # system unit with User= (same pattern as multica-daemon) so it lives in
  # this repo. Do not also run `orca-ide serve service install`: two servers
  # on one profile collide (serve exits 3 when the profile is already served).
  #
  # --no-pairing: the service never prints pairing links. Create one from a
  # shell as this user with `orca-ide pair --address <tailscale-ip>`.
  # --bind 0.0.0.0: reachability is decided by the firewall below
  # (tailscale0 only); binding the Tailscale IP directly would make startup
  # depend on tailscaled having come up first.
  # --refuse-public: never accept public source addresses.
  ############################################################################
  systemd.services.orca-server = {
    description = "Orca server (orca-ide serve --supervise)";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    wantedBy = [ "multi-user.target" ];
    startLimitIntervalSec = 900;
    startLimitBurst = 5;
    environment = {
      HOME = "/home/${m.userName}";
      ORCA_USER_DATA_PATH = "/home/${m.userName}/.config/orca";
      # Agent sessions (claude in ~/.nix-profile, git/node in the system
      # profile) inherit this PATH.
      PATH = lib.mkForce "/home/${m.userName}/.nix-profile/bin:/home/${m.userName}/.local/bin:/run/current-system/sw/bin:/usr/bin:/bin";
    };
    serviceConfig = {
      Type = "simple";
      User = m.userName;
      ExecStart = "${orca}/bin/orca-ide serve --supervise --no-pairing --port ${toString port} --bind 0.0.0.0 --refuse-public";
      Restart = "on-failure";
      RestartSec = "10s";
      TimeoutStopSec = "90s";
      # Upstream unit uses this so the terminal daemon (and the shells it
      # owns) survives an orcad restart.
      KillMode = "process";
    };
  };

  # Exposure: tailscale0 only, not the LAN (same policy as openviking/ollama).
  # No Tailscale Service / Serve: clients dial ws://<tailscale-ip>:6768 directly.
  networking.firewall.interfaces."tailscale0".allowedTCPPorts = [ port ];
}
