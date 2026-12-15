#!/usr/bin/env python3
"""C1 HOLD Closeout & Forensic Leverage-vs-Retraining Decomposition.

Decomposes the FoldWeighted-126 vs. Balanced-124 utility difference between
Arm_H_BANK_SeqStageAB and Arm_D_RecMargin into:
  (1) Direct observation leverage of the 2 single-fold DEV donor hosts
      (evaluating the exact un-retrained 126-unit OOF policies on the 124 balanced units), and
  (2) Policy-retraining shift caused by excluding those 2 influential donor observations
      from nested training/threshold optimization.

Writes:
  - D:\\kammi-preservation\\bank-forge-jev-c1-readiness-v01\\c1-hold-closeout-v01.json
  - D:\\kammi-preservation\\bank-forge-jev-c1-readiness-v01\\Register-C1ReadinessHold-v01.ps1
"""
from __future__ import annotations

import json
import sys
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

import numpy as np

THIS_DIR = Path(__file__).resolve().parent
if str(THIS_DIR) not in sys.path:
    sys.path.insert(0, str(THIS_DIR))

import c1_confirmatory_scorer_v01 as scorer  # noqa: E402
import run_bank07_p0_track2_atlas_v01 as p0  # noqa: E402
import run_c1_readiness_and_freeze_v01 as rdy  # noqa: E402

READINESS_DIR = rdy.READINESS_DIR
ADDENDUM_PATH = p0.OUT_DIR / "bank-07-p0-verification-addendum-v01.json"
CLOSEOUT_JSON_PATH = READINESS_DIR / "c1-hold-closeout-v01.json"
REG_PS1_PATH = READINESS_DIR / "Register-C1ReadinessHold-v01.ps1"


