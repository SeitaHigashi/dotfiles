{ inputs, config, pkgs, lib, osConfig, ... }:

{
  # Home Manager needs a bit of information about you and the paths it should
  # manage.
  home.username = "seita";
  home.homeDirectory = "/home/seita";

  # You should not change this value, even if you update Home Manager. If you do
  # want to update the value, then make sure to first check the Home Manager
  home.stateVersion = "25.05"; # Please read the comment before changing.

  # The home.packages option allows you to install Nix packages into your
  # environment.
  home.packages = [
    # pkgs.neovim # stable 0.11.5 shadowed the system 0.12.5 on PATH (telescope-frecency needs >=0.11.7); restore this line to go back
    # Skipped where programs.nix-lazy-nvim is enabled (home-manager/nvim.nix): it ships its own `nvim`.
  ] ++ lib.optional (!(config.programs.nix-lazy-nvim.enable or false)) (if pkgs ? auto then pkgs.auto.neovim else pkgs.neovim)
  ++ [

    # Useful utilities and Neovim dependencies
    pkgs.gcc
    pkgs.nodejs_22
    pkgs.ripgrep
    pkgs.luarocks
    pkgs.lua5_1
    pkgs.tree-sitter

    # Useful utilities
    pkgs.tmux
    pkgs.bat
    pkgs.trash-cli
    pkgs.lsof
    pkgs.unzip
    pkgs.wget
    pkgs.python3
    pkgs.jq
    # rtk は stable nixpkgs にまだ無いので、pkgs.unstable overlay がある環境
    # (seita-nixos-baremetal/modules/unstable.nix) ではそちらから、無ければ
    # (mac/wsl の nixos/ は元から unstable 全体を使っている) pkgs から直接。
    (if pkgs ? auto then pkgs.auto.rtk else pkgs.rtk)
    pkgs.bottom

    # herdr は同様に比較的新しいパッケージなので、stable 系の pkgs しか無い環境
    # (useGlobalPkgs = true の NixOS ホストなど) では pkgs.unstable.herdr を使う。
    # pkgs.auto = nightly auto-updated nixos-unstable (seita-nixos-baremetal/modules/auto-update.nix);
    # write pkgs.unstable.<name> instead to take a package out of auto-update.
    (if pkgs ? auto then pkgs.auto.herdr else pkgs.herdr)
    # graphify: same pattern as rtk (unstable-only package, auto-updated on baremetal).
    (if pkgs ? auto then pkgs.auto.graphify else pkgs.graphify)
  ];

  home.sessionVariables = {
    EDITOR = "nvim";
  };

  gtk = {
    enable = true;
    # KDE (xrdp session) rewrites ~/.gtkrc-2.0 as a regular file; without force,
    # HM's backup collides with an existing .gtkrc-2.0.backup and the unit fails.
    # To revert: remove this line and `rm ~/.gtkrc-2.0.backup` before switching.
    gtk2.force = true;
    theme = {
      package = pkgs.tokyonight-gtk-theme;
      name = "Tokyonight-Dark";
      # package = pkgs.nightfox-gtk-theme;
      # name = "Nightfox-Dark-hdpi";
    };
    # keep the legacy default (HM default changes to null at stateVersion 26.05); set null to adopt it
    gtk4.theme = config.gtk.theme;
  };

  imports = [ ./wm/hyprland.nix ./nvim.nix ];

  programs.git = {
    enable = true;
    settings = {
      user.name = "Seita Higashi";
      user.email = "higashi110902@gmail.com";
      init.defaultBranch = "main";
      opencode.coauthor = "opencode-agent[bot] <219766164+opencode-agent[bot]@users.noreply.github.com>";
    };
  };

  programs.gh = {
    enable = true;
  };

  programs.zellij = {
    enable = true;
    #enableBashIntegration = true;
    #attachExistingSession = true;
    #exitShellOnExit = true;
    settings = {
      pane_frames = false;
      simplified_ui = true;
      default_mode = "locked";
      show_startup_tips = false;
    };
  };

  programs.tmux = {
    enable = true;
    plugins = with pkgs; [
      tmuxPlugins.sensible
    ];
    extraConfig = ''
      if "ls ~/.local/share/nvim/lazy/nightfox.nvim/extra/nordfox/nordfox.tmux" \
        "source-file ~/.local/share/nvim/lazy/nightfox.nvim/extra/nordfox/nordfox.tmux"

      set -g status-left "#[fg=#232831,bg=#81a1c1,bold] #S #[fg=#81a1c1,bg=#232831,nobold,nounderscore,noitalics]"
      
      set -g status-right "#[fg=#232831,bg=#232831,nobold,nounderscore,noitalics]#[fg=#81a1c1,bg=#232831] #{prefix_highlight} #[fg=#abb1bb,bg=#232831,nobold,nounderscore,noitalics]#[fg=#232831,bg=#abb1bb] %Y-%m-%d  %I:%M %p #[fg=#81a1c1,bg=#abb1bb,nobold,nounderscore,noitalics]#[fg=#232831,bg=#81a1c1,bold] #h "
      
      setw -g window-status-current-format "#[fg=#232831,bg=#abb1bb,nobold,nounderscore,noitalics]#[fg=#232831,bg=#abb1bb,bold] #I  #W #F #[fg=#abb1bb,bg=#232831,nobold,nounderscore,noitalics]"
      
      setw -g window-status-format "#[fg=#232831,bg=#232831,nobold,nounderscore,noitalics]#[default] #I  #W #F #[fg=#232831,bg=#232831,nobold,nounderscore,noitalics]"
      bind -r h select-pane -L
      bind -r j select-pane -D
      bind -r k select-pane -U
      bind -r l select-pane -R
      
      bind -r H split-window -hb
      bind -r J split-window -v
      bind -r K split-window -vb
      bind -r L split-window -h
    '';
  };

  programs.bash = {
    enable = true;
    shellAliases = {
      rm = "trash-put";
    };
    # Auto-attach to herdr's "default" persistent session on interactive shell
    # start, but only when the shell was reached over SSH (SSH_CONNECTION /
    # SSH_TTY are set by sshd; local terminals are left alone).
    # HERDR_ENV=1 guards against re-launching from inside a herdr-managed pane. Deliberately not
    # `exec`: if herdr is missing/broken (e.g. mid nix-profile/home-manager
    # switch), falling through to a normal shell is required, not optional —
    # `exec herdr` once left an SSH login shell unusable when herdr briefly
    # wasn't resolvable on PATH.
    bashrcExtra = ''
      if [[ -z "''${HERDR_ENV:-}" ]] && [[ $- == *i* ]] \
        && [[ -n "''${SSH_CONNECTION:-}''${SSH_TTY:-}" ]] && command -v herdr >/dev/null 2>&1; then
        herdr
      fi
    '';
  };

  programs.starship = {
    enable = true;
  };

  programs.fzf.enable = true;

  programs.zoxide = {
    enable = true;
    options = ["--cmd cd"];
  };

  programs.direnv = {
    enable = true;
    enableBashIntegration = true;
    nix-direnv.enable = true;
  };

  programs.wezterm = {
    enable = true;
    extraConfig = builtins.readFile ../wezterm/wezterm.lua;
  };

  # Mask the drkonqi coredump launcher units (headless loop, 2026-11-08). Declarative form of
  # `systemctl --user mask`. Way back: delete these three entries.
  xdg.configFile = lib.genAttrs [
    "systemd/user/drkonqi-coredump-launcher.socket"
    "systemd/user/drkonqi-coredump-launcher@.service"
    "systemd/user/drkonqi-coredump-pickup.service"
  ] (_: { source = config.lib.file.mkOutOfStoreSymlink "/dev/null"; });

  # Let Home Manager install and manage itself.
  programs.home-manager.enable = true;
}
