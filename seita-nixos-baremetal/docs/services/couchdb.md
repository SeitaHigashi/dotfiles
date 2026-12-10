# CouchDB (Obsidian Self-hosted LiveSync)

Sync server for the Obsidian plugin [Self-hosted LiveSync](https://github.com/vrtmrz/obsidian-livesync).
Native NixOS `services.couchdb` in `modules/couchdb.nix` (added 2026-11-28, CouchDB 3.5.1 from the
base nixpkgs). Chosen over podman because the LiveSync settings fit `extraConfig` and the admin
password can come from agenix via `extraConfigFiles`.

## Access (tailnet only)

- Clients: `https://obsidian.tail5426c0.ts.net` (Tailscale Service `svc:obsidian`, 443 → `127.0.0.1:5984`).
  Devices must be on the tailnet. Mobile Obsidian needs valid HTTPS, which Serve provides.
- On the host: `http://127.0.0.1:5984` (Fauxton UI at `/_utils/`).
- Every request needs auth (`require_valid_user`).

## Settings

`extraConfig` declares what upstream `utils/couchdb/provision.ts` would PUT through `_config`:
`single_node`, `cluster.n = 1`, `require_valid_user` (chttpd + chttpd_auth), `WWW-Authenticate`, CORS for
`app://obsidian.md,capacitor://localhost,http://localhost` with credentials,
`max_http_request_size = 4294967296`, `max_document_size = 50000000`. Logs go to journald.
Runtime changes made via `_config` land in `/var/lib/couchdb/local.ini`, which overrides the
Nix-declared values — keep settings in Nix.

Data: `/var/lib/couchdb` (on `rpool/var/lib`, replicated to dpool by `modules/replication.nix`).

## Users and databases

| User | Role | Database | Used by |
|---|---|---|---|
| `admin` | server admin | all | **Obsidian clients** (decided 2026-11-28), [livesync-bridge](livesync-bridge.md) |
| `livesync` | member only | `obsidian` | nobody — dormant fallback |

`couchdb-livesync-setup.service` (oneshot, idempotent) creates `_users`, `_replicator`, the
`livesync` user, the `obsidian` DB and its `_security` member list. Keep it enabled even with
admin clients: `single_node` alone does not create `_users`/`_replicator` (first boot logged
`Missing system database _users`). Another app gets its own user + DB the same way.

### Why admin

LiveSync's rebuild ("Overwrite Server Data with This Device's Files", and the setup wizard's
"new remote" path) starts with `DELETE /obsidian/`. CouchDB lets only a **server** admin delete a
database; a DB-level admin in `_security` cannot. With `livesync` the wizard got 401 there,
aborted half-way and left the plugin suspended (see Troubleshooting). Limiting a leaked device
password to one DB is little gain on a tailnet-only, auth-required server with one app.

Back to `livesync` (option B): clients switch user to `livesync`, then
`sudo systemctl restart couchdb-livesync-setup` (a client rebuild deletes and recreates the DB,
which drops the `_security` member list; the unit puts it back). Rebuilds then need a temporary
switch to `admin`.

## Secrets (agenix)

| File | Content | Used by |
|---|---|---|
| `secrets/couchdb-admin.age` | INI: `[admins]` / `admin = <password>` | `services.couchdb.extraConfigFiles`, setup unit |
| `secrets/couchdb-livesync.age` | plain password of `livesync` | setup unit (dormant user) |

Read the admin password (typed into the plugin): `sudo sed -n 's/^admin *= *//p' /run/agenix/couchdb-admin`.
`livesync` rotation: the setup unit accepts 409 for an existing user, so a new `couchdb-livesync` secret does
not change the stored password — update it with a `PUT /_users/org.couchdb.user:livesync`
including the current `_rev`.

## Client setup

Plugin → Remote: CouchDB. URI `https://obsidian.tail5426c0.ts.net`, user `admin`, password from
above, database `obsidian`. End-to-end encryption and path obfuscation are on (passphrase stays on
the devices).

First device (the authoritative Vault): set up, then rebuild ("Overwrite Server Data with This
Device's Files"). Other devices: import the first device's setup URI ("Copy settings as a new
setup URI") so the passphrase is not retyped, then Fetch ("Reset Synchronisation on This Device").
Verified 2026-11-28 with Windows (rebuild, `DELETE` 200 → `_revs_diff` → `_bulk_docs` 201) and
Android.

## Troubleshooting (LiveSync 1.0.52)

- **"SCRAM detected"** on every start = the file `redflag.md` exists at the Vault root. Deleting the
  local DB or re-running setup does not remove it. Close Obsidian, delete it, then check
  Hatch → 緊急対応スイッチ (Scram Switches: "監視の一時停止" / "データベース反映の一時停止") are off.
  Maintenance → Scram! → "Flag and restart" creates it.
- **Scheduled operations are flag files** at the Vault root: `flag_rebuild.md` / `redflag2.md`
  (rebuild), `flag_fetch.md` / `redflag3.md` (fetch). With both present the fetch ran first and, on
  a just-emptied remote, failed with "The database and settings use different path identity
  versions" ("Error during vault initialisation"). Keep only the flag for the operation you want.
- Plugin errors are only in its own log (Show log, or `livesync_log_<date>.md` in the Vault while
  suspended); server-side, `journalctl -u couchdb` shows one line per request with user and status.
- `GET /_node/_local/_config` 401 means the client is not a server admin (the plugin's
  "check database configuration" needs admin). The settings it checks are already in Nix.

## Operations

```
systemctl status couchdb couchdb-livesync-setup
journalctl -u couchdb -f
curl -u admin:… http://127.0.0.1:5984/_up
```
