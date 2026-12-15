import json, statistics as st
from collections import defaultdict

RAW = "C:/code land/clean-rust/experiments/turboquant-refinery-r01-eq1-v04-attempt17/evidence/raw/"
B, D = "ENC-BASELINE", "ENC-DIRECT"
T = [json.loads(l) for l in open(RAW + "timing-v04.jsonl", encoding="utf-8")]

pairs = defaultdict(dict)
order = defaultdict(list)
for i, r in enumerate(T):
    key = (r["fixture_geometry"], r["fixture_rows"], r["bits"], r["workers"], r["repetition"])
    pairs[key][r["treatment"]] = r["elapsed_ns"]
    order[key].append(r["treatment"])

rec = []
for k, v in pairs.items():
    ratio = v[D] / v[B]
    rec.append(dict(key=k, ratio=ratio, direct_first=(order[k][0] == D), idx=None))

df = [x["ratio"] for x in rec if x["direct_first"]]
bf = [x["ratio"] for x in rec if not x["direct_first"]]
print("ORDER: direct-first pairs n=%d median ratio=%.4f | baseline-first pairs n=%d median ratio=%.4f"
      % (len(df), st.median(df), len(bf), st.median(bf)))

byrep = defaultdict(list)
for x in rec:
    byrep[x["key"][4]].append(x["ratio"])
print("DRIFT by repetition index:")
for k in sorted(byrep):
    print("  rep %d n=%d median ratio=%.4f" % (k, len(byrep[k]), st.median(byrep[k])))

# time-position drift: global call index of the pair's first call
first_idx = {}
for i, r in enumerate(T):
    key = (r["fixture_geometry"], r["fixture_rows"], r["bits"], r["workers"], r["repetition"])
    first_idx.setdefault(key, i)
ordered = sorted(rec, key=lambda x: first_idx[x["key"]])
q = len(ordered) // 4
for qi in range(4):
    seg = ordered[qi * q:(qi + 1) * q] if qi < 3 else ordered[3 * q:]
    print("  time quartile %d (pairs %d) median ratio=%.4f" % (qi + 1, len(seg), st.median([x["ratio"] for x in seg])))

print("\nRETAINED DELTA per cell (baseline values | direct values, distinct):")
AL = [json.loads(l) for l in open(RAW + "allocations-v04.jsonl", encoding="utf-8")]
rd = defaultdict(lambda: {B: set(), D: set()})
for r in AL:
    rd[(r["fixture_geometry"], r["rows"], r["bits"], r["workers"])][r["treatment"]].add(r["allocation"]["retained_delta"])
mismatch_cells = 0
for k in sorted(rd):
    b, d = sorted(rd[k][B]), sorted(rd[k][D])
    flag = "" if b == d else "  <-- differs"
    if b != d:
        mismatch_cells += 1
    print("  %s rows=%d bits=%d w=%d baseline=%s direct=%s%s" % (k[0], k[1], k[2], k[3], b, d, flag))
print("cells where retained-delta value sets differ between treatments:", mismatch_cells)

print("\nOUTLIER cell near_tied rows=256 bits=2 workers=8 raw elapsed_ns:")
for r in T:
    if r["fixture_geometry"] == "near_tied" and r["fixture_rows"] == 256 and r["bits"] == 2 and r["workers"] == 8:
        print("  %-13s rep=%d elapsed_ns=%d" % (r["treatment"], r["repetition"], r["elapsed_ns"]))
