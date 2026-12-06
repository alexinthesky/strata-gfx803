Historical logs (`det-strata-1.log`, `det-strata-verify-1.log`, `summary.txt`) from v1 of the patch: same source
(v0.2.28 + v1 patch), same UD-Q2_K_XL pack, same prompt ids, greedy, 64 tokens, `STRATA_ARENA_PIN_GIB=none`, two runs
per build. (Note: both historical logs passed `--ple-gguf` pointing at `UD-IQ3_XXS-00002-of-00002.gguf`, which is
byte-identical to `UD-Q2_K_XL-00002-of-00002.gguf`.)

Root cause of the divergence between `strata` (dev) and `strata-verify` (fresh 1-pass build):
`engine/CMakeLists.txt` includes `cmake/strata_geometry.cmake` (line 14) before setting `STRATA_ENABLE_CUDA=ON` for
`STRATA_HIP_GFX906` (line 106). In v1, a fresh single-pass configure (`strata-verify`) evaluated `strata_geometry.cmake`
with `STRATA_ENABLE_CUDA=OFF`, leaving `STRATA_Q4_OPT` undefined (`0` occurrences in `build.ninja`). Without
`STRATA_Q4_OPT`, `generate.cpp` (`verify_step`) pads every non-suffix round to `T=2` with a dummy token `0` (45 dummy
drafts + 13 suffix drafts = 58 proposed), rounding differently and diverging at token 5. On the reconfigured
development tree (`strata`), `STRATA_ENABLE_CUDA` was already cached `ON`, so `STRATA_Q4_OPT=1` turned ON (`245`
occurrences in `build.ninja`), non-suffix rounds ran at `T=1` (0 dummy drafts; 15 of 15 drafts were suffix drafts), and
the output matched llama.cpp 64 of 64.

The current `patches/strata-v0.2.28-gfx803.patch` fixes `engine/cmake/strata_geometry.cmake` so `STRATA_Q4_OPT=1` is
defined on the first configure as well. With that fix, a clean single-pass build reproduces the 64/64 llama.cpp match
under `STRATA_ARENA_PIN_GIB=none`, `STRATA_ARENA_PIN_GIB=none` with `--suffix-draft 0` (0/0 drafts), and
`STRATA_ARENA_HOSTMALLOC=1`; see `results/v2-verification/bench-v2-summary.txt`.

llama.cpp reference: Rome. The capital of Spain is Madrid. The capital of Germany is Berlin. The capital of Russia ...
strata (dev, Q4_OPT=1):    Rome. The capital of Spain is Madrid. The capital of Germany is Berlin. The capital of Russia ...
strata-verify (Q4_OPT=0):  Rome. The capital of Germany is Berlin. The capital of Spain is Madrid. The capital of Portugal is Lisbon. ...
