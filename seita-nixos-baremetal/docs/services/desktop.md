# Desktop environment (projector)

Implementation: [`modules/desktop.nix`](../../modules/desktop.nix)

## What it is

The host normally runs headless. This module adds KDE Plasma (Wayland session) for the
occasional case of plugging it into a projector.

## GPU wiring

The projector HDMI is wired to the RTX 3060 Ti (`BusID "PCI:6:0:0"`), the same card
ComfyUI uses for compute and llama.cpp's `bonsai` model resides on. Both NVIDIA cards
share `services.xserver.videoDrivers = [ "nvidia" ]` from `modules/gpu.nix`, but without
an explicit `BusID`, Xorg's choice of card is undefined — hence pinning it. Full history
of how the display card assignment got here (GT1030 add/remove, HDMI move from the 1660
SUPER): [2026-08-25 projector HDMI moved to the 3060 Ti](../decisions/2026-08-25-projector-hdmi-to-3060ti.md).
GPU/VRAM contention risk while projecting: [GPU and VRAM budget](../gpu-vram-budget.md)
and [gpu-driver.md](../gpu-driver.md).

## Wayland session

Plasma 6.8 (NixOS 26.11) has no X11 session, so the session is Wayland. Hot-plugging is handled by
KDE's display settings. KWin is kept on the 3060 Ti with `KWIN_DRM_DEVICES=/dev/dri/projector`, a
udev symlink to PCI `0000:06:00.0` (the variable splits on `:`, so the by-path name cannot be used).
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
