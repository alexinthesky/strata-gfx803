# Rerun 6 Dec 2026: llama.cpp (same binary and args as M-G4-q2kxl-64k-headless) on the SAME prose token ids Strata uses
import json, os, subprocess, threading, time, urllib.request
BIN = os.path.expanduser("~/llama.cpp/build-q4/bin/llama-server")
M = "/mnt/fast/llm-models/qwen4-35b/UD-Q2_K_XL/Qwen4-35B-A3B-UD-Q2_K_XL-00001-of-00002.gguf"
ARGS = ["-c", "65536", "--n-cpu-moe", "27", "-ngl", "999", "-ot", "per_layer_token_embd=CPU", "--load-mode", "mmap",
        "--lazy-mode", "on", "-fa", "on", "--fit", "off", "-t", "4", "-ub", "2048", "-ctk", "q8_0", "-ctv", "q8_0"]
PORT = 8099
OUT = "/mnt/fast/build/gemini/opus"
VRAM = os.path.realpath("/sys/class/drm/renderD128/device") + "/mem_info_vram_used"
rd = lambda: int(open(VRAM).read()) >> 20
def ram():
    m = {l.split(":")[0]: int(l.split()[1]) for l in open("/proc/meminfo")}
    return (m["MemTotal"] - m["MemAvailable"]) // 1024
def ids(f): return [int(x) for x in open(f).read().replace("\n", "").split(",") if x.strip()]
P = {"prose1k": ids(OUT + "/../prompts/prose1000.txt"), "prose8k": ids(OUT + "/../prompts/prose8000.txt")}
def post(path, body):
    req = urllib.request.Request(f"http://127.0.0.1:{PORT}{path}", json.dumps(body).encode(), {"Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(req, timeout=3600))
res_f = open(OUT + "/llama-prose.jsonl", "a")
for run in (1, 2, 3):
    base = rd(); peak = {"v": 0, "r": 0}; stop = False
    logf = open(f"{OUT}/logs/llama-prose-run{run}.log", "w")
    proc = subprocess.Popen([BIN, "--port", str(PORT), "--host", "127.0.0.1", "-np", "1", "--no-webui", "-m", M] + ARGS, stdout=logf, stderr=subprocess.STDOUT)
    def poll():
        while not stop:
            peak["v"] = max(peak["v"], rd()); peak["r"] = max(peak["r"], ram()); time.sleep(0.5)
    th = threading.Thread(target=poll); th.start()
    t = time.time()
    while True:
        try:
            if json.load(urllib.request.urlopen(f"http://127.0.0.1:{PORT}/health", timeout=2)).get("status") == "ok": break
        except Exception: pass
        if proc.poll() is not None or time.time() - t > 1800: break
        time.sleep(1)
    row = {"label": f"opus-llama-prose-run{run}", "base_vram_mib": base, "load_s": round(time.time() - t, 1), "rows": []}
    post("/completion", {"prompt": P["prose8k"][:500], "n_predict": 32, "temperature": 0, "cache_prompt": False})
    for k in ("prose1k", "prose8k"):
        peak["v"] = 0; peak["r"] = 0
        r = post("/completion", {"prompt": P[k], "n_predict": 256, "temperature": 0, "cache_prompt": False, "ignore_eos": True, "return_tokens": True})
        tm = r["timings"]
        row["rows"].append({"prompt": k, "n_prompt": tm["prompt_n"], "n_gen": tm["predicted_n"], "prefill_tps": round(tm["prompt_per_second"], 1),
                            "decode_tps": round(tm["predicted_per_second"], 2), "vram_peak_mib": peak["v"] - base, "vram_peak_total_mib": peak["v"],
                            "ram_peak_mib": peak["r"], "tokens": r.get("tokens", [])[:64]})
    stop = True; th.join(); proc.terminate(); proc.wait(timeout=60); time.sleep(10)
    res_f.write(json.dumps(row) + "\n"); res_f.flush()
    print("LLAMA run", run, [(x["prompt"], x["decode_tps"], x["prefill_tps"], x["vram_peak_mib"]) for x in row["rows"]], flush=True)
