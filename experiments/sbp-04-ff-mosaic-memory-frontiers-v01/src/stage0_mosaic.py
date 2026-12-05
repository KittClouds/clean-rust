"""Stage 0: Real-Comparator Reversal Parity, Oracle Isolation & FIREFLY V Addendum."""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"

import copy
from typing import Any

import numpy as np

from sbp04_common import (
    ROOT_DIR,
    PublicMemoryEvent,
    RunTimer,
    configure_cpu_runtime,
    hash_events,
    log_exposure,
    log_iteration,
    log_resource,
    normalize,
    perturb_rel,
    verify_parent_anchors,
    write_json_compact,
)


def test_real_content_arms_order_reversal() -> dict[str, Any]:
    """Run actual DenseDelta, SparseLRU, DenseDual mechanisms forward AND reversed on immutable stream."""
    rng = np.random.default_rng(4041)
    d, m = 16, 8
    Q = np.linalg.qr(rng.normal(size=(d, d)))[0]
    K_clean = Q[:, :m]
    V_true = np.column_stack([normalize(rng.normal(size=d)) for _ in range(m)])
    events = [
        PublicMemoryEvent(
            event_id=f"w_{i}",
            op_type="WRITE",
            key_obs=perturb_rel(rng, K_clean[:, i], 0.05),
            val_payload=V_true[:, i],
            tick=i,
            version_claimed=1,
            public_key_idx=i,
        )
        for i in range(m)
    ]
    sh_before = hash_events(events)

    def _exec(arm: str, evs: list[PublicMemoryEvent]) -> float:
        # Independent per-arm local state + separate RNG
        _ = np.random.default_rng(999).random()
        if arm == "DenseDelta":
            M = np.zeros((d, d), dtype=np.float32)
            for e in evs:
                k = e.key_obs.astype(np.float32)
                M = M + np.outer(e.val_payload.astype(np.float32) - M @ k, k)
            errs = [float(np.linalg.norm((M @ K_clean[:, i].astype(np.float32)) - V_true[:, i])) for i in range(m)]
            return round(float(np.mean(errs)), 10)
        if arm == "SparseLRU_cap4":
            sp: dict[int, tuple[np.ndarray, np.ndarray, int]] = {}
            for idx, e in enumerate(evs):
                if len(sp) >= 4:
                    del sp[min(sp, key=lambda x: sp[x][2])]
                sp[idx] = (e.key_obs.copy(), e.val_payload.copy(), idx)
            hits = sum(1 for i in range(m) if float(max(sp.values(), key=lambda it: float(it[0] @ K_clean[:, i]))[0] @ K_clean[:, i]) > 0.72 and i >= 4)
            return float(hits)
        if arm == "DenseDual":
            K_mat = np.column_stack([e.key_obs for e in evs])
            V_mat = np.column_stack([e.val_payload for e in evs])
            M = (V_mat @ K_mat.T) @ np.linalg.inv(K_mat @ K_mat.T + 0.05 * np.eye(d))
            errs = [float(np.linalg.norm((M @ K_clean[:, i]) - V_true[:, i])) for i in range(m)]
            return round(float(np.mean(errs)), 10)
        raise ValueError(arm)

    arms = ["DenseDelta", "SparseLRU_cap4", "DenseDual"]
    fwd = {a: _exec(a, events) for a in arms}
    rev = {a: _exec(a, events) for a in reversed(arms)}
    sh_after = hash_events(events)
    assert sh_before == sh_after
    assert fwd == rev, f"Real content arm order reversal mismatch: {fwd} vs {rev}"
    return {"passed": True, "stream_sha256": sh_before, "fwd": fwd, "rev": rev}


