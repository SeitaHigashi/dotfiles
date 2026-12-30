{
  description = "NixOS on ZFS — SSD x1 (rpool) + HDD x2 mirror (dpool), managed by disko";

  inputs = {
    # The system base is stable. Kernel, ZFS, systemd, initrd — everything
    # where "broken" means "won't boot" — comes from here. See docs/nixpkgs-channels.md.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    # Extra input for updating individual tools only — only packages listed
    # in modules/unstable.nix come from here. Never pull kernel modules (ZFS
    # etc.) from this input; see docs/nixpkgs-channels.md.
    #
    # Follows nixos-unstable (moving branch) again as of 2026-10-05. The pin from
    # docs/decisions/2026-09-21-pin-nixpkgs-unstable.md is kept below, commented
    # out; restore it if nodejs-slim (llama-cpp web UI) is missing from the cache.
    #
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    # nixpkgs-unstable.url = "github:NixOS/nixpkgs/20b1ddd1aa5ace70c9468305030aa4f9ef79671b"; # 2026-09-19, neovim 0.11.5; restore to roll back
    # nixpkgs-unstable.url = "github:NixOS/nixpkgs/c59305bab2065cfecc4944690d9eedbb56f3a9fa"; # neovim 0.12.5 (telescope-frecency needs >=0.11.7)

    # Same branch as nixpkgs-unstable, but a separate lock entry: only this one is
    # moved by the nightly nix-auto-update timer (modules/auto-update.nix), so
    # llama.cpp and friends on nixpkgs-unstable never move unattended.
    # Packages come from it as pkgs.auto.* — docs/services/auto-update.md.
    nixpkgs-auto.url = "github:NixOS/nixpkgs/nixos-unstable";

    disko = {
      url = "github:nix-community/disko/latest";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # agenix, for keeping secrets (Discord bot token etc.) encrypted at rest
    # in git. Decryption key is derived from this host's own SSH host key —
    # see docs/secrets.md.
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Neovim plugins fetched by Nix, loaded by lazy.nvim (home-manager/nvim.nix, docs/neovim.md).
    # It takes pkgs from this system, so it has no nixpkgs input to follow.
    # seita-health app (~/src/seita-health, own crane flake); used by modules/health.nix.
    # git+file: only sees committed files; update with `nix flake update seita-health`.
    seita-health.url = "git+file:///home/seita/src/seita-health";
    # poc-couple (~/src/poc-couple): couple/family chat PoC server; used by modules/couple.nix.
    # git+file: only sees committed files; update with `nix flake update poc-couple`.
    poc-couple.url = "git+file:///home/seita/src/poc-couple";
    # poc-couple2 (~/src/poc-couple2): room-agent rewrite of poc-couple; used by modules/couple2.nix.
    # git+file: only sees committed files; update with `nix flake update poc-couple2`.
    poc-couple2.url = "git+file:///home/seita/src/poc-couple2";
    nix-lazy-nvim.url = "github:SeitaHigashi/nix-lazy-nvim";
    # Plugins not in nixpkgs (git only); flake = false: plain source trees pinned by flake.lock.
    nvim-smoothcursor = { url = "github:gen740/SmoothCursor.nvim"; flake = false; };
    nvim-cmp-nerdfont = { url = "github:chrisgrieser/cmp-nerdfont"; flake = false; };
    nvim-lsp-lens = { url = "github:VidocqH/lsp-lens.nvim"; flake = false; };
    nvim-telescope-lazy = { url = "github:tsakirist/telescope-lazy.nvim"; flake = false; };
    nvim-telescope-luasnip = { url = "github:benfowler/telescope-luasnip.nvim"; flake = false; };
    nvim-vim-translator = { url = "github:voldikss/vim-translator"; flake = false; };
    nvim-cmp-tabnine = { url = "github:tzachar/cmp-tabnine"; flake = false; }; # removed from nixpkgs; source only, its binary (install.sh) is not fetched

    # Pulls the user environment (dotfiles/home-manager/home.nix) in as a
    # NixOS module. Same pattern as nixos/ (mac/wsl) — plain import of
    # ../home-manager/home.nix — while home-manager/ itself stays a
    # standalone flake, still usable separately via
    # `home-manager switch --flake ./home-manager`.
    # Pinned to the release-26.11 branch, matching the system's stable
    # (nixos-26.11) line. Combining home-manager's master (assumes unstable)
    # with stable nixpkgs fails evaluation — home-manager's modules require
    # lib functions not present in the stable release (confirmed on this host
    # 2026-08-29). For an unstable package inside home-manager, go through the
    # same pkgs.unstable overlay as modules/unstable.nix (useGlobalPkgs = true
    # below makes pkgs.unstable.<name> reachable from home.nix directly).
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, nixpkgs-unstable, disko, agenix, home-manager, ... }@inputs:
  let
    # Configuration name matches the hostname. When --flake omits the
    # attribute name, nixos-rebuild looks up the configuration by the running
    # machine's hostname, which is what lets
    #   sudo nixos-rebuild switch --flake /etc/nixos
    # work without specifying #<name>.
    m = import ./machine.nix;
  in {
    nixosConfigurations.${m.hostName} = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      specialArgs = { inherit inputs; };
      modules = [
        agenix.nixosModules.default
        disko.nixosModules.disko
        ./disko                        # disk/pool/dataset declarations
        ./hardware-configuration.nix   # output of nixos-generate-config --no-filesystems
        ./configuration.nix
        ./modules/zfs.nix
        ./modules/network.nix          # static IP / DHCP switch
        ./modules/replication.nix      # scheduled rpool -> dpool replication
        ./modules/unstable.nix         # makes pkgs.unstable.* and pkgs.auto.* available
        ./modules/notify.nix           # host-notify: generic n8n -> Discord notification CLI
        ./modules/auto-update.nix      # unattended updates: podman auto-update + nightly pkgs.auto bump
        ./modules/ftb-evolution.nix    # Minecraft (FTB Evolution) via podman
        ./modules/gpu.nix              # NVIDIA driver (compute workloads + monitoring)
        ./modules/bluetooth.nix        # BlueZ — BLE advertisements from the Eufy scale
        ./modules/unfree.nix           # unfree policy (sole definition of allowUnfree = true)
        ./modules/desktop.nix          # KDE Plasma (Wayland) — for projector output
        ./modules/xrdp.nix             # RDP remote desktop (tailnet only)
        ./modules/monitoring.nix       # VictoriaMetrics + Grafana
        ./modules/zfs-snapshot-metrics.nix # snapshot / replication status metrics
        ./modules/rapl-metrics.nix # CPU package energy (RAPL) textfile metric
        ./modules/gpu-xid-metrics.nix  # NVIDIA Xid ("GPU fallen off the bus" etc.) metrics
        ./modules/nix-info.nix         # installed package list / Hydra build status metrics
        ./modules/nix-profile-info.nix # user's nix profile contents / update-availability metrics
        ./modules/alerting.nix         # Grafana alert rules (notifications via n8n webhook)
        ./modules/ollama.nix           # local LLM (Ollama) — disabled, see modules/ollama.nix
        ./modules/open-webui.nix       # browser chat UI in front of llama.cpp
        ./modules/llama-cpp.nix        # local LLM (llama.cpp PrismML fork router) — replaces ollama, auto-starts (systemctl is-enabled llama-cpp: enabled, verified 2026-09-24)
        ./modules/n8n.nix              # workflow automation (tracks unstable)
        ./modules/comfyui.nix          # image generation (ComfyUI) — disabled, see enable flag in the module
        ./modules/multica.nix          # Multica (AI agent management) self-hosted via podman
        ./modules/openviking.nix       # OpenViking (context DB for AI agents) self-hosted via podman
        ./modules/reverse-proxy.nix    # consolidates HTTP services behind Tailscale Serve
        ./modules/resource-priority.nix # cross-service CPU / memory priority
        ./modules/automuteus.nix       # AutoMuteUs (Among Us auto-mute Discord bot) via podman
        ./modules/couchdb.nix          # CouchDB (native) for Obsidian Self-hosted LiveSync, svc:obsidian
        ./modules/livesync-bridge.nix  # headless LiveSync client: CouchDB obsidian DB <-> ~/.obsidian
        ./modules/discord-bot.nix      # Discord Gateway bot -> n8n webhook
        ./modules/discord-agent.nix    # discord-agent (~/src/discord-agent) user unit, runs latest main commit
        ./modules/kiki.nix             # kiki (~/src/kiki, formerly discord-agent) user unit, runs latest main commit
        ./modules/orfree-shim.nix      # OpenRouter-free-first + local fallback shim (off until services.orfreeShim.enable)
        ./modules/fukurou.nix          # systemd wiring for fukurou (voice dialogue loop, ~/src/fukurou)
        ./modules/orca-server.nix      # Orca headless server (orca-ide serve), tailnet-only on 6768
        ./modules/qs-dev.nix           # qsdev wrapper + tailnet VNC for the Hyprland/Quickshell dev VM (~/src/qs-dev)
        ./modules/health.nix           # seita-health web UI / ingest endpoint (flake input ~/src/seita-health, Serve 9452)
        ./modules/couple.nix           # couple chat PoC server (flake input ~/src/poc-couple, svc:couple)
        ./modules/couple2.nix          # couple2 chat PoC + ntfy (flake input ~/src/poc-couple2, svc:couple2, svc:ntfy)
        home-manager.nixosModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.users.seita = import ../home-manager/home.nix;
          home-manager.extraSpecialArgs = { inherit inputs; };
          home-manager.backupFileExtension = "backup";
        }
      ];
    };
  };
}