def main() -> int:
    tbl = json.loads(p0.CANONICAL_TABLE_PATH.read_text(encoding="utf-8"))
    feature_stages = tbl["feature_stages"]
    cols_a = [c for c, st in feature_stages.items() if st == "PRE_COMPILE" and c != "pre_headroom_z"]
    cols_b = [c for c, st in feature_stages.items() if st in ("PRE_COMPILE", "POST_COMPILE_PRE_EVAL") and c != "pre_headroom_z"]

    harm = json.loads(rdy.HARMONIZED_TABLE_PATH.read_text(encoding="utf-8"))
    power_doc = json.loads(rdy.POWER_RECON_PATH.read_text(encoding="utf-8"))
    fi_doc = json.loads((READINESS_DIR / "c1-failure-injection-report-v01.json").read_text(encoding="utf-8"))
    assert fi_doc["all_11_passed"] is True

    rows_by_action_126 = harm["rows_by_action"]
    units_126 = [(r["fold"], r["recipient_host"]) for r in rows_by_action_126["Dose-0.50"]]
    single_hosts = set(harm["single_fold_dev_donor_hosts"])
    idx_124 = [i for i, (_f, h) in enumerate(units_126) if h not in single_hosts]
    idx_2 = [i for i, (_f, h) in enumerate(units_126) if h in single_hosts]
    assert len(units_126) == 126 and len(idx_124) == 124 and len(idx_2) == 2

    by_wc_acts_126, _by_wc_prb_126 = rdy.run_strict_oof_space3(
        units_126, rows_by_action_126, cols_a, cols_b, k_folds=8, wc_list=(5.0, 2.0)
    )

    forensic = {}
    for wc, wck in ((5.0, "wc_over_wg_5"), (2.0, "wc_over_wg_2")):
        acts_126 = by_wc_acts_126[wck]
        u_h_126 = np.array(
            [0.0 if acts_126["Arm_H_BANK_SeqStageAB"][i] == "Abstain" else scorer.compute_action_utility(rows_by_action_126[acts_126["Arm_H_BANK_SeqStageAB"][i]][i], wc=wc)["U"] for i in range(126)],
            dtype=np.float64,
        )
        u_d_126 = np.array(
            [0.0 if acts_126["Arm_D_RecMargin"][i] == "Abstain" else scorer.compute_action_utility(rows_by_action_126[acts_126["Arm_D_RecMargin"][i]][i], wc=wc)["U"] for i in range(126)],
            dtype=np.float64,
        )

        # Verify exact agreement with stored readiness power report
        fw_arms = power_doc["reconciliation_and_power"]["populations"]["FoldWeighted_64_Hosts_126_Units"][wck]["arms"]
        bal_arms = power_doc["reconciliation_and_power"]["populations"]["Balanced_62_TwoFold_Hosts_124_Units"][wck]["arms"]
        assert abs(float(np.mean(u_h_126)) - fw_arms["Arm_H_BANK_SeqStageAB"]["mean_utility"]) < 1e-5
        assert abs(float(np.mean(u_d_126)) - fw_arms["Arm_D_RecMargin"]["mean_utility"]) < 1e-5

        du_126 = float(np.mean(u_h_126 - u_d_126))
        du_124_same_policy = float(np.mean((u_h_126 - u_d_126)[idx_124]))
        u_h_124_same = float(np.mean(u_h_126[idx_124]))
        u_d_124_same = float(np.mean(u_d_126[idx_124]))
        du_124_retrained = float(bal_arms["Arm_H_BANK_SeqStageAB"]["mean_utility"] - bal_arms["Arm_D_RecMargin"]["mean_utility"])

        direct_leverage_shift = du_124_same_policy - du_126
        policy_retraining_shift = du_124_retrained - du_124_same_policy
        assert abs((du_126 + direct_leverage_shift + policy_retraining_shift) - du_124_retrained) < 1e-12

        donor_rows = []
        for i in idx_2:
            fld, host = units_126[i]
            donor_rows.append(
                {
                    "fold": fld,
                    "recipient_host": host,
                    "rec_S_norm_src": round(float(rows_by_action_126["Dose-0.50"][i]["features"]["rec_S_norm_src"]), 6),
                    "Arm_H_action": acts_126["Arm_H_BANK_SeqStageAB"][i],
                    "Arm_H_U": round(float(u_h_126[i]), 6),
                    "Arm_D_action": acts_126["Arm_D_RecMargin"][i],
                    "Arm_D_U": round(float(u_d_126[i]), 6),
                    "unit_delta_U": round(float(u_h_126[i] - u_d_126[i]), 6),
                }
            )

        forensic[wck] = {
            "dU_FoldWeighted_126": round(du_126, 6),
            "same_126_policy_evaluated_on_124_units": {
                "Arm_H_mean_U": round(u_h_124_same, 6),
                "Arm_D_mean_U": round(u_d_124_same, 6),
                "dU_124_same_policy": round(du_124_same_policy, 6),
            },
            "retrained_on_124_units": {
                "Arm_H_mean_U": bal_arms["Arm_H_BANK_SeqStageAB"]["mean_utility"],
                "Arm_D_mean_U": bal_arms["Arm_D_RecMargin"]["mean_utility"],
                "dU_124_retrained": round(du_124_retrained, 6),
            },
            "decomposition": {
                "direct_observation_leverage_shift": round(direct_leverage_shift, 6),
                "policy_retraining_shift": round(policy_retraining_shift, 6),
                "total_shift_126_to_124_retrained": round(du_124_retrained - du_126, 6),
            },
            "two_single_fold_donor_units": donor_rows,
        }

    closeout = {
        "schema": "forge.bank_forge_jev_c1.hold_closeout.v1",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "disposition_tags": [
            "DUAL_SCIENTIST_OPTION_2_CONCURRENCE",
            "C1_ENGINEERING_READINESS_ACCEPTED",
            "C1_RUNG2_STATISTICAL_PRE_GATE_FAIL",
            "ALL_128_CONFIRMATORY_HISTORIES_PRESERVED",
        ],
        "custody_boundary": {
            "held_out_128_opened": False,
            "r3_eval_panel_opened": False,
            "retired_ff_lfm3_terminal_opened": False,
            "confirmatory_execution_authorized": False,
        },
        "forensic_leverage_vs_retraining_decomposition": forensic,
        "candidate_hypothesis": {
            "id": "H-SUSC-01",
            "statement": "The useful complexity of an intervention predictor depends on the functional complexity of the intervention regime; a strong 1D normalized-margin comparator on JEV Space-3 does not establish a universal dimensionality law for computational susceptibility.",
            "status": "PROPOSED_CANDIDATE_HYPOTHESIS",
        },
        "preserved_artifact_hashes": {
            "bank_07_p0_atlas_sha256": scorer.sha256_file(p0.ATLAS_RESULTS_PATH),
            "bank_07_p0_addendum_sha256": scorer.sha256_file(ADDENDUM_PATH),
            "c1_harmonized_dev_table_sha256": scorer.sha256_file(rdy.HARMONIZED_TABLE_PATH),
            "c1_power_reconciliation_sha256": scorer.sha256_file(rdy.POWER_RECON_PATH),
            "frozen_c1_policy_bundle_json_sha256": scorer.sha256_file(rdy.FROZEN_BUNDLE_JSON_PATH),
            "frozen_c1_policy_bundle_pt_sha256": scorer.sha256_file(rdy.FROZEN_BUNDLE_PT_PATH),
            "c1_confirmatory_scorecard_sha256": scorer.sha256_file(rdy.SCORECARD_PATH),
            "c1_failure_injection_report_sha256": scorer.sha256_file(READINESS_DIR / "c1-failure-injection-report-v01.json"),
        },
    }
    CLOSEOUT_JSON_PATH.write_text(json.dumps(closeout, indent=2) + "\n", encoding="utf-8")

    addendum_sha = scorer.sha256_file(ADDENDUM_PATH)
    closeout_sha = scorer.sha256_file(CLOSEOUT_JSON_PATH)
    scorecard_sha = scorer.sha256_file(rdy.SCORECARD_PATH)
    bundle_sha = scorer.sha256_file(rdy.FROZEN_BUNDLE_JSON_PATH)

    ps1 = f'''#Requires -Version 5.1
#Requires -RunAsAdministrator
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or -not [Environment]::Is64BitProcess) {{
    throw 'Run Register-C1ReadinessHold-v01.ps1 from 64-bit Administrator Windows PowerShell 5.1.'
}}

$V3Endpoint = 'http://127.0.0.1:4193/mcp'
$V3Health = 'http://127.0.0.1:4193/health'
$V3TokenFile = 'C:\\ProgramData\\KammiV3\\server\\tokens.json'
$ReceiptPath = 'D:\\kammi-preservation\\bank-forge-jev-c1-readiness-v01\\v3-c1-hold-receipt-v01.json'

function Invoke-V3McpRaw {{
    param([string]$Token, [int]$Id, [string]$Method, $Params)
    $payload = ([ordered]@{{ jsonrpc = '2.0'; id = $Id; method = $Method; params = $Params }} | ConvertTo-Json -Depth 16 -Compress)
    $resp = Invoke-WebRequest -UseBasicParsing -Uri $V3Endpoint -Method Post -ContentType 'application/json' `
        -Headers @{{ Accept = 'application/json, text/event-stream'; Authorization = "Bearer $Token" }} -Body $payload -TimeoutSec 20
    $json = [string]$resp.Content | ConvertFrom-Json -ErrorAction Stop
    if ($null -ne $json.PSObject.Properties['error'] -and $null -ne $json.error) {{ throw "MCP error $($json.error.code): $($json.error.message)" }}
    if ($null -ne $json.result -and $null -ne $json.result.PSObject.Properties['isError'] -and $json.result.isError) {{ throw "MCP tool error: $($resp.Content)" }}
    return $json.result
}}

$health = Invoke-RestMethod -Uri $V3Health -TimeoutSec 5
if ($health.status -cne 'ok') {{ throw 'Kammi V3 daemon on 127.0.0.1:4193 is not healthy.' }}
$tokens = Get-Content -Raw -LiteralPath $V3TokenFile | ConvertFrom-Json
$custodyToken = [string]$tokens.custody_token
$rpcId = 1

$null = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'initialize' -Params @{{
    protocolVersion = '2025-03-26'; capabilities = @{{}}; clientInfo = @{{ name = 'c1-readiness-hold-register'; version = '1.0' }}
}}

# 1. BANK-07-P0 8-Point Verification Addendum Receipt
$nAddendum = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{{
    name = 'graph_upsert_node'
    arguments = @{{
        namespace = 'research'; id = 'audit-bank-07-p0-verification-addendum-v01'; kind = 'receipt'; authority_status = 'verified'
        title = 'BANK-07-P0 8-Point Verification Addendum (Append-Only Audit)'
        summary = 'Closed all 8 Scientist 1+2 audits: LFM3 true-48 filter, macro-AUROC+CIs, uncertainty/PI calibration critique, BBT-M01 two-role assert, nested CV + D2/D3 rec_S_norm_src schema catch, missingness-only comparator, disaggregated targets, and live V3 receipt.'
        tags = @('bank-07-p0', 'verification-addendum', 'audit', 'dev-only')
        evidence_sha256 = '{addendum_sha}'
        source_uri = 'D:\\kammi-preservation\\ctg-01-bank-07-p0-v01\\bank-07-p0-verification-addendum-v01.json'
        metadata = @{{ nested_doubly_unseen_stage_b_macro_auroc = 0.8790; values_only_stage_b_macro_auroc = 0.8783; held_out_128_opened = $false }}
    }}
}}

# 2. BANK-FORGE-JEV-C1 Readiness & Dual-Scientist HOLD Disposition
$nC1Hold = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{{
    name = 'graph_upsert_node'
    arguments = @{{
        namespace = 'research'; id = 'bank-forge-jev-c1-readiness-hold-v01'; kind = 'experiment'; authority_status = 'verified'
        title = 'BANK-FORGE-JEV-C1 Readiness Package & Dual-Scientist HOLD Disposition'
        summary = 'DUAL_SCIENTIST_OPTION_2_CONCURRENCE: engineering readiness accepted (11/11 failure-injection pass, <1e-15 estimand reconciliation, honest expenditure), Rung 2 statistical pre-gate FAIL on balanced 62-host power (0.153 vs 0.80); all 128 confirmatory JEV histories preserved sealed.'
        tags = @('bank-forge-jev-c1', 'readiness', 'hold', 'rung2-power-fail', '128-sealed-preserved')
        evidence_sha256 = '{closeout_sha}'
        source_uri = 'D:\\kammi-preservation\\bank-forge-jev-c1-readiness-v01\\c1-hold-closeout-v01.json'
        metadata = @{{
            status = 'C1_RUNG2_STATISTICAL_PRE_GATE_FAIL'
            engineering_readiness = 'C1_ENGINEERING_READINESS_ACCEPTED'
            failure_injection_passed = '11/11'
            held_out_128_opened = $false
            frozen_bundle_sha256 = '{bundle_sha}'
            scorecard_sha256 = '{scorecard_sha}'
            balanced_62_power_n128_arm_h_vs_d_wc5 = 0.153
            foldweighted_64_power_n128_arm_h_vs_d_wc5_shrink85 = 0.704
        }}
    }}
}}

# 3. Proposed Candidate Hypothesis: Regime-Dependent Predictor Complexity
$nHyp = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{{
    name = 'graph_upsert_node'
    arguments = @{{
        namespace = 'research'; id = 'hypothesis-computational-susceptibility-complexity-v01'; kind = 'hypothesis'; authority_status = 'proposed'
        title = 'H-SUSC-01: Intervention Predictor Complexity Scales with Regime Complexity'
        summary = 'Candidate principle from JEV Space-3 vs Arm D: useful predictor complexity depends on the functional complexity of the intervention regime; a strong 1D normalized-margin comparator on JEV does not establish a universal dimensionality law.'
        tags = @('hypothesis', 'computational-susceptibility', 'bank-v5', 'fas-s12')
        evidence_sha256 = '{closeout_sha}'
        source_uri = 'D:\\kammi-preservation\\bank-forge-jev-c1-readiness-v01\\c1-hold-closeout-v01.json'
        metadata = @{{ hypothesis_id = 'H-SUSC-01'; status = 'PROPOSED_CANDIDATE_HYPOTHESIS' }}
    }}
}}

$ckpt = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{{
    name = 'graph_checkpoint'
    arguments = @{{}}
}}

$receipt = [ordered]@{{
    schema = 'forge.bank_forge_jev_c1.v3_hold_receipt.v1'
    status = 'C1_READINESS_HOLD_REGISTERED_IN_KAMMI_V3'
    observed_utc = [DateTime]::UtcNow.ToString('o')
    checkpointed = [bool]$ckpt.structuredContent.checkpointed
    nodes = @(
        [string]$nAddendum.structuredContent.key,
        [string]$nC1Hold.structuredContent.key,
        [string]$nHyp.structuredContent.key
    )
}}
[IO.File]::WriteAllText($ReceiptPath, ($receipt | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
Write-Output ('REGISTERED_C1_HOLD_OK receipt=' + $ReceiptPath)
'''
    REG_PS1_PATH.write_text(ps1, encoding="utf-8")
    print("[C1-CLOSEOUT] Wrote:", CLOSEOUT_JSON_PATH, "and", REG_PS1_PATH, flush=True)
    for wck in ("wc_over_wg_5", "wc_over_wg_2"):
        f = forensic[wck]
        print(f"  FORENSIC {wck}: dU_126={f['dU_FoldWeighted_126']:+.4f} -> dU_124_same_policy={f['same_126_policy_evaluated_on_124_units']['dU_124_same_policy']:+.4f} (direct_lev={f['decomposition']['direct_observation_leverage_shift']:+.4f}) -> dU_124_retrained={f['retrained_on_124_units']['dU_124_retrained']:+.4f} (retrain_shift={f['decomposition']['policy_retraining_shift']:+.4f})")
        for dr in f["two_single_fold_donor_units"]:
            print(f"    donor_unit {dr['fold']} {dr['recipient_host']}: ArmH={dr['Arm_H_action']}({dr['Arm_H_U']:+.4f}) vs ArmD={dr['Arm_D_action']}({dr['Arm_D_U']:+.4f}) dU={dr['unit_delta_U']:+.4f}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
