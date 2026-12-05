#!/bin/sh
# Trunk view, native pack and expert profile for one Qwen4-35B-A3B GGUF (Strata docs/QWEN4_35B.md).
# usage: 03-prepare-model.sh NAME /models/path/to/<quant>-00001-of-00002.gguf   (path as seen inside the container)
set -eu
NAME=$1; SHARD1=$2; O=/w/q4/$NAME
docker exec strata803 sh -c "mkdir -p $O && cd /w/strata && \
  python3 terminal/tools/qwen4_split_gguf.py --gguf $SHARD1 --out $O/trunk40.gguf && \
  python3 terminal/tools/iq_pack.py --gguf $O/trunk40.gguf --out $O/pack --compat-bf16 && \
  python3 terminal/tools/make_profile.py --no-base --n-layer 40 --n-expert 256 --out $O/expert-profile.bin"
