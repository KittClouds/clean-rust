"""Runs the two inherited crucibles as delivered and records what they give here.
Crucible 1 arrived cut off inside schedule(); the tail of that function is reconstructed below and labelled so.
Its last-interval baseline starts from the true period (period=p), a label leak in favour of the baseline;
both the original and a leak-free start are measured."""
import json, random, re, sys, os
here = os.path.dirname(os.path.abspath(__file__))
src1 = open(os.path.join(here, "inherited", "omega1_entrainment_conductorless.TRUNCATED.py"), encoding="utf8").read()
src2 = open(os.path.join(here, "inherited", "omega2_counterpoint_symmetria.py"), encoding="utf8").read()
TAIL = """
  c=nxt
 greedy=[-1]*n;gw=0
 for i in range(n):
  used=0
  for j in adj[i]:
   gw+=1
   if greedy[j]>=0:used|=1<<greedy[j]
  greedy[i]=next((s for s in range(slots) if not (used>>s)&1),-1)
 return [t,sum(c[i]==c[j] for i,j in edges),work,sum(g<0 for g in greedy),gw,len(edges)]
"""
a = {}; exec(src1 + TAIL, a)
leakfree = {}; exec(src1.replace("period=p;", "period=0;") + TAIL, leakfree)
b = {"__name__": "crucible"}; exec(src2, b)
f1 = lambda v: round(200000 * v[0] / max(1, 2 * v[0] + v[1] + v[2])) / 1000
add = lambda rows: [sum(x) for x in zip(*rows)]
out = {"note": "reconstructed tail in schedule(); leak in inherited baseline reported separately"}
for k in (1, 2):
    tune = {th: add(a["rhythm"](s, k, th)[:3] for s in range(8)) for th in (12, 16, 20, 24, 28)}
    th = max(tune, key=lambda x: f1(tune[x]))
    rows = add(a["rhythm"](s, k, th) for s in range(100, 132))
    lf = add(leakfree["rhythm"](s, k, th) for s in range(100, 132))
    out[f"entrainment_k{k}"] = {"threshold": th, "bank": rows[:3], "bank_f1": f1(rows[:3]), "last_interval_leaky": rows[3:], "last_interval_leaky_f1": f1(rows[3:]), "last_interval_clean": lf[3:], "last_interval_clean_f1": f1(lf[3:])}
sch = [a["schedule"](s) for s in range(100, 132)]
out["conductorless"] = {"rows_rounds_conflicts_work_greedyfail_greedywork_edges": sch[:8], "solved": sum(r[1] == 0 for r in sch), "of": 32, "greedy_solved": sum(r[3] == 0 for r in sch), "mean_work": sum(r[2] for r in sch) // 32, "mean_greedy_work": sum(r[4] for r in sch) // 32}
train = {s: add(b["trial"](i, s) for i in range(4)) for s in (3, 4, 5, 6)}
best = max(train, key=lambda s: 2 * train[s][0] * 100000 // (2 * train[s][0] + train[s][1] + train[s][2]))
test = add(b["trial"](i, best) for i in range(100, 116))
out["counterpoint"] = {"train": train, "winner_step": best, "test": test, "membership_f1": f1(test[:3]), "event_f1": f1(test[3:])}
out["symmetria_spread"] = {"star": [b["sync"](i, 3, 0) for i in range(100, 116)], "dense": [b["sync"](i, 3, 1) for i in range(100, 116)]}
json.dump(out, open(sys.argv[1], "w", newline="\n"), indent=1)
print(json.dumps(out))
