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
  --moe-cache-mib 3072 --moe-cache-cpu-share 0 -t 4 -c 32768 -np 1 -fa on`, `ttl: 1800`.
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
- No alias: `chat` stays `bonsai`. Callers must ask for `"model": "qwen4-35b"`.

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
- That `llamaCppLatest` builds with nixpkgs-unstable's `llama-cpp` recipe (the full flake could
  not be evaluated in the session: flake inputs were not downloadable; `nix-instantiate --parse`
  and a YAML parse of the generated llama-swap config passed).
- VRAM at `-c 32768` with a 3072 MiB cache, KV/SSM state size, decode/prefill speed, hit rate.
  The values are starting guesses: replace them with `moe-cache-tune.py`'s recommendation and a
  measured context ceiling.
- Vision (mmproj) is not configured.

## Rollback

Remove `llamaCppLatest`, the `serverLatest` macro, `qwen4Model`, the `qwen4-35b` model, its
`evict_costs` entry and the `qwen4` set. The GGUF can stay in `/var/lib/llm-models`.
