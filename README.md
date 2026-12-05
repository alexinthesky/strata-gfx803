# strata-gfx803: Strata on AMD Polaris (RX 470 / 480 / 570 / 580 / 590)

Run [Strata](https://github.com/Niko1221/Strata), the hot-expert MoE inference engine, on an **AMD Radeon RX 580 8 GB**:
a card that Ubuntu's ROCm 7.1 refuses and that Strata does not list. Tested with **Qwen 4 35B-A3B** on a 150 USD desktop.

Everything here was measured on one machine: Intel Core i5-6600 (4 cores), 16 GB DDR4-2133, Sapphire Nitro+ RX 580 8 GB
(GDDR5, PCIe 3.0 x16), Ubuntu 26.04. Write-up: [Qwen 4 35B on RX 580](https://vramcalculator.com/qwen-4-35b-rx-580-8gb/).

## Headline: an officially supported quant, UD-IQ3_XXS, runs correctly

Qwen4-35B-A3B **UD-IQ3_XXS** (on Strata's supported Qwen 4 list), 64K window, int8 KV, medians of 3 fresh starts:
decode **17.3 tok/s on prose** (engine alone, 2.4% drafts accepted), 14.5 / 20.1 tok/s on 1K / 8K code prompts, prefill
127 / 218 tok/s. **Greedy tokens on the same file and prompt ids: 64 of 64 identical to llama.cpp.** It needs
`STRATA_ARENA_PIN_GIB=none` (the 13.2 GiB arena is above the driver's 13.25 GiB pinned cap per process once Strata's
own buffers are added) and uses 15.3 of 15.4 GB of RAM, so runs vary with memory pressure (code decode 14 to 22 tok/s
across starts). Files: `results/iq3_xxs/`.

## Results (Qwen4-35B-A3B UD-Q2_K_XL, 64K window, int8 KV, medians of 3 fresh starts)

| | Strata (this port) | llama.cpp b12974 Vulkan, same machine and file |
|---|---|---|
| Decode, prose prompt (engine alone, 0.8% drafts accepted) | **17.4 tok/s** | 13.7 tok/s |
| Decode, 1K / 8K code prompt (Strata's lookup drafting) | **27.4 / 28.3 tok/s** | 13.7 / 12.2 tok/s |
| Prefill, 8K prompt | **219 tok/s** | 187 tok/s |
| Prefill, 1K prompt | 130 tok/s | 184 tok/s |
| Peak VRAM / RAM in use | 7,788 MiB / 14.7 GB | 8,036 MiB |

With a **128K window** (same file, single runs): decode 16.1 tok/s on prose (engine alone), 25.4 / 27.4 tok/s on 1K / 8K
code prompts, prefill 135 / 219 tok/s, expert cache 2,494 slots (3.01 GiB), VRAM peak 7,814 MiB. On this machine llama.cpp
reached 128K only with UD-IQ1_S; with Strata the better Q2_K_XL holds a 128K window.

Correctness: on the same file and prompt token ids, greedy, Strata's first 64 tokens are identical to llama.cpp's on a
factual prompt; on a prose prompt they match for 23 tokens, then diverge into a different, equally sensible wording
(normal rounding divergence at ~2.7 bits per weight). Raw logs and the comparison are in `results/`.

Strata drafts tokens and checks the guesses in batches, and it picks the batch sizes at run time. Batched checks round
slightly differently from one token at a time, so with drafting on the exact tokens are not reproducible from build to
build: a clean rebuild from the patch alone matched llama.cpp's 64 tokens with `STRATA_ARENA_HOSTMALLOC=1`, but with
`STRATA_ARENA_PIN_GIB=none` it diverged at token 5 into an equally correct answer (the same capitals in a different
order: Germany before Spain, then Portugal and Greece). Both builds were repeatable run to run. `results/determinism/`.

**Caveats, plainly:** gfx803 is not a Strata target, and UD-Q2_K_XL (used for the comparison table) is not on Strata's supported list for Qwen 4 (UD-IQ3_XXS above is). This
is a community port, not an official build. Prefill on Polaris is GPU-compute bound (no matrix cores, no int8 dot
instruction), so short prompts are slower than llama.cpp. UD-IQ1_S does not run on Strata on any GPU (no GPU kernels for
IQ1_S / IQ2_XXS experts in this engine).

## What it took

1. **A ROCm that accepts the card.** Ubuntu's ROCm 7.1 runtime refuses the card at agent creation ("deprecated doorbell type"). The
   runtime and rocBLAS from [Schaka/rocm-gfx803](https://github.com/Schaka/rocm-gfx803) (commit `8a28235`, read and
   built locally, stages `rocr-clr` and `rocblas` only) restore it on ROCm 10.1.
2. **Strata v0.2.28 built through its gfx906 (wave64) compat layer, retargeted to gfx803:** `patches/strata-v0.2.28-gfx803.patch`,
   5 files, 48 lines added and 3 removed (a clean build from the patch alone on a fresh v0.2.28 checkout, no extra flags,
   is checked in `results/clean-build-check.txt`):
   - four missing CUDA-to-HIP aliases in the compat header;
   - nvcc's implicit `cuda_runtime.h` include reproduced for HIP units (`-include cstdint -include hip/hip_runtime.h`);
   - gfx803 joins gfx900 on the existing fallback for `v_fma_mixlo_f16`;
   - opt-in `STRATA_ARENA_HOSTMALLOC=1`: the expert arena is allocated with `hipHostMalloc`. On gfx8 (40-bit GPU
     address space) a registered `mmap` range gets a different GPU address and copies from it crash in the runtime. Standalone repro: `repro/regtest.hip`.
     If the driver refuses the allocation (about 13.25 GiB per process on this box, `repro/hmlimit.hip`), the arena
     falls back to an unregistered mmap arena instead of the registered one that would crash (`results/fallback-test/`).
3. **Run settings:** `--prefill 4096` (fewer expert re-streams per prompt: 8K prefill 85 -> 219 tok/s), and either
   `STRATA_ARENA_PIN_GIB=none` (any size; what the measured runs used) or `STRATA_ARENA_HOSTMALLOC=1` (DMA copies, same
   speed on this card; arenas above the pinned limit fall back to the unregistered arena by themselves).

## Use it

```sh
scripts/01-build-rocm-gfx803.sh                          # Docker image with the gfx803 runtime + rocBLAS (hours)
MODELS=/path/to/models scripts/02-build-strata.sh         # Strata v0.2.28 + the patch, built for gfx803 in that image
# paths below are as seen inside the container: $MODELS is mounted at /models
scripts/03-prepare-model.sh UD-Q2_K_XL /models/Qwen4-35B-A3B-UD-Q2_K_XL-00001-of-00002.gguf
scripts/04-run.sh UD-Q2_K_XL /models/Qwen4-35B-A3B-UD-Q2_K_XL-00002-of-00002.gguf /w/prompt.tokens   # 64K window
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

- Scripts (`scripts/`): MIT, see `LICENSE`.
- Results and documentation (`results/`, `docs/`, this README's text): CC BY 4.0, see `LICENSE-CC-BY-4.0.md`. Credit
  "VRAMCalculator.com" with a link to https://vramcalculator.com/.
- The patch (`patches/`) modifies Strata and stays under Strata's license.

Copyright (c) 2026 VRAMCalculator.com. See `NOTICE`.
