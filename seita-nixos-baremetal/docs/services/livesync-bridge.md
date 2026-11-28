# livesync-bridge (headless Obsidian LiveSync client)

[livesync-bridge](https://github.com/vrtmrz/livesync-bridge) (by the LiveSync author, Deno) syncs the
CouchDB `obsidian` database ([couchdb.md](couchdb.md)) **both ways** with plain Markdown files in
`~/.obsidian`. It lets scripts and Claude on this host read (and write) the Vault without the
Obsidian app. Module: `modules/livesync-bridge.nix` (added 2026-11-28).

## How it runs

- Source pinned with `fetchFromGitHub` (rev `1c25230`, 2026-11-04). Deno from `pkgs.unstable` (2.9.7, the
  version upstream's Dockerfile uses; stable has 2.8).
- Nothing in `~/src`. Each start copies the source to `/var/lib/livesync-bridge/app` (the store copy is
  read-only and `deno install` writes `node_modules` next to it), runs `deno install --frozen`, then
  `deno task run`.
- `DENO_DIR=/var/lib/livesync-bridge/deno` holds the npm cache (~40 MB, downloaded on the first start, so
  the first start needs internet) and Deno `localStorage`, where the bridge keeps its sync checkpoints.
- Runs as `seita`, so the Vault files belong to the user. The Vault dir is created by tmpfiles (0700).
- Measured 2026-11-28 from a scratch dir with an empty config: install 1.3 s, then
  `LiveSync Bridge is now started!` and stays up.

## Config (agenix: `secrets/livesync-bridge-config.age`)

The whole `config.json` is the secret (admin password, E2E passphrase, ID key). It is passed with
`LSB_CONFIG=/run/agenix/livesync-bridge-config`. **Until the `.age` file exists the module installs nothing**
and evaluation prints a warning.

```sh
cd seita-nixos-baremetal/secrets
agenix -e livesync-bridge-config.age   # paste the JSON below
git add livesync-bridge-config.age     # the flake only sees tracked files
```

```json
{
  "peers": [
    {
      "type": "couchdb",
      "name": "couchdb",
      "group": "main",
      "url": "http://127.0.0.1:5984",
      "database": "obsidian",
      "username": "admin",
      "password": "<sudo sed -n 's/^admin *= *//p' /run/agenix/couchdb-admin>",
      "passphrase": "<E2E encryption passphrase>",
      "obfuscatePassphrase": "<same as passphrase unless set separately>",
      "idDerivationKey": "<64-hex ID key, or the plugin's recovery code as-is>",
      "pathNormalizationVersion": 0,
      "baseDir": "",
      "useRemoteTweaks": true
    },
    {
      "type": "storage",
      "name": "vault",
      "group": "main",
      "baseDir": "/home/seita/.obsidian/",
      "pathNormalizationVersion": 0,
      "scanOfflineChanges": true
    }
  ]
}
```

Values must match the existing clients (Windows/Android plugin settings):

- `passphrase` / `obfuscatePassphrase`: E2E encryption and path obfuscation are on for this Vault.
- `idDerivationKey` (64-hex key or the recovery code; `util.ts` accepts both): recent LiveSync derives chunk and obfuscated document IDs from a separate key. Without
  it the plugin cannot read what the bridge writes.
- `pathNormalizationVersion`: `0` = legacy path identity, `1` = Unicode NFC. Must equal the clients'
  setting (read it from `tweak_values` in `GET /obsidian/_local/obsydian_livesync_milestone`) and must be set
  on **both** peers: an omitted value is `0`, and a mismatch inside a group stops the bridge with
  `Peers in group "main" must use the same pathNormalizationVersion (found 1 and 0)` (2026-11-28).
- `baseDir` of the storage peer must be absolute: Deno does not expand `~`, and a relative path lands
  in the app dir, which is wiped on every start.
- The admin password is a copy of `couchdb-admin`; rotating that one means re-editing this file too.

## Status

First real start 2026-11-28 12:45: all 4 notes of the remote fetched and decrypted into `~/.obsidian`
(Japanese names intact), and a note written here was uploaded within a second
(`Document saved: bridge-test.md`). The first attempt stopped on the path identity mismatch below
before writing anything.

## First start

1. Snapshot first, since a config mismatch can write documents the clients cannot read:
   `sudo zfs snapshot rpool/var/lib@pre-livesync-bridge`.
2. Leave `~/.obsidian` empty, `sudo nixos-rebuild switch`, then `journalctl -u livesync-bridge -f`.
3. Check the notes appear decrypted and the count matches the Windows Vault.
4. Round trip: create a note here → appears on Windows/Android; edit on Windows → file here changes.
   `journalctl -u couchdb` shows the bridge's requests with user `admin`.

Recovery: `systemctl stop livesync-bridge`, then roll back `rpool/var/lib` to the snapshot (couchdb data)
or rebuild the remote from Windows ([couchdb.md](couchdb.md) "Client setup").

## Updating

Bump `rev` and `hash` in the module (`nix-prefetch-git https://github.com/vrtmrz/livesync-bridge`). The app
dir is recreated every start; the checkpoints in `DENO_DIR` are keyed by `main.ts`'s path, which does not
change. Upstream notes that the first connection after an upgrade may re-read remote changes from the start.

## Operations

```
systemctl status livesync-bridge
journalctl -u livesync-bridge -f
sudo systemctl restart livesync-bridge
```

The process exits 0 even on a fatal config error (main.ts swallows unhandled rejections), so the unit
uses `Restart=always`; a config error shows up as a restart every 30 s in the journal.

Full rescan: the bridge has `--reset` (clears checkpoints); run it once by hand as `seita` with the same
environment, or delete `/var/lib/livesync-bridge/deno/location_data`.

Disable: comment out `./modules/livesync-bridge.nix` in `flake.nix` (or move the `.age` file away).
