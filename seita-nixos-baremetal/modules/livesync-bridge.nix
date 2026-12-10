{ config, lib, pkgs, ... }:

##############################################################################
# livesync-bridge: headless Obsidian Self-hosted LiveSync client. Syncs the
# CouchDB `obsidian` DB (modules/couchdb.nix) both ways with plain files in
# ~/.obsidian, so the Vault is readable on this host without the app.
#
# Docs: docs/services/livesync-bridge.md (config.json fields, first start,
#       recovery). When you change this file, update it in the same commit.
##############################################################################

let
  m = import ../machine.nix;
  home = "/home/${m.userName}";
  stateDir = "/var/lib/livesync-bridge";
  vaultDir = "${home}/.obsidian";

  # Pinned upstream source; bump rev + hash to update (docs: "Updating").
  src = pkgs.fetchFromGitHub {
    owner = "vrtmrz";
    repo = "livesync-bridge";
    rev = "1c252305bbddcacd200b8560d3bb786afe0906e9"; # 2026-11-04
    hash = "sha256-YbenBjZd0WfPQ9Djtd7D460JmJzXiWeyBf2rYc4YE6A=";
  };

  # The whole config.json (CouchDB admin password, E2E passphrase, ID key) is a
  # secret. The unit stays off until the file exists; create it with
  # `agenix -e livesync-bridge-config.age` (docs/services/livesync-bridge.md).
  secretFile = ../secrets/livesync-bridge-config.age;
  haveSecret = builtins.pathExists secretFile;
in
{
  config = lib.mkMerge [
  {
    warnings = lib.optional (!haveSecret)
      "livesync-bridge: secrets/livesync-bridge-config.age missing, service not installed";
  }
  (lib.mkIf haveSecret {
    age.secrets.livesync-bridge-config = {
      file = secretFile;
      owner = m.userName;
      mode = "0400";
    };

    systemd.tmpfiles.rules = [ "d ${vaultDir} 0700 ${m.userName} users -" ];

    systemd.services.livesync-bridge = {
      description = "livesync-bridge (Obsidian LiveSync <-> ${vaultDir})";
      after = [ "network-online.target" "couchdb.service" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      # Same Deno release as upstream's Dockerfile (2.9.7); stable has 2.8.
      path = [ pkgs.unstable.deno ];
      environment = {
        LSB_CONFIG = config.age.secrets.livesync-bridge-config.path;
        # npm cache + localStorage (sync checkpoints). Keyed by main.ts's path,
        # so the app dir below must not move.
        DENO_DIR = "${stateDir}/deno";
        DENO_NO_UPDATE_CHECK = "1";
      };
      serviceConfig = {
        Type = "simple";
        User = m.userName; # writes the Vault as the user's own files
        StateDirectory = "livesync-bridge";
        # The store copy is read-only and `deno install` writes node_modules
        # next to it, so run from a fresh writable copy. First start downloads
        # the npm deps into DENO_DIR; later starts install from that cache.
        ExecStart = pkgs.writeShellScript "livesync-bridge-start" ''
          set -eu
          rm -rf ${stateDir}/app
          cp -rT --no-preserve=mode ${src} ${stateDir}/app
          cd ${stateDir}/app
          deno install --frozen
          exec deno task run
        '';
        # always, not on-failure: a fatal config error is caught by main.ts's
        # unhandledrejection handler and the process exits 0 (seen 2026-11-28).
        Restart = "always";
        RestartSec = "30s";
      };
    };
  })
  ];
}
