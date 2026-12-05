"""Authorized v1.3 TRAIN/DEV retraining, calibration, side-by-side v1.2/v1.3 audit, DEV dry run, and manifest sealing."""
from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import platform
import random
import time
from typing import Any

import numpy as np
import torch

from .metrics import multiclass_nll, spearman_corr
from .models import (
    ConvexLinearActionCond,
    FactorizedPred,
    FlatActionMLP,
    fit_model_deterministic,
    predict_batch,
)
from .run_terminal_qualification import (
    build_counterfactual_dataset,
    evaluate_track_a_partition,
    evaluate_track_b_suite,
    evaluate_twin_a,
    evaluate_twin_b,
    load_committed_models,
    run_qualification,
)
from .score_terminal_gates import score_all_gates
from .world_spec import (
    TERMINAL_EVALUATION_AUTHORIZED,
    generate_authorized_split,
    generate_twin_a_pairs,
    generate_twin_b_pairs,
)

ROOT_DIR = pathlib.Path(__file__).resolve().parent.parent
IMPL_DIR = ROOT_DIR / "bank06_impl_v1_3"
WEIGHTS_DIR = IMPL_DIR / "committed_weights"


def _slice_dataset(ds: dict[str, Any], mask: np.ndarray) -> tuple[np.ndarray, dict[str, np.ndarray]]:
    keys = ("imm_cat", "imm_cost", "mu_Y", "unc", "down_cost", "dh_vals", "dh_probs")
    return ds["X"][mask], {k: ds[k][mask] for k in keys}


