"""Post-hoc checks on the Family W sweeps, decided after seeing them. Exposed. Run: python -B sidecar/ad4/arms_w_posthoc.py <out.json>

1. Contaminated histories: is arm B's recovery the L* + M* route, or a P* that the background already held and arm B did not bar?
   B_strict bars every law that alone shortens P* or its dual, wherever it was learned.
2. Clean histories: why some targets stay unsolved at the plateau.
3. Quota: what the hybrid's reserved slot holds at K = 4.
"""
import json
import pathlib
import sys
from collections import Counter

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import arms_w as A  # noqa: E402
import family_w as W  # noqa: E402

root = pathlib.Path(__file__).resolve().parents[2] / "receipts4"
w = A.World()
w.t3_k2 = W.build(A.fmt(W.D[0]), ["(a|b)", "(a|b)", "a", "(a|b)"])
P2, TT = (W.P[0], W.dual(W.P[0])), [w.ttest, W.dual(w.ttest)]
fork = json.loads((root / "family-w-fork-exposed-a001.json").read_text(encoding="utf-8"))["rows"]
out = {"note": "post hoc; exposed; constructed curriculum"}


def alone(law, ts):
    return any(w.c.saves(w.rules([law]), t) > 0 for t in ts)


def route_history(seed):
    base = A.background(w, seed)
    r = A.rng_for(seed, 0, "material")                              # same draws as fork_history
    train = [x for p in zip(*(w.draw(r, w.t2, max(A.DOSES), s) for s in A.SIDES)) for x in p]
    seen = {lab for lab, _ in train}
    for s in A.SIDES:
        w.draw(r, [x for x in w.t2 if x[0] not in seen], A.N_T2E, s)
    T3 = [t for s in A.SIDES for _, t in w.draw(r, w.t3, A.N_T3, s)]
    row = {"seed": seed, "background_laws": [w.c.name(x) for x in base.laws[w.n:]], "background_P_capable": [w.c.name(x) for x in base.laws[w.n:] if alone(x, P2)],
           "background_shortens_T_test_alone": [w.c.name(x) for x in base.laws[w.n:] if alone(x, TT)], "base": [A.score(w, base.rules, v)["saved"] for v in (T3, TT)]}
    for arm in ("B", "B_strict"):
        L = A.clone(base)
        par = A.teach_parent(w, L, A.rng_for(seed, A.BACKGROUND, "tier1"))
        ban = [L.laws[i] for i in par] + ([x for x in L.laws[w.n:] if alone(x, P2)] if arm == "B_strict" else [])
        L.block(ban)
        n = len(L.laws)
        row[arm + "_before_tier2"] = [A.score(w, L.rules, v)["saved"] for v in (T3, TT)]
        for _, t in train:
            L.step(t)
        row[arm] = {"T3_Ttest": [A.score(w, L.rules, v)["saved"] for v in (T3, TT)], "new": [w.c.name(x) for x in L.laws[n:]]}
    return row


rows = [route_history(r["seed"]) for r in fork if r["stratum"] == "contaminated"]
for x in rows:
    f = next(r for r in fork if r["seed"] == x["seed"])
    x["why"] = [k for k, v in f["why"].items() if v]
    x["A"] = [f["doses"]["5"][t]["A"]["saved"] for t in ("T3", "T_test")]
    assert abs(x["B"]["T3_Ttest"][0] - f["doses"]["5"]["T3"]["B"]["saved"]) < 1e-9      # reproduces the scored arm
    print(json.dumps(x))
out["contaminated_routes"] = rows

clean = [r for r in fork if r["stratum"] == "clean"]
fails = Counter()
for r in clean:
    n_bad = sum(p <= 0 for p in r["doses"]["5"]["T3"]["A"]["per"])
    if n_bad:
        fails[(tuple(r["parents"]), tuple(r["doses"]["5"]["descendant_names"]), n_bad)] += 1
out["clean_unsolved"] = [{"parents": k[0], "descendants": k[1], "unsolved_of_20": k[2], "histories": v} for k, v in fails.items()]
out["clean_descendant_sets"] = {d: dict(Counter(" + ".join(n if n.startswith("D*") else "special case" for n in r["doses"][d]["descendant_names"]) for r in clean)) for d in ("1", "2", "3", "5")}
print(json.dumps(out["clean_unsolved"], indent=0))
print(json.dumps(out["clean_descendant_sets"], indent=0))

quota = {}
for prev in (0.02, 0.15):
    held = {"frequency": Counter(), "hybrid": Counter()}
    for seed in range(30170, 30180):
        s = A.mixed_stream(w, seed, prev, A.STREAM)
        L = A.Learner(w.sup, seed=seed)
        for _, t in s:
            L.step(t)
        R = A.Counting([(x["l"], x["r"]) for x in L.laws])
        for _, t in s:
            R.nf(A.X.canon(A.X.flat(t))[0], A.X.Cost())
        ids = range(w.n, len(L.laws))
        per = {i: R.nodes[i] / R.fires[i] if R.fires[i] else 0 for i in ids}
        core = A.keep(ids, R.fires, 3)
        sets = {"frequency": A.keep(ids, R.fires, 4), "hybrid": core | A.keep([i for i in ids if i not in core], per, 1)}
        for k, S in sets.items():
            for i in S - core:
                nm = w.c.name(L.laws[i])
                held[k][nm if nm in w.c.known else ("special case of D*" if alone(L.laws[i], [w.t3_k2, W.dual(w.t3_k2)]) else "natural")] += 1
    quota[prev] = {k: dict(v) for k, v in held.items()}
out["quota_fourth_slot_K4_ten_histories"] = quota
print(quota)
pathlib.Path(sys.argv[1]).write_text(json.dumps(out, indent=1) + "\n", encoding="utf-8", newline="\n")
