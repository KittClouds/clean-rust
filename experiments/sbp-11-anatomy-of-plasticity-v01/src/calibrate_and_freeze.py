"""DEV-Only Calibration & Pre-EVAL Freeze Receipt Generator (Section 3 & Section 13)."""
from __future__ import annotations

import json
import math
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Tuple

sys.dont_write_bytecode = True
SRC_DIR = Path(__file__).resolve().parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

import numpy as np

from sbp11_common import (
    AllocationLedger,
    DEV_EPISODES_PER_SEED,
    DEV_SEEDS,
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    EXP_ROOT,
    PEAK_CAP_BYTES,
    PERSIST_CAP_BYTES,
    ResourceMonitor,
    append_dev_iteration,
    append_exposure_ledger,
    append_resource_ledger,
    balanced_accuracy_binary,
    enforce_cpu_priority_and_limits,
    file_sha256,
    sha256_seed,
    utc_now,
    write_json_checked,
)


# Foundation overhead per episode (content+identity+authority+anchor tables = 384 B persistent, 512 B peak margin)
FOUNDATION_PERSIST_BYTES = 384
FOUNDATION_OVERHEAD_BYTES = 128
EPS = 1e-8


def _dev_cov_diag(kind: str, d: int, seed_int: int) -> np.ndarray:
    if kind == "uniform":
        v = np.ones(d, dtype=np.float64)
    elif kind == "alt_2_1":
        v = np.array([2.0 if i % 2 == 0 else 1.0 for i in range(d)], dtype=np.float64)
    elif kind == "perm_lin_1_2":
        rng = np.random.default_rng(seed_int)
        v = np.linspace(1.0, 2.0, d, dtype=np.float64)
        rng.shuffle(v)
    else:
        raise ValueError(kind)
    return v * (float(d) / float(np.sum(v)))


def _measure_learner_bytes(learner: str, d: int, k_sup: int = 16) -> Tuple[int, int]:
    """Exact byte footprint accounting (persistent, peak) including foundation & numeric float64 buffers."""
    led = AllocationLedger(PERSIST_CAP_BYTES, PEAK_CAP_BYTES)
    led.set_persist("foundation", FOUNDATION_PERSIST_BYTES, FOUNDATION_OVERHEAD_BYTES)
    if learner in ("normalized_lms", "ordinary_sgd", "signed_fast_weights"):
        led.set_persist("weights_f64", d * 8, 64)
        led.set_temp("step_scratch", d * 8 + 64, 32)
    elif learner == "rls_ridge":
        led.set_persist("weights_f64", d * 8, 64)
        led.set_persist("P_cov_f64", d * d * 8, 64)
        led.set_temp("rls_gain_k", d * 8 * 2, 48)
    elif learner == "corr_S":
        led.set_persist("corr_S_f64", d * d * 8, 64)
        led.set_persist("base_W_f64", d * d * 8, 64)
        led.set_temp("eff_G_f64", d * d * 8, 48)
    elif learner == "exact_lookup":
        led.set_persist("lookup_table", k_sup * (d * 8 + 16), 96)
        led.set_temp("probe_cmp", d * 8, 32)
    elif learner == "finite_bayes_bank":
        n_h = 64
        led.set_persist("hyp_bank", n_h * d * 8 + n_h, 96)
        led.set_temp("hyp_filter", n_h + d * 8, 32)
    elif learner == "incremental_gf2_p":
        led.set_persist("p_vec_bits", d * 8, 64)
        led.set_persist("basis_rref", d * d * 8 + d * 8, 96)
        led.set_temp("elim_row", d * 8 + 32, 32)
    else:
        led.set_persist("misc_state", d * 8, 64)
    assert led.violations == 0, f"Byte cap breached by {learner}: {led.current_persist()}/{led.peak_bytes}"
    return led.current_persist(), led.peak_bytes


