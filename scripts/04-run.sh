#!/bin/sh
# One greedy generation with the measured settings.
# usage: 04-run.sh NAME SHARD2 TOKENS_FILE [MAX_CONTEXT]   (SHARD2 and TOKENS_FILE as paths inside the container)
# Create TOKENS_FILE from text inside the container:
#   docker exec strata803 python3 -c "import sys; sys.path.insert(0, '/w/strata/terminal/tools'); \
#     from strata_tokenizer import Tokenizer; tk = Tokenizer.from_gguf('/w/q4/NAME/trunk40.gguf'); \
#     open('/w/prompt.tokens', 'w').write(','.join(map(str, tk.encode('Your prompt here'))))"
# Arena: STRATA_ARENA_PIN_GIB=none works for every quant. ARENA=hostmalloc uses the opt-in DMA path instead; it only
# fits arenas under the driver's ~13.25 GiB pinned cap (UD-Q2_K_XL yes, UD-IQ3_XXS falls back) and is slower on decode here.
# Pass SUFFIX_DRAFT=0 to disable prompt-lookup drafting (pure 1-token-per-round decode).
set -eu
if [ "$#" -lt 3 ]; then
  echo "usage: $0 NAME SHARD2 TOKENS_FILE [MAX_CONTEXT]" >&2
  exit 2
fi
DOCKER=${DOCKER:-docker}
CONTAINER=${CONTAINER:-strata803}
NAME=$1
SHARD2=$2
TOK=$3
CTX=${4:-65536}
O=/w/q4/$NAME
if [ "${ARENA:-none}" = hostmalloc ]; then
  ARENA_ENV=STRATA_ARENA_HOSTMALLOC=1
else
  ARENA_ENV=STRATA_ARENA_PIN_GIB=none
fi
$DOCKER exec "$CONTAINER" sh -eu -c '
  O=$1; SHARD2=$2; TOK=$3; CTX=$4; ARENA_ENV=$5; SUFFIX_DRAFT=$6
  [ -f "$SHARD2" ] || { echo "shard 2 not found inside container: $SHARD2" >&2; exit 1; }
  [ -f "$TOK" ] || { echo "tokens file not found inside container: $TOK" >&2; exit 1; }
  cd /w/strata
  export LD_LIBRARY_PATH=/opt/rocm/lib
  set -- ./build-803-q4/strata --pack "$O/pack" --native "$O/trunk40.gguf" --native-dense-gguf "$O/trunk40.gguf" \
    --ple-gguf "$SHARD2" --expert-profile "$O/expert-profile.bin" --expert-cache auto \
    --max-context "$CTX" --kv int8 --vram-reserve-mib 256 --spec 2 --prefill 4096 \
    --tokens-file "$TOK" --max-new 256
  if [ -n "$SUFFIX_DRAFT" ]; then
    set -- "$@" --suffix-draft "$SUFFIX_DRAFT"
  fi
  exec env "$ARENA_ENV" "$@"
' _ "$O" "$SHARD2" "$TOK" "$CTX" "$ARENA_ENV" "${SUFFIX_DRAFT:-}"
