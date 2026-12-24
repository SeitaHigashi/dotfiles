{ config, lib, pkgs, ... }:

##############################################################################
# discord-agent (autonomous Discord agent, Rust, developed at ~/src/discord-agent)
# as a systemd *user* unit of the main user, so it can be restarted without sudo.
#
# Runs the latest commit on `main`: every start first builds
# git+file://~/src/discord-agent?ref=main (committed code only, the working
# tree is ignored) into a GC-rooted out-link, then runs that binary.
# Deploy a new commit:  systemctl --user restart discord-agent
# A failed build is non-fatal ("-" prefix): the previous out-link keeps running.
#
# Config/secrets: ~/src/discord-agent/.env (not in the store). DB_PATH is
# relative there, so WorkingDirectory must stay the repo root.
# Logs: journalctl --user -u discord-agent
#
# To disable: set `enable = false` below (keeps the unit definition).
##############################################################################

let
  m = import ../machine.nix;
  # Disabled 2026-12-01: replaced by modules/kiki.nix (project renamed). Way back: set true and disable kiki.nix.
  enable = false;
  repo = "/home/${m.userName}/src/discord-agent";
  outLink = "/home/${m.userName}/.local/state/discord-agent/result";
in
lib.mkIf enable {
  # Keep the user manager (and this unit) running without a login session.
  users.users.${m.userName}.linger = true;

  systemd.user.services.discord-agent = {
    description = "discord-agent (autonomous Discord agent, latest main commit)";
    # User units cannot order after system units (llama-cpp.service);
    # Restart covers the LLM not being up yet.
    wantedBy = [ "default.target" ];
    # Only start for the main user.
    unitConfig.ConditionUser = m.userName;

    path = [ config.nix.package pkgs.git ];
    environment = {
      RUST_LOG = "info,serenity=warn";
      NO_COLOR = "1";
    };

    serviceConfig = {
      Type = "simple";
      WorkingDirectory = repo;
      EnvironmentFile = "${repo}/.env";
      ExecStartPre = "-${config.nix.package}/bin/nix build git+file://${repo}?ref=main --out-link ${outLink}";
      ExecStart = "${outLink}/bin/discord-agent";
      TimeoutStartSec = "20min"; # cold cargo build
      Restart = "on-failure";
      RestartSec = "10s";
    };
  };
}
