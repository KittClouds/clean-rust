"""Stage C for FIREFLY XIV / SBP-12: Geometry of Credit (GF(2) code distance & Bayes decoding, rank-2 twins, real robust credit d=16 K=64, and delayed origin/one-event shadows d=8 K=32)."""
from __future__ import annotations

import itertools
import json
import math
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from sbp12_common import (
    DEV_EPISODES_PER_SEED,
    DEV_SEEDS,
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    EXP_ROOT,
    ResourceMonitor,
    append_dev_iteration,
    append_exposure_ledger,
    append_resource_ledger,
    balanced_accuracy_binary,
    enforce_cpu_priority_and_limits,
    paired_family_stats,
    rotation_matrix,
    safe_rel_gain,
    sha256_seed,
    update_results_section,
    write_json_checked,
    write_jsonl,
)
from sbp12_learners import NLMSLearner, PackedExactRLSLearner
from stage0_sbp12 import solve_canonical_gf2


# ---------------------------------------------------------------------------
# Lane C1/C2/C3: GF(2) code distance & stochastic Bayesian credit + twins
# ---------------------------------------------------------------------------

def exact_code_distance(X: np.ndarray, d: int) -> int:
    """Compute exact minimum nonzero codeword Hamming weight min_{w != 0} wt(X w mod 2)."""
    best = X.shape[0] + 1
    for m in range(1, 1 << d):
        w = np.array([(m >> i) & 1 for i in range(d)], dtype=np.int64)
        wt = int(np.sum((X @ w) % 2))
        if wt < best:
            best = wt
            if best == 0:
                return 0
    return int(best)


def run_c1_distance_verifier() -> Dict[str, Any]:
    """C1: d=4, K=16 repeated basis 4x (d_min=4) vs 15 nonzero + e1 (d_min=8); exhaustive error sets up to weight 4."""
    d, K = 4, 16
    all_nz = [np.array([(m >> i) & 1 for i in range(d)], dtype=np.int64) for m in range(1, 1 << d)]
    X_rep = np.vstack([np.eye(d, dtype=np.int64) for _ in range(4)])  # d_min = 4
    X_dist = np.vstack([np.array(all_nz, dtype=np.int64), np.array([[1, 0, 0, 0]], dtype=np.int64)])  # d_min = 8

    dmin_rep = exact_code_distance(X_rep, d)
    dmin_dist = exact_code_distance(X_dist, d)
    W_all = np.array([[((m >> i) & 1) for i in range(d)] for m in range(1 << d)], dtype=np.int64)

    def _check_error_budget(X: np.ndarray, max_e: int) -> Dict[str, Any]:
        # Precompute clean codewords: 16 x 16
        CW = (W_all @ X.T) % 2
        res_by_e: Dict[str, Any] = {}
        for e in range(max_e + 1):
            total_pairs = 0
            unique_ok = 0
            first_collision = None
            for comb in itertools.combinations(range(K), e):
                err = np.zeros(K, dtype=np.int64)
                for idx in comb:
                    err[idx] = 1
                for wi in range(1 << d):
                    y_obs = CW[wi] ^ err
                    dists = np.sum(CW != y_obs[None, :], axis=1)
                    min_d = int(np.min(dists))
                    winners = np.where(dists == min_d)[0]
                    total_pairs += 1
                    if len(winners) == 1 and int(winners[0]) == wi:
                        unique_ok += 1
                    elif first_collision is None:
                        first_collision = {"true_w": wi, "error_positions": list(comb), "winners": winners.tolist(), "min_dist": min_d}
            res_by_e[f"e_{e}"] = {
                "total_codeword_error_pairs": total_pairs,
                "unique_exact_recoveries": unique_ok,
                "all_unique": (unique_ok == total_pairs),
                "first_collision": first_collision,
            }
        return res_by_e

    rep_check = _check_error_budget(X_rep, 4)
    dist_check = _check_error_budget(X_dist, 4)
    verifier = {
        "d": d,
        "K": K,
        "repeated_basis_4x": {"d_min": dmin_rep, "error_sweep": rep_check},
        "distributed_15nz_plus_e1": {"d_min": dmin_dist, "error_sweep": dist_check},
        "theorem_checks_pass": bool(
            dmin_rep == 4
            and dmin_dist == 8
            and rep_check["e_1"]["all_unique"]
            and (not rep_check["e_2"]["all_unique"])
            and dist_check["e_1"]["all_unique"]
            and dist_check["e_2"]["all_unique"]
            and dist_check["e_3"]["all_unique"]
            and (not dist_check["e_4"]["all_unique"])
        ),
    }
    write_json_checked(EXP_ROOT / "OBSERVATION-CODE-DISTANCE-VERIFIER.json", verifier)
    return verifier


