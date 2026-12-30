# llama.cpp (llama-swap + PrismML fork)

Implementation: [`modules/llama-cpp.nix`](../../modules/llama-cpp.nix)

## What it is

Turns the Bonsai-2 27B (ternary-quantized) model, validated in
`llm/` (formerly `~/bonsai-workspaces`), into a resident service. Puts
[llama-swap](https://github.com/mostlygeek/llama-swap) in front, which reads
the `"model"` field of a request and starts/switches the matching
`llama-server` as a child process (equivalent to `ollama serve`).

- Listens on `127.0.0.1:8888` (8080 is taken by Open WebUI). Not exposed to
  the tailnet or LAN. When it's time to expose it externally, add it to
  `modules/reverse-proxy.nix`'s `routes`. An OpenAI-compatible base URL can
  include a path, so this shouldn't have the subpath trouble Ollama had
  (unverified).
- API: OpenAI-compatible (`/v1/chat/completions`, `/v1/embeddings`,
  `/v1/models`). **Not Ollama-compatible.**
- Auto-starts (2026-09-23~). Background:
  [migration from ollama](../decisions/2026-09-23-ollama-to-llama-cpp.md).
- Units: `llama-cpp.service` (the router itself), `laya-setup.service` and
  `jeff-setup.service` (prepare `[laya]`'s / `[jeff-qwen3.5-0.8b]`'s venv and weights, oneshot).

Design decision records:

- [PrismML fork build method](../decisions/2026-09-21-llama-cpp-prism-build.md)
- [Why llama-swap (matrix) sits in front](../decisions/2026-09-22-llama-swap-matrix.md)
- [Why Laya is colocated in llama-swap](../decisions/2026-09-23-laya-in-llama-swap.md)
- [Jeff in llama-swap (measurements, why the wrapper is shaped this way)](../decisions/2026-10-03-jeff-in-llama-swap.md)
- [Migration from ollama](../decisions/2026-09-23-ollama-to-llama-cpp.md)

GPU/VRAM allocation and measurements are collected in
[GPU and VRAM budget](../gpu-vram-budget.md).

## Models

| ID (aliases) | contents | GPU | use |
|---|---|---|---|
| `ternary-bonsai-2.5-27b` | Ternary-Bonsai-2.5-27B PTQ1_0, 80K ctx, KV q4_0 | 3060 Ti | previous `chat` model (until 2026-12-04); kept for fallback |
| `ternary-bonsai-2.5-27b-vision` (`vision`) | same weights + mmproj (+600 MB), 8K ctx, KV q8_0 | 3060 Ti | image input |
| `ternary-bonsai-2-27b` | Ternary-Bonsai-2-27B PTQ1_0, 80K ctx, KV q4_0 (previous generation, no alias) | 3060 Ti | fallback; ids follow real model names, callers use the aliases (SEI-313) |
| `ternary-bonsai-2-27b-vision` | same weights + mmproj (+600 MB), 8K ctx, KV q8_0 (previous generation, no alias) | 3060 Ti | fallback |
| `embedding` | Qwen3-Embedding-4B Q4_K_M, 2560 dims | 1660 SUPER | OpenViking, Open WebUI's RAG |
| `laya` | Laya multilingual 322M (PyTorch, fp16) | 1660 SUPER | decision model for n8n's flow branching |
| `jeff-qwen3.5-0.8b` (`decision`, `jeff`) | Jeff v1.2 Qwen3.5 0.8B (PyTorch, text-only, fp16 weights / fp32 matmul) | 1660 SUPER | Jev-compatible decision model; alternative to `laya` (mutually exclusive in the matrix) |
| `lfm3-audio` | LFM3-Audio-2B Q4_K_M + audio mmproj (~1.2 GB, **upstream** llama-server v0.9.0 via macro `serverUpstream`) | 1660 SUPER | speech in/out incl. `/v1/realtime`; third alternative next to `laya`/`jeff` in the matrix (VRAM not yet measured together with `embedding`) |
| `d1-2b` | d1-2B Q4_K_M (LFM3 decision model, ~1.0 GiB, **upstream** llama-server v0.9.0 via `serverUpstream`, `-b/-ub 2048`) | 1660 SUPER | decision model via `POST /upstream/d1-2b/v1/systemone` (`noul`/`choice`/`score`); fourth alternative next to `laya`/`jeff`/`lfm3-audio`. Standalone measurement (embedding resident): +1382 MiB VRAM, ~170 ms GPU / ~850 ms CPU(4 threads), 28/30 on the 30 Jeff cases; not yet measured through llama-swap ([decision](../decisions/2026-11-11-d1-2b-in-llama-swap.md)) |
| `qwen-image` | Qwen-Image-2.1 (stable-diffusion.cpp `sd-server`), DiT Q4_K + Qwen3-VL-8B Q4_K_M + VAE bf16 | 3060 Ti | image generation / editing |
| `bonsai-image` (`image`) | Bonsai Image Ternary 4B (FLUX.2 Klein 4B, gemlite INT2; PyTorch + diffusers + Triton, own HTTP wrapper) | 3060 Ti | image generation; alternative to `qwen-image` (mutually exclusive in the matrix) |
| `z-image-turbo` (`image-photo`) | Z-Image Turbo (`sd-server`), DiT Q4_K + Qwen3-4B-Instruct-2507 Q4_K_M + FLUX ae VAE | 3060 Ti | photorealistic image generation (8 steps, cfg 1.0); alternative in the `image` set |
| `realvisxl` (`image-sdxl`) | RealVisXL V5.0 (SDXL fp16 checkpoint, `sd-server`) | 3060 Ti | photorealistic image generation (25 steps, cfg 5.0); alternative in the `image` set |
| `flux2-klein` (`image-edit`) | FLUX.2 klein 4B (`sd-server`), DiT Q4_0 + Qwen3-4B Q4_K_M + flux2 VAE | 3060 Ti | image generation + instruction editing via `/v1/images/edits` (4 steps, cfg 1.0); alternative in the `image` set |
| `moss-image` | MOSS-Image-SFT_clear (`sd-server`), self-converted DiT Q4_K + Qwen3.5-9B Q4_K_M + flux2 VAE (+ `tokenizer.json`) | 3060 Ti | anime image generation from natural-language prompts (30 steps, cfg 3.5); alternative in the `image` set |
| `minimax-h3` | MiniMax-H3 (`sd-server`), pruned FL2VA DiT Q4_K_M + Qwen3-VL-32B Q2_K_M + video VAE fp16 + audio VAE fp32 | 3060 Ti | video + stereo audio generation |
| `sensenova-loop-9b` | SenseNova-Loop-9B Q4_K_M (5.5 GiB, text only, 16K ctx, **SenseTime fork** llama-server via macro `serverSensenova`) | 3060 Ti | general generation / reasoning; evicts bonsai (own `sensenova` matrix set, evict cost 10) |
| `qwen4-35b` (`chat`) | Qwen4-35B-A3B Q4_K_M (MoE, ~3-3.8B active; **upstream** llama-server v1.1.1 via macro `serverLatest`), experts in host RAM (`-cmoe`) + GPU expert cache `--moe-cache-mib 3072`, 120K ctx (q8_0 KV, measured ceiling 7.7 GiB) | 3060 Ti | general generation; evicts bonsai (own `qwen4` matrix set, evict cost 40) ([decision](../decisions/2026-12-04-qwen4-35b-moe-cache.md)) |
| `muse-glimmer-30b` | Muse-Glimmer 1.5 30B UD-Q4_K_XL (Meta, dense, 15.7 GB; text only, no mmproj yet; **upstream** v1.1.1 via `serverLatest`), no `-ngl` (auto fit, layer count **not measured**), 8K ctx, ttl 600. 2026-12-20 test: 6.8 GB VRAM, 3.4 tok/s gen, 35 tok/s prompt | 3060 Ti | on-demand trial, no alias; evicts bonsai/qwen4 (own `muse` matrix set, evict cost 10) |

**Aliases** (`aliases:` in the llama-swap config) are role names for callers: they work in the
`"model"` field and in `/upstream/<alias>/...` (verified on llama-swap 249, 2026-10-03), resolve to the
same process as the real ID, and show up in `/v1/models` only under `meta.llamaswap.aliases`.
The matrix and `evict_costs` use the **real ID**. IDs and aliases must not contain `/`
(`/upstream/a/b/` is a 404). `laya`, `jeff-qwen3.5-0.8b`, `lfm3-audio` and `d1-2b` are alternatives (`|`) in every matrix
set: they do not fit the 1660 SUPER together.
`image` is the role name for `bonsai-image` (like `chat` for `ternary-bonsai-2.5-27b`); `qwen-image` has no alias,
so `"model": "image"` always means bonsai-image. The matrix set that is also called `image`
is a separate namespace and does not conflict (loaded and listed by llama-swap 249, 2026-10-10).
`image-photo` (`z-image-turbo`) and `image-sdxl` (`realvisxl`) follow the same pattern (added 2026-10-30);
`image-edit` (`flux2-klein`) too (added 2026-10-31).

The four `ternary-bonsai-*` entries, `qwen-image`, `bonsai-image`, `z-image-turbo`, `realvisxl`, `flux2-klein`, `minimax-h3`, `sensenova-loop-9b`, `qwen4-35b` and `muse-glimmer-30b` occupy
the same 3060 Ti so none of them coexist (the matrix swaps between them). The five image models
are alternatives (`|`) in the `image` set. Every other combination can be
loaded at the same time.

### Calling z-image-turbo / realvisxl

```
POST http://127.0.0.1:8888/v1/images/generations
{"model": "image-photo", "prompt": "...", "size": "1024x1024"}   # z-image-turbo
{"model": "image-sdxl",  "prompt": "...", "size": "1024x1024"}   # realvisxl
```

Weights live in `/var/lib/llm-models/Z-Image-Turbo/` (DiT Q4_K from `leejet/Z-Image-Turbo-GGUF`,
`ae.safetensors` from `Comfy-Org/z_image_turbo`, `Qwen3-4B-Instruct-2507-Q4_K_M.gguf` from
`unsloth/Qwen3-4B-Instruct-2507-GGUF`) and `/var/lib/llm-models/RealVisXL-V5.0/`
(`SG161222/RealVisXL_V5.0`, fp16 file). Both run `sd-server --offload-to-cpu` like `qwen-image`.

Measured 2026-10-30 with `sd-cli` (same flags as the llama-swap entries), 3060 Ti, 1024x1024, seed 1, cold
process each time: `z-image-turbo` 40 s (portrait) / 32 s (full body); `realvisxl` 44 s / 40 s. Weights in RAM:
6.2 GB / 6.6 GB. **Peak VRAM was not measured**; measure it before relying on either as resident.
Quality: `z-image-turbo` followed a two-handed instruction ("coffee cup in one hand, waving with the other")
correctly; `realvisxl` dropped the waving hand but rendered close-up faces and skin very well. Both
rendered the portrait prompt (the one also run on `bonsai-image` / `qwen-image`) photographically; nudity
was not tested on the new models.
Not yet checked through llama-swap (alias load, `/v1/images/generations` request shape): do that after the
first `switch`; the numbers above come from direct `sd-cli` runs.

### Calling flux2-klein

```
POST http://127.0.0.1:8888/v1/images/generations
{"model": "image-edit", "prompt": "...", "size": "640x960"}      # generation, like the others

POST http://127.0.0.1:8888/v1/images/edits                        # multipart/form-data
  model=image-edit, image=@reference.png, prompt="..."            # reference-guided re-render
```

Weights live in `/var/lib/llm-models/FLUX.2-klein-4B/`: `flux-2-klein-4b-Q4_0.gguf` from
`leejet/FLUX.2-klein-4B-GGUF`, `Qwen3-4B-Q4_K_M.gguf` from `unsloth/Qwen3-4B-GGUF`, and
`flux2-vae.safetensors` from the `vae` folder of `black-forest-labs/FLUX.2-klein-4B` (Apache-2.0).
Unlike `z-image-turbo` / `realvisxl` it runs **without** `--offload-to-cpu`.

Measured 2026-10-31 in a standalone prototype with the same flags as the llama-swap entry: total VRAM
4883 MiB, generation 7.6 s, edits about 11.5 s at 640x960. Checked through llama-swap after the
2026-10-31 switch: alias load and `/v1/images/edits` passthrough both work (generation 8.9 s
including load, edit 11.6 s; outputs byte-identical to the prototype). This is a different build from
`bonsai-image` (PrismML's ternary FLUX.2 Klein 4B via diffusers).

### Calling moss-image

```
POST http://127.0.0.1:8888/v1/images/generations
{"model": "moss-image", "prompt": "<natural-language sentence(s)>", "size": "1024x1024"}
```

MOSS-Image-SFT_clear is an anime fine-tune (easygoing0114) of OpenMOSS's MOSS-Image
(DiT 5B + Qwen3.5-9B encoder + flux2 VAE, Apache-2.0). It takes **natural-language prompts**, not
Danbooru tags, and has no alias. Weights live in `/var/lib/llm-models/MOSS-Image-SFT_clear/`
(`README.md` there has the sha256 of each file and how they were made): the DiT is **self-converted**
from the BF16 safetensors with `sd-cli -M convert --type q4_K` (nobody distributes a `_clear`
GGUF); the distributed `INT8_ConvRot_HQ` file does not load in sd.cpp (`invalid ComfyUI convrot
group size`, convrot_groupsize 1024 vs 256 accepted; Comfy-Org's own INT8 DiT loads). sd.cpp
needs `--tokenizer` with the official Qwen3.5 `tokenizer.json`.

Needs **sd.cpp master-1056** (MOSS-Image arrived in master-970); `sdCppRev` was bumped from
master-913 for it on 2026-11-09 (SEI-258). That bump affects every `sd-server` preset: after the
switch, regenerate once with `illustrious-xl` (and the other presets you use) to check for regressions.
Roll back by restoring master-913 and its hash (kept in a comment at `sdCppRev`) and dropping `moss-image`.

Measured 2026-11-09 with standalone `sd-cli` master-1056 (not through llama-swap yet), 3060 Ti alone,
1024x1024, 30 steps, cfg 3.5, euler, `--fa --offload-to-cpu`, 3 prompts: VRAM peak 4181-4897 MiB
(nvidia-smi, 0.5 s sampling), text encoder 3.8 s warm / 23 s cold, sampling 118-131 s (about 4 s/it),
123-156 s per image, RSS 8.3 GB. The SFT base with the same flags measured the same. Slower than the
30-60 s estimated in SEI-248. Not measured: line art, hand/finger failure rate over many images, speed
vs Illustrious XL.

## Caller-facing notes

Things the migration work and n8n side nailed down by measurement when
moving from the Ollama format to the OpenAI format:

- **The model name is the llama-swap model ID** (e.g. `qwen4-35b`; prefer the alias `chat` for the chat model, `ternary-bonsai-2.5-27b`), not an ollama tag.
- `options.temperature` -> top-level `temperature`.
- There is **no** equivalent of `options.num_ctx`. Context is fixed per
  preset at server startup (`chat` is 120K).
- `think` is not needed. The reasoning part always comes back separately as `reasoning_content`.
- **Structured-output traps**:
  - `{"type":"json_schema","schema":{...}}` -> returns HTTP 200 but the
    **schema is silently ignored** (measured: unrelated keys returned in 3/3 tries).
  - `{"type":"json_schema","json_schema":{"name":"x","schema":{...}}}` -> the
    correct shape (succeeded 3/3).
- **An empty `content` can still look like a success.** If `max_tokens` is
  entirely consumed by reasoning, `content = ""` still comes back with a 200.
  Callers must check for empty content themselves.

### Calling Laya

Laya's API is not OpenAI-shaped, so use `/upstream/:model_id` (passes any
path straight through to the upstream) instead of `/v1/*`:

```
POST http://127.0.0.1:8888/upstream/laya/decide
{"state": "...", "questions": {"route": {"type": "choice",
  "instructions": "...", "criteria": {"A": "...", "B": "..."}}}}
```

The keys of `criteria` come back as-is as the choice. Concurrent calls are
serialized to 1 on the llama-swap side (only one model lives on that GPU, and
running them in parallel wouldn't speed things up, only raise the VRAM peak).

Measured (2026-09-23, 1660 SUPER, fp16):

| | GPU | CPU |
|---|---|---|
| short input (median, 25 runs) | 71.06 ms | 111.69 ms |
| long input (median, 25 runs) | 195.09 ms | 448.35 ms |

5/5 correct on a Japanese 4-choice test. The one near-miss also had a low
confidence (0.15), so act-or-escalate is working as designed. Keeps serving
on CPU when CUDA is unavailable (a slower answer beats a dead branch).

### Calling Jeff

Since llama-swap v262 (pkgs.auto, 2026-12-20) decision models are also reachable the plain way:
`POST http://127.0.0.1:8888/v1/systemone` with `"model": "d1-2b"` or `"jeff-qwen3.5-0.8b"` (llama-swap rewrites
Jeff's to `jeff-latest`, `useModelName`), and `/v1/models` marks them with `architecture.output_modalities: ["decisions"]`
and `capabilities.decisions: true` (`capabilities.out` in the config; laya has no `/v1/systemone`, so it is not marked).
irori-agent's judge finds and calls them this way. The `/upstream/` calls below keep working.

Jeff's API is not OpenAI-shaped either; use `/upstream/`. The alias `decision` can be swapped to
another decision model later without touching callers (the request shape is still Jeff's own, and
differs from Laya's: endpoint `/v1/systemone`, `"model"` is required, `noul` instead of yes/no).

```
POST http://127.0.0.1:8888/upstream/decision/v1/systemone
{"model": "jeff-latest", "state": "...", "questions": {"route": {"type": "choice",
  "instructions": "...", "criteria": {"A": "...", "B": "..."}}}}
```

The response has `answers.<name>.probabilities`, `choice` and `confidence`. Put the unchanging
parts of a request first and the changing field last (Jeff reuses the prepared prefix); never use
bare numbers as `criteria` keys.

Measured through llama-swap (2026-10-03, 1660 SUPER, 30 Japanese cases): 26/30 correct (Laya's
log on the same cases: 19/30, model/config not pinned down), 114 ms median warm, ~7 s for the
first request after a swap. Results are identical to fp32-on-CPU (0 label flips, probabilities
within 0.0014). Details: [decision record](../decisions/2026-10-03-jeff-in-llama-swap.md).

Jeff has `ttl: 600` (2026-10-10): it is unloaded after 10 idle minutes, freeing ~1 GiB on the
1660 SUPER, and the next request pays the cold load (~7 s measured above). Laya has no `ttl`.
To keep Jeff resident again, remove the `ttl` line from its entry in `modules/llama-cpp.nix`.

### Calling qwen-image

```
POST http://127.0.0.1:8888/v1/images/generations
{"model": "qwen-image", "prompt": "...", "size": "1024x1024"}
```

Loading it evicts `bonsai` (and vice versa); the next `bonsai` request pays
bonsai's full reload. `ttl: 600` unloads it after 10 idle minutes, since it
holds ~9.4 GB of RSS while loaded. `sd-server` also exposes `/sdapi/v1/*`
(A1111-style) and its own web UI; reach those via `/upstream/qwen-image/...`.

Why `--offload-to-cpu`: despite the name it does not move compute to the
CPU. It sets the params backend to RAM, and the residency manager stages each
component into VRAM only for its own stage; the text encoder is explicitly
evicted when conditioning ends (`src/pipeline/image.cpp`,
`ConditionerRunnerEndOnExit`). Without it, the DiT stays resident and VAE
decode OOMs.

Measured 2026-09-25 (3060 Ti alone, sd.cpp master-913, euler 20 steps, cfg 6.0,
`--offload-to-cpu --fa` unless noted):

| run | VRAM peak | text enc. | sampling | VAE | total | max RSS |
|---|---|---|---|---|---|---|
| 1024², cold page cache | 5338 MiB | 24.0 s | 146.3 s | 12.0 s | 186 s | 9.35 GiB |
| 1024², warm | 5338 MiB | 10.9 s | 129.9 s | 10.5 s | 155 s | 9.40 GiB |
| 1024², `--backend te=cpu` | 5330 MiB | 38.2 s | 135.9 s | 10.7 s | 188 s | 9.38 GiB |
| 1024², no offload | 7368 MiB | 10.9 s | 128.6 s | OOM | failed | 5.50 GiB |
| 2048² | 7280 MiB | 4.0 s | 838.1 s (41.4 s/step) | OOM even tiled | failed | 8.72 GiB |

2048² is not usable as configured: sampling finishes, but VAE decode asks for
~10.8 GB even per tile and fails, after 14 minutes of work. Keep requests at
1024² until a smaller `--vae-tile-size` (or similar) is measured.

The peak is the DiT stage (4003 MiB weights + ~970 MiB compute buffer); VAE
decode first tries untiled (needs ~10.8 GB), fails, and retries tiled
automatically. Running the text encoder on the CPU saves no peak VRAM and is
slower, so it is not used.

### Calling bonsai-image

```
POST http://127.0.0.1:8888/v1/images/generations
{"model": "bonsai-image", "prompt": "...", "size": "1024x1024", "seed": 42}   # alias "image" is also registered (checked 2026-10-12: byte-identical output to the model id)
```

The answer is `{"data": [{"b64_json": "<PNG>", "seed": 42}]}` (always `b64_json`, never a URL).
`n` must be 1; `seed` is optional (random by default). **Any size is accepted** (each side 1..2560):
the wrapper generates at the size rounded up to a multiple of 16 and **centre-crops** the PNG to the
requested size, splitting the excess evenly (1920x1080 is generated as 1920x1088 and loses 4 px at the
top and 4 px at the bottom; an odd excess takes the extra pixel from the bottom/right). The caps apply to
the *generated* size: at most 2560 per side and 2560x1440 pixels in total (HTTP 400 otherwise). The
response item carries `"generated_size"` next to `"seed"`.
Steps (4) and guidance (1.0) are fixed: the sampler is distilled for exactly 4 steps.
The wrapper is `bonsaiImageServer` in `modules/llama-cpp.nix`; upstream's own FastAPI server only has
`/generate` behind a bearer token, so it is not used. Decision record and measurements:
[2026-10-10-bonsai-image-in-llama-swap.md](../decisions/2026-10-10-bonsai-image-in-llama-swap.md).

Loading it evicts `bonsai` (and `qwen-image`), and the next `bonsai` request pays bonsai's full reload.
`ttl: 600` unloads it after 10 idle minutes.

Measured 2026-10-10 on the 3060 Ti alone, 1024x1024, 4 steps:

| | |
|---|---|
| weights load (lazy, on the first request) | ~60 s |
| first image after a load (Triton compile, cold cache) | 113 s in total (load included), ~53 s of it compile |
| warm image | 9.5-9.7 s |
| torch peak | 6833 MiB (first image), 6447 MiB (warm) |
| `nvidia-smi` peak (incl. CUDA context) | 7812 MiB of 8192 |

** There is no VRAM headroom (~380 MiB), so nothing else may share the card and the size must not be
raised without measuring. ** Sizes up to 2560x1440 were measured on 2026-10-12 (table below). The Triton cache (`TRITON_CACHE_DIR`) lives under
`/var/lib/llm-models/bonsai-image/triton-cache` (9.4 MB after the first request).

#### Resolution ceiling (measured 2026-10-12, 3060 Ti alone, 4 steps, seed 42, VAE tiling on)

| size | result | warm time | torch peak | `nvidia-smi` peak |
|---|---|---|---|---|
| 1024x1024 | ok | 9.1 s | 6833 MiB | 7644 MiB |
| 1536x864 | ok | 11.9 s | 6454 MiB | 7662 MiB |
| 1792x1024 | ok | 17.3 s | 6456 MiB | 7706 MiB |
| 1920x1088 | ok (OOM in the VAE decode without tiling) | 20.1 s | 6457 MiB | 7678 MiB |
| 2048x1152 | ok | 74.4 s (first shape, Triton compile) | 6837 MiB | 7644 MiB |
| **2560x1440** | **ok, the ceiling** | 38.7 s | 6468 MiB | 7748 MiB |
| 3072x1728 | OOM in the transformer (attention RoPE) | - | 6938-7061 MiB | 7710-7822 MiB |
| 3840x2176, 3840x2160 (4K) | OOM in the transformer (MLP `gate_fn`) | - | 7136-7156 MiB | 7492-7520 MiB |

- **VAE tiling is switched on by the wrapper** (`pipe._vae.enable_tiling()` after `prewarm()`). Upstream's
  `generate_png(tiled_vae=...)` is a no-op (`del tiled_vae`). Output at 1024x1024 is byte-identical with
  and without tiling; from 1280x704 up the decode is tiled and the pixels differ slightly.
- Tiling only lowers the VAE decode peak. Beyond 2560x1440 the transformer activations (which grow with
  the token count) exceed 8 GiB, so **4K does not fit on the 3060 Ti with the current code**. Untried:
  `PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True`, chunked MLP/attention (needs patching upstream),
  or generating at 2560x1440 and upscaling.
- The real alignment is 16 px (VAE x8, 2x2 patch pack); upstream checks 32 (`diffusion_klein.py`,
  `% 32`). The wrapper re-execs that module with the check lowered to `ALIGN` (16; `assert`s that the
  line still exists, so a backend bump fails loudly). Verified 2026-10-12 (seed 42, tiling on): 1024x1008,
  1008x1008, 1920x1072 and 1936x1088 all produced PNGs of exactly the requested size, no exception and no
  visible stripes or edge artefacts (checked by eye on 1920x1072 and 1008x1008), with the same time and
  VRAM as their 32-aligned neighbours (1920x1072 19.6 s / 7678 MiB vs 1920x1088 19.4 s / 7770 MiB).
  1080 is not a multiple of 16, hence the crop above.
- The pixel cap (`MAX_PIXELS` = 2560*1440) is the measured pixel count; portrait 1440x2560 has the same
  token count and generated fine in a fresh process (113.3 s with the cold compile, 6841 MiB torch /
  7828 MiB `nvidia-smi` peak), **but see the fragmentation gotcha below**.
- Scripts and raw results: `~/src/bonsai-image-measure/` (`run.sh` waits for the models on the 3060 Ti to idle, unloads
  them, then runs a measure script; `results.json` per run directory).

Exercised end to end through llama-swap on 2026-10-12 (after `switch` of the 2560 ceiling; model id
`bonsai-image`, the alias `image` was not used): `POST /v1/images/generations` 2560x1440 seed 42 ->
HTTP 200, a 2560x1440 PNG and `"seed": 42`; `nvidia-smi` peak 7828 MiB of 8192 (a direct run showed
7748). 3072x1728 and 1920x1080 answered HTTP 400. The total time was not captured (an upper bound of
~3.5 min including the idle wait, weights load and Triton compile); the warm time is the 38.7 s above.
`bonsai` is evicted by this call and reloads on its next request.

** Gotcha (found 2026-10-12): a request of a *different shape* right after another one can OOM in the
long-lived wrapper. ** `1920x1080` (generated 1920x1088) followed by `1440x2560` through llama-swap
answered HTTP 500 `OutOfMemoryError: Tried to allocate 350 MiB ... 5.79 GiB allocated, 1.28 GiB reserved
by PyTorch but unallocated`. Direct runs reproduce it exactly (same numbers) and isolate the cause: the
wrapper never calls `torch.cuda.empty_cache()` between requests, so the caching allocator's blocks from
the first shape fragment the 8 GiB card for the second. Same two sizes in one process (seed 42, tiling
on):

| allocator / between requests | 1920x1088, then 1440x2560 |
|---|---|
| default, no `empty_cache()` (what the wrapper does) | **OOM** at the second (10.9 s) |
| default, `empty_cache()` between requests | ok, 39.3 s, 6476 MiB torch peak |
| `PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True`, no `empty_cache()` | ok, 38.6 s, 6802 MiB torch peak |

A fresh-process portrait alone is fine (above), so the ceiling itself is unchanged; it is the shape
change inside one process that fails. **Fix: the wrapper calls `torch.cuda.empty_cache()` after every
request (`release_cache()`, in a `finally`, so also after an OOM)** — the same condition under which all
the numbers above were measured. `expandable_segments:True` also worked but was only tried on one
sequence, so it was not adopted.

Verified through llama-swap after the `switch` (2026-10-12, one process, seed 42): `1920x1080` (100.3 s
cold) -> `1440x2560` 38.2 s -> `1024x1024` 8.9 s -> `2560x1440` 38.2 s -> `1080x1920` 20.4 s, all HTTP
200, PNG sizes exactly as requested, `nvidia-smi` peak 7524-7726 MiB.

Centre-crop checked end to end the same day (after the 16-px/crop `switch`, seed 42): `1920x1080` ->
HTTP 200, PNG exactly 1920x1080, `"generated_size": "1920x1088"`, 103.1 s cold (weights load + Triton
compile for the new shape), `nvidia-smi` peak 7524 MiB; `1920x1088` -> 20.0 s warm, 7532 MiB. Rows
4..1083 of the 1088 image equal the 1080 image (max difference 2/255, mean 0.006; offsets 3 and 5 differ
by a mean of ~5.4), i.e. exactly 4 px came off the top and 4 px off the bottom.

Measured through llama-swap on the running unit (2026-10-10, after `switch`): 93.7 s for the first
request (weights load + Triton compile, cold cache), 9.3 s warm. A resolution not seen before pays a
compile once (512x512: 14 s). Send `Content-Type: application/json`, or llama-swap answers
`no model id could be identified`.

The venv and weights come from `bonsai-image-setup.service` (like `jeff-setup`). Pins:
torch 2.11.0+cu128, gemlite **0.5.1.post1**, diffusers 0.38.0, transformers 5.8.1 (upstream's
`uv.lock`, except torch). To move gemlite to 0.6.x, `backend_gpu`'s `gl.W_q = ...` assignments have to
change first.

#### Editing: `POST /v1/images/edits`

Reference-image editing (added 2026-10-12). The reference is VAE-encoded and conditions the generation,
so the output is a regeneration that stays close to the reference, not a pixel edit.

```
POST http://127.0.0.1:8888/v1/images/edits          (multipart/form-data)
image=@ref.png  prompt=...  model=bonsai-image  size=1024x1024 (optional)  seed=42 (optional)  n=1
```

- `image` (or `image[]`; the first one wins) is the reference. Missing image, undecodable image or
  `n != 1` return HTTP 400.
- The response is the same as generations: `{"data": [{"b64_json", "seed", "generated_size"}]}`.
- llama-swap routes by the multipart `model` field and forwards the body unchanged (`useModelName` is not
  set for bonsai-image).
- The reference is decoded with PIL (EXIF transposed) and shrunk, keeping aspect, to at most
  1024*1024 px (`MAX_PIXELS_EDIT`) with both sides a multiple of 16. This does not depend on `size`.
  If `size` is omitted, the output is the resized reference size.
- Output size follows the generation rules: each side <= 2560, at most 2560x1440 px generated, sizes
  that are not multiples of 16 are generated rounded up and centre-cropped.
- Mechanism: the wrapper re-execs upstream `backend_gpu/diffusion_klein.py` with extra source rewrites,
  because upstream deleted the reference path. The reference is VAE-encoded, patchified, BN-normalised,
  packed and concatenated to the latent sequence with time-offset ids; the transformer output is sliced
  back to the output tokens. Each rewrite anchor is asserted to occur exactly once, so a backend rev bump
  fails loudly. Generations are unchanged: the same seed-1 request before and after is byte-identical.

Measured 2026-10-12 on the 3060 Ti alone, 4 steps, through the real wrapper (raw results:
`~/src/bonsai-image-measure/20261012-153150/results.json`, `montage.png`):

| request | HTTP | time | `nvidia-smi` peak |
|---|---|---|---|
| edit 1024x1024 (1024x1024 reference) | 200 | 18.5 s | 7372 MiB |
| edit 1440x810 (generated 1440x816) | 200 | 20.7 s | 7706 MiB |
| edit 1920x1080 (generated 1920x1088) | 200 | 32.1 s | 7772 MiB |
| edit 2560x1440 | 200 | 52.3 s | 7750 MiB |
| edit 1440x2560 | 200 | 52.2 s | 7750 MiB |
| edit 768x512 (3:2 reference, no `size`) | 200 | 15.4 s | 6326 MiB |
| first request after load (generations 1024, includes lazy load) | 200 | 75.0 s | not recorded |

A reference adds about 9 s at 1024x1024 (18.5 s edit vs 9.2 s plain generation).

Reference is honoured (1024x1024 reference, prompt "the same tabby cat wearing a red knitted hat,
sitting on a wooden table, photo", seed 2): mean absolute pixel difference between the edit and the
reference is 19.1, while a no-reference generation with the same prompt and seed differs from the
reference by 63.4. A 768x768 probe (5 images) gave 22.5 / 24.9 with a reference vs 70.5 / 48.1 without.

Limitations:

- HTTP 200 does not mean a usable picture. A 1:1 reference with a 9:16 output (1440x2560) produced a
  duplicated subject (two cats stacked under one hat). Keep the output aspect close to the reference,
  or omit `size`. From a 1:1 reference at 1440x810, 1920x1080 and 2560x1440 the subject shrinks and the
  scene is recomposed (still the same cat, hat added).
- Peak VRAM is 7.3-7.8 GiB of 8 GiB at every size measured, about 0.4 GiB headroom. Nothing above
  2560x1440 was tried.
- The downscale path for a reference larger than 1 megapixel was not exercised by a non-square image.
  The largest reference measured was exactly 1024x1024; the 3:2 one was 768x512.
- Edits are not pixel-exact: details such as tail position can change (seen in the 768x768 probe).
- One sample per condition, judged by eye.

Decision record: [2026-10-10-bonsai-image-in-llama-swap.md](../decisions/2026-10-10-bonsai-image-in-llama-swap.md#2026-10-12-reference-image-editing-v1imagesedits).

### Calling minimax-h3

Video is not on llama-swap's `/v1/*` routes (`/v1/vid_gen` is a 404). sd-server
only has an async job API, so the llama-swap command runs it behind a small
wrapper (`sdSyncWrapper` in `modules/llama-cpp.nix`) that adds one blocking
endpoint:

```
POST http://127.0.0.1:8888/upstream/minimax-h3/sync/vid_gen
{"prompt": "...", "width": 864, "height": 480, "video_frames": 56, "fps": 24}
-> (after the whole job, ~6-11 min) {"status": "completed", "result": {"b64_json": "...",
    "mime_type": "video/webm", "fps": 24, "frame_count": 56}}
```

Use this, not the raw async `POST /upstream/minimax-h3/sdcpp/v1/vid_gen`.
llama-swap only refuses to evict a model while one of its HTTP requests is in
flight (`internal/router/scheduler/fifo.go`, rule 5). The async API answers 202
at once, so the next `bonsai` request evicted sd-server and killed the job
(measured 2026-09-29: killed 13 s after submit). With the blocking call,
`bonsai` requests **queue for up to the job's length** instead — callers with a
short timeout (OpenViking's client, n8n) will see that as latency or a timeout.
Set the caller's HTTP timeout above the job length (the video itself takes
6-11 min).

Verified 2026-09-29 through llama-swap (22 frames, `MemoryHigh=40G`): the sync
call returned the WebM after 356 s; a `bonsai` request sent at t=150 s queued
and answered after 233 s (bonsai reload included) without interrupting the
job. `memory.events` high did not move; host MemAvailable bottomed at ~4.5 GB;
Minecraft's status response time and "Can't keep up" count were unchanged.

`upstream.ignorePaths` includes `^/sdcpp/v1/jobs/`, so polling a job never
loads the model. Without it, polling a vanished job reloaded minimax-h3 every
5 s and kept evicting bonsai (2026-09-29).

The wrapper also exits when sd-server logs `failed to initialize CUDA`: that
happened once right after a service restart, and sd-server then silently ran
on the CPU, which looks like a hang (22 W, no progress).

The result is a base64 WebM with the audio track included. Server defaults
(`GET /sdcpp/v1/capabilities`) are 512x512, 1 frame, fps 16 — always pass the
shape. Weights live in `models/MiniMax-H3/` (downloaded by hand from
`leejet/MiniMax-H3-GGUF` and `Comfy-Org/MiniMax-H3`, ~29 GB); while loaded
sd-server holds all 29,031 MB of params in RAM and 0 MB in VRAM until a job runs.
Like qwen-image it evicts `bonsai`, and `ttl: 600` unloads it when idle.

Measured 2026-09-28 with `sd-cli -M vid_gen` (3060 Ti alone, sd.cpp
master-913, 864x480, 56 frames = 2.3 s @ 24 fps, cfg 1.0,
`--offload-to-cpu --diffusion-fa --rng cpu`):

| stage | time |
|---|---|
| text encoder (Qwen3-VL-32B Q2_K_M) | 76.1 s |
| sampling | 496.7 s |
| video VAE decode | 68.4 s |
| audio VAE decode | 3.4 s |
| **total** | **644.8 s** |

The same shape through sd-server's `/sdcpp/v1/vid_gen` (weights already
loaded): 637 s from submit to `completed`, VRAM peak 7320 MiB.

VRAM peak 7322 MiB of 8192, max RSS 29.2 GB. Only ~800 MiB of VRAM headroom
is left, so larger shapes (resolution / frame count) are unmeasured and
likely OOM at VAE decode. The RSS is why nothing large can share the host
with it: with bonsai loaded only ~14 GB of RAM was free.

Trap met while measuring: without `CUDA_DEVICE_ORDER=PCI_BUS_ID`,
`CUDA_VISIBLE_DEVICES=1` selects the **1660 SUPER** (CUDA's default is
fastest-first). The service sets it, so this only bites manual runs. The same
job on the 1660 SUPER took 4908 s (VAE decode 545 s).

## Where models live

`/var/lib/llm-models` (`rpool/var/lib/llm-models`, NVMe; ~67 GiB as of 2026-10-03),
declared in `disko/default.nix` and referenced as `modelsDir` in `modules/llama-cpp.nix`.
Moved from `~/bonsai-workspaces/models` (`dpool/home`, HDD mirror). The same
dataset also holds Laya's and Jeff's regenerable state (`laya/`, `jeff/`: venvs,
HF cache, checkpoint; moved 2026-10-03), which keeps venvs off the HDD and out of
the git tree. Venvs are not relocatable, so they are rebuilt by `laya-setup` /
`jeff-setup` rather than moved.

1. **Load time.** llama-swap reloads a model from disk on every switch. The HDD
   mirror measured ~176-220 MB/s sequential read (`zpool iostat` during the
   copy), i.e. ~5 min for 64 GiB; NVMe cuts that to seconds.
2. **No redundancy needed.** GGUFs are re-downloadable, so the single-SSD
   `rpool` is acceptable.
3. **No snapshots/replication.** `recordsize=1M` / `compression=off` /
   `auto-snapshot=false`, same as the retired `var/lib/ollama` dataset.
4. Runs as `User=seita`, so no DynamicUser `/var/lib/private` problem; the
   directory is owned by `seita:users`.

The dataset was created by hand before the switch (CLAUDE.md, disko section):
`zfs create -o mountpoint=legacy -o recordsize=1M -o compression=off
-o com.sun:auto-snapshot=false rpool/var/lib/llm-models`, then `rsync`.
`llm/scripts/_config.sh` and the `llm/` devShell default `BONSAI_MODEL_DIR` to it.

Fetching models is not declarative (putting tens of GiB in the nix store isn't an
option). Done manually via `llm/scripts/download-model.sh` (defaults to `/var/lib/llm-models`).

## Using it interactively

The package is not in `environment.systemPackages` — it ships a binary named
`llama`, generic enough to collide on PATH. Interactively, use the
`llm/` flake instead:

```sh
cd ~/.dotfiles/seita-nixos-baremetal/llm && nix develop        # llama-cli / llama-bench etc.
nix run ~/.dotfiles/seita-nixos-baremetal/llm#bench -- ...
```

Operational procedures: [runbooks/llama-cpp.md](../runbooks/llama-cpp.md).

## orfree/auto: OpenRouter free first, local fallback (2026-11-15)

`orfree/auto` is a llama-swap **peer** (`peers:` in `modules/llama-cpp.nix`) pointing at
`modules/orfree-shim.nix` (`127.0.0.1:8795`, `services.orfreeShim.enable`, default off).
The shim tries the models in `services.orfreeShim.models` on OpenRouter and, on any
non-2xx / timeout / `{"error"}` body before the first byte reaches the client, replays the
request to `llama-swap :8888` with `model=chat` (the role alias, so swapping the model behind `chat` needs no shim change). Reason: llama-swap has no response-based
fallback. Response headers `X-Route: openrouter|local` and `X-Route-Model`; one journal line
per request (`journalctl -u orfree-shim`). A 429 sets a cooldown (Retry-After, or until
00:00 UTC if the body mentions the daily cap; 401/402/403: 5 min).
Only `/v1/chat/completions` and `/v1/models` (`auto`, `overflow`).
Privacy policy (owner, 2026-11-15, SEI-279): only credentials must stay on the host. Any body
matching `SECRET_RE` in `shim.py` (OpenRouter/OpenAI/Anthropic keys, GitHub tokens, AWS key ids,
private-key blocks, age keys, Tailscale keys, Bearer headers, `api_key|token|secret|password = …`)
is served locally in every mode. Regex screen, not DLP. Earlier policy was "keep health/n8n data
on local models".

`orfree/overflow` (SEI-279): local first. OpenRouter only while `ORFREE_BUSY_MODEL` (default
`qwen4-35b`, the real model behind `chat`) is not `ready` in `/running` or a slot in
`/upstream/ternary-bonsai-2.5-27b/slots` is `is_processing` (slots is only queried when loaded, so the check never
triggers a load). OpenRouter header timeout 120 s on this path (`ORFREE_OVERFLOW_HEADER_TIMEOUT`;
30 s elsewhere) because callers are non-stream extraction.
Routing reason: every response carries `X-Route-Reason` (also visible in llama-swap's Capture view)
and the journal line ends `reason=…`: space-separated steps, e.g. `overflow bonsai-busy
nemotron-3-ultra-550b-a55b:free:429 glm-5.3:free:ok` or `auto secret-in-body local`.
Step words: `auto|overflow`, `bonsai-idle|bonsai-busy|bonsai-not-loaded|busy-check-failed`,
`secret-in-body`, `no-key`, `<model>:ok|<status>|cooldown|timeout|conn-error|error-body`, `local`.
Caller: OpenViking `vlm` ([openviking.md](openviking.md)).
The default list (2026-12-16: nemotron-3-ultra, glm-5.3, flint-v1.1; gemma-4-31b-it was removed upstream) ends with `openrouter/free` (OpenRouter's random, capability-filtered free router), tried only after the pinned `:free` picks fail.
**Dynamic chain** (`services.orfreeShim.auto`, default true, 2026-12-16): the shim reads OpenRouter
`GET /v1/models` at start and every 6 h and builds the chain itself: `:free` ids with text in/out, `tools` in
`supported_parameters`, `context_length >= minContext` (128000), not expiring within 24 h, and not matching
`ORFREE_EXCLUDE` (embed/rerank/decider/toolcall/span-/lfm-/guard/safety). Order: entries of `models` that still
exist upstream first (pins), then the rest ranked by the price of the paid sibling (same id without `:free`, prompt+completion, dearer first; models without a paid sibling last), then `created` newest first, then id, at most `maxChain` (4), then
`openrouter/free`, then local. A failed or empty refresh keeps the previous chain (the static `models` list
until the first success); a change is logged as `orfree: chain [...] -> [...]`. Price is only a quality proxy; put preferred models in `models`.
**Modalities** (2026-12-16): the shim scans `messages[].content` parts: `image_url` -> image, `input_audio` -> audio,
`file` -> file, `video_url` -> video. For such a request the dynamic chain is filtered to `:free` models whose
`architecture.input_modalities` contain every needed modality (same ranking and other filters; pins that lack it are
skipped), then `openrouter/free` (capability-filtered by OpenRouter). Local fallback: image-only requests go to the
`vision` alias (`localVisionModel`); audio/file/video have no local model, so the shim answers 502 with the route
trail instead of sending them to the text-only `chat`. `orfree/overflow` skips the busy check for media and tries
OpenRouter first. Credential-bearing media bodies stay local (image) or get the 502 (others), never OpenRouter.
Route trail shows `need-image` etc. The chain for media is empty until the first successful `/models` fetch
(then only `openrouter/free`). Static mode (`auto = false`) uses `openrouter/free` only for media.
Self-check: `python3 modules/orfree-shim/test_shim.py`.

## SenseNova-Loop-9B and the third backend (SEI-286, 2026-11-19)

- **Backend `llamaCppSensenova`** (`modules/llama-cpp.nix`, macro `serverSensenova`): SenseTime's
  fork `OpenSenseNova/llama.cpp` at the orphan commit `24ea7bb78410e0f0f7bbb362e37c60cd9ecfc761`
  (not in the fork's master; it is the only revision measured to load the model, SEI-284). Built
  like `llamaCppUpstream` (CUDA archs 75;86) but **without the WebUI**: the fork moved it to
  `ui/apps/chat`, which nixpkgs' npm hook and `preConfigure` don't expect, so those are removed
  and `-DLLAMA_USE_PREBUILT_UI=OFF` is set. No `/` web page on this model's port.
- **Model `sensenova-loop-9b`**: `/var/lib/llm-models/SenseNova-Loop-9B-GGUF/SenseNova-Loop-9B-Q4_K_M.gguf`
  (sha256 `5528b06c...eeed`, 5,818,631,072 bytes), `-ngl 99 -c 16384`, ttl 600, no mmproj yet.
- **Measured** (SEI-284, RTX 3060 Ti, BF16 KV): ctx 4096 = 6011 MiB, ctx 16384 = 6695 MiB, decode
  12.8 tok/s in both; KV ~57 KiB/token. Do not raise `-c` without re-measuring.
- **Matrix**: GPU 1 (3060 Ti) like bonsai, so it evicts bonsai and vice versa. Set `sensenova`
  = `sensenova-loop-9b & embedding & (laya | jeff | lfm3-audio | d1-2b)`; evict cost 10.
- Rollback: remove the backend, macro, model, `evict_costs` entry and set; the GGUF can stay.

## Qwen4-35B-A3B and the MoE expert cache (2026-12-04)

Background and the full list of what is not verified:
[decision record](../decisions/2026-12-04-qwen4-35b-moe-cache.md).

- **Backend `llamaCppLatest`** (macro `serverLatest`): upstream ggml-org/llama.cpp **v1.1.1**,
  built like `llamaCppSensenova` (no WebUI). Needed for arch `qwen4exp` and `--moe-cache-mib`.
- **Only the used experts take VRAM**: `-cmoe` keeps every routed expert in host RAM (mmap'd),
  `--moe-cache-mib` keeps the hottest ones on the 3060 Ti and uploads only misses (decode only;
  prefill uploads what it uses). The ~20B per-layer embeddings are read lazily from disk
  (`--lazy-mode auto`, default). Q4_K_M GGUF: 36,007,915,136 bytes (33.5 GiB, single file; checked 2026-12-04).
  Load-time prefetch is patched off in `llamaCppLatest`, so host RAM holds only the experts that
  have been routed to (demand paging; first use of an expert is a disk read). Still unmeasured:
  resident size, cgroup memory and ARC double-caching (ARC + page cache) under real load.
- **Download** (Q4_K_M, single file, name checked against the repo file list 2026-12-04):

  ```sh
  mkdir -p /var/lib/llm-models/Qwen4-35B-A3B-GGUF && cd /var/lib/llm-models/Qwen4-35B-A3B-GGUF
  curl -fL -C - --retry 5 -o Qwen4-35B-A3B-Q4_K_M.gguf \
    "https://huggingface.co/ggml-org/Qwen4-35B-A3B-GGUF/resolve/main/Qwen4-35B-A3B-Q4_K_M.gguf?download=true"
  ```

- **Tuning** (needs the 3060 Ti free, so `bonsai` must be unloaded through the idle-gated
  procedure in CLAUDE.md, not a blind unload). `moe-cache-tune.py` is in the llama.cpp v1.1.1
  source tree (`scripts/`); pass the same arguments as the llama-swap entry:

  ```sh
  CUDA_VISIBLE_DEVICES=1 python3 scripts/moe-cache-tune.py -- \
    <llamaCppLatest>/bin/llama-server -m /var/lib/llm-models/Qwen4-35B-A3B-GGUF/Qwen4-35B-A3B-Q4_K_M.gguf \
    --jinja -np 1 -ngl all -fa on -cmoe -t 4 -c 122880 -ctk q8_0 -ctv q8_0
  ```

  Put the recommended `--moe-cache-mib` / `--moe-cache-cpu-share` into `modules/llama-cpp.nix`,
  then measure VRAM (`nvidia-smi`) and raise or lower `-c` from that measurement; record the
  numbers here and in [gpu-vram-budget.md](../gpu-vram-budget.md).
- **Calling**: call it by its id; the alias `chat` moved back to `ternary-bonsai-2.5-27b` on 2026-12-23 (it was on this model 2026-12-04..12-23). No ttl.
  It is a thinking model: send `reasoning_effort: "none"` (or `chat_template_kwargs.enable_thinking=false`)
  for direct answers, or give `max_tokens` room for the reasoning (256 tokens returned empty `content`).
  Requests for `vision` (bonsai 2.5 + mmproj, same 3060 Ti) evict it, and the next `chat` request
  reloads it (first request after a load is several times slower while experts page in).
- **Known issue**: no MTP draft (llama.cpp #33673, depth ≥ 2 crashes on CUDA).
