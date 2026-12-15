import json, random, statistics as st, math
from collections import defaultdict

RAW = "C:/code land/clean-rust/experiments/turboquant-refinery-r01-eq1-v04-attempt17/evidence/raw/"
B, D = "ENC-BASELINE", "ENC-DIRECT"

T = [json.loads(l) for l in open(RAW + "timing-v04.jsonl", encoding="utf-8")]
print("timing records:", len(T), "keys:", sorted(T[0].keys()))

cell = defaultdict(lambda: {B: {}, D: {}})
pair_order = defaultdict(list)
for i, r in enumerate(T):
    key = (r["fixture_geometry"], r["fixture_rows"], r["bits"], r["workers"], r["repetition"])
    pair_order[key].append(r["treatment"])
    cell[key[:4]][r["treatment"]][r["repetition"]] = r["elapsed_ns"]

direct_first = sum(1 for v in pair_order.values() if v[0] == D)
print("pairs:", len(pair_order), "direct-first:", direct_first, "baseline-first:", len(pair_order) - direct_first)

tot_b = sum(r["elapsed_ns"] for r in T if r["treatment"] == B) / 1e9
tot_d = sum(r["elapsed_ns"] for r in T if r["treatment"] == D) / 1e9
print("aggregate seconds baseline=%.6f direct=%.6f change=%.4f%%" % (tot_b, tot_d, 100 * (tot_d / tot_b - 1)))

rows = []
for ck in sorted(cell):
    b, d = cell[ck][B], cell[ck][D]
    reps = sorted(set(b) & set(d))
    mb = st.median([b[k] for k in reps]); md = st.median([d[k] for k in reps])
    pr = {k: d[k] / b[k] for k in reps}
    rows.append(dict(geom=ck[0], rows=ck[1], bits=ck[2], workers=ck[3], n=len(reps),
                     ratio=md / mb, pairs=pr, sb=sum(b[k] for k in reps), sd=sum(d[k] for k in reps)))

ratios = [r["ratio"] for r in rows]
print("cells:", len(rows), "median cell ratio=%.7f" % st.median(ratios),
      "change=%.4f%%" % (100 * (st.median(ratios) - 1)),
      "slower=%d faster=%d" % (sum(x > 1 for x in ratios), sum(x < 1 for x in ratios)))
print("cell reps per cell:", sorted(set(r["n"] for r in rows)))

def sign_p(k, n):
    tail = sum(math.comb(n, i) for i in range(0, k + 1)) / 2 ** n
    return min(1.0, 2 * tail)

n_slow = sum(x > 1 for x in ratios); n_fast = sum(x < 1 for x in ratios)
print("cell sign test: fast %d/%d, two-sided p=%.3g" % (n_fast, n_fast + n_slow, sign_p(min(n_fast, n_slow), n_fast + n_slow)))

rng = random.Random(20261205)
N = 10000
boot_cells = []
for _ in range(N):
    samp = [rows[rng.randrange(len(rows))] for _ in range(len(rows))]
    boot_cells.append(st.median([s["ratio"] for s in samp]))
boot_cells.sort()
print("bootstrap over cells (median of cell ratios): 95%% CI [%.4f, %.4f]" % (boot_cells[int(0.025 * N)], boot_cells[int(0.975 * N)]))

boot_reps = []
for _ in range(N):
    cr = []
    for r in rows:
        vals = list(r["pairs"].values())
        samp = [vals[rng.randrange(len(vals))] for _ in vals]
        cr.append(st.median(samp))
    boot_reps.append(st.median(cr))
boot_reps.sort()
print("bootstrap over repetitions within cells: 95%% CI [%.4f, %.4f]" % (boot_reps[int(0.025 * N)], boot_reps[int(0.975 * N)]))

all_pairs = [v for r in rows for v in r["pairs"].values()]
pw = sum(1 for v in all_pairs if v < 1)
print("paired observations: %d, direct faster in %d (%.1f%%), median paired ratio=%.4f" %
      (len(all_pairs), pw, 100 * pw / len(all_pairs), st.median(all_pairs)))

