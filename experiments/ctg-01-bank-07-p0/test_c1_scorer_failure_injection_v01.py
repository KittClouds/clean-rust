#!/usr/bin/env python3
"""11-Case Deliberate Failure-Injection & Guard Suite for C1 Confirmatory Scorer."""
from __future__ import annotations

import copy
import json
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path

import numpy as np

THIS_DIR = Path(__file__).resolve().parent
if str(THIS_DIR) not in sys.path:
    sys.path.insert(0, str(THIS_DIR))

import c1_confirmatory_scorer_v01 as scorer  # noqa: E402

READINESS_DIR = Path(r"D:\kammi-preservation\bank-forge-jev-c1-readiness-v01")
SCORECARD_PATH = READINESS_DIR / "c1-confirmatory-scorecard-v01.json"
BUNDLE_JSON_PATH = READINESS_DIR / "frozen-c1-policy-bundle-v01.json"
BUNDLE_PT_PATH = READINESS_DIR / "frozen-c1-policy-bundle-v01.pt"
REPORT_OUT_PATH = READINESS_DIR / "c1-failure-injection-report-v01.json"


def build_synthetic_128_cohort(seed: int = 42, zero_nll_cat: bool = True) -> tuple[dict, dict, dict, dict]:
    """Builds a clean balanced 128-host (256-unit) synthetic cohort matching JEV Space-3 structure."""
    rng = np.random.default_rng(seed)
    hosts = [f"synth_conf_host_{i:03d}" for i in range(128)]
    folds = ["FoldA_exp_resp_to_sal_vib", "FoldB_sal_vib_to_exp_resp"]
    recs_050, recs_100 = [], []
    acts_b, acts_b2, acts_d, acts_h = [], [], [], []
    prb_h = []

    for h in hosts:
        margin_raw = float(rng.normal(0.0, 1.0))
        latent_suscept = float(0.6 * margin_raw + 0.8 * rng.normal(0.0, 1.0))
        for fld in folds:
            cat050 = 1 if latent_suscept > 0.9 else 0
            cat100 = 1 if latent_suscept > 0.65 else 0
            dsn050 = float(0.11 - 0.19 * cat050 + 0.02 * rng.normal())
            dsn100 = float(0.19 - 0.27 * cat100 + 0.02 * rng.normal())
            dnll050 = float(-0.002 + (0.0 if zero_nll_cat else (0.06 if cat050 else 0.0)))
            dnll100 = float(-0.0025 + (0.0 if zero_nll_cat else (0.07 if cat100 else 0.0)))
            dacc050 = float(0.02 - 0.03 * cat050)
            dacc100 = float(0.015 - 0.03 * cat100)
            sfn = 0.0

            recs_050.append({
                "fold": fld, "recipient_host": h,
                "features": {"rec_S_norm_src": margin_raw, "src_fit_gain_norm": 0.08, "src_fit_nll_delta": sfn},
                "targets": {"target_delta_norm_margin": dsn050, "target_delta_nll": dnll050, "target_delta_decision_acc": dacc050,
                            "target_cat_Sn": cat050, "target_cat_nll": int(dnll050 > 0.05), "target_cat_Sn_or_nll": int(cat050 or dnll050 > 0.05)},
            })
            recs_100.append({
                "fold": fld, "recipient_host": h,
                "features": {"rec_S_norm_src": margin_raw, "src_fit_gain_norm": 0.10, "src_fit_nll_delta": sfn},
                "targets": {"target_delta_norm_margin": dsn100, "target_delta_nll": dnll100, "target_delta_decision_acc": dacc100,
                            "target_cat_Sn": cat100, "target_cat_nll": int(dnll100 > 0.05), "target_cat_Sn_or_nll": int(cat100 or dnll100 > 0.05)},
            })
            acts_b.append("Dose-0.50")
            acts_b2.append("Dose-1.00")
            acts_d.append("Abstain" if margin_raw > 0.65 else ("Dose-0.50" if margin_raw > 0.1 else "Dose-1.00"))
            acts_h.append("Abstain" if latent_suscept > 0.72 else ("Dose-0.50" if latent_suscept > 0.45 else "Dose-1.00"))
            prb_h.append(0.35 <= latent_suscept <= 0.90)

    records_by_action = {"Dose-0.50": recs_050, "Dose-1.00": recs_100}
    arm_actions = {
        "Arm_A_NoOp": ["Abstain"] * len(recs_050),
        "Arm_B_Always_D050": acts_b,
        "Arm_B2_Always_D100": acts_b2,
        "Arm_D_RecMargin": acts_d,
        "Arm_H_BANK_SeqStageAB": acts_h,
    }
    arm_probed = {"Arm_H_BANK_SeqStageAB": prb_h}
    arm_costs = {"Arm_H_BANK_SeqStageAB": {"total_ms_per_host": 190.0}}
    return records_by_action, arm_actions, arm_probed, arm_costs


