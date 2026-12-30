{ config, lib, pkgs, ... }:

##############################################################################
# Desktop environment (projector use). Normally headless; KDE Plasma (Wayland) is
# added for the occasional case of plugging into a projector.
#
# Docs: docs/services/desktop.md (what/why), docs/gpu-driver.md and
# docs/decisions/2026-12-30-display-back-to-1660super.md (which card drives the
# display, and why).
#
# When you change this file, update the docs above in the same commit.
##############################################################################
{
  services.xserver.enable = true;

  services.displayManager.sddm.enable = true;
  services.desktopManager.plasma6.enable = true;

  # Headless host: cut the coredump -> drkonqi hookup (self-multiplying launcher loop, 2026-11-08).
  # The plasma6 module wires drkonqi-coredump-processor@ into systemd-coredump@ unconditionally.
  # Way back: remove this line.
  systemd.services."drkonqi-coredump-processor@".wantedBy = lib.mkForce [ ];

  # Wayland since 26.11: Plasma 6.8 dropped its X11 session. See docs/services/desktop.md.
  services.displayManager.defaultSession = "plasma";

  # Keep KWin on the projector's card (GTX 1660 SUPER), like the Xorg BusID pin below does for the
  # greeter. Via a udev symlink because KWIN_DRM_DEVICES splits on ":", which PCI paths contain.
  services.udev.extraRules = ''
    SUBSYSTEM=="drm", KERNEL=="card[0-9]*", KERNELS=="0000:04:00.0", SYMLINK+="dri/projector"
  '';
  environment.sessionVariables.KWIN_DRM_DEVICES = "/dev/dri/projector";

  # CJK glyphs for Japanese text. Also needed by headless Chromium (Playwright),
  # which otherwise renders tofu. See docs/services/desktop.md.
  fonts.packages = [ pkgs.noto-fonts-cjk-sans ];

  # Greeter stays on Xorg: the sddm module defaults the pre-login greeter
  # to Wayland (weston), which is outside the deviceSection BusID pin — caused corrupted projected output
  # at login (2026-08-11). See docs/services/desktop.md.
  services.displayManager.sddm.wayland.enable = false;

  # Display pinned to the GTX 1660 SUPER (0000:04:00.0, bus 4): the 3060 Ti has no
  # VRAM to spare beside the 27B model. Plug the projector's HDMI into the 1660 SUPER.
  # Way back: PCI:6:0:0 here and 0000:06:00.0 in the udev rule above. Needed because
  # two NVIDIA cards share one driver and Xorg's card choice is otherwise
  # undefined. docs/decisions/2026-12-30-display-back-to-1660super.md.
  services.xserver.deviceSection = ''
    BusID "PCI:4:0:0"
  '';

  ############################################################################
  # Sleep/suspend disabled — this host must stay always-on (Minecraft,
  # monitoring, local LLM, n8n). Two layers so PowerDevil can't reintroduce it.
  ############################################################################
  systemd.targets.sleep.enable = false;
  systemd.targets.suspend.enable = false;
  systemd.targets.hibernate.enable = false;
  systemd.targets.hybrid-sleep.enable = false;

  services.logind.settings.Login.HandleLidSwitch = "ignore";
  services.logind.settings.Login.HandleLidSwitchExternalPower = "ignore";
  services.logind.settings.Login.HandleLidSwitchDocked = "ignore";
  # 26.05 removed logind.extraConfig; structured settings instead.
  services.logind.settings.Login.IdleAction = "ignore";
}