def stratum(name, keyf):
    groups = defaultdict(list)
    for r in rows:
        groups[keyf(r)].append(r)
    print("\nBy", name)
    for g in sorted(groups):
        gr = groups[g]
        rs = [x["ratio"] for x in gr]
        agg = sum(x["sd"] for x in gr) / sum(x["sb"] for x in gr)
        print("  %-10s cells=%2d median_ratio=%.4f (%+.2f%%) slower=%2d agg=%+.2f%%" %
              (str(g), len(gr), st.median(rs), 100 * (st.median(rs) - 1), sum(x > 1 for x in rs), 100 * (agg - 1)))

stratum("population (rows)", lambda r: r["rows"])
stratum("precision (bits)", lambda r: r["bits"])
stratum("workers", lambda r: r["workers"])
stratum("geometry", lambda r: r["geom"])

print("\nPer-cell detail (ratio, slower if >1):")
for r in rows:
    print("  %-11s rows=%5d bits=%d w=%d n=%d ratio=%.4f paired_wins=%d/%d" %
          (r["geom"], r["rows"], r["bits"], r["workers"], r["n"], r["ratio"],
           sum(1 for v in r["pairs"].values() if v < 1), len(r["pairs"])))

LC = [json.loads(l) for l in open(RAW + "lifecycle-v04.jsonl", encoding="utf-8")]
print("\nlifecycle records:", len(LC), "keys:", sorted(LC[0].keys()))
lk = [k for k in LC[0] if k.endswith("_ns")]
lcd = defaultdict(lambda: {B: {}, D: {}})
for r in LC:
    lcd[(r["geometry"], r["rows"], r["bits"], r["workers"], r["repetition"])][r["treatment"]] = r
for k in lk:
    rr = []
    for key, v in lcd.items():
        if B in v and D in v and k in v[B] and k in v[D]:
            rr.append(v[D][k] / v[B][k])
    if rr:
        print("  lifecycle %-30s pairs=%d median direct/baseline=%.4f (%+.2f%%)" %
              (k, len(rr), st.median(rr), 100 * (st.median(rr) - 1)))

AL = [json.loads(l) for l in open(RAW + "allocations-v04.jsonl", encoding="utf-8")]
ad = defaultdict(lambda: {B: [], D: []})
for r in AL:
    ad[(r["fixture_geometry"], r["rows"], r["bits"], r["workers"])][r["treatment"]].append(r["allocation"])
print("\nallocation cells:", len(ad))
arows = []
for ck, v in sorted(ad.items()):
    rb = st.median([a["requested_bytes"] for a in v[B]]); rd = st.median([a["requested_bytes"] for a in v[D]])
    pb = st.median([a["peak_increment"] for a in v[B]]); pd = st.median([a["peak_increment"] for a in v[D]])
    arows.append(dict(rows=ck[1], bits=ck[2], workers=ck[3], req=100 * (1 - rd / rb), peak=100 * (1 - pd / pb),
                      ret_same=all(a["retained_delta"] == v[B][0]["retained_delta"] for a in v[B] + v[D])))
print("median requested reduction=%.4f%% peak reduction=%.4f%%" %
      (st.median([x["req"] for x in arows]), st.median([x["peak"] for x in arows])))
for key, name in [("rows", "population"), ("bits", "precision"), ("workers", "workers")]:
    g = defaultdict(list)
    for x in arows:
        g[x[key]].append(x)
    for k2 in sorted(g):
        print("  alloc by %s=%s: req=%.2f%% peak=%.2f%% (cells %d)" %
              (name, k2, st.median([x["req"] for x in g[k2]]), st.median([x["peak"] for x in g[k2]]), len(g[k2])))
print("retained delta identical within cells:", all(x["ret_same"] for x in arows))