def run_c2_gf2_stochastic_and_c3_twins() -> Tuple[Dict[str, Any], Dict[str, Any]]:
    """C2: d=6, K=32 (6 cells x 120 eps) Bayesian/misspec/max-cons/majority/abstention + C3 Rank-2 Twins."""
    d, K = 6, 32
    all_nz = [np.array([(m >> i) & 1 for i in range(d)], dtype=np.int64) for m in range(1, 1 << d)]
    W_all = np.array([[((m >> i) & 1) for i in range(d)] for m in range(1, 1 << d)], dtype=np.int64)  # 63 nonzero targets (or all 64)
    W_64 = np.array([[((m >> i) & 1) for i in range(d)] for m in range(1 << d)], dtype=np.int64)

    cells_def = [
        ("C2_dist_p0.00", "distributed", 0.00),
        ("C2_dist_p0.10", "distributed", 0.10),
        ("C2_dist_p0.25", "distributed", 0.25),
        ("C2_rep_p0.00", "repeated", 0.00),
        ("C2_rep_p0.10", "repeated", 0.10),
        ("C2_rep_p0.25", "repeated", 0.25),
    ]
    c2_out: Dict[str, Any] = {}
    taus = (0.50, 0.75, 0.90, 0.95)

    for cname, mode, p_err in cells_def:
        ep_metrics: Dict[str, List[float]] = {
            "exact_noiseless_ba": [],
            "exact_noiseless_inconsistent_rate": [],
            "majority_repeat_ba": [],
            "max_cons_ba": [],
            "bayes_decl_forced_ba": [],
            "bayes_decl_logloss": [],
            "bayes_decl_ece": [],
            "bayes_misspec_p01_forced_ba": [],
            "bayes_misspec_p01_logloss": [],
            "d_min": [],
        }
        for tau in taus:
            ep_metrics[f"bayes_tau_{tau:.2f}_ba"] = []
            ep_metrics[f"bayes_tau_{tau:.2f}_cov"] = []

        for fam, seed in EVAL_FAMILIES:
            for ep in range(EVAL_EPISODES_PER_FAM):
                rng_t = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, "stageC_gf2", "target"))
                w_int = int(rng_t.integers(1, 1 << d))
                w_true = np.array([(w_int >> i) & 1 for i in range(d)], dtype=np.int64)

                rng_s = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, "stageC_gf2", f"sup_{mode}"))
                perm = rng_s.permutation(len(all_nz))
                ordered = [all_nz[i] for i in perm]
                # Find full basis first
                pivs = []
                basis = []
                b_idx = set()
                for idx, v in enumerate(ordered):
                    r = v.copy()
                    for pc, pr in pivs:
                        if r[pc]:
                            r ^= pr
                    if np.any(r):
                        pivs.append((int(np.argmax(r)), r))
                        pivs.sort(key=lambda t: t[0])
                        basis.append(v)
                        b_idx.add(idx)
                        if len(basis) == d:
                            break
                if mode == "distributed":
                    sup = list(basis)
                    for idx, v in enumerate(ordered):
                        if len(sup) == K:
                            break
                        if idx not in b_idx:
                            sup.append(v)
                else:
                    # Repeated basis cycle up to K=32 (5 full cycles + first 2)
                    sup = [basis[i % d] for i in range(K)]

                X = np.array(sup, dtype=np.int64)
                d_min = exact_code_distance(X, d)
                ep_metrics["d_min"].append(float(d_min))

                y_clean = (X @ w_true) % 2
                rng_e = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, "stageC_gf2", f"err_{p_err}"))
                flips = (rng_e.uniform(0.0, 1.0, size=K) < p_err).astype(np.int64)
                y_obs = y_clean ^ flips

                # Holdout queries: all remaining vectors not in sup (or all 63 nonzero if repeated)
                sup_set = {tuple(int(b) for b in v) for v in sup}
                Q_list = [v for v in all_nz if tuple(int(b) for b in v) not in sup_set]
                Q = np.array(Q_list, dtype=np.int64)
                yq = (Q @ w_true) % 2

                # 1. Exact noiseless row solver: check consistency
                pivs_c: List[Tuple[int, np.ndarray, int]] = []
                inconsistent = False
                for row, lbl in zip(X, y_obs):
                    r = row.copy()
                    rhs = int(lbl)
                    for pc, pr, prhs in pivs_c:
                        if r[pc]:
                            r ^= pr
                            rhs ^= prhs
                    if np.any(r):
                        pivs_c.append((int(np.argmax(r)), r, rhs))
                        pivs_c.sort(key=lambda t: t[0])
                    elif rhs != 0:
                        inconsistent = True
                if inconsistent:
                    ep_metrics["exact_noiseless_ba"].append(0.5)  # abstain -> treated as random/incorrect; wait BA with None gives 0.0
                    ep_metrics["exact_noiseless_ba"][-1] = balanced_accuracy_binary([None] * len(yq), yq.tolist())
                    ep_metrics["exact_noiseless_inconsistent_rate"].append(1.0)
                else:
                    w_ex = solve_canonical_gf2(X, y_obs, d)
                    ep_metrics["exact_noiseless_ba"].append(balanced_accuracy_binary(((Q @ w_ex) % 2).tolist(), yq.tolist()))
                    ep_metrics["exact_noiseless_inconsistent_rate"].append(0.0)

                # 2. Majority vote on repeated vectors then solve
                counts: Dict[Tuple[int, ...], List[int]] = {}
                for v, l in zip(sup, y_obs):
                    counts.setdefault(tuple(int(b) for b in v), []).append(int(l))
                X_maj = np.array([list(k) for k in counts.keys()], dtype=np.int64)
                y_maj = np.array([1 if sum(vs) * 2 >= len(vs) else 0 for vs in counts.values()], dtype=np.int64)
                w_maj = solve_canonical_gf2(X_maj, y_maj, d)
                ep_metrics["majority_repeat_ba"].append(balanced_accuracy_binary(((Q @ w_maj) % 2).tolist(), yq.tolist()))

                # 3. Full 64-mask posterior / Hamming computation
                CW = (W_64 @ X.T) % 2
                hamming = np.sum(CW != y_obs[None, :], axis=1)
                min_h = int(np.min(hamming))
                best_mask_idx = int(np.argmin(hamming))  # fixed lex tie-break
                w_mc = W_64[best_mask_idx]
                ep_metrics["max_cons_ba"].append(balanced_accuracy_binary(((Q @ w_mc) % 2).tolist(), yq.tolist()))

                def _bayes_eval(p_assume: float) -> Tuple[np.ndarray, float, float, float]:
                    if p_assume <= 1e-12:
                        # Exact noiseless uniform over consistent masks
                        ok_masks = (hamming == 0)
                        if not np.any(ok_masks):
                            ok_masks = (hamming == min_h)
                        post = ok_masks.astype(np.float64)
                        post /= np.sum(post)
                    else:
                        logw = (K - hamming) * math.log(1.0 - p_assume) + hamming * math.log(p_assume)
                        logw -= float(np.max(logw))
                        post = np.exp(logw)
                        post /= float(np.sum(post))
                    # Query posterior P(y_q = 1)
                    Q_CW = (W_64 @ Q.T) % 2  # 64 x |Q|
                    p1 = post @ Q_CW
                    p1_clip = np.clip(p1, 1e-9, 1.0 - 1e-9)
                    ll = -float(np.mean(yq * np.log(p1_clip) + (1 - yq) * np.log(1.0 - p1_clip)))
                    forced = [1 if p >= 0.5 else 0 for p in p1]
                    ba_f = balanced_accuracy_binary(forced, yq.tolist())
                    # 5-bin ECE
                    conf = np.maximum(p1, 1.0 - p1)
                    corr = ((p1 >= 0.5).astype(np.int64) == yq).astype(np.float64)
                    ece = 0.0
                    for b in range(5):
                        lo, hi = 0.5 + 0.1 * b, 0.5 + 0.1 * (b + 1)
                        mask = (conf >= lo) & (conf <= hi if b == 4 else conf < hi)
                        if np.any(mask):
                            ece += float(np.mean(mask)) * abs(float(np.mean(corr[mask])) - float(np.mean(conf[mask])))
                    return p1, ba_f, ll, ece

                p1_decl, ba_df, ll_d, ece_d = _bayes_eval(p_err)
                _, ba_mf, ll_m, _ = _bayes_eval(0.10)
                ep_metrics["bayes_decl_forced_ba"].append(ba_df)
                ep_metrics["bayes_decl_logloss"].append(ll_d)
                ep_metrics["bayes_decl_ece"].append(ece_d)
                ep_metrics["bayes_misspec_p01_forced_ba"].append(ba_mf)
                ep_metrics["bayes_misspec_p01_logloss"].append(ll_m)

                for tau in taus:
                    preds_t: List[Optional[int]] = []
                    cov_cnt = 0
                    for p_v in p1_decl:
                        if p_v >= tau:
                            preds_t.append(1)
                            cov_cnt += 1
                        elif (1.0 - p_v) >= tau:
                            preds_t.append(0)
                            cov_cnt += 1
                        else:
                            preds_t.append(None)
                    ep_metrics[f"bayes_tau_{tau:.2f}_ba"].append(balanced_accuracy_binary(preds_t, yq.tolist()))
                    ep_metrics[f"bayes_tau_{tau:.2f}_cov"].append(cov_cnt / max(1, len(p1_decl)))

        c2_out[cname] = {
            "mode": mode,
            "p_err": p_err,
            "d_min_min": int(min(ep_metrics["d_min"])),
            "d_min_mean": round(float(np.mean(ep_metrics["d_min"])), 3),
            "means": {k: round(float(np.mean(v)), 6) for k, v in ep_metrics.items() if k != "d_min"},
            "bayes_decl_forced_stats": paired_family_stats(ep_metrics["bayes_decl_forced_ba"], seed=3301),
            "max_cons_stats": paired_family_stats(ep_metrics["max_cons_ba"], seed=3302),
        }

    # C3: Exact Rank-2 Public Twins (d=4: support strictly spans {e1, e2}; query lies outside span with balanced w_3/w_4 bit!)
    c3_forced_ba, c3_post_p1 = [], []
    X_tw = np.eye(4, dtype=np.int64)[:2]  # rank 2 public subspace
    Q_tw = np.array([[1, 0, 1, 0], [0, 1, 1, 0], [1, 1, 0, 1], [0, 0, 1, 1]], dtype=np.int64)
    W_16 = np.array([[((m >> i) & 1) for i in range(4)] for m in range(1 << 4)], dtype=np.int64)
    for fam, seed in EVAL_FAMILIES:
        for ep in range(EVAL_EPISODES_PER_FAM):
            rng_tw = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, "stageC_twins", "target"))
            w_tw = np.array([int(rng_tw.integers(0, 2)) for _ in range(4)], dtype=np.int64)
            y_tw = (X_tw @ w_tw) % 2
            yq_tw = (Q_tw @ w_tw) % 2
            # Posterior over all 16 masks consistent with (X_tw, y_tw): exactly 4 twin hypotheses
            cons = np.all(((W_16 @ X_tw.T) % 2) == y_tw[None, :], axis=1)
            post = cons.astype(np.float64) / float(np.sum(cons))
            p1 = post @ ((W_16 @ Q_tw.T) % 2)
            c3_post_p1.extend([float(v) for v in p1])
            forced = [1 if v >= 0.5 else 0 for v in p1]
            # Uncorrelated unseen bits => posterior p1 is identically 0.5 on every unobserved query!
            c3_forced_ba.append(balanced_accuracy_binary(forced, yq_tw.tolist()))

    c3_out = {
        "n_episodes": len(c3_forced_ba),
        "forced_ba_stats": paired_family_stats(c3_forced_ba, seed=3309),
        "max_dev_from_0.5_posterior": round(float(np.max(np.abs(np.array(c3_post_p1) - 0.5))), 12),
    }
    return c2_out, c3_out


