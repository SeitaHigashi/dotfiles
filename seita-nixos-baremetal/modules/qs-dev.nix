{ pkgs, ... }:

##############################################################################
# qs-dev: host side of the Hyprland + Quickshell dev VM.
#
# The guest (NixOS config, hyprland.conf, Quickshell QML) is a separate flake
# at ~/src/irori (the irori shell; ~/src/qs-dev is a compat symlink), referenced by path only — it is NOT a flake input here, so
# changing the guest never needs a host rebuild. `qsdev up` builds and boots it.
#
# Design: https://claude.ai/artifact/WhtDHL8zLpcY4JcEuvcHF4
# Way back: drop this file from flake.nix's module list.
##############################################################################
let
  flake = "/home/seita/src/irori";
  state = "/home/seita/.local/state/qs-dev";
  qsdev = pkgs.writeShellScriptBin "qsdev" ''
    set -euo pipefail
    # Localhost-only VM whose host key changes on every disk reset: skip known_hosts.
    SSH_OPTS=(-p 2222 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5)
    ssh_() { ${pkgs.openssh}/bin/ssh "''${SSH_OPTS[@]}" dev@127.0.0.1 "$@"; }
    ENV='export XDG_RUNTIME_DIR=/run/user/$(id -u); export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t $XDG_RUNTIME_DIR/hypr | head -1); export WAYLAND_DISPLAY=wayland-1;'  # ls -t: newest instance; a logout leaves the dead one's dir behind
    LUA='lua() { [ "$(hyprctl eval "return 1" 2>/dev/null)" = ok ]; };'
    case "''${1:-}" in
      up)
        mkdir -p ${state}
        vm=$(nix build ${flake}#nixosConfigurations.qs-dev.config.system.build.vm --no-link --print-out-paths)
        NIX_DISK_IMAGE=${state}/qs-dev.qcow2 setsid nohup "$vm/bin/run-qs-dev-vm" >${state}/vm.log 2>&1 </dev/null &
        echo "booting; log: ${state}/vm.log" ;;
      down)   ssh_ "sudo poweroff" || true ;;
      ssh)    shift; ssh_ "$@" ;;
      shot)
        out=''${2:-$HOME/share/out/qs-dev/shot-$(date +%Y%m%d-%H%M%S).png}
        mkdir -p "$(dirname "$out")"
        ssh_ "$ENV grim -" > "$out" && echo "$out" ;;
      log)    ssh_ "$ENV qs log -t ''${2:-100}" ;;
      # 9p does not forward host inotify, so Quickshell's live reload misses host edits: restart it.
      # Hyprland 0.57 (Lua config) runs `dispatch X` as hl.dispatch(X); 0.55 (hyprlang) takes the old names.
      reload) ssh_ "$ENV $LUA pkill -x .quickshell-wra; if lua; then hyprctl dispatch 'hl.dsp.exec_cmd(\"qs\")'; else hyprctl dispatch exec qs; fi" ;;  # comm of the nix wrapper
      ipc)    shift; ssh_ "$ENV qs ipc call $*" ;;
      hypr)   shift; ssh_ "$ENV hyprctl -j $*" ;;
      click)  ssh_ "$ENV $LUA if lua; then hyprctl dispatch 'hl.dsp.cursor.move({ x = $2, y = $3 })'; else hyprctl dispatch movecursor $2 $3; fi && ydotool click 0xC0" ;;
      type)   shift; printf '%s' "$*" | ssh_ "$ENV wtype -" ;;
      key)    ssh_ "$ENV wtype -k $2" ;;
      *) echo "usage: qsdev up|down|ssh|shot [path]|log [n]|reload|ipc ...|hypr ...|click x y|type text|key name" >&2; exit 1 ;;
    esac
  '';
in
{
  environment.systemPackages = [ qsdev ];

  # wayvnc (guest :5900, forwarded by QEMU on all host interfaces): tailnet only,
  # no VNC auth — Tailscale provides encryption and access control.
  networking.firewall.interfaces."tailscale0".allowedTCPPorts = [ 5900 ];
}
