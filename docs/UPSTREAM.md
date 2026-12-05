# Upstream submission to Niko1221/Strata (prepared, not sent)

Strata's CONTRIBUTING.md: features and new targets need an issue and the maintainer's agreement first; focused
fixes can go straight to a PR; one problem per PR; titles start with the area; the PR template keeps Passed /
Failed / Not run apart. So: PR 1 (build fixes) now, the gfx803 target as an issue, then PR 2 if agreed.

Base: v0.2.28 (`e654c31512de7dce66cd767c210ffb28d8e26fb9`). Patch: `patches/strata-v0.2.28-gfx803.patch`.

---

## PR 1 title

[Engine] gfx906 compat build: missing HIP aliases and the implicit cuda_runtime.h include

## PR 1 body

## Problem and result
With `-DSTRATA_HIP_GFX906=ON` at v0.2.28 the build stops in 10 units: `uint8_t` and `__forceinline__` unknown in
`kv_stream.hpp`, `qsa_decode_attn.hpp`, `kv_fp8.hpp`, `kv_q4.hpp` (they are used before the header's own includes;
nvcc includes `cuda_runtime.h` implicitly, clang's HIP mode does not), and `cudaErrorInvalidValue`,
`cudaDeviceGetPCIBusId`, `cudaDeviceGetP2PAttribute`, `cudaDevP2PAttrNativeAtomicSupported` undeclared
(`gdn_chunk.cu`, `peer_experts.cpp`). After the change the compat build compiles and links.

## Related discussion
None for these build errors. The gfx803 target itself: draft PR #2765 and issue #2768 (minkiboo, October 2026).

## Approach
Four aliases in `hip_compat/strata_hip.h`, next to the existing ones. In `strata_hip_gfx906_toolchain()`,
`-include cstdint -include hip/hip_runtime.h` for HIP units only, which reproduces nvcc's implicit include instead of
touching each header. No effect on the CUDA, wave32 HIP, SYCL or Metal builds.

## Validation
**Passed:**
- `cmake -S engine -B build -G Ninja -DSTRATA_HIP_GFX906=ON -DCMAKE_HIP_ARCHITECTURES=gfx803 -DSTRATA_GEOMETRY=q4_lite
  -DSTRATA_NATIVE_EXPERTS=ON -DSTRATA_BUILD_INKLING=OFF -DSTRATA_BUILD_INKLING2=OFF && ninja -C build strata`,
  ROCm 10.1 (clang 24), v0.2.28 + this change: builds and links. The binary runs Qwen4-35B-A3B on an RX 580
  (gfx803; needs the separate changes proposed in the issue below).

**Failed:**
- none observed

**Not run:**
- A gfx906 build and run (no MI50 / Radeon VII here). The errors fixed are not gfx803-specific, so the gfx906 build
  at v0.2.28 should fail the same way without this, but that is inferred, not observed.
- `STRATA_BUILD_INKLING=ON` with the compat layer: its sub-project calls `enable_language(CUDA)` and needs nvcc.

## Limits
Compile-level only. No kernel or default-path change.

---

## Issue title

[Engine] gfx803 (Polaris: RX 470/480/570/580/590) through the gfx906 compat layer: measured, two small changes

## Issue body

Problem: Polaris cards (gfx803, wave64, 8 GB) are refused by Ubuntu's ROCm 7.1 runtime and not a Strata target, yet they are still
common in mining-era and budget PCs. I ran Strata on one and would like to know whether you want this upstream. This follows minkiboo's draft PR #2765 /
issue #2768 (Qwen 3.6 at a 2K context, streamed expert batches faulting); you wrote there that you have no RX 580 to
test on, so the measurements below are from mine. The faults in #2765 may be the address issue described in (2).

What I did (reproduced locally, RX 580 8 GB, i5-6600, 16 GB DDR4-2133, Ubuntu 26.04, kernel amdgpu):
- ROCm 10.1 with the gfx803 runtime and rocBLAS patches of github.com/Schaka/rocm-gfx803 (Ubuntu's ROCm 7.1 runtime
  refuses the card at agent creation: "deprecated doorbell type").
- Strata v0.2.28, the gfx906 compat build retargeted with `-DCMAKE_HIP_ARCHITECTURES=gfx803`, plus PR 1 and two
  changes: (1) gfx803 joins gfx900 on the existing `v_fma_mixlo_f16` fallback in `prefill/kernels.cu`; (2) opt-in
  `STRATA_ARENA_HOSTMALLOC=1` allocates the expert arena with `cudaHostAlloc`. Reason for (2): on gfx8 (40-bit GPU VA)
  an `mmap` range registered with `hipHostRegister` gets a different GPU address, and `hipMemcpy` from it segfaults
  (by host or device pointer; standalone repro in our repo, `repro/regtest.hip`); `hipHostMalloc` memory shares one
  address and copies by DMA at 5.5 GB/s in 1.25 MiB copies. If the driver refuses that allocation (about 13.25 GiB
  per process on this 16 GB box, `repro/hmlimit.hip`), the arena falls back to an unregistered mmap arena rather than
  the registered one that would crash. Without (2), `STRATA_ARENA_PIN_GIB=none` also runs, at the same speed here.
- Qwen4-35B-A3B **UD-IQ3_XXS (on your supported list)**, 64K, `--kv int8 --prefill 4096 --spec 2`, `STRATA_ARENA_PIN_GIB=none`:
  decode 17.3 tok/s on prose, prefill 218 tok/s at 8K; **greedy tokens vs llama.cpp on the same file and ids: 64/64
  identical**. RAM in use 15.3 of 15.4 GB (16 GB box).
- Also UD-Q2_K_XL (not on your list), 64K, `--kv int8 --prefill 4096 --spec 2`,
  expert cache auto (3,105 slots): decode 17.4 tok/s on prose (0.8% drafts accepted), 27-28 tok/s on code with
  lookup drafting; prefill 219 tok/s at 8K. llama.cpp b12974 Vulkan on the same box and file: 13.7 / 12.2 and 187.
  Greedy tokens vs llama.cpp on the same ids: 64/64 identical on a factual prompt.
- Token checks are with drafting on (`--spec 2`): a clean rebuild picked other verify-window sizes and diverged at
  token 5 into an equally correct answer (`results/determinism/` in our repo), so 64/64 holds per build, not across builds.
- Cosmetic: with `STRATA_ARENA_PIN_GIB=none` on this discrete card the arena note reads "integrated GPU, UMA mode".
- Not done: no kernel tuning for Polaris (prefill is GPU-compute bound there: no matrix cores, no int8 dot), no
  setup detection, `strata --help` segfaults on exit in this build (cosmetic).

Reproduction status: reproduced locally. Full scripts, patch and logs: <our repo URL>.
