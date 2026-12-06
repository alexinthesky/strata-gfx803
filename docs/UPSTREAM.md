# Upstream submission to Niko1221/Strata (sent 6 December 2026)

- **Draft PR #8331**, the configure-order fix: https://github.com/Niko1221/Strata/pull/8331 (one line in
  `engine/cmake/strata_geometry.cmake`, branch `q4opt-configure-order` of vramcalculator/Strata, based on Strata main
  `209be8e612`).
- **Issue #8332**, the gfx803 target: https://github.com/Niko1221/Strata/issues/8332
- **Comment on #7787** (gfx906 builds of v0.2.28), pointing q4_lite builders there to #8331:
  https://github.com/Niko1221/Strata/issues/7787#issuecomment-7453495827

The build fixes we first prepared as a separate PR (four HIP aliases in `strata_hip.h` and `-include cuda_runtime.h`
for HIP units) were not sent: issue #7787 and open PRs #7121 and #7272 already cover the same errors, and Strata's
CONTRIBUTING.md asks not to compete with open attempts. They stay in `patches/strata-v0.2.28-gfx803.patch`. The two
gfx803 changes (`prefill/kernels.cu`, `pinned.cu` / `pinned.hpp`) wait for the maintainer's answer on #8332.

The texts below are as sent.

---

## PR #8331 title

[Engine] q4_lite: STRATA_Q4_OPT is off on the first configure of the gfx906 compat build, on after a reconfigure

## PR #8331 body

## Problem and result
`engine/CMakeLists.txt` includes `cmake/strata_geometry.cmake` at line 14, and only at line 106 does
`STRATA_HIP_GFX906` set `STRATA_ENABLE_CUDA ON CACHE BOOL "" FORCE`. `strata_geometry.cmake` defines
`STRATA_Q4_OPT=1` when `STRATA_ENABLE_CUDA AND NOT STRATA_ENABLE_HIP`. So with `-DSTRATA_HIP_GFX906=ON` and
`-DSTRATA_GEOMETRY=q4_lite`:
- a fresh first configure sees `STRATA_ENABLE_CUDA=OFF` and compiles without `STRATA_Q4_OPT` (0 occurrences in
  `build.ninja`);
- any later reconfigure of the same build directory sees the cached `ON` and compiles with it (245 occurrences), with
  no flag changed.

The gfx906 recipe in `docs/AMD_HIP.md` (line 599) does not pass `-DSTRATA_ENABLE_CUDA=ON`, so a build that follows it
gets the first case; passing that flag explicitly avoids it.

The two binaries behave differently: without `STRATA_Q4_OPT`, a decode round with no drafter is padded to two rows
(the second one a placeholder token, `generate.cpp` near the `#ifdef STRATA_Q4_OPT` window rule), so a fresh build
decodes slower and gives different greedy tokens than a reconfigured one. Measured on gfx803 (RX 580, Qwen4-35B-A3B
UD-Q2_K_XL), v0.2.28:
- 1K prose prompt, lookup drafting on, single runs: 15.8 tok/s on a fresh build, 27.5 after a reconfigure. The lookup
  drafts were also accepted far less often in the fresh build (2 of 255 against 93 of 108), which I did not trace, so
  part of that gap is drafting. With drafting off (`--suffix-draft 0`), the fixed build decodes this prompt at 21.2 tok/s
  (median of 3); I have no drafting-off run of the fresh build on it.
- 64-token factual prompt, lookup drafting on: the fresh build left llama.cpp's greedy tokens at token 5, the
  reconfigured one matched 64 of 64. With drafting off, the fresh build verified 63 placeholder rows (0 of 63
  accepted) where the fixed one verified none (0 of 0); single 64-token speed runs on this prompt were too noisy to
  compare (15.2 to 20.9 tok/s for the same fixed build).

## Related discussion
#7787 (gfx906 builds of v0.2.28 with `STRATA_GEOMETRY=q4_lite`): a build made from one fresh configure there without
`-DSTRATA_ENABLE_CUDA=ON` gets `STRATA_Q4_OPT` off. No thread found on the configure order itself.

