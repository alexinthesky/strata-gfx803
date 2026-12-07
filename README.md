# strata-gfx803: Strata on AMD Polaris (RX 470 / 480 / 570 / 580 / 590)

Run [Strata](https://github.com/Niko1221/Strata), the hot-expert MoE inference engine, on an **AMD Radeon RX 580 8 GB**:
a card that Ubuntu's ROCm 7.1 refuses and that Strata does not list. Tested with **Qwen 4 35B-A3B**.

Everything here was measured on one machine: Intel Core i5-6600 (4 cores), 16 GB DDR4-2133 (15.06 GiB usable RAM),
Sapphire Nitro+ RX 580 8 GB (GDDR5, PCIe 3.0 x16), Ubuntu 26.04, headless. Write-up:
[Qwen 4 35B on RX 580](https://vramcalculator.com/qwen-4-35b-rx-580-8gb/).

All figures below are medians of 3 fresh starts on the current patch, 256 new tokens, `--kv int8 --spec 2 --prefill 4096`,
`STRATA_ARENA_PIN_GIB=none`. Raw logs: `results/v2-bench/`.

## Headline: an officially supported quant, UD-IQ3_XXS, runs correctly

Qwen4-35B-A3B **UD-IQ3_XXS** (on Strata's supported Qwen 4 list), 64K window:

| | Strata (this port) |
|---|---|
| Decode, 1K prose prompt, engine alone (`--suffix-draft 0`) | **20.5 tok/s** (20.49 to 20.53) |
| Decode, 1K prose prompt, lookup drafting on | 21.1 tok/s |
| Decode, 1K / 8K code prompt, lookup drafting on | **27.1 / 21.7 tok/s** (8K spread: 17.7 to 24.1) |
| Prefill, 1K / 8K | 132 / 222 tok/s |
| Peak VRAM / RAM in use | 7,604 MiB / 14.94 of 15.06 GiB |

**Greedy tokens on the same file and prompt ids: 64 of 64 identical to llama.cpp** on a factual prompt. It needs
`STRATA_ARENA_PIN_GIB=none`: the 13.2 GiB arena is above the driver's 13.25 GiB pinned cap per process once Strata's own
buffers are added (`STRATA_ARENA_HOSTMALLOC=1` falls back to the same unregistered arena by itself). It uses almost all
of the RAM, so some runs swing with memory pressure (the 8K code spread above).

## Results (Qwen4-35B-A3B UD-Q2_K_XL, 64K window)

llama.cpp b12974 (Vulkan) on the same machine and file, `-c 65536 --n-cpu-moe 27 -fa on -ctk q8_0 -ctv q8_0 -ub 2048`,
3 fresh starts, fed the same prompt token ids.

| | Strata (this port) | llama.cpp |
|---|---|---|
| Decode, 1K prose prompt, engine alone (`--suffix-draft 0`) | **21.2 tok/s** | 11.9 tok/s |
| Decode, 1K prose prompt, lookup drafting on | **24.4 tok/s** (78 of 82 drafts accepted) | 11.9 tok/s |
| Decode, 8K prose prompt, engine alone / drafting on | **20.6 / 21.6 tok/s** | 13.9 tok/s |
| Decode, 1K / 8K code prompt, drafting on | **26.7 / 28.5 tok/s** | 13.7 / 12.2 tok/s |
| Prefill, 1K / 8K prose prompt | 132 / 215 tok/s | 86 / 182 tok/s |
| Prefill, 1K / 8K code prompt | 130 / 219 tok/s | 184 / 187 tok/s |
| Peak VRAM, 1K / 8K prompt (whole card, 13 MiB of it the idle base) | 7,568 / 7,569 MiB | 7,809 (1K prose) / 7,825 (1K code) / 7,842 (8K) MiB |
| Peak RAM in use (system-wide) | 14.24 GiB | not comparable (llama.cpp maps the file: page cache counts as available) |

llama.cpp's code figures are from 4 Dec 2026 (same binary, file and settings, 2,000-token warmup); its prose figures
were measured in the same session as Strata's (with a shorter 500-token warmup in `llama-prose.py`, which probably left some
mmap pages cold during 1K prose prefill at 86 tok/s and early 1K decode; the following 8K prose run warmed up to
198 to 205 tok/s over its first 2K tokens and 13.9 tok/s decode). "Engine alone" means no prompt-lookup drafting at all
(0 of 0 drafts); the model has no drafter of its own.

With a **128K window** (same file): decode 20.6 tok/s on 1K prose (engine alone) and 23.8 with drafting, 26.5 / 27.8
tok/s on 1K / 8K code prompts, prefill 129 / 218 tok/s on code (131 on 1K prose), expert cache 2,495 slots (3.01 GiB),
VRAM peak 7,569 MiB, RAM peak 14.24 GiB. On this machine llama.cpp reached 128K only with UD-IQ1_S; with Strata the
better Q2_K_XL holds a 128K window.

Correctness, same file and prompt token ids, greedy:
- factual prompt: **64 of 64 tokens identical to llama.cpp** from a clean single-pass build, with
  `STRATA_ARENA_PIN_GIB=none` (drafting on and off) and with `STRATA_ARENA_HOSTMALLOC=1` (UD-Q2_K_XL, and UD-IQ3_XXS
  through the fallback) (`results/v2-verification/`);
- 1K prose prompt: the first 23 tokens match llama.cpp at 64K and at 128K, then the wording goes a different, equally
  sensible way; 8K prose prompt: they part at token 5 (both continue the same list). Normal rounding divergence at
  about 2.7 bits per weight. Within the first 64 tokens on 1K prose, Strata's output is identical across starts and
  with drafting on or off; over the full 256 generated tokens, drafting on vs off diverges at token 68 (64K) and
  token 75 (128K), and at token 9 on 8K prose. With `--suffix-draft 0`, all four no-draft configurations are 256 of
  256 tokens identical across all three starts.

**Caveats, plainly:** gfx803 is not a Strata target, and UD-Q2_K_XL (used for the comparison table) is not on Strata's
supported list for Qwen 4 (UD-IQ3_XXS above is). This is a community port, not an official build. Prefill on Polaris is
GPU-compute bound (no matrix cores, no int8 dot instruction): with `STRATA_PREFILL_TIMING=1`, waiting for copies is 0.3%
of GPU time at 8K and 0.5% at 1K, while expert GEMMs and dequant take 44% and 68%
(`results/v2-verification/prefill-timing.txt`), so 1K code prompts are slower than llama.cpp. UD-IQ1_S does not run on
Strata on any GPU (no GPU kernels for IQ1_S / IQ2_XXS experts in this engine).

**A note on older figures.** The first version of this port was built with a CMake configure-order bug (upstream, reported in
[draft PR #8331](https://github.com/Niko1221/Strata/pull/8331)) that left Strata's Qwen 4 speed-ups (`STRATA_Q4_OPT`) off on a fresh build and on after a
reconfigure. Every figure published before 6 Dec 2026 came from a build with them off: prose decode was 17.4 tok/s
instead of 21.2, and the two builds gave different tokens. The current patch fixes it; the older logs are kept in
`results/` (top level, `iq3_xxs/`, `determinism/`) for the record.

## What it took

1. **A ROCm that accepts the card.** Ubuntu's ROCm 7.1 runtime refuses the card at agent creation ("deprecated doorbell
   type"). The runtime and rocBLAS from [Schaka/rocm-gfx803](https://github.com/Schaka/rocm-gfx803) (commit `8a28235`,
   read and built locally, stages `rocr-clr` and `rocblas` only) restore it on ROCm 10.1.
2. **Strata v0.2.28 built through its gfx906 (wave64) compat layer, retargeted to gfx803:**
   `patches/strata-v0.2.28-gfx803.patch`, 6 files, 49 lines added and 4 removed:
   - four missing CUDA-to-HIP aliases in `engine/include/strata/platform/hip_compat/strata_hip.h`;
   - nvcc's implicit `cuda_runtime.h` include reproduced for HIP units (`-include cuda_runtime.h` in `hip.cmake`), so
     `kv_fp8.hpp` sees `__forceinline__` and `strata_hip.h` defines `HIP_DISABLE_WARP_SYNC_BUILTINS` before
     `<hip/hip_runtime.h>` (Strata's 32-lane shuffle shims stay in use);
   - `engine/cmake/strata_geometry.cmake` checks `STRATA_HIP_GFX906` alongside `STRATA_ENABLE_CUDA` for
     `STRATA_Q4_OPT=1`, so a fresh configure matches a reconfigure;
   - gfx803 joins gfx900 on the existing fallback for `v_fma_mixlo_f16` in `engine/src/prefill/kernels.cu`;
   - opt-in `STRATA_ARENA_HOSTMALLOC=1` (ignored when `STRATA_ARENA_PIN_GIB=none` is set): the expert arena is allocated
     with `cudaHostAlloc` (`hipHostMalloc`). On gfx8 (40-bit GPU VA) a registered `mmap` range gets a different GPU
     address and copies from it crash in the runtime (`repro/regtest.hip`). If the driver refuses the allocation (about
     13.25 GiB per process on this box, `repro/hmlimit.hip`), the arena falls back to an unregistered mmap arena instead
     of the registered one that would crash (`results/fallback-test/`, `results/v2-verification/`).
3. **Run settings:** `--prefill 4096` (fewer expert re-streams per prompt) and `STRATA_ARENA_PIN_GIB=none` (works for any
   quant size; the recommended default and what every figure above used). `STRATA_ARENA_HOSTMALLOC=1` gives DMA copies
   at the same 8K prefill speed (217 to 219 tok/s), but decode on short prompts was slower in single runs (12.2 to 14.7
   tok/s against 21.9 to 22.5) because experts read over PCIe stall the host loop. Pass `--suffix-draft 0`
   (`SUFFIX_DRAFT=0` in `scripts/04-run.sh`) to switch prompt-lookup drafting off.

## Use it

```sh
scripts/01-build-rocm-gfx803.sh                          # Docker image with the gfx803 runtime + rocBLAS (hours)
MODELS=/path/to/models scripts/02-build-strata.sh        # Strata v0.2.28 + the patch, built for gfx803 in that image
# paths below are as seen inside the container: $MODELS is mounted at /models (read-only)
scripts/03-prepare-model.sh UD-Q2_K_XL /models/Qwen4-35B-A3B-UD-Q2_K_XL-00001-of-00002.gguf

# tokenize a prompt into /w/prompt.tokens inside the container (Strata takes token ids, not raw text)
docker exec strata803 python3 -c "import sys; sys.path.insert(0, '/w/strata/terminal/tools'); \
  from strata_tokenizer import Tokenizer; tk = Tokenizer.from_gguf('/w/q4/UD-Q2_K_XL/trunk40.gguf'); \
  open('/w/prompt.tokens', 'w').write(','.join(map(str, tk.encode('The capital of France is Paris. The capital of Italy is'))))"

scripts/04-run.sh UD-Q2_K_XL /models/Qwen4-35B-A3B-UD-Q2_K_XL-00002-of-00002.gguf /w/prompt.tokens   # 64K window
# the engine alone, without prompt-lookup drafting:
SUFFIX_DRAFT=0 scripts/04-run.sh UD-Q2_K_XL /models/Qwen4-35B-A3B-UD-Q2_K_XL-00002-of-00002.gguf /w/prompt.tokens
```

Host requirements: Linux with the in-kernel amdgpu driver (`/dev/kfd` present), Docker with its image store on a disk
with ~100 GB free, 16 GB RAM or more, PCIe ASPM off. See Schaka's README for the card-side notes (VRAM clock at spec).

## The OpenAI server

`strata generate` is not the only way in: the upstream server (`terminal/serve/server.py`)
runs on this card after two fixes - a `usage()` format-string SIGSEGV in the engine, and
`STRATA_ARENA_PIN_GIB=none` (the pinned arena crashes on gfx8).  Config, commands and the
measured numbers are in [docs/SERVE.md](docs/SERVE.md).

## Credits

- [Strata](https://github.com/Niko1221/Strata) by Niko1221 and contributors (MIT).
- gfx803 ROCm runtime and rocBLAS patches: [Schaka/rocm-gfx803](https://github.com/Schaka/rocm-gfx803).
- Model files: [unsloth/Qwen4-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF).
- Earlier attempt: minkiboo's draft [PR #2765](https://github.com/Niko1221/Strata/pull/2765) ran Strata's Qwen 3.6
  engine on an RX 580 in October 2026 (2K context; streamed expert batches hit GPU memory faults).

## License

- Scripts and repros (`scripts/`, `repro/`): MIT, see `LICENSE`.
- Results and documentation (`results/`, `docs/`, this README's text): CC BY 4.0, see `LICENSE-CC-BY-4.0.md`. Credit
  "VRAMCalculator.com" with a link to https://vramcalculator.com/.
- The patch (`patches/`) modifies Strata and stays under Strata's license.

Copyright (c) 2026 VRAMCalculator.com. See `NOTICE`.
