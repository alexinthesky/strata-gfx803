# Upstream submission to Niko1221/Strata (prepared, not sent)

Strata's CONTRIBUTING.md: features and new targets need an issue and the maintainer's agreement first; focused
fixes can go straight to a PR; one problem per PR; titles start with the area; the PR template keeps Passed /
Failed / Not run apart. So: PR 1 (build fixes) now, the gfx803 target as an issue, then PR 2 if agreed.

Base: v0.2.28 (`e654c31512de7dce66cd767c210ffb28d8e26fb9`). Full combined patch: `patches/strata-v0.2.28-gfx803.patch`
(PR 1 touches only `hip.cmake`, `strata_geometry.cmake`, and `strata_hip.h`: 3 files, +9/-1).

---

## PR 1 title

[Engine] gfx906 compat build: missing HIP aliases, implicit cuda_runtime.h, and q4_lite configure order

## PR 1 body

## Problem and result
With `-DSTRATA_HIP_GFX906=ON` at v0.2.28, three build issues show up:
1. Compile stops in 10 units because `engine/include/strata/kernels/kv_fp8.hpp` uses `__forceinline__` before any
   `<cuda_runtime.h>` include (nvcc includes `cuda_runtime.h` implicitly; clang's HIP mode does not). Without
   `__forceinline__` defined, `kv_fp8.hpp` parses `__forceinline__ uint8_t` as a variable declaration shadowing
   `uint8_t` in `namespace strata::kernels`, cascading into headers included after it (`kv_stream.hpp`,
   `qsa_decode_attn.hpp`, `kv_q4.hpp`).
2. `gdn_chunk.cu` and `peer_experts.cpp` fail with undeclared `cudaErrorInvalidValue`, `cudaDeviceGetPCIBusId`,
   `cudaDeviceGetP2PAttribute`, and `cudaDevP2PAttrNativeAtomicSupported`.
3. `engine/CMakeLists.txt` includes `cmake/strata_geometry.cmake` (line 14) before setting
   `STRATA_ENABLE_CUDA ON CACHE BOOL "" FORCE` for `STRATA_HIP_GFX906` (line 106). On a fresh first configure,
   `strata_geometry.cmake` sees `STRATA_ENABLE_CUDA=OFF` and leaves `STRATA_Q4_OPT` undefined (`0` hits in
   `build.ninja`), while any subsequent reconfigure sees the cached `ON` value and silently enables `STRATA_Q4_OPT=1`
   (`245` hits). Without `STRATA_Q4_OPT`, non-suffix decode rounds pad to `T=2` with a dummy token `0`, slowing prose
   decode and changing rounding between a fresh build and a reconfigured build.

After the change, a clean single-pass `-DSTRATA_HIP_GFX906=ON` build compiles and links with consistent
`STRATA_Q4_OPT=1` on both first configure and reconfigure.

## Related discussion
None for these build errors. The gfx803 target itself: draft PR #2765 and issue #2768 (minkiboo, October 2026).

## Approach
- Four aliases in `engine/include/strata/platform/hip_compat/strata_hip.h`, next to the existing ones.
- In `strata_hip_gfx906_toolchain()` (`engine/cmake/backends/hip.cmake`), append `-include cuda_runtime.h` to
  `CMAKE_HIP_FLAGS` (HIP units only). Force-including the compat `cuda_runtime.h` shim rather than raw
  `hip/hip_runtime.h` ensures `strata_hip.h` defines `HIP_DISABLE_WARP_SYNC_BUILTINS` before `<hip/hip_runtime.h>` is
  included, keeping Strata's 32-lane `__shfl_sync` compat definitions intact.
- In `engine/cmake/strata_geometry.cmake`, check `(STRATA_ENABLE_CUDA OR STRATA_HIP_GFX906)` alongside
  `NOT STRATA_ENABLE_HIP` so first configure and reconfigure match. (Note for maintainer: if you prefer
  `STRATA_Q4_OPT` OFF for the gfx906 compat build instead of ON, gating `AND NOT STRATA_HIP_GFX906` makes both passes
  consistently OFF; we tested `STRATA_Q4_OPT=1` on gfx803 with Qwen4-35B-A3B and got faster zero-draft decode and a
  64/64 greedy token match against llama.cpp.)
- No effect on the CUDA, wave32 HIP (`STRATA_ENABLE_HIP=ON`), SYCL, or Metal builds.

## Validation
**Passed:**
- `cmake -S engine -B build-pr1-gfx906 -G Ninja -DCMAKE_BUILD_TYPE=Release -DSTRATA_HIP_GFX906=ON -DSTRATA_NATIVE_EXPERTS=ON -DSTRATA_BUILD_TESTS=OFF -DSTRATA_GEOMETRY=q4_lite -DSTRATA_BUILD_INKLING=OFF -DSTRATA_BUILD_INKLING2=OFF -DCMAKE_C_COMPILER=/opt/rocm/llvm/bin/clang -DCMAKE_CXX_COMPILER=/opt/rocm/llvm/bin/clang++ && ninja -C build-pr1-gfx906 strata`,
  ROCm 10.1 (clang 24), v0.2.28 + PR 1 alone (no gfx803-specific changes): builds and links cleanly for the default
  `CMAKE_HIP_ARCHITECTURES=gfx906` target, with `STRATA_Q4_OPT=1` active on Pass 1 (`245` occurrences in `build.ninja`,
  `2897` warnings, same as baseline; log in `results/v2-verification/pr1-gfx906-build.txt`).
- Combined with the two gfx803 changes proposed in the issue below, builds and runs Qwen4-35B-A3B on an RX 580
  (`gfx803`) with 64/64 greedy token match against llama.cpp.

**Failed:**
- none observed

**Not run:**
- `python tools/check` (repo check gate).
- Runtime on actual `gfx906` hardware (no MI50 / Radeon VII here; compile and link only).
- CUDA, wave32 HIP (`STRATA_ENABLE_HIP=ON`), SYCL, and Metal builds.
- `STRATA_BUILD_INKLING=ON` with the compat layer: its sub-project calls `enable_language(CUDA)` and needs nvcc.

## Limits
Compile-level and CMake configure-order fix for `STRATA_HIP_GFX906=ON` only. No kernel changes; no effect on other
backends.

---

## Issue title

[Engine] gfx803 (Polaris: RX 470/480/570/580/590) through the gfx906 compat layer: measured, two small changes

## Issue body

Problem: Polaris cards (gfx803, wave64, 8 GB) are refused by Ubuntu's ROCm 7.1 runtime and not a Strata target, yet they
are still common in mining-era and budget PCs. I ran Strata on one and would like to know whether you want this upstream.
This follows minkiboo's draft PR #2765 / issue #2768 (Qwen 3.6 at a 2K context, streamed expert batches faulting); you
wrote there that you have no RX 580 to test on, so the measurements below are from mine. The faults in #2765 may be the
address issue described in (2).

What I did (reproduced locally, RX 580 8 GB, i5-6600, 16 GB DDR4-2133 / 15.06 GiB usable RAM, Ubuntu 26.04, kernel
amdgpu):
- ROCm 10.1 with the gfx803 runtime and rocBLAS patches of github.com/Schaka/rocm-gfx803 (Ubuntu's ROCm 7.1 runtime
  refuses the card at agent creation: "deprecated doorbell type").
- Strata v0.2.28, the gfx906 compat build retargeted with `-DCMAKE_HIP_ARCHITECTURES=gfx803`, plus PR 1 and two
  changes:
  1. `engine/src/prefill/kernels.cu`: gfx803 joins gfx900 on the existing `v_fma_mixlo_f16` fallback (Polaris has no
     `v_fma_mix`).
  2. `engine/src/core/pinned.cu` + `pinned.hpp`: opt-in `STRATA_ARENA_HOSTMALLOC=1` (skipped if
     `STRATA_ARENA_PIN_GIB=none` is set) allocates the expert arena with `cudaHostAlloc` (`hipHostMalloc`). Reason: on
     gfx8 (40-bit GPU VA) an `mmap` range registered with `hipHostRegister` (`Portable | Mapped`) gets a different GPU
     address (`0x500e00000` vs `0x7...`), and `hipMemcpy` from it segfaults by either host pointer or device pointer
     (standalone repro in our repo, `repro/regtest.hip` with default host-ptr and `devptr` modes). `hipHostMalloc` memory
     shares one address and copies by DMA at 5.5 GB/s in 1.25 MiB chunks. If the driver refuses that allocation (about
     13.25 GiB per process on this 16 GB box, `repro/hmlimit.hip`), the arena falls back to an unregistered mmap arena
     rather than the registered one that would crash. Without (2), `STRATA_ARENA_PIN_GIB=none` also runs for every quant
     size: prefill is the same speed (217-219 tok/s at 8K), and decode is faster than `HOSTMALLOC=1` on short prompts
     (21.9-22.5 vs 12.2-14.7 tok/s) because enabling `pcie experts` adds host-loop stalls on Polaris.
- Qwen4-35B-A3B **UD-IQ3_XXS (on your supported list)**, 64K, `--kv int8 --prefill 4096 --spec 2`,
  `STRATA_ARENA_PIN_GIB=none`:
  - Pure engine prose decode (`--suffix-draft 0`, 0/0 drafts, single run with PR 1's `STRATA_Q4_OPT=1` fix):
    **19.8 tok/s** (earlier v1 single run with `STRATA_Q4_OPT` off: 17.3 tok/s).
  - 1K / 8K code prompts (3-run medians on v1): decode 14.5 / 20.1 tok/s, prefill 127 / 218 tok/s (single-run recheck
    with `STRATA_Q4_OPT=1`: 27.3 / 20.9 tok/s, prefill 131 / 222 tok/s).
  - **Greedy tokens vs llama.cpp on the same file and ids: 64/64 identical** (tested both with `STRATA_ARENA_PIN_GIB=none`
    + `--suffix-draft 0` and with `STRATA_ARENA_HOSTMALLOC=1` via the unregistered mmap fallback).
  - Peak RAM in use: **14.96 of 15.06 GiB** usable RAM (`15,317 MiB` on this 16 GB box).
- Also UD-Q2_K_XL (not on your list), 64K, `--kv int8 --prefill 4096 --spec 2`, expert cache auto (3,105 slots):
  - Pure engine prose decode (`--suffix-draft 0`, 0/0 drafts, single run with `STRATA_Q4_OPT=1`): **21.0 tok/s**
    (v1 single run with `STRATA_Q4_OPT` off: 17.4 tok/s).
  - 1K / 8K code prompts (3-run medians, lookup drafting): decode 27.4 / 28.3 tok/s (v2 single run: 27.2 / 27.8),
    prefill 130 / 219 tok/s (v2 single run: 130 / 220). llama.cpp b12974 Vulkan on the same box and file (3-run medians,
    no drafting): decode 13.7 / 12.2 tok/s, prefill 184 / 187 tok/s.
  - **Greedy tokens vs llama.cpp on the same ids: 64/64 identical** on a factual prompt from a clean single-pass build
    under `STRATA_ARENA_PIN_GIB=none`, `STRATA_ARENA_PIN_GIB=none` + `--suffix-draft 0` (0/0 drafts), and
    `STRATA_ARENA_HOSTMALLOC=1`.
- Prefill bottleneck measured with `STRATA_PREFILL_TIMING=1` (`UD-Q2_K_XL`, `--prefill 4096`): `wait copy` is only
  0.3% of GPU time at 8K (92 ms of 36,678 ms; 96 ms with `HOSTMALLOC=1`) and 0.5% at 1K (41 ms of 7,758 ms), while
  expert GEMMs and dequant take 44% at 8K and 68% at 1K.
- Cosmetic / minor notes:
  - With `STRATA_ARENA_PIN_GIB=none` on this discrete card, the arena note reads "integrated GPU, UMA mode".
  - Separate upstream bug noticed while testing: `strata --help` segfaults mid-help on any build because
    `engine/src/program/generate.cpp:1458` passes `"Decode about 3% slower"` directly as a `std::fprintf(stderr, ...)`
    format string (`% s` read as `%s` with no vararg).
- Not done: no kernel tuning for Polaris (prefill is GPU-compute bound there: no matrix cores, no int8 dot), no setup
  detection, no `ByNeed` (`STRATA_PIN_BY_NEED=1`) handling for `STRATA_ARENA_HOSTMALLOC=1`.

Reproduction status: reproduced locally. Full scripts, patch, repros, and logs: <our repo URL>.
