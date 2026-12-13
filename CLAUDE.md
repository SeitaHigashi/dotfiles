# CLAUDE.md

Personal dotfiles for NixOS + Home Manager (Nix Flakes).

## Critical Commands

```sh
# Apply config (seita-nixos-baremetal; /etc/nixos is a symlink into this repo's seita-nixos-baremetal/)
cd seita-nixos-baremetal && sudo nixos-rebuild switch --flake .#seita-nixos-baremetal

# Validate before applying
cd seita-nixos-baremetal && nix flake check
nix flake show

# Apply config (laptops: Mac / ThinkPad — nixos/ multi-host flake, /etc/nixos symlinks here on those hosts)
cd nixos && sudo nixos-rebuild switch --flake .#seita-mac-nix   # or .#seita-thinkpad

# Apply user-level dotfiles (separate standalone flake, not wired into either nixos config above)
cd home-manager && home-manager switch --flake .#seita
```

`seita-nixos-baremetal/`, `nixos/`, and `home-manager/` are **separate, independent flakes** — none
of them import each other. See `seita-nixos-baremetal/CLAUDE.md` for the full baremetal host
reference (services, ZFS/disko layout, GPU assignment, secrets via agenix, known gotchas).

## Key File Locations

| What to change | Where |
|---|---|
| System packages, services (seita-nixos-baremetal) | `seita-nixos-baremetal/configuration.nix`, `seita-nixos-baremetal/modules/*.nix` |
| Disk/ZFS layout (seita-nixos-baremetal) | `seita-nixos-baremetal/disko/default.nix`, `seita-nixos-baremetal/machine.nix` |
| Secrets (agenix, seita-nixos-baremetal) | `seita-nixos-baremetal/secrets/` |
| System config (seita-mac-nix / seita-thinkpad) | `nixos/hosts/*.nix`, `nixos/commons/`, `nixos/shared/` |
| ThinkPad design, install runbook | `nixos/docs/seita-thinkpad.md` |
| User packages, shell, git | `home-manager/home.nix` |
| Hyprland WM | `home-manager/wm/hyprland.lua` (Lua config, Hyprland >= 0.57), wired in by `home-manager/wm/hyprland.nix` |
| Neovim plugins | `nvim/lua/plugins/` |
| Neovim keybinds/LSP | `nvim/lua/keybinds.lua`, `nvim/lua/lsp-configs.lua` |

## Architecture Notes

- `seita-nixos-baremetal/` — full history-preserving merge of this host's live `/etc/nixos` git
  repo (see `seita-nixos-baremetal/CLAUDE.md`); `/etc/nixos` on this host is a symlink to this
  directory, so system config is edited directly here and applied with `nixos-rebuild switch`
- `nixos/` — laptop flake on nixpkgs-unstable (`seita-mac-nix` = NixOS on the MacBook,
  `seita-thinkpad`) with home-manager imported as a NixOS module; `/etc/nixos` on those hosts
  symlinks here. Both share one flake.lock: update and test on the Mac first, then the ThinkPad.
  Hyprland + irori desktop is `nixos/shared/hyprland-irori.nix`
- `home-manager/` — standalone home-manager flake, applied independently with `home-manager switch`
- Neovim: on seita-nixos-baremetal plugins + init.lua come from `home-manager/nvim.nix` (nix-lazy-nvim; `nvim/` supplies Lua modules) and `~/.config/nvim` is a home-manager symlink to the generated config; on Mac/WSL `nvim/` is symlinked there by hand
- `herdr/` — same symlink pattern: `~/.config/herdr` points here; runtime state (logs, sockets,
  session.json) is gitignored, only `config.toml` is tracked
- WezTerm is managed via home-manager (`programs.wezterm`)

## Active Services (seita-nixos-baremetal)

See `seita-nixos-baremetal/CLAUDE.md` for the module table (llama.cpp, Open WebUI, ComfyUI,
Grafana/monitoring, Multica, OpenViking, n8n, Discord bot, Tailscale Serve/Funnel, …; Ollama is disabled).
Per-service docs, runbooks and decision records live in `seita-nixos-baremetal/docs/`, indexed by
`seita-nixos-baremetal/README.md`.

## Git Conventions

- Commit messages must be written in **English only**
- No ticket/issue prefix required
