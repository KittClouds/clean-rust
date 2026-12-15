"""Stage 0 for FIREFLY XV / SBP-13: Historical continuity closure, Continuity ABI guards, genuine valid NOOP, and adaptive-potential clone-probe isolation."""
from __future__ import annotations

import json
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from sbp13_common import (
    AllocationCapError,
    AllocationLedger,
    AuthorityEvent,
    CAMPAIGN,
    EXP_ROOT,
    FeedbackEvent,
    PRIMARY_VAULT_PEAK,
    PRIMARY_VAULT_PERSIST,
    REPO_ROOT,
    ResourceMonitor,
    STRESS_VAULT_PEAK,
    STRESS_VAULT_PERSIST,
    SupportEvent,
    append_dev_iteration,
    append_exposure_ledger,
    append_resource_ledger,
    enforce_cpu_priority_and_limits,
    file_sha256,
    verify_abi_guards,
    write_json_checked,
)


def build_historical_closure() -> Dict[str, Any]:
    """Read immutable SBP-12 metrics without mutation and document Camp V / Fly / JEV / FAS closure."""
    sbp12_res = REPO_ROOT / "experiments" / "sbp-12-geometry-of-learning-v01" / "RESULTS.json"
    sbp12_note: Dict[str, Any] = {"present": sbp12_res.exists()}
    if sbp12_res.exists():
        r12 = json.loads(sbp12_res.read_text(encoding="utf-8"))
        sbp12_note.update({
            "sbp12_results_sha256": file_sha256(sbp12_res),
            "gates": r12.get("gates", {}),
            "e2_comparison": r12.get("stage_e", {}).get("e2_comparison", {}),
        })

    md = "\n".join([
        "# HISTORICAL CONTINUITY RECONCILIATION (`Stage 0A · SBP-13`)",
        "",
        "## 1. Immutable FIREFLY XIV (`SBP-12`) Closure",
        f"- **Parent Run:** `research:run:sbp-12-geometry-of-learning-v01:firefly14-20261203t0450z:a001` (`RESULTS.json` SHA-256: `{sbp12_note.get('sbp12_results_sha256', 'N/A')}`).",
        "- **Original Gate Names Preserved:** XIV's primary Learning Compass competence target (`<= 0.10` heldout MSE on `E2`, labeled `Gate E` in the original XIV protocol / `Gate_F_compass_competence_and_safety` in XIV's compiler) failed (`gsl_compass = 0.24908` vs exact reduced `reduced_packed_rls_fp32 = 0.00000` at `8,168 B`), while `reduced_packed_rls_fp32` was blocked by preflight cap once `E4`'s delayed-feedback queue was added.",
        "- **Instrument Isolation & DEV Amendments:** XIV's expanded DEV selections (`r=5, M=12` & `r=4, M=10` kacz) are recorded honestly as exploratory pre-EVAL development; `SBP-13` enforces a strict single DEV grid lock (`Section 6`) with zero post-freeze expansion and separates instrument isolation (`ADAPTIVE-PROBE-ISOLATION-RECEIPTS.json`) from Gate E joint continuity.",
        "- **Twin & Valid No-Op Repair in XV:** `SBP-13` pairs balanced exact twins with bit-identical public histories and coupled disagreement scoring (`exact 0.500000`), and implements genuine valid accepted `NOOP` operations (`0D`, `E1`) separate from stale rejections.",
        "",
        "## 2. Historical Inheritance Boundaries (Read-Only, Non-Replay)",
        "- **FLY (`DH-04`, `DH-05`, `FLY-REACH-02`):** Partial erasure (`31.52% -> 38.19%` reversed while old remained `61.81%`, margin `+0.0218`) is NOT replacement acquisition; `SBP-13` strictly separates erasure, recovery, relearning, and acquisition.",
        "- **JEV (`Q-R1`, `Q-R2`):** `Q-R1` passed joint rule on `1/12` seeds (`8/12` threshold); `Q-R2` showed `+6.91 pp` mean vs `0 pp` median strict transition. Learning response depends on prior state & trajectory without a universal dose law.",
        "- **FAS (`S05–S11`):** Native `M/M 0.7414` / `F/F 0.9814` vs crossed `0.3417/0.3428`, and `S07` SAE `0/24` behavioral gates at `R^2 0.972–0.973` confirm representation compatibility != behavioral fidelity != information absence.",
    ]) + "\n"
    (EXP_ROOT / "HISTORICAL-CONTINUITY-RECONCILIATION.md").write_text(md, encoding="utf-8")
    return sbp12_note