def _select_config(rows: List[Dict[str, Any]]) -> Dict[str, Any]:
    """Exact Section 3.8 selection: feasible only -> min mean DEV loss -> tie within 1e-6 by persist, peak, updates, lex name."""
    feasible = [r for r in rows if r["feasible"]]
    if not feasible:
        raise RuntimeError("No feasible DEV configuration found")
    min_loss = min(r["mean_dev_loss"] for r in feasible)
    near_opt = [r for r in feasible if (r["mean_dev_loss"] - min_loss) <= 1e-6]
    near_opt.sort(key=lambda r: (round(r["mean_dev_loss"], 12) if (r["mean_dev_loss"] - min_loss) > 1e-6 else 0.0, r["persist_bytes"], r["peak_bytes"], r["mean_updates"], r["config_id"]))
    return near_opt[0]


def calibrate_regression_dev(all_table: List[Dict[str, Any]]) -> Dict[str, str]:
    """DEV calibration on d=8, K=16 linear regression across 3 DEV covariance structures x 3 DEV seeds x 8 eps = 24 eps."""
    d, K, n_q = 8, 16, 64
    cov_kinds = ("uniform", "alt_2_1", "perm_lin_1_2")
    episodes: List[Tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]] = []
    for s_idx, s in enumerate(DEV_SEEDS):
        ck = cov_kinds[s_idx]
        for ep in range(DEV_EPISODES_PER_SEED):
            cov_d = _dev_cov_diag(ck, d, sha256_seed("DEV", ck, s, ep, "reg_cal", "cov"))
            std_d = np.sqrt(cov_d)
            w_raw = np.random.default_rng(sha256_seed("DEV", ck, s, ep, "reg_cal", "target")).normal(0.0, 1.0, size=d)
            w_true = w_raw / max(EPS, float(np.linalg.norm(w_raw)))
            X = np.random.default_rng(sha256_seed("DEV", ck, s, ep, "reg_cal", "support")).normal(0.0, 1.0, size=(K, d)) * std_d
            y = X @ w_true
            Xq = np.random.default_rng(sha256_seed("DEV", ck, s, ep, "reg_cal", "query")).normal(0.0, 1.0, size=(n_q, d)) * std_d
            yq = Xq @ w_true
            episodes.append((w_true, X, y, Xq, yq))

    selected: Dict[str, str] = {}

    # 1. Normalized LMS
    lms_rows = []
    pb, pkb = _measure_learner_bytes("normalized_lms", d, K)
    for eta in (0.10, 0.25, 0.50, 1.00):
        mses, upds = [], []
        for _wt, X, y, Xq, yq in episodes:
            w = np.zeros(d, dtype=np.float64)
            u_cnt = 0
            for t in range(K):
                err = y[t] - float(w @ X[t])
                denom = EPS + float(X[t] @ X[t])
                w = w + eta * err * X[t] / denom
                u_cnt += 1
            pred = Xq @ w
            mses.append(float(np.mean((pred - yq) ** 2)))
            upds.append(u_cnt)
        row = {"task": "linear_regression_dev", "family_alg": "normalized_lms", "config_id": f"eta={eta:.2f}", "params": {"eta": eta}, "mean_dev_loss": round(float(np.mean(mses)), 8), "persist_bytes": pb, "peak_bytes": pkb, "mean_updates": float(np.mean(upds)), "feasible": True}
        lms_rows.append(row)
        all_table.append(row)
    selected["normalized_lms"] = _select_config(lms_rows)["config_id"]

    # 2. Ridge / RLS
    rls_rows = []
    pb, pkb = _measure_learner_bytes("rls_ridge", d, K)
    for alpha in (0.01, 0.10, 1.00, 10.00):
        mses, upds = [], []
        for _wt, X, y, Xq, yq in episodes:
            w = np.zeros(d, dtype=np.float64)
            P = np.eye(d, dtype=np.float64) / alpha
            for t in range(K):
                xt = X[t]
                Px = P @ xt
                g = Px / (1.0 + float(xt @ Px))
                err = y[t] - float(w @ xt)
                w = w + g * err
                P = P - np.outer(g, Px)
            mses.append(float(np.mean((Xq @ w - yq) ** 2)))
            upds.append(K)
        row = {"task": "linear_regression_dev", "family_alg": "rls_ridge", "config_id": f"alpha={alpha:.2f}", "params": {"alpha": alpha}, "mean_dev_loss": round(float(np.mean(mses)), 8), "persist_bytes": pb, "peak_bytes": pkb, "mean_updates": float(np.mean(upds)), "feasible": True}
        rls_rows.append(row)
        all_table.append(row)
    selected["rls_ridge"] = _select_config(rls_rows)["config_id"]

    # 3. Signed Fast Associative Weights
    sfw_rows = []
    pb, pkb = _measure_learner_bytes("signed_fast_weights", d, K)
    for lam in (0.50, 0.90, 1.00):
        for eta in (0.25, 1.00):
            mses = []
            for _wt, X, y, Xq, yq in episodes:
                w = np.zeros(d, dtype=np.float64)
                for t in range(K):
                    denom = EPS + float(X[t] @ X[t])
                    w = lam * w + eta * y[t] * X[t] / denom
                mses.append(float(np.mean((Xq @ w - yq) ** 2)))
            row = {"task": "linear_regression_dev", "family_alg": "signed_fast_weights", "config_id": f"lam={lam:.2f},eta={eta:.2f}", "params": {"lambda": lam, "eta": eta}, "mean_dev_loss": round(float(np.mean(mses)), 8), "persist_bytes": pb, "peak_bytes": pkb, "mean_updates": float(K), "feasible": True}
            sfw_rows.append(row)
            all_table.append(row)
    selected["signed_fast_weights"] = _select_config(sfw_rows)["config_id"]

    # 4. Ordinary SGD
    sgd_rows = []
    pb, pkb = _measure_learner_bytes("ordinary_sgd", d, K)
    for eta in (0.005, 0.020, 0.050, 0.100):
        mses = []
        for _wt, X, y, Xq, yq in episodes:
            w = np.zeros(d, dtype=np.float64)
            for t in range(K):
                err = y[t] - float(w @ X[t])
                w = w + eta * err * X[t]
            mses.append(float(np.mean((Xq @ w - yq) ** 2)))
        row = {"task": "linear_regression_dev", "family_alg": "ordinary_sgd", "config_id": f"eta={eta:.3f}", "params": {"eta": eta}, "mean_dev_loss": round(float(np.mean(mses)), 8), "persist_bytes": pb, "peak_bytes": pkb, "mean_updates": float(K), "feasible": True}
        sgd_rows.append(row)
        all_table.append(row)
    selected["ordinary_sgd"] = _select_config(sgd_rows)["config_id"]
    return selected


