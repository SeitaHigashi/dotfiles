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
| Power | power-profiles-daemon (EPP) + thermald; scx_lavd only after measuring | TLP / auto-cpufreq fight ppd/EPP. |
| ThinkPad | charge window 75-80 %, fwupd, fprintd (sudo) | |
| Daily tools | Brave, SSH config, Tailscale declarative | Manual by design: Brave Sync sign-in, `tailscale up`, new SSH key. |
| Network | sshd only via tailscale0, no root login | The machine travels. |
| Dual boot | **open** | Recommended: no Windows (OEM licence is in firmware, reinstall stays possible). `seita-thinkpad-disko.nix` assumes single boot. |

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
   - Fingerprint sensor: `lsusb` (Synaptics/Goodix entry, or none)
   - `fwupdmgr get-devices` lists the system firmware (LVFS support)
   - Suspend/resume once (`systemctl suspend`)
5. Generate the hardware config and commit it over the placeholder:
   `nixos-generate-config --no-filesystems --show-hardware-config > seita-thinkpad-hardware.nix`

## Install

On a machine with this repo (the Mac): `cd nixos && nix flake lock` (adds the `disko`
input), commit, push. Then on the live USB:

```sh
git clone https://github.com/SeitaHigashi/dotfiles && cd dotfiles/nixos
# WIPES nvme0n1; asks for the LUKS passphrase
sudo nix --extra-experimental-features 'nix-command flakes' run github:nix-community/disko/latest -- \
  --mode destroy,format,mount --flake .#seita-thinkpad
sudo nixos-install --flake .#seita-thinkpad --no-root-passwd
sudo nixos-enter --root /mnt -c 'passwd seita'
reboot
```

After the first boot: `tailscale up`, `ssh-keygen -t ed25519`, add the public key to
`seita-nixos-baremetal/machine.nix` `userSshKeys` (server rebuild), sign in to Brave Sync,
clone this repo and point `/etc/nixos` at `nixos/` (same symlink as the Mac).

Checks: hibernate (`systemctl hibernate`, passphrase on resume), charge window
(`cat /sys/class/power_supply/BAT0/charge_control_*_threshold`), camera / screen share in a
test meeting in Brave, Bluetooth headset mic (HFP/mSBC) in the same meeting.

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

1. Baseline with ppd + thermald: power draw (W, `powertop`) at idle, during YouTube, and with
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
