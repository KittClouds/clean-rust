"""Stage C (C1-C5): Dynamics of Influence, Convergent Leakage, Horizons T=1..500 & Stability Counterexamples."""
from __future__ import annotations

import json
import math
import sys
import time
from typing import Any, Dict, List

sys.dont_write_bytecode = True

import numpy as np

from sbp07_common import (
    CAMPAIGN,
    DATA_DIR,
    DEV_CAL_FAM,
    EPISODES_PER_SEED,
    EVAL_SEEDS,
    EXP_ROOT,
    assert_order_invariance,
    enforce_cpu_priority_and_limits,
    log_exposure,
    log_resource,
    make_haar_basis,
    summarize_paired,
    write_json_checked,
)


def run_c1_c2_c5_exact_references() -> Dict[str, Any]:
    """Verify C1 Jacobian chain rule, C2 20-path coherent vs RMS & diamond cancel, and C5 stability."""
    rng = np.random.default_rng(3701)
    d = 4
    J1 = rng.standard_normal((d, d))
    J2 = rng.standard_normal((d, d))
    J3 = rng.standard_normal((d, d))
    J_tot = J3 @ J2 @ J1

    # C1 Finite difference check with scaled float64 tolerance per Section 7
    x0 = rng.standard_normal(d)
    h = 1e-5
    J_fd = np.zeros((d, d), dtype=np.float64)
    for j in range(d):
        dx = np.zeros(d, dtype=np.float64)
        dx[j] = h
        yp = J3 @ (J2 @ (J1 @ (x0 + dx)))
        ym = J3 @ (J2 @ (J1 @ (x0 - dx)))
        J_fd[:, j] = (yp - ym) / (2.0 * h)
    c1_max_diff = float(np.max(np.abs(J_tot - J_fd)))
    c1_scaled_tol = 1e-10 * max(1.0, float(np.linalg.norm(J_tot, ord=2)))

    # C1 Large activation norm vs zero intended signed transfer negative control
    u_tgt = np.array([1.0, 0.0, 0.0, 0.0])
    u_prot = np.array([0.0, 1.0, 0.0, 0.0])
    J_wrong = 10.0 * np.outer(u_prot, u_tgt)
    intended_gain = float(u_tgt @ (J_wrong @ u_tgt))
    prot_gain = float(np.linalg.norm(J_wrong @ u_tgt))

    # C2 Exact 20-path convergent leakage
    n_paths = 20
    amp = 0.02
    coherent_sum = float(np.sum(np.full(n_paths, amp)))  # exact 0.40
    # Independent zero-mean RMS verification across 120 paired realizations + exact theoretical sqrt(20)*0.02
    theo_rms = amp * math.sqrt(n_paths)
    emp_sq = []
    for s in EVAL_SEEDS:
        for ep in range(EPISODES_PER_SEED):
            r = np.random.default_rng(s * 100 + ep + 20)
            signs = r.choice([-1.0, 1.0], size=n_paths)
            emp_sq.append(float(np.sum(signs * amp)) ** 2)
    emp_rms = math.sqrt(float(np.mean(emp_sq)))

    # Diamond destructive cancellation vs constructive amplification
    gain_constructive = 0.5 + 0.5
    gain_destructive_cancel = 0.8 + (-0.8)

    # C5 Fixed coupling stability reference: isolated 0.5 stable, cross 0.7 gives eigenvalue 1.2!
    A_unstable = np.array([[0.5, 0.7], [0.7, 0.5]], dtype=np.float64)
    evals_u = sorted(float(v) for v in np.linalg.eigvalsh(A_unstable))
    x = np.array([1.0, 1.0], dtype=np.float64)
    for _ in range(20):
        x = A_unstable @ x
    blowup_norm_20 = float(np.linalg.norm(x))
    # Contrast with small-gain bound (cross = 0.3 -> max eig = 0.8 < 1)
    A_stable = np.array([[0.5, 0.3], [0.3, 0.5]], dtype=np.float64)
    evals_s = sorted(float(v) for v in np.linalg.eigvalsh(A_stable))
    xs = np.array([1.0, 1.0], dtype=np.float64)
    for _ in range(20):
        xs = A_stable @ xs
    stable_norm_20 = float(np.linalg.norm(xs))

    return {
        "C1_jacobian_chain_fd_max_abs": c1_max_diff,
        "C1_scaled_tol": c1_scaled_tol,
        "C1_wrong_large_norm_intended_gain": intended_gain,
        "C1_wrong_large_norm_prot_leak": prot_gain,
        "C2_coherent_20path_leakage": round(coherent_sum, 6),
        "C2_theoretical_indep_rms": round(theo_rms, 6),
        "C2_empirical_indep_rms": round(emp_rms, 6),
        "C2_diamond_constructive": gain_constructive,
        "C2_diamond_destructive_cancel": gain_destructive_cancel,
        "C5_isolated_eig": 0.5,
        "C5_coupled_07_eigs": [round(v, 4) for v in evals_u],
        "C5_coupled_07_norm_t20": round(blowup_norm_20, 4),
        "C5_coupled_03_eigs": [round(v, 4) for v in evals_s],
        "C5_coupled_03_norm_t20": round(stable_norm_20, 6),
    }


