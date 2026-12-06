#!/bin/bash
# host side: Strata round in strata803g, then llama.cpp on the host
O=/mnt/fast/build/gemini/opus
mkdir -p $O/logs
cp /mnt/fast/build/q4/q2kxl/bench/prose8000.txt /mnt/fast/build/gemini/prompts/prose8000.txt
sudo systemctl stop gdm ollama; sleep 5
echo "START $(date) base_vram=$(( $(cat /sys/class/drm/renderD128/device/mem_info_vram_used) >> 20 ))" > $O/status.txt
sudo docker exec strata803g sh /w/opus/strata-bench.sh >> $O/status.txt 2>&1
echo "STRATA_END $(date)" >> $O/status.txt
python3 $O/llama-prose.py >> $O/status.txt 2>&1
echo "ALL_DONE $(date)" >> $O/status.txt
