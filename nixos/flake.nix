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
      url = "https://github.com/SeitaHigashi/irori-spotify/archive/adfcca89e3b8c6198de1e651e0101af6895410600aa73e837943ce0079eb9e64.tar.gz";
      inputs.irori.follows = "irori";
    };
    # irori-claude-usage (Claude 5-hour / weekly limits left): also SHA-256, pinned the same way.
    # To update: put the new commit of main here, then `nix flake update irori-claude-usage`.
    irori-claude-usage = {
      url = "https://github.com/SeitaHigashi/irori-claude-usage/archive/0099e0efaa57c435536cf76dc20993b99934fc0ab9d9c4f5b16d829e392bd8f9.tar.gz";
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
