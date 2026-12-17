"""S2-1 census: phase diagram of search anatomy against rho = U_k / (ecc e) and U_k / (diam e)."""
import json, sys, statistics as st, collections
d = json.load(open(sys.argv[1]))
bins = [0, .25, .5, .75, 1.0, 1.5, 2.0, 99]
def b(x):
    for i in range(len(bins) - 1):
        if bins[i] <= x < bins[i + 1]: return f"[{bins[i]},{bins[i+1]})"
out = {"source": sys.argv[1], "rows": len(d["rows"]), "by_rho_ecc": {}, "by_family": {}}
groups = collections.defaultdict(list)
for r in d["rows"]:
    c = r["census"]; ms = {a["arm"]: a["ms"] for a in r["arms"]}
    rec = dict(rho_ecc=c["rho_ecc"], rho_diam=c["rho_diam"], ball=c["ball_frac"], relaxed=c["relaxed_frac"], margin=c["margin"],
               compw=c["competitive_wells"], wells=c["wells"], direct=c["direct_winners"], seed_ratio=c["u_seed_structural"] / c["u_k"],
               sem_seed_ratio=c["u_seed_semantic"] / c["u_k"], ball_over_relaxed=ms["ball"] / ms["relaxed"], family=r["family"], spec=r["spec"])
    groups[b(c["rho_ecc"])].append(rec)
    groups["family:" + r["family"]].append(rec)
def summ(v):
    return {"n": len(v), "ball_frac_p50": st.median(x["ball"] for x in v), "relaxed_frac_p50": st.median(x["relaxed"] for x in v),
            "ball_beats_relaxed": sum(x["ball_over_relaxed"] < 1 for x in v) / len(v), "ball_over_relaxed_p50": st.median(x["ball_over_relaxed"] for x in v),
            "competitive_wells_share_p50": st.median(x["compw"] / max(x["wells"], 1) for x in v), "queries_with_direct_winner": sum(x["direct"] > 0 for x in v) / len(v),
            "margin_p50": st.median(x["margin"] for x in v), "structural_seed_over_uk_p50": st.median(x["seed_ratio"] for x in v),
            "semantic_seed_over_uk_p50": st.median(x["sem_seed_ratio"] for x in v), "rho_diam_p50": st.median(x["rho_diam"] for x in v)}
for k in sorted(groups):
    (out["by_family"] if k.startswith("family:") else out["by_rho_ecc"])[k] = summ(groups[k])
json.dump(out, open(sys.argv[2], "w"), indent=1)
print(f"{'rho_ecc':12} {'n':>4} {'ball%':>6} {'relax%':>6} {'ball<rel':>8} {'b/r':>6} {'compw':>6} {'direct':>6} {'seed/U':>7} {'sem/U':>6}")
for k, s in list(out["by_rho_ecc"].items()) + list(out["by_family"].items()):
    print(f"{k:12} {s['n']:4} {100*s['ball_frac_p50']:6.1f} {100*s['relaxed_frac_p50']:6.2f} {s['ball_beats_relaxed']:8.2f} {s['ball_over_relaxed_p50']:6.2f} {s['competitive_wells_share_p50']:6.2f} {s['queries_with_direct_winner']:6.2f} {s['structural_seed_over_uk_p50']:7.3f} {s['semantic_seed_over_uk_p50']:6.2f}")
