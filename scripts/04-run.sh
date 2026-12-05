#!/bin/sh
# One greedy generation with the measured settings. usage: 04-run.sh NAME SHARD2 TOKENS_FILE [MAX_CONTEXT]
set -eu
NAME=$1; SHARD2=$2; TOK=$3; CTX=${4:-65536}; O=/w/q4/$NAME
docker exec strata803 sh -c "cd /w/strata && export LD_LIBRARY_PATH=/opt/rocm/lib STRATA_ARENA_HOSTMALLOC=1 && \
  ./build-803-q4/strata --pack $O/pack --native $O/trunk40.gguf --native-dense-gguf $O/trunk40.gguf --ple-gguf $SHARD2 \
  --expert-profile $O/expert-profile.bin --expert-cache auto --max-context $CTX --kv int8 --vram-reserve-mib 256 \
  --spec 2 --prefill 4096 --tokens-file $TOK --max-new 256"
