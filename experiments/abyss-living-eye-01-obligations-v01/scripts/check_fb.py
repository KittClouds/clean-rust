"""python -I -B check_fb.py <fb.json> <out json>: native-kernel intervals against exact cosines."""
import json, math, struct, sys
from pathlib import Path

B = Path(r"C:\orraenix-data\research-bundles\wild-body-admission-v01\vectors")
D = 768
load = lambda n: (lambda f: [f[i:i + D] for i in range(0, len(f), D)])(struct.unpack(f"<{(B / n).stat().st_size // 4}f", (B / n).read_bytes()))
X, Q = load("vectors_f32.bin"), load("w1_query_vectors_f32.bin")
ints = lambda v: [int(math.ldexp(x, 149)) for x in v]
XI = [ints(x) for x in X]
XN = [math.sqrt(sum(a * a for a in x) / (1 << 298)) for x in XI]
fromb = lambda b: struct.unpack("<d", struct.pack("<Q", b))[0]
checks = bad = 0
widths, need = [], []
for rec in json.loads(Path(sys.argv[1]).read_text()):
    qi = ints(Q[rec["query"]])
    qn = math.sqrt(sum(a * a for a in qi) / (1 << 298))
    cos = [sum(a * b for a, b in zip(qi, x)) / (1 << 298) / (qn * nx) for x, nx in zip(XI, XN)]
    lo, hi = [fromb(b) for b in rec["lo"]], [fromb(b) for b in rec["hi"]]
    for c, l, h in zip(cos, lo, hi):
        checks += 1
        bad += not (l - 1e-9 <= c <= h + 1e-9)
        widths.append(h - l)
    # rows that could still belong to the top ten given only these intervals
    tenth_lo = sorted(lo, reverse=True)[9]
    need.append(sum(h >= tenth_lo for h in hi))
widths.sort()
res = dict(rows=len(X), queries=len(Q), interval_checks=checks, violations=bad, median_width=widths[len(widths) // 2],
           max_width=widths[-1], rows_not_excluded_for_top10=dict(min=min(need), median=sorted(need)[len(need) // 2], max=max(need)))
Path(sys.argv[2]).write_text(json.dumps(res, indent=1), encoding="utf-8")
print(res)