# ---------------------------------------------------------------------------
# Lane C4: Real-valued Robust Credit Frontier (d=16, K=64, 6 cells x 120 eps)
# ---------------------------------------------------------------------------

REAL_C4_ARMS: Tuple[str, ...] = (
    "frozen_zero",
    "ols_rls",
    "nlms",
    "clipped_nlms",
    "signed_fw",
    "huber_irls",
    "trimmed_ridge",
    "subset_oracle_diag",
)


def run_c4_learner(
    arm: str,
    X: np.ndarray,
    y: np.ndarray,
    cfg: Dict[str, Any],
    corrupt_mask_for_oracle: Optional[np.ndarray] = None,
) -> np.ndarray:
    """Run one Stage C4 comparator on real-valued d=16, K=64 support."""
    K, d = X.shape
    if arm == "frozen_zero":
        return np.zeros(d, dtype=np.float64)
    if arm == "ols_rls":
        alpha = float(cfg.get("alpha", 0.01))
        lr = PackedExactRLSLearner(d=d, alpha=alpha, persist_cap=65536, peak_cap=131072)
        for t in range(K):
            lr.update(X[t], float(y[t]))
        return lr.w.astype(np.float64)
    if arm == "nlms":
        eta = float(cfg.get("eta", 0.5))
        lr = NLMSLearner(d=d, eta=eta, persist_cap=65536, peak_cap=131072)
        for t in range(K):
            lr.update(X[t], float(y[t]))
        return lr.w.astype(np.float64)
    if arm == "clipped_nlms":
        eta = float(cfg.get("eta", 0.5))
        thr = float(cfg.get("thresh", 1.0))
        w = np.zeros(d, dtype=np.float64)
        for t in range(K):
            err = float(y[t]) - float(np.dot(X[t], w))
            err_c = max(-thr, min(thr, err))
            n2 = float(np.dot(X[t], X[t])) + 1e-8
            w += (eta * err_c / n2) * X[t]
        return w
    if arm == "signed_fw":
        eta = float(cfg.get("eta", 0.25))
        lam = float(cfg.get("lam", 0.9))
        w = np.zeros(d, dtype=np.float64)
        for t in range(K):
            err = float(y[t]) - float(np.dot(X[t], w))
            sgn = 1.0 if err > 0.0 else (-1.0 if err < 0.0 else 0.0)
            n2 = float(np.dot(X[t], X[t])) + 1e-8
            w = lam * w + (eta * sgn / math.sqrt(n2)) * X[t]
        return w
    if arm == "huber_irls":
        thr = float(cfg.get("thresh", 1.0))
        alpha = float(cfg.get("alpha", 0.1))
        # Solve 8-iteration Huber IRLS over retained support (d=16, K=64)
        w = np.zeros(d, dtype=np.float64)
        eye_a = alpha * np.eye(d, dtype=np.float64)
        for _ in range(8):
            res = np.abs(y - X @ w)
            wts = np.where(res <= thr, 1.0, thr / np.maximum(res, 1e-12))
            Xw = X * wts[:, None]
            w = np.linalg.solve(Xw.T @ X + eye_a, Xw.T @ y)
        return w
    if arm == "trimmed_ridge":
        trim_frac = float(cfg.get("trim", 0.25))
        alpha = float(cfg.get("alpha", 0.1))
        keep_k = max(d + 2, int(round((1.0 - trim_frac) * K)))
        # Init from median-scale or Huber-1-step / full ridge with coordinate-clipped residual
        # Use elementwise small initial fit (1-step Huber weights from zero residual y) so clean init tracks median scale
        w0 = np.linalg.solve(X.T @ X + 1.0 * np.eye(d), X.T @ np.clip(y, -2.0, 2.0))
        w = w0
        eye_a = alpha * np.eye(d, dtype=np.float64)
        for _ in range(8):
            res2 = (y - X @ w) ** 2
            keep_idx = np.argsort(res2)[:keep_k]
            Xk = X[keep_idx]
            yk = y[keep_idx]
            w = np.linalg.solve(Xk.T @ Xk + eye_a, Xk.T @ yk)
        return w
    if arm == "subset_oracle_diag":
        assert corrupt_mask_for_oracle is not None
        alpha = float(cfg.get("alpha", 0.01))
        ok = ~corrupt_mask_for_oracle
        Xo, yo = X[ok], y[ok]
        return np.linalg.solve(Xo.T @ Xo + alpha * np.eye(d), Xo.T @ yo)
    raise ValueError(arm)