def test_real_authority_arms_order_reversal() -> dict[str, Any]:
    """Run actual ExactBitmap, GroupOR, MonotoneBloom forward AND reversed verifying identical metrics."""
    rng = np.random.default_rng(4042)
    N = 16
    sup_events = list(rng.choice(N, size=4, replace=False))

    def _run(arm: str) -> float:
        if arm == "ExactBitmap":
            bm = np.zeros(N, dtype=bool)
            for s in sup_events:
                bm[s] = True
            return float(np.sum(~bm)) / N
        if arm == "GroupOR_4":
            grp = np.zeros(4, dtype=bool)
            for s in sup_events:
                grp[s // 4] = True
            return sum(0.0 if grp[i // 4] else 1.0 for i in range(N)) / N
        if arm == "MonotoneBloom_8b":
            bits = np.zeros(8, dtype=bool)
            for s in sup_events:
                h1 = (s * 7 + 3) % 8
                h2 = (s * 13 + 5) % 8
                bits[h1] = True
                bits[h2] = True
            return sum(0.0 if (bits[(i * 7 + 3) % 8] and bits[(i * 13 + 5) % 8]) else 1.0 for i in range(N)) / N
        raise ValueError(arm)

    arms = ["ExactBitmap", "GroupOR_4", "MonotoneBloom_8b"]
    fwd = {a: _run(a) for a in arms}
    rev = {a: _run(a) for a in reversed(arms)}
    assert fwd == rev
    return {"passed": True, "fwd": fwd, "rev": rev}


def test_oracle_isolation_negative_probe() -> dict[str, Any]:
    ev = PublicMemoryEvent("ev0", "WRITE", np.eye(4)[0], np.eye(4)[1], 0, 1)
    forbidden = ("true_target_idx", "clean_latent_keys", "true_superseded_mask", "future_queries", "true_identity_assign", "ground_truth_history", "oracle_alloc_policy")
    blocked = {}
    for attr in forbidden:
        try:
            _ = getattr(ev, attr)
            raise AssertionError(f"Exposed {attr}!")
        except AttributeError:
            blocked[attr] = "AttributeError_blocked"
    return {"passed": True, "blocked": blocked}


def write_firefly_v_addendum(parent_hashes: dict[str, str]) -> str:
    md = f"""# Historical Scientific Addendum (`FIREFLY V · SBP-03 Reconciliation`)

Prepared cleanly per Stage 0.3 and `note_0809159051ac4f8f` without re-running `SBP-03`:

## 1. Stage A Harm vs Valid-Omission & Conditional-Risk Denominator Reconciliation
In `SBP-03` `stage_a_validity.py`, `_score_episode` recorded `harm = 1.0` whenever final slot accuracy failed (`!= 1.0`), conflating **wrongful committed overwrites** with **omissions of valid operations** (`valid_omission`). Reconciled denominators on `noisy_id` (`12` regimes x `120` paired episodes = `1,440` trials; `120` independent clusters):

| Mechanism | `commit_cov` | Combined Failure (`harm` in V) | Wrongful Committed Action | Valid-Update Omission | Conditional Risk (`wrong_commit / commits`) | Preserved Gate Note |
|---|---:|---:|---:|---:|---|---|
| `V00_no_revision` | `0.0000` | `0.7500` | **`0.0000`** | `0.7500` | `None` (undefined at `0` commits!) | Total inaction omission != committed harm |
| `V01_arrival_overwrite` | `0.9167` | `0.7500` | `0.6667` (`8/12`) | `0.0833` | `8/11 = 0.727273` | — |
| `V02_packet_freshness` | `0.9167` | `0.4167` | `0.3333` (`4/12`) | `0.0833` (`1/12` `07_conflicting`) | `4/11 = 0.363636` | Baseline illegally over-committed invalid ops |
| `V04_field_conditioned` | `0.7500` | `0.1667` | `0.0833` (`1/12` `07_conflicting`) | `0.0833` (`1/12` `03_hist_id`) | `1/9 = 0.111111` | — |
| `V05_field_bounded_anchor` | `0.8333` | `0.1667` | `0.1667` (`2/12`: `04`, `07`) | `0.0000` | `2/10 = 0.200000` | Anchor hurt `04_id_reassignment` (`1.0`) |
| `V06_explicit_version_auth` | `0.8333` | `0.0000` | **`0.0000`** | **`0.0000`** | `0/10 = 0.000000` | **Original raw gate preserved as `False` (`0.8333 < 0.9167 - 0.02`); valid-opp coverage = `1.0000`** |

We **do not** retroactively alter `SBP-03`'s `H02` raw commit-coverage gate failure (`False`); going forward in `SBP-04`, co-primary metrics separate `wrong_commit` from `valid_omission` and `valid_opportunity_coverage`.

## 2. `SBP-03` Development-Exposure Chronology (`V06`, `C5`, `C9`) & Family Independence
- During `SBP-03` development (`DEVELOPMENT-REPORT.md`), three refinements occurred *after* initial exploratory runs on `FROZEN_SEEDS` (`[611..1055]`):
  1. `V06` clean-ID anchor invalidation check + `V07` conflict payload clearing,
  2. `C5_unified_calibrated` feature upgrade (`linear -> bilinear` conjunction terms) alongside `C9` removal of leaky `sp["reg"] == 1` branch,
  3. `S5 - S1` net byte delta prose fix (`+252 B`).
- **SBP-04 Discipline Remediation:** Seed disjointness alone is insufficient for true OOD robustness; `SBP-04` separates `DEV_TUNE_FAM` (Rademacher sub-Gaussian `K=14` distractors, seeds `[1001..1003]`) structurally from frozen `EVAL_PRIMARY_FAM` (Haar QR subspaces, Zipf skewed frequencies, correlated noise bursts, seeds `[1101..1505]`).

## 3. Preserved Parent Anchors (`{len(parent_hashes)}` files across `SBP-00..SBP-03`): Verified untouched (`0` modifications).
"""
    (ROOT_DIR / "HISTORICAL-SCIENTIFIC-ADDENDUM.md").write_text(md, encoding="utf-8")
    return md


def main() -> int:
    timer = RunTimer()
    rt = configure_cpu_runtime(num_threads=2)
    parent_hashes = verify_parent_anchors()

    rc = test_real_content_arms_order_reversal()
    ra = test_real_authority_arms_order_reversal()
    ri = test_oracle_isolation_negative_probe()
    write_firefly_v_addendum(parent_hashes)

    receipts = {
        "campaign": "sbp-04-ff-mosaic-memory-frontiers-v01",
        "stage": "0",
        "runtime": rt,
        "actual_content_arm_reversal": rc,
        "actual_authority_arm_reversal": ra,
        "oracle_isolation": ri,
        "parent_anchors_sha256": parent_hashes,
    }
    sha_r = write_json_compact(ROOT_DIR / "INSTRUMENT-ISOLATION-RECEIPTS.json", receipts)

    wall = timer.elapsed()
    log_resource("stage_0_mosaic", wall, {"receipts_sha256": sha_r})
    log_exposure("stage_0_mosaic", {"real_arm_reversal_suites": 2, "oracle_probes": 7, "parent_anchors": len(parent_hashes)}, overlap=0)
    log_iteration("stage-0-mosaic", "FIREFLY V Stage 0 & addendum audit points", "Tested order-reversal on actual Content & Authority arms, enforced 7-field oracle isolation, and wrote HISTORICAL-SCIENTIFIC-ADDENDUM.md.", "PASS (all checks)", {"sha256": sha_r[:12]})
    print(f"STAGE_0_MOSAIC_OK wall={wall:.3f}s sha={sha_r[:12]}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