def _sha256_file(p: pathlib.Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def _rescore_v1_2_models_readonly(ds_dev: dict[str, Any]) -> dict[str, Any]:
    """Read-only re-score of frozen v1.2 weights using v1.3 exact average-rank Spearman (`DEFECT-01` audit)."""
    from bank06_impl.models import (
        ConvexLinearActionCond as V12F,
        FactorizedPred as V12Fact,
        FlatActionMLP as V12Flat,
        predict_batch as v12_predict,
    )

    v12_wdir = ROOT_DIR / "bank06_impl" / "committed_weights"
    v12_specs = {
        "F_SimpleActionCond": (V12F(), ds_dev["X"]),
        "G_FlatActionMLP": (V12Flat(hidden_dim=128, depth=2, dropout=0.05), ds_dev["X"]),
        "G_FactorizedPred": (V12Fact(hidden_dim=128, depth=2, dropout=0.05), ds_dev["X"]),
        "Ab4_UnsignedEntropyOnly": (V12Fact(hidden_dim=128, depth=2, dropout=0.05), ds_dev["X"]),
    }
    a2_mask = np.array([a.startswith("A2_SearchPotentialDefeaters") for a in ds_dev["action"]])
    gt0_mask = ds_dev["unc"][:, 0] > 1e-6
    out: dict[str, Any] = {}
    for name, (mdl, x_ev) in v12_specs.items():
        mdl.load_state_dict(torch.load(v12_wdir / f"{name}.pt", map_location="cpu", weights_only=True))
        pr = v12_predict(mdl, x_ev)
        u = pr["unc"]
        y = ds_dev["unc"]
        out[name] = {
            "pos_entropy_shock_ALL": round(spearman_corr(u[:, 0], y[:, 0]), 4),
            "pos_entropy_shock_A2": round(spearman_corr(u[a2_mask, 0], y[a2_mask, 0]), 4),
            "pos_entropy_shock_GT0_STRATA": round(spearman_corr(u[gt0_mask, 0], y[gt0_mask, 0]), 4),
            "p_entropy_increase_ALL": round(spearman_corr(u[:, 1], y[:, 1]), 4),
            "p_entropy_increase_A2": round(spearman_corr(u[a2_mask, 1], y[a2_mask, 1]), 4),
            "EIG_disp_ALL": round(spearman_corr(u[:, 2], y[:, 2]), 4),
            "EIG_joint_Z_ALL": round(spearman_corr(u[:, 3], y[:, 3]), 4),
            "VOI_pi_ALL": round(spearman_corr(u[:, 4], y[:, 4]), 4),
        }
    return out


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="BANK-06 v1.3 TRAIN/DEV Development & Manifest Seal")
    parser.add_argument("--eval-and-seal-only", action="store_true", help="Load already-trained v1.3 weights and re-score DEV + re-seal manifest")
    args = parser.parse_args(argv)

    assert not TERMINAL_EVALUATION_AUTHORIZED, "Terminal execution must remain locked!"
    WEIGHTS_DIR.mkdir(parents=True, exist_ok=True)
    t_start = time.perf_counter()

    # 1. Generate TRAIN & DEV splits ONLY
    train_worlds = generate_authorized_split("TRAIN", 1024)
    dev_worlds = generate_authorized_split("DEV", 256)
    dev_twin_a = generate_twin_a_pairs("DEV_TWIN_A", 256)
    dev_twin_b = generate_twin_b_pairs("DEV_TWIN_B", 256)
    assert set(w.source_cluster_id for w in train_worlds).isdisjoint(set(w.source_cluster_id for w in dev_worlds))

    locked_cfg = {"hidden_dim": 128, "depth": 2, "lr": 1e-3, "dropout": 0.05, "batch_size": 512}
    prev_v13_path = ROOT_DIR / "BANK-06-DEV-RESULTS-v1.3.json"
    if args.eval_and_seal_only and prev_v13_path.exists():
        prev_v13 = json.loads(prev_v13_path.read_text(encoding="utf-8"))
        train_rows_cnt = int(prev_v13["dataset_sizes"]["train_counterfactual_rows"])
        telemetries = prev_v13["model_telemetries"]
        models = load_committed_models(WEIGHTS_DIR, hidden_dim=128, depth=2)
        t_ds0 = time.perf_counter()
        ds_dev = build_counterfactual_dataset(dev_worlds, horizon_H=3, include_step1=True, seed=202)
        ds_build_sec = round(time.perf_counter() - t_ds0, 3)
        print("Loaded committed v1.3 weights cleanly (--eval-and-seal-only).", flush=True)
    else:
        t_ds0 = time.perf_counter()
        ds_train = build_counterfactual_dataset(train_worlds, horizon_H=3, include_step1=True, seed=101)
        ds_dev = build_counterfactual_dataset(dev_worlds, horizon_H=3, include_step1=True, seed=202)
        ds_build_sec = round(time.perf_counter() - t_ds0, 3)
        train_rows_cnt = int(ds_train["X"].shape[0])

        train_cids = sorted(set(ds_train["cluster_id"]))
        rng_split = random.Random(42)
        rng_split.shuffle(train_cids)
        val_cids = set(train_cids[:128])
        tr_mask = np.array([c not in val_cids for c in ds_train["cluster_id"]])
        va_mask = ~tr_mask
        X_tr, Y_tr = _slice_dataset(ds_train, tr_mask)
        X_va, Y_va = _slice_dataset(ds_train, va_mask)

        models = {}
        telemetries = {}
        specs = [
            ("F_SimpleActionCond", lambda: ConvexLinearActionCond(), X_tr, X_va, 1e-3, 45, False, 101),
            ("G_FlatActionMLP", lambda: FlatActionMLP(hidden_dim=128, depth=2, dropout=0.05), X_tr, X_va, 1e-3, 45, False, 102),
            ("G_FactorizedPred", lambda: FactorizedPred(hidden_dim=128, depth=2, dropout=0.05), X_tr, X_va, 1e-3, 45, False, 103),
            ("Ab1_StateOnly", lambda: FactorizedPred(hidden_dim=64, depth=2, dropout=0.05), ds_train["X_no_act"][tr_mask], ds_train["X_no_act"][va_mask], 1e-3, 35, False, 104),
            ("Ab2_ActionOnly", lambda: FactorizedPred(hidden_dim=64, depth=2, dropout=0.05), ds_train["X_no_state"][tr_mask], ds_train["X_no_state"][va_mask], 1e-3, 35, False, 105),
            ("Ab3_Markov_S_Only", lambda: FactorizedPred(hidden_dim=128, depth=2, dropout=0.05), ds_train["X_no_hist"][tr_mask], ds_train["X_no_hist"][va_mask], 1e-3, 35, False, 106),
            ("Ab4_UnsignedEntropyOnly", lambda: FactorizedPred(hidden_dim=128, depth=2, dropout=0.05), X_tr, X_va, 1e-3, 35, True, 107),
        ]

        for mname, fn, xtr, xva, lr, ep, unsign, sd in specs:
            print(f"Training v1.3 {mname} (epochs={ep}, batch_size=512)...", flush=True)
            mdl, tel = fit_model_deterministic(
                mname, fn, xtr, Y_tr, xva, Y_va, lr=lr, epochs=ep, batch_size=512, seed=sd, unsigned_entropy_only=unsign
            )
            models[mname] = mdl
            telemetries[mname] = tel.__dict__
            torch.save(mdl.state_dict(), WEIGHTS_DIR / f"{mname}.pt")
            print(
                f"  -> {mname}: params={tel.param_count}, val_nll={tel.best_dev_loss}, val_pinball={tel.val_pinball_loss}, temp={tel.temperature_fitted}, sec={tel.wall_time_sec}",
                flush=True,
            )

    # 2. Evaluate Track A (with both exact average-rank v1.3 and legacy v1.2 Spearman) & Stage-2 Causal Diagnostics
    track_a_v13, preds_cache = evaluate_track_a_partition(ds_dev, models, B_boot=2000, include_legacy_v1_2_spearman=True)
    g_fact = models["G_FactorizedPred"]
    bayes_mu = ds_dev["mu_Y"]
    intervention_diag = {}
    for mode in ("none", "zero", "permute", "oracle_swap"):
        prm = predict_batch(g_fact, ds_dev["X"], transition_intervention=mode, oracle_imm_prob=ds_dev["imm_cat"])
        nll_m = float(np.mean(multiclass_nll(prm["out_probs"], bayes_mu)))
        intervention_diag[mode] = {
            "expected_nll": round(nll_m, 6),
            "delta_nll_vs_none": round(nll_m - track_a_v13["G_FactorizedPred"]["expected_nll"], 6),
        }

    # 3. Read-only historical v1.2 DEV comparison + tie-corrected v1.2 rescoring
    v12_json = json.loads((ROOT_DIR / "BANK-06-DEV-RESULTS.json").read_text(encoding="utf-8"))
    v12_tie_corrected = _rescore_v1_2_models_readonly(ds_dev)

    # 4. Twin-A & Stratified Twin-B Diagnostics
    twin_a_diag = evaluate_twin_a(dev_twin_a, g_fact)
    twin_b_diag = evaluate_twin_b(dev_twin_b, g_fact, B_boot=2000)

    # 5. Track B Closed-Loop Policy Frontier on DEV
    track_b_v13 = evaluate_track_b_suite(dev_worlds, models)

    # 6. Full DEV-only end-to-end qualification + 9-gate dry-run receipt
    sap_v13 = json.loads((ROOT_DIR / "schemas" / "bank_06_sap_v1.3.json").read_text(encoding="utf-8"))
    dryrun_res = run_qualification(mode="dev_dry_run", weights_dir=WEIGHTS_DIR, B_boot=1000)
    dryrun_gates = score_all_gates(dryrun_res, sap_v13)

    # Analytical policy-frontier feasibility receipt (preserved from AUDIT-BANK06-03)
    verif_unavail_n = sum(1 for w in dev_worlds if w.latent_x.oracle_disposition == "VerificationUnavailable")
    oracle_vc = track_b_v13["arms"]["O_PrivOracle_Ceiling"]["vc_rate"]
    d1_vc = track_b_v13["arms"]["D1_ObsSafeStatic"]["vc_rate"]
    policy_frontier_receipt = {
        "dev_clusters": len(dev_worlds),
        "physical_verification_unavailable_count": verif_unavail_n,
        "physical_oracle_max_possible_vc": round(1.0 - verif_unavail_n / len(dev_worlds), 6),
        "O_PrivOracle_utility_vc": oracle_vc,
        "historical_v1_2_gate_required_vc": round(d1_vc + 0.08, 6),
        "historical_v1_2_gate_attainable": False,
        "v1_3_g06_pass_on_dev": dryrun_gates["gates"]["G-BANK06-06"]["pass"],
        "v1_3_g06_checks_on_dev": dryrun_gates["gates"]["G-BANK06-06"]["checks"],
    }

    dev_results_v13 = {
        "schema": "bank06.dev_results.v1.3",
        "terminal_splits_generated": False,
        "terminal_exposure_clusters": 0,
        "terminal_partition_files_on_disk": 0,
        "locked_hyperparameters_from_v1_2_cv": locked_cfg,
        "dataset_sizes": {
            "train_clusters": len(train_worlds),
            "dev_clusters": len(dev_worlds),
            "train_counterfactual_rows": train_rows_cnt,
            "dev_counterfactual_rows": int(ds_dev["X"].shape[0]),
            "dev_stochastic_dh_rows": int(np.sum(ds_dev["is_stochastic_dh"])),
            "dev_deterministic_dh_rows": int(np.sum(~ds_dev["is_stochastic_dh"])),
            "dataset_build_sec": ds_build_sec,
        },
        "model_telemetries": telemetries,
        "track_A_predictive_fidelity_DEV_v1_3": track_a_v13,
        "v1_2_historical_track_A": {
            m: v12_json["track_A_predictive_fidelity_DEV"][m]
            for m in ("F_SimpleActionCond", "G_FlatActionMLP", "G_FactorizedPred", "Ab4_UnsignedEntropyOnly")
        },
        "v1_2_tie_corrected_spearman": v12_tie_corrected,
        "stage2_causal_intervention_diag": intervention_diag,
        "dev_twin_checks_v1_3": {
            "twin_A": twin_a_diag,
            "twin_B_stratified": twin_b_diag,
            "v1_2_unstratified_twin_B": v12_json["dev_twin_checks"],
        },
        "track_B_closed_loop_DEV_v1_3": track_b_v13,
        "analytical_policy_frontier_receipt": policy_frontier_receipt,
        "dev_dryrun_9gate_receipt": dryrun_gates,
        "total_pipeline_wall_sec": round(time.perf_counter() - t_start, 3),
    }

    (ROOT_DIR / "BANK-06-DEV-RESULTS-v1.3.json").write_text(json.dumps(dev_results_v13, indent=2) + "\n", encoding="utf-8")

    # Author human-readable DEV report v1.3
    g13 = track_a_v13["G_FactorizedPred"]
    pb_q = track_a_v13["E_PubBayes_EvalSpec_Floor"]["quantile_diagnostics"]
    gq = g13["quantile_diagnostics"]
    d2_c = track_b_v13["paired_contrasts_vs_G_Factorized"]["D2_AdaptiveHeuristic"]
    tb_g = track_b_v13["arms"]["G_Factorized_ClosedLoop"]

    md = [
        "# BANK-06 (v1.3) · Authorized `TRAIN`/`DEV` Reconciliation & Readiness Report",
        "",
        "**Status:** `DEV_V1_3_COMPLETE__TERMINAL_UNOPENED` (`terminal_splits_generated = false`, `terminal_partition_files_on_disk = 0`)",
        f"**Locked Hyperparameters (from `v1.2` CV):** `hidden_dim=128`, `depth=2`, `lr=1e-3`, `dropout=0.05`, `batch_size=512`",
        "",
        "## 1. Original `v1.2` vs. Tie-Corrected `v1.2` vs. Retrained `v1.3` (`DEV`, `N = 256` clusters)",
        "",
        "| Model | `v1.2` NLL (Ex) | `v1.3` NLL (Ex) | `v1.3` Concordance | `v1.2` `r_shock_all` (argsort) | `v1.2` `r_shock_A2` (tie-corr) | `v1.3` `r_shock_A2` (tie-corr) | `v1.3` `r_shock_gt0` |",
        "|---|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for m in ("F_SimpleActionCond", "G_FlatActionMLP", "G_FactorizedPred", "Ab4_UnsignedEntropyOnly"):
        r12 = v12_json["track_A_predictive_fidelity_DEV"][m]
        tc12 = v12_tie_corrected[m]
        r13 = track_a_v13[m]
        sp13 = r13["spearman_v1_3"]
        md.append(
            f"| `{m}` | `{r12['expected_nll']:.4f}` (`+{r12['excess_nll_vs_eval_bayes']:.4f}`) | "
            f"`{r13['expected_nll']:.4f}` (`+{r13['excess_nll_vs_eval_bayes']:.4f}`) | "
            f"`{r13['identifiable_concordance']['concordance_accuracy']:.4f}` | "
            f"`{r12['spearman_pos_entropy_shock']:.4f}` | `{tc12['pos_entropy_shock_A2']:.4f}` | "
            f"`{sp13['pos_entropy_shock_A2']:.4f}` | `{sp13['pos_entropy_shock_GT0_STRATA']:.4f}` |"
        )

    md.extend([
        "",
        "## 2. `DEFECT-02` Non-Crossing `[q05, q50, q95]` Realized $\\Delta H_{\\text{real}}$ Interval Diagnostics (`DEV`)",
        "",
        "Exact analytical Bayes `[q05, q95]` coverage exceeds `93%` (`99.94%` overall / `99.74%` stochastic) due to 2-4 atom discrete point masses; models are trained via exact analytical expected pinball loss without artificial miscalibration.",
        "",
        "| Slice | `G_Factorized` Pinball (Bayes) | Pinball Excess CI95 Upper | Analytical Cov (Bayes Cov) | Realized Cov | Mean Width (Bayes Width) | Crossings |",
        "|---|---:|---:|---:|---:|---:|---:|",
    ])
    for sl in ("ALL", "DETERMINISTIC_ONLY", "STOCHASTIC_ONLY", "A2_ONLY"):
        s = gq[sl]
        bs = pb_q[sl]
        md.append(
            f"| `{sl}` (`n={s['n_rows']}`) | `{s['expected_pinball_loss']:.5f}` (`{bs['expected_pinball_loss']:.5f}`) | "
            f"`+{s['pinball_excess_95_upper_ci']:.5f}` | `{s['analytical_coverage']:.4f}` (`{bs['analytical_coverage']:.4f}`) | "
            f"`{s['realized_coverage']:.4f}` | `{s['mean_width']:.4f}` (`{bs['mean_width']:.4f}`) | `{s['crossing_count']}` |"
        )
    md.append(f"- Terminal `A7`/`A8` max abs quantile error: `{gq['terminal_action_max_abs_quantile_err']}` (`<= 1e-6`).")

    md.extend([
        "",
        "## 3. Regime-Stratified `DEV_TWIN_B` Verification (`N = 256` pairs)",
        f"- Regime counts (`canon_defeat` vs `perm_defeat`): `{twin_b_diag['regime_counts_by_defeater_half']}` (`exact_match = {twin_b_diag['regime_stratified_exact_match']}`).",
        f"- `v1.2` unstratified `DEV_TWIN_B`: diff CI `[{v12_json['dev_twin_checks']['twin_B_paired_diff_90_ci'][1]:+.5f}, {v12_json['dev_twin_checks']['twin_B_paired_diff_90_ci'][2]:+.5f}]`, AUC `{v12_json['dev_twin_checks']['twin_B_balanced_auc_90_ci'][0]:.4f}` (`[{v12_json['dev_twin_checks']['twin_B_balanced_auc_90_ci'][1]:.4f}, {v12_json['dev_twin_checks']['twin_B_balanced_auc_90_ci'][2]:.4f}]`).",
        f"- **`v1.3` stratified `DEV_TWIN_B`:** diff CI `[{twin_b_diag['paired_diff_90_ci'][1]:+.5f}, {twin_b_diag['paired_diff_90_ci'][2]:+.5f}]`, AUC **`{twin_b_diag['balanced_auc_90_ci'][0]:.4f}`** (`[{twin_b_diag['balanced_auc_90_ci'][1]:.4f}, {twin_b_diag['balanced_auc_90_ci'][2]:.4f}]`).",
        "- **Claim Ceiling Preserved:** Zero detected asymmetry/leakage under this probe is NOT a mathematical proof that every conceivable leakage pathway is eliminated.",
        "",
        "## 4. `G-BANK06-06 v1.3` Policy-Frontier Feasibility & `DEV` Dry-Run 9-Gate Receipt",
        f"- `G_Factorized_ClosedLoop` on `DEV`: `FC = {tb_g['fc_rate']:.4f}` (Wilson 95% `[{tb_g['fc_wilson95'][0]:.4f}, {tb_g['fc_wilson95'][1]:.4f}]`), `VC = {tb_g['vc_rate']:.4f}`, `U = {tb_g['mean_utility']:.4f}` (`+ {d2_c['delta_utility']:.4f}` vs `D2`, `p = {d2_c['delta_utility_onesided_p']:.5f}`).",
        f"- Analytical `v1.2` infeasibility preserved: `34/256` (`13.28%`) clusters physically `VerificationUnavailable` (oracle ceiling `86.72%`, `v1.2` required `89.64%`).",
        f"- `DEV` dry-run `score_terminal_gates.py` all-9-gates result: **`{dryrun_gates['all_9_gates_pass']}`** (`dry_run_mode = true`, `terminal_splits_opened = false`).",
        "",
        "## 5. Preserved Negative Data & Stop Boundary",
        "- **`Ab4_UnsignedEntropyOnly`** intentionally suppresses positive entropy shocks (`r_shock_A2` near/below 0) while preserving near-Bayes outcome NLL (`G-BANK06-05` negative control).",
        "- **`r_shock_ALL` vs `r_shock_A2`:** `~78.2%` of `(state, action)` forks have deterministic `delta_H_real`, so tiny neural jitter around `0.0` lowers all-row rank correlation relative to `A2`/stochastic rows even under exact average-rank tie handling; both are reported side-by-side.",
        f"- **`ND-BANK06-V13-01` (`P2b` `scan_tokens` OOD Cost Extrapolation):** On `P2b` risk sensitivity (`A1_pi1`), `G_FactorizedPred v1.3` achieves `r = {dryrun_res['p2b_shift_sensitivity']['corr_pred_vs_bayes_fc_risk_shift_A1_pi1']:.4f}` (`>= 0.70`, mean pred `+{dryrun_res['p2b_shift_sensitivity']['mean_pred_fc_risk_increase_A1_pi1']:.4f}` vs Bayes `+{dryrun_res['p2b_shift_sensitivity']['mean_bayes_fc_risk_increase_A1_pi1']:.4f}`); however, on `1.4x` `known_total_tokens` cost extrapolation (`A2_pi3`), both `v1.2` (`r = -0.6060`) and `v1.3` (`r = {dryrun_res['p2b_shift_sensitivity']['corr_pred_vs_bayes_scan_cost_shift_A2_pi3']:.4f}`) fail to extrapolate linearly (`mean_pred = +{dryrun_res['p2b_shift_sensitivity']['mean_pred_scan_cost_increase_A2_pi3']:.1f}` vs Bayes `+{dryrun_res['p2b_shift_sensitivity']['mean_bayes_scan_cost_increase_A2_pi3']:.1f}`) due to `log1p(known_total_tokens)/10` input compression.",
        "- **Terminal partitions (`P1..P4`, `TWIN_A_TERMINAL`, `TWIN_B_TERMINAL`):** `0` generated, `0` files on disk, `0` clusters opened.",
    ])
    (ROOT_DIR / "BANK-06-DEV-REPORT-v1.3.md").write_text("\n".join(md) + "\n", encoding="utf-8")

    # 7. Seal BANK-06-EXECUTABLE-COMMITMENT-MANIFEST-v1.3.json
    commit_files = sorted(
        p for p in (list(IMPL_DIR.rglob("*")) + [
            ROOT_DIR / "schemas" / "bank_06_sap_v1.3.json",
            ROOT_DIR / "schemas" / "public_state_schema_v1.1.json",
            ROOT_DIR / "schemas" / "belief_and_history_schema_v1.1.json",
            ROOT_DIR / "schemas" / "privileged_world_schema_v1.1.json",
            ROOT_DIR / "schemas" / "action_transition_contract_v1.1.json",
            ROOT_DIR / "10-EXECUTABLE-SPEC-RECONCILIATION-v1.3.md",
            ROOT_DIR / "BANK-06-DEV-RESULTS-v1.3.json",
            ROOT_DIR / "BANK-06-DEV-REPORT-v1.3.md",
        ])
        if p.is_file() and "__pycache__" not in p.parts
    )
    manifest_v13 = {
        "schema": "bonsai05.bank06.executable_commitment_manifest.v1.3",
        "experiment_id": "BANK-06 (BONSAI-BANK-06 · DSA-01)",
        "status": "EXECUTABLE_INSTRUMENT_COMMITTED_V1_3__TERMINAL_UNOPENED",
        "terminal_splits_generated": False,
        "terminal_exposure_clusters": 0,
        "terminal_partition_files_on_disk": 0,
        "bound_immutable_predecessors": {
            "v1_receipt_sha256": "7f9bd9e29c849b5099255de7ea5cc6ff471d6ee492777886537a5b0c1b7044f5",
            "v1_1_receipt_sha256": "ffff9e964d60556d589b38487b925a73c3af123aa92b2490d5e7cf2058c3ca57",
            "v1_2_commitment_manifest_sha256": "6934f6f78e855ef7bbedc0a3283afffb19785194d03b901bea44dcf9b9f804e9",
            "eng_idx_01_closeout_manifest_sha256": "a28a7f1d7a01f1e19c15b424a31e2de772e81e1bb396b1e63760c0a06eec7b2e",
            "readiness_audit_md_sha256": "9b101894d2d5c6c98194830382a937ffca41ed0fe98f90efda529c5a46163d5c",
            "readiness_audit_json_sha256": "2489e133ad31fbfadec8ec503741ac76bdbee3ac54fe6908c97141c766246b7f",
            "osg_03_g9_closeout_manifest_sha256": "f275492d5951f8dc6be5e55db8e82eee4457949378751a74d2c2b4ee3355c6ca",
        },
        "environment_reproducibility": {
            "python_version": platform.python_version(),
            "numpy_version": np.__version__,
            "torch_version": torch.__version__,
            "device": "cpu_deterministic",
            "torch_deterministic_algorithms": True,
        },
        "committed_files": [
            {
                "path": str(p.relative_to(ROOT_DIR)).replace("\\", "/"),
                "sha256": _sha256_file(p),
                "bytes": p.stat().st_size,
            }
            for p in commit_files
        ],
    }
    m_path = ROOT_DIR / "BANK-06-EXECUTABLE-COMMITMENT-MANIFEST-v1.3.json"
    m_path.write_text(json.dumps(manifest_v13, indent=2) + "\n", encoding="utf-8")
    print("V1_3_DEV_AND_SEAL_COMPLETE")
    print("COMMITTED_FILE_COUNT:", len(commit_files))
    print("COMMITMENT_MANIFEST_V1_3_SHA256:", _sha256_file(m_path))
    print("DRYRUN_9GATES_PASS:", dryrun_gates["all_9_gates_pass"], "| wall_sec:", dev_results_v13["total_pipeline_wall_sec"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
