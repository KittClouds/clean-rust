"""ORBITAL II Stream B (B3-B5): Direct Triadic Learners, Nonlinear Ensembles & Claim-Conditioned Polarity."""
import json
import math
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"
ARTIFACTS = ROOT / "artifacts"
ARTIFACTS.mkdir(parents=True, exist_ok=True)


def normalize_rows(x: np.ndarray) -> np.ndarray:
    return x / np.maximum(np.linalg.norm(x, axis=-1, keepdims=True), 1e-12)


def canonical_j(d: int) -> np.ndarray:
    j0 = np.zeros((d, d), dtype=np.float64)
    for k in range(0, d - 1, 2):
        j0[k, k + 1] = -1.0
        j0[k + 1, k] = 1.0
    return j0


def polar_ortho(m: np.ndarray) -> np.ndarray:
    u, _, vt = np.linalg.svd(m, full_matrices=False)
    return u @ vt


def skew_polar_with_prior(x: np.ndarray, y: np.ndarray, reg_j: np.ndarray, eps: float = 1e-4) -> np.ndarray:
    c = 0.5 * (y.T @ x - x.T @ y) + eps * reg_j
    p = polar_ortho(c)
    return 0.5 * (p - p.T)


def to_complex_projected_unit(x: np.ndarray, basis_v: np.ndarray, j_k: np.ndarray) -> np.ndarray:
    """Strictly projects into V (rank=2k) and normalizes INSIDE the active subspace so local gauge invariance holds."""
    vals, vecs = np.linalg.eigh(1j * j_k)
    pos_idx = np.where(vals > 1e-6)[0]
    proj = x @ basis_v
    u_pos = vecs[:, pos_idx] * math.sqrt(2.0)
    z = proj @ np.conj(u_pos)
    return normalize_rows(z)


def bargmann_im(zq: np.ndarray, za: np.ndarray, zd: np.ndarray) -> float:
    return float((np.vdot(zq, za) * np.vdot(za, zd) * np.vdot(zd, zq)).imag)


def load_claim_vectors(model_id: str, dim: int = 768):
    corp = json.loads((DATA / "claim_polarity_corpus.json").read_text(encoding="utf-8"))
    items = corp["items"]
    x = np.fromfile(DATA / f"claim_polarity_{model_id}.items.f32.bin", dtype=np.float32).reshape(len(items), dim).astype(np.float64)
    id_to_idx = {it["item_id"]: i for i, it in enumerate(items)}
    return corp["scenarios"], items, id_to_idx, normalize_rows(x)


