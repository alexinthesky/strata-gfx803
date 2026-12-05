#!/bin/sh
# One greedy generation with the measured settings.
# usage: 04-run.sh NAME SHARD2 TOKENS_FILE [MAX_CONTEXT]   (SHARD2 and TOKENS_FILE as paths inside the container)
# Arena: STRATA_ARENA_PIN_GIB=none works for every quant. ARENA=hostmalloc uses the opt-in DMA path instead; it only
# fits arenas under the driver's ~13.25 GiB pinned cap (UD-Q2_K_XL yes, UD-IQ3_XXS no) and is not faster on this card.
set -eu
NAME=$1; SHARD2=$2; TOK=$3; CTX=${4:-65536}; O=/w/q4/$NAME
if [ "${ARENA:-none}" = hostmalloc ]; then ARENA_ENV=STRATA_ARENA_HOSTMALLOC=1; else ARENA_ENV=STRATA_ARENA_PIN_GIB=none; fi
docker exec strata803 sh -c "cd /w/strata && export LD_LIBRARY_PATH=/opt/rocm/lib $ARENA_ENV && \
  ./build-803-q4/strata --pack $O/pack --native $O/trunk40.gguf --native-dense-gguf $O/trunk40.gguf --ple-gguf $SHARD2 \
  --expert-profile $O/expert-profile.bin --expert-cache auto --max-context $CTX --kv int8 --vram-reserve-mib 256 \
  --spec 2 --prefill 4096 --tokens-file $TOK --max-new 256"
