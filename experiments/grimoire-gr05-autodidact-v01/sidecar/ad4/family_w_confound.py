"""Is D* derivable from a smaller law L* that natural tasks teach? Exposed. Run: python -B sidecar/ad4/family_w_confound.py <out.json>

  L*   !(a & b) & (c | !a) -> !(a & (b | !c))   (9 -> 7), and its dual; learned from natural tasks in natural-rate-exposed-a001
"""
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import ac4 as X  # noqa: E402
import family_w as W  # noqa: E402
import sweep4 as S4  # noqa: E402
from exhaustive_check4 import parse  # noqa: E402
from terms import fmt, size  # noqa: E402

c = W.Ctx()
cen = [(x["l"], x["r"]) for x in c.base.laws]
Ls = parse("(!(a&b)&(c|!a))"), parse("!(a&(b|!c))")
Ld = tuple(map(W.dual, Ls))
T2 = W.build("(a&(!(a&b)&((c&(d|!a))|(!b&(a|e)))))", ["a"] * 5)
T3 = W.build(fmt(W.D[0]), ["(a|b)", "(a|b)", "a", "a"])
P = [W.P, tuple(map(W.dual, W.P))]
out = {"L*": [fmt(Ls[0]), fmt(Ls[1]), size(Ls[0]), size(Ls[1])], "identity": [W.equal_on_all_worlds(*Ls), W.equal_on_all_worlds(*Ld)],
       "census7_saves_on_L*": c.saves(c.cen, Ls[0]), "Local8_saves_on_L*": c.l8(X.flat(Ls[0]))}
for name, laws in (("L* only", [Ls, Ld]), ("P* only", P), ("P* and L*", P + [Ls, Ld])):
    R = X.Rules(cen + laws)
    row = {}
    for tn, t in (("D* left side", W.D[0]), ("T2", T2), ("T_test", T3)):
        for side, u in (("primal", t), ("dual", W.dual(t))):
            a = R.nf(X.flat(u), X.Cost())
            row[f"{tn} {side}"] = {"size": size(u), "nf": X.nsize(a), "Local8_gap_left": c.l8(a)}
    out[f"census7 + {name}"] = row

# would a learner holding L* still acquire D* from Tier-2?
L = c.learner()
L.step(Ls[0]), L.step(Ld[0])
m = len(L.laws)
L.step(T2), L.step(W.dual(T2))
out["learner_with_P_and_L_acquires_from_T2"] = [c.name(x) for x in L.laws[m:]]

# how often natural background teaches it (or anything equivalent in effect), by background length
hist = {}
for n in (60, 240):
    r = {"histories": 30, "solves_L*_or_dual": 0, "solves_T_test_or_dual": 0, "breaks_T2_or_dual": 0, "solves_P*_or_dual": 0}
    for s in range(30300, 30330):
        B = X.ACLearner(c.sup, seed=s)
        for t in S4.background(s, n):
            B.step(t)
        for k, t in (("solves_L*_or_dual", Ls[0]), ("solves_T_test_or_dual", T3), ("breaks_T2_or_dual", T2), ("solves_P*_or_dual", W.P[0])):
            r[k] += c.saves(B.rules, t) > 0 or c.saves(B.rules, W.dual(t)) > 0
    hist[f"{n}_tasks"] = r
    print(n, r, flush=True)
out["natural_background"] = hist

# every natural hit, replayed with the whole library of the stage-1 learner (16 laws) and the widest (66)
d = json.loads((pathlib.Path(__file__).resolve().parents[2] / "receipts4/natural-rate-exposed-a001.json").read_text(encoding="utf-8"))
laws = [tuple(map(parse, x["law"].split(" -> "))) for x in d["laws"]]
rows = []
for h in d["hits"]:
    row = {"target_index": h["target_index"], "sizes": h["sizes"]}
    for m in (16, 66):
        a = X.Rules(cen + laws[:m]).nf(X.flat(parse(h["target"])), X.Cost())
        row[f"library_{m}"] = {"nf": X.nsize(a), "Local8_gap_left": c.l8(a)}
    rows.append(row)
out["natural_hits_under_whole_library"] = rows
pathlib.Path(sys.argv[1]).write_text(json.dumps(out, indent=1) + "\n", encoding="utf-8", newline="\n")
print(json.dumps(out))
