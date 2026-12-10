"""Fit Fusion I operators strictly on GF-II train_dev (E01..E10, t00..t09) and export JSON packs for Python & Rust."""
import json
import math
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parent.parent
GF2 = ROOT.parent / "orbital-greenfield-02"
DATA = ROOT / "data"
ARTIFACTS = ROOT / "artifacts"
ARTIFACTS.mkdir(parents=True, exist_ok=True)


def normalize_rows(x: np.ndarray) -> np.ndarray:
    return x / np.maximum(np.linalg.norm(x, axis=-1, keepdims=True), 1e-12)


def polar_ortho(m: np.ndarray) -> np.ndarray:
    u, _, vt = np.linalg.svd(m, full_matrices=False)
    return u @ vt


def learn_unitary_skew_sub(x_p: np.ndarray, y_p: np.ndarray) -> np.ndarray:
    """Construct exact skew-orthogonal J_sub inside R^k (J_sub^T = -J_sub, J_sub^2 = -I_k)."""
    k = x_p.shape[1]
    assert k % 2 == 0
    skew = 0.5 * (y_p.T @ x_p - x_p.T @ y_p)
    # Closest orthogonal skew matrix via Schur / polar of antisymmetric matrix:
    # Diagonalize i * skew (Hermitian) -> real orthogonal blocks +-i -> force exact eigenvalues +-i!
    eigvals, eigvecs = np.linalg.eigh(1j * skew)
    # Build real orthonormal basis paired as (u_j, v_j) for positive eigvals > 0
    pos_idx = np.argsort(eigvals)[::-1][: k // 2]
    # Use Schur decomposition cleanly via complex eigpairs
    pairs = []
    for idx in pos_idx:
        vec = eigvecs[:, idx]
        re = np.real(vec)
        im = np.imag(vec)
        re = re / max(np.linalg.norm(re), 1e-12)
        im = im - (re @ im) * re
        im = im / max(np.linalg.norm(im), 1e-12)
        pairs.append((re, im))
    # Re-orthogonalize full basis Q via QR just to eliminate float roundoff
    cols = []
    for re, im in pairs:
        cols.append(re)
        cols.append(im)
    Q, _ = np.linalg.qr(np.column_stack(cols))
    # Canonical 2x2 J in paired basis
    J_blk = np.zeros((k, k), dtype=np.float64)
    for p in range(k // 2):
        a, b = 2 * p, 2 * p + 1
        J_blk[a, b] = -1.0
        J_blk[b, a] = 1.0
    J_sub = Q @ J_blk @ Q.T
    J_sub = 0.5 * (J_sub - J_sub.T)
    return J_sub


def fit_model(model_id: str, eta: float = 0.05, rank_v: int = 16) -> dict:
    corp = json.loads((GF2 / "data" / "factorial_corpus.json").read_text(encoding="utf-8"))
    items = corp["items"]
    x = np.fromfile(GF2 / "data" / f"factorial_{model_id}.items.f32.bin", dtype=np.float32).reshape(len(items), 768).astype(np.float64)
    x = normalize_rows(x)

    rels = ["impl", "sup", "ref", "hyp", "corr"]
    by_etr = {(it["split"], it["entity_id"], it["template_id"], it["role"]): i for i, it in enumerate(items)}
    tr_ents = sorted({it["entity_id"] for it in items if it["split"] == "train_dev"})
    tr_tpls = sorted({it["template_id"] for it in items if it["split"] == "train_dev"})
    E, T = len(tr_ents), len(tr_tpls)

    # Contrast matrices strictly from train_dev (E01..E10, t00..t09)
    C_R = np.zeros((768, 768), dtype=np.float64)
    C_T = np.zeros((768, 768), dtype=np.float64)
    diff_count = 0
    within_count = 0
    src_all = []
    tgt_all = []
    per_rel_pairs = {}
    for rel in rels:
        Xs = []
        Ys = []
        D = np.zeros((E, T, 768), dtype=np.float64)
        for ei, eid in enumerate(tr_ents):
            for ti, tid in enumerate(tr_tpls):
                i0 = by_etr[("train_dev", eid, tid, "root_concept")]
                i1 = by_etr[("train_dev", eid, tid, rel)]
                d = x[i1] - x[i0]
                D[ei, ti] = d
                C_R += np.outer(d, d)
                diff_count += 1
                Xs.append(x[i0])
                Ys.append(x[i1])
        # Within-entity across-template variance
        d_bar_e = D.mean(axis=1, keepdims=True)
        W_mat = (D - d_bar_e).reshape(-1, 768)
        C_T += W_mat.T @ W_mat
        within_count += W_mat.shape[0]
        X_arr = np.array(Xs)
        Y_arr = np.array(Ys)
        src_all.append(X_arr)
        tgt_all.append(Y_arr)
        per_rel_pairs[rel] = (X_arr, Y_arr)

    C_R /= diff_count
    C_T /= within_count

    # Contrast SVD on C_R - C_T (exact GF-II ord_* formula!)
    vals_ct, vecs_ct = np.linalg.eigh(0.5 * (C_T + C_T.T))
    idx_desc = np.argsort(vals_ct)[::-1]
    vals_ct = vals_ct[idx_desc]
    vecs_ct = vecs_ct[:, idx_desc]
    pos_mask = vals_ct > 1e-10
    eigvals_pos = vals_ct[pos_mask]
    eigvecs_pos = vecs_ct[:, pos_mask]
    # Dense exact W = (C_T + eta I)^{-1}
    W_dense = np.linalg.inv(C_T + eta * np.eye(768))

    # Contrast eigendecomposition of C_R - C_T -> rank_v=16 basis V
    M_c = 0.5 * ((C_R - C_T) + (C_R - C_T).T)
    ev_c, ec_c = np.linalg.eigh(M_c)
    V = ec_c[:, ::-1][:, :rank_v] # [768, rank_v]

    # Fit per-relation R_k and b_r strictly in V
    r_mats = []
    b_shifts = []
    for rel in rels:
        Xr, Yr = per_rel_pairs[rel]
        Xp = Xr @ V
        Yp = Yr @ V
        d_p = (Yp - Xp).mean(axis=0)
        R_k = polar_ortho((Yp - d_p).T @ Xp)
        # Check Procrustes center vs shift
        b_r = Yp.mean(axis=0) - Xp.mean(axis=0) @ R_k.T
        r_mats.append(R_k.tolist())
        b_shifts.append(b_r.tolist())

    # Local Complex Structure J_V learned from pooled train_dev pairs projected onto V
    X_pool = np.vstack(src_all) @ V
    Y_pool = np.vstack(tgt_all) @ V
    J_sub_learned = learn_unitary_skew_sub(X_pool, Y_pool)
    J_sub_canon = np.zeros((rank_v, rank_v), dtype=np.float64)
    for p in range(rank_v // 2):
        J_sub_canon[2 * p, 2 * p + 1] = -1.0
        J_sub_canon[2 * p + 1, 2 * p] = 1.0

    # Verify spectral Woodbury accuracy at ranks 16, 32, 64, full_exact vs W_dense!
    woodbury_tiers = {}
    for label, rk in [("rank16", 16), ("rank32", 32), ("rank64", 64), ("full_exact", int(len(eigvals_pos)))]:
        rk_eff = min(rk, len(eigvals_pos))
        uk = eigvecs_pos[:, :rk_eff]
        sk = eigvals_pos[:rk_eff]
        scale = (sk / (eta * (sk + eta)))
        W_wb = (1.0 / eta) * np.eye(768) - uk @ np.diag(scale) @ uk.T
        rel_err = float(np.linalg.norm(W_wb - W_dense) / np.linalg.norm(W_dense))
        woodbury_tiers[label] = {
            "rank": rk_eff,
            "eigvecs_row_major": uk.T.tolist(),
            "eigvals": sk.tolist(),
            "frobenius_rel_err_vs_dense": rel_err,
            "energy_captured": float(sk.sum() / np.maximum(eigvals_pos.sum(), 1e-12)),
        }

    out = {
        "contract": "orbital.fusion-ops/v1",
        "model_id": model_id,
        "dim": 768,
        "rank_v": rank_v,
        "eta": eta,
        "ct_nonzero_rank": int(len(eigvals_pos)),
        "ct_effective_rank": float(math.exp(-np.sum((eigvals_pos / eigvals_pos.sum()) * np.log(eigvals_pos / eigvals_pos.sum())))),
        "ct_top5_eigvals": [float(v) for v in eigvals_pos[:5]],
        "relational_model": {
            "dim": 768,
            "rank": rank_v,
            "relation_names": rels,
            "basis_rows": V.T.reshape(-1).tolist(),
            "r_mats": [np.array(m).reshape(-1).tolist() for m in r_mats],
            "b_shifts": b_shifts,
        },
        "woodbury_tiers": {
            k: {
                "dim": 768,
                "rank": v["rank"],
                "eta": eta,
                "u_rows": [float(val) for row in v["eigvecs_row_major"] for val in row],
                "eigvals": v["eigvals"],
                "frobenius_rel_err_vs_dense": v["frobenius_rel_err_vs_dense"],
                "energy_captured": v["energy_captured"],
            }
            for k, v in woodbury_tiers.items()
        },
        "local_complex_learned": {
            "dim": 768,
            "rank": rank_v,
            "basis_rows": V.T.reshape(-1).tolist(),
            "j_sub": J_sub_learned.reshape(-1).tolist(),
        },
        "local_complex_canon": {
            "dim": 768,
            "rank": rank_v,
            "basis_rows": V.T.reshape(-1).tolist(),
            "j_sub": J_sub_canon.reshape(-1).tolist(),
        },
    }
    return out


def main() -> None:
    summary = {}
    for mid in ["gemma300_q4", "jina_v5_nano_q4f16"]:
        pack = fit_model(mid)
        path = DATA / f"fusion_ops_{mid}.json"
        path.write_text(json.dumps(pack), encoding="utf-8")
        tiers = {k: {"rank": v["rank"], "rel_err": v["frobenius_rel_err_vs_dense"], "energy": v["energy_captured"]} for k, v in pack["woodbury_tiers"].items()}
        summary[mid] = {
            "ct_nonzero_rank": pack["ct_nonzero_rank"],
            "ct_effective_rank": pack["ct_effective_rank"],
            "tiers": tiers,
        }
        print(f"Exported {mid} ops -> {path} | C_T nonzero_rank={pack['ct_nonzero_rank']} eff_rank={pack['ct_effective_rank']:.2f}")
        for tk, tv in tiers.items():
            print(f"  {tk}: rank={tv['rank']} energy={tv['energy']:.4f} frob_err_vs_dense={tv['rel_err']:.3e}")
    (ARTIFACTS / "woodbury_spectrum_summary.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