def gen_c4_episode(split: str, fam: str, seed: int, ep: int, cell_mode: str) -> Dict[str, Any]:
    d, K = 16, 64
    Q = rotation_matrix(d, split, fam, seed, ep, "stageC_c4")
    rng_w = np.random.default_rng(sha256_seed(split, fam, seed, ep, "stageC_c4", "target_u"))
    w_true = Q @ (rng_w.standard_normal(d) / math.sqrt(d))
    rng_x = np.random.default_rng(sha256_seed(split, fam, seed, ep, "stageC_c4", "support_x"))
    X = rng_x.standard_normal((K, d))
    y_clean = X @ w_true

    rng_n = np.random.default_rng(sha256_seed(split, fam, seed, ep, "stageC_c4", f"noise_{cell_mode}"))
    y = y_clean.copy()
    corrupt_mask = np.zeros(K, dtype=bool)
    if cell_mode == "clean":
        pass
    elif cell_mode == "gaussian_0.1":
        y = y_clean + 0.1 * rng_n.standard_normal(K)
    elif cell_mode == "flip_p0.10":
        corrupt_mask = rng_n.uniform(0.0, 1.0, size=K) < 0.10
        y = np.where(corrupt_mask, -y_clean, y_clean)
    elif cell_mode == "flip_p0.25":
        corrupt_mask = rng_n.uniform(0.0, 1.0, size=K) < 0.25
        y = np.where(corrupt_mask, -y_clean, y_clean)
    elif cell_mode == "high_leverage_topq_flip":
        norms = np.linalg.norm(X, axis=1)
        thr_norm = float(np.percentile(norms, 75.0))
        corrupt_mask = norms >= thr_norm
        y = np.where(corrupt_mask, -y_clean, y_clean)
    elif cell_mode == "bias_0.5":
        y = y_clean + 0.5
    else:
        raise ValueError(cell_mode)

    rng_q = np.random.default_rng(sha256_seed(split, fam, seed, ep, "stageC_c4", "queries"))
    Q_iso = rng_q.standard_normal((128, d))
    yq = Q_iso @ w_true
    return {"X": X, "y": y, "y_clean": y_clean, "corrupt_mask": corrupt_mask, "Q_iso": Q_iso, "yq": yq, "w_true": w_true}