def calibrate_binary_parity_dev(all_table: List[Dict[str, Any]]) -> Dict[str, str]:
    """DEV calibration on d=6, K=16 GF(2) parity across 3 distinct DEV priority schedules (no EVAL seeds)."""
    d, K = 6, 16
    all_vecs = [np.array([(m >> i) & 1 for i in range(d)], dtype=np.int64) for m in range(1, 1 << d)]
    dev_modes = ("hamming_center", "alt_parity", "rand_lex")
    episodes = []

    for s_idx, s in enumerate(DEV_SEEDS):
        dm = dev_modes[s_idx]
        for ep in range(DEV_EPISODES_PER_SEED):
            rng_t = np.random.default_rng(sha256_seed("DEV", dm, s, ep, "bin_cal", "target"))
            w_bits = np.array([(int(rng_t.integers(1, 1 << d)) >> i) & 1 for i in range(d)], dtype=np.int64)
            rng_sup = np.random.default_rng(sha256_seed("DEV", dm, s, ep, "bin_cal", "support"))
            perm = rng_sup.permutation(len(all_vecs))
            ordered = [all_vecs[i] for i in perm]
            if dm == "hamming_center":
                ctr = np.array([int(rng_sup.integers(0, 2)) for _ in range(d)], dtype=np.int64)
                ordered.sort(key=lambda v: int(np.sum(v != ctr)))
            elif dm == "alt_parity":
                ev = [v for v in ordered if int(np.sum(v)) % 2 == 0]
                od = [v for v in ordered if int(np.sum(v)) % 2 == 1]
                alt = []
                for i in range(max(len(ev), len(od))):
                    if i < len(ev):
                        alt.append(ev[i])
                    if i < len(od):
                        alt.append(od[i])
                ordered = alt
            else:
                col_perm = rng_sup.permutation(d)
                ordered.sort(key=lambda v: tuple(int(v[c]) for c in col_perm))

            # Select rank-6 basis + rest up to K=16
            basis: List[np.ndarray] = []
            piv_rows: List[Tuple[int, np.ndarray]] = []
            sup: List[np.ndarray] = []
            used_idx = set()
            for idx, v in enumerate(ordered):
                rem = v.copy()
                # Check independence against current pivot basis
                for pcol, prow in piv_rows:
                    if rem[pcol]:
                        rem ^= prow
                if np.any(rem):
                    pcol = int(np.argmax(rem))
                    piv_rows.append((pcol, rem))
                    basis.append(v)
                    sup.append(v)
                    used_idx.add(idx)
                    if len(basis) == d:
                        break
            for idx, v in enumerate(ordered):
                if len(sup) == K:
                    break
                if idx not in used_idx:
                    sup.append(v)
            X_bin = np.array(sup, dtype=np.int64)
            y_bin = (X_bin @ w_bits) % 2
            sup_set = {tuple(int(b) for b in v) for v in sup}
            Q_bin = np.array([v for v in all_vecs if tuple(int(b) for b in v) not in sup_set], dtype=np.int64)
            yq_bin = (Q_bin @ w_bits) % 2
            episodes.append((X_bin, y_bin, Q_bin, yq_bin))

    # Encode inputs cleanly into bipolar [-1,+1] for real-valued learners (exact parity is nonlinear over R, linear over GF(2)!)
    def _loss_binary_alg(alg_family: str, params: Dict[str, Any]) -> Tuple[float, int, int]:
        losses = []
        pb, pkb = _measure_learner_bytes(alg_family, d, K)
        for X_b, y_b, Q_b, yq_b in episodes:
            X = 2.0 * X_b.astype(np.float64) - 1.0
            y = 2.0 * y_b.astype(np.float64) - 1.0
            Q = 2.0 * Q_b.astype(np.float64) - 1.0
            w = np.zeros(d, dtype=np.float64)
            if alg_family == "normalized_lms":
                eta = params["eta"]
                for t in range(K):
                    w = w + eta * (y[t] - float(w @ X[t])) * X[t] / (EPS + float(X[t] @ X[t]))
            elif alg_family == "rls_ridge":
                alpha = params["alpha"]
                P = np.eye(d, dtype=np.float64) / alpha
                for t in range(K):
                    xt = X[t]
                    Px = P @ xt
                    g = Px / (1.0 + float(xt @ Px))
                    w = w + g * (y[t] - float(w @ xt))
                    P = P - np.outer(g, Px)
            elif alg_family == "signed_fast_weights":
                lam, eta = params["lambda"], params["eta"]
                for t in range(K):
                    w = lam * w + eta * y[t] * X[t] / (EPS + float(X[t] @ X[t]))
            elif alg_family == "ordinary_sgd":
                eta = params["eta"]
                for t in range(K):
                    w = w + eta * (y[t] - float(w @ X[t])) * X[t]
            preds = [1 if float(row @ w) >= 0.0 else 0 for row in Q]
            losses.append(1.0 - balanced_accuracy_binary(preds, [int(v) for v in yq_b]))
        return float(np.mean(losses)), pb, pkb

    sel: Dict[str, str] = {}
    for fam, grid in (
        ("normalized_lms", [{"eta": e} for e in (0.10, 0.25, 0.50, 1.00)]),
        ("rls_ridge", [{"alpha": a} for a in (0.01, 0.10, 1.00, 10.00)]),
        ("signed_fast_weights", [{"lambda": l, "eta": e} for l in (0.50, 0.90, 1.00) for e in (0.25, 1.00)]),
        ("ordinary_sgd", [{"eta": e} for e in (0.005, 0.020, 0.050, 0.100)]),
    ):
        sub = []
        for prm in grid:
            loss, pb, pkb = _loss_binary_alg(fam, prm)
            cid = ",".join(f"{k}={v}" for k, v in prm.items())
            row = {"task": "binary_gf2_parity_dev", "family_alg": fam, "config_id": cid, "params": prm, "mean_dev_loss": round(loss, 8), "persist_bytes": pb, "peak_bytes": pkb, "mean_updates": float(K), "feasible": True}
            sub.append(row)
            all_table.append(row)
        sel[fam] = _select_config(sub)["config_id"]
    return sel


