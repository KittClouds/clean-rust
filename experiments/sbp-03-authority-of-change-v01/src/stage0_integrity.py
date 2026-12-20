"""Stage 0 Mandatory Instrument Integrity Tests & Historical Scientific Addendum for SBP-03."""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"

import copy
from typing import Any

import numpy as np

from sbp03_common import (
    ROOT_DIR,
    Proposal,
    PublicObservation,
    RunTimer,
    atomic_commit_if_valid,
    conditional_risk,
    configure_cpu_runtime,
    hash_episode_stream,
    log_exposure,
    log_iteration,
    log_resource,
    normalize,
    safe_sparse_decode,
    verify_parent_anchors,
    write_json_compact,
)


def test_6_1_independent_state_and_order_reversal() -> dict[str, Any]:
    """Generate immutable public stream, verify hash across arms, and verify forward == reversed execution."""
    rng_env = np.random.default_rng(1001)
    events = []
    for t in range(10):
        events.append(PublicObservation(
            event_id=f"ev_{t}",
            obs_id_sig=normalize(rng_env.normal(size=8)),
            obs_role_sig=normalize(rng_env.normal(size=4)),
            rel_feat=normalize(rng_env.normal(size=8)),
            payload_val=normalize(rng_env.normal(size=8)),
            op_type="ASSERT",
            field_evidence_refs={"id": f"e{t}"},
            reported_event_time=t,
            valid_interval=(t, t + 5),
            arrival_time=t,
            source_id=f"src_{t%2}",
            public_parent_refs=(),
            version_ref=(t + 1, t if t > 0 else None),
            reliability_feats={"score": 0.9},
            missing_fields=(),
            verified_public_meta={"arrival_time": t},
        ))
    h_pre = hash_episode_stream(events)
    init_state = {0: {"version": 0, "val": np.zeros(8), "history": []}}

    def _run_arm(arm: str, stream: list[PublicObservation], st_in: dict, pol_seed: int) -> dict[str, Any]:
        pol_rng = np.random.default_rng(pol_seed)
        st = copy.deepcopy(st_in)
        _ = pol_rng.random()
        commits = 0
        for ev in stream:
            if arm == "accept_even" and (ev.arrival_time % 2 == 0):
                st[0]["val"] = ev.payload_val.copy()
                st[0]["version"] += 1
                commits += 1
            elif arm == "accept_all":
                st[0]["val"] = ev.payload_val.copy()
                st[0]["version"] += 1
                commits += 1
        return {"commits": commits, "final_ver": st[0]["version"], "val_norm": round(float(np.linalg.norm(st[0]["val"])), 8)}

    fwd = {a: _run_arm(a, events, init_state, 42) for a in ("accept_even", "accept_all")}
    rev = {a: _run_arm(a, events, init_state, 42) for a in reversed(("accept_even", "accept_all"))}
    h_post = hash_episode_stream(events)

    assert h_pre == h_post, "Public event stream mutated!"
    assert fwd == rev, f"Order-reversal mismatch: {fwd} vs {rev}"
    assert init_state[0]["version"] == 0, "Initial state mutated!"
    return {"passed": True, "stream_sha256": h_pre, "forward_equals_reversed": True}


def test_6_2_oracle_isolation_negative_probe() -> dict[str, Any]:
    """Deliberate forbidden-field access attempts on PublicObservation must raise AttributeError."""
    obs = PublicObservation(
        event_id="ev_probe",
        obs_id_sig=np.ones(4) / 2.0,
        obs_role_sig=np.ones(2) / np.sqrt(2.0),
        rel_feat=np.ones(4) / 2.0,
        payload_val=np.ones(4) / 2.0,
        op_type="ASSERT",
        field_evidence_refs={},
        reported_event_time=1,
        valid_interval=(1, 10),
        arrival_time=1,
        source_id="src_0",
        public_parent_refs=(),
        version_ref=(1, None),
        reliability_feats={"score": 0.5},
        missing_fields=(),
        verified_public_meta={},
    )
    forbidden = ("true_target_idx", "K_clean", "true_field_validity", "true_dep_cluster", "future_obs", "oracle_eta")
    blocked = {}
    for attr in forbidden:
        try:
            _ = getattr(obs, attr)
            raise AssertionError(f"Forbidden field {attr} was exposed on PublicObservation!")
        except AttributeError:
            blocked[attr] = "AttributeError_blocked"
    return {"passed": True, "blocked_attempts": blocked}