def calibrate_stage_c4_dev() -> Tuple[Dict[str, Any], List[Dict[str, Any]]]:
    """Select Stage C4 robust credit hyperparams strictly on DEV (mix of clean + flip_p0.25 + gaussian_0.1)."""
    grids = {
        "frozen_zero": [{}],
        "ols_rls": [{"alpha": a} for a in (0.001, 0.01, 0.1, 1.0)],
        "nlms": [{"eta": e} for e in (0.1, 0.25, 0.5, 1.0)],
        "clipped_nlms": [{"eta": e, "thresh": t} for e in (0.25, 0.5) for t in (0.5, 1.0, 2.0)],
        "signed_fw": [{"eta": e, "lam": l} for e in (0.25, 1.0) for l in (0.9, 1.0)],
        "huber_irls": [{"thresh": t, "alpha": a} for t in (0.5, 1.0, 2.0) for a in (0.01, 0.1, 1.0)],
        "trimmed_ridge": [{"trim": tr, "alpha": a} for tr in (0.10, 0.25) for a in (0.01, 0.1, 1.0)],
        "subset_oracle_diag": [{"alpha": a} for a in (0.01, 0.1)],
    }
    dev_eps = []
    for mode in ("clean", "gaussian_0.1", "flip_p0.25"):
        for sd in DEV_SEEDS:
            for ep in range(DEV_EPISODES_PER_SEED):
                dev_eps.append(gen_c4_episode("DEV", f"DEV_{sd}", sd, ep, mode))

    sel: Dict[str, Any] = {}
    rows: List[Dict[str, Any]] = []
    for arm, cands in grids.items():
        best_r = None
        for cfg in cands:
            mses = []
            for d_ep in dev_eps:
                w = run_c4_learner(arm, d_ep["X"], d_ep["y"], cfg, d_ep["corrupt_mask"])
                mses.append(float(np.mean((d_ep["Q_iso"] @ w - d_ep["yq"]) ** 2)))
            m_val = float(np.mean(mses))
            r = {"stage": "StageC4_DEV", "arm": arm, "cfg": cfg, "dev_mse": round(m_val, 6)}
            rows.append(r)
            if best_r is None or r["dev_mse"] < best_r["dev_mse"] - 1e-6:
                best_r = r
        sel[arm] = best_r
    return sel, rows


# ---------------------------------------------------------------------------
# Lane C5-C7: Delayed Credit, Guards, and One-Event Shadow Branching (d=8, K=32)
# ---------------------------------------------------------------------------

