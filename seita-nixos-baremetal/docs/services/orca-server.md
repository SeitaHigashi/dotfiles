# Orca server

Headless [stablyai/Orca](https://github.com/stablyai/orca) runtime (`orca-ide serve`). Orca
desktop/mobile clients on the tailnet pair with it and drive projects, worktrees, terminals and
agents on this host. Added 2026-11-21 (SEI-290).

| | |
|---|---|
| Module | `modules/orca-server.nix` (systemd `orca-server.service`, `User=seita`) |
| Package | `pkgs/orca-server.nix` (upstream `orca-server-linux-x64.tar.gz`) |
| Endpoint | `ws://100.125.10.21:6768`, tailscale0 only (no Tailscale Service / Serve) |
| Profile data | `~/.config/orca` (`ORCA_USER_DATA_PATH`), `~/.orca` |
| Logs | `journalctl -u orca-server` |

## Pairing a client

The service runs with `--no-pairing`, so it never prints a link. Create one from a shell as
`seita`:

```sh
orca-ide pair --address 100.125.10.21          # desktop client: Settings -> Remote Orca Servers -> Add Server
orca-ide pair --mobile --address 100.125.10.21 # Orca Mobile (QR)
orca-ide pair --address 100.125.10.21 --rotate # replace an unused link
```

Pass the Tailscale IP, not the MagicDNS name: per `orca-ide serve --help`, a hostname as the
pairing address makes the server accept public source addresses (the unit also sets
`--refuse-public`).

A paired client can open terminals here, so it effectively has `seita`'s shell. Desktop control
(`orca-ide computer`) stays off unless a link is made with `--grant-desktop-control`. Upstream
docs list paired clients under "Shared Server Access" in the desktop UI; how to revoke one from a
headless host was not verified.

Agent sessions use the unit's PATH (`~/.nix-profile/bin`, `~/.local/bin`, system profile) and
this host's logins (`claude`, `git`, …). Add provider accounts headlessly with
`orca-ide account add --agent claude`.

## Gotchas

- **Do not run `orca-ide serve service install`.** It would add a second (user) unit on the same
  profile; `serve` exits 3 when the profile is already served. `orca-ide serve service status`
  reports "not installed" for the same reason (it only knows its own user unit); use
  `systemctl status orca-server`.
- **Needs `programs.nix-ld`.** The bundle must stay byte-identical (orcad verifies its bundled
  artifacts; an autoPatchelf'd node fails with "Profile preflight did not run under the expected
  candidate runtime"), so its glibc binaries run through nix-ld.
- `KillMode=process` (as upstream): the terminal daemon and its shells survive a restart of
  orcad. A `systemctl stop` therefore leaves them running until they exit.
- Updating: bump `version` and `hash` in `pkgs/orca-server.nix` (hash from the release's
  `orca-server-sha256sums.txt`, converted with `nix hash convert --to sri`).