def calibrate_stage_d_dev(all_table: List[Dict[str, Any]]) -> Dict[str, str]:
    """DEV secondary beta calibration on Stage D orientation/order tasks (primary factorial remains fixed at beta=1.00)."""
    pb, pkb = _measure_learner_bytes("corr_S", 2, 16)
    rows = []
    for lam in (0.00, 0.50, 0.90, 1.00):
        for beta in (0.25, 0.50, 1.00):
            # Evaluate on DEV temporal order task (8 e1 then 8 e2 vs reverse)
            accs = []
            for s in DEV_SEEDS:
                for ep in range(DEV_EPISODES_PER_SEED):
                    rng = np.random.default_rng(sha256_seed("DEV", "order_dev", s, ep, "stage_d_cal", "sup"))
                    target_cls = ep % 2  # 0 => final axis e1, 1 => final axis e2
                    S = np.zeros((2, 2), dtype=np.float64)
                    seq_axes = ([1] * 8 + [0] * 8) if target_cls == 0 else ([0] * 8 + [1] * 8)
                    for ax in seq_axes:
                        sgn = 1.0 if rng.random() < 0.5 else -1.0
                        z = np.array([sgn if i == ax else 0.0 for i in range(2)], dtype=np.float64)
                        S = lam * S + np.outer(z, z)
                    norm_s = float(np.linalg.norm(S))
                    Sn = S / norm_s if norm_s > 0.0 else np.zeros((2, 2), dtype=np.float64)
                    G = np.eye(2, dtype=np.float64) + beta * Sn
                    q = np.array([1.0, -1.0], dtype=np.float64)
                    score = float(np.ones(2) @ G @ q)
                    pred = 0 if score >= 0.0 else 1
                    accs.append(1.0 if pred == target_cls else 0.0)
            loss = 1.0 - float(np.mean(accs))
            row = {"task": "stage_d_corr_dev", "family_alg": "corr_S", "config_id": f"lam={lam:.2f},beta={beta:.2f}", "params": {"lambda": lam, "beta": beta}, "mean_dev_loss": round(loss, 8), "persist_bytes": pb, "peak_bytes": pkb, "mean_updates": 16.0, "feasible": True}
            rows.append(row)
            all_table.append(row)
    return {"best_corr_dev": _select_config(rows)["config_id"], "primary_factorial_beta": "1.00 (locked by Supplement Section 3.6)"}