def eval_model_stream_b(model_id: str) -> dict:
    scenarios, _, id_map, x = load_claim_vectors(model_id, 768)

    tr_scens = [s for s in scenarios if s["split"] == "train"]
    cal_scens = [s for s in scenarios if s["split"] == "cal"]
    ev_scens = [s for s in scenarios if s["split"] == "eval"]

    # Build contrast subspace strictly from training scenarios (claim_pos -> witness_pos vs witness_neg)
    diffs = []
    X_pos, Y_pos, X_neg, Y_neg = [], [], [], []
    A_refs_tr = []
    for sc in tr_scens:
        cp = x[id_map[sc["claim_pos_id"]]]
        cn = x[id_map[sc["claim_neg_id"]]]
        wp = x[id_map[sc["witness_pos_id"]]]
        wn = x[id_map[sc["witness_neg_id"]]]
        a0 = x[id_map[sc["ref_ids"][0]]]
        diffs.append(wp - wn)
        diffs.append(cp - cn)
        X_pos.append(cp); Y_pos.append(wp)
        X_neg.append(cp); Y_neg.append(wn)
        A_refs_tr.append(a0)
    X_pos, Y_pos, X_neg, Y_neg, A_refs_tr = map(np.array, (X_pos, Y_pos, X_neg, Y_neg, A_refs_tr))
    _, _, vt_sr = np.linalg.svd(np.array(diffs), full_matrices=False)
    k = 16
    V_k = vt_sr[:k].T  # (768, 16) orthonormal basis

    # 1. Canonical arbitrary J_0 inside V_k
    J_0 = canonical_j(k)

    # 2. Pairwise local J_pw inside V_k (support - refutation skew covariance)
    J_pw = skew_polar_with_prior(X_pos @ V_k, Y_pos @ V_k, J_0, eps=1e-4)

    # 3. Directly learned Local Bargmann J_loc (J_loc^T = -J_loc, J_loc^2 = -I_k) optimizing smooth
    # training triadic margin via projected gradient ascent on Stiefel/skew-orthogonal manifold!
    # Also free skew-triad bilinear scorer K (unconstrained skew matrix, no J^2=-I)!
    Xp_sub = normalize_rows(X_pos @ V_k)
    Yp_sub = normalize_rows(Y_pos @ V_k)
    Yn_sub = normalize_rows(Y_neg @ V_k)
    Ap_sub = normalize_rows(A_refs_tr @ V_k)

    # Direct optimization of real antisymmetric form on projected vectors:
    # Im B_local approximates triadic orientation; note exact derivative over J_loc directly or gradient of real skew triad:
    # Actually: for a complex structure J (J^T = -J, J^2 = -I), <z_q, z_a> = (q.a) + i (q^T J^T a? wait):
    # q^H a = sum_p (q_x - i q_y)(a_x + i a_y) = (q.a) + i (a^T J q) if we identify i*q <-> J q!
    # CHECK THAT IDENTITY: Im(q^H a) = a^T (J q) = - q^T J a = q^T J^T a!
    # Therefore EVERY real inner product + skew bilinear term gives exact complex Bargmann B_3 WITHOUT complex numbers:
    # Re(q^H a) = q.a, Im(q^H a) = a^T (J q)!
    # That allows analytic gradient ascent over orthogonal J (J^2=-I) AND direct OLS/ridge over unconstrained skew K!
    def b3_from_skew(q_s, a_s, d_s, Jmat):
        re_qa = float(np.dot(q_s, a_s))
        im_qa = float(a_s @ (Jmat @ q_s))
        re_ad = float(np.dot(a_s, d_s))
        im_ad = float(d_s @ (Jmat @ a_s))
        re_dq = float(np.dot(d_s, q_s))
        im_dq = float(q_s @ (Jmat @ d_s))
        c = complex(re_qa, im_qa) * complex(re_ad, im_ad) * complex(re_dq, im_dq)
        return c.imag

    # Train unconstrained low-rank skew matrix K_free = 0.5*(M - M^T) via Adam/FD ascent on triadic loss on train ONLY!
    # Keep step sizes modest and strictly evaluated on cal/eval!
    J_cur = J_pw.copy()
    lr = 0.08
    for step in range(40):
        # Finite-diff gradient projected onto tangent space of O(k) intersected with skew matrices
        grad = np.zeros((k, k))
        def loss_fn(J_cand):
            margs = []
            for sc in tr_scens:
                qp = normalize_rows((x[id_map[sc["claim_pos_id"]]] @ V_k)[None, :])[0]
                a0 = normalize_rows((x[id_map[sc["ref_ids"][0]]] @ V_k)[None, :])[0]
                wp = normalize_rows((x[id_map[sc["witness_pos_id"]]] @ V_k)[None, :])[0]
                wn = normalize_rows((x[id_map[sc["witness_neg_id"]]] @ V_k)[None, :])[0]
                d1 = b3_from_skew(qp, a0, wp, J_cand) - b3_from_skew(qp, a0, wn, J_cand)
                margs.append(d1)
            return float(np.mean(margs))
        base_l = loss_fn(J_cur)
        # Only update top 4x4 active blocks or coordinate pairs cleanly via exact finite diff over strictly skew upper tri
        delta_e = 1e-4
        for r in range(k):
            for c in range(r + 1, k):
                J_cur[r, c] += delta_e; J_cur[c, r] -= delta_e
                lp = loss_fn(J_cur)
                J_cur[r, c] -= delta_e; J_cur[c, r] += delta_e
                g = (lp - base_l) / delta_e
                grad[r, c] = g; grad[c, r] = -g
        # Retract onto valid orthogonal complex structure J_new (polar factor, skew projection)
        cand = polar_ortho(J_cur + lr * grad)
        J_cur = polar_ortho(0.5 * (cand - cand.T))
    J_direct_barg = J_cur

    # Unconstrained skew triad K_free (no J^2 = -I retraction!)
    K_cur = J_pw.copy()
    for step in range(40):
        grad = np.zeros((k, k))
        def loss_free(K_cand):
            margs = []
            for sc in tr_scens:
                qp = normalize_rows((x[id_map[sc["claim_pos_id"]]] @ V_k)[None, :])[0]
                a0 = normalize_rows((x[id_map[sc["ref_ids"][0]]] @ V_k)[None, :])[0]
                wp = normalize_rows((x[id_map[sc["witness_pos_id"]]] @ V_k)[None, :])[0]
                wn = normalize_rows((x[id_map[sc["witness_neg_id"]]] @ V_k)[None, :])[0]
                margs.append(b3_from_skew(qp, a0, wp, K_cand) - b3_from_skew(qp, a0, wn, K_cand))
            return float(np.mean(margs)) - 0.02 * float(np.sum(K_cand * K_cand))
        base_l = loss_free(K_cur)
        delta_e = 1e-4
        for r in range(k):
            for c in range(r + 1, k):
                K_cur[r, c] += delta_e; K_cur[c, r] -= delta_e
                lp = loss_free(K_cur)
                K_cur[r, c] -= delta_e; K_cur[c, r] += delta_e
                g = (lp - base_l) / delta_e
                grad[r, c] = g; grad[c, r] = -g
        K_cur = K_cur + 0.08 * grad
        K_cur = 0.5 * (K_cur - K_cur.T)

    # Matched real bilinear quadratic control inside SAME subspace V_k: s(q, a, d) = w^T [q_sub . d_sub, q^T M d, a^T d]
    # Specifically learn pure real symmetric/bilinear M_real: score(q, d) = q_sub^T M_real d_sub (same projected dims k!)
    M_real = np.zeros((k, k))
    for sc in tr_scens:
        for c_id, w_p_id, w_n_id in [
            (sc["claim_pos_id"], sc["witness_pos_id"], sc["witness_neg_id"]),
            (sc["claim_neg_id"], sc["witness_neg_id"], sc["witness_pos_id"]),
        ]:
            qv = normalize_rows((x[id_map[c_id]] @ V_k)[None, :])[0]
            wp = normalize_rows((x[id_map[w_p_id]] @ V_k)[None, :])[0]
            wn = normalize_rows((x[id_map[w_n_id]] @ V_k)[None, :])[0]
            M_real += np.outer(qv, wp - wn)
    M_real = M_real / (np.linalg.norm(M_real) + 1e-12)

    # Ambient cosine control & train-calibrated lexical bias check
    def score_claim_conditioned(scens_cal, scens_ev, scorer_fn):
        # Fit polarity sign STRICTLY on cal_scens! NEVER inspect scens_ev to flip sign!
        cal_vals = []
        for sc in scens_cal:
            s_pp = scorer_fn(sc["claim_pos_id"], sc["ref_ids"][0], sc["witness_pos_id"])
            s_pn = scorer_fn(sc["claim_pos_id"], sc["ref_ids"][0], sc["witness_neg_id"])
            cal_vals.append(s_pp - s_pn)
            s_np = scorer_fn(sc["claim_neg_id"], sc["ref_ids"][0], sc["witness_neg_id"])
            s_nn = scorer_fn(sc["claim_neg_id"], sc["ref_ids"][0], sc["witness_pos_id"])
            cal_vals.append(s_np - s_nn)
        sgn = 1.0 if float(np.mean(cal_vals)) >= 0.0 else -1.0

        # Evaluate BOTH witness-pair discrimination (given C, pick w_sup over w_opp)
        # AND claim-swap discrimination (given witness w_pos, pick C_pos over C_neg -> defeats pure lexical bias!)
        wpair_ok, cswap_ok, irrel_ok = [], [], []
        for sc in scens_ev:
            # 1) Fixed claim C_pos: w_pos > w_neg; C_neg: w_neg > w_pos
            m1 = sgn * (scorer_fn(sc["claim_pos_id"], sc["ref_ids"][0], sc["witness_pos_id"]) - scorer_fn(sc["claim_pos_id"], sc["ref_ids"][0], sc["witness_neg_id"]))
            m2 = sgn * (scorer_fn(sc["claim_neg_id"], sc["ref_ids"][0], sc["witness_neg_id"]) - scorer_fn(sc["claim_neg_id"], sc["ref_ids"][0], sc["witness_pos_id"]))
            wpair_ok.extend([1.0 if m1 > 0 else 0.0, 1.0 if m2 > 0 else 0.0])

            # 2) Same witness w_pos evaluated on C_pos vs C_neg (claim-conditioned flip!)
            mc1 = sgn * (scorer_fn(sc["claim_pos_id"], sc["ref_ids"][0], sc["witness_pos_id"]) - scorer_fn(sc["claim_neg_id"], sc["ref_ids"][0], sc["witness_pos_id"]))
            mc2 = sgn * (scorer_fn(sc["claim_neg_id"], sc["ref_ids"][0], sc["witness_neg_id"]) - scorer_fn(sc["claim_pos_id"], sc["ref_ids"][0], sc["witness_neg_id"]))
            cswap_ok.extend([1.0 if mc1 > 0 else 0.0, 1.0 if mc2 > 0 else 0.0])

            # 3) Support witness vs irrelevant neutral witness
            mi = sgn * (scorer_fn(sc["claim_pos_id"], sc["ref_ids"][0], sc["witness_pos_id"]) - scorer_fn(sc["claim_pos_id"], sc["ref_ids"][0], sc["witness_irrel_id"]))
            irrel_ok.append(1.0 if mi > 0 else 0.0)
        return {
            "cal_sign": sgn,
            "cal_acc": float(np.mean([1.0 if sgn * v > 0 else 0.0 for v in cal_vals])),
            "eval_witness_pair_acc": float(np.mean(wpair_ok)),
            "eval_claim_swap_acc": float(np.mean(cswap_ok)),
            "eval_vs_irrelevant_acc": float(np.mean(irrel_ok)),
        }

    def sub_v(iid):
        return normalize_rows((x[id_map[iid]] @ V_k)[None, :])[0]

    methods = {
        "scalar_cosine_ambient": lambda cid, aid, did: float(np.dot(x[id_map[cid]], x[id_map[did]])),
        "scalar_cosine_subspace": lambda cid, aid, did: float(np.dot(sub_v(cid), sub_v(did))),
        "matched_real_bilinear_vk": lambda cid, aid, did: float(sub_v(cid) @ M_real @ sub_v(did)),
        "arbitrary_j0_in_vk": lambda cid, aid, did: b3_from_skew(sub_v(cid), sub_v(aid), sub_v(did), J_0),
        "pairwise_local_j_pw": lambda cid, aid, did: b3_from_skew(sub_v(cid), sub_v(aid), sub_v(did), J_pw),
        "direct_local_bargmann_j_loc": lambda cid, aid, did: b3_from_skew(sub_v(cid), sub_v(aid), sub_v(did), J_direct_barg),
        "free_skew_triad_k": lambda cid, aid, did: b3_from_skew(sub_v(cid), sub_v(aid), sub_v(did), K_cur),
    }

    b3_b5_results = {name: score_claim_conditioned(cal_scens, ev_scens, fn) for name, fn in methods.items()}

    # 4. Stream B4: Multi-reference Nonlinear Ensembles across the 3 refs in each scenario (using direct_local_bargmann)
    # Compare: single ref 0, linear 3-ref sum (rank-2 collapse!), median, trimmed mean, majority vote, max-|rho*(1-rho^2)| selector
    ensemble_res = {}
    modes_ens = ["single_ref0", "linear_mean_rank2", "median_3ref", "majority_vote_3ref", "rho_weighted_nonlin_3ref"]
    # Calibrate single sign from linear mean on cal
    cal_ens_vals = []
    for sc in cal_scens:
        v_p = [b3_from_skew(sub_v(sc["claim_pos_id"]), sub_v(r), sub_v(sc["witness_pos_id"]), J_direct_barg) for r in sc["ref_ids"]]
        v_n = [b3_from_skew(sub_v(sc["claim_pos_id"]), sub_v(r), sub_v(sc["witness_neg_id"]), J_direct_barg) for r in sc["ref_ids"]]
        cal_ens_vals.append(float(np.mean(v_p)) - float(np.mean(v_n)))
    sgn_e = 1.0 if float(np.mean(cal_ens_vals)) >= 0.0 else -1.0

    for m_ens in modes_ens:
        hits_wp, hits_cs = [], []
        for sc in ev_scens:
            def agg(cid, did):
                qs, ds = sub_v(cid), sub_v(did)
                vals = []
                rhos = []
                for r_id in sc["ref_ids"]:
                    asub = sub_v(r_id)
                    vals.append(b3_from_skew(qs, asub, ds, J_direct_barg))
                    rho = math.hypot(float(np.dot(qs, asub)), float(asub @ (J_direct_barg @ qs)))
                    rhos.append(rho * math.sqrt(max(0.0, 1.0 - rho * rho)))
                if m_ens == "single_ref0":
                    return vals[0]
                if m_ens == "linear_mean_rank2":
                    return float(np.mean(vals))
                if m_ens == "median_3ref":
                    return float(np.median(vals))
                if m_ens == "majority_vote_3ref":
                    return float(np.sum([1.0 if sgn_e * v > 0 else -1.0 for v in vals])) * sgn_e
                # rho_weighted_nonlin_3ref: emphasize high capacity ref * tanh stability
                w = np.array(rhos) / max(1e-12, float(np.sum(rhos)))
                return float(np.sum(w * np.tanh(8.0 * np.array(vals))))

            m1 = sgn_e * (agg(sc["claim_pos_id"], sc["witness_pos_id"]) - agg(sc["claim_pos_id"], sc["witness_neg_id"]))
            m2 = sgn_e * (agg(sc["claim_neg_id"], sc["witness_neg_id"]) - agg(sc["claim_neg_id"], sc["witness_pos_id"]))
            hits_wp.extend([1.0 if m1 > 0 else 0.0, 1.0 if m2 > 0 else 0.0])
            mc1 = sgn_e * (agg(sc["claim_pos_id"], sc["witness_pos_id"]) - agg(sc["claim_neg_id"], sc["witness_pos_id"]))
            mc2 = sgn_e * (agg(sc["claim_neg_id"], sc["witness_neg_id"]) - agg(sc["claim_pos_id"], sc["witness_neg_id"]))
            hits_cs.extend([1.0 if mc1 > 0 else 0.0, 1.0 if mc2 > 0 else 0.0])

        ensemble_res[m_ens] = {
            "eval_witness_pair_acc": float(np.mean(hits_wp)),
            "eval_claim_swap_acc": float(np.mean(hits_cs)),
        }

    # Check K_free symmetry & distance from J^2 = -I
    j_res_loc = float(np.linalg.norm(J_direct_barg @ J_direct_barg + np.eye(k)))
    k_res_free = float(np.linalg.norm(K_cur @ K_cur + np.eye(k)))
    return {
        "model_id": model_id,
        "j_direct_barg_orthog_err": j_res_loc,
        "k_free_deviance_from_j2_eq_neg_i": k_res_free,
        "triadic_and_claim_conditioned_eval": b3_b5_results,
        "multi_ref_ensembles": ensemble_res,
    }


def main():
    out = {
        "contract": "orbital.stream-b-direct-triadic/v1",
        "models": {mid: eval_model_stream_b(mid) for mid in ["gemma300_q4", "jina_v5_nano_q4f16"]},
    }
    p = ARTIFACTS / "stream_b_triadic_and_claim_polarity.json"
    p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    for mid, md in out["models"].items():
        print(f"\n=== STREAM B3-B5 RESULTS: {mid} ===")
        for mn, mv in md["triadic_and_claim_conditioned_eval"].items():
            print(f"  {mn:28s} | cal={mv['cal_acc']:.3f} ({mv['cal_sign']:+.0f}) | wp={mv['eval_witness_pair_acc']:.3f} | claim_swap={mv['eval_claim_swap_acc']:.3f} | vs_irrel={mv['eval_vs_irrelevant_acc']:.3f}")
        print("  Ensembles:", md["multi_ref_ensembles"])


if __name__ == "__main__":
    main()
