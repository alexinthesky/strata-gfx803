#!/bin/sh
# Strata v0.2.28 + the gfx803 patch, built inside the rocBLAS image from step 1.
# Optional env: WORK (default $PWD/work), MODELS (default $WORK/models), IMAGE, CONTAINER (default strata803),
# DOCKER (default docker), JOBS (default 3).
set -eu
REPO=$(cd "$(dirname "$0")/.." && pwd)
DOCKER=${DOCKER:-docker}
CONTAINER=${CONTAINER:-strata803}
JOBS=${JOBS:-3}
IMAGE=${IMAGE:-ghcr.io/schaka/rocm-rocblas-builder:gfx803-rocm10.1}
WORK=${WORK:-$PWD/work}
mkdir -p "$WORK"
WORK=$(cd "$WORK" && pwd)
MODELS=${MODELS:-$WORK/models}
mkdir -p "$MODELS"
MODELS=$(cd "$MODELS" && pwd)

cd "$WORK"
[ -d strata ] || git clone --depth 1 --branch v0.2.28 https://github.com/Niko1221/Strata.git strata
cd strata
# Apply the patch, or stop: building an unpatched tree fails later with a less useful error.
if git apply --check "$REPO/patches/strata-v0.2.28-gfx803.patch" 2>/dev/null; then
  git apply "$REPO/patches/strata-v0.2.28-gfx803.patch"
elif git apply --reverse --check "$REPO/patches/strata-v0.2.28-gfx803.patch" 2>/dev/null; then
  echo "patch already applied"
else
  echo "the patch does not apply to this Strata tree (expected tag v0.2.28)" >&2
  exit 1
fi

# The usage() SIGSEGV: the help text carries a literal "3%" into fprintf's format,
# so every help/error path dies before printing its message.  See docs/SERVE.md.
if git apply --check "$REPO/patches/0002-strata-v0.2.28-usage-percent.patch" 2>/dev/null; then
  git apply "$REPO/patches/0002-strata-v0.2.28-usage-percent.patch"
elif git apply --reverse --check "$REPO/patches/0002-strata-v0.2.28-usage-percent.patch" 2>/dev/null; then
  echo "usage-percent patch already applied"
else
  echo "the usage-percent patch does not apply to this Strata tree (expected tag v0.2.28)" >&2
  exit 1
fi

V=$(getent group video | cut -d: -f3)
R=$(getent group render | cut -d: -f3)
$DOCKER rm -f "$CONTAINER" >/dev/null 2>&1 || true
$DOCKER run -d --name "$CONTAINER" --device=/dev/kfd --device=/dev/dri --group-add "$V" --group-add "$R" \
  --security-opt seccomp=unconfined --ipc=host --ulimit memlock=-1 \
  -v "$WORK":/w -v "$MODELS":/models:ro "$IMAGE" sleep infinity
$DOCKER exec "$CONTAINER" sh -eu -c \
  'DEBIAN_FRONTEND=noninteractive apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq ninja-build libdrm2 libdrm-amdgpu1 >/dev/null && pip3 install -q numpy regex'
$DOCKER exec "$CONTAINER" sh -eu -c '
  cd /w/strata
  cmake -S engine -B build-803-q4 -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DSTRATA_HIP_GFX906=ON -DCMAKE_HIP_ARCHITECTURES=gfx803 -DSTRATA_NATIVE_EXPERTS=ON -DSTRATA_BUILD_TESTS=OFF \
    -DSTRATA_GEOMETRY=q4_lite -DSTRATA_BUILD_INKLING=OFF -DSTRATA_BUILD_INKLING2=OFF \
    -DCMAKE_C_COMPILER=/opt/rocm/llvm/bin/clang -DCMAKE_CXX_COMPILER=/opt/rocm/llvm/bin/clang++
  ninja -C build-803-q4 -j "$1" strata
' _ "$JOBS"