def run_c5_c7_delayed_and_shadows(eval_mode: bool = True) -> Tuple[Dict[str, Any], List[Dict[str, Any]]]:
    """Delayed feedback joins, generation switching + dup/stale guards, C6 witness, and C7 shadow trajectories."""
    d, K = 8, 32
    cells = ("delay_0", "delay_fixed_3", "delay_uniform_0_8", "gen_switch_halfway")
    arms = ("source_time_residual", "current_time_recompute", "elig_lam0.5", "elig_lam0.9", "elig_lam1.0")
    out: Dict[str, Any] = {}
    shadow_rows: List[Dict[str, Any]] = []
    guard_rejects_total = {"stale_rejected": 0, "dup_rejected": 0, "wrong_mut": 0}

    fam_list = EVAL_FAMILIES if eval_mode else [(f"DEV_{s}", s) for s in DEV_SEEDS]
    ep_cnt = EVAL_EPISODES_PER_FAM if eval_mode else DEV_EPISODES_PER_SEED

    for cname in cells:
        arm_ep_mse: Dict[str, List[float]] = {a: [] for a in arms}
        shadow_summary: Dict[str, List[float]] = {
            "true_vs_zero_1step_gain": [],
            "true_vs_zero_cum_gain": [],
            "opp_sign_vs_zero_1step_gain": [],
            "opp_sign_vs_zero_cum_gain": [],
        }

        for fam, seed in fam_list:
            for ep in range(ep_cnt):
                rng_w = np.random.default_rng(sha256_seed("EVAL" if eval_mode else "DEV", fam, seed, ep, "stageC_delay", "w"))
                w_gen1 = rng_w.standard_normal(d) / math.sqrt(d)
                w_gen2 = rng_w.standard_normal(d) / math.sqrt(d)
                rng_x = np.random.default_rng(sha256_seed("EVAL" if eval_mode else "DEV", fam, seed, ep, "stageC_delay", "x"))
                X = rng_x.standard_normal((K, d))
                rng_d = np.random.default_rng(sha256_seed("EVAL" if eval_mode else "DEV", fam, seed, ep, "stageC_delay", f"del_{cname}"))
                rng_q = np.random.default_rng(sha256_seed("EVAL" if eval_mode else "DEV", fam, seed, ep, "stageC_delay", "q"))
                Q_iso = rng_q.standard_normal((64, d))

                # Build support + delivery events up to tick K + 8 (flush window of 8 ops)
                switch_t = K // 2
                total_ticks = K + 8
                deliveries_at: Dict[int, List[Dict[str, Any]]] = {t: [] for t in range(total_ticks)}
                event_gen: Dict[int, int] = {}
                for t in range(K):
                    gen = 2 if (cname == "gen_switch_halfway" and t >= switch_t) else 1
                    event_gen[t] = gen
                    w_t = w_gen2 if gen == 2 else w_gen1
                    val = float(np.dot(X[t], w_t))
                    if cname == "delay_0":
                        deliv_t = t
                    elif cname == "delay_fixed_3":
                        deliv_t = min(total_ticks - 1, t + 3)
                    elif cname == "delay_uniform_0_8":
                        deliv_t = min(total_ticks - 1, t + int(rng_d.integers(0, 9)))
                    else:  # gen_switch_halfway: force several gen-1 deliveries AFTER switch_t
                        del_off = 8 if (10 <= t < switch_t) else int(rng_d.integers(1, 5))
                        deliv_t = min(total_ticks - 1, t + del_off)
                    deliveries_at[deliv_t].append({
                        "origin_id": t, "value": val, "delivered_gen": gen, "valid": True, "dup": False
                    })
                    if cname == "gen_switch_halfway" and (t % 4 == 3):
                        # Exact duplicate delivery of same event_id later
                        dup_t = min(total_ticks - 1, deliv_t + 1)
                        deliveries_at[dup_t].append({
                            "origin_id": t, "value": val, "delivered_gen": gen, "valid": True, "dup": True
                        })

                w_eval_true = w_gen2 if cname == "gen_switch_halfway" else w_gen1
                yq_eval = Q_iso @ w_eval_true

                def _simulate(policy: str, branch_deliv_idx: Optional[int] = None, branch_mode: Optional[str] = None) -> Tuple[float, Optional[float]]:
                    w = np.zeros(d, dtype=np.float64)
                    P = np.eye(d, dtype=np.float64) / 0.1
                    origin_queue: Dict[int, Tuple[np.ndarray, float, int]] = {}  # id -> (x, pred_at_source, gen)
                    applied_ids = set()
                    cur_gen = 1
                    z = np.zeros(d, dtype=np.float64)
                    eta_elig = 0.15
                    deliv_counter = 0
                    imm_mse_after_branch: Optional[float] = None

                    for t in range(total_ticks):
                        if cname == "gen_switch_halfway" and t == switch_t:
                            cur_gen = 2
                            w[:] = 0.0
                            P = np.eye(d, dtype=np.float64) / 0.1
                            z[:] = 0.0
                        if t < K:
                            xt = X[t]
                            origin_queue[t] = (xt, float(np.dot(xt, w)), event_gen[t])
                            if policy.startswith("elig_lam"):
                                lam = float(policy.replace("elig_lam", ""))
                                z = lam * z + xt
                        for ev in deliveries_at[t]:
                            oid = ev["origin_id"]
                            # Common generation/duplicate authority guard
                            if oid in applied_ids:
                                guard_rejects_total["dup_rejected"] += 1
                                continue
                            if ev["delivered_gen"] < cur_gen:
                                guard_rejects_total["stale_rejected"] += 1
                                continue
                            if oid not in origin_queue:
                                continue
                            applied_ids.add(oid)
                            deliv_counter += 1
                            x_orig, pred_orig, _ = origin_queue[oid]
                            val = float(ev["value"])
                            w_before = w.copy()

                            if policy == "source_time_residual":
                                # Wait: sequential source-time RLS-preconditioned step uses stored pred_orig!
                                err = val - pred_orig
                                Px = P @ x_orig
                                denom = 1.0 + float(np.dot(x_orig, Px))
                                delta_w = (err / denom) * Px
                                P = P - np.outer(Px, Px) / denom
                            elif policy == "current_time_recompute":
                                err = val - float(np.dot(x_orig, w))
                                Px = P @ x_orig
                                denom = 1.0 + float(np.dot(x_orig, Px))
                                delta_w = (err / denom) * Px
                                P = P - np.outer(Px, Px) / denom
                            else:  # unjoined eligibility trace
                                err = val - float(np.dot(x_orig, w))
                                nz = float(np.dot(z, z)) + 1.0
                                delta_w = (eta_elig * err / nz) * z

                            if branch_deliv_idx is not None and deliv_counter == branch_deliv_idx:
                                if branch_mode == "zero":
                                    delta_w = np.zeros_like(delta_w)
                                elif branch_mode == "opp_sign":
                                    delta_w = -delta_w

                            w = w + delta_w
                            if branch_deliv_idx is not None and deliv_counter == branch_deliv_idx:
                                imm_mse_after_branch = float(np.mean((Q_iso @ w - yq_eval) ** 2))
                                if branch_mode == "true" and ep == 0 and fam == "F1":
                                    n_d = float(np.linalg.norm(delta_w))
                                    shadow_rows.append({
                                        "cell": cname, "branch_deliv_idx": branch_deliv_idx,
                                        "origin_id": oid, "delay": t - oid, "gen": cur_gen,
                                        "pred_orig": round(pred_orig, 6), "pred_curr": round(float(np.dot(x_orig, w_before)), 6),
                                        "y_val": round(val, 6), "delta_norm": round(n_d, 6),
                                        "immediate_mse_true": round(imm_mse_after_branch, 6),
                                    })

                    final_mse = float(np.mean((Q_iso @ w - yq_eval) ** 2))
                    return final_mse, imm_mse_after_branch

                for a in arms:
                    fm, _ = _simulate(a)
                    arm_ep_mse[a].append(fm)

                if cname in ("delay_fixed_3", "delay_uniform_0_8"):
                    for bidx in (8, 16, 24):
                        cum_t, imm_t = _simulate("source_time_residual", bidx, "true")
                        cum_z, imm_z = _simulate("source_time_residual", bidx, "zero")
                        cum_o, imm_o = _simulate("source_time_residual", bidx, "opp_sign")
                        if imm_t is not None and imm_z is not None and imm_o is not None:
                            shadow_summary["true_vs_zero_1step_gain"].append(imm_z - imm_t)
                            shadow_summary["true_vs_zero_cum_gain"].append(cum_z - cum_t)
                            shadow_summary["opp_sign_vs_zero_1step_gain"].append(imm_z - imm_o)
                            shadow_summary["opp_sign_vs_zero_cum_gain"].append(cum_z - cum_o)

        out[cname] = {
            "arm_means": {a: round(float(np.mean(v)), 6) for a, v in arm_ep_mse.items()},
            "src_vs_curr_stats": paired_family_stats([c - s for c, s in zip(arm_ep_mse["current_time_recompute"], arm_ep_mse["source_time_residual"])], seed=3350),
            "shadow_summary": {k: round(float(np.mean(v)), 6) for k, v in shadow_summary.items() if v},
        }
    out["guard_stats"] = guard_rejects_total
    return out, shadow_rows


