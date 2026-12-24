# Network boundary

Implementation: [`modules/network.nix`](../modules/network.nix), [`modules/reverse-proxy.nix`](../modules/reverse-proxy.nix)

## Shape

- `exporter`s and VictoriaMetrics bind `127.0.0.1` only — never exposed.
- HTTP services are consolidated behind one Tailscale Serve/Funnel entry point
  (`modules/reverse-proxy.nix`). TLS termination is `tailscaled`, certificates
  are fetched automatically for the MagicDNS name.
- Minecraft (25565) and n8n (5678) are the only services opened to the LAN.

## Why Tailscale Serve, not nginx + ACME

This repo has no secrets store for TLS certificates. `nginx` + ACME would need either:

- HTTP-01, which requires opening 80/tcp to the WAN (breaks the tailnet-only posture), or
- DNS-01, which requires an API token (a second secret to manage).

Tailscale Serve lets `tailscaled` obtain and renew Let's Encrypt certificates
for the MagicDNS name itself, with zero secrets and no extra resident unit.

The `Serve` configuration lives only in `/var/lib/tailscale` state (not git,
not the Nix store) by design of the tool, which conflicts with this repo's
"config lives in git" rule. `modules/reverse-proxy.nix` works around this by
wrapping `tailscale serve reset` + one `tailscale serve`/`funnel` command per
route in a oneshot systemd unit (`tailscale-serve.service`), so the `routes`
list in that file is the single source of truth — remove a line there and the
mount disappears from the live host on the next `switch`.

**Caveat**: `RemainAfterExit = true` means the unit re-runs when its *own*
content changes (e.g. a route added/removed), but the FQDN itself never
appears in `ExecStart` (only `--set-path` and port numbers do — the FQDN is
only used in comments and `root_url`). So renaming the host or changing the
tailnet does **not** trigger a restart automatically; run
`sudo systemctl restart tailscale-serve` by hand after such a rename (hit
during the 2026-08-01 `seita-nix-baremetal` → `seita-nixos-baremetal` rename).

## Tailscale Services

A `routes` row may carry `service = "<name>"`. Such a row is advertised as a
Tailscale Service (`tailscale serve --service=svc:<name> --https=<port> <backend>`)
instead of a node-level mount, so it gets its own MagicDNS name
(`https://<name>.tail5426c0.ts.net`) independent of the node FQDN.

Keep this table in sync with the keys of `tailscale serve status --json | jq .Services`
(last checked 2026-11-07 after the SEI-245 9451 removal: `svc:grafana`, `svc:share`, `svc:webui`; re-checked 2026-11-07 after the SEI-246 switch: `svc:grafana`, `svc:llm`, `svc:share`, `svc:webui`; re-checked 2026-11-07 after the SEI-247 switch: `svc:grafana`, `svc:llm`, `svc:n8n`, `svc:share`, `svc:webui`).

