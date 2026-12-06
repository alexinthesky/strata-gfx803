# strata-gfx803: Strata on AMD Polaris (RX 470 / 480 / 570 / 580 / 590)

Run [Strata](https://github.com/Niko1221/Strata), the hot-expert MoE inference engine, on an **AMD Radeon RX 580 8 GB**:
a card that Ubuntu's ROCm 7.1 refuses and that Strata does not list. Tested with **Qwen 4 35B-A3B** on a 150 USD desktop.

Everything here was measured on one machine: Intel Core i5-6600 (4 cores), 16 GB DDR4-2133 (15.06 GiB usable RAM),
Sapphire Nitro+ RX 580 8 GB (GDDR5, PCIe 3.0 x16), Ubuntu 26.04. Write-up:
[Qwen 4 35B on RX 580](https://vramcalculator.com/qwen-4-35b-rx-580-8gb/).

## Headline: an officially supported quant, UD-IQ3_XXS, runs correctly

Qwen4-35B-A3B **UD-IQ3_XXS** (on Strata's supported Qwen 4 list), 64K window, int8 KV:
- **Pure engine decode, 1K prose, no drafting** (`--suffix-draft 0`, 0/0 drafts, single run with `STRATA_Q4_OPT=1` fixed
  in v2 of the patch): **19.8 tok/s** (earlier single-run v1 build with `STRATA_Q4_OPT` off: 17.3 tok/s, 2.4% drafts).
- **1K / 8K code prompts** (medians of 3 fresh starts in `results/iq3_xxs/iq3b.txt`): decode 14.5 / 20.1 tok/s, prefill
  127 / 218 tok/s (single-run recheck with `STRATA_Q4_OPT=1`: 27.3 / 20.9 tok/s, prefill 131 / 222 tok/s).
- **Greedy tokens on the same file and prompt ids: 64 of 64 identical to llama.cpp.**

It needs `STRATA_ARENA_PIN_GIB=none` (the 13.2 GiB arena is above the driver's 13.25 GiB pinned cap per process once
Strata's own buffers are added; `STRATA_ARENA_HOSTMALLOC=1` falls back automatically to the same unregistered mmap arena)
and uses **14.96 of 15.06 GiB** usable RAM (`15,317 MiB`), so runs vary with memory pressure (code decode 14 to 22 tok/s
across starts). Files: `results/iq3_xxs/` and `results/v2-verification/`.

## Results (Qwen4-35B-A3B UD-Q2_K_XL, 64K window, int8 KV)

| Metric | Strata (this port) | llama.cpp b12974 Vulkan, same machine and file |
|---|---|---|
| Decode, 1K prose, pure engine (`--suffix-draft 0`, 0/0 drafts, single run, v2 patch) | **21.0 tok/s** (v1 single run, `Q4_OPT` off: 17.4 tok/s) | not run on prose (13.7 tok/s on 1K code, no drafting) |
| Decode, 1K / 8K code prompt (Strata lookup drafting; medians of 3 fresh starts) | **27.4 / 28.3 tok/s** (v2 single run: 27.2 / 27.8) | 13.7 / 12.2 tok/s (no drafting) |
| Prefill, 8K prompt (medians of 3 fresh starts) | **219 tok/s** (v2 single run: 220) | 187 tok/s |
| Prefill, 1K prompt (medians of 3 fresh starts) | 130 tok/s (v2 single run: 130) | 184 tok/s |
| Peak VRAM (1K / 8K prompts) | 7,788 MiB (v2 recheck: 7,842 MiB) | 7,825 / 7,842 MiB headless (7,938 MiB median, 8,036 MiB peak at 32K) |
| Peak RAM in use | 14.35 GiB (`14,699 MiB`) | 14.29 GiB VmHWM (`14,634 MiB`) + swap |

With a **128K window** (same file, single runs in `results/q2_128k.txt`, v1 build): decode 16.1 tok/s on prose
(2.4% drafts accepted), 25.4 / 27.4 tok/s on 1K / 8K code prompts, prefill 135 / 219 tok/s, expert cache 2,494 slots
(3.01 GiB), VRAM peak 7,814 MiB, RAM peak 14.43 GiB (`14,777 MiB`). On this machine llama.cpp reached 128K only with
UD-IQ1_S; with Strata the better Q2_K_XL holds a 128K window.

Correctness: on the same file and prompt token ids, greedy, Strata's first 64 tokens are **64 of 64 identical to
llama.cpp** on a factual prompt across `STRATA_ARENA_PIN_GIB=none`, `STRATA_ARENA_PIN_GIB=none` with `--suffix-draft 0`
(0/0 drafts), and `STRATA_ARENA_HOSTMALLOC=1` (on both UD-Q2_K_XL and UD-IQ3_XXS through the fallback). On a 1K prose
prompt they match for 23 tokens, then diverge into a different, equally sensible wording (normal rounding divergence at
~2.7 bits per weight). Raw logs and verification outputs are in `results/` and `results/v2-verification/`.

Build reproducibility note: v1 of the patch hit an upstream CMake configure-order bug where `STRATA_Q4_OPT` was OFF on a
fresh single-pass configure (`strata-verify`) and silently turned ON after a reconfigure (`strata`), causing the fresh
build to pad every non-suffix decode round to `T=2` with a dummy token `0` (slower prose decode and token-5 divergence on
the factual prompt; historical logs in `results/determinism/`). The current patch fixes `engine/cmake/strata_geometry.cmake`
so `STRATA_Q4_OPT=1` is defined on the first configure, removing the dummy-token tax and restoring a clean 64/64 match
from a single-pass build (`results/v2-verification/bench-v2-summary.txt`).

**Caveats, plainly:** gfx803 is not a Strata target, and UD-Q2_K_XL (used for the comparison table) is not on Strata's
supported list for Qwen 4 (UD-IQ3_XXS above is). This is a community port, not an official build. Prefill on Polaris is
GPU-compute bound (no matrix cores, no int8 dot instruction): direct `STRATA_PREFILL_TIMING=1` runs show `wait copy` is
only 0.3% of GPU time at 8K and 0.5% at 1K, while expert GEMMs and dequant take 44% at 8K and 68% at 1K
(`results/v2-verification/prefill-timing.txt`), so short prompts are slower than llama.cpp. UD-IQ1_S does not run on
Strata on any GPU (no GPU kernels for IQ1_S / IQ2_XXS experts in this engine).

## What it took

1. **A ROCm that accepts the card.** Ubuntu's ROCm 7.1 runtime refuses the card at agent creation ("deprecated doorbell
   type"). The runtime and rocBLAS from [Schaka/rocm-gfx803](https://github.com/Schaka/rocm-gfx803) (commit `8a28235`,
   read and built locally, stages `rocr-clr` and `rocblas` only) restore it on ROCm 10.1.
2. **Strata v0.2.28 built through its gfx906 (wave64) compat layer, retargeted to gfx803:**
   `patches/strata-v0.2.28-gfx803.patch`, 6 files, 49 lines added and 4 removed (clean single-pass build and token
   verification in `results/v2-verification/bench-v2-summary.txt`, historical v1 check in `results/clean-build-check.txt`):
   - four missing CUDA-to-HIP aliases in `engine/include/strata/platform/hip_compat/strata_hip.h`;
   - nvcc's implicit `cuda_runtime.h` include reproduced for HIP units (`-include cuda_runtime.h` in `hip.cmake`) so
     headers like `kv_fp8.hpp` see `__forceinline__` and `strata_hip.h` defines `HIP_DISABLE_WARP_SYNC_BUILTINS` before
     `<hip/hip_runtime.h>`;
   - `engine/cmake/strata_geometry.cmake` checks `STRATA_HIP_GFX906` alongside `STRATA_ENABLE_CUDA` for `STRATA_Q4_OPT=1`
     so a fresh configure matches a reconfigure;
   - gfx803 joins gfx900 on the existing fallback for `v_fma_mixlo_f16` in `engine/src/prefill/kernels.cu`;
   - opt-in `STRATA_ARENA_HOSTMALLOC=1` (when `STRATA_ARENA_PIN_GIB=none` is not set): the expert arena is allocated with
     `cudaHostAlloc` (`hipHostMalloc`). On gfx8 (40-bit GPU VA) a registered `mmap` range gets a different GPU address
     and copies from it crash in the runtime (`repro/regtest.hip`). If the driver refuses the allocation (about 13.25 GiB
     per process on this box, `repro/hmlimit.hip`), the arena falls back to an unregistered mmap arena instead of the
     registered one that would crash (`results/fallback-test/`, `results/v2-verification/`).
3. **Run settings:** `--prefill 4096` (fewer expert re-streams per prompt: 8K prefill 85 -> 219 tok/s), and
   `STRATA_ARENA_PIN_GIB=none` (works for any quant size; recommended default). `STRATA_ARENA_HOSTMALLOC=1` gives DMA
   copies at the same 8K prefill speed (`217-219 tok/s`), but on this card decode with `HOSTMALLOC=1` is slower on short
   prompts (`12.2-14.7 tok/s` vs `21.9-22.5 tok/s` for `PIN_GIB=none`) because PCIe expert reads stall the host loop.
   Pass `--suffix-draft 0` (`SUFFIX_DRAFT=0` in `scripts/04-run.sh`) to disable prompt-lookup drafting for pure
   1-token-per-round decode.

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
# pure engine decode without prompt-lookup drafting:
SUFFIX_DRAFT=0 scripts/04-run.sh UD-Q2_K_XL /models/Qwen4-35B-A3B-UD-Q2_K_XL-00002-of-00002.gguf /w/prompt.tokens
```

Host requirements: Linux with the in-kernel amdgpu driver (`/dev/kfd` present), Docker with its image store on a disk
with ~100 GB free, 16 GB RAM or more, PCIe ASPM off. See Schaka's README for the card-side notes (VRAM clock at spec).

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
