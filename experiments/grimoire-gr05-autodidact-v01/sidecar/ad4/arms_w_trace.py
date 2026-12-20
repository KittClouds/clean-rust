"""Trace of the hybrid quota's reserved slot at 15% prevalence, budget 4, on the quota histories (exposed; post hoc; closeout only).

    python -B sidecar/ad4/arms_w_trace.py <out.json>

For each learned law: how often it fires, nodes saved per firing, and its class. The hybrid keeps the top 3 by firings and gives
the 4th slot to the highest nodes-saved-per-firing among the rest. Records what each policy keeps.
"""
import json
import pathlib
import sys
from collections import Counter

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import arms_w as A  # noqa: E402
import family_w as W  # noqa: E402

w = A.World()
w.t3_k2 = W.build(A.fmt(W.D[0]), ["(a|b)", "(a|b)", "a", "(a|b)"])          # the D = x|y special-case shape, as the trace uses
out = {"prevalence": 0.15, "budget": 4, "histories": [], "policy_kept": {"frequency": Counter(), "hybrid": Counter()}}


def cls(L, i):
    nm = w.c.name(L.laws[i])
    if nm in ("P*", "P*dual", "D*", "D*dual"):
        return nm
    if nm.startswith("(") and any(x in nm for x in ("!(a|b)|",)) and size_of(L, i) <= 16:
        return "special (D=x|y shape)"
    return "other"


def size_of(L, i):
    from terms import size
    return size(L.laws[i]["l"])


for seed in range(30170, 30180):
    s = A.mixed_stream(w, seed, 0.15, A.STREAM)
    L = A.Learner(w.sup, seed=seed)
    for _, t in s:
        L.step(t)
    R = A.Counting([(x["l"], x["r"]) for x in L.laws])
    for _, t in s:
        R.nf(A.X.canon(A.X.flat(t))[0], A.X.Cost())
    ids = list(range(w.n, len(L.laws)))
    per = {i: (R.nodes[i] / R.fires[i] if R.fires[i] else 0.0) for i in ids}
    core = A.keep(ids, R.fires, 3)
    rest = [i for i in ids if i not in core]
    reserve = A.keep(rest, per, 1)
    hybrid, freq = core | reserve, A.keep(ids, R.fires, 4)
    rows = [{"law": w.c.name(L.laws[i]), "class": cls(L, i), "fires": R.fires[i], "nodes_per_fire": round(per[i], 2),
             "kept_by": [k for k, S in (("frequency", freq), ("hybrid", hybrid)) if i in S]} for i in ids]
    out["histories"].append({"seed": seed, "laws": rows, "reserve_slot": [w.c.name(L.laws[i]) for i in reserve]})
    for k, S in (("frequency", freq), ("hybrid", hybrid)):
        for i in S:
            out["policy_kept"][k][cls(L, i)] += 1
    print(seed, [(r["class"], r["fires"], r["nodes_per_fire"], r["kept_by"]) for r in rows], flush=True)

out["policy_kept"] = {k: dict(v) for k, v in out["policy_kept"].items()}
pathlib.Path(sys.argv[1]).write_text(json.dumps(out, indent=1) + "\n", encoding="utf-8", newline="\n")
print(json.dumps(out["policy_kept"]))
