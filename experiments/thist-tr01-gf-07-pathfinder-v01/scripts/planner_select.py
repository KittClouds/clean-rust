"""Select the planner cap on the development cells (rule frozen in docs/CONFIRMATION-CONTRACT.md)."""
import json, sys, statistics as st, collections
d = json.load(open(sys.argv[1]))
g = collections.defaultdict(lambda: collections.defaultdict(list))
for r in d["rows"]:
    for a in r["arms"]:
        g[(r["spec"], r["e"])][a["arm"]].append(a["ms"])
out = {"source": sys.argv[1], "cells": len(g), "caps": {}}
for cap in ["planner02", "planner05", "planner10", "planner25", "adaptive50", "ball_inc"]:
    reg = [st.median(v[cap]) / min(st.median(v["relaxed"]), st.median(v["ball"])) for v in g.values()]
    rel = [st.median(v[cap]) / st.median(v["relaxed"]) for v in g.values()]
    out["caps"][cap] = {"median_regret": st.median(reg), "max_regret": max(reg), "cells_le_1.25": sum(x <= 1.25 for x in reg), "max_over_relaxed": max(rel)}
    print(f"{cap:11} median regret {st.median(reg):.3f}  max {max(reg):.2f}  cells<=1.25 {sum(x<=1.25 for x in reg)}/{len(reg)}  max/relaxed {max(rel):.2f}")
cands = ["planner02", "planner05", "planner10", "planner25"]
best = min(cands, key=lambda c: (round(out["caps"][c]["median_regret"], 12), cands.index(c)))
out["selected"] = best
print("selected", best)
json.dump(out, open(sys.argv[2], "w"), indent=1)
