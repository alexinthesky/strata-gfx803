# Standalone repros (gfx803, ROCm 10.1 with the Schaka/rocm-gfx803 runtime)

Build inside the gfx803 image: `hipcc --offload-arch=gfx803 regtest.hip -o regtest` (same for `hmlimit.hip`).
Run with `LD_LIBRARY_PATH=/opt/rocm/lib`.

- `regtest.hip [GiB] [devptr]`: maps anonymous memory, registers it with `hipHostRegister`
  (`hipHostRegisterPortable | hipHostRegisterMapped`, matching Strata), and reports the device pointer and a copy from
  it. On the RX 580 the registration succeeds and CPU reads stay fine, but the device pointer (`0x500e00000` in our run)
  differs from the host pointer (`0x76...`) and `hipMemcpy` crashes the process with SIGSEGV, both by host pointer
  (`./regtest 1`) and by device pointer (`./regtest 1 devptr`). This is why Strata's registered expert arena crashes on
  gfx8, and why `STRATA_ARENA_PIN_GIB=none` (no registration) runs.
- `hmlimit.hip`: asks `hipHostMalloc` for 12 to 14.5 GiB in 0.25 GiB steps. On the tested box (16 GB RAM, 15.06 GiB
  usable) 13.25 GiB succeeds and 13.5 GiB is refused (`out of memory`): the ceiling for the opt-in
  `STRATA_ARENA_HOSTMALLOC=1` arena (same ceiling with `hipHostMallocCoherent`, which Strata's `strata_host_alloc` adds
  for mapped allocations).
