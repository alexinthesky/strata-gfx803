# Upstream submission to Niko1221/Strata (prepared, not sent)

Strata's CONTRIBUTING.md: features and new targets need an issue and the maintainer's agreement first; focused
fixes can go straight to a PR; one problem per PR; titles start with the area; the PR template keeps Passed /
Failed / Not run apart. So: PR 1 (compile fixes) and PR 2 (a configure-order fix) now, the gfx803 target as an issue,
then PR 3 if agreed.

Base: v0.2.28 (`e654c31512de7dce66cd767c210ffb28d8e26fb9`). Full combined patch: `patches/strata-v0.2.28-gfx803.patch`.
PR 1 touches `hip.cmake` and `strata_hip.h`; PR 2 touches `strata_geometry.cmake` (one line); PR 3 touches
`prefill/kernels.cu`, `pinned.cu` and `pinned.hpp`.

---

## PR 1 title

[Engine] gfx906 compat build: missing HIP aliases and the implicit cuda_runtime.h include

## PR 1 body

## Problem and result
With `-DSTRATA_HIP_GFX906=ON` at v0.2.28 the build stops:
1. In 10 units, because `engine/include/strata/kernels/kv_fp8.hpp` uses `__forceinline__` (in `STRATA_KVF8_HD`) with
   no runtime header included. nvcc includes `cuda_runtime.h` in every unit implicitly; clang's HIP mode does not.
   clang then reads `__forceinline__ uint8_t` as a declaration that shadows `uint8_t` in `namespace strata::kernels`,
   and the errors cascade into the headers included after it (`kv_stream.hpp`, `qsa_decode_attn.hpp`, `kv_q4.hpp`).
2. In `gdn_chunk.cu` and `peer_experts.cpp`: `cudaErrorInvalidValue`, `cudaDeviceGetPCIBusId`,
   `cudaDeviceGetP2PAttribute` and `cudaDevP2PAttrNativeAtomicSupported` are undeclared.

After the change the compat build compiles and links.

## Related discussion
None for these build errors. The gfx803 target itself: draft PR #2765 and issue #2768 (minkiboo, October 2026).

## Approach
- Four aliases in `engine/include/strata/platform/hip_compat/strata_hip.h`, next to the existing ones.
- In `strata_hip_gfx906_toolchain()` (`engine/cmake/backends/hip.cmake`), `-include cuda_runtime.h` for HIP units
  only, which reproduces nvcc's implicit include instead of touching each header. It includes the compat shim
  (`hip_compat/cuda_runtime.h`), not `hip/hip_runtime.h` directly, so `strata_hip.h` still defines
  `HIP_DISABLE_WARP_SYNC_BUILTINS` before the HIP runtime header and the 32-lane `__shfl_sync` shims stay in use
  (checked with `clang++ -E -dM`: forcing `hip/hip_runtime.h` first leaves the macro undefined).
- No effect on the CUDA, wave32 HIP (`STRATA_ENABLE_HIP=ON`), SYCL or Metal builds: the flag is added inside the gfx906
  toolchain macro only.

## Validation
**Passed:**
- Clean configure and build of this change alone (ROCm 10.1, clang 24, default `CMAKE_HIP_ARCHITECTURES=gfx906`,
  v0.2.28 + the 2 files of this PR, first configure):
  ```sh
  cmake -S engine -B build -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DSTRATA_HIP_GFX906=ON -DSTRATA_NATIVE_EXPERTS=ON -DSTRATA_BUILD_TESTS=OFF \
    -DSTRATA_GEOMETRY=q4_lite -DSTRATA_BUILD_INKLING=OFF -DSTRATA_BUILD_INKLING2=OFF \
    -DCMAKE_C_COMPILER=/opt/rocm/llvm/bin/clang -DCMAKE_CXX_COMPILER=/opt/rocm/llvm/bin/clang++
  ninja -C build strata
  ```
  0 errors, 2,897 warnings, `strata` links. Without this change, the same build retargeted to gfx803 stopped with errors
  in 10 units (the errors are not arch-specific; the unpatched gfx906 build itself was not run).
- With PR 2 and the gfx803 changes of the issue below, the binary runs Qwen4-35B-A3B on an RX 580 (gfx803), 64 of 64
  greedy tokens identical to llama.cpp.

**Failed:**
- none observed

**Not run:**
- `python tools/check`.
- A gfx906 run (no MI50 / Radeon VII here: compile and link only).
- CUDA, wave32 HIP, SYCL and Metal builds (the change is inside the gfx906 toolchain macro).
- `STRATA_BUILD_INKLING=ON` with the compat layer: its sub-project calls `enable_language(CUDA)` and needs nvcc.

## Limits
Compile-level only. No kernel or default-path change.

---

## PR 2 title

[Engine] q4_lite: STRATA_Q4_OPT is off on the first configure of the gfx906 compat build, on after a reconfigure

## PR 2 body

