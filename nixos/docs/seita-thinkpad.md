# seita-thinkpad (ThinkPad L13 Gen4)

ThinkPad L13 Gen4 Intel (21FHS6HN00): Core i5-1345U (2 P-cores with HT + 8 E-cores),
16 GB soldered RAM, 256 GB M.2 2242 NVMe, 13.3" 1920x1200, US keyboard. Bought used
(rank C). Portable terminal: Brave, SSH to seita-nixos-baremetal over Tailscale, web
meetings. Development happens on the server.

Files: `hosts/seita-thinkpad.nix` (host), `hosts/seita-thinkpad-disko.nix` (disk),
`hosts/seita-thinkpad-hardware.nix` (placeholder until the first live-USB boot),
`shared/hyprland-irori.nix` (desktop, shared with seita-mac-nix).

## Decisions (2026-12-12)

| Topic | Decision | Why / alternative not taken |
|---|---|---|
| Channel | nixpkgs-unstable, in this `nixos/` flake next to seita-mac-nix | Hyprland + irori come from git anyway; the shared lock lets the Mac test an update first. 26.11 stable in its own flake was the alternative. |
| Desktop | Hyprland + irori (shared module), tuigreet | Plasma 6.8 Wayland was the alternative. |
| Disk | ESP 1 GiB + LUKS2 -> LVM -> swap LV 18 GiB + btrfs (@root, @home, @nix) | ZFS rejected: hibernation is unsafe on ZFS, out-of-tree module, pool cannot shrink. |
| Unlock | LUKS passphrase | TPM2(+PIN) with lanzaboote may be added later as an extra keyslot, no reinstall. |
| Sleep | lid = suspend-then-hibernate (2 h), zram for ordinary swapping | s2idle drains the battery; hibernation does not. |
| Power | power-profiles-daemon (EPP + DYTC), power-saver on battery / performance on AC; ASPM powersupersave, PCI runtime PM; scx_lavd only after measuring | TLP / auto-cpufreq fight ppd/EPP. No thermald: it refuses to run on DYTC ThinkPads. |
| ThinkPad | charge window 75-80 %, fwupd | No fingerprint reader on this unit (checked 2026-12-12). |
| Daily tools | Brave, SSH config, Tailscale declarative | Manual by design: Brave Sync sign-in, `tailscale up`, new SSH key. |
| Network | sshd only via tailscale0, no root login | The machine travels. |
| Casting | GNOME Network Displays (Miracast + Chromecast, whole screen), opened from irori's Cast tile; avahi for Chromecast discovery; udev rule keeps wpa_supplicant from restarting on Miracast's p2p interface (2026-12-13) | Casting inside irori (own encoder/sender) was rejected: too much work and power. Untested on the hardware yet. |
| Dual boot | No: NixOS only, whole disk | OEM licence is in firmware, so Windows can be reinstalled from Microsoft media if ever needed. |

## Before install (while Windows is still on the disk)

1. Battery: `powercfg /batteryreport` (design vs full charge capacity).
2. BIOS / firmware update with Lenovo Vantage.
3. BIOS: Secure Boot off (the NixOS installer is not signed; lanzaboote is a later phase).
4. Boot the NixOS (unstable) live USB and check, in this order:
   - Wi-Fi connects; `lsblk` shows `nvme0n1`
   - Camera: `lsusb` lists a camera and `v4l2-ctl --list-devices` (nix-shell -p v4l-utils)
     shows `/dev/video0`. If there is no USB camera but `lspci` shows an Intel IPU6 device,
     stop: the config needs the IPU6/libcamera path instead.
   - Microphone and speakers (`pw-record`/`pw-play`, or a browser mic test)
   - Bluetooth: `bluetoothctl` -> `power on`, `scan on`, pair earbuds, play audio
   - Screen sharing can only be tested after install (it needs the Hyprland portal)
   - `fwupdmgr get-devices` lists the system firmware (LVFS support)
   - Suspend/resume once (`systemctl suspend`)
5. Generate the hardware config and commit it over the placeholder:
   `nixos-generate-config --no-filesystems --show-hardware-config > seita-thinkpad-hardware.nix`

## Install

