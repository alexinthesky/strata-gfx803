# v2 patch verification (clean single-pass builds)

Verification logs collected after updating `patches/strata-v0.2.28-gfx803.patch` (6 files, +49/-4) on clean
Strata v0.2.28 (`e654c31512de7dce66cd767c210ffb28d8e26fb9`), ROCm 10.1 (clang 24), RX 580 8 GB, 16 GB RAM:

- `bench-v2-summary.txt`: single-pass clean `gfx803` build (`STRATA_Q4_OPT=1` active on Pass 1, 245 build.ninja hits;
  0 new warnings vs baseline, 2897 total). All five 64-token greedy checks match llama.cpp 64/64 (`PIN_GIB=none`,
  `PIN_GIB=none` + `--suffix-draft 0` with 0/0 drafts, `HOSTMALLOC=1`, `PIN_GIB=none` + `HOSTMALLOC=1` precedence,
  and UD-IQ3_XXS `HOSTMALLOC=1` fallback). Pure 0/0-draft prose decode (`--suffix-draft 0`): 20.97 tok/s on UD-Q2_K_XL
  (and 19.79 tok/s on UD-IQ3_XXS with `STRATA_Q4_OPT=1`).
- `prefill-timing.txt`: `STRATA_PREFILL_TIMING=1` stage breakdown at 8K (`PIN_GIB=none` and `HOSTMALLOC=1`) and 1K,
  showing `wait copy` is 0.3% (8K) and 0.5% (1K) while expert GEMMs + dequant dominate (44.3% at 8K, 67.9% at 1K).
- `pr1-only-gfx906-build.txt`: PR 1 alone (`hip.cmake`, `strata_hip.h`), clean v0.2.28, gfx906, first configure: 0 errors, 2,897 warnings, links.
- `pr1-gfx906-build.txt`: the PR 1 and PR 2 files alone (`hip.cmake`, `strata_hip.h`; `strata_geometry.cmake`) built from clean
  v0.2.28 with `-DSTRATA_HIP_GFX906=ON` (default `CMAKE_HIP_ARCHITECTURES=gfx906`), compiling and linking cleanly on
  Pass 1 with `STRATA_Q4_OPT=1` (245 hits).
