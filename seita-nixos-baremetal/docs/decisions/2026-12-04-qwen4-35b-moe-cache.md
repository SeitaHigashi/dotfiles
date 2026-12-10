# Qwen4-35B-A3B on upstream llama.cpp v1.1.1 with the MoE expert cache

- Date: 2026-12-04
- Scope: `latestRev`/`llamaCppLatest`, macro `serverLatest`, model `qwen4-35b`, matrix set `qwen4`
  in `modules/llama-cpp.nix`
- Status: **configured, not yet built or measured on the host**

## Why

Qwen4-35B-A3B (Alibaba, released 2026-12-04, Apache 2.0) is a MoE with ~35B main parameters, of
which only ~3-3.8B are active per token (sources disagree), 256 routed experts, plus ~20.5B
per-layer embedding (PLE) parameters. Its full weights don't fit this host's GPUs (3060 Ti 8 GiB,
1660 SUPER 6 GiB, the latter nearly full with `embedding`). The goal was to keep in VRAM **only the
experts that are actually used**, not the whole model.

The earlier attempt at a big MoE (`gemma4:26b` on ollama, 2026-08-02) showed that partial offload
without expert awareness kills prompt processing (18.8 tok/s;
[ollama model selection](2026-08-02-ollama-model-selection.md)).

## What upstream llama.cpp provides (checked in the v1.1.1 source)

- **Qwen4 support**: arch `qwen4exp` (`src/models/qwen4exp.cpp`), tokenizer `qwen4` (PR #33626,
  merged 2026-12-03). Neither the PrismML fork nor upstream v0.9.0 can load it.
