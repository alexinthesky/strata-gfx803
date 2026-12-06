import re, statistics as st, json, sys
lines = [l for l in open(sys.argv[1]) if l.startswith("RESULT")]
q2 = ["q2_64k_code1k","q2_64k_code8k","q2_64k_prose1k","q2_64k_prose1k_nosfx","q2_64k_prose8k","q2_64k_prose8k_nosfx"]
i3 = ["iq3_64k_code1k","iq3_64k_code8k","iq3_64k_prose1k","iq3_64k_prose1k_nosfx"]
h = ["q2_128k_code1k","q2_128k_code8k","q2_128k_prose1k","q2_128k_prose1k_nosfx"]
order = q2*3 + i3*3 + h*3
rows = {}
for name, l in zip(order, lines):
    g = lambda p: (m.group(1) if (m := re.search(p, l)) else None)
    rows.setdefault(name, []).append(dict(rc=g(r"rc=(\d+)"), vram=int(g(r"vram_peak_mib=(\d+)")), ram=int(g(r" ram_peak_mib=(\d+)")),
        dec=float(g(r"decode \d+ tokens in [\d.]+ ms -> ([\d.]+)")), pre=float(g(r"prefill \d+ tokens in [\d.]+ ms -> ([\d.]+)")),
        acc=g(r"drafts accepted (\d+ of \d+) \(")))
print(f"{'config':24} {'decode runs':24} {'med':>6} {'prefill runs':22} {'med':>6} vram_max ram_max  accepted")
for k in q2+i3+h:
    r = rows.get(k, [])
    if not r: continue
    d=[x['dec'] for x in r]; p=[x['pre'] for x in r]
    print(f"{k:24} {str(d):24} {st.median(d):6.2f} {str(p):22} {st.median(p):6.1f} {max(x['vram'] for x in r):8} {max(x['ram'] for x in r):7}  {[x['acc'] for x in r]} rc={[x['rc'] for x in r]}")