| svc | MagicDNS | Port | Backend | Approval | Created | Notes |
|---|---|---|---|---|---|---|
| `svc:webui` | `webui.tail5426c0.ts.net` | 443 | `127.0.0.1:8080` (Open WebUI) | Host approval after advertising (SEI-240; method not recorded) | 2026-11-04 | `WEBUI_URL` points here (SEI-243). Node-level `443` `/` row removed (SEI-243, coexistence ended immediately); `/grafana` later moved to `svc:grafana` (SEI-244). |
| `svc:grafana` | `grafana.tail5426c0.ts.net` | 443 | `127.0.0.1:3000` (Grafana) | Manual approval in the admin console (SEI-244). `autoApprovers.services` with key `svc:*` → `["tag:server"]` passed policy validation but did not approve the host (named key `svc:grafana` untested) | 2026-11-04 | Grafana `root_url` points here (SEI-244). Node-level `443` `/grafana` row removed (SEI-244; coexistence impossible, see below) — node `443` has no rows. ACL: reached from a tailnet member PC under the current grants, accepted by Seita 2026-11-04 (no separate tagged-device result recorded). |
| `svc:share` | `share.tail5426c0.ts.net` | 443 | Directory `/home/seita/share` (static files; `--service` accepts a path backend: same `Path` handler as node-level serve, checked in tailscale 1.98.10 source `cmd/tailscale/cli/serve_v2.go` `applyWebServe` and `ipn/ipnlocal/serve.go`) | Host approval by Seita (SEI-245; method not recorded) | 2026-11-06 | Measured 2026-11-06 from the host itself: `/` 200 and byte-identical to `:9451/`, a PNG under `out/` 200 with matching size, missing path 404. Node-level `9451` row removed 2026-11-07 (SEI-245; Seita confirmed a member PC reaches svc:share and waived the coexistence period; measured after the switch from the host: `:9451/` connection refused (curl exit 7), `share.` still 200, `.TCP` keys no longer list 9451). Known issue, fixed later (not in SEI-245): links in `~/share/index.html` may break under `svc:share`. Caller moved 2026-11-07 with Seita's approval: the default output URL in `~/.claude/CLAUDE.md` now points here (was `…:9451/`). |
| `svc:llm` | `llm.tail5426c0.ts.net` | 443 | `127.0.0.1:8888` (llama-swap) | Host approval by Seita (SEI-246; method not recorded) | 2026-11-07 | **No auth — never on Funnel.** Measured 2026-11-07 from the host after the switch: `/v1/models` 200. First cert took ~3m45s (00:33:10 → 00:36:54 JST; `SetDNS` to controlplane repeatedly hit `context deadline exceeded`, TLS handshakes hung until then) vs ~33s for `svc:grafana`/`svc:share` — expect a few minutes of timeouts right after a new Service is approved. Shared to nmtak16 via grant `autogroup:shared` → `svc:llm` `tcp:443` (to be added by Seita). Node-level `9448` row removed in SEI-255 (nmtak16 did not use it; its Muse client could not reach `llm.`/`webui.`/`grafana.` — all `000` Empty reply via the Muse tunnel proxy on 2026-11-07, so the grant is unverified from nmtak16). The shared acl row (node IP:9448) is deleted by Seita in the ACL policy. Measured 2026-11-08 from the host after switch: `https://seita-nixos-baremetal.tail5426c0.ts.net:9448/v1/models` → connection refused (000); `https://llm.tail5426c0.ts.net/v1/models` → 200. n8n / Open WebUI keep `127.0.0.1:8888` direct. |
| `svc:n8n` | `n8n.tail5426c0.ts.net` | 443 | `127.0.0.1:5678` (n8n editor + webhooks) | Host approval by Seita (SEI-247; method not recorded) | 2026-11-07 | `WEBHOOK_URL` and `N8N_EDITOR_BASE_URL` point here (SEI-247). Measured 2026-11-07 from the host after the switch: `n8n.` `/healthz` 200 and `/` 200, node `:8443/healthz` still 200 (coexistence works: n8n routes webhooks by path). Seita confirmed a member PC reaches `n8n.` and Tasker posts through it (2026-11-07). Callers moved 2026-11-07: Tasker export and seita-n8n-workflows docs (`9c0f16d` in that repo). Node-level `8443` row removed 2026-11-07 (SEI-247; Seita waived the coexistence period). Measured after the switch (10:01 JST) from the host: `:8443/healthz` connection refused (curl exit 7), `n8n.` `/healthz` and `/` 200, `.TCP` keys no longer list 8443. **Caveat found then:** Tasker's hourly run at 10:00:02 JST (executions 10877/10878, `StepsRecord` only) still posted to `Host: …:8443` — the manually run task was repointed, the hourly one was not. Resolved the same day: from the 11:00 JST hourly run on (executions 10882–10893), every Tasker post arrives with `Host: n8n.tail5426c0.ts.net`. LAN `http://<LAN IP>:5678/` unchanged (standing decision). Only external caller of `:8443`: the phone Tasker profile (`~/src/seita-n8n-workflows/tasker/health-to-n8n.tsk.xml`, `/webhook/health-…`); Grafana alerting, host-notify, discord-bot and the n8n MCP use `127.0.0.1:5678` directly. |
| `svc:multica` | `multica.tail5426c0.ts.net` | 443 | `127.0.0.1:3001` (Multica frontend; it proxies `/api`, `/v1`, `/ws`, `/health`, `/auth` to the backend) | Host approval by Seita (SEI-260; method not recorded) | 2026-11-13 | One port for browser and `multica-cli` (see "Multica: one Serve port"). `FRONTEND_ORIGIN` / `CORS_ALLOWED_ORIGINS` / `MULTICA_APP_URL` / `MULTICA_PUBLIC_URL` point here. Measured 2026-11-13 from the host after the switch: `/health` 200 JSON, `/api/me` 401 (backend), `/` 200 HTML, CLI `issue get` OK. Callers moved 2026-11-13: browser (Seita), host daemon `server_url`/`app_url` (21:07 JST; runs claimed and reported through it), Moko VM `app_url` (Moko; its `server_url` stays an SSH tunnel to `127.0.0.1:8082` because the VM cannot resolve Service names, curl 000). Node-level `9444` / `9445` rows and the `:9444` CORS origin removed afterwards (SEI-260; nothing else referenced them). GitHub webhook Funnel (`10000`) unaffected. |
| — fukurou | — | 9446 / 9447 | `8765` / `7878` | — | — | Node-level (on hold) |
| `svc:automuteus` | `automuteus.tail5426c0.ts.net` | 443 / 9450 | `127.0.0.1:8123` (galactus, bot `HOST`) / `127.0.0.1:8084` (API, `API_SERVER_URL`) | Approved by Seita (SEI-263; method not recorded) | 2026-11-14 | One Service, two ports. Node-level `9449` / `9450` rows removed 2026-11-14 after Seita confirmed capture works. Rollback: `automuteusGalactusUrl`/`ApiUrl` back to `…:9449`/`:9450`. Measured 2026-11-14 from the host: `https://automuteus.…/` 200, `:9450/` 404 (API has no root route); bot/API units run with the svc URLs; galactus log shows a live capture session. |
| `svc:hermes` | `hermes.tail5426c0.ts.net` | 443 / 9454 | `127.0.0.1:19119` (dashboard, no auth) / `127.0.0.1:18642` (gateway API, key auth) | Pending: Seita approves in the admin console after the switch (SEI-301) | — | One Service, two ports. Node-level `9453` / `9454` rows removed (SEI-301); rollback: uncomment them in `routes`. `dashboard.public_url` still points at `:9453` until Moko repoints it to `https://hermes.…`. Not yet applied. |
| `svc:obsidian` | `obsidian.tail5426c0.ts.net` | 443 | `127.0.0.1:5984` (CouchDB for Obsidian LiveSync; auth required) | Approved by Seita in the admin console (method not recorded) | 2026-11-28 | Name follows the use (Obsidian), not the backend; module is `modules/couchdb.nix`. Measured 2026-11-28 after the switch: unauthenticated `/` 401, CORS preflight from `app://obsidian.md` 204; Windows and Android sync through it (`docs/services/couchdb.md`). |
| `svc:quiz` | `quiz.tail5426c0.ts.net` | 443 | `127.0.0.1:8190` (quiz PoC `delivery` public listener: API + Flutter Web, `~/src/poc-quiz`) | Pending: Seita approves in the admin console after the switch | — | **Never serve `127.0.0.1:8191`** (delivery's internal ingest API). Not yet applied. |
| `svc:couple` | `couple.tail5426c0.ts.net` | 443 | `127.0.0.1:8095` (couple chat PoC server, `~/src/poc-couple`, modules/couple.nix) | Pending: Seita approves in the admin console after the switch | — | No auth (`X-User-Id` only): never funnel. Not yet applied. |
| `svc:couple2` | `couple2.tail5426c0.ts.net` | 443 | `127.0.0.1:8096` (couple chat PoC v2 server, `~/src/poc-couple2`, modules/couple2.nix) | Approved by Seita in the admin console | 2026-12-08 | No auth (`X-User-Id` only): never funnel. Measured 2026-12-08 after the switch: `/api/config` without a user 401 `unknown_user` over IPv4 and IPv6. |
| `svc:ntfy` | `ntfy.tail5426c0.ts.net` | 443 | `127.0.0.1:2586` (self-hosted ntfy 2.26.0 for couple2 push, modules/couple2.nix) | Approved by Seita in the admin console | 2026-12-08 | No auth (unguessable per-user topics only): never funnel. Measured 2026-12-08: `/v1/health` `{"healthy":true}`; IPv4 timed out for a few minutes after approval while IPv6 already worked (DNS A record lag), then 200. |
| — seita-health | — | 9452 | `8090` | — | — | Node-level (on hold) |
| — Multica webhook Funnel | — | 10000 | `8083` (nginx) | — | — | Node-level (on hold; Funnel) |

- **Service rows come last.** `reverse-proxy.nix` emits all plain rows first and
  the Service rows after them. The unit runs under `set -euo pipefail`, so a
  failing Service command (e.g. missing tag, below) must not abort the plain rows.
- **The host needs `tag:server`.** A node can only host a Service when it
  carries a tag the Service allows; without it the `serve --service` command
  fails.
- Service rows are included in `httpsPorts` (firewall): traffic to a Service VIP
  still enters via `tailscale0` on its `httpsPort`. `svc:webui` / `svc:grafana` keep
  `443` open even once the node-level `/grafana` row is gone.
- **Grafana has no working coexistence.** `root_url` decides the prefix Grafana puts
  on its redirects and asset URLs, so only one of `grafana.<tailnet>/` and
  `<node>/grafana/` can work at a time. After the SEI-244 switch the old
  `/grafana/` path still reaches the backend, but its redirects drop the
  `/grafana` prefix (measured 2026-11-04: `/grafana/` → `302 /login` → `404` on the node).

**Rolling back a Service** (in this order):

1. Point callers back at the node URL (for `svc:webui`: `WEBUI_URL = baseUrl`
   in `reverse-proxy.nix`, and uncomment the node-level `443` `/` row; for
   `svc:grafana`: `root_url = "${baseUrl}/grafana/"`, and restore the node-level
   `443` `/grafana` row if it was removed; for `svc:share`: point callers such as
   `~/.claude/CLAUDE.md` back at `…:9451/` and restore the node-level `9451` row if
   it was removed; for `svc:llm`: point nmtak16 and other PCs' base URLs back at
   `…:9448/v1`, and restore the node-level `9448` row and the shared acl row
   (node IP:9448) if they were removed; for `svc:n8n`: set `n8nUrl` back to
   `"https://${fqdn}:8443"` in `reverse-proxy.nix`, point Tasker and the
   seita-n8n-workflows docs back at `…:8443`, and restore the node-level `8443` row if
   it was removed; for `svc:multica`: set `multicaUrl` back to `"https://${fqdn}:9444"`,
   uncomment the node-level `9444` / `9445` rows and `multicaNodeUrl`, and point the host
   daemon's and Moko VM's `server_url` / `app_url` back at `…:9444`).
2. Remove the `service` row and `nixos-rebuild switch`.
3. `sudo tailscale serve drain svc:<name>`
4. `sudo tailscale serve clear svc:<name>` — `tailscale serve reset` (run at the
   top of the unit) does *not* clear Service advertisements, so steps 3–4 are
   always manual.

## The `--set-path` prefix-stripping trap

Tailscale Serve strips the mount prefix before forwarding to the backend: a
request to `/grafana/login` arrives at the backend as `/login`. An app placed
under a subpath therefore needs the asymmetric setting "listen at `/`, but
generate URLs with the subpath prefix" — this is why each app below needs its
own follow-up config. Apps that can't do this at all get their own port at
the Serve root instead.

| App | Placement | Why |
|---|---|---|
| Open WebUI | `svc:webui` `443` root (node-level `443` root until 2026-11-04) | No `root_path`/subpath support at all — checked source (open-webui 0.6.9's `open_webui/main.py`, no `root_path` in the whole codebase). Static assets and API calls break under any subpath. |
| Grafana | `svc:grafana` `443` root (SEI-244; node-level `/grafana` under `443` before, removed) | Under the old subpath: `root_url` absolute + `serve_from_sub_path = false` makes Grafana listen at `/` but generate `/grafana/...` URLs — matches the prefix-stripping proxy. Setting `serve_from_sub_path = true` causes an infinite redirect loop (verified: `curl -L` hits `--max-redirs`). |
| n8n | `svc:n8n` `443` root (SEI-247; the node-level `8443` root row was removed 2026-11-07) | `N8N_PATH` only rewrites the frontend's `window.BASE_PATH`; the backend keeps listening at `/`. Under a prefix-stripping proxy that alone works, but it breaks the LAN's direct `http://<LAN IP>:5678/` access — the HTML references `/n8n/assets/*.js` but the backend serves its catch-all HTML there instead (verified on hardware: white screen). Since n8n must stay open on the LAN too, it gets its own port with no `N8N_PATH` set. |
| ComfyUI (disabled since 2026-09-24, route commented out) | `9443` root (separate port) | Frontend calls the API via absolute paths; no reverse-proxy subpath support. `443`/`8443` are taken. |
| Multica | `svc:multica` `443` root (SEI-260; node-level `9444` / `9445` roots removed) | Next.js frontend assumes `window.origin`-relative absolute paths (`/api`, `/ws`); incompatible with prefix stripping. |
| fukurou-webui | `9446` root (separate port) | Single dev test page, `index.html` embedded in the binary — no subpath awareness. |
| fukurou-server (wss) | `9447` root (separate port) | See "fukurou-server wss" below. |
| seita-health | `9452` root (separate port) | Axum app with absolute paths (`/static`, form posts); no subpath support. Backend is `127.0.0.1:8090` (`modules/health.nix`). |
| llama.cpp | `svc:llm` `443` root (SEI-246); node-level `9448` root removed (SEI-255), was added 2026-09-21 | OpenAI-compatible clients can't always put a path in their base URL, same reasoning as Open WebUI. `443`/`8443` taken. **No auth** — tailnet-reachable but any tailnet member can use the model; deliberately not put on Funnel. |
| Ollama | not on Serve at all | See below. |

## Ollama bypasses Serve entirely

Ollama listens on `tailscale0:11434` directly (`modules/ollama.nix`), not
through `modules/reverse-proxy.nix`. Two reasons:

1. The `ollama` CLI and `OLLAMA_HOST`-based clients can't put a path in their
   base URL, so a `/ollama`-prefixed mount wouldn't help them anyway.
2. **Mounting Ollama at `/ollama` breaks Open WebUI.** Open WebUI (on the
   `443` root) proxies `/ollama/*` to Ollama itself, authenticated. Serve's
   longest-prefix-wins routing would steal that path out from under Open
   WebUI. Symptom: Settings → Connections spins forever in the admin UI, with
   `GET https://<fqdn>/ollama/config` returning 404 in devtools (Ollama has no
   `/config` endpoint — that 404 is Ollama answering, not Open WebUI's
   normal 401). Confirmed on hardware 2026-08-04:
   `127.0.0.1:8080/ollama/config` → 401 (exists, needs auth);
   `127.0.0.1:11434/config` → 404 (route doesn't exist). Removed the mount
   the same day.

As of 2026-09-21, `modules/ollama.nix` has `enable = false` (superseded by
llama.cpp — see [2026-09-23 ollama → llama.cpp](decisions/2026-09-23-ollama-to-llama-cpp.md)),
so nothing currently listens on 11434.

## Multica: one Serve port

`svc:multica` (443 → `multica-frontend` 3001) serves both browsers and
`multica-cli` (SEI-260). The frontend's Next.js rewrites forward `/api/*`,
`/v1/*`, `/ws`, `/health` and `/auth/*` to the backend (`apps/web/next.config.ts`
upstream), which covers the daemon API (`/api/daemon/*`) and every URL built
from `MULTICA_PUBLIC_URL` (webhooks under `/api/webhooks/*`, plugin actions
under `/v1`). Not forwarded: `/uploads/*`, `/readyz`, `/plugin-surfaces/*`
(measured 2026-11-13: Next.js HTML 404 on `:9444`, backend 404/200 on `:9445`).

History: until 2026-11-13 there was a second port, `9445` → `multica-backend`,
because on 2026-08-12 the daemon treated the frontend URL as "not reachable".
That no longer reproduces: on 2026-11-13 the host daemon ran with
`server_url = …:9444`, claimed a task and finished it end to end (SEI-260
pre-test). Once every caller had moved to `https://multica.tail5426c0.ts.net`,
the node-level `9444` / `9445` rows were removed (SEI-260). See
[`docs/services/multica.md`](services/multica.md).

## Multica GitHub webhook: Funnel through a local nginx

GitHub's webhook delivery servers are outside the tailnet, so tailnet-only
Serve can't reach them — this needs `tailscale funnel`, which is **port-level
on/off**, with no path-level restriction.

`443` (Open WebUI) and `8443` (n8n) can't be funneled without exposing every
path on those ports to the public internet, so the webhook gets a dedicated
port. Tailscale Funnel only works on ports `443`/`8443`/`10000` (a hard
platform limit) — with the first two ruled out, `10000` is the only option
left.

Port `10000` doesn't mount `multica-backend` (8082) directly: that would
expose every authenticated `multica-cli` API alongside the webhook endpoint.
Instead it mounts a local nginx (`127.0.0.1:8083`, defined in
`modules/reverse-proxy.nix`) that allows only `= /api/webhooks/github` and
404s everything else, before forwarding to the backend. This nginx does
**not** terminate TLS (Funnel does that, then forwards plaintext HTTP to
`127.0.0.1`), so it doesn't reintroduce the "nginx needs a certificate secret"
problem that ruled out nginx as the general reverse proxy.

## fukurou: two ports, one wss-only

- `9446` → `fukurou-webui` (dev test page, HTTPS via Serve).
- `9447` → `fukurou-server`, but only for the `wss://` path used by
  `fukurou-webui`. `fukurou-server` itself is plain WebSocket with no TLS
  (already reachable directly at `tailscale0:7878`, see `modules/fukurou.nix`)
  — but once `fukurou-webui` is served over HTTPS, browsers block a
  `wss://` page from opening a plaintext `ws://` connection as mixed content.
  Confirmed on hardware 2026-08-30 (`ws://` connection failures from the
  HTTPS-served page). The `ws://:7878` direct route stays, for non-browser
  clients.

## Firewall / port list

Evaluated from `config.networking.firewall` on 2026-09-24.

Open on `tailscale0` (`networking.firewall.interfaces."tailscale0".allowedTCPPorts`):

| Port | Service | Opened by |
|---|---|---|
| 443 | Grafana via `svc:grafana`; Open WebUI via `svc:webui`; n8n via `svc:n8n` (no node-level rows on 443) | `modules/reverse-proxy.nix` (`routes`) |
| ~~8443~~ | Closed 2026-11-07: n8n moved to `svc:n8n` on `443` (SEI-247); the node-level row is commented out in `routes` | `modules/reverse-proxy.nix` |
| 9444 | Multica frontend via Serve | `modules/reverse-proxy.nix` |
| 9445 | Multica backend via Serve | `modules/reverse-proxy.nix` |
| 9446 | fukurou-webui via Serve | `modules/reverse-proxy.nix` |
| 9447 | fukurou-server (wss) via Serve | `modules/reverse-proxy.nix` |
| 9448 | (freed, SEI-255) was llama.cpp via Serve | `modules/reverse-proxy.nix` (commented out) |
| ~~9449~~ | Closed 2026-11-14: AutoMuteUs galactus moved to `svc:automuteus` `443` (SEI-263); node-level row commented out in `routes` | `modules/reverse-proxy.nix` |
| 9450 | AutoMuteUs API via `svc:automuteus` (SEI-263; the node-level row was removed) | `modules/reverse-proxy.nix` |
| ~~9451~~ | Closed 2026-11-07: `~/share` static files (HTML/PNG) moved to `svc:share` on `443` (SEI-245); the node-level row is commented out in `routes`. A dedicated dir, never `~` or `/`: tailscaled runs as root, so anything under the served path is readable by the whole tailnet. Directory is created by `systemd.tmpfiles.rules` in the same module. `~/share/index.html` is the homepage (not in git; JS lists `out/<project>/<ts>/`) | `modules/reverse-proxy.nix` |
| 9452 | seita-health (web UI) via Serve, tailnet only | `modules/reverse-proxy.nix` |
| ~~9453~~ | Removed (SEI-301): Hermes dashboard moved to `svc:hermes` `443`; node-level row commented out in `routes` | `modules/reverse-proxy.nix` |
| 9454 | Hermes gateway API via `svc:hermes` (SEI-301; the node-level row was removed) | `modules/reverse-proxy.nix` |
| 10000 | Multica GitHub webhook (Funnel, public internet) | `modules/reverse-proxy.nix` |
| 1933 | OpenViking (direct) | `modules/openviking.nix` |
| 7878 | fukurou-server (direct WebSocket) | `modules/fukurou.nix` |
| 6768 | Orca server (direct WebSocket, `orca-ide serve`; SEI-290) | `modules/orca-server.nix` |
| 5900 | qs-dev VM wayvnc (QEMU hostfwd on all interfaces, no VNC auth; listener only while `qsdev up` runs). Host `127.0.0.1:2222` = the VM's SSH, loopback only | `modules/qs-dev.nix` |
| 11434 | Ollama (direct) — **no listener** while Ollama is disabled | `modules/ollama.nix` |

ComfyUI's `9443` (Serve) and `8188` (direct) are closed while ComfyUI is disabled
(2026-09-24); they come back with its `enable` flag and route.

**Grafana `3000` and Open WebUI `8080` are not open on tailscale0** — use Serve, or `ssh -L`
for troubleshooting.

Open on all interfaces (`networking.firewall.allowedTCPPorts`): SSH `22`, n8n `5678`, Minecraft `25565`.

Listening addresses (separate question from firewall exposure above):
VictoriaMetrics `8428` / Grafana `3000` / node exporter `9100` / smartctl
exporter `9633` / nvidia-gpu exporter `9835` / cadvisor `8081` /
minecraft-exporter `9150` / n8n `5678` (Web UI and `/metrics` share the port) /
nix-profile re-collect trigger `9180` (loopback only).

LAN-open ports (not tailnet-gated): Minecraft `25565` (publish goes through
podman DNAT, which the NixOS firewall can't filter — the listen address
itself is pinned to the LAN static IP instead) and n8n `5678` (plaintext
HTTP; never expose past the LAN).

## Secrets

Agenix secrets referenced by the services in this doc (Multica's Postgres
password, JWT secret, GitHub App key; discord-bot's Discord token) are
documented in [`docs/secrets.md`](secrets.md).
