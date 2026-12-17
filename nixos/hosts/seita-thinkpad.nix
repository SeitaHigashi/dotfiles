{ inputs, config, lib, pkgs, ... }:

##############################################################################
# seita-thinkpad — ThinkPad L13 Gen4 (21FHS6HN00), Core i5-1345U (2P+8E), 16 GB, 256 GB NVMe,
# US keyboard. Portable terminal: browser (Brave), SSH to seita-nixos-baremetal over Tailscale.
#
# Decisions (2026-12-12): nixpkgs-unstable in this flake next to seita-mac-nix; Hyprland + irori
# (shared module); LUKS2 passphrase -> LVM -> btrfs + swap LV with hibernation; ppd baseline
# (thermald dropped 2026-12-12: DYTC platform), sched_ext (scx_lavd) only after measuring.
# Details: ../docs/seita-thinkpad.md.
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

  # Power: power-profiles-daemon drives intel_pstate EPP and the firmware's DYTC
  # platform_profile (low-power / balanced / performance) together.
  # Not TLP / auto-cpufreq: they fight ppd and EPP, and scx_lavd --autopower reads ppd.
  # No thermald: it exits at start on this machine ("dytc_lapmode present: Thermald can't run
  # on this platform", measured 2026-12-12) — Lenovo's DYTC firmware owns the thermal envelope.
  services.power-profiles-daemon.enable = true;

  # Follow the charger: power-saver on battery, performance on AC. Runs whenever ppd starts and on
  # every AC plug/unplug; a profile picked by hand (irori / powerprofilesctl) holds until the
  # next change. Hooked to ppd, not multi-user.target: ppd is ordered after multi-user.target,
  # so that was an ordering cycle and systemd dropped this job at boot (seen 2026-12-12).
  systemd.services.ppd-follow-ac = {
    description = "Set power profile from AC state";
    wantedBy = [ "power-profiles-daemon.service" ];
    after = [ "power-profiles-daemon.service" ];
    requires = [ "power-profiles-daemon.service" ];
    serviceConfig.Type = "oneshot";
    script = ''
      if [ "$(cat /sys/class/power_supply/AC/online)" = 1 ]; then p=performance; else p=power-saver; fi
      ${config.services.power-profiles-daemon.package}/bin/powerprofilesctl set "$p"
    '';
  };

  # Idle power. PCIe ASPM incl. L1 substates lets the package reach deep C-states at idle
  # (kernel param: try with a one-shot boot first, docs/seita-thinkpad.md). PCI runtime PM:
  # Wi-Fi, NVMe and AMT were left "on" (never suspended). NMI watchdog off and lazier
  # writeback: fewer wakeups (what powertop's tunables suggest). USB autosuspend is left
  # alone on purpose: it makes mice/keyboards lag on wake.
  boot.kernelParams = [ "pcie_aspm.policy=powersupersave" ];
  boot.kernel.sysctl = {
    "kernel.nmi_watchdog" = 0;
    "vm.dirty_writeback_centisecs" = 1500;
  };
  networking.networkmanager.wifi.powersave = true;

  # Housekeeping only on AC: a skipped run waits for the next timer.
  systemd.services.nix-gc.unitConfig.ConditionACPower = true;
  systemd.services.nix-optimise.unitConfig.ConditionACPower = true;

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
    # screen casting (see the firewall section). 0.99.0 hardcodes /usr/libexec for the stream helper the
    # daemon starts (StartStream → a systemd user unit), so point it at the package's own libexec.
    (pkgs.gnome-network-displays.overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        substituteInPlace src/nd-systemd-helpers.c \
          --replace-fail /usr/libexec/gnome-network-displays-stream $out/libexec/gnome-network-displays-stream
      '';
    }))
  ];

  ############################################################################
  # ThinkPad specifics
  ############################################################################
  # Charge window 75-80 %. Not a udev ATTR rule on BAT0 "add": thinkpad_acpi adds the
  # threshold attributes ~1 s after BAT0 appears, so that rule silently did nothing (read 0/100
  # on 2026-12-12). This waits for them. Start before end: valid from the 0/100 default.
  systemd.services.battery-charge-threshold = {
    description = "ThinkPad battery charge window 75-80 %";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = { Type = "oneshot"; RemainAfterExit = true; };
    script = ''
      b=/sys/class/power_supply/BAT0
      for _ in $(seq 30); do [ -w $b/charge_control_end_threshold ] && break; sleep 1; done
      echo 75 > $b/charge_control_start_threshold
      echo 80 > $b/charge_control_end_threshold
    '';
  };

  services.udev.extraRules = ''
    # PCI runtime power management for every device (powertop --auto-tune, PCI part only).
    ACTION=="add", SUBSYSTEM=="pci", ATTR{power/control}="auto"
    # Re-pick the power profile when the charger is plugged / unplugged.
    SUBSYSTEM=="power_supply", KERNEL=="AC", ACTION=="change", RUN+="${pkgs.systemd}/bin/systemctl --no-block start ppd-follow-ac.service"
  '';

  # Firmware updates via LVFS (`fwupdmgr refresh && fwupdmgr update`).
  services.fwupd.enable = true;

  # No fingerprint reader on this unit (21FHS6HN00, checked 2026-12-12), so no fprintd.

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
  # Secret Service (org.freedesktop.secrets) for libsecret clients: irori's Notion calendar
  # token (`secret-tool store service qs-notion`) failed to save without one (2026-12-13).
  # The login keyring is unlocked by greetd's PAM with the login password; the daemon is
  # D-Bus activated, so nothing extra runs until a client asks.
  ############################################################################
  services.gnome.gnome-keyring.enable = true;
  security.pam.services.greetd.enableGnomeKeyring = true;

  ############################################################################
  # Bluetooth: earbuds / headsets (meetings) and mice. irori's control center only toggles
  # the adapter (Quickshell.Bluetooth), so blueman provides pairing (blueman-manager);
  # `bluetoothctl` works too. Codecs: PipeWire ships SBC/AAC/aptX/LDAC; below adds SBC-XQ,
  # mSBC (wideband mic for calls) and the HFP roles so a call can switch to the mic profile.
  # No HSP roles (WirePlumber default): with hsp_ag on, the WF-1000XM5 looped connect/drop
  # on "Headset Voice gateway" during Discord calls and the mic kept cutting out.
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
      "bluez5.roles" = [ "a2dp_sink" "a2dp_source" "bap_sink" "bap_source" "hfp_hf" "hfp_ag" ];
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
    # p2p-wl+: the Miracast P2P group interface (p2p-wlp…-N), which carries RTSP and the stream.
    trustedInterfaces = [ "tailscale0" "p2p-wl+" ];
    checkReversePath = "loose";
    # Miracast (GNOME Network Displays): WFD control 7236, RTSP 7250.
    allowedTCPPorts = [ 7236 7250 ];
    allowedUDPPorts = [ 7236 ];
    # Chromecast (GNOME Network Displays): the Chromecast pulls the stream over HTTP from a server
    # GND opens on a random ephemeral port (32768-60999), so allow that range from private LANs only.
    extraCommands = ''
      for net in 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16; do
        iptables -I nixos-fw -p tcp -s "$net" --dport 32768:60999 -j nixos-fw-accept
      done
    '';
  };
  services.openssh.openFirewall = false;

  # Screen casting: irori's Cast tile (Control Center) opens GNOME Network Displays, which sends the
  # whole screen to Miracast receivers (Wi-Fi Direct via NetworkManager + wpa_supplicant P2P) and
  # Chromecasts (found over mDNS). Capture goes through xdg-desktop-portal-hyprland. Nothing of it
  # runs until the app is opened.
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true; # UDP 5353
  };
  # nixpkgs' wpa_supplicant module restarts wpa_supplicant whenever a wlan netdev appears or goes
  # (udev rule in 99-local.rules). Each Miracast connection adds a p2p-… group interface, so that
  # restart tears the connection down right away. A later rules file replaces RUN for those
  # interfaces with a no-op (systemd >= 262's `udevadm verify` rejects an empty RUN="").
  services.udev.packages = [
    (pkgs.writeTextFile {
      name = "keep-wpa-supplicant-on-p2p";
      destination = "/etc/udev/rules.d/99-zz-keep-wpa-supplicant-on-p2p.rules";
      text = ''
        ACTION=="add|remove", SUBSYSTEM=="net", ENV{DEVTYPE}=="wlan", KERNEL=="p2p-*", RUN="${pkgs.coreutils}/bin/true"
      '';
    })
  ];
  services.openssh.settings.PermitRootLogin = lib.mkForce "no";

  ############################################################################
  # User environment specific to this host (shared parts: home-manager/home.nix).
  # One-time manual steps, by design: Brave Sync sign-in, `tailscale up`,
  # `ssh-keygen -t ed25519` (new key for this machine; never copied from another host).
  ############################################################################
  home-manager.users.seita = {
    # 13.3" 1920x1200 panel: 1.25 gives a 1536x960 desktop (the shared 1.6 is for the Mac's
    # Retina panel and makes everything too big here). 1.5 (1280x800) if text is too small.
    wayland.windowManager.hyprland.settings.monitor = { output = "eDP-1"; mode = "preferred"; position = "auto"; scale = "1.25"; };

    # Screen-share picker: xdg-desktop-portal-hyprland asks irori which screen / window to share
    # (irori's scripts/irori-share-picker; without irori running it falls back to hyprland-share-picker).
    # xdph reads this at start: restart xdg-desktop-portal-hyprland after a switch that changes it.
    xdg.configFile."hypr/xdph.conf".text = ''
      screencopy {
        custom_picker_binary = /home/seita/.config/quickshell/scripts/irori-share-picker
      }
    '';

    # hypridle (system user unit, already enabled) exited at every login for lack of a config,
    # so the screen never dimmed, blanked or locked. irori's Stay Awake tile and Brave video
    # playback hold idle inhibitors, which hypridle honours. hyprlock uses its packaged default
    # config. Idle suspend only on battery: on AC the machine stays up for SSH sessions.
    # Hyprland 0.57's Lua config runs `hyprctl dispatch X` as `hl.dispatch(X)`, so `dpms on` is
    # `hl.dsp.dpms({ action = "on" })`; a script keeps the Lua braces out of the hyprlang file.
    xdg.configFile."hypr/hypridle.conf".text = let
      dpms = pkgs.writeShellScript "dpms" ''hyprctl dispatch "hl.dsp.dpms({ action = \"$1\" })"'';
    in ''
      general {
        lock_cmd = pidof hyprlock || hyprlock
        before_sleep_cmd = loginctl lock-session
        after_sleep_cmd = ${dpms} on
      }
      listener {
        timeout = 150
        on-timeout = brightnessctl -s set 10%
        on-resume = brightnessctl -r
      }
      listener {
        timeout = 300
        on-timeout = loginctl lock-session
      }
      listener {
        timeout = 330
        on-timeout = ${dpms} off
        on-resume = ${dpms} on
      }
      listener {
        timeout = 900
        on-timeout = systemd-ac-power || systemctl suspend-then-hibernate
      }
    '';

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
      enableDefaultConfig = false; # HM is dropping its implicit Host * defaults; plain ssh defaults
      settings."seita-nixos-baremetal" = {
        HostName = "seita-nixos-baremetal"; # Tailscale MagicDNS name
        User = "seita";
        IdentityFile = "~/.ssh/id_ed25519";
        ServerAliveInterval = 30; # keep sessions alive across Wi-Fi hiccups
      };
    };
  };

  # First install of this host happens on unstable during the 26.11 cycle.
  system.stateVersion = "26.11";
}
