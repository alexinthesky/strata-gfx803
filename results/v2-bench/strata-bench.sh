#!/bin/sh
# Rerun 6 Dec 2026: v2 build (STRATA_Q4_OPT on), medians of 3, PIN_GIB=none
export LD_LIBRARY_PATH=/opt/rocm/lib
BIN=/w/build-v2/strata
P=/w/prompts
D=$(readlink -f /sys/class/drm/renderD128/device)
OUT=/w/opus/logs
mkdir -p "$OUT"
R=/w/opus/strata-summary.txt
: > "$R"
run_one() {
  name=$1; odir=$2; s2=$3; tok=$4; ctx=$5; extra=$6
  L=$OUT/$name.log; peak=0; rampeak=0
  STRATA_ARENA_PIN_GIB=none timeout 1800 "$BIN" --pack "$odir/pack" --native "$odir/trunk40.gguf" --native-dense-gguf "$odir/trunk40.gguf" \
    --ple-gguf "$s2" --expert-profile "$odir/expert-profile.bin" --expert-cache auto \
    --max-context "$ctx" --kv int8 --vram-reserve-mib 256 --spec 2 --prefill 4096 \
    --tokens-file "$tok" --max-new 256 $extra > "$L" 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    v=$(( $(cat "$D/mem_info_vram_used") >> 20 )); [ "$v" -gt "$peak" ] && peak=$v
    r=$(awk "/MemTotal/{t=\$2}/MemAvailable/{a=\$2}END{print int((t-a)/1024)}" /proc/meminfo); [ "$r" -gt "$rampeak" ] && rampeak=$r
    sleep 0.5
  done
  wait "$pid"; rc=$?
  echo "RESULT $name rc=$rc vram_peak_mib=$peak ram_peak_mib=$rampeak | $(grep -E '^(speculation|suffix drafts|decode|prefill) ' "$L" | tr -s ' ' | tr '\n' ' ')" >> "$R"
  sleep 5
}
Q2O=/w/q4/UD-Q2_K_XL
Q2S2=/models/qwen4-35b/UD-Q2_K_XL/Qwen4-35B-A3B-UD-Q2_K_XL-00002-of-00002.gguf
I3O=/w/q4/UD-IQ3_XXS
I3S2=/models/qwen4-35b/UD-IQ3_XXS/Qwen4-35B-A3B-UD-IQ3_XXS-00002-of-00002.gguf
for r in 1 2 3; do
  run_one q2_64k_code1k_r$r        "$Q2O" "$Q2S2" "$P/p1000.txt"      65536 ""
  run_one q2_64k_code8k_r$r        "$Q2O" "$Q2S2" "$P/p8000.txt"      65536 ""
  run_one q2_64k_prose1k_r$r       "$Q2O" "$Q2S2" "$P/prose1000.txt"  65536 ""
  run_one q2_64k_prose1k_nosfx_r$r "$Q2O" "$Q2S2" "$P/prose1000.txt"  65536 "--suffix-draft 0"
  run_one q2_64k_prose8k_r$r       "$Q2O" "$Q2S2" "$P/prose8000.txt"  65536 ""
  run_one q2_64k_prose8k_nosfx_r$r "$Q2O" "$Q2S2" "$P/prose8000.txt"  65536 "--suffix-draft 0"
done
for r in 1 2 3; do
  run_one iq3_64k_code1k_r$r        "$I3O" "$I3S2" "$P/p1000.txt"     65536 ""
  run_one iq3_64k_code8k_r$r        "$I3O" "$I3S2" "$P/p8000.txt"     65536 ""
  run_one iq3_64k_prose1k_r$r       "$I3O" "$I3S2" "$P/prose1000.txt" 65536 ""
  run_one iq3_64k_prose1k_nosfx_r$r "$I3O" "$I3S2" "$P/prose1000.txt" 65536 "--suffix-draft 0"
done
for r in 1 2 3; do
  run_one q2_128k_code1k_r$r        "$Q2O" "$Q2S2" "$P/p1000.txt"     131072 ""
  run_one q2_128k_code8k_r$r        "$Q2O" "$Q2S2" "$P/p8000.txt"     131072 ""
  run_one q2_128k_prose1k_r$r       "$Q2O" "$Q2S2" "$P/prose1000.txt" 131072 ""
  run_one q2_128k_prose1k_nosfx_r$r "$Q2O" "$Q2S2" "$P/prose1000.txt" 131072 "--suffix-draft 0"
done
echo STRATA_DONE >> "$R"