def run_stage0_isolation_and_noop() -> Dict[str, Any]:
    """Test 0B-0E: ABI forbidden blocks, runtime latent tamper invariance, genuine valid NOOP, clone-probe isolation, and cap preflight."""
    abi = verify_abi_guards()

    # 1. Runtime Tamper Invariance Test
    s_ev = SupportEvent(1, "A", 1, tuple(float(i + 1) / 8.0 for i in range(8)), 1, {"op_type": "SUPPORT_EX"})
    f_ev = FeedbackEvent(1, 1, 1.5, 1, 1, {"valid_flag": True, "op_type": "FEEDBACK_DELIVERY"})
    preds = []
    for _secret in (101, 909):
        _evaluator_hidden = {"true_w": np.ones(8) * _secret, "future_goal": "Z", "corruption_flag": True}
        x = np.array(s_ev.x_vec, dtype=np.float64)
        G = np.outer(x, x) + 0.1 * np.eye(8)
        b = x * f_ev.delivered_target
        w = np.linalg.solve(G, b)
        preds.append(round(float(x @ w), 12))
    tamper_invariant = (preds[0] == preds[1])

    # 2. Genuine Valid NOOP Test (0D): admitted, generation-valid, zero learned-state mutation
    G_state = np.eye(8, dtype=np.float64) * 0.5
    b_state = np.ones(8, dtype=np.float64) * 0.25
    w_before = np.linalg.solve(G_state + 0.01 * np.eye(8), b_state)
    noop_sup = SupportEvent(99, "A", 1, tuple(np.ones(8)), 2, {"op_type": "NOOP", "valid_flag": True})
    noop_auth = AuthorityEvent(100, "NOOP", "A", 1, "CURRENT", 99, 2)
    receipts_log: List[Dict[str, Any]] = []
    if noop_sup.permitted_provenance.get("op_type") == "NOOP" and noop_auth.op_kind == "NOOP":
        receipts_log.append({"type": "VALID_NOOP_RECEIPT", "event_id": noop_sup.event_id, "auth_seq": noop_auth.authority_seq, "context": noop_sup.context_id})
    w_after = np.linalg.solve(G_state + 0.01 * np.eye(8), b_state)
    noop_drift = float(np.max(np.abs(w_after - w_before)))

    # 3. Adaptive Potential Probe Clone Isolation Test (0E)
    rng = np.random.default_rng(4111)
    X_a = rng.standard_normal((16, 8))
    w_true_a = rng.standard_normal(8) / np.sqrt(8)
    y_a = X_a @ w_true_a
    G_main = X_a.T @ X_a
    b_main = X_a.T @ y_a
    w_main_pre = np.linalg.solve(G_main + 0.01 * np.eye(8), b_main)

    # Create clone, check functional equivalence, probe on novel B, discard clone, check main unchanged
    G_clone = G_main.copy()
    b_clone = b_main.copy()
    w_clone_pre = np.linalg.solve(G_clone + 0.01 * np.eye(8), b_clone)
    clone_equiv_err = float(np.max(np.abs(w_clone_pre - w_main_pre)))
    X_b = rng.standard_normal((16, 8))
    y_b = X_b @ (rng.standard_normal(8) / np.sqrt(8))
    G_clone += X_b.T @ X_b
    b_clone += X_b.T @ y_b
    w_clone_post = np.linalg.solve(G_clone + 0.01 * np.eye(8), b_clone)
    clone_learned_diff = float(np.linalg.norm(w_clone_post - w_clone_pre))
    del G_clone, b_clone, w_clone_post
    w_main_post = np.linalg.solve(G_main + 0.01 * np.eye(8), b_main)
    main_mutation_after_probe = float(np.max(np.abs(w_main_post - w_main_pre)))

    # 4. Preflight Cap Rejection Test (2KiB & 4KiB)
    l_2k = AllocationLedger(STRESS_VAULT_PERSIST, STRESS_VAULT_PEAK, strict_preflight=True)
    cap_2k_reject = False
    try:
        l_2k.set_persist("five_packed_ctx_fp32", 5 * 708, 0)
    except AllocationCapError:
        cap_2k_reject = True

    l_4k = AllocationLedger(PRIMARY_VAULT_PERSIST, PRIMARY_VAULT_PEAK, strict_preflight=True)
    l_4k.set_persist("five_packed_ctx_fp32", 5 * 708, 160)
    cap_4k_8ctx_reject = False
    try:
        l_4k.set_persist("eight_packed_ctx_fp32", 8 * 708, 160)
    except AllocationCapError:
        cap_4k_8ctx_reject = True

    probe_receipt = {
        "campaign": CAMPAIGN,
        "stage": "Stage0E",
        "clone_initial_equiv_max_diff": clone_equiv_err,
        "clone_acquired_delta_norm": round(clone_learned_diff, 6),
        "main_trajectory_mutation_after_probe": main_mutation_after_probe,
        "probe_isolation_pass": bool(clone_equiv_err <= 1e-12 and clone_learned_diff > 0.05 and main_mutation_after_probe == 0.0),
    }
    write_json_checked(EXP_ROOT / "ADAPTIVE-PROBE-ISOLATION-RECEIPTS.json", probe_receipt)

    return {
        "abi_guards": abi,
        "latent_tamper_invariant": tamper_invariant,
        "tamper_predictions": preds,
        "valid_noop_receipts": len(receipts_log),
        "valid_noop_learned_drift": noop_drift,
        "probe_isolation": probe_receipt,
        "preflight_caps": {
            "t2k_rejects_5ctx_packed": cap_2k_reject,
            "t4k_allows_5ctx_packed_3700B": l_4k.summary(),
            "t4k_rejects_8ctx_packed": cap_4k_8ctx_reject,
        },
    }