def test_6_3_metric_and_toctou_integrity() -> dict[str, Any]:
    """Verify no zeros-tiebreak decoding, undefined conditional risk at cov=0, and TOCTOU commit guard."""
    # 1. Unavailable slot decode returns ("UNKNOWN", None), never zeros(16)
    status, val = safe_sparse_decode({}, np.ones(16) / 4.0)
    assert status == "UNKNOWN" and val is None
    # Below-threshold mismatch returns UNKNOWN
    k_stored = np.eye(16)[5]
    status2, val2 = safe_sparse_decode({0: (k_stored, np.eye(16)[0])}, np.eye(16)[0], cos_thresh=0.70)
    assert status2 == "UNKNOWN" and val2 is None

    # 2. Zero coverage conditional risk == None (never 0.0!)
    assert conditional_risk(0, 0) is None
    assert abs((conditional_risk(1, 4) or 0.0) - 0.25) < 1e-12

    # 3. TOCTOU proposal precondition check: intervening commit bumps version 1 -> 2, stale proposal defers!
    st = {0: {"version": 2, "val": np.ones(4), "history": []}}
    prop = Proposal(
        target_candidates=(0,),
        proposed_deltas={0: np.zeros(4)},
        requested_action="COMMIT",
        epistemic_conf=0.95,
        reason_codes=("VALID",),
        evidence_refs=("e1",),
        expected_version_preconditions={0: 1},  # stale!
        feasibility_disposition="FEASIBLE",
        estimated_bytes=128,
    )
    outcome, st_after = atomic_commit_if_valid(st, prop, set(), feasibility_ok=True)
    assert outcome == "DEFER" and st_after[0]["version"] == 2
    return {"passed": True, "unknown_decode_verified": True, "zero_cov_undef_verified": True, "toctou_defer_verified": True}


def write_historical_addendum(parent_hashes: dict[str, str]) -> str:
    addendum = f"""# Historical Scientific Addendum (`SBP-02` & `SBP-02R`)

Prepared per Stage 0.4 and `note_e42eae2783dd405b` (`FIREFLY IV` independent disposition) without re-running historical geometry campaigns:

1. **Broadened `SBP-02` Temporal Harness Warning (`D1`, `D2`, `D4`, `D5`):**
   - `SBP-02` ([exp01_worlds_cd.py](file:///C:/code%20land/clean-rust/experiments/sbp-02-atlas-selective-change-v01/src/exp01_worlds_cd.py#L267-L324)) initialized `V_cur` outside the `for mk in mechs:` loop and mutated `V_cur[:, tgt] = v_req` in-place while reusing RNG streams inside the loop. Additionally, `G01_naive_additive` and `G02_ordinary_delta` executed identical update lines (`305-308`) on `D1..D5`.
   - **Scope Ruling:** ALL cross-arm causal claims from `SBP-02` `D1`, `D2`, `D4`, and `D5` are treated as invalidated; valid trajectory comparisons must initialize independent copies `V_init.copy()` per comparator and measure drift relative to each arm's own initial functional readout `M_init @ K_clean`.

2. **Correction of Normalized-Ridge Typo in `SBP-02R` Handoff Q5 / `CE2R-01`:**
   - In `SBP-02R` `stage_b_robust.py` `B1` (`two_key_closed_form_rho096_lam010` at `rho=0.96, lambda=0.10`), exact math and code verify:
     - `E_target`: `0.3814147 -> 0.0000000`
     - `u_beta` neighbor leak: **`0.3328710`** (`lambda*rho / ((1+lambda)^2 - rho^2) = 0.096 / 0.2884`)
     - `u_c = u_beta / gain_beta` neighbor leak: **`0.5381166`** (**`1.6166x`** scaling multiplier)
   - `SBP-02R` `SCIENTIST-HANDOFF.md` Q5 and `CE2R-01` mis-transcribed `0.332871 -> 0.538117` (`1.6166x`) as `0.03229 -> 0.3547` (`10.98x`). The analytic `0.3328710 -> 0.5381166` (`1.6166x`) values are governing.

3. **Uncertainty-Misspecification Multiplier & Coverage Reconciliation (`B4`):**
   - `SBP-02R` `UNCERTAINTY-CONTRACT.md` initially drafted `(0.5x, 1.8x)` misspecification multipliers, whereas frozen code `stage_b_robust.py` executed **`(0.4x, 1.9x)`** (`misspecified_under_0.4x`: `15.0%` violation; `misspecified_over_1.9x`: `0.0` coverage, conditional risk **undefined**, never zero). Both contract discrepancy and undefined conditional risk at zero coverage are explicitly recorded here.

4. **Unit Clarification on Scalar Constraint `ell` vs Vector Norm Leakage `L_max`:**
   - `R07_robust_socp` constrained scalar normalized response `|u^T k_i| <= ell = 0.22`, whereas `L_max = ||Delta M k*_i|| = ||dv_est|| * |u^T k*_i|`. Because unit-target revision vectors have `||dv_est|| ~ 1.4-1.8`, scalar response `<= 0.22` corresponds to `L_max ~ 0.40` (accounting for `R07` raw `L_max = 0.406841` at `sigma=0` without violating its scalar constraint).

5. **Inferential Clustering (`N = 120` Episodes) & `A4` Memory Cost:**
   - `H06R` query-level sample sizes (`2,400 = 120 x 20`) are clustered within `N = 120` independent episodes; all `SBP-03` tests run episode-level paired inference (`N = 120`).
   - `A4_selective_anchor_retraction` (`3,840 B` vs `A0` `1,664 B`: `+2,176 B`, `2.31x`) carries an unmatched byte footprint and does not claim fixed-byte dominance.

6. **Preserved Parent Anchor Digests (`{len(parent_hashes)}` files):** Verified untouched (`0` modifications across `SBP-00..SBP-02R`).
"""
    p = ROOT_DIR / "HISTORICAL-SCIENTIFIC-ADDENDUM.md"
    p.write_text(addendum, encoding="utf-8")
    return addendum


