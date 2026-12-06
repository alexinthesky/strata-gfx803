#include <hip/hip_runtime.h>
#include <cstdio>
#include <cstdlib>
int main() {
  for (double g = 12.0; g <= 14.5; g += 0.25) {
    void* p = nullptr;
    hipError_t e = hipHostMalloc(&p, (size_t)(g * 1073741824.0), hipHostMallocPortable | hipHostMallocMapped);
    printf("hipHostMalloc %.2f GiB -> %s\n", g, e == hipSuccess ? "ok" : hipGetErrorString(e)); fflush(stdout);
    if (p) (void) hipHostFree(p); else (void) hipGetLastError();
  }
  return 0;
}