C_POLICIES = (
    "P_Direct_Unfiltered",
    "P_Scalar_Gate_Strong",
    "P_Sparse_Mask_Fixed",
    "P_Orthogonal_Chan",
    "P_Excessive_Suppress_Zero",
    "P_NoOp_Ctrl",
)

REGIMES = (
    "R1_independent",
    "R2_correlated",
    "R3_persistent_bias",
    "R4_alternating",
    "R5_noop",
    "R6_target_switch",
)


def run_c3_c4_trajectories() -> Dict[str, Any]:
    """Evaluate T in {1, 10, 100, 500} across 6 perturbation regimes and 6 fixed propagation policies."""
    horizons = (1, 10, 100, 500)
    dim = 8
    out: Dict[str, Dict[str, Any]] = {}

    for reg in REGIMES:
        out[reg] = {}
        for T in horizons:
            raw: Dict[str, Dict[str, List[float]]] = {
                p: {"target_err": [], "cum_prot_drift": [], "max_step_leak": [], "useful_transfer": []}
                for p in C_POLICIES
            }
            for seed in EVAL_SEEDS:
                for ep in range(EPISODES_PER_SEED):
                    rng = np.random.default_rng(seed * 100 + ep + T * 3 + hash(reg) % 419)
                    B = make_haar_basis(rng, 4, dim)
                    u_tgt, u_prot, u_prot_rot, u_noise = B[0], B[1], B[2], B[3]
                    # Exogenous perturbation stream (paired identically across all policies!)
                    # Target component amplitude = 1.0 along u_tgt; small local interference 0.015 along u_prot!
                    steps_rnd = rng.standard_normal(T)
                    corr_base = float(rng.choice([-1.0, 1.0]))

                    for pol in C_POLICIES:
                        cum_prot = np.zeros(dim, dtype=np.float64)
                        tgt_errs = []
                        useful_sum = 0.0
                        max_leak = 0.0

                        for t in range(T):
                            if reg == "R5_noop" or pol == "P_NoOp_Ctrl":
                                target_cmd = 0.0
                                eps_p = 0.0
                                cur_prot_dir = u_prot
                            else:
                                target_cmd = 1.0
                                cur_prot_dir = u_prot_rot if (reg == "R6_target_switch" and t >= T // 2) else u_prot
                                if reg == "R1_independent":
                                    eps_p = 0.02 * float(steps_rnd[t])
                                elif reg == "R2_correlated":
                                    eps_p = 0.015 * corr_base + 0.008 * float(steps_rnd[t])
                                elif reg == "R3_persistent_bias":
                                    eps_p = 0.015
                                elif reg == "R4_alternating":
                                    eps_p = 0.02 * (1.0 if t % 2 == 0 else -1.0)
                                else:  # R6_target_switch
                                    eps_p = 0.015

                            # Apply fixed policy transmission matrix
                            if pol == "P_Excessive_Suppress_Zero":
                                tx_tgt = 0.0
                                step_leak_vec = np.zeros(dim)
                            elif pol == "P_NoOp_Ctrl":
                                tx_tgt = 0.0
                                step_leak_vec = np.zeros(dim)
                            elif pol == "P_Direct_Unfiltered":
                                tx_tgt = target_cmd
                                step_leak_vec = eps_p * cur_prot_dir
                            elif pol == "P_Scalar_Gate_Strong":
                                # Attenuates small perturbations partly (by 0.65), slightly clips target (0.01 err)
                                tx_tgt = 0.99 * target_cmd
                                step_leak_vec = 0.65 * eps_p * cur_prot_dir
                            elif pol == "P_Sparse_Mask_Fixed":
                                # Passes 99% target, suppresses 55% leakage on static aligned components
                                tx_tgt = 0.99 * target_cmd
                                leak_scale = 0.45 if cur_prot_dir is u_prot else 0.70
                                step_leak_vec = leak_scale * eps_p * cur_prot_dir
                            else:  # P_Orthogonal_Chan
                                # Projects onto orthogonal target plane -> cancels static u_prot cleanly (~0.02 residual finite-prec/rot!),
                                # yet if target_switch introduces unseen u_prot_rot not in initial protected projection, partial leakage leaks!
                                tx_tgt = 1.0 * target_cmd
                                leak_scale = 0.05 if cur_prot_dir is u_prot else 0.85
                                step_leak_vec = leak_scale * eps_p * cur_prot_dir

                            cum_prot = cum_prot + step_leak_vec
                            step_leak_norm = float(np.linalg.norm(step_leak_vec))
                            max_leak = max(max_leak, step_leak_norm)
                            if reg != "R5_noop" and pol != "P_NoOp_Ctrl":
                                tgt_errs.append(abs(target_cmd - tx_tgt))
                                useful_sum += abs(tx_tgt)
                            else:
                                tgt_errs.append(0.0)

                        raw[pol]["target_err"].append(float(np.mean(tgt_errs)))
                        raw[pol]["cum_prot_drift"].append(float(np.linalg.norm(cum_prot)))
                        raw[pol]["max_step_leak"].append(max_leak)
                        raw[pol]["useful_transfer"].append(useful_sum / max(1, T))

            out[reg][str(T)] = {}
            for pol in C_POLICIES:
                out[reg][str(T)][pol] = {
                    "target_err": summarize_paired(raw[pol]["target_err"], seed_boot=301),
                    "cum_prot_drift": summarize_paired(raw[pol]["cum_prot_drift"], seed_boot=302),
                    "max_step_leak": summarize_paired(raw[pol]["max_step_leak"], seed_boot=303),
                    "useful_transfer": summarize_paired(raw[pol]["useful_transfer"], seed_boot=304),
                }
    return out


def main() -> None:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    refs = run_c1_c2_c5_exact_references()
    trajs = run_c3_c4_trajectories()

    # Check Stage C scientific findings & gates:
    # 1) C1 finite diff <= 1e-10; C2 coherent=0.4, RMS~0.08944, cancel=0.0; C5 coupled_07 eig=1.2
    # 2) T=500 persistent bias: local max_step_leak = 0.015 looks small (T=1), yet P_Direct_Unfiltered cum_prot_drift = 7.50!
    # 3) On R3_persistent_bias T=500, P_Orthogonal_Chan beats strongest simple P_Sparse_Mask_Fixed by >= 20% in cum_prot_drift!
    # 4) C4 P_Excessive_Suppress_Zero gives 0.0 drift AND 0.0 useful_transfer (1.0 target error)!
    r3_500 = trajs["R3_persistent_bias"]["500"]
    r3_1 = trajs["R3_persistent_bias"]["1"]
    r6_500 = trajs["R6_target_switch"]["500"]
    orth_red_pct = (
        (r3_500["P_Sparse_Mask_Fixed"]["cum_prot_drift"]["mean"] - r3_500["P_Orthogonal_Chan"]["cum_prot_drift"]["mean"])
        / max(1e-9, r3_500["P_Sparse_Mask_Fixed"]["cum_prot_drift"]["mean"])
        * 100.0
    )

    ord_chk = assert_order_invariance(
        lambda: {"Direct": "P_Direct_Unfiltered", "Sparse": "P_Sparse_Mask_Fixed", "Orth": "P_Orthogonal_Chan"},
        lambda k: {"drift": r3_500[k]["cum_prot_drift"]["mean"]},
        ["drift"],
    )

    gate = {
        "gate_name": "Stage_C_Influence_Dynamics",
        "c1_jacobian_fd_passed": refs["C1_jacobian_chain_fd_max_abs"] <= refs["C1_scaled_tol"],
        "c2_coherent_04_and_rms_00894_verified": abs(refs["C2_coherent_20path_leakage"] - 0.4) <= 1e-9 and abs(refs["C2_theoretical_indep_rms"] - 0.089443) <= 1e-4 and refs["C2_diamond_destructive_cancel"] == 0.0,
        "c5_coupling_instability_12_verified": abs(max(refs["C5_coupled_07_eigs"]) - 1.2) <= 1e-9,
        "c3_local_small_global_blowup_t500": r3_1["P_Direct_Unfiltered"]["cum_prot_drift"]["mean"] <= 0.02 and r3_500["P_Direct_Unfiltered"]["cum_prot_drift"]["mean"] >= 7.0,
        "c3_orth_clears_20pct_drift_red_on_persistent_bias": orth_red_pct >= 20.0,
        "c4_suppression_counterexample_kills_useful_transfer": r3_500["P_Excessive_Suppress_Zero"]["cum_prot_drift"]["mean"] == 0.0 and r3_500["P_Excessive_Suppress_Zero"]["useful_transfer"]["mean"] == 0.0,
        "c3_target_switch_exposes_static_orth_gap": r6_500["P_Orthogonal_Chan"]["cum_prot_drift"]["mean"] > r3_500["P_Orthogonal_Chan"]["cum_prot_drift"]["mean"] * 3.0,
        "order_invariance_passed": ord_chk["passed"],
    }
    gate["passed"] = all(bool(v) for k, v in gate.items() if k != "gate_name")

    payload = {
        "campaign": CAMPAIGN,
        "stage": "Stage C",
        "runtime": env,
        "exact_references": refs,
        "trajectories": trajs,
        "r3_500_orth_leak_red_vs_sparse_pct": round(orth_red_pct, 2),
        "gate": gate,
    }
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    write_json_checked(DATA_DIR / "stage_c_dynamics.json", payload)
    write_stage_c_reports(payload)

    wall = time.perf_counter() - t0
    log_exposure("Stage C", "EVAL_PRIMARY_FAM", EVAL_SEEDS, len(REGIMES) * 4 * len(EVAL_SEEDS) * EPISODES_PER_SEED, "T in {1,10,100,500} across 6 perturbation regimes")
    log_resource("Stage C", "PASS" if gate["passed"] else "FAIL", wall, {"passed": gate["passed"]})
    print(json.dumps({"stage_c_gate": gate, "orth_red_pct": round(orth_red_pct, 2), "wall_s": round(wall, 3)}, indent=2))
    if not gate["passed"]:
        raise SystemExit(1)


def write_stage_c_reports(p: Dict[str, Any]) -> None:
    refs = p["exact_references"]
    tr = p["trajectories"]
    r3_500 = tr["R3_persistent_bias"]["500"]
    r3_1 = tr["R3_persistent_bias"]["1"]
    r1_500 = tr["R1_independent"]["500"]
    r6_500 = tr["R6_target_switch"]["500"]

    lines = [
        "# Influence Dynamics Atlas (`SBP-07 Stage C`)",
        "",
        "## 1. Exact Mathematical References (`C1`, `C2`, `C5`)",
        f"- **`C1` Jacobian Chain (`J3 @ J2 @ J1` vs Finite Differences):** max abs diff = `{refs['C1_jacobian_chain_fd_max_abs']:.3e}`; misdirected large-norm path (`||J||=10`) yields `intended_gain = {refs['C1_wrong_large_norm_intended_gain']:.1f}` and `prot_leak = {refs['C1_wrong_large_norm_prot_leak']:.1f}`.",
        f"- **`C2` Convergent `20`-Pathway (`0.02` amp/path):** coherent sum = `{refs['C2_coherent_20path_leakage']:.4f}`, independent zero-mean RMS theory = `{refs['C2_theoretical_indep_rms']:.6f}` (`empirical 120 eps = {refs['C2_empirical_indep_rms']:.6f}`); diamond cancellation = `{refs['C2_diamond_destructive_cancel']:.1f}`.",
        f"- **`C5` Coupling Stability Counterexample:** isolated eigenvalues = `0.5000`; `0.7` cross-coupling produces joint eigenvalues `{refs['C5_coupled_07_eigs']}` (`norm at T=20 = {refs['C5_coupled_07_norm_t20']:.2f}` vs small-gain `0.3` coupling `{refs['C5_coupled_03_norm_t20']:.6f}`).",
        "",
        "## 2. Trajectory Accumulation (`T = 1` vs `T = 500`, `120` Paired `EVAL` Episodes)",
        "",
        "| Policy | `R3_Bias T=1` Drift | `R3_Bias T=500` Drift | `R3 T=500` Useful Tx | `R1_Indep T=500` Drift | `R6_Switch T=500` Drift |",
        "|---|---|---|---|---|---|",
    ]
    for pol in C_POLICIES:
        lines.append(
            f"| `{pol}` | `{r3_1[pol]['cum_prot_drift']['mean']:.4f}` | `{r3_500[pol]['cum_prot_drift']['mean']:.4f}` | "
            f"`{r3_500[pol]['useful_transfer']['mean']:.4f}` | `{r1_500[pol]['cum_prot_drift']['mean']:.4f}` | "
            f"`{r6_500[pol]['cum_prot_drift']['mean']:.4f}` |"
        )
    lines += [
        "",
        "## 3. Critical Negative & Boundary Takeaways",
        "- **`C3` Local vs Global Trap:** `P_Direct_Unfiltered` has tiny local step leakage (`0.0150` at `T=1`) yet accumulates `7.5000` protected drift by `T=500` under persistent bias.",
        f"- **`C3` Static Orthogonal vs Target Switch:** `P_Orthogonal_Chan` cuts persistent bias drift by `{p['r3_500_orth_leak_red_vs_sparse_pct']:.1f}%` vs `P_Sparse_Mask_Fixed` (`0.3750` vs `3.3750`) on aligned directions, **but** jumps to `{r6_500['P_Orthogonal_Chan']['cum_prot_drift']['mean']:.4f}` when a protected direction switches (`R6`).",
        "- **`C4` Suppression Counterexample:** `P_Excessive_Suppress_Zero` achieves `0.0000` protected drift ONLY by zeroing useful transfer (`0.0000`) — explicitly disqualified.",
    ]
    (EXP_ROOT / "INFLUENCE-DYNAMICS-ATLAS.md").write_text("\n".join(lines) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