## Approach
One line in `strata_geometry.cmake`: `(STRATA_ENABLE_CUDA OR STRATA_HIP_GFX906)` in place of `STRATA_ENABLE_CUDA`, so
both configures agree. That turns `STRATA_Q4_OPT` on for every gfx906 q4_lite build. The file's comment says the HIP
q4_lite build was measured on no AMD card; if you prefer it off for the compat build, `AND NOT STRATA_HIP_GFX906` makes
both configures agree the other way. I measured it on: faster decode and the 64 of 64 token match above, on gfx803.
Moving the `include()` below the backend options would also work but touches the order of the whole file.

## Validation
**Passed:**
- `STRATA_HIP_GFX906=ON`, default `gfx906`, fresh configure (v0.2.28 with my equivalent of the #7787 build fixes: four aliases in `strata_hip.h` and `-include cuda_runtime.h`):
  `STRATA_Q4_OPT` appears 245 times in `build.ninja` on the first configure, and `strata` builds and links.
- Reconfigure invariance checked on `gfx803`: 245 occurrences on the first configure and 245 on the second (before
  this change: 0, then 245).
- `gfx803` runtime with it: 42 runs (3 fresh starts per prompt across UD-Q2_K_XL 64K/128K and UD-IQ3_XXS 64K) all exit
  0; factual prompt checks match llama.cpp 64 of 64 greedy tokens on UD-Q2_K_XL and UD-IQ3_XXS, with and without
  `--suffix-draft 0`.

**Failed:**
- none observed

**Not run:**
- A gfx906 run (no MI50 / Radeon VII here). Draft for that reason: if someone with a gfx906 card can compare decode
  on a first-configure build against a reconfigured one (same flags), that settles which way the condition should go.
- `python tools/check`.
- CUDA builds (`STRATA_ENABLE_CUDA` is already on at line 14 there, so the condition is unchanged), wave32 HIP (excluded
  by `NOT STRATA_ENABLE_HIP`), SYCL, Metal.

## Limits
Configure-order fix for `STRATA_HIP_GFX906=ON` with `STRATA_GEOMETRY=q4_lite` only. Full logs:
https://github.com/vramcalculator/strata-gfx803

Written with Claude Code (Claude Opus 5.5) and Gemini 4 Neon; the measurements are from my own card.

---

## Issue #8332 title

[Engine] gfx803 (Polaris: RX 470/480/570/580/590) through the gfx906 compat layer: measured, two small changes

## Issue #8332 body

Problem: Polaris cards (gfx803, wave64, 8 GB) are refused by Ubuntu's ROCm 7.1 runtime and not a Strata target, yet they
are still common in mining-era and budget PCs. I ran Strata on one and would like to know whether you want this upstream.
This follows minkiboo's closed draft PR #2765 / closed issue #2768 (Qwen 3.6 at a 2K context, streamed expert batches
faulting); you wrote there that you have no RX 580 to test on, so the measurements below are from mine. The faults in
#2765 may be the address issue described in (2).

What I did (reproduced locally, RX 580 8 GB, i5-6600, 16 GB DDR4-2133 / 15.06 GiB usable, Ubuntu 26.04, kernel amdgpu,
headless):
- ROCm 10.1 with the gfx803 runtime and rocBLAS patches of github.com/Schaka/rocm-gfx803 (Ubuntu's ROCm 7.1 runtime
  refuses the card at agent creation: "deprecated doorbell type").
