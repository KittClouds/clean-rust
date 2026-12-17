"""Family W supplement: what the non-D* laws are worth, and acquisition from small streams. Exposed; outcome only.

    python -B sidecar/ad4/family_w_streams.py <preflight receipt> <out.json>
"""
import json
import pathlib
import random
import sys
from collections import Counter, defaultdict

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import ac4 as X  # noqa: E402
import family_w as W  # noqa: E402
from exhaustive_check4 import parse  # noqa: E402
from terms import fmt, size  # noqa: E402

SEED, REPS = 30963, 100
src = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
c, rng, res = W.Ctx(), random.Random(SEED), {"seed": SEED, "repeats": REPS}
T3 = W.build(fmt(W.D[0]), ["(a|b)", "(a|b)", "a", "a"])
T3K2 = W.build(fmt(W.D[0]), ["(a|b)", "(a|b)", "a", "(a|b)"])
cen_laws = [(x["l"], x["r"]) for x in c.base.laws]

res["tier1_non_P_laws"] = {s: dict(Counter(str(r["laws"]) for r in src["tier1"]["rows"] if r["shape"] == s)) for s in src["tier1"]["varied"]["shapes_failing"]}
by = defaultdict(Counter)
for r in src["tier2"]["rows"]:
    if r["pass"]:
        by[r["shape"].split(",")[0]]["D*" if r["acquires_D"] else "variant"] += 1
res["tier2_law_by_D_filler"] = {k: dict(v) for k, v in by.items()}
res["law_worth"] = {}
for law in src["tier2"]["among_passing"]["laws_learned"]:
    if law.startswith("D*"):
        continue
    l, r = (parse(x) for x in law.split(" -> "))
    R = X.Rules(cen_laws + [(l, r)])
    res["law_worth"][law] = {"lhs": size(l), "rhs": size(r), "identity": W.equal_on_all_worlds(l, r), "instance_of_D*": c.saves(c.rD, l) == size(l) - size(r),
                             "saves_T_test_or_dual": max(c.saves(R, T3), c.saves(R, W.dual(T3))), "saves_T_test_with_K=u|v_or_dual": max(c.saves(R, T3K2), c.saves(R, W.dual(T3K2)))}

t1 = [(y, z, w) for y in ("x", "!x", "x&y") for z in ("x", "!x", "x|y") for w in ("x", "!x", "x&y")]
ok2 = [s.split(",") for s in src["tier2"]["shapes_passing"]]
for k in (1, 2, 3, 5):
    got = Counter()
    for _ in range(REPS):
        L = c.learner(with_p=False)
        for y, z, w in rng.sample([s for s in t1 if s != ("x", "x", "x")], k):
            L.step(W.disguise(rng, W.build("(a&(b|(c&(a|d))))", ["a", W.FILL[y], W.FILL[z], W.FILL[w]])))
        got["P*"] += c.saves(L.rules, W.P[0]) == 4
        M = c.learner()
        for d, e in rng.sample(ok2, k):
            M.step(W.disguise(rng, W.build("(a&(!(a&b)&((c&(d|!a))|(!b&(a|e)))))", ["a", "a", "a", W.FILL[d[2:]], W.FILL[e[2:]]])))
        got["D*"] += "D*" in {c.name(x) for x in M.laws[c.n:]}
        got["T_test solved"] += c.saves(M.rules, T3) == 11
    res[f"stream_{k}"] = dict(got)
res["cross_dual"] = {"P* alone saves on P*dual": c.saves(X.Rules(cen_laws + [W.P]), W.dual(W.P[0])), "D* alone saves on dual T_test": c.saves(X.Rules(cen_laws + [W.D]), W.dual(T3))}
pathlib.Path(sys.argv[2]).write_text(json.dumps(res, indent=1) + "\n", encoding="utf-8", newline="\n")
print(json.dumps(res, indent=1))