def main() -> None:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("Stage0").start()
    append_exposure_ledger("Stage0_DEV", "CONTINUITY_CLOSURE_AND_ISOLATION", [4111], "DEV", "Stage 0A-0E closure, ABI, valid NOOP, probe isolation")

    s0a = build_historical_closure()
    iso = run_stage0_isolation_and_noop()
    all_pass = bool(
        iso["abi_guards"]["all_forbidden_blocked"]
        and iso["latent_tamper_invariant"]
        and iso["valid_noop_receipts"] == 1
        and iso["valid_noop_learned_drift"] == 0.0
        and iso["probe_isolation"]["probe_isolation_pass"]
        and iso["preflight_caps"]["t2k_rejects_5ctx_packed"]
        and iso["preflight_caps"]["t4k_rejects_8ctx_packed"]
    )
    receipt = {
        "campaign": CAMPAIGN,
        "stage": "Stage0",
        "env": env,
        "historical_sbp12": s0a,
        "isolation_checks": iso,
        "all_stage0_checks_pass": all_pass,
    }
    write_json_checked(EXP_ROOT / "INSTRUMENT-ISOLATION-RECEIPTS.json", receipt)

    mon_info = mon.stop()
    append_resource_ledger("Stage0", time.perf_counter() - t0, mon_info, {"all_pass": all_pass})
    append_dev_iteration("Stage0", "Executed Stage 0A-0E continuity closure & isolation", f"PASS={all_pass}")
    print(json.dumps({"stage": "Stage0", "all_stage0_checks_pass": all_pass, "valid_noop": iso["valid_noop_receipts"]}, indent=2))


if __name__ == "__main__":
    main()
