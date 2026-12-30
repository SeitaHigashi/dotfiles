# Desktop environment (projector)

Implementation: [`modules/desktop.nix`](../../modules/desktop.nix)

## What it is

The host normally runs headless. This module adds KDE Plasma (Wayland session) for the
occasional case of plugging it into a projector.

## GPU wiring

The display is pinned to the GTX 1660 SUPER (`BusID "PCI:4:0:0"`), so the projector HDMI must be
plugged into that card. Both NVIDIA cards share `services.xserver.videoDrivers = [ "nvidia" ]` from
`modules/gpu.nix`, and without an explicit `BusID` Xorg's choice of card is undefined.
The 3060 Ti has no room for a display beside the 27B model:
[2026-12-30 display moved back to the 1660 SUPER](../decisions/2026-12-30-display-back-to-1660super.md).
The 1660 SUPER also hosts `embedding`/`laya`: [GPU and VRAM budget](../gpu-vram-budget.md).

## Wayland session

Plasma 6.8 (NixOS 26.11) has no X11 session, so the session is Wayland. Hot-plugging is handled by
KDE's display settings. KWin is kept on the 1660 SUPER with `KWIN_DRM_DEVICES=/dev/dri/projector`, a
udev symlink to PCI `0000:04:00.0` (the variable splits on `:`, so the by-path name cannot be used).
Not yet verified on the projector.

## SDDM greeter stays on Xorg

`services.displayManager.sddm.wayland.enable = false`. The `deviceSection` `BusID` pin only covers
Xorg; a Wayland greeter would pick its GPU outside that pin, and projection during login was visibly
corrupted (observed 2026-08-11, with the GT1030 at the time).

## Sleep/suspend disabled

KDE's PowerDevil defaults to allowing suspend/hibernate on idle or lid-close, which is
wrong for an always-on home server (Minecraft, monitoring, local LLM, n8n, etc. all need
to keep running). Disabled at two layers so PowerDevil settings can't reintroduce it:

- `systemd.targets.{sleep,suspend,hibernate,hybrid-sleep}.enable = false`
- `services.logind.lidSwitch*` set to `"ignore"`, plus `IdleAction=ignore`

## Japanese fonts

`fonts.packages = [ pkgs.noto-fonts-cjk-sans ]` in `modules/desktop.nix`. Without a CJK font,
headless Chromium (Playwright) renders Japanese as tofu. It is system-wide, so it applies to
headless use too, not only the Plasma session. Check after switch: `fc-list :lang=ja | grep -i "Noto Sans CJK"`.

## drkonqi coredump hookup cut

On this headless host drkonqi's coredump launcher looped (no display -> Qt abort -> new coredump ->
launcher again) and piled up 10,524 failed units after the 2026-10-30 llama-server crash.
`environment.plasma6.excludePackages` cannot remove drkonqi (the plasma6 module pulls it in separately),
so instead:

- System: `modules/desktop.nix` sets `systemd.services."drkonqi-coredump-processor@".wantedBy = lib.mkForce [ ]`,
  cutting the unconditional `systemd-coredump@.service` -> processor hookup.
- User: `../home-manager/home.nix` declares `/dev/null` mask links under `~/.config/systemd/user` for
  `drkonqi-coredump-launcher.socket`, `drkonqi-coredump-launcher@.service`, `drkonqi-coredump-pickup.service`.
  HM is a NixOS module here, so `nixos-rebuild switch` applies both. Remove the runtime masks made by
  `systemctl --user mask` (same three paths) right before switching, or HM refuses to overwrite them.

To undo: drop the `wantedBy` line and the three `xdg.configFile` entries.
