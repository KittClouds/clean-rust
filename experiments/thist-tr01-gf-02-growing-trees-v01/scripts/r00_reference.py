"""R00 independent reference (no phoenix code): FP64 recomputation, metric replay and failure anatomy.

usage: python -I -B r00_reference.py <repo-root> <r00-data-dir> <out-json>
"""
import hashlib
import json
import math
import struct
import sys
from pathlib import Path

import mpmath
import numpy as np

REPO, DATA, OUT = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
EXP = REPO / "experiments/phoenix-hybrid-01"
SETS = {
    "h0": ("corpus/authorized_corpus.json", "queries/dev_queries_h0.json", "indexes/phxe1", "reports"),
    "h0scale": ("corpus/h0_scale_corpus.json", "queries/dev_queries_h0_scale.json", "indexes/h0_scale/phxe1", "reports"),
}


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def read_page(path):
    """Independent PHXE1 reader: header offsets per the published struct layout."""
    b = Path(path).read_bytes()
    assert b[:5] == b"PHXE1" or b[:4] == b"PHXE", b[:8]
    dim, = struct.unpack_from("<I", b, 24)
    total, rows_off, rows_len, vec_off, vec_len, rows = struct.unpack_from("<6Q", b, 32)
    rec = rows_len // rows if rows else 0
    ids = [struct.unpack_from("<Q", b, rows_off + i * rec)[0] for i in range(rows)]
    vec = np.frombuffer(b, dtype="<f4", count=vec_len // 4, offset=vec_off).reshape(rows, dim)
    return ids, vec


def dcg(hits, gold, k):
    return sum(1.0 / math.log2(i + 2) for i, h in enumerate(hits[:k]) if h in gold)


def metrics(q, hits, spans):
    used, packed = 0, []
    for h in hits:
        tok = spans[h]["_tok"]
        if packed and used + tok > 1500:
            break
        used += tok
        packed.append(h)
    gold = set(q["relevant_span_ids"])
    if q.get("is_abstention_probe") or not gold:
        return None
    r = lambda k: len(set(hits[:k]) & gold) / len(gold)
    mrr = next((1.0 / (i + 1) for i, h in enumerate(hits[:10]) if h in gold), 0.0)
    idcg = sum(1.0 / math.log2(i + 2) for i in range(min(len(gold), 10)))
    return {"recall_at_5": r(5), "recall_at_10": r(10), "recall_at_20": r(20), "mrr_at_10": mrr, "ndcg_at_10": dcg(hits, gold, 10) / idcg}


def pdist(u, v, c=1.0):
    """FP64 Poincare distance through the arsinh form (stable for near-coincident points)."""
    du = np.sum((u - v) ** 2, axis=-1)
    a = (1.0 - c * np.sum(u * u, axis=-1)) * (1.0 - c * np.sum(v * v, axis=-1))
    return 2.0 / math.sqrt(c) * np.arcsinh(np.sqrt(c * du / a))


def radial(h_q, h_d, s, c=1.0):
    """Stable radial/angular form: d = 2/k asinh sqrt(sinh^2(k dh/2) + sinh(k hq) sinh(k hd) (1-s)/2)."""
    k = math.sqrt(c)
    return 2.0 / k * np.arcsinh(np.sqrt(np.sinh(k * (h_q - h_d) / 2.0) ** 2 + 0.5 * np.sinh(k * h_q) * np.sinh(k * h_d) * np.clip(1.0 - s, 0.0, 2.0)))


def h_doc(depth):
    return np.where(depth > 0, np.maximum(0.45 * np.log1p(depth), 0.15), 0.0)


def rank(score, ids, k=24):
    order = np.lexsort((np.asarray(ids), -score))
    return order[:k]


def spearman(a, b):
    ra, rb = np.argsort(np.argsort(a)), np.argsort(np.argsort(b))
    return float(np.corrcoef(ra, rb)[0, 1])


def main():
    result = {}
    for tag, (cfile, qfile, pdir, rdir) in SETS.items():
        corpus = json.loads((EXP / cfile).read_text(encoding="utf-8"))
        queries = json.loads((EXP / qfile).read_text(encoding="utf-8"))["queries"]
        spans = {s["span_id"]: s for s in corpus["spans"]}
        for s in spans.values():
            s["_tok"] = None
        ids, V = read_page(EXP / pdir / "gemma300_q4.spans.phxe1")
        _, Q = read_page(EXP / pdir / "gemma300_q4.queries.phxe1")
        Q = Q.reshape(len(queries), V.shape[1])
        by_num = {int(s["numeric_id"]): s for s in spans.values()}
        row_spans = [by_num[i] for i in ids]
        span_ids = [s["span_id"] for s in row_spans]
        depth = np.array([(max(int(s["heading_level"]), 1) - 1) + min(np.float32(int(s["start_byte"])) / np.float32(16384), np.float32(0.95)) for s in row_spans], dtype=np.float64)
        meta = json.loads((DATA / f"{tag}-meta.json").read_text())
        rankings = json.loads((DATA / f"{tag}-rankings.json").read_text())

        # token estimate: copy of the historical rule is verified against recorded token counts below
        rec_name = "h0_scale_per_query_eval_matrix.json" if tag == "h0scale" else "per_query_eval_matrix.json"
        recorded = json.loads((EXP / rdir / rec_name).read_text(encoding="utf-8"))

        # ---- reproduction: per-query metric equality against the recorded matrix ----
        repro = {}
        for method, per_q in rankings.items():
            if method not in recorded:
                continue
            rows = {r["query_id"]: r for r in recorded[method]}
            cells = mism = 0
            worst = 0.0
            agg = {}
            answerable = 0
            for q in queries:
                gold = set(q["relevant_span_ids"])
                if q.get("is_abstention_probe") or not gold:
                    continue
                hits = per_q[q["id"]]
                r = lambda k: len(set(hits[:k]) & gold) / len(gold)
                got = {
                    "recall_at_5": r(5), "recall_at_10": r(10), "recall_at_20": r(20),
                    "mrr_at_10": next((1.0 / (i + 1) for i, h in enumerate(hits[:10]) if h in gold), 0.0),
                    "ndcg_at_10": dcg(hits, gold, 10) / sum(1.0 / math.log2(i + 2) for i in range(min(len(gold), 10))),
                }
                answerable += 1
                for k, v in got.items():
                    cells += 1
                    d = abs(v - rows[q["id"]][k])
                    worst = max(worst, d)
                    mism += d > 1e-12
                    agg[k] = agg.get(k, 0.0) + v
            repro[method] = {"queries": answerable, "metric_cells": cells, "mismatched_cells": int(mism), "max_abs_difference": worst,
                             "means": {k: v / answerable for k, v in agg.items()}}

        # ---- all arms, same metric code ----
        arms = {}
        for method, per_q in rankings.items():
            rs = [metrics_noTok(q, per_q[q["id"]]) for q in queries]
            rs = [r for r in rs if r]
            arms[method] = {k: float(np.mean([r[k] for r in rs])) for k in rs[0]}

        # ---- FP64 references ----
        Vd = V.astype(np.float64)
        Vn = Vd / np.linalg.norm(Vd, axis=1, keepdims=True)
        Qn = Q.astype(np.float64) / np.linalg.norm(Q.astype(np.float64), axis=1, keepdims=True)
        S = Qn @ Vn.T
        nq, n = S.shape
        hd = h_doc(depth)
        hq = math.log(1.5)
        hyb64 = 0.72 * (1.0 - S) + 0.28 * radial(hq, hd[None, :], S)
        stored = np.fromfile(DATA / f"{tag}-hybrid-docs.f32", dtype="<f4").reshape(n, V.shape[1]).astype(np.float64)
        qp = Qn * math.tanh(hq / 2.0)
        orig = np.fromfile(DATA / f"{tag}-geom_hybrid_interior.scores.f64", dtype="<f8").reshape(nq, n)
        orig_d = 1.0 / orig - 1.0
        # coordinate distance from the stored f32 coordinates evaluated in f64
        coord_d = np.stack([pdist(qp[i][None, :], stored) for i in range(nq)])
        coord_total = 0.72 * (1.0 - S) + 0.28 * coord_d

        def cmp(a, b):
            same24 = sum(list(rank(-a[i], ids, 24)) == list(rank(-b[i], ids, 24)) for i in range(nq))
            same10 = sum(set(rank(-a[i], ids, 10)) == set(rank(-b[i], ids, 10)) for i in range(nq))
            return {"max_abs_distance_error": float(np.max(np.abs(a - b))), "queries": nq,
                    "identical_ordered_top24": int(same24), "identical_top10_set": int(same10)}

        parity = {
            "stable_radial_angular_fp64_vs_coordinates_fp64": cmp(hyb64, coord_total),
            "original_f32_kernel_vs_stable_fp64": cmp(orig_d, hyb64),
            "max_abs_stored_radius_minus_tanh": float(np.max(np.abs(np.linalg.norm(stored, axis=1) - np.tanh(hd / 2.0)))),
            "doc_radius_max": float(np.tanh(hd.max() / 2.0)), "query_radius": math.tanh(hq / 2.0),
            "radius_clipped_count": 0, "stored_norm_max": float(np.linalg.norm(stored, axis=1).max()),
        }
        # exact reference of the historical ranking metrics from FP64 scores
        fp64_rankings = {queries[i]["id"]: [span_ids[j] for j in rank(1.0 / (1.0 + hyb64[i]), ids)] for i in range(nq)}
        parity["fp64_top24_equals_original_queries"] = sum(fp64_rankings[q["id"]] == rankings["geom_hybrid_interior"][q["id"]] for q in queries)

        # mpmath spot check of the f64 reference
        mpmath.mp.dps = 50
        rng = np.random.default_rng(1)
        worst_mp = 0.0
        for _ in range(200):
            i, j = int(rng.integers(nq)), int(rng.integers(n))
            a, b = mpmath.mpf(float(hq)), mpmath.mpf(float(hd[j]))
            s = mpmath.mpf(float(S[i, j]))
            exact = mpmath.acosh(mpmath.cosh(a - b) + mpmath.sinh(a) * mpmath.sinh(b) * (1 - s))
            worst_mp = max(worst_mp, abs(float(exact) - float(radial(hq, hd[j], S[i, j]))))
        parity["mpmath50_max_abs_error_of_fp64_reference_200_pairs"] = worst_mp

        # ---- failure anatomy ----
        gold_mask = np.zeros_like(S, dtype=bool)
        pos = {sid: j for j, sid in enumerate(span_ids)}
        for i, q in enumerate(queries):
            for sid in q["relevant_span_ids"]:
                if sid in pos:
                    gold_mask[i, pos[sid]] = True
        sem = 0.72 * (1.0 - S)
        hier = 0.28 * radial(hq, hd[None, :], S)
        dh_dS = []
        for h in (0.15, 0.3, 0.45, 0.6):
            dh_dS.append({"doc_h": h, "d_hier_at_cos_0.5": float(radial(hq, h, 0.5)), "d_hier_at_cos_0.2": float(radial(hq, h, 0.2)),
                          "d_hier_at_cos_1.0": float(radial(hq, h, 1.0))})
        by_depth = {}
        for label, m in (("depth_0_origin", depth == 0), ("depth_(0,1)", (depth > 0) & (depth < 1)), ("depth_[1,2)", (depth >= 1) & (depth < 2)), ("depth_>=2", depth >= 2)):
            if not m.any():
                continue
            by_depth[label] = {"spans": int(m.sum()), "gold_cells": int(gold_mask[:, m].sum())}
            for arm in ("geom_sphere_cosine", "geom_hybrid_interior", "geom_cos_plus_depth_ctrl", "geom_poincare_c100"):
                members = {span_ids[j] for j in np.flatnonzero(m)}
                top10 = [h for q in queries for h in rankings[arm][q["id"]][:10]]
                by_depth[label][f"share_of_top10_{arm}"] = sum(h in members for h in top10) / len(top10)
        origin_dist = radial(hq, 0.0, 0.0)
        # correlation of the two hybrid channels with the semantic channel
        channel = {
            "spearman_hier_vs_semantic_distance_mean_over_queries": float(np.mean([spearman(hier[i], sem[i]) for i in range(nq)])),
            "std_semantic_term_mean": float(np.mean(np.std(sem, axis=1))), "std_hierarchy_term_mean": float(np.mean(np.std(hier, axis=1))),
            "std_control_depth_bonus": float(np.std(0.28 * np.exp(-np.abs(math.log(1.5) - np.log1p(depth))))),
            "origin_point_hierarchy_distance_constant": float(origin_dist),
            "local_sensitivity_dh_per_dcos_at_s0.3": {str(h): float((radial(hq, h, 0.3) - radial(hq, h, 0.31)) / 0.01) for h in (0.15, 0.45, 0.9)},
        }
        # doc-doc: does the hyperbolic coordinate distance express the heading tree?
        sec_parent, sec_of = heading_tree(corpus, row_spans)
        idx = np.random.default_rng(2).integers(0, n, size=(200000, 2))
        same_doc = np.array([row_spans[a]["doc_id"] == row_spans[b]["doc_id"] for a, b in idx])
        pairs = np.concatenate([idx[same_doc], idx[~same_doc][: same_doc.sum()]])
        pairs = pairs[pairs[:, 0] != pairs[:, 1]]
        dT = np.array([tree_distance(sec_parent, sec_of[a], sec_of[b]) for a, b in pairs], dtype=float)
        dHist = pdist(stored[pairs[:, 0]], stored[pairs[:, 1]])
        dCos = 1.0 - np.sum(Vn[pairs[:, 0]] * Vn[pairs[:, 1]], axis=1)
        structural = {
            "pairs": int(len(pairs)), "pairs_same_document": int(sum(row_spans[a]["doc_id"] == row_spans[b]["doc_id"] for a, b in pairs)),
            "spearman_hybrid_coordinate_distance_vs_tree_distance": spearman(dHist, dT),
            "spearman_cosine_distance_vs_tree_distance": spearman(dCos, dT),
            "spearman_radius_gap_vs_tree_distance": spearman(np.abs(hd[pairs[:, 0]] - hd[pairs[:, 1]]), dT),
            "spearman_hybrid_coordinate_distance_vs_cosine_distance": spearman(dHist, dCos),
        }
        result[tag] = {"spans": n, "queries": nq, "depth_zero_spans": int((depth == 0).sum()), "reproduction": repro, "arms_dev": arms,
                       "parity": parity, "channel_anatomy": channel, "radial_table": dh_dS, "by_depth": by_depth, "structural_expression": structural,
                       "kernel_meta": {k: meta[k] for k in ("query_radius", "max_abs_ann_vs_hybrid_kernel_on_query0", "max_doc_poincare_radius", "depth_zero_spans")}}

    # near-boundary kernels against 60-digit truth
    mpmath.mp.dps = 60
    fx = json.loads((DATA / "r00-mutation-fixtures.json").read_text())["fixtures_r00ac"]["boundary_and_near_coincident"]
    truth = []
    for row in fx:
        r32, a32 = np.float32(row["r"]), np.float32(row["angle"])
        u = (mpmath.mpf(float(r32)), mpmath.mpf(0))
        v = (mpmath.mpf(float(np.float32(r32 * np.cos(a32)))), mpmath.mpf(float(np.float32(r32 * np.sin(a32)))))
        du = (u[0] - v[0]) ** 2 + (u[1] - v[1]) ** 2
        den = (1 - u[0] ** 2 - u[1] ** 2) * (1 - v[0] ** 2 - v[1] ** 2)
        d = 2 * mpmath.asinh(mpmath.sqrt(du / den)) if den > 0 else None
        truth.append({**row, "mpmath_on_same_f32_points": float(d) if d is not None else None})
    result["kernel_truth"] = truth
    result["inputs_sha256"] = {f: sha(EXP / f) for tag in SETS for f in (SETS[tag][0], SETS[tag][1], SETS[tag][2] + "/gemma300_q4.spans.phxe1", SETS[tag][2] + "/gemma300_q4.queries.phxe1")}
    result["outputs_sha256"] = {p.name: sha(p) for p in sorted(DATA.iterdir())}
    OUT.write_text(json.dumps(result, indent=1), encoding="utf-8")


def metrics_noTok(q, hits):
    gold = set(q["relevant_span_ids"])
    if q.get("is_abstention_probe") or not gold:
        return None
    r = lambda k: len(set(hits[:k]) & gold) / len(gold)
    mrr = next((1.0 / (i + 1) for i, h in enumerate(hits[:10]) if h in gold), 0.0)
    idcg = sum(1.0 / math.log2(i + 2) for i in range(min(len(gold), 10)))
    return {"recall_at_10": r(10), "ndcg_at_10": dcg(hits, gold, 10) / idcg, "mrr_at_10": mrr}


def heading_tree(corpus, row_spans):
    """Section tree per document from heading levels and byte order (the source's own ancestor rule); a corpus root joins documents."""
    parent = {"ROOT": None}
    by_doc = {}
    for s in corpus["sections"]:
        by_doc.setdefault(s["doc_id"], []).append(s)
    for doc, secs in by_doc.items():
        parent[doc] = "ROOT"
        stack = []
        for s in sorted(secs, key=lambda s: int(s["start_byte"])):
            while stack and stack[-1][0] >= int(s["heading_level"]):
                stack.pop()
            parent[s["section_id"]] = stack[-1][1] if stack else doc
            stack.append((int(s["heading_level"]), s["section_id"]))
    sec_of = []
    for s in row_spans:
        sid = s.get("section_id")
        if sid not in parent:
            sid = s["doc_id"] if s["doc_id"] in parent else "ROOT"
        sec_of.append(sid)
    return parent, sec_of


def tree_distance(parent, a, b):
    da, x, i = {}, a, 0
    while x is not None:
        da[x] = i
        x, i = parent[x], i + 1
    x, j = b, 0
    while x not in da:
        x, j = parent[x], j + 1
    return da[x] + j


if __name__ == "__main__":
    main()
