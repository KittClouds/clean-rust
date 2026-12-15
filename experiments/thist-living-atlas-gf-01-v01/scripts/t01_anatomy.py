"""T01-A/B/C anatomy of admitted real populations (descriptive; no configuration selection uses it).

Usage: python -I -B t01_anatomy.py  -> results/T01-ANATOMY-V01.json
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import t01_fit as F  # noqa: E402
from common import POPS, RESULTS, SEED, dq_rows, exact_topk, load_population, load_queries, np  # noqa: E402

GRID = [8, 16, 32, 64, 96, 128, 192, 256, 384]


def spectrum_stats(lam):
    lam = np.clip(lam, 0, None)
    p = lam / lam.sum()
    return {"participation_ratio": float(lam.sum() ** 2 / np.sum(lam ** 2)),
            "effective_rank_entropy": float(np.exp(-np.sum(p[p > 0] * np.log(p[p > 0])))),
            "energy_captured": {str(k): float(p[:k].sum()) for k in GRID},
            "rank_for_energy": {str(t): int(np.searchsorted(np.cumsum(p), t) + 1) for t in (0.5, 0.8, 0.9, 0.95, 0.99)},
            "top_eigen": [float(v) for v in lam[:16]]}


def knn_sample(x64, sample, k):
    """k nearest neighbours (cosine on unit vectors) of sample rows within the full population, self excluded."""
    s = x64[sample] @ x64.T
    s[np.arange(len(sample)), sample] = -np.inf
    idx = np.argpartition(-s, k, axis=1)[:, :k]
    sims = np.take_along_axis(s, idx, 1)
    o = np.argsort(-sims, axis=1)
    return np.take_along_axis(idx, o, 1), np.take_along_axis(sims, o, 1)


def intrinsic_dims(x64, rng):
    n = len(x64)
    sample = rng.choice(n, size=min(n, 2000), replace=False)
    idx, sims = knn_sample(x64, sample, 20)
    dist = np.sqrt(np.maximum(2 - 2 * sims, 1e-18))
    mu = dist[:, 1] / np.maximum(dist[:, 0], 1e-12)  # TwoNN
    mu = mu[np.isfinite(mu) & (mu > 1)]
    two_nn = float(len(mu) / np.sum(np.log(mu)))
    mle = {}
    for k in (10, 20):
        lk = np.log(dist[:, k - 1:k] / np.maximum(dist[:, : k - 1], 1e-12))
        m = (k - 2) / np.sum(lk, axis=1)
        mle[str(k)] = float(np.mean(m[np.isfinite(m)]))
    return {"twonn": two_nn, "levina_bickel_mle": mle, "sample": int(len(sample)),
            "nn1_cosine_p50": float(np.median(sims[:, 0])), "nn10_cosine_p50": float(np.median(sims[:, 9])),
            "near_duplicate_rows_cos_ge_0_995": int(np.sum(sims[:, 0] >= 0.995)), "_idx": idx}


def hubness(x64, k=10, block=2048):
    n = len(x64)
    occ = np.zeros(n, int)
    for s in range(0, n, block):
        sim = x64[s:s + block] @ x64.T
        sim[np.arange(sim.shape[0]), np.arange(s, s + sim.shape[0])] = -np.inf
        nn = np.argpartition(-sim, k, axis=1)[:, :k]
        np.add.at(occ, nn.ravel(), 1)
    m, sd = occ.mean(), occ.std()
    return {"k": k, "n_k_skewness": float(np.mean((occ - m) ** 3) / sd ** 3), "n_k_max": int(occ.max()),
            "antihub_fraction": float(np.mean(occ == 0)), "top1pct_share_of_occurrences": float(np.sort(occ)[::-1][: max(1, n // 100)].sum() / occ.sum())}


def local_reconstruction(x64, nn_idx, u_global, rng):
    out = {}
    pick = rng.choice(len(nn_idx), size=min(300, len(nn_idx)), replace=False)
    for r in (4, 8, 16):
        loc, glo = [], []
        for i in pick:
            nb = x64[nn_idx[i]]
            y = nb - nb.mean(0)
            tot = np.sum(y * y)
            if tot <= 0:
                continue
            sv = np.linalg.svd(y, compute_uv=False)
            loc.append(1 - np.sum(sv[:r] ** 2) / tot)
            pr = y @ u_global[:r].T
            glo.append(1 - np.sum(pr * pr) / tot)
        out[str(r)] = {"local_pca_residual_energy_p50": float(np.median(loc)), "global_pca_residual_energy_p50": float(np.median(glo))}
    return out


def query_anatomy(tq, td, dqv, u_full, mu, cov_eig):
    res = {}
    for name, q in (("TQ", tq), ("TD", td), ("DQ", dqv)):
        q = q.astype(np.float64)
        a = q.T @ q / len(q)
        lam = np.linalg.eigvalsh(a)[::-1]
        cap = {}
        for k in GRID:
            e = np.sum((q @ u_full[:k].T) ** 2, axis=1) / np.sum(q * q, axis=1)
            cap[str(k)] = {"captured_energy_mean": float(e.mean()), "norm_participation_mean": float(np.sqrt(e).mean()),
                           "residual_norm_mean": float(np.sqrt(1 - e).mean()), "isotropic_reference": k / 768}
        qc = q - q.mean(0)
        lamc = np.linalg.eigvalsh(qc.T @ qc / len(q))[::-1]
        res[name] = {"n": int(len(q)), "second_moment": spectrum_stats(lam), "centered_spectrum": spectrum_stats(lamc),
                     "mean_query_norm_of_mean": float(np.linalg.norm(q.mean(0))),
                     "center_score_share_mean": float(np.mean(np.abs(q @ mu))),
                     "doc_pca_capture": cap}
    a = tq.astype(np.float64).T @ tq.astype(np.float64) / len(tq)
    wa, va = np.linalg.eigh(a)
    ah = (va * np.sqrt(np.clip(wa, 0, None))) @ va.T
    wc, vc = np.linalg.eigh(cov_eig)
    ch = (vc * np.sqrt(np.clip(wc, 0, None))) @ vc.T
    sv = np.linalg.svd(ah @ ch, compute_uv=False)
    tail = np.cumsum((sv ** 2)[::-1])[::-1]
    lamc = np.clip(np.linalg.eigvalsh(cov_eig)[::-1], 0, None)
    res["joint_spectrum_TQ"] = {
        "optimal_linear_score_error_tail_at_k": {str(k): float(tail[k]) for k in GRID},
        "total": float(tail[0]),
        "pca_reconstruction_tail_at_k": {str(k): float(lamc[k:].sum()) for k in GRID},
        "rank_for_99pct_joint": int(np.searchsorted(np.cumsum(sv ** 2) / np.sum(sv ** 2), 0.99) + 1),
        "rank_for_99pct_doc": int(np.searchsorted(np.cumsum(lamc) / lamc.sum(), 0.99) + 1)}
    # principal angles between the top-32 query second-moment subspace and top-32 document PCA subspace
    s = np.linalg.svd(va[:, ::-1][:, :32].T @ u_full[:32].T, compute_uv=False)
    res["query_doc_subspace_cosines_top32"] = {"mean": float(s.mean()), "min": float(s.min()), "max": float(s.max())}
    return res


def decision_anatomy(x64, q, u_full, mu, meta=None):
    ref, refs, s_all = exact_topk(x64, q.astype(np.float64), 11)
    m1 = refs[:, 0] - refs[:, 1]
    m10 = refs[:, 9] - refs[:, 10]
    out = {"n": int(len(q)),
           "top1_margin": {"p10": float(np.quantile(m1, .1)), "p50": float(np.median(m1)), "p90": float(np.quantile(m1, .9))},
           "k10_margin": {"p10": float(np.quantile(m10, .1)), "p50": float(np.median(m10)), "p90": float(np.quantile(m10, .9))},
           "near_tie_k10_lt_1e-3": float(np.mean(m10 < 1e-3)), "near_tie_k10_lt_1e-4": float(np.mean(m10 < 1e-4)),
           "score_at_rank10_p50": float(np.median(refs[:, 9])), "score_top1_p50": float(np.median(refs[:, 0]))}
    # decision dimension: energy of the boundary contrast x10 - x11 outside the top-k document PCA subspace
    diff = x64[ref[:, 9]] - x64[ref[:, 10]]
    dn = np.sum(diff * diff, axis=1)
    out["boundary_contrast_energy_outside_pca"] = {
        str(k): float(np.median(1 - np.sum((diff @ u_full[:k].T) ** 2, axis=1) / np.maximum(dn, 1e-30))) for k in GRID}
    # query-weighted decision error: (q^T (I-P) diff) relative to the true margin
    qq = q.astype(np.float64)
    rel = {}
    for k in (32, 64, 96, 128, 192):
        lost = np.einsum("ij,ij->i", qq, diff) - np.einsum("ij,ij->i", qq @ u_full[:k].T, diff @ u_full[:k].T)
        rel[str(k)] = {"abs_lost_margin_p50": float(np.median(np.abs(lost))),
                       "fraction_lost_exceeds_margin": float(np.mean(np.abs(lost) > m10))}
    out["boundary_margin_loss_under_projection"] = rel
    if meta is not None:
        ranks = []
        for j, m in enumerate(meta):
            tg = set(m["target_rows"])
            order = np.argsort(-s_all[j], kind="stable")
            pos = next((i for i, r in enumerate(order[:100]) if r in tg), None)
            ranks.append(pos)
        ranks = np.array([r if r is not None else 999 for r in ranks])
        out["known_item_exact"] = {"hit1": float(np.mean(ranks < 1)), "hit10": float(np.mean(ranks < 10)),
                                   "hit100": float(np.mean(ranks < 100)), "mrr10": float(np.mean(np.where(ranks < 10, 1 / (ranks + 1), 0)))}
    return out


def main():
    rng = np.random.default_rng(SEED)
    out = {}
    for pid in POPS:
        x, ids, book, split = load_population(pid)
        x64 = x.astype(np.float64)
        meta, tq, td = load_queries(pid)
        dq = dq_rows(pid, split)
        norms = np.linalg.norm(x64, axis=1)
        mu = x64.mean(0)
        cov = (x64 - mu).T @ (x64 - mu) / len(x64)
        lam = np.linalg.eigvalsh(cov)[::-1]
        u_full = np.linalg.eigh(cov)[1][:, ::-1].T
        rs = rng.choice(len(x64), size=(4000, 2))
        cos_pairs = np.einsum("ij,ij->i", x64[rs[:, 0]], x64[rs[:, 1]])
        idim = intrinsic_dims(x64, rng)
        nn_idx = idim.pop("_idx")
        pop = {"rows": int(len(x)), "norm": {"min": float(norms.min()), "max": float(norms.max())},
               "mean_vector_norm": float(np.linalg.norm(mu)),
               "random_pair_cosine": {"mean": float(cos_pairs.mean()), "p05": float(np.quantile(cos_pairs, .05)), "p95": float(np.quantile(cos_pairs, .95))},
               "global_centered_spectrum": spectrum_stats(lam), "intrinsic_dimension": idim,
               "hubness": hubness(x64), "local_reconstruction_k20": local_reconstruction(x64, nn_idx, u_full, rng)}
        if pid == "FOX":  # per-book drift and subspace overlap (books are the only revision/partition axis here)
            books = sorted(set(book))
            bases, means = {}, {}
            for b in books:
                xb = x64[book == b]
                means[b] = xb.mean(0)
                bases[b] = F.pca(xb - means[b], 32)[0]
            pop["book_drift"] = {b: {"rows": int(np.sum(book == b)), "mean_shift_from_global": float(np.linalg.norm(means[b] - mu)),
                                     "subspace_cosine_mean_vs_global_top32": float(np.linalg.svd(bases[b] @ u_full[:32].T, compute_uv=False).mean())}
                                 for b in books}
            pop["book_subspace_overlap_top32"] = {f"{a}|{b}": float(np.linalg.svd(bases[a] @ bases[b].T, compute_uv=False).mean())
                                                  for i, a in enumerate(books) for b in books[i + 1:]}
        out[pid] = {"population": pop,
                    "query": query_anatomy(tq, td, x[dq], u_full, mu, cov),
                    "decision_TQ": decision_anatomy(x64, tq, u_full, mu, meta),
                    "decision_TD": decision_anatomy(x64, td, u_full, mu, meta),
                    "decision_DQ_self_included": decision_anatomy(x64, x[dq], u_full, mu)}
        print(pid, "done", flush=True)
    # cross-habitat subspace overlap (top-32 global PCA)
    bases = {}
    for pid in POPS:
        x, *_ = load_population(pid)
        x64 = x.astype(np.float64)
        bases[pid] = F.pca(x64 - x64.mean(0), 32)[0]
    out["cross_habitat_subspace_cosine_top32"] = {f"{a}|{b}": float(np.linalg.svd(bases[a] @ bases[b].T, compute_uv=False).mean())
                                                  for a in POPS for b in POPS if a < b}
    (RESULTS / "T01-ANATOMY-V01.json").write_text(json.dumps(out, indent=1))


if __name__ == "__main__":
    main()
