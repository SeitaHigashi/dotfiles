{ config, lib, modulesPath, ... }:

##############################################################################
# PLACEHOLDER until the first live-USB boot. Replace with the output of
#   nixos-generate-config --no-filesystems --show-hardware-config
# run on the ThinkPad (filesystems come from seita-thinkpad-disko.nix, so keep
# --no-filesystems). The values below are the usual ones for an Intel 13th-gen
# ThinkPad with NVMe + Thunderbolt so the config evaluates and builds meanwhile.
##############################################################################
{
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

  boot.initrd.availableKernelModules = [ "xhci_pci" "thunderbolt" "nvme" "usb_storage" "sd_mod" ];
  boot.initrd.kernelModules = [ "dm-snapshot" ]; # LVM inside LUKS
  boot.kernelModules = [ "kvm-intel" ];
  boot.extraModulePackages = [ ];

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
}
