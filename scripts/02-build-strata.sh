#!/bin/sh
# Strata v0.2.28 + the gfx803 patch, built inside the rocBLAS image from step 1.
set -eu
WORK=${WORK:-$PWD/work}; REPO=$(cd "$(dirname "$0")/.." && pwd)
IMAGE=${IMAGE:-ghcr.io/schaka/rocm-rocblas-builder:gfx803-rocm10.1}
cd "$WORK"
[ -d strata ] || git clone --depth 1 --branch v0.2.28 https://github.com/Niko1221/Strata.git strata
cd strata
# Apply the patch, or stop: building an unpatched tree fails later with a less useful error.
if git apply --check "$REPO/patches/strata-v0.2.28-gfx803.patch" 2>/dev/null; then
  git apply "$REPO/patches/strata-v0.2.28-gfx803.patch"
elif git apply --reverse --check "$REPO/patches/strata-v0.2.28-gfx803.patch" 2>/dev/null; then
  echo "patch already applied"
else
  echo "the patch does not apply to this Strata tree (expected tag v0.2.28)" >&2; exit 1
fi
V=$(getent group video | cut -d: -f3); R=$(getent group render | cut -d: -f3)
docker rm -f strata803 >/dev/null 2>&1 || true
docker run -d --name strata803 --device=/dev/kfd --device=/dev/dri --group-add "$V" --group-add "$R" \
  --security-opt seccomp=unconfined --ipc=host --ulimit memlock=-1 -v "$WORK":/w -v "${MODELS:-$WORK/models}":/models "$IMAGE" sleep infinity
docker exec strata803 sh -c 'apt-get update -qq && apt-get install -y -qq ninja-build libdrm2 libdrm-amdgpu1 >/dev/null && pip3 install -q numpy regex'
docker exec strata803 sh -c 'cd /w/strata && cmake -S engine -B build-803-q4 -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DSTRATA_HIP_GFX906=ON -DCMAKE_HIP_ARCHITECTURES=gfx803 -DSTRATA_NATIVE_EXPERTS=ON -DSTRATA_BUILD_TESTS=OFF \
  -DSTRATA_GEOMETRY=q4_lite -DSTRATA_BUILD_INKLING=OFF -DSTRATA_BUILD_INKLING2=OFF \
  -DCMAKE_C_COMPILER=/opt/rocm/llvm/bin/clang -DCMAKE_CXX_COMPILER=/opt/rocm/llvm/bin/clang++ && ninja -C build-803-q4 -j3 strata'