def run_stage_c_eval(frozen_design: Dict[str, Any]) -> Dict[str, Any]:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("StageC").start()
    append_exposure_ledger("StageC_EVAL", "CREDIT_GF2_ROBUST_AND_DELAY", [s for _, s in EVAL_FAMILIES], "EVAL", "Running Stage C credit geometry across GF(2), real robust d=16 K=64, and delayed d=8 K=32")

    c1_verifier = run_c1_distance_verifier()
    c2_out, c3_out = run_c2_gf2_stochastic_and_c3_twins()

    # C4 real robust 6 cells x 120 eps
    c4_sel = frozen_design["dev_selections"]["stage_c4"]
    c4_cells = ("clean", "gaussian_0.1", "flip_p0.10", "flip_p0.25", "high_leverage_topq_flip", "bias_0.5")
    c4_out: Dict[str, Any] = {}
    c4_raw_eps: Dict[str, Dict[str, List[float]]] = {}

    for cmode in c4_cells:
        ep_mses: Dict[str, List[float]] = {a: [] for a in REAL_C4_ARMS}
        for fam, seed in EVAL_FAMILIES:
            for ep in range(EVAL_EPISODES_PER_FAM):
                d_ep = gen_c4_episode("EVAL", fam, seed, ep, cmode)
                for a in REAL_C4_ARMS:
                    w = run_c4_learner(a, d_ep["X"], d_ep["y"], c4_sel[a]["cfg"], d_ep["corrupt_mask"])
                    ep_mses[a].append(float(np.mean((d_ep["Q_iso"] @ w - d_ep["yq"]) ** 2)))
        c4_raw_eps[cmode] = ep_mses
        c4_out[cmode] = {
            a: {"mse": round(float(np.mean(v)), 6), "stats": paired_family_stats(v, seed=3400)}
            for a, v in ep_mses.items()
        }

    # Gate C evaluation: p=0.25 random sign flip (candidate huber/trimmed vs strongest ordinary OLS/NLMS/clipped/signed_fw) + clean noninferiority <= 0.02
    ord_robust_c4 = ("ols_rls", "nlms", "clipped_nlms", "signed_fw")
    p25 = c4_raw_eps["flip_p0.25"]
    cln = c4_raw_eps["clean"]
    best_ord_p25 = min(ord_robust_c4, key=lambda a: float(np.mean(p25[a])))
    best_cand_p25 = min(("huber_irls", "trimmed_ridge"), key=lambda a: float(np.mean(p25[a])))

    ord_p25_m = float(np.mean(p25[best_ord_p25]))
    cand_p25_m = float(np.mean(p25[best_cand_p25]))
    abs_gain_p25 = ord_p25_m - cand_p25_m
    rel_gain_p25 = safe_rel_gain(ord_p25_m, cand_p25_m) or 0.0
    contrast_p25 = paired_family_stats([o - c for o, c in zip(p25[best_ord_p25], p25[best_cand_p25])], seed=3450)
    clean_ni_diff = float(np.mean(cln[best_cand_p25]) - np.mean(cln["ols_rls"]))
    gate_c_pass = bool(
        abs_gain_p25 >= 0.02
        and rel_gain_p25 >= 0.20
        and contrast_p25["family_t_ci_low"] > 0.0
        and clean_ni_diff <= 0.02
    )

    c5_out, shadow_rows = run_c5_c7_delayed_and_shadows(eval_mode=True)
    write_jsonl(EXP_ROOT / "ONE-EVENT-SHADOW-TRAJECTORIES.jsonl", shadow_rows)

    # Write Stage C Markdown reports
    credit_lines = [
        "# LEARNING CREDIT ATLAS (`Stage C · GF(2) Decoding & Twins`)",
        "",
        f"- **C1 Verifier (`d=4, K=16`):** Repeated basis `d_min={c1_verifier['repeated_basis_4x']['d_min']}` (`e=1` unique=`{c1_verifier['repeated_basis_4x']['error_sweep']['e_1']['all_unique']}`, `e=2` unique=`{c1_verifier['repeated_basis_4x']['error_sweep']['e_2']['all_unique']}`); Distributed `15nz+e1` `d_min={c1_verifier['distributed_15nz_plus_e1']['d_min']}` (`e<=3` unique=`{c1_verifier['distributed_15nz_plus_e1']['error_sweep']['e_3']['all_unique']}`, `e=4` collides).",
        f"- **C3 Exact Rank-2 Public Twins:** forced BA `{c3_out['forced_ba_stats']['mean']:.6f}` (`max |p-0.5| = {c3_out['max_dev_from_0.5_posterior']:.2e}`).",
        "",
        "## C2 GF(2) `d=6, K=32` Stochastic Decoding Frontier",
        "| Cell | d_min (mean) | Exact Noiseless BA | Inconsistent% | Majority BA | Max-Cons BA | Bayes Decl BA | Bayes LogLoss | Misspec(p=.1) BA | Tau=0.90 BA (Cov) |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|---|",
    ]
    for cname, cd in c2_out.items():
        m = cd["means"]
        credit_lines.append(
            f"| {cname} | {cd['d_min_mean']:.1f} | {m['exact_noiseless_ba']:.4f} | {m['exact_noiseless_inconsistent_rate']*100:.1f}% | {m['majority_repeat_ba']:.4f} | {m['max_cons_ba']:.4f} | {m['bayes_decl_forced_ba']:.4f} | {m['bayes_decl_logloss']:.4f} | {m['bayes_misspec_p01_forced_ba']:.4f} | {m['bayes_tau_0.90_ba']:.4f} ({m['bayes_tau_0.90_cov']*100:.1f}%) |"
        )
    (EXP_ROOT / "LEARNING-CREDIT-ATLAS.md").write_text("\n".join(credit_lines) + "\n", encoding="utf-8")

    rob_lines = [
        "# ROBUST FEEDBACK FRONTIER (`Stage C4 · d=16, K=64`)",
        "",
        f"- **Gate C (`flip_p0.25` vs strongest ordinary `{best_ord_p25}`):** `PASS={gate_c_pass}` (`{best_cand_p25}={cand_p25_m:.5f}` vs `{best_ord_p25}={ord_p25_m:.5f}`, abs `{abs_gain_p25:+.5f}`, rel `{rel_gain_p25*100:.1f}%`, df=4 CI `[{contrast_p25['family_t_ci_low']:.5f}, {contrast_p25['family_t_ci_high']:.5f}]`, clean NI diff `{clean_ni_diff:+.6f}`).",
        "",
        "| Cell | frozen_zero | ols_rls | nlms | clipped_nlms | signed_fw | huber_irls | trimmed_ridge | subset_oracle_diag |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for cmode in c4_cells:
        row = c4_out[cmode]
        vals = " | ".join(f"{row[a]['mse']:.4f}" for a in REAL_C4_ARMS)
        rob_lines.append(f"| {cmode} | {vals} |")
    (EXP_ROOT / "ROBUST-FEEDBACK-FRONTIER.md").write_text("\n".join(rob_lines) + "\n", encoding="utf-8")

    del_lines = [
        "# DELAYED FEEDBACK CAUSAL LEDGER (`Stage C5–C7 · d=8, K=32`)",
        "",
        f"- **Authority Guard Totals:** stale rejected `{c5_out['guard_stats']['stale_rejected']}`, duplicate rejected `{c5_out['guard_stats']['dup_rejected']}`.",
        "",
        "| Cell | source_time_res | current_time_recomp | elig_lam0.5 | elig_lam0.9 | elig_lam1.0 | Diff (Curr-Src) | 1-step True Gain | Cum True Gain |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for cname in ("delay_0", "delay_fixed_3", "delay_uniform_0_8", "gen_switch_halfway"):
        drow = c5_out[cname]
        am = drow["arm_means"]
        sh = drow["shadow_summary"]
        del_lines.append(
            f"| {cname} | {am['source_time_residual']:.4f} | {am['current_time_recompute']:.4f} | {am['elig_lam0.5']:.4f} | {am['elig_lam0.9']:.4f} | {am['elig_lam1.0']:.4f} | {drow['src_vs_curr_stats']['mean']:+.4f} | {sh.get('true_vs_zero_1step_gain', 'N/A')} | {sh.get('true_vs_zero_cum_gain', 'N/A')} |"
        )
    (EXP_ROOT / "DELAYED-FEEDBACK-CAUSAL-LEDGER.md").write_text("\n".join(del_lines) + "\n", encoding="utf-8")

    mon_info = mon.stop()
    elapsed = time.perf_counter() - t0
    append_resource_ledger("StageC_EVAL", elapsed, mon_info, {"gate_c_pass": gate_c_pass})
    append_dev_iteration("StageC_EVAL", "Completed Stage C GF(2), robust real, and delayed credit suites", f"GateC={gate_c_pass}")
    return {
        "stage": "StageC",
        "env": env,
        "elapsed_s": round(elapsed, 3),
        "gate_c_pass": gate_c_pass,
        "c1_distance_verifier_pass": c1_verifier["theorem_checks_pass"],
        "c2_gf2_cells": c2_out,
        "c3_twins": c3_out,
        "c4_real_cells": c4_out,
        "gate_c_contrast": {"best_cand": best_cand_p25, "best_ord": best_ord_p25, "abs_gain": round(abs_gain_p25, 6), "rel_gain": round(rel_gain_p25, 6), "clean_ni_diff": round(clean_ni_diff, 6), "stats": contrast_p25},
        "c5_c7_delayed": c5_out,
    }


def main() -> None:
    design = json.loads((EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.json").read_text(encoding="utf-8"))
    out = run_stage_c_eval(design)
    update_results_section("stage_c", out)
    print(json.dumps({"stage": "StageC", "gate_c_pass": out["gate_c_pass"], "c1_pass": out["c1_distance_verifier_pass"]}, indent=2))


if __name__ == "__main__":
    main()
