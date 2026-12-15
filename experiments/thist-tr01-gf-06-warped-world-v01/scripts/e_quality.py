"""R05-E quality arm on GF01 title queries: does structure added to the query/passage angle help, against strong
simple controls?  Weights are chosen on the dev split and reported on the selection split.  Held-out rows are
never loaded into a score.  Labels are the inherited title->resource pairs; none are invented.

usage: python -I -B e_quality.py <gf01-data-dir> <out.json>
"""
import glob
import json
import sys

import numpy as np

data, out = sys.argv[1], sys.argv[2]
queries = json.load(open(f"{data}/queries.json", encoding="utf-8"))
qv = np.fromfile(f"{data}/queries.query-role.f32", dtype="<f4").reshape(len(queries), 768)


def unit(x):
    return x / np.linalg.norm(x, axis=-1, keepdims=True)


def load(pop):
    paths = sorted(glob.glob(f"{data}/foxglove-[A-H].vectors.npy")) if pop == "foxglove" else [f"{data}/{pop}.vectors.npy"]
    vec = np.concatenate([np.load(p) for p in paths])
    ident = []
    for p in paths:
        ident += json.load(open(p.replace(".vectors.npy", ".identity.json"), encoding="utf-8"))
    res = [r["resource_id"] for r in ident]
    names = sorted(set(res))
    rid = np.array([names.index(r) for r in res])
    return unit(vec), rid, names


def scores(kind, lam, theta, theta_res, rid, anchor):
    """lower is better; one value per row"""
    if kind == "cosine":
        return theta
    if kind == "resource_context_product":
        return np.sqrt(theta ** 2 + lam * theta_res[rid] ** 2)
    d = np.where(rid == rid[anchor], 2.0, 4.0)
    d[anchor] = 0.0
    if kind == "recruited_anchor_tree_product":
        return np.hypot(d, lam * theta)
    if kind == "recruited_anchor_linear_bonus":
        return theta - lam * (rid == rid[anchor])
    raise ValueError(kind)


grids = {"cosine": [0.0], "resource_context_product": [0.03, 0.1, 0.3, 1.0, 3.0],
         "recruited_anchor_tree_product": [1.0, 3.0, 10.0, 30.0], "recruited_anchor_linear_bonus": [0.02, 0.05, 0.1, 0.2]}
result = {"held_out_scored": False, "populations": {}}
rng = np.random.default_rng(20261213)
for pop in ["foxglove", "notebook", "library"]:
    vec, rid, names = load(pop)
    index = {n: i for i, n in enumerate(names)}
    cent = unit(np.stack([vec[rid == i].mean(0) for i in range(len(names))]))
    qs = [(i, q) for i, q in enumerate(queries) if q["population"] == pop and q["split"] in ("dev", "selection")]
    usable = [(i, q) for i, q in qs if q["target_resource"] in index]
    rows_checked = all(rid[r] == index[q["target_resource"]] for _, q in usable for r in q["target_rows"] if r < len(rid))
    ranks = {(k, l): {"dev": [], "selection": []} for k, g in grids.items() for l in g}
    for i, q in usable:
        t = unit(qv[i])
        theta = np.arccos(np.clip(vec @ t, -1, 1)).astype(np.float64)
        theta_res = np.arccos(np.clip(cent @ t, -1, 1)).astype(np.float64)
        anchor = int(np.argmin(theta))
        target = index[q["target_resource"]]
        for (k, l), store in ranks.items():
            s = scores(k, l, theta, theta_res, rid, anchor)
            best = np.full(len(names), np.inf)
            np.minimum.at(best, rid, s)
            store[q["split"]].append(1 + int((best < best[target]).sum()))
    mrr = lambda r: np.array([1.0 / x if x <= 10 else 0.0 for x in r])
    arms = {}
    base = mrr(ranks[("cosine", 0.0)]["selection"])
    for k, g in grids.items():
        lam = max(g, key=lambda l: mrr(ranks[(k, l)]["dev"]).mean())
        sel = ranks[(k, lam)]["selection"]
        m = mrr(sel)
        diff = m - base
        boot = [diff[rng.integers(0, len(diff), len(diff))].mean() for _ in range(4000)]
        arms[k] = {"weight_chosen_on_dev": lam, "dev_mrr10": float(mrr(ranks[(k, lam)]["dev"]).mean()),
                   "selection_mrr10": float(m.mean()), "selection_success_at_1": float(np.mean([x == 1 for x in sel])),
                   "selection_mrr10_minus_cosine": float(diff.mean()),
                   "paired_bootstrap_95": [float(np.quantile(boot, .025)), float(np.quantile(boot, .975))]}
    result["populations"][pop] = {"rows": int(len(rid)), "resources": len(names), "queries_dev": len(ranks[("cosine", 0.0)]["dev"]),
                                  "queries_selection": len(base), "queries_without_indexed_target": len(qs) - len(usable),
                                  "target_rows_agree_with_identity": bool(rows_checked), "arms": arms}
json.dump(result, open(out, "w", encoding="utf-8"), indent=1)
print(json.dumps(result, indent=1))
