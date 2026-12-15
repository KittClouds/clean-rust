"""ROB-03C C2/C3 gate evaluation (applies ROB03C_C2_C3_PREREGISTRATION_V01.md). Reads a namr_c2 output file.

Usage: python -I rob03c_c2_c3_gate.py <namr_c2_output.json> <partition-filter: development|fresh-audit> <receipt-out.json>
"""
import json, sys, collections

src, part, out = sys.argv[1], sys.argv[2], sys.argv[3]
d = json.load(open(src, encoding="utf-8"))
rows = [r for r in d["rows"] if r["refusal"] is None and r["partition"] == part]
roots = collections.OrderedDict()
for r in rows:
    w = r["world"]
    s = roots.setdefault(w, dict(queries=0, strong_queries=0, sumG_N=0, sumG_L=0, sumU=0, sumR=0, sumH=0,
                                 choice_queries=0, sumM=0, sumG_greedy=0, sumRandMed=0, greedy_queries=0,
                                 beyond=0, strong_beyond=0, collided_strong=0, u_violations=0, parity_fail=0))
    s["queries"] += 1
    s["parity_fail"] += (not r["parity_ok"])
    if r["n_strong_in_p"] > 0:
        s["strong_queries"] += 1
        s["sumG_N"] += r["G_N"]; s["sumG_L"] += r["G_L"]; s["sumU"] += r["U"]
        s["sumR"] += r["G_L"] - r["G_N"]; s["sumH"] += r["U"] - r["G_N"]
    s["u_violations"] += int(r["G_L"] > r["U"] or r["G_N"] > r["U"])
    s["beyond"] += r["beyond"]; s["strong_beyond"] += r["strong_beyond"]; s["collided_strong"] += r["collided_strong"]
    if r["G_greedy"] is not None:
        s["greedy_queries"] += 1
        s["sumM"] += r["G_greedy"] - r["G_N"]
        s["sumG_greedy"] += r["G_greedy"]
        s["sumRandMed"] += r["G_random_med"]
    s["choice_queries"] += int(r["admitted"] > 24)

table = {}
for w, s in roots.items():
    s["recovery_positive"] = s["sumR"] > 0
    s["headroom_positive"] = s["sumH"] > 0
    s["C2_root_pass"] = bool(s["recovery_positive"] and s["headroom_positive"])
    s["observation_positive"] = bool(s["sumM"] > 0 and s["sumG_greedy"] > s["sumRandMed"])
    s["C3_root_pass"] = bool(s["observation_positive"])
    table[w] = s

summary = dict(
    partition=part,
    roots=len(table),
    u_violations=sum(s["u_violations"] for s in table.values()),
    parity_fail=sum(s["parity_fail"] for s in table.values()),
    C2_recovery_and_headroom_roots=[w for w, s in table.items() if s["C2_root_pass"]],
    C3_observation_roots=[w for w, s in table.items() if s["C3_root_pass"]],
    C2_gate=len([w for w, s in table.items() if s["C2_root_pass"]]) >= 2,
    C3_gate=len([w for w, s in table.items() if s["C2_root_pass"] and s["C3_root_pass"]]) >= 2,
)
json.dump(dict(schema="rob03c.c2_c3_gate/v1", source=src.replace("\\", "/"), summary=summary, roots=table),
          open(out, "w", encoding="utf-8"), indent=1)
print(json.dumps(summary, indent=1))
for w, s in table.items():
    print(w, {k: s[k] for k in ("queries", "strong_queries", "sumG_N", "sumG_L", "sumU", "sumR", "sumH", "sumM", "sumG_greedy", "sumRandMed", "collided_strong", "strong_beyond")})
