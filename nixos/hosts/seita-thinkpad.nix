{ inputs, config, lib, pkgs, ... }:

##############################################################################
# seita-thinkpad — ThinkPad L13 Gen4 (21FHS6HN00), Core i5-1345U (2P+8E), 16 GB, 256 GB NVMe,
# US keyboard. Portable terminal: browser (Brave), SSH to seita-nixos-baremetal over Tailscale.
#
# Decisions (2026-12-12): nixpkgs-unstable in this flake next to seita-mac-nix; Hyprland + irori
# (shared module); LUKS2 passphrase -> LVM -> btrfs + swap LV with hibernation; ppd + thermald
# baseline, sched_ext (scx_lavd) only after measuring. Details: ../docs/seita-thinkpad.md.
##############################################################################
{
  imports = [
    ./seita-thinkpad-hardware.nix
    ./seita-thinkpad-disko.nix
    ../user.nix
    ../commons
    ../shared/hyprland-irori.nix
  ];

  networking.hostName = "seita-thinkpad";

  ############################################################################
  # Boot. The systemd initrd (the only initrd on unstable) prompts once for the LUKS passphrase,
  # also on hibernate resume. Boot-risky changes: one-shot trial, docs/seita-thinkpad.md.
  ############################################################################
  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 10; # fits the 1 GiB ESP with room to spare
  boot.loader.efi.canTouchEfiVariables = true;

  # commons.nix has `--delete-order-than` (typo) so its GC never succeeds; on a 256 GB disk
  # it has to work. Fixed here only, to leave seita-mac-nix's behaviour untouched.
  nix.gc.options = lib.mkForce "--delete-older-than 14d";

  ############################################################################
  # Memory / swap / sleep. zram absorbs normal swapping (higher priority than the
  # disk LV); the 18 GiB LV is for hibernation. Lid: suspend, hibernate after 2 h
  # (s2idle drains the battery, hibernate does not).
  ############################################################################
  zramSwap = {
    enable = true;
    memoryPercent = 50;
  };
  services.logind.settings.Login = {
    HandleLidSwitch = "suspend-then-hibernate";
    HandleLidSwitchExternalPower = "suspend";
    HandleLidSwitchDocked = "ignore";
  };
  systemd.sleep.settings.Sleep.HibernateDelaySec = "2h";

  ############################################################################
  # CPU / GPU (Raptor Lake-U, Iris Xe)
  ############################################################################
  hardware.enableRedistributableFirmware = true;
  hardware.cpu.intel.updateMicrocode = true;
  # VA-API video decode for Brave (big battery win on video). Note hardware.graphics.package
  # is pinned to Hyprland's mesa in ../shared/hyprland-irori.nix; the media driver is separate.
  hardware.graphics.extraPackages = [ pkgs.intel-media-driver ];
  environment.sessionVariables.LIBVA_DRIVER_NAME = "iHD";

  # Power: power-profiles-daemon drives intel_pstate EPP (power-saver / balanced /
  # performance); thermald keeps the U-series inside its thermal envelope.
  # Not TLP / auto-cpufreq: they fight ppd and EPP, and scx_lavd --autopower reads ppd.
  services.power-profiles-daemon.enable = true;
  services.thermald.enable = true;

  # Hybrid-core phase 2 — enable only after the baseline battery numbers are taken
  # (docs/seita-thinkpad.md "Hybrid cores"). sched_ext falls back to the kernel
  # scheduler if it crashes, so this cannot make the machine unbootable.
  # services.scx-loader = {
  #   enable = true;
  #   config.default_sched = "scx_lavd";
  #   # scx_lavd --autopower: follow the ppd profile; core compaction at low load.
  # };
  # Alternative to scx (never both): services.intel-lpmd.enable = true;

  # Measuring tools for the above.
  environment.systemPackages = [
    pkgs.powertop
    config.boot.kernelPackages.turbostat
    pkgs.v4l-utils # `v4l2-ctl --list-devices`: camera check
  ];

  ############################################################################
  # ThinkPad specifics
  ############################################################################
  # Charge window 75-80 % (thinkpad_acpi; the EC keeps it across reboots, this re-applies it).
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="power_supply", KERNEL=="BAT0", ATTR{charge_control_start_threshold}="75", ATTR{charge_control_end_threshold}="80"
  '';

  # Firmware updates via LVFS (`fwupdmgr refresh && fwupdmgr update`).
  services.fwupd.enable = true;

  # Fingerprint (power-button sensor, if this unit has one: `lsusb` on the live USB; harmless
  # otherwise). PAM fingerprint for sudo only. The greeter keeps the password (it also unlocks
  # the keyring). hyprlock: PAM fprintd would make the password field wait for the sensor, so
  # PAM stays password-only there; hyprlock's own `auth:fingerprint:enabled` is the way to add
  # it, once tried on the real machine.
  services.fprintd.enable = true;
  security.pam.services.greetd.fprintAuth = false;
  security.pam.services.login.fprintAuth = false;
  security.pam.services.hyprlock.fprintAuth = false;

  ############################################################################
  # Desktop basics
  ############################################################################
  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };
  networking.networkmanager.enable = true;
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;
  };

  ############################################################################
  # Camera, microphone, screen sharing — must work for web meetings in Brave.
  # Camera: the L13 Gen4 camera options (720p / 1080p / 1080p+IR) are USB UVC as far as
  # Lenovo's PSREF and Ubuntu's certification show (only the optional "MIPI computer vision
  # camera" is listed as unsupported on Linux): the in-kernel uvcvideo driver, nothing to add.
  # Verified on the live USB before install (docs/seita-thinkpad.md). If the camera turns
  # out to be IPU6/MIPI instead, the fallback is hardware.ipu6 + libcamera.
  # Microphones: dual digital mic array via SOF, firmware from enableRedistributableFirmware.
  # Screen share: Brave -> WebRTC PipeWire capturer -> xdg-desktop-portal-hyprland (set by
  # programs.hyprland in ../shared/hyprland-irori.nix); the gtk portal adds file pickers.
  ############################################################################
  xdg.portal = {
    enable = true;
    extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
  };

  ############################################################################
  # Bluetooth: earbuds / headsets (meetings) and mice. irori's control center only toggles
  # the adapter (Quickshell.Bluetooth), so blueman provides pairing (blueman-manager);
  # `bluetoothctl` works too. Codecs: PipeWire ships SBC/AAC/aptX/LDAC; below adds SBC-XQ,
  # mSBC (wideband mic for calls) and headset roles so a call can switch to the mic profile.
  ############################################################################
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings.General.Experimental = true; # battery level of connected devices in BlueZ/UPower
  };
  services.blueman.enable = true;
  services.pipewire.wireplumber.extraConfig."10-bluez" = {
    "monitor.bluez.properties" = {
      "bluez5.enable-sbc-xq" = true;
      "bluez5.enable-msbc" = true;
      "bluez5.enable-hw-volume" = true;
      "bluez5.roles" = [ "a2dp_sink" "a2dp_source" "bap_sink" "bap_source" "hsp_hs" "hsp_ag" "hfp_hf" "hfp_ag" ];
    };
  };

  ############################################################################
  # Network. This machine travels: sshd only over Tailscale, no root login.
  # (commons.nix enables sshd with PermitRootLogin=yes for the other hosts.)
  ############################################################################
  services.tailscale = {
    enable = true;
    useRoutingFeatures = "client";
    extraUpFlags = [ "--accept-routes" ];
    extraSetFlags = [ "--operator=seita" ];
  };
  networking.firewall = {
    enable = true;
    trustedInterfaces = [ "tailscale0" ];
    checkReversePath = "loose";
  };
  services.openssh.openFirewall = false;
  services.openssh.settings.PermitRootLogin = lib.mkForce "no";

  ############################################################################
  # User environment specific to this host (shared parts: home-manager/home.nix).
  # One-time manual steps, by design: Brave Sync sign-in, `tailscale up`,
  # `ssh-keygen -t ed25519` (new key for this machine; never copied from another host).
  ############################################################################
  home-manager.users.seita = {
    programs.brave = {
      enable = true;
      commandLineArgs = [
        "--ozone-platform-hint=auto"
        # VA-API decode; PipeWire screen capture and camera (portal-based, Wayland).
        "--enable-features=AcceleratedVideoDecodeLinuxGL,WebRTCPipeWireCapturer,WebRtcPipeWireCamera"
      ];
      # extensions = [ { id = "..."; } ]; # Chrome Web Store ids; Sync also restores them
    };

    programs.ssh = {
      enable = true;
      matchBlocks."seita-nixos-baremetal" = {
        hostname = "seita-nixos-baremetal"; # Tailscale MagicDNS name
        user = "seita";
        identityFile = "~/.ssh/id_ed25519";
        serverAliveInterval = 30; # keep sessions alive across Wi-Fi hiccups
      };
    };
  };

  # First install of this host happens on unstable during the 26.11 cycle.
  system.stateVersion = "26.11";
}
