# v2-bench: medians of 3, current patch (6 Dec 2026)

RX 580 8 GB, i5-6600, 16 GB DDR4-2133, Ubuntu 26.04, headless (display manager and other GPU users stopped, 13 MiB of
VRAM in use before each run). Strata v0.2.28 + `patches/strata-v0.2.28-gfx803.patch` (single-pass configure,
`STRATA_Q4_OPT=1`), `STRATA_ARENA_PIN_GIB=none`, `--kv int8 --spec 2 --prefill 4096 --max-new 256`.

- `strata-bench.sh`: the Strata runs (3 starts each, in a fixed order); `all.sh`: the host side.
- `strata-summary.txt`: one RESULT line per run, in run order. `parse.py` maps them to configurations and writes
  `medians.txt`. Log file names after the first of each set end in a RAM figure instead of the run number (a variable
  clash in the script); the order in `strata-summary.txt` is the reference.
- `llama-prose.py` / `llama-prose.jsonl`: llama.cpp b12974 (Vulkan), the same flags as the 4 Dec code-prompt runs,
  3 fresh starts on the same prose token ids, first 64 output tokens kept for the token comparison. Note:
  `llama-prose.py` warmed up with 500 tokens (compared to 2,000 tokens in the 4 Dec code script), so 1K prose prefill
  (86 tok/s) and early 1K decode were probably still slowed by cold lazy-mmap pages before the 8K prose run warmed up (198 to 205 tok/s
  over its first 2K tokens, 13.9 tok/s decode).
- VRAM peaks are whole-card readings of `mem_info_vram_used` (idle base included). RAM is system-wide
  MemTotal minus MemAvailable, in MiB.
