#include <hip/hip_runtime.h>
#include <sys/mman.h>
#include <cstdio>
#include <cstring>
#include <cstdlib>
// Does hipHostRegister on gfx803 keep the CPU mapping of the registered range readable?
static void show_map(const void* p) {
  FILE* f = fopen("/proc/self/maps", "r"); char line[512]; unsigned long a = (unsigned long) p;
  while (fgets(line, sizeof line, f)) { unsigned long s, e; if (sscanf(line, "%lx-%lx", &s, &e) == 2 && s <= a && a < e) { printf("  map: %s", line); break; } }
  fclose(f);
}
int main(int argc, char** argv) {
  size_t gib = argc > 1 ? strtoul(argv[1], 0, 10) : 1; size_t n = gib << 30;
  unsigned char* p = (unsigned char*) mmap(nullptr, n, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  for (size_t i = 0; i < n; i += 4096) p[i] = (unsigned char) (i >> 12);
  printf("mmap %zu GiB at %p\n", gib, p); show_map(p); fflush(stdout);
  hipError_t e = hipHostRegister(p, n, hipHostRegisterPortable);
  printf("hipHostRegister rc=%d\n", e); show_map(p); fflush(stdout);
  void* dp = nullptr; hipHostGetDevicePointer(&dp, p, 0); printf("device pointer %p (%s)\n", dp, dp == p ? "same as host" : "DIFFERENT"); fflush(stdout);
  unsigned long sum = 0; for (size_t i = 0; i < n; i += 4096) sum += p[i];
  printf("CPU read after register OK, checksum %lu\n", sum); fflush(stdout);
  unsigned char* d; hipMalloc((void**) &d, 1 << 20);
  e = hipMemcpy(d, p + (n / 2), 1 << 20, hipMemcpyHostToDevice); printf("DMA from registered rc=%d\n", e);
  unsigned char back[4096]; hipMemcpy(back, d, 4096, hipMemcpyDeviceToHost); printf("data %s\n", back[0] == p[n / 2] ? "OK" : "MISMATCH");
  return 0;
}
