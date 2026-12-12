{ ... }:

##############################################################################
# seita-thinkpad disk layout (disko). Single-boot NixOS on the internal 256 GB NVMe:
#
#   nvme0n1
#   ├─ ESP 1 GiB (vfat, /boot)            systemd-boot keeps ~10 generations here
#   └─ LUKS2 "cryptroot" (rest)           passphrase typed at boot / hibernate resume
#      └─ LVM vg "vg"
#         ├─ lv "swap" 18 GiB             hibernation target (RAM 16 GiB + margin)
#         └─ lv "root" rest  btrfs        subvolumes @root=/ @home=/home @nix=/nix
#
# Swap is an LV, not a btrfs swapfile, so hibernation needs no resume_offset computed after
# install (that would be manual state). zram (host file) takes ordinary swapping first.
#
# PRE-CONDITION: the dual-boot question is still open (2026-12-12). This file assumes the
# recommended single boot and WIPES the whole disk. If Windows stays, rewrite this first.
#
# Run from the NixOS live USB (docs/seita-thinkpad.md):
#   sudo nix run github:nix-community/disko/latest -- --mode destroy,format,mount \
#     --flake github:SeitaHigashi/dotfiles?dir=nixos#seita-thinkpad
# disko prompts for the LUKS passphrase interactively (no passwordFile here on purpose).
##############################################################################
{
  disko.devices = {
    disk.main = {
      type = "disk";
      # Confirmed on the live USB 2026-12-12: nvme0n1, 238.5G (Windows ESP 200M, MSR, C:, recovery).
      # Kept as /dev/nvme0n1, not by-id: the L13 Gen4 has one M.2 slot and USB sticks show up
      # as sdX, so the name cannot point at another disk. Re-check with `lsblk` before disko.
      device = "/dev/nvme0n1";
      content = {
        type = "gpt";
        partitions = {
          ESP = {
            priority = 1;
            size = "1G";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "umask=0077" ];
            };
          };
          luks = {
            size = "100%";
            content = {
              type = "luks";
              name = "cryptroot";
              settings.allowDiscards = true; # TRIM through LUKS (leaks which blocks are free; accepted)
              content = {
                type = "lvm_pv";
                vg = "vg";
              };
            };
          };
        };
      };
    };

    lvm_vg.vg = {
      type = "lvm_vg";
      lvs = {
        swap = {
          size = "18G";
          content = {
            type = "swap";
            resumeDevice = true; # sets boot.resumeDevice to this LV
          };
        };
        root = {
          size = "100%FREE";
          content = {
            type = "btrfs";
            extraArgs = [ "-f" ];
            subvolumes = {
              "@root" = {
                mountpoint = "/";
                mountOptions = [ "compress=zstd" "noatime" ];
              };
              "@home" = {
                mountpoint = "/home";
                mountOptions = [ "compress=zstd" "noatime" ];
              };
              "@nix" = {
                mountpoint = "/nix";
                mountOptions = [ "compress=zstd" "noatime" ];
              };
            };
          };
        };
      };
    };
  };
}
