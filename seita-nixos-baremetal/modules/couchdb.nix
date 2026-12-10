{ config, lib, pkgs, ... }:

##############################################################################
# CouchDB (native NixOS module) as the sync server for Obsidian Self-hosted
# LiveSync. Listens on 127.0.0.1:5984 only; devices reach it through
# Tailscale Serve as svc:obsidian (modules/reverse-proxy.nix).
#
# Docs:
#   docs/services/couchdb.md   settings, secrets, client setup, operations
#   docs/network.md            svc:obsidian 443 -> 127.0.0.1:5984
#
# When you change this file, update the docs above in the same commit.
##############################################################################

let
  port = 5984;
  # Clients connect as the server admin (LiveSync rebuilds DELETE the DB, which
  # only a server admin may do). The non-admin livesync user + its member list
  # stay as a dormant fallback (docs/services/couchdb.md "Why admin").
  livesyncUser = "livesync";
  livesyncDb = "obsidian";
in
{
  # INI "[admins]\nadmin = <password>": kept out of the Nix store via
  # extraConfigFiles. CouchDB writes the hashed form into local.ini itself.
  age.secrets.couchdb-admin = {
    file = ../secrets/couchdb-admin.age;
    owner = "couchdb";
    mode = "0400";
  };
  # Plain password of the dormant livesync user (fallback; clients use admin).
  age.secrets.couchdb-livesync = {
    file = ../secrets/couchdb-livesync.age;
    mode = "0400";
  };

  services.couchdb = {
    enable = true;
    bindAddress = "127.0.0.1";
    inherit port;
    extraConfigFiles = [ config.age.secrets.couchdb-admin.path ];
    # Same values the upstream provisioning script (utils/couchdb/provision.ts)
    # PUTs via _config, declared here instead.
    extraConfig = {
      couchdb = {
        single_node = true;
        max_document_size = 50000000;
      };
      chttpd = {
        require_valid_user = true;
        max_http_request_size = 4294967296;
        enable_cors = true;
      };
      # One replica per shard: upstream's enable_single_node sets this; without it
      # every DB creation logs "Request to create N=3 DB but only 1 node(s)".
      cluster.n = 1;
      chttpd_auth.require_valid_user = true;
      httpd = {
        "WWW-Authenticate" = ''Basic realm="couchdb"'';
        enable_cors = true;
      };
      cors = {
        credentials = true;
        origins = "app://obsidian.md,capacitor://localhost,http://localhost";
      };
      log.writer = "journald";
    };
  };

  # Idempotent: creates the LiveSync user, its database and the database's
  # member list. 409/412 (already exists) are accepted.
  # ponytail: an existing user keeps its old password; rotating the secret
  # needs a manual password update (docs/services/couchdb.md).
  systemd.services.couchdb-livesync-setup = {
    description = "Create the Obsidian LiveSync user and database in CouchDB";
    after = [ "couchdb.service" ];
    requires = [ "couchdb.service" ];
    wantedBy = [ "multi-user.target" ];
    path = [ pkgs.curl pkgs.gnused ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      set -euo pipefail
      admin_pw=$(sed -n 's/^admin *= *//p' ${config.age.secrets.couchdb-admin.path})
      user_pw=$(cat ${config.age.secrets.couchdb-livesync.path})
      url=http://127.0.0.1:${toString port}

      req() { # method path [body]; prints HTTP status
        curl -sS -o /dev/null -w '%{http_code}' -u "admin:$admin_pw" \
          -H 'Content-Type: application/json' -X "$1" "$url$2" ''${3:+--data "$3"}
      }
      ok() { # status accepted...
        local s=$1; shift
        for a in "$@"; do [ "$s" = "$a" ] && return 0; done
        echo "unexpected HTTP $s" >&2; return 1
      }

      for _ in $(seq 1 60); do
        [ "$(req GET /_up)" = 200 ] && break
        sleep 1
      done

      ok "$(req PUT /_users)" 201 202 412
      ok "$(req PUT /_replicator)" 201 202 412
      ok "$(req PUT /_users/org.couchdb.user:${livesyncUser} \
        "{\"name\":\"${livesyncUser}\",\"password\":\"$user_pw\",\"roles\":[],\"type\":\"user\"}")" 201 202 409
      ok "$(req PUT /${livesyncDb})" 201 202 412
      ok "$(req PUT /${livesyncDb}/_security \
        '{"admins":{"names":[],"roles":[]},"members":{"names":["${livesyncUser}"],"roles":[]}}')" 200
    '';
  };
}
