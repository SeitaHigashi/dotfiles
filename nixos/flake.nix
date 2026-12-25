{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hyprland.url = "github:hyprwm/Hyprland";
    hyprland-plugins = {
      url = "github:hyprwm/hyprland-plugins";
      inputs.hyprland.follows = "hyprland";
    };
    dms = {
      url = "github:AvengeMedia/DankMaterialShell/stable";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    agenix.url = "github:ryantm/agenix";
    # Declarative partitioning / LUKS / LVM / btrfs for seita-thinkpad (hosts/seita-thinkpad-disko.nix).
    disko = {
      url = "github:nix-community/disko/latest";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # greeter moved out of dms (dms 2026-11: nixosModules.greeter is now an empty stub)
    dank-greeter = {
      url = "github:duxlabs-dev/dux-greeter";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hermes-agent.url = "github:NousResearch/hermes-agent";
    # edgepad: touchpad edge gestures (evdev daemon); used on seita-thinkpad via shared/edgepad.nix.
    edgepad = {
      url = "github:assembledev/edgepad";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # lan-mouse with two unmerged fixes (https://github.com/SeitaHigashi/lan-mouse/pull/1): the pointer
    # trapped on this host, and a listener that dies after a lost connection. Pinned to the commit, so
    # `nix flake update` neither moves it nor breaks once the branch is gone; used by shared/lan-mouse.nix.
    lan-mouse = {
      url = "github:SeitaHigashi/lan-mouse/e278b9d9d365932ac9cf5e87fbc6a77c3900cc22";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # irori: the Quickshell desktop shell (dev VM tooling name: qs-dev). quickshell/ is the shell's
    # QML; the flake also gives the home-manager module for its plugins (programs.irori.plugins).
    irori = {
      url = "github:SeitaHigashi/irori";
      inputs.nixpkgs.follows = "nixpkgs";
      # irori pins Hyprland v0.57.0 for its dev VM only; reuse ours instead of locking a second one.
      inputs.hyprland.follows = "hyprland";
    };
    # irori-spotify is a SHA-256 git repo, which Nix's github:/git+ fetchers can't lock yet
    # ("wrong length for hash algorithm 'sha1'"), so it is pinned as a commit tarball.
    # To update: put the new commit of main here, then `nix flake update irori-spotify`.
    irori-spotify = {
      url = "https://github.com/SeitaHigashi/irori-spotify/archive/839a7805f08be4cdb52711e41230a8c289c103b994e41637518678fb27b33bf7.tar.gz";
      inputs.irori.follows = "irori";
    };
    # irori-claude-usage (Claude 5-hour / weekly limits left): also SHA-256, pinned the same way.
    # To update: put the new commit of main here, then `nix flake update irori-claude-usage`.
    irori-claude-usage = {
      url = "https://github.com/SeitaHigashi/irori-claude-usage/archive/2a771528b3362370699292c082587dc2a09b48aa831bfca13354be8230297e15.tar.gz";
      inputs.irori.follows = "irori";
    };
    # irori-lyrics (synced lyrics strip + panel): a SHA-1 repo, so the github: fetcher locks it.
    irori-lyrics = {
      url = "github:SeitaHigashi/irori-lyrics";
      inputs.irori.follows = "irori";
    };
    # irori-agent (AI agent panel on the local LLM, plugin id "ai"): a SHA-1 repo, github: fetcher.
    irori-agent = {
      url = "github:SeitaHigashi/irori-agent";
      inputs.irori.follows = "irori";
    };
    # irori-nature-remo (Nature Remo appliances, plugin id "nature-remo"): a SHA-1 repo, github: fetcher.
    irori-nature-remo = {
      url = "github:SeitaHigashi/irori-nature-remo";
      inputs.irori.follows = "irori";
    };
    # irori-openrouter (OpenRouter credit left, plugin id "openrouter"): a SHA-1 repo, github: fetcher.
    irori-openrouter = {
      url = "github:SeitaHigashi/irori-openrouter/main";
      inputs.irori.follows = "irori";
    };
    # irori-notion-calendar (Notion events in irori's calendar, plugin id "notion-calendar"): a SHA-1 repo, github: fetcher.
    irori-notion-calendar = {
      url = "github:SeitaHigashi/irori-notion-calendar/main";
      inputs.irori.follows = "irori";
    };
    # Neovim plugins fetched by Nix and loaded by lazy.nvim (../home-manager/nvim.nix). Its presence
    # here is what switches that module on; without it the hosts only got a plain, unconfigured nvim.
    # It takes pkgs from the system, so there is no nixpkgs input to follow.
    # Discord Phoenix (native client) + Sunbird mod, as a home-manager module (nixos/shared/hyprland-irori.nix).
    nixcord.url = "github:4evy/nixcord";
    nix-lazy-nvim.url = "github:SeitaHigashi/nix-lazy-nvim";
    # Plugins not in nixpkgs (git only); flake = false: plain source trees pinned by flake.lock.
    nvim-smoothcursor = { url = "github:gen740/SmoothCursor.nvim"; flake = false; };
    nvim-cmp-nerdfont = { url = "github:chrisgrieser/cmp-nerdfont"; flake = false; };
    nvim-lsp-lens = { url = "github:VidocqH/lsp-lens.nvim"; flake = false; };
    nvim-telescope-lazy = { url = "github:tsakirist/telescope-lazy.nvim"; flake = false; };
    nvim-telescope-luasnip = { url = "github:benfowler/telescope-luasnip.nvim"; flake = false; };
    nvim-vim-translator = { url = "github:voldikss/vim-translator"; flake = false; };
    nvim-cmp-tabnine = { url = "github:tzachar/cmp-tabnine"; flake = false; }; # removed from nixpkgs; source only
  };

  outputs = inputs @ { nixpkgs, home-manager, hermes-agent, agenix, ... }:
  let
    hm = [
      home-manager.nixosModules.home-manager
      {
        home-manager.useGlobalPkgs = true;
        home-manager.useUserPackages = true;
        home-manager.users.seita = import ../home-manager/home.nix;
        home-manager.extraSpecialArgs = { inherit inputs; };
        home-manager.backupFileExtension = "backup";
        # home-manager/nvim.nix takes plugins from pkgs.auto (nightly-bumped nixpkgs-unstable on
        # seita-nixos-baremetal). These hosts already track nixpkgs-unstable, so auto is just pkgs.
        nixpkgs.overlays = [ (final: prev: { auto = final; }) ];
      }
    ];
  in
  {
    nixosConfigurations = {
#       myNixOS = nixpkgs.lib.nixosSystem {
#         system = builtins.currentSystem;
#         modules = [
#           /etc/nixos/configuration.nix
#         ] ++ hm;
#       };
      seita-nixos = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          agenix.nixosModules.default
          hermes-agent.nixosModules.default
          ./hosts/seita-nixos-configuration.nix
        ] ++ hm;
      };
      seita-mac-nix = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = { inherit inputs; }; # this is the important part
        modules = [
          ./hosts/seita-mac-nix.nix
        ] ++ hm;
      };
      # ThinkPad L13 Gen4 (21FH). Shares this flake's lock with seita-mac-nix: update + check on
      # the Mac first, then switch here. Design and install runbook: docs/seita-thinkpad.md.
      seita-thinkpad = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = { inherit inputs; };
        modules = [
          inputs.disko.nixosModules.disko
          ./hosts/seita-thinkpad.nix
        ] ++ hm;
      };
#       seita-wsl = nixpkgs.lib.nixosSystem {
#         system = builtins.currentSystem;
#         modules = [
#           ./hosts/seita-wsl.nix
#         ] ++ hm;
#       };
    };
  };
}
