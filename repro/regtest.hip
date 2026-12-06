#include <hip/hip_runtime.h>
#include <sys/mman.h>
#include <cstdio>
#include <cstring>
#include <cstdlib>
// Repro: on gfx8 (40-bit GPU VA), hipHostRegister on an anonymous mmap range gets a different GPU-side
// address and hipMemcpy from it segfaults, by host pointer (default) or by device pointer ("devptr").
static void show_map(const void* p) {
  FILE* f = fopen("/proc/self/maps", "r"); char line[512]; unsigned long a = (unsigned long) p;
  while (fgets(line, sizeof line, f)) { unsigned long s, e; if (sscanf(line, "%lx-%lx", &s, &e) == 2 && s <= a && a < e) { printf("  map: %s", line); break; } }
  fclose(f);
}
int main(int argc, char** argv) {
  size_t gib = argc > 1 ? strtoul(argv[1], 0, 10) : 1; size_t n = gib << 30;
  bool use_devptr = argc > 2 && strcmp(argv[2], "devptr") == 0;
  unsigned char* p = (unsigned char*) mmap(nullptr, n, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  for (size_t i = 0; i < n; i += 4096) p[i] = (unsigned char) (i >> 12);
  printf("mmap %zu GiB at %p\n", gib, p); show_map(p); fflush(stdout);
  hipError_t e = hipHostRegister(p, n, hipHostRegisterPortable | hipHostRegisterMapped);
  printf("hipHostRegister rc=%d\n", e); show_map(p); fflush(stdout);
  void* dp = nullptr; e = hipHostGetDevicePointer(&dp, p, 0);
  printf("device pointer %p (%s, rc=%d)\n", dp, dp == p ? "same as host" : "DIFFERENT", e); fflush(stdout);
  unsigned long sum = 0; for (size_t i = 0; i < n; i += 4096) sum += p[i];
  printf("CPU read after register OK, checksum %lu\n", sum); fflush(stdout);
  unsigned char* d = nullptr; e = hipMalloc((void**) &d, 1 << 20);
  if (e != hipSuccess) { printf("hipMalloc rc=%d\n", e); return 1; }
  if (use_devptr) {
    e = hipMemcpy(d, (unsigned char*) dp + (n / 2), 1 << 20, hipMemcpyDeviceToDevice);
    printf("DMA from device pointer rc=%d\n", e);
  } else {
    e = hipMemcpy(d, p + (n / 2), 1 << 20, hipMemcpyHostToDevice);
    printf("DMA from host pointer rc=%d\n", e);
  }
  unsigned char back[4096]; e = hipMemcpy(back, d, 4096, hipMemcpyDeviceToHost);
  printf("data %s (rc=%d)\n", back[0] == p[n / 2] ? "OK" : "MISMATCH", e);
  return 0;
}