## Problem and result
`engine/CMakeLists.txt` includes `cmake/strata_geometry.cmake` at line 14, and only at line 106 does
`STRATA_HIP_GFX906` set `STRATA_ENABLE_CUDA ON CACHE BOOL "" FORCE`. `strata_geometry.cmake` defines
`STRATA_Q4_OPT=1` when `STRATA_ENABLE_CUDA AND NOT STRATA_ENABLE_HIP`. So with `-DSTRATA_HIP_GFX906=ON` and
`-DSTRATA_GEOMETRY=q4_lite`:
- a fresh first configure sees `STRATA_ENABLE_CUDA=OFF` and compiles without `STRATA_Q4_OPT` (0 occurrences in
  `build.ninja`);
- any later reconfigure of the same build directory sees the cached `ON` and compiles with it (245 occurrences), with
  no flag changed.

The two binaries behave differently: without `STRATA_Q4_OPT`, a decode round with no drafter is padded to two rows
(the second one a placeholder token, `generate.cpp` near the `#ifdef STRATA_Q4_OPT` window rule), so a fresh build
decodes slower and gives different greedy tokens than a reconfigured one. Measured on gfx803 (RX 580, Qwen4-35B-A3B
UD-Q2_K_XL):
- 1K prose prompt, lookup drafting on, single runs: 15.8 tok/s on a fresh build, 27.5 after a reconfigure. The lookup
  drafts were also accepted far less often in the fresh build (2 of 255 against 93 of 108), which we did not trace, so
  part of that gap is drafting. With drafting off (`--suffix-draft 0`), the fixed build decodes this prompt at 21.2 tok/s
  (median of 3); we have no drafting-off run of the fresh build on it.
- 64-token factual prompt, lookup drafting on: the fresh build left llama.cpp's greedy tokens at token 5, the
  reconfigured one matched 64 of 64. With drafting off, the fresh build verified 63 placeholder rows (0 of 63
  accepted) where the fixed one verified none (0 of 0); single 64-token speed runs on this prompt were too noisy to
  compare (15.2 to 20.9 tok/s for the same fixed build).

## Related discussion
None found.

## Approach
One line in `strata_geometry.cmake`: `(STRATA_ENABLE_CUDA OR STRATA_HIP_GFX906)` in place of `STRATA_ENABLE_CUDA`, so
both configures agree. That turns `STRATA_Q4_OPT` on for every gfx906 q4_lite build. The file's comment says the HIP
q4_lite build was measured on no AMD card; if you prefer it off for the compat build, `AND NOT STRATA_HIP_GFX906` makes
both configures agree the other way. We measured it on: faster decode and the 64 of 64 token match above, on gfx803.
Moving the `include()` below the backend options would also work but touches the order of the whole file.

## Validation
**Passed:**
- `STRATA_HIP_GFX906=ON` default `gfx906` fresh configure (with PR 1): `STRATA_Q4_OPT` appears 245 times in
  `build.ninja` on the first configure, and `strata` builds and links cleanly.
- `STRATA_HIP_GFX906=ON` reconfigure invariance checked on `gfx803`: `STRATA_Q4_OPT` appears 245 times on Pass 1 and
  245 times on Pass 2 (before this change: 0 on Pass 1, then 245 on Pass 2).
- `gfx803` runtime with it: 42 runs (3 fresh starts per prompt across UD-Q2_K_XL 64K/128K and UD-IQ3_XXS 64K) all exit
  0; single-run factual prompt checks match llama.cpp 64 of 64 greedy tokens on UD-Q2_K_XL and UD-IQ3_XXS, both with
  and without `--suffix-draft 0`.

**Failed:**
- none observed

**Not run:**
- A gfx906 run.
- `python tools/check`.
- CUDA builds (`STRATA_ENABLE_CUDA` is already on at line 14 there, so the condition is unchanged), wave32 HIP (excluded
  by `NOT STRATA_ENABLE_HIP`), SYCL, Metal.

## Limits
Configure-order fix for `STRATA_HIP_GFX906=ON` with `STRATA_GEOMETRY=q4_lite` only.

---

## Issue title

[Engine] gfx803 (Polaris: RX 470/480/570/580/590) through the gfx906 compat layer: measured, two small changes

## Issue body

Problem: Polaris cards (gfx803, wave64, 8 GB) are refused by Ubuntu's ROCm 7.1 runtime and not a Strata target, yet they
are still common in mining-era and budget PCs. I ran Strata on one and would like to know whether you want this upstream.
This follows minkiboo's draft PR #2765 / issue #2768 (Qwen 3.6 at a 2K context, streamed expert batches faulting); you
wrote there that you have no RX 580 to test on, so the measurements below are from mine. The faults in #2765 may be the
address issue described in (2).

What I did (reproduced locally, RX 580 8 GB, i5-6600, 16 GB DDR4-2133 / 15.06 GiB usable, Ubuntu 26.04, kernel amdgpu,
headless):
- ROCm 10.1 with the gfx803 runtime and rocBLAS patches of github.com/Schaka/rocm-gfx803 (Ubuntu's ROCm 7.1 runtime
  refuses the card at agent creation: "deprecated doorbell type").
- Strata v0.2.28, the gfx906 compat build retargeted with `-DCMAKE_HIP_ARCHITECTURES=gfx803`, plus PR 1, PR 2 and two
  changes:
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
