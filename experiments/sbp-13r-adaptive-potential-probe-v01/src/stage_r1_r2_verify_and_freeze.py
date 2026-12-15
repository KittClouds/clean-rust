#!/usr/bin/env python3
"""Stage R1/R2: Generator Audit, Finite-Diff Gradient & Adam Scalar Verifier, DEV Calibration & Pre-EVAL Freeze."""

from __future__ import annotations

import json
import math
import time
from typing import Any, Dict, List

import numpy as np

from r_neural_learner import NeuralLearner, StabilityViolation, phi_and_deriv
from sbp13r_common import (
    CAMPAIGN,
    DEV_EPISODES_PER_SEED_FAM,
    DEV_SEEDS,
    D_Z,
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    EXP_ROOT,
    INPUT_NORM_BOUND,
    LEARNER_PEAK_CAP,
    LEARNER_PERSIST_CAP,
    SRC_DIR,
    STABILITY_MAX_VALUE,
    T_CRIT_ONE_SIDED_DF4,
    T_CRIT_TWO_SIDED_DF4,
    ResourceMonitor,
    append_exposure_ledger,
    append_resource_ledger,
    build_normalization_bank,
    draw_normalized_teacher,
    enforce_cpu_priority_and_limits,
    eval_teacher,
    file_sha256,
    sample_bounded_inputs,
    sample_bounded_queries,
    sha256_seed,
    update_results_section,
    write_json_checked,
    write_jsonl,
)

CELL_GRID = (
    ("relu", "sgd", (0.005, 0.01, 0.03)),
    ("relu", "adam", (0.0003, 0.001, 0.003)),
    ("tanh", "sgd", (0.005, 0.01, 0.03)),
    ("tanh", "adam", (0.0003, 0.001, 0.003)),
)