Full Japanese runbook with checks: the "ThinkPad L13 Gen4 NixOS インストール手順書" doc.
Shortest path: `nixos/scripts/install-thinkpad.sh` runs steps 1-4 below with checks:

    bash <(curl -sL https://raw.githubusercontent.com/SeitaHigashi/dotfiles/main/nixos/scripts/install-thinkpad.sh)

Or type nothing long on the ThinkPad: on the live USB run `passwd` (password for the `nixos`
user) and `ip -4 a`, then `ssh nixos@<ip>` from another machine and paste from here.

Commands below are the copy-paste version for the live USB (single boot, wipes nvme0n1).

```sh
# 1. repo + real hardware config
nix-shell -p git
git clone https://github.com/SeitaHigashi/dotfiles ~/dotfiles
cd ~/dotfiles/nixos
sudo nixos-generate-config --no-filesystems --show-hardware-config > hosts/seita-thinkpad-hardware.nix

# 2. disk: check first that nvme0n1 is the 238.5G internal disk
lsblk
sudo nix --extra-experimental-features 'nix-command flakes' \
  run github:nix-community/disko/latest -- \
  --mode destroy,format,mount --flake .#seita-thinkpad     # asks for the LUKS passphrase
findmnt -R /mnt                                           # /mnt, /mnt/home, /mnt/nix, /mnt/boot

# 3. put the repo on the new disk, install
sudo mkdir -p /mnt/home/seita
sudo cp -a ~/dotfiles /mnt/home/seita/dotfiles
cd /mnt/home/seita/dotfiles/nixos
sudo nixos-install --flake .#seita-thinkpad --no-root-passwd \
  --option extra-substituters https://hyprland.cachix.org \
  --option extra-trusted-public-keys hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc=

# 4. user password, ownership, reboot (pull the USB stick)
sudo nixos-enter --root /mnt -c 'passwd seita'
sudo nixos-enter --root /mnt -c 'chown -R seita:users /home/seita'
reboot
```

After the first boot (manual by design):

```sh
nmtui                                   # Wi-Fi
sudo tailscale up
ssh-keygen -t ed25519 -C seita-thinkpad # add .pub to seita-nixos-baremetal/machine.nix userSshKeys and to GitHub
sudo ln -sfn ~/dotfiles/nixos /etc/nixos
cd ~/dotfiles && git remote set-url origin git@github.com:SeitaHigashi/dotfiles.git
git add nixos/hosts/seita-thinkpad-hardware.nix && git commit -m "seita-thinkpad: real hardware configuration" && git push
sudo nixos-rebuild switch --flake /etc/nixos#seita-thinkpad
```

Then sign in to Brave Sync. Checks: hibernate (`systemctl hibernate`, passphrase on resume),
charge window (`cat /sys/class/power_supply/BAT0/charge_control_*_threshold`), camera, screen
share and a Bluetooth headset mic in a test meeting in Brave.

## Updates and rollback

- Update the lock on the Mac first (`nix flake update`, switch there), then
  `sudo nixos-rebuild switch --flake /etc/nixos#seita-thinkpad`.
- Broken generation: pick the previous one in the systemd-boot menu (10 kept).
- Kernel / initrd / bootloader changes: one-shot trial boot, same procedure as
  `seita-nixos-baremetal/docs/runbooks/boot-fallback.md` (`nixos-rebuild boot`,
  `bootctl set-default <known-good>`, `bootctl set-oneshot <new>`). No watchdog here:
  someone is at the keyboard.
- Does not boot at all: live USB, `cryptsetup open /dev/nvme0n1p2 cryptroot`,
  `vgchange -ay`, mount `@root`/`@nix`/ESP, `nixos-enter`, fix, or reinstall (no unique
  data lives on this machine).

## Hybrid cores (phase 2)

With HT on, the kernel prefers P-cores (ITMT); capacity/energy-aware scheduling only exists
for hybrid CPUs without SMT. Plan:

1. Baseline with ppd: power draw (W, `powertop`) at idle, during YouTube, and with
   many tabs, in each ppd profile; `turbostat` shows which cores are busy.
2. Enable `services.scx-loader` with `scx_lavd` (autopower: follows the ppd profile, core
   compaction at low load), repeat the same measurements, keep it if better.
3. Otherwise try `services.intel-lpmd` (never both). Turning HT off in the BIOS to get
   kernel CAS/EAS is an experiment only.

## Shared module and the Mac

`shared/hyprland-irori.nix` was moved out of `hosts/seita-mac-nix.nix` unchanged. Check
that the Mac's package set did not change before switching it:

```sh
nix build .#nixosConfigurations.seita-mac-nix.config.system.build.toplevel -o /tmp/new
nix store diff-closures /run/current-system /tmp/new   # expect no version changes
```

(The derivation hash can still differ because `environment.systemPackages` is merged in a
different order.) `home-manager/wm/hyprland.nix` now reads `kb_layout` from the host's
`services.xserver.xkb.layout` (Mac: jp, ThinkPad: us).

Known issue left as-is for the Mac: `commons/commons.nix` passes `--delete-order-than`
(typo) to nix-gc, so automatic GC fails there; the ThinkPad overrides it.
