#!/bin/sh
# Build the gfx803 ROCm runtime (patched ROCr + CLR) and rocBLAS from Schaka/rocm-gfx803, locally.
# Put Docker's image store on a big disk first (Docker 29 keeps images in containerd: /var/lib/containerd).
set -eu
SCHAKA_COMMIT=8a28235d7fa75af099e465285d166fa6fa36e137
DOCKER=${DOCKER:-docker}
WORK=${WORK:-$PWD/work}
mkdir -p "$WORK"
WORK=$(cd "$WORK" && pwd)
cd "$WORK"
[ -d rocm-gfx803 ] || git clone https://github.com/Schaka/rocm-gfx803.git
cd rocm-gfx803 && git checkout -q "$SCHAKA_COMMIT"
$DOCKER buildx bake rocblas --load --progress=plain
$DOCKER images | grep -q rocblas-builder || { echo "no rocblas-builder image after the bake" >&2; exit 1; }