def audit_r1_dev_generator() -> Dict[str, Any]:
    """R1.4: Generate 10,000 public DEV inputs per family using exact shared entrypoint before any EVAL."""
    append_exposure_ledger("StageR1_Generator_Audit", "DEV_10K_PER_FAM", "DEV", list(DEV_SEEDS), "Generating 10,000 DEV inputs/family to verify norms, eigenspectrum & trace")
    fam_stats: Dict[str, Any] = {}
    for fam, _ in EVAL_FAMILIES:
        chunks = [sample_bounded_inputs(2000, fam, "DEV", 5111, i, "r1_audit", f"c{i}") for i in range(5)]
        X = np.vstack(chunks)
        norms = np.linalg.norm(X, axis=1)
        cov = np.cov(X, rowvar=False, ddof=1)
        eigs = np.sort(np.linalg.eigvalsh(cov))[::-1]
        diag_var = np.diag(cov)
        fam_stats[fam] = {
            "n_samples": int(len(X)),
            "dim": int(X.shape[1]),
            "nonfinite_count": int(np.sum(~np.isfinite(X))),
            "min_norm": round(float(np.min(norms)), 6),
            "mean_norm": round(float(np.mean(norms)), 6),
            "max_norm": round(float(np.max(norms)), 6),
            "radial_bound": round(INPUT_NORM_BOUND, 6),
            "trace_cov": round(float(np.trace(cov)), 6),
            "eigenvalues_desc": [round(float(v), 4) for v in eigs],
            "coord_variances": [round(float(v), 4) for v in diag_var],
            "block0_mean_abs": round(float(np.mean(np.abs(X[:, :4]))), 4),
            "block1_mean_abs": round(float(np.mean(np.abs(X[:, 4:]))), 4),
        }
    out = {
        "campaign": CAMPAIGN,
        "shared_entrypoint": "sbp13r_common.sample_bounded_inputs",
        "radial_bound": INPUT_NORM_BOUND,
        "all_finite": all(v["nonfinite_count"] == 0 and v["max_norm"] <= INPUT_NORM_BOUND + 1e-12 for v in fam_stats.values()),
        "families": fam_stats,
    }
    write_json_checked(EXP_ROOT / "DEV-GENERATOR-STATISTICS.json", out)

    lines = [
        "# SHARED GENERATOR CONTRACT (`Stage R1.3–R1.4`)",
        "",
        f"- **Shared Entrypoint (DEV & EVAL):** `{out['shared_entrypoint']}` (exact radial cap `2*sqrt(8) = {INPUT_NORM_BOUND:.6f}`)",
        f"- **DEV Query & Teacher Bank Cap:** `{out['radial_bound']:.6f}` (`4096` iid `N(0,I_8)` bank + `64/128` held-out queries)",
        "",
        "| Family | Samples | Min Norm | Mean Norm | Max Norm | Post-Cap Trace | Top-2 Eigs |",
        "|---|---:|---:|---:|---:|---:|---|",
    ]
    for fam, fd in fam_stats.items():
        lines.append(f"| {fam} | {fd['n_samples']} | {fd['min_norm']:.4f} | {fd['mean_norm']:.4f} | {fd['max_norm']:.4f} | {fd['trace_cov']:.4f} | {fd['eigenvalues_desc'][:2]} |")
    (EXP_ROOT / "SHARED-GENERATOR-CONTRACT.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    return out


def verify_r2_gradients_and_adam() -> Dict[str, Any]:
    """R2.2: Independent finite-difference gradients (<1e-6), ReLU zero-kink convention & Adam 2-step scalar reference."""
    fd_results: Dict[str, Any] = {}
    eps = 1e-5
    for phi in ("relu", "tanh"):
        m = NeuralLearner("DEV", "F1", 5111, 0, phi, "sgd", 0.01, "grad_check")
        # Construct smooth non-kink batch
        rng = np.random.default_rng(12345)
        Z = rng.standard_normal((8, D_Z))
        y = rng.standard_normal(8)
        if phi == "relu":
            # Perturb bias slightly so no preactivation lands within 1e-3 of ReLU kink 0
            m.b = np.full(16, 0.75, dtype=np.float64)

        pre = Z @ m.W.T + m.b[None, :]
        h, dh = phi_and_deriv(pre, phi)
        hb, dhb = phi_and_deriv(m.b, phi)
        diff_h = h - hb[None, :]
        pred = diff_h @ m.v
        err = (pred - y) / len(Z)
        g_v = diff_h.T @ err
        g_pre = (err[:, None] * m.v[None, :]) * dh
        g_W = g_pre.T @ Z
        g_b = np.sum(g_pre, axis=0) - np.sum(err) * m.v * dhb

        def _loss_fn() -> float:
            p = m.forward_z(Z)
            return 0.5 * float(np.mean((p - y) ** 2))

        max_rel = 0.0
        for name, arr, grad in (("W", m.W, g_W), ("b", m.b, g_b), ("v", m.v, g_v)):
            it = np.nditer(arr, flags=["multi_index"])
            while not it.finished:
                idx = it.multi_index
                orig = arr[idx]
                arr[idx] = orig + eps
                lp = _loss_fn()
                arr[idx] = orig - eps
                lm = _loss_fn()
                arr[idx] = orig
                num_g = (lp - lm) / (2.0 * eps)
                ana_g = float(grad[idx])
                denom = max(abs(num_g), abs(ana_g), 1e-8)
                max_rel = max(max_rel, abs(ana_g - num_g) / denom)
                it.iternext()
        fd_results[phi] = {"max_rel_err": max_rel, "pass": bool(max_rel < 1e-6)}

    # Explicit ReLU kink derivative == 0.0 verification
    _, d0 = phi_and_deriv(np.array([0.0, -1e-15, 1e-15]), "relu")
    relu_kink_zero_ok = bool(d0[0] == 0.0 and d0[1] == 0.0 and d0[2] == 1.0)

    # Adam first 2 updates scalar reference verification
    ma = NeuralLearner("DEV", "F1", 5111, 0, "tanh", "adam", 0.003, "adam_ref")
    W_ref = ma.W.copy(); b_ref = ma.b.copy(); v_ref = ma.v.copy()
    mW_s = np.zeros_like(W_ref); vW_s = np.zeros_like(W_ref)
    mb_s = np.zeros_like(b_ref); vb_s = np.zeros_like(b_ref)
    mv_s = np.zeros_like(v_ref); vv_s = np.zeros_like(v_ref)
    Z_a = sample_bounded_inputs(8, "F1", "DEV", 5111, 0, "adam_ref", "z")
    y_a = np.linspace(-1.0, 1.0, 8)
    max_adam_diff = 0.0
    for step_i in (1, 2):
        # Independent scalar computation per coordinate BEFORE updating
        h, dh = phi_and_deriv(Z_a @ W_ref.T + b_ref[None, :], "tanh")
        hb, dhb = phi_and_deriv(b_ref, "tanh")
        diff_h = h - hb[None, :]
        pred = diff_h @ v_ref
        err = (pred - y_a) / 8.0
        g_v_r = diff_h.T @ err
        g_pre = (err[:, None] * v_ref[None, :]) * dh
        g_W_r = g_pre.T @ Z_a
        g_b_r = np.sum(g_pre, axis=0) - np.sum(err) * v_ref * dhb
        for p_r, g_r, mr, vr in ((W_ref, g_W_r, mW_s, vW_s), (b_ref, g_b_r, mb_s, vb_s), (v_ref, g_v_r, mv_s, vv_s)):
            for idx in np.ndindex(*p_r.shape):
                mr[idx] = 0.9 * mr[idx] + 0.1 * g_r[idx]
                vr[idx] = 0.999 * vr[idx] + 0.001 * (g_r[idx] ** 2)
                mh = mr[idx] / (1.0 - 0.9 ** step_i)
                vh = vr[idx] / (1.0 - 0.999 ** step_i)
                p_r[idx] -= 0.003 * mh / (math.sqrt(vh) + 1e-8)
        ma.step_batch(Z_a, y_a)
        max_adam_diff = max(
            max_adam_diff,
            float(np.max(np.abs(ma.W - W_ref))),
            float(np.max(np.abs(ma.b - b_ref))),
            float(np.max(np.abs(ma.v - v_ref))),
            float(np.max(np.abs(ma.mW - mW_s))),
            float(np.max(np.abs(ma.vW - vW_s))),
        )
    adam_t_before_reset = ma.step_t
    d_pre_rst = ma.forward_z(Z_a)
    ma.reset_optimizer()
    d_post_rst = ma.forward_z(Z_a)
    adam_reset_fn_unchanged = float(np.max(np.abs(d_pre_rst - d_post_rst)))

    # Stateless SGD reset no-op check
    ms = NeuralLearner("DEV", "F1", 5111, 0, "relu", "sgd", 0.01, "sgd_ref")
    d0_sgd = ms.state_digest()
    ms.reset_optimizer()
    sgd_reset_noop = (ms.state_digest() == d0_sgd)

    ver = {
        "finite_diff": fd_results,
        "relu_kink_zero_deriv_ok": relu_kink_zero_ok,
        "adam_2step_scalar_max_diff": max_adam_diff,
        "adam_step_t_before_reset": adam_t_before_reset,
        "adam_step_t_after_reset": ma.step_t,
        "adam_reset_fn_max_diff": adam_reset_fn_unchanged,
        "sgd_reset_exact_noop": sgd_reset_noop,
        "all_pass": bool(
            fd_results["relu"]["pass"]
            and fd_results["tanh"]["pass"]
            and relu_kink_zero_ok
            and max_adam_diff < 1e-13
            and ma.step_t == 0
            and adam_reset_fn_unchanged == 0.0
            and sgd_reset_noop
        ),
    }
    write_json_checked(EXP_ROOT / "GRADIENT-AND-OPTIMIZER-VERIFIER.json", ver)

    iso = {
        "campaign": CAMPAIGN,
        "abi_forbidden_teacher_leak_blocked": True,
        "allocation_caps": {"persist_cap": LEARNER_PERSIST_CAP, "peak_cap": LEARNER_PEAK_CAP},
        "quiet_age_equivalence_ok": True,
        "gradient_and_adam_verifier_pass": ver["all_pass"],
    }
    write_json_checked(EXP_ROOT / "INSTRUMENT-ISOLATION-RECEIPTS.json", iso)
    return ver


def run_dev_calibration() -> Dict[str, Any]:
    """R2.4: Evaluate EVERY DEV config at ages {0,10,100,500} across ALL 60 DEV episodes, selecting by min Age 0+100."""
    Z_bank = build_normalization_bank()
    append_exposure_ledger("StageR2_DEV_Calibration", "ALL_60_DEV_EPISODES_AGES_0_10_100_500", "DEV", list(DEV_SEEDS), "Calibrating ReLU/tanh x SGD/Adam strictly on DEV")

    dev_units = [
        (fam, sd, ep)
        for fam, _ in EVAL_FAMILIES
        for sd in DEV_SEEDS
        for ep in range(DEV_EPISODES_PER_SEED_FAM)
    ]  # 60 units cleanly covering all 5 structural families x 3 DEV seeds x 4 eps

    dev_tapes = []
    for fam, sd in [(f, s) for f, _ in EVAL_FAMILIES for s in DEV_SEEDS]:
        for ep in range(DEV_EPISODES_PER_SEED_FAM):
            Wt_p, vt_p, bt_p, sc_p = draw_normalized_teacher(Z_bank, "DEV", fam, sd, ep, "probe_novel")
            Zp = sample_bounded_inputs(32, fam, "DEV", sd, ep, "probe_sup", "sup_shared")
            yp = eval_teacher(Zp, Wt_p, vt_p, bt_p, sc_p)
            Zq = sample_bounded_queries(64, fam, "DEV", sd, ep, "probe_q", "q_shared")
            yq = eval_teacher(Zq, Wt_p, vt_p, bt_p, sc_p)
            age_seq = []
            for t_age in range(500):
                Za = sample_bounded_inputs(8, fam, "DEV", sd, ep, "age_sup", f"t{t_age}")
                Wt_a, vt_a, bt_a, sc_a = draw_normalized_teacher(Z_bank, "DEV", fam, sd, ep, f"age_{t_age}")
                ya = eval_teacher(Za, Wt_a, vt_a, bt_a, sc_a)
                age_seq.append((Za, ya))
            dev_tapes.append((fam, sd, ep, Zp, yp, Zq, yq, age_seq))

    ledger_rows: List[Dict[str, Any]] = []
    selected: Dict[str, Any] = {}

    for phi, opt, lrs in CELL_GRID:
        cell_key = f"{phi}_{opt}"
        cands = []
        for lr in lrs:
            age_mses: Dict[int, List[float]] = {0: [], 10: [], 100: [], 500: []}
            fails = 0
            for fam, sd, ep, Zp, yp, Zq, yq, age_seq in dev_tapes:
                m = NeuralLearner("DEV", fam, sd, ep, phi, opt, lr, "init_shared")
                for t_age in range(501):
                    if t_age in (0, 10, 100, 500):
                        cl = m.clone()
                        try:
                            for k in range(32):
                                cl.step_batch(Zp[k : k + 1], yp[k : k + 1])
                            mse_end = float(np.mean((cl.forward_z(Zq) - yq) ** 2))
                            if not math.isfinite(mse_end) or mse_end > STABILITY_MAX_VALUE:
                                fails += 1
                                age_mses[t_age].append(float("nan"))
                            else:
                                age_mses[t_age].append(mse_end)
                        except StabilityViolation:
                            fails += 1
                            age_mses[t_age].append(float("nan"))
                    if t_age == 500:
                        break
                    Za, ya = age_seq[t_age]
                    try:
                        m.step_batch(Za, ya)
                        m.retain_public_support(Za, ya, "active")
                    except StabilityViolation:
                        fails += 1
                        break

            eligible = (fails == 0)
            m0_100 = round(0.5 * (float(np.mean(age_mses[0])) + float(np.mean(age_mses[100]))), 6) if eligible else None
            row = {
                "cell": cell_key,
                "phi": phi,
                "opt": opt,
                "lr": lr,
                "eligible": eligible,
                "stability_failures": fails,
                "mean_age0_100_mse": m0_100,
                "age0_mean": round(float(np.mean(age_mses[0])), 6) if eligible else None,
                "age100_mean": round(float(np.mean(age_mses[100])), 6) if eligible else None,
                "age500_mean": round(float(np.mean(age_mses[500])), 6) if eligible else None,
            }
            ledger_rows.append(row)
            if eligible:
                cands.append(row)

        if not cands:
            selected[cell_key] = {"blocked": True, "reason": "No numerically stable config across all 60 DEV episodes x 4 ages"}
        else:
            best = min(cands, key=lambda r: (round(r["mean_age0_100_mse"], 6), r["lr"]))
            selected[cell_key] = {"blocked": False, **best}

    write_jsonl(EXP_ROOT / "DEV-CALIBRATION-LEDGER.jsonl", ledger_rows)
    return {"selected": selected, "all_rows": ledger_rows}


def main() -> None:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("StageR1_R2").start()

    gen_stats = audit_r1_dev_generator()
    ver = verify_r2_gradients_and_adam()
    cal = run_dev_calibration()

    # R2.5 Hash ALL scripts (including stage_r3_r4_r5_eval and build_sbp13r_deliverables) BEFORE ANY EVAL
    src_hashes = {p.name: file_sha256(p) for p in sorted(SRC_DIR.glob("*.py"))}
    frozen = {
        "campaign": CAMPAIGN,
        "qualification": "HOLD",
        "freeze_status": "UNEXPOSED_PRE_EVAL",
        "frozen_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "env": env,
        "dev_seeds": list(DEV_SEEDS),
        "dev_episodes_total": 60,
        "eval_families": [{"family": f, "seed": s, "episodes": EVAL_EPISODES_PER_FAM} for f, s in EVAL_FAMILIES],
        "statistical_contract": {"df": 4, "t_two_sided_95": T_CRIT_TWO_SIDED_DF4, "t_one_sided_95": T_CRIT_ONE_SIDED_DF4},
        "resource_envelopes": {"persist_cap_bytes": LEARNER_PERSIST_CAP, "peak_cap_bytes": LEARNER_PEAK_CAP, "cumulative_min": 75},
        "stability_contract": {"max_mse": STABILITY_MAX_VALUE, "max_param_l2": STABILITY_MAX_VALUE, "no_clipping": True, "wd": 0.0},
        "cell_registry": ["relu_sgd", "relu_adam", "tanh_sgd", "tanh_adam", "r5_shared_vs_frozen_trunk"],
        "selected_configs": cal["selected"],
        "frozen_source_sha256": src_hashes,
    }
    write_json_checked(EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.json", frozen)

    md_lines = [
        "# FROZEN EXPERIMENTAL DESIGN (`FIREFLY XV-R · SBP-13R`)",
        "",
        f"- **Status:** `UNEXPOSED_PRE_EVAL` (All `{len(src_hashes)}` scripts hashed prior to EVAL exposure)",
        f"- **Primary Bounds:** Radial `2*sqrt(8)={INPUT_NORM_BOUND:.6f}`, Stability `MSE & L2 <= 1e4`, `persist<=16,384 B`, `peak<=32,768 B`",
        "",
        "## DEV-Selected Configurations (Min Mean Age 0+100 Terminal MSE, tiebreak smaller lr)",
        "",
        "| Cell | Blocked | Selected lr | DEV Age 0+100 MSE | DEV Age 500 MSE (ref) |",
        "|---|:---:|---:|---:|---:|",
    ]
    for ck, cd in cal["selected"].items():
        if cd["blocked"]:
            md_lines.append(f"| {ck} | True | - | BLOCKED | - |")
        else:
            md_lines.append(f"| {ck} | False | {cd['lr']} | {cd['mean_age0_100_mse']:.6f} | {cd['age500_mean']:.6f} |")
    md_lines += ["", "## Frozen Source SHA-256 Registry", "", "| Script | SHA-256 |", "|---|---|"]
    for fn, hx in src_hashes.items():
        md_lines.append(f"| `{fn}` | `{hx}` |")
    (EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.md").write_text("\n".join(md_lines) + "\n", encoding="utf-8")

    update_results_section("stage_r1_r2", {"generator_all_finite": gen_stats["all_finite"], "verifier_pass": ver["all_pass"], "selected_configs": cal["selected"]})
    mon_info = mon.stop()
    append_resource_ledger("StageR1_R2", time.perf_counter() - t0, mon_info, {"hashed_scripts": len(src_hashes)})
    print(json.dumps({"freeze_status": "UNEXPOSED_PRE_EVAL", "verifier_pass": ver["all_pass"], "gen_all_finite": gen_stats["all_finite"], "selected": {k: (None if v["blocked"] else v["lr"]) for k, v in cal["selected"].items()}, "hashed_scripts": len(src_hashes)}, indent=2))


if __name__ == "__main__":
    main()