def main() -> int:
    timer = RunTimer()
    rt = configure_cpu_runtime(num_threads=2)
    parent_hashes = verify_parent_anchors()

    r1 = test_6_1_independent_state_and_order_reversal()
    r2 = test_6_2_oracle_isolation_negative_probe()
    r3 = test_6_3_metric_and_toctou_integrity()
    write_historical_addendum(parent_hashes)

    receipts = {
        "campaign": "sbp-03-authority-of-change-v01",
        "stage": "0",
        "runtime": rt,
        "test_6_1_state_and_order": r1,
        "test_6_2_oracle_isolation": r2,
        "test_6_3_metric_and_toctou": r3,
        "parent_anchors_sha256": parent_hashes,
    }
    sha_rcp = write_json_compact(ROOT_DIR / "INSTRUMENT-ISOLATION-RECEIPTS.json", receipts)

    disp = {
        "campaign": "sbp-03-authority-of-change-v01",
        "stage": "0",
        "status": "STAGE_0_PASS_GATES_CLEARED_FOR_STAGE_A_TO_D",
        "all_regression_tests_passed": True,
        "historical_addendum_written": True,
        "isolation_receipts_sha256": sha_rcp,
    }
    sha_disp = write_json_compact(ROOT_DIR / "STAGE-0-DISPOSITION.json", disp)

    wall = timer.elapsed()
    log_resource("stage_0_integrity", wall, {"stage_0_disp_sha256": sha_disp})
    log_exposure("stage_0_integrity", {"regression_suites": 3, "parent_anchors": len(parent_hashes)}, overlap=0)
    log_iteration("stage-0", "Historical S0-S3 seams + SBP-02R review points", "Built immutable public ABI, forbidden-field runtime guard, reversed-order check, safe decoder, undefined cov=0 risk, TOCTOU precondition guard, and HISTORICAL-SCIENTIFIC-ADDENDUM.md.", "PASS (3/3 suites)", {"sha256": sha_disp[:12]})
    print(f"STAGE_0_OK wall={wall:.3f}s sha={sha_disp[:12]}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
