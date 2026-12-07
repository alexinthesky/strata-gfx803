# The OpenAI server on gfx803

`scripts/04-run.sh` drives the engine's `generate` path (token ids in, text out).  Strata
also ships an OpenAI-compatible server - `terminal/serve/server.py` (`/v1/models`,
`/v1/chat/completions`, `/v1/responses`, an Anthropic `/v1/messages`, tool calls, MCP) - and
it runs on this card once two things are fixed.  Both are needed: without them the engine
dies during start-up of the serve path.

Verified on an RX 580 8 GB (Polaris, gfx803), Ubuntu 26.04, ROCm 10.1 from
[Schaka/rocm-gfx803](https://github.com/Schaka/rocm-gfx803), Qwen4-35B-A3B UD-IQ4_XS.
Decode 22.3 tok/s through the server (wall, 256 tokens), prefill 213 tok/s, native tool
calls, 32768-token context.

## 1. The usage() SIGSEGV (engine, every build)

`engine/src/program/generate.cpp` prints its help through `fprintf(stderr, "...")`, and the
`--deterministic` description contains a literal percent sign: "Decode about 3% slower".
printf reads `% s` as a conversion and dereferences a garbage vararg.  So:

- `strata --help` segfaults (after printing part of the text);
- every error path that calls `usage()` - an unknown argument, "--tokens is required" -
  crashes before the reason reaches stderr, which hides the real problem.

`patches/0002-strata-v0.2.28-usage-percent.patch` escapes it (`3%%`); `scripts/02-build-strata.sh`
applies it after the gfx803 patch.  This is an upstream bug and is worth reporting to
[Niko1221/Strata](https://github.com/Niko1221/Strata) independently of gfx803.

## 2. The expert arena must not be pinned on gfx8

With the default arena the serve path segfaults right after `expert cache ... PROFILE`, in
`strata::core::ExpertCache::fill_slot_blocking` -> `hipMemcpy` -> libc.  On gfx8 (40-bit GPU
VA) a registered `mmap` range receives a different GPU address, and copies out of it crash
in the runtime - the same reason the CLI recipe uses `STRATA_ARENA_PIN_GIB=none`.  The
engine reads it from the environment, so a server config must carry it:

```json
"env": { "STRATA_ARENA_PIN_GIB": "none" }
```

`STRATA_ARENA_HOSTMALLOC=1` is the other arm; it decodes more slowly on short prompts.

## Config

```json
{
  "exe": "/w/strata/build-803-q4/strata",
  "args": ["--pack", "/w/q4/UD-IQ4_XS/pack",
           "--native", "/w/q4/UD-IQ4_XS/trunk40.gguf",
           "--native-dense-gguf", "/w/q4/UD-IQ4_XS/trunk40.gguf",
           "--ple-gguf", "/models/Qwen4-35B-A3B-UD-IQ4_XS-00002-of-00002.gguf",
           "--expert-profile", "/w/q4/UD-IQ4_XS/expert-profile.bin",
           "--kv", "int8", "--spec", "2", "--prefill", "4096",
           "--max-context", "32768", "--vram-reserve-mib", "256"],
  "cwd": "/w/strata",
  "tokenizer": "/w/q4/UD-IQ4_XS/pack/tokenizer",
  "model_name": "qwen4exp_q4_lite",
  "log": "/w/engine.log",
  "env": { "STRATA_ARENA_PIN_GIB": "none" }
}
```

`model_name` must be the q4-lite build name (`qwen4exp_q4_lite`) so `terminal/serve/qwen4_kind.py`
takes the `.strata` path.  The server starts the engine as `[exe, "--serve", *args]`.

## Run

```sh
# dependencies the release installs into .venv; a bare image needs them too
docker exec strata803 pip3 install -q --break-system-packages -r /w/strata/terminal/requirements.txt
docker exec strata803 apt-get install -y -qq libdrm2 libdrm-amdgpu1

docker exec strata803 sh -c 'cd /w/strata/terminal && LD_LIBRARY_PATH=/opt/rocm/lib \
  PYTHONPATH=/w/strata/terminal python3 serve/server.py --engine strata \
  --config /w/cfg.json --host 0.0.0.0 --port 8090'
```

The container needs `--device=/dev/kfd --device=/dev/dri` and the `video`/`render` groups,
as `scripts/02-build-strata.sh` already sets.  Publish the port (`-p 8090:8090`) before a
client off the host can reach it.

## What degrades without a fix

The engine reports no image support, so the server starts without the picture reader
(`NO_IMAGES_NOTE`) - vision is optional, not required.  MTP is not taken by this build
(`NO_MTP_NOTE`); the `--spec 2` prompt-lookup drafting is what runs instead.
