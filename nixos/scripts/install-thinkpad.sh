#!/usr/bin/env bash
# Install seita-thinkpad from the NixOS live USB. WIPES /dev/nvme0n1.
# Run (one line on the live USB, Wi-Fi connected):
#   bash <(curl -sL https://raw.githubusercontent.com/SeitaHigashi/dotfiles/main/nixos/scripts/install-thinkpad.sh)
# Asks for: confirmation, the LUKS passphrase (twice), the seita login password (twice).
# Runbook: nixos/docs/seita-thinkpad.md
set -euo pipefail

DISK=/dev/nvme0n1
REPO=https://github.com/SeitaHigashi/dotfiles
NIX="nix --extra-experimental-features nix-command --extra-experimental-features flakes"

step() { printf '\n\033[1;32m==> %s\033[0m\n' "$*"; }

step "Disk check"
lsblk -o NAME,SIZE,TYPE,MODEL "$DISK"
size=$(lsblk -bdno SIZE "$DISK")
if [ "$size" -lt 200000000000 ] || [ "$size" -gt 300000000000 ]; then
  echo "$DISK is not the ~238G internal SSD; stopping." >&2; exit 1
fi
read -rp "Erase EVERYTHING on $DISK and install seita-thinkpad? Type YES: " ans
[ "$ans" = "YES" ] || { echo "aborted"; exit 1; }

step "Clone dotfiles"
rm -rf ~/dotfiles
$NIX shell nixpkgs#git -c git clone "$REPO" ~/dotfiles
cd ~/dotfiles/nixos

step "Hardware configuration"
sudo nixos-generate-config --no-filesystems --show-hardware-config > hosts/seita-thinkpad-hardware.nix

step "Partition / LUKS / LVM / btrfs (disko) - enter the LUKS passphrase"
sudo $NIX run github:nix-community/disko/latest -- \
  --mode destroy,format,mount --yes-wipe-all-disks --flake .#seita-thinkpad
findmnt -R /mnt

step "Copy the repo onto the new disk"
sudo mkdir -p /mnt/home/seita
sudo cp -a ~/dotfiles /mnt/home/seita/dotfiles

step "nixos-install (takes a while)"
cd /mnt/home/seita/dotfiles/nixos
sudo nixos-install --flake .#seita-thinkpad --no-root-passwd \
  --option extra-substituters https://hyprland.cachix.org \
  --option extra-trusted-public-keys hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc=

step "Password for seita"
sudo nixos-enter --root /mnt -c 'passwd seita'
sudo nixos-enter --root /mnt -c 'chown -R seita:users /home/seita'

step "Done. Remove the USB stick and run: reboot"
