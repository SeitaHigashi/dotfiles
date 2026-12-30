# Display moved back to the GTX 1660 SUPER

- Decided: 2026-12-30.
- Touches: `modules/desktop.nix`. Supersedes the card choice of
  [2026-08-25](2026-08-25-projector-hdmi-to-3060ti.md).

## Why

After the NixOS 26.11 upgrade `ternary-bonsai-2.5-27b` (80K context, 3060 Ti) aborted on its first
decode with a CUDA out-of-memory (`ggml_cuda_pool_vmm::alloc`), in a crash loop. llama-server,
model flags and driver (595.45.04) were unchanged. Stopping `display-manager` fixed it.

Measured on the 3060 Ti (8192 MiB):

| | model loaded | free |
|---|---|---|
| 26.05, SDDM greeter running | 7816 MiB used | 23-25 MiB |
| 26.11, greeter stopped | 7726 MiB used | 116 MiB |

Why the greeter fit before the upgrade and not after is **not explained** by these numbers.

## Consequence

The projector HDMI goes into the 1660 SUPER. To revert, set `BusID "PCI:6:0:0"` and
`0000:06:00.0` in the udev rule.
