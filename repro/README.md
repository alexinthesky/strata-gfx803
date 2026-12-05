# Standalone repros (gfx803, ROCm 10.1 with the Schaka/rocm-gfx803 runtime)

Build inside the gfx803 image: `hipcc --offload-arch=gfx803 regtest.hip -o regtest` (same for `hmlimit.hip`).

- `regtest.hip [GiB]`: maps anonymous memory, registers it with `hipHostRegister`, and reports the device pointer and a
  copy from it. On the RX 580 the registration succeeds and CPU reads stay fine, but the device pointer differs from
  the host pointer and the `hipMemcpy` from the registered range crashes the process. This is why Strata's registered
  expert arena crashes on gfx8, and why `STRATA_ARENA_PIN_GIB=none` (no registration) runs.
- `hmlimit.hip`: asks `hipHostMalloc` for 12 to 14.5 GiB in 0.25 GiB steps. On the tested box (16 GB RAM) 13.25 GiB
  succeeds and 13.5 GiB is refused: the ceiling for the opt-in `STRATA_ARENA_HOSTMALLOC=1` arena.
