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
    };
    # irori-spotify is a SHA-256 git repo, which Nix's github:/git+ fetchers can't lock yet
    # ("wrong length for hash algorithm 'sha1'"), so it is pinned as a commit tarball.
    # To update: put the new commit of main here, then `nix flake update irori-spotify`.
    irori-spotify = {
      url = "https://github.com/SeitaHigashi/irori-spotify/archive/46ed772e76f429929866823c5c19cb245fd80bb41ce5db5aa19767effc959cfc.tar.gz";
      inputs.irori.follows = "irori";
    };
    # irori-claude-usage (Claude 5-hour / weekly limits left): also SHA-256, pinned the same way.
    # To update: put the new commit of main here, then `nix flake update irori-claude-usage`.
    irori-claude-usage = {
      url = "https://github.com/SeitaHigashi/irori-claude-usage/archive/80b2b12aaf288720db002069b5b92f3bab597fceea999e939eb765440a2cc375.tar.gz";
      inputs.irori.follows = "irori";
    };
    # irori-lyrics (synced lyrics under the center island): a SHA-1 repo, so a plain github: input.
    # Needs irori with the plugin API hold() (irori PR #31); on an older irori the strip just doesn't open.
    irori-lyrics = {
      url = "github:SeitaHigashi/irori-lyrics";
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