- **MoE cache** (`docs/moe-cache.md`, PRs #29887, #30112, #30966, #31233): with `-cmoe` every
  routed expert stays in host memory; `--moe-cache-mib N` keeps the most used experts in VRAM,
  and only misses are uploaded. The eviction policy ranks experts by how often and how recently
  they were used (#31233). It applies to small batches only (≤ 32 tokens: decode, speculative);
  prefill still uploads the experts it uses. `--moe-cache-cpu-share F` computes a share of the
  misses on the CPU instead of uploading them. Upstream reports 1.6-2.2x decode over `--fit` on
  a 4090/5090 (#29887).
- **Lazy PLE**: `--lazy-mode auto` (default) reads rows of tensors > 4 GiB (the per-layer
  embeddings) from disk on demand instead of keeping them resident.
- **Tuning**: `scripts/moe-cache-tune.py -- <llama-server command>` runs the server 6 times and
  recommends `--moe-cache-mib` / `--moe-cache-cpu-share` for the machine.

## Decision

- **A fourth backend `llamaCppLatest`** at upstream **v1.1.1**
  (`1579b02545274244eb159d204218d8dfab37baf0`). It does not bump `llamaCppUpstream` (v0.9.0),
  because that would put `lfm3-audio` / `d1-2b` on an untested build. Built like
  `llamaCppSensenova`: no WebUI (v1.1.1 has the same `ui/apps` layout), `-DLLAMA_USE_PREBUILT_UI=OFF`,
  CUDA archs `75;86`. The source hash was computed as the NAR hash of `git archive` of the tag:
  GitHub's archive endpoint was not reachable from the session, and the same method reproduces
  v0.9.0's existing `upstreamHash` exactly.
- **Model `qwen4-35b`**: `ggml-org/Qwen4-35B-A3B-GGUF` Q4_K_M (smaller experts mean more of them
  per MiB of cache), on the 3060 Ti only (`CUDA_VISIBLE_DEVICES=1`), `-ngl all -cmoe
  --moe-cache-mib 3072 --moe-cache-cpu-share 0 -t 4 -c 122880 -ctk q8_0 -ctv q8_0 -np 1 -fa on` (context measured, see below), `ttl: 1800`.
  - Default mmap load mode, not `-lm mlock`: pinning would make uploads faster but locks up to ~34 GiB of
    this host's 46 GiB (ARC takes 16 GiB; `llama-cpp.service` has `MemoryHigh=40G`).
  - **No load-time prefetch (patched)**: v1.1.1 hard-codes `init_mappings(true, …)`
    (`src/llama-model.cpp:2006`), which `madvise(WILLNEED)`s every non-lazy range, experts included,
    so the whole GGUF lands in page cache at load; there is no CLI flag for it, and `--lazy-mode on`
    only covers tensors the model marks lazy (PLE), not experts. `llamaCppLatest` patches it to
    `false`, so only experts that are actually routed to are read from disk (demand paging). Cost:
    the first use of each expert is a disk read. Revert: drop the `postPatch` in `llamaCppLatest`.
  - No MTP / draft: depth ≥ 2 hits a CUDA illegal memory access on this model (llama.cpp #33673,
    open as of 2026-12-04).
- **Matrix**: new set `qwen4 = qwen4-35b & embedding & (laya | jeff | lfm3-audio | d1-2b)`; it
  shares the 3060 Ti with `bonsai`, so it evicts `bonsai` and vice versa. `evict_costs` 40 (cold
  load reads up to 36 GB and the expert cache starts empty), still below `bonsai`'s 50.
- ~~No alias: `chat` stays `bonsai`.~~ **Update 2026-12-04**: after the context measurement, `chat`
  moved to `qwen4-35b` (no ttl, `evict_costs` 50; orfree shim `ORFREE_BUSY_MODEL` follows).
  `reasoning_effort: "none"` turns thinking off (checked), which OpenViking already sends. Revert:
  move `aliases: ["chat"]` back to `ternary-bonsai-2.5-27b` and the shim default with it.

## Expected limits (to check when measuring)

- Ryzen 3 3300X (4C/8T) and a PCIe x8 link to the 3060 Ti: cache misses and prefill uploads are
  expensive. Long-prompt workloads may still be slow.
- Each llama-swap switch starts a new process, so the expert cache is cold after every swap.
- `bonsai` is in constant use by OpenViking: requesting `qwen4-35b` evicts it, and OpenViking's
  next request evicts `qwen4-35b` again. Use it at quiet times, or route OpenViking elsewhere
  first. For measurements, use the idle-gated unload procedure from CLAUDE.md, not a blind unload.

## Not verified

- ~~GGUF filename and size~~: checked 2026-12-04 — `Qwen4-35B-A3B-Q4_K_M.gguf`, single file,
  36,007,915,136 bytes (33.5 GiB), not ~20 GB as first assumed. The v1.1.1 source hash was
  re-checked with `nix-prefetch-url --unpack` and matches.
- ~~That `llamaCppLatest` builds with nixpkgs-unstable's `llama-cpp` recipe (the full flake could
  not be evaluated in the session: flake inputs were not downloadable; `nix-instantiate --parse`
  and a YAML parse of the generated llama-swap config passed).~~ Builds since 2026-12-04 (needed
  `cuda_nvml_dev` and the prefetch patch).
- `--moe-cache-mib` / `--moe-cache-cpu-share` and the hit rate: still starting guesses; replace them
  with `moe-cache-tune.py`'s recommendation (a smaller cache would free VRAM for context).
- Vision (mmproj) is not configured.

## Rollback

Remove `llamaCppLatest`, the `serverLatest` macro, `qwen4Model`, the `qwen4-35b` model, its
`evict_costs` entry and the `qwen4` set. The GGUF can stay in `/var/lib/llm-models`.

## Context ceiling (measured 2026-12-04)

Standalone `llama-server` (same binary and arguments as the llama-swap entry, `CUDA_VISIBLE_DEVICES=1`
with `CUDA_DEVICE_ORDER=PCI_BUS_ID`, device confirmed as the 3060 Ti), `--moe-cache-mib 3072`.
The model is hybrid (10 of 40 layers full attention, 2 KV heads; trained context 1,048,576), so the
KV cache is small and the expert cache is what competes for VRAM: it is allocated last and its
`cudaMalloc` fails first when `-c` is too large.

| KV | `-c` | Load | First prefill | VRAM |
|---|---|---|---|---|
| f16 | 32768 | OK | OK | 6713 MiB loaded, 6761 MiB after use |
| f16 | 65536 | OK | not run | 7521 MiB loaded |
| f16 | 73728 | OK | not run | 7725 MiB loaded |
| f16 | 81920 | **fails** (MoE cache alloc) | – | – |
| q8_0 | 98304 | OK | OK (2K prompt) | 7287 MiB peak |
| q8_0 | 122880 | OK | **OK, 117,976-token prompt**: 515 tok/s prefill, needle found | **7747-7771 MiB peak** |
| q8_0 | 131072 | OK (7831 MiB) | **crashes**: `cublasCreate` resource allocation failed | – |
| q8_0 | 147456 | **fails** (MoE cache alloc) | – | – |

A load-time success is not a ceiling: 131072 loads and then dies when cuBLAS creates its handle on
the first prefill. **Default set to `-c 122880` with q8_0 K/V** (~420 MiB headroom on the card).
Decode on short prompts after warm-up: 14-30 tok/s (noisy, short outputs); the first request after a
load is several times slower while experts are paged in from disk. Raw data:
`~/share/out/nixos-baremetal/20261204-204617-qwen4-ctx/`.

## Sampling defaults (2026-12-05)

Server-side defaults follow the model card's thinking-mode preset
([unsloth/Qwen4-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF), Best Practices;
the ggml-org card lists none): `--temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0 --presence-penalty 0.0
--repeat-penalty 1.0`. Thinking (`reasoning_effort` high) is the default, so this matches most callers.
`--min-p 0.0` matters: llama.cpp's own default is 0.05.

llama-server cannot switch presets per thinking mode. Callers sending `reasoning_effort: "none"`
(OpenViking) should also send the non-thinking preset per request: temperature 0.7, top_p 0.80,
top_k 20, min_p 0.0, presence_penalty 1.5. Raise `presence_penalty` (0-2) only against endless
repetition; the card warns it can cause language mixing. Previous entry had no sampler flags
(llama.cpp defaults: temp 0.8, top_p 0.95, top_k 40, min_p 0.05).

## Default reasoning effort xhigh (2026-12-05)

`--reasoning-effort xhigh` makes xhigh the default (the template's own default is `high`; levels
are xhigh / high / low / off). Measured with `/apply-template` on llama-server v1.1.1 using the
qwen4 template: no field → xhigh; `reasoning_effort: "none"` → off; `"high"` → high, so a
per-request value wins. But `chat_template_kwargs: {"enable_thinking": false}` without
`reasoning_effort` now returns HTTP 500 (template raises "Conflicting thinking settings:
enable_thinking=false with reasoning_effort=xhigh"); such callers must send `reasoning_effort`
`"none"`/`"off"`. xhigh thinking length and latency are not measured yet. Revert: delete the flag.
