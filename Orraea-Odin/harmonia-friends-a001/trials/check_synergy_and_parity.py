"""Independent adversarial checks and 3-way factorial synergy analysis for harmonia-friends-a001.

Usage:
    python -I -B trials/check_synergy_and_parity.py receipts/lives.csv [probe_1life.csv]
"""
import csv
import math
import sys
from collections import Counter, defaultdict

ARMS = ["INVENTS", "F", "P", "R", "RF", "RP", "FP", "RFP", "BY_CHANCE", "LESSON"]
LISTEN = 1024

def load(path):
    with open(path, newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))

rows = load(sys.argv[1])
assert len(rows) > 0, "empty lives CSV"

# 1. Optional exact parity check against 1-life probe (same SEED + i for i = 0..439)
if len(sys.argv) > 2:
    probe = load(sys.argv[2])
    assert len(rows) >= len(probe), "lives CSV shorter than probe"
    mismatches = 0
    for i, pr in enumerate(probe):
        lr = rows[i]
        if pr != lr:
            mismatches += 1
            if mismatches <= 5:
                diffs = [k for k in pr if pr[k] != lr.get(k)]
                print(f"PARITY_DIFF row={i} cols={diffs}")
    print(f"DUAL_RUN_PARITY checked={len(probe)} mismatches={mismatches}")
    assert mismatches == 0, f"parity mismatch count={mismatches}"

# 2. Convert ints & run strict invariants
for r in rows:
    for k in list(r.keys()):
        if k in ("tile", "kind", "world") or k.endswith(("_says", "_idea")):
            continue
        r[k] = int(r[k])
    assert 0 <= r["still_words"] <= 256
    assert 0 <= r["RFP_asked"] <= 8
    assert 0 <= r["BY_CHANCE_asked"] <= 8
    # When RFP_says == NO, RFP_new must be 0
    if r["RFP_says"] == "NO":
        assert r["RFP_new"] == 0, f"NO accepted on {r['tile']}/{r['world']}"
    # When RFP_new == 0, RFP score must equal organs baseline
    for a in ARMS:
        if r[f"{a}_new"] == 0:
            assert r[a] == r["organs"], f"{a} new=0 mismatch"
    # P alone has no candidates other than organs/no recipes -> must equal organs exactly
    assert r["P"] == r["organs"] and r["P_asked"] == 0, f"P alone changed organs on {r['tile']}/{r['world']}"

def paired_stats(q, vals):
    n = len(vals)
    m = sum(vals) / n
    var = sum((x - m) ** 2 for x in vals) / (n * max(n - 1, 1))
    se = math.sqrt(var)
    t = m / se if se > 0 else float("inf")
    return m, se, t

def group_by(key):
    g = defaultdict(list)
    for r in rows:
        g[r[key]].append(r)
    return g

# 3. Full 2x2x2 factorial main effects & interactions over {R, F, P}
# I3 = RFP - RF - RP - FP + R + F + P - organs (using percentage points)
print("\n=== 3-WAY FACTORIAL SYNERGY (percentage points, base=organs) ===")
print(f"{'subset':20s} {'n':>5s} {'R_eff':>8s} {'F_eff':>8s} {'P_eff':>8s} {'RF_int':>8s} {'RP_int':>8s} {'FP_int':>8s} {'RFP_I3':>14s}")
subsets = [("ALL", rows)] + [(k, group_by("kind")[k]) for k in ("WELL", "SHORT", "LONG", "LOT", "LOT_AND_RULE", "BEYOND")]
for label, q in subsets:
    if not q:
        continue
    k = 100.0 / LISTEN
    r_eff = sum((r["R"] - r["organs"]) * k for r in q) / len(q)
    f_eff = sum((r["F"] - r["organs"]) * k for r in q) / len(q)
    p_eff = sum((r["P"] - r["organs"]) * k for r in q) / len(q)
    rf_int = sum((r["RF"] - r["R"] - r["F"] + r["organs"]) * k for r in q) / len(q)
    rp_int = sum((r["RP"] - r["R"] - r["P"] + r["organs"]) * k for r in q) / len(q)
    fp_int = sum((r["FP"] - r["F"] - r["P"] + r["organs"]) * k for r in q) / len(q)
    i3_vals = [(r["RFP"] - r["RF"] - r["RP"] - r["FP"] + r["R"] + r["F"] + r["P"] - r["organs"]) * k for r in q]
    i3_m, i3_se, _ = paired_stats(q, i3_vals)
    print(f"{label:20s} {len(q):5d} {r_eff:+8.2f} {f_eff:+8.2f} {p_eff:+8.2f} {rf_int:+8.2f} {rp_int:+8.2f} {fp_int:+8.2f} {i3_m:+6.2f}+-{i3_se:4.2f}")

# 4. Prismatic vs BY_CHANCE (both accuracy and questions asked)
print("\n=== PRISMATIC VS BY_CHANCE (paired, positive = RFP better) ===")
for label, q in subsets:
    acc_d = [100.0 * (r["RFP"] - r["BY_CHANCE"]) / LISTEN for r in q]
    ask_d = [r["BY_CHANCE_asked"] - r["RFP_asked"] for r in q]
    am, ase, at = paired_stats(q, acc_d)
    qm, qse, qt = paired_stats(q, ask_d)
    wins = sum(1 for x in acc_d if x > 1.0)
    losses = sum(1 for x in acc_d if x < -1.0)
    print(f"{label:15s} n={len(q):4d} acc={am:+6.2f}+-{ase:4.2f}pp (t={at:+5.2f}, W/L={wins}/{losses}) | saved_Q={qm:+5.2f}+-{qse:4.2f} (t={qt:+5.2f})")

# 5. Repeated-word (still_words > 25) vs non-repeated on LOT_AND_RULE and SHORT
print("\n=== REPEATED-WORD & PER-TILE SUMMARY (RFP vs told & organs) ===")
tiles = group_by("tile")
for t in sorted(tiles.keys()):
    q = tiles[t]
    still_cnt = sum(1 for r in q if r["kind"] != "WELL" and r["still_words"] > 25)
    n_harmed = sum(1 for r in q if r["kind"] != "WELL")
    rfp = 100.0 * sum(r["RFP"] for r in q) / LISTEN / len(q)
    inv = 100.0 * sum(r["INVENTS"] for r in q) / LISTEN / len(q)
    told = 100.0 * sum(r["told"] for r in q) / LISTEN / len(q)
    print(f"  {t:18s} m={q[0]['met']} still>10%={still_cnt:2d}/{n_harmed} INV={inv:5.1f} RFP={rfp:5.1f} told={told:5.1f} gap={told-rfp:5.1f}")

print("\n=== CHECKERED & ROLLING & LEAK-THEN-LOT DIAGNOSTIC ===")
for wname in ("by lot then checkered", "by lot then rolling", "leaking then by lot"):
    q = group_by("world")[wname]
    hi_ok = sum(1 for r in q if r["RFP"] >= 512)
    helped = sum(1 for r in q if r["RFP"] - r["organs"] > 100)
    c = Counter(r["RFP_idea"] for r in q if r["RFP_new"] == 1)
    print(f"  {wname:24s} >=50%={hi_ok}/{len(q)} helped(>10pt)={helped}/{len(q)} top={c.most_common(4)}")

print("SYNERGY_AND_PARITY_OK=true")