def main() -> int:
    scorecard = json.loads(SCORECARD_PATH.read_text(encoding="utf-8"))
    results = []

    def run_case(cid: str, recs, acts, prb, costs, expect_fn, train_hosts=None, bundle_p=BUNDLE_JSON_PATH, bundle_pt=BUNDLE_PT_PATH, auroc_cand=None):
        try:
            rep = scorer.score_confirmatory_cohort(
                recs, acts, prb, costs, scorecard, bundle_p, bundle_pt_path=bundle_pt,
                train_hosts=train_hosts, weight_mode="balanced_twofold", n_boot=600, cat_nll_auroc_candidate=auroc_cand,
            )
            ok, detail = expect_fn(rep, None)
        except Exception as exc:
            ok, detail = expect_fn(None, exc)
        assert ok, f"Failure-injection check {cid} failed: {detail}"
        results.append({"case_id": cid, "passed": ok, "detail": detail})
        print(f"[FAIL-INJ] {cid:36s} -> PASS ({detail})", flush=True)

    # 11. Pass control first
    base_recs, base_acts, base_prb, base_costs = build_synthetic_128_cohort(seed=42, zero_nll_cat=True)
    run_case(
        "PASS_CONTROL_SYNTHETIC",
        base_recs, base_acts, base_prb, base_costs,
        lambda rep, e: (
            e is None and rep["regimes"]["primary_wc5"]["adjudication"]["rung2_vs_ArmD_RecMargin_conditional"]["rung2_pass"] is True,
            f"R1={rep['regimes']['primary_wc5']['adjudication']['rung1_vs_Always_and_DoseMatchedRandom']['rung1_pass']} R2={rep['regimes']['primary_wc5']['adjudication']['rung2_vs_ArmD_RecMargin_conditional']['rung2_pass']}",
        ),
    )

    # 1. Low coverage (< 0.50)
    r, a, p, c = copy.deepcopy(base_recs), copy.deepcopy(base_acts), copy.deepcopy(base_prb), copy.deepcopy(base_costs)
    for i in range(160):
        a["Arm_H_BANK_SeqStageAB"][i] = "Abstain"
    run_case(
        "FAIL_INJ_01_LOW_COVERAGE", r, a, p, c,
        lambda rep, e: (
            e is None and rep["regimes"]["primary_wc5"]["adjudication"]["guardrails"]["min_coverage_pass"] is False and rep["regimes"]["primary_wc5"]["adjudication"]["rung1_vs_Always_and_DoseMatchedRandom"]["rung1_pass"] is False,
            f"cov={rep['regimes']['primary_wc5']['arms']['Arm_H_BANK_SeqStageAB']['coverage']}",
        ),
    )

    # 2. Catastrophe not reduced vs Arm B
    r, a, p, c = copy.deepcopy(base_recs), copy.deepcopy(base_acts), copy.deepcopy(base_prb), copy.deepcopy(base_costs)
    for row050, row100 in zip(r["Dose-0.50"], r["Dose-1.00"]):
        row050["targets"]["target_cat_Sn"] = 0
        row050["targets"]["target_cat_Sn_or_nll"] = 0
        row100["targets"]["target_cat_Sn"] = 1
        row100["targets"]["target_cat_Sn_or_nll"] = 1
    run_case(
        "FAIL_INJ_02_CAT_NOT_REDUCED", r, a, p, c,
        lambda rep, e: (
            e is None and rep["regimes"]["primary_wc5"]["adjudication"]["guardrails"]["strict_cat_Sn_reduction_vs_ArmB_pass"] is False and rep["regimes"]["primary_wc5"]["adjudication"]["rung1_vs_Always_and_DoseMatchedRandom"]["rung1_pass"] is False,
            f"catH={rep['regimes']['primary_wc5']['arms']['Arm_H_BANK_SeqStageAB']['cat_Sn_rate_cohort']} vs catB={rep['regimes']['primary_wc5']['arms']['Arm_B_Always_D050']['cat_Sn_rate_cohort']}",
        ),
    )

    # 3. Negative net gain (mean_dSn <= 0)
    r, a, p, c = copy.deepcopy(base_recs), copy.deepcopy(base_acts), copy.deepcopy(base_prb), copy.deepcopy(base_costs)
    for row050, row100 in zip(r["Dose-0.50"], r["Dose-1.00"]):
        row050["targets"]["target_delta_norm_margin"] = -0.02
        row100["targets"]["target_delta_norm_margin"] = -0.02
    run_case(
        "FAIL_INJ_03_NEG_GAIN", r, a, p, c,
        lambda rep, e: (
            e is None and rep["regimes"]["primary_wc5"]["adjudication"]["guardrails"]["positive_mean_dSn_pass"] is False and rep["regimes"]["primary_wc5"]["adjudication"]["rung1_vs_Always_and_DoseMatchedRandom"]["rung1_pass"] is False,
            f"mean_dSn={rep['regimes']['primary_wc5']['arms']['Arm_H_BANK_SeqStageAB']['mean_dSn']}",
        ),
    )

    # 4. NLL regression (mean_dNLL > 0)
    r, a, p, c = copy.deepcopy(base_recs), copy.deepcopy(base_acts), copy.deepcopy(base_prb), copy.deepcopy(base_costs)
    for row050, row100 in zip(r["Dose-0.50"], r["Dose-1.00"]):
        row050["targets"]["target_delta_nll"] = 0.015
        row100["targets"]["target_delta_nll"] = 0.015
    run_case(
        "FAIL_INJ_04_NLL_REGRESSION", r, a, p, c,
        lambda rep, e: (
            e is None and rep["regimes"]["primary_wc5"]["adjudication"]["guardrails"]["nonregressive_mean_dNLL_pass"] is False and rep["regimes"]["primary_wc5"]["adjudication"]["rung1_vs_Always_and_DoseMatchedRandom"]["rung1_pass"] is False,
            f"mean_dNLL={rep['regimes']['primary_wc5']['arms']['Arm_H_BANK_SeqStageAB']['mean_dNLL']}",
        ),
    )

    # 5. Decision accuracy regression (mean_dAcc < -1.0 pp)
    r, a, p, c = copy.deepcopy(base_recs), copy.deepcopy(base_acts), copy.deepcopy(base_prb), copy.deepcopy(base_costs)
    for row050, row100 in zip(r["Dose-0.50"], r["Dose-1.00"]):
        row050["targets"]["target_delta_decision_acc"] = -0.03
        row100["targets"]["target_delta_decision_acc"] = -0.03
    run_case(
        "FAIL_INJ_05_ACC_REGRESSION", r, a, p, c,
        lambda rep, e: (
            e is None and rep["regimes"]["primary_wc5"]["adjudication"]["guardrails"]["bounded_mean_dAcc_pass"] is False and rep["regimes"]["primary_wc5"]["adjudication"]["rung1_vs_Always_and_DoseMatchedRandom"]["rung1_pass"] is False,
            f"mean_dAcc_pp={rep['regimes']['primary_wc5']['arms']['Arm_H_BANK_SeqStageAB']['mean_dAcc_pp']}",
        ),
    )

    # 6. Rung 1 utility failure (Arm H no better than Arm B / Arm C)
    r, a, p, c = copy.deepcopy(base_recs), copy.deepcopy(base_acts), copy.deepcopy(base_prb), copy.deepcopy(base_costs)
    a["Arm_H_BANK_SeqStageAB"] = list(a["Arm_B_Always_D050"])
    run_case(
        "FAIL_INJ_06_RUNG1_UTILITY_FAIL", r, a, p, c,
        lambda rep, e: (
            e is None and rep["regimes"]["primary_wc5"]["adjudication"]["rung1_vs_Always_and_DoseMatchedRandom"]["rung1_pass"] is False,
            f"vs_B_dU={rep['regimes']['primary_wc5']['paired_vs_primary']['Arm_B_Always_D050']['mean_delta_u']}",
        ),
    )

    # 7. Rung 2 Arm D failure while Rung 1 passes
    r, a, p, c = copy.deepcopy(base_recs), copy.deepcopy(base_acts), copy.deepcopy(base_prb), copy.deepcopy(base_costs)
    a["Arm_D_RecMargin"] = list(a["Arm_H_BANK_SeqStageAB"])
    run_case(
        "FAIL_INJ_07_RUNG2_ARM_D_FAIL", r, a, p, c,
        lambda rep, e: (
            e is None and rep["regimes"]["primary_wc5"]["adjudication"]["rung1_vs_Always_and_DoseMatchedRandom"]["rung1_pass"] is True and rep["regimes"]["primary_wc5"]["adjudication"]["rung2_vs_ArmD_RecMargin_conditional"]["rung2_pass"] is False,
            f"R1=True R2=False (vs_D_dU={rep['regimes']['primary_wc5']['paired_vs_primary']['Arm_D_RecMargin']['mean_delta_u']})",
        ),
    )

    # 8. Opposite-fold host leakage guard
    r, a, p, c = copy.deepcopy(base_recs), copy.deepcopy(base_acts), copy.deepcopy(base_prb), copy.deepcopy(base_costs)
    run_case(
        "FAIL_INJ_08_OPPOSITE_FOLD_LEAK", r, a, p, c,
        lambda rep, e: (isinstance(e, scorer.OppositeFoldLeakageError), str(e)),
        train_hosts={"synth_conf_host_007"},
    )

    # 9. Zero-positive NLL-catastrophe guard
    r, a, p, c = copy.deepcopy(base_recs), copy.deepcopy(base_acts), copy.deepcopy(base_prb), copy.deepcopy(base_costs)
    run_case(
        "FAIL_INJ_09_ZERO_POS_NLL_GUARD", r, a, p, c,
        lambda rep, e: (
            e is None and rep["nll_catastrophe_guard"]["n_pos_cat_nll_events"] == 0 and rep["nll_catastrophe_guard"]["cat_nll_auroc"] is None and rep["nll_catastrophe_guard"]["nll_catastrophe_discrimination_claim_permitted"] is False,
            "n_pos_cat_nll=0 -> cat_nll_auroc=None, claim_permitted=False",
        ),
        auroc_cand=0.95,
    )

    # 10. Frozen bundle SHA-256 tamper rejection
    with tempfile.TemporaryDirectory() as td:
        tampered = Path(td) / "tampered-bundle.json"
        raw_bytes = BUNDLE_JSON_PATH.read_bytes()
        tampered.write_bytes(raw_bytes + b" ")
        run_case(
            "FAIL_INJ_10_BUNDLE_HASH_TAMPER", base_recs, base_acts, base_prb, base_costs,
            lambda rep, e: (isinstance(e, scorer.CustodyTamperError), str(e)),
            bundle_p=tampered,
        )

    assert len(results) == 11 and all(x["passed"] for x in results)
    report = {
        "schema": "forge.bank_forge_jev_c1.failure_injection_report.v1",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "total_cases": len(results),
        "passed_cases": sum(1 for x in results if x["passed"]),
        "all_11_passed": True,
        "cases": results,
    }
    REPORT_OUT_PATH.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"[FAIL-INJ] 11/11 PASSED -> {REPORT_OUT_PATH}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
