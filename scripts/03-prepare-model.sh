#!/bin/sh
# Trunk view, native pack and expert profile for one Qwen4-35B-A3B GGUF (Strata docs/QWEN4_35B.md).
# usage: 03-prepare-model.sh NAME /models/path/to/<quant>-00001-of-00002.gguf   (path as seen inside the container)
set -eu
if [ "$#" -lt 2 ]; then
  echo "usage: $0 NAME /models/path/to/<quant>-00001-of-00002.gguf" >&2
  exit 2
fi
DOCKER=${DOCKER:-docker}
CONTAINER=${CONTAINER:-strata803}
NAME=$1
SHARD1=$2
O=/w/q4/$NAME
$DOCKER exec "$CONTAINER" sh -eu -c '
  O=$1; SHARD1=$2
  [ -f "$SHARD1" ] || { echo "shard 1 not found inside container: $SHARD1" >&2; exit 1; }
  mkdir -p "$O" && cd /w/strata
  python3 terminal/tools/qwen4_split_gguf.py --gguf "$SHARD1" --out "$O/trunk40.gguf"
  python3 terminal/tools/iq_pack.py --gguf "$O/trunk40.gguf" --out "$O/pack" --compat-bf16
  python3 terminal/tools/make_profile.py --no-base --n-layer 40 --n-expert 256 --out "$O/expert-profile.bin"
' _ "$O" "$SHARD1"