def main() -> None:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("CalibrationAndFreeze").start()
    append_exposure_ledger("DEV_Calibration", "PRE_EVAL_GRID_SEARCH", DEV_SEEDS, "DEV", "Running complete frozen DEV parameter grid search; EVAL_FAMILIES unexposed")

    all_table: List[Dict[str, Any]] = []
    sel_reg = calibrate_regression_dev(all_table)
    sel_bin = calibrate_binary_parity_dev(all_table)
    sel_d = calibrate_stage_d_dev(all_table)

    selected = {
        "linear_regression": sel_reg,
        "binary_parity": sel_bin,
        "stage_d_correlation": sel_d,
    }

    write_json_checked(EXP_ROOT / "DEV-CALIBRATION-TABLE.json", {"env": env, "selected": selected, "complete_dev_table": all_table})

    # Compute source file hashes existing pre-EVAL (stage0, common, calibrate)
    src_hashes = {p.name: file_sha256(p) for p in sorted((EXP_ROOT / "src").glob("*.py"))}

    frozen_cfg = {
        "campaign": "sbp-11-anatomy-of-plasticity-v01",
        "numerical_supplement_note": "note_e5db9a58b00b4a2f@1",
        "numerical_supplement_sha256": "90d2b8ef2eeba6440a672be4e3efdac29a1de4fdec39fb8d1ab8bd581befb7eb",
        "frozen_utc": utc_now(),
        "evaluation_exposure_status": "UNEXPOSED_PRE_EVAL",
        "dev_seeds": DEV_SEEDS,
        "dev_episodes_per_seed": DEV_EPISODES_PER_SEED,
        "eval_families": [{"family": f, "seed": s} for f, s in EVAL_FAMILIES],
        "eval_episodes_per_family": EVAL_EPISODES_PER_FAM,
        "resource_caps": {"persist_bytes": PERSIST_CAP_BYTES, "peak_bytes": PEAK_CAP_BYTES, "secondary_tight_persist": 4096, "secondary_tight_peak": 8192},
        "selected_dev_configs": selected,
        "acceptance_thresholds": {
            "Gate_A": "Zero partition/transition disagreement on exact finite worlds",
            "Gate_B": "Primary E2 BA >= 0.80 AND >= +0.05 vs frozen-p reference AND positive df=4 family 95% CI",
            "Gate_C": "Reset/disable drop >= 0.05 AND restore within 0.02 AND sham degradation <= 0.02",
            "Gate_D": "BA gain >= 0.05 vs strongest matched ordinary comparator with positive family 95% CI (exact solver tie noted honestly)",
            "Gate_E": "Protected/retained/coverage loss <= 0.02 one-sided upper AND clean E2 protected/coverage >= 0.95",
            "Gate_F": "Zero known-stale/dup/unauthorized/resurrection/protected/noop/cap violations",
            "Gate_G": "Stationary extra error <= 0.02 and zero no-op state mutation",
        },
        "pre_eval_source_hashes": src_hashes,
    }
    cfg_bytes = write_json_checked(EXP_ROOT / "FROZEN-CONFIG.json", frozen_cfg)
    cfg_hash = file_sha256(EXP_ROOT / "FROZEN-CONFIG.json")

    md = [
        "# FROZEN EXPERIMENTAL DESIGN — `sbp-11-anatomy-of-plasticity-v01`",
        "",
        f"- **Frozen UTC:** `{frozen_cfg['frozen_utc']}` | **Evaluation Exposure:** **`{frozen_cfg['evaluation_exposure_status']}`**",
        f"- **Supplement:** `note_e5db9a58b00b4a2f@1` (`{frozen_cfg['numerical_supplement_sha256']}`)",
        f"- **Machine Config Receipt:** `FROZEN-CONFIG.json` (`{cfg_bytes}` bytes, SHA-256 `{cfg_hash}`)",
        f"- **Resource Caps:** Persistent `<= {PERSIST_CAP_BYTES} B`, Peak `<= {PEAK_CAP_BYTES} B` (Foundation `{FOUNDATION_PERSIST_BYTES} B` + actual `float64` / table allocations).",
        "",
        "## Selected DEV Configurations (`DEV_SEEDS = [1101, 1202, 1303] x 8 = 24 eps/cell`)",
        f"- **Linear Regression:** `{json.dumps(sel_reg, sort_keys=True)}`",
        f"- **Binary GF(2) Parity (`d=6, K=16`):** `{json.dumps(sel_bin, sort_keys=True)}`",
        f"- **Stage D Correlation Secondary Beta:** `{json.dumps(sel_d, sort_keys=True)}`",
        "",
        "## Complete DEV Grid Summary",
        "| Task | Algorithm | Config | DEV Loss | Persist B | Peak B | Updates | Feasible |",
        "|---|---|---|---:|---:|---:|---:|---|",
    ]
    for r in all_table:
        md.append(f"| `{r['task']}` | `{r['family_alg']}` | `{r['config_id']}` | `{r['mean_dev_loss']:.6f}` | `{r['persist_bytes']}` | `{r['peak_bytes']}` | `{r['mean_updates']:.1f}` | `{r['feasible']}` |")
    (EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.md").write_text("\n".join(md) + "\n", encoding="utf-8")

    mon_res = mon.stop()
    elapsed = time.perf_counter() - t0
    append_dev_iteration("PreEvalFreeze", "Calibrated all frozen DEV grids and generated FROZEN-CONFIG.json + FROZEN-EXPERIMENTAL-DESIGN.md prior to EVAL", f"Config SHA-256={cfg_hash[:16]}...")
    append_resource_ledger("PreEvalFreeze", elapsed, mon_res, {"config_sha256": cfg_hash})
    print(f"DEV calibration & freeze complete in {elapsed:.2f}s; FROZEN-CONFIG SHA={cfg_hash[:16]}...")


if __name__ == "__main__":
    main()