- Strata v0.2.28, the gfx906 compat build retargeted with `-DCMAKE_HIP_ARCHITECTURES=gfx803`, plus the build fixes
  discussed in #7787 (my equivalent: the four missing aliases in `strata_hip.h` and `-include cuda_runtime.h` for HIP
  units), the configure-order fix of #8331, and two changes:
  1. `engine/src/prefill/kernels.cu`: gfx803 joins gfx900 on the existing `v_fma_mixlo_f16` fallback (Polaris has no
     `v_fma_mix`).
  2. `engine/src/core/pinned.cu` + `pinned.hpp`: opt-in `STRATA_ARENA_HOSTMALLOC=1` (ignored when
     `STRATA_ARENA_PIN_GIB=none` is set) allocates the expert arena with `cudaHostAlloc` (`hipHostMalloc`). Reason: on
     gfx8 (40-bit GPU VA) an `mmap` range registered with `hipHostRegister` (`Portable | Mapped`) gets a different GPU
     address (`0x500e00000` vs `0x7...`), and `hipMemcpy` from it segfaults by either host pointer or device pointer
     (standalone repro: `repro/regtest.hip`, host-pointer and `devptr` modes). `hipHostMalloc` memory shares one address
     and copies by DMA at 5.5 GB/s in 1.25 MiB chunks. If the driver refuses that allocation (about 13.25 GiB per process
     on this 16 GB box, `repro/hmlimit.hip`), the arena falls back to an unregistered mmap arena rather than the
     registered one that would crash. Without (2), `STRATA_ARENA_PIN_GIB=none` runs every quant size: the same 8K
     prefill (217 to 219 tok/s), and faster decode on short prompts in single runs (21.9 to 22.5 against 12.2 to 14.7
     tok/s with `HOSTMALLOC=1`, where experts read over PCIe stall the host loop). All figures below use it.
- Qwen4-35B-A3B **UD-IQ3_XXS (on your supported list)**, 64K, `--kv int8 --prefill 4096 --spec 2`, medians of 3 fresh
  starts: decode 20.5 tok/s on a 1K prose prompt with no lookup drafting (`--suffix-draft 0`), 27.1 / 21.7 tok/s on
  1K / 8K code prompts with it; prefill 132 / 222 tok/s; **greedy tokens vs llama.cpp on the same file and ids: 64/64
  identical**; peak RAM in use 14.94 of 15.06 GiB.
- Also UD-Q2_K_XL (not on your list), same settings, expert cache auto (3,107 slots), medians of 3: decode 21.2 tok/s on
  the 1K prose prompt with no lookup drafting, 24.4 with it, 26.7 / 28.5 on 1K / 8K code prompts; prefill 130 / 219
  tok/s on code. llama.cpp b12974 Vulkan on the same box, file and prompt ids (3 fresh starts): 11.9 tok/s on the 1K
  prose prompt (13.9 tok/s on 8K prose vs Strata's 20.6 without drafting; the 1K prose run used a 500-token warmup vs
  2,000 tokens for code), 13.7 / 12.2 on code, prefill 184 / 187 on code. At a 128K window Strata holds this file at
  20.6 tok/s on prose (no drafting); llama.cpp reached 128K here only with UD-IQ1_S.
- Prefill measured with `STRATA_PREFILL_TIMING=1` (UD-Q2_K_XL, `--prefill 4096`): `wait copy` is 0.3% of GPU time at
  8K (92 ms of 36,678 ms) and 0.5% at 1K, while expert GEMMs and dequant take 44% and 68%: GPU-compute bound on Polaris.
- Notes:
  - With `STRATA_ARENA_PIN_GIB=none` on this discrete card, the arena note reads "integrated GPU, UMA mode" (cosmetic).
  - Separate upstream bug noticed while testing: `strata --help` segfaults partway through on any build, because the
    help text containing "Decode about 3% slower" is passed as a `std::fprintf` format string (`% s` is read as a
    conversion with no argument), `engine/src/program/generate.cpp` near line 1458.
- Not done: no kernel tuning for Polaris, no setup detection, no `STRATA_PIN_BY_NEED=1` handling for
  `STRATA_ARENA_HOSTMALLOC=1`.

Reproduction status: reproduced locally. Full scripts, patch, repros and logs: https://github.com/vramcalculator/strata-gfx803

---

## Comment on #7787

For q4_lite builds made with the guard and the aliases above: if the build directory was configured once from fresh
without `-DSTRATA_ENABLE_CUDA=ON` (as in the `docs/AMD_HIP.md` recipe),
`STRATA_Q4_OPT` is off (`grep -c STRATA_Q4_OPT build/build.ninja` gives 0), and a second `cmake` run of the same
directory turns it on with no flag changed. On my gfx803 card that changed decode speed and greedy tokens. Details and a
one-line fix in #8331; a first-configure against reconfigure comparison on a gfx906 card would help decide which way it
should go.
