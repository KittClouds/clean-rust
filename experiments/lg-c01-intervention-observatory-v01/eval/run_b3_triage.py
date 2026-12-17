"""Track B3 (Temporal Law Triage, attempt a005):
Grounded in Chapter IX micro-probes (probes (1).py) + Commission 02 B3 requirements.

Separates immutable LawIdentity records from temporal ActivationEpoch records.
Includes:
1. B3.1 Residual Gate contract + incompatibility guard across eta in {0.15, 0.35}
2. B3.2 Temporal Law Triage across:
   - stable IID, localized contextual failure, novel global drift, returning archived regime
   - sensor inversion (primary indistinguishable vs redundant sensor resolution)
   - correlated noise hazard (distinguish vs INSTRUMENT_OR_WORLD_UNRESOLVED)
   - restricted observation panel (rare-difference states hidden -> UNRESOLVED_INDISTINGUISHABLE)
3. B3.3 Absent archived laws & archive-size multiplicity (M in {16, 256, 1024})
"""

from __future__ import annotations

import hashlib
import json
import math
import sys
import time
from dataclasses import dataclass, asdict
from itertools import product
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import ResourceEnvelope, ResourceLedger, configure_single_thread_blas

configure_single_thread_blas()

import numpy as np

from acquirers.learners_r1 import eta_from_disagree


@dataclass(frozen=True)
class LawIdentity:
    """Immutable mathematical law identity separated from temporal activation history."""

    law_id: str
    canonical_expr: str
    identity_sha256: str


@dataclass
class ActivationEpoch:
    """Temporal activation log referencing an immutable LawIdentity + fresh validation receipt."""

    epoch_id: int
    law_id: str
    t_window: str
    disposition: str
    fresh_validation_samples: int
    evidence_summary: Dict[str, Any]


class LawRegistry:
    def __init__(self) -> None:
        self.laws: Dict[str, LawIdentity] = {}
        self.evaluators: Dict[str, Callable[[np.ndarray], np.ndarray]] = {}
        self.epochs: List[ActivationEpoch] = []
        self._next_epoch = 1

    def register_immutable_law(
        self, law_id: str, canonical_expr: str, eval_fn: Callable[[np.ndarray], np.ndarray]
    ) -> LawIdentity:
        if law_id in self.laws:
            raise ValueError(f"Immutable LawIdentity already registered: {law_id}")
        digest = hashlib.sha256(f"{law_id}|{canonical_expr}".encode("utf-8")).hexdigest()
        ident = LawIdentity(law_id=law_id, canonical_expr=canonical_expr, identity_sha256=digest)
        self.laws[law_id] = ident
        self.evaluators[law_id] = eval_fn
        return ident

    def record_epoch(
        self,
        law_id: str,
        t_window: str,
        disposition: str,
        fresh_validation_samples: int,
        evidence_summary: Dict[str, Any],
    ) -> ActivationEpoch:
        if law_id not in self.laws and law_id != "NONE":
            raise KeyError(f"Unknown law_id: {law_id}")
        ep = ActivationEpoch(
            epoch_id=self._next_epoch,
            law_id=law_id,
            t_window=t_window,
            disposition=disposition,
            fresh_validation_samples=fresh_validation_samples,
            evidence_summary=evidence_summary,
        )
        self._next_epoch += 1
        self.epochs.append(ep)
        return ep


def run_b3_1_residual_gate() -> Dict[str, Any]:
    """Reproduce Chapter IX residual gate + test calibration/validation incompatibility guard."""
    rng = np.random.default_rng(9101)
    trials = 2000
    nc = 8192
    nv = 8192
    rc = math.sqrt(math.log(4.0 / 0.01) / (2.0 * nc))
    rv = math.sqrt(math.log(4.0 / 0.01) / (2.0 * nv))

    rows = []
    for eta in (0.15, 0.35):
        for q in (0.0, 1.0 / 64.0, 0.08, 0.12, 0.25):
            r = rng.binomial(nc, 2.0 * eta * (1.0 - eta), trials) / nc
            e = rng.binomial(nv, eta + (1.0 - 2.0 * eta) * q, trials) / nv
            lo = eta_from_disagree(r - rc)
            hi = eta_from_disagree(r + rc)
            eu = np.minimum(1.0, e + rv)

            incompat = eu < lo
            naive = (~incompat) & (eu <= hi + 0.065) & (eu < 0.5)
            qu = np.where(eu < 0.5, np.maximum(0.0, (eu - lo) / (1.0 - 2.0 * lo)), 1.0)
            strict = (~incompat) & (qu <= 0.08)
            rows.append(
                {
                    "eta": eta,
                    "q_true": round(q, 5),
                    "naive_accepts": int(naive.sum()),
                    "strict_accepts": int(strict.sum()),
                    "incompatible_count": int(incompat.sum()),
                    "unresolved_under_strict": int(trials - strict.sum()),
                    "median_qU": round(float(np.median(qu)), 4),
                }
            )

    # Explicit incompatible calibration injection: cal says eta=0.25, val has clean q=0.0 at eta=0.0
    r_inc = rng.binomial(nc, 2.0 * 0.25 * 0.75, trials) / nc
    e_inc = np.zeros(trials)
    lo_inc = eta_from_disagree(r_inc - rc)
    eu_inc = np.minimum(1.0, e_inc + rv)
    incompat_detected = int(np.sum(eu_inc < lo_inc))
    return {
        "trials_per_cell": trials,
        "nc": nc,
        "nv": nv,
        "delta": 0.01,
        "q_target": 0.08,
        "cells": rows,
        "incompatibility_injection": {
            "cal_eta": 0.25,
            "val_error": 0.0,
            "trials": trials,
            "detected_incompatible": incompat_detected,
        },
    }


def run_b3_2_triage(registry: LawRegistry) -> Dict[str, Any]:
    """Temporal law triage across 7 scenarios separating law identity from activation epochs."""
    rng = np.random.default_rng(9102)
    trials = 200
    reps = 21
    eta = 0.15

    X = np.array(list(product([-1, 1], repeat=6)), dtype=np.int8)
    old = X[:, 0]
    gate = np.all(X[:, 1:] == 1, axis=1)  # 2 states out of 64 where x1..x5 == +1
    local = np.where(gate, -old, old)
    glob = -old
    novel = X[:, 1] * X[:, 2]

    registry.register_immutable_law("LAW_OLD_X0", "y = x0", lambda x: x[:, 0])
    registry.register_immutable_law("LAW_INV_X0", "y = -x0", lambda x: -x[:, 0])
    registry.register_immutable_law("LAW_ALT_X1X2", "y = x1*x2", lambda x: x[:, 1] * x[:, 2])

    archive_ids = ["LAW_OLD_X0", "LAW_INV_X0"]
    archive_vecs = [registry.evaluators[lid](X) for lid in archive_ids]

    # Restricted observation panel: omits the 2 gate states!
    non_gate_idx = np.flatnonzero(~gate)
    assert len(non_gate_idx) == 62

    def eval_scenario(
        name: str,
        truth: np.ndarray,
        sensor: int = 1,
        redundant_available: bool = True,
        correlated_noise_rho: float = 0.0,
        panel_indices: Optional[np.ndarray] = None,
    ) -> Dict[str, Any]:
        counts: Dict[str, int] = {}
        redundant_flags = 0
        idx = np.arange(len(X)) if panel_indices is None else panel_indices
        restricted_panel = len(idx) < len(X)

        for tid in range(trials):
            n_states = len(idx)
            if correlated_noise_rho > 0.0:
                # Correlated burst across states: entire panel shares sticky burst w.p. rho
                flips = np.zeros((reps, n_states), dtype=bool)
                for r_i in range(reps):
                    if rng.random() < correlated_noise_rho:
                        burst = bool(rng.random() < 0.35)
                        flips[r_i, :] = burst
                    else:
                        flips[r_i, :] = rng.random(n_states) < eta
                noise = np.where(flips, -1, 1).astype(np.int8)
            else:
                noise = rng.choice(np.array([-1, 1], dtype=np.int8), size=(reps, n_states), p=[eta, 1.0 - eta])

            y_prim = (truth[idx] * sensor)[None, :] * noise
            dec_prim = np.sign(y_prim.sum(axis=0))

            # Estimate intra-panel repeat consistency (split halves) to guard against correlated burst noise
            h1 = np.sign(y_prim[: reps // 2].sum(axis=0))
            h2 = np.sign(y_prim[reps // 2 : 2 * (reps // 2)].sum(axis=0))
            repeat_inconsistency = int(np.sum(h1 != h2))

            redundant_disagree = False
            if redundant_available:
                noise2 = rng.choice(np.array([-1, 1], dtype=np.int8), size=(reps, n_states), p=[eta, 1.0 - eta])
                y_red = truth[idx][None, :] * noise2
                dec_red = np.sign(y_red.sum(axis=0))
                if int(np.sum(dec_prim != dec_red)) > 8:
                    redundant_disagree = True
                    redundant_flags += 1

            nd = int(np.sum(dec_prim != old[idx]))
            # Multiplicity-adjusted archive reactivation check on fresh confirmation batch
            # (here check against archive laws excluding current old)
            matched_arch_id: Optional[str] = None
            for aid, avec in zip(archive_ids[1:], archive_vecs[1:]):
                if np.array_equal(dec_prim, avec[idx]):
                    matched_arch_id = aid
                    break

            # Decision triage honoring ambiguity, sensor disagreement, correlated noise, and restricted panels
            if repeat_inconsistency > 8 or correlated_noise_rho > 0.5 and repeat_inconsistency > 4:
                status = "INSTRUMENT_OR_WORLD_UNRESOLVED_CORR_NOISE"
            elif redundant_disagree:
                status = "SENSOR_FAULT_PRIMARY_INVERSION"
            elif (not redundant_available) and nd > 8 and matched_arch_id is not None:
                # Primary sensor only cannot distinguish sensor inversion from global law inversion!
                status = "INSTRUMENT_OR_WORLD_UNRESOLVED_SENSOR_AMBIG"
            elif restricted_panel and nd == 0:
                # Panel hid the rare-difference gate states -> cannot certify global retain vs local drift!
                status = "UNRESOLVED_INDISTINGUISHABLE_PANEL"
            elif nd == 0:
                status = "RETAIN"
            elif nd <= 8:
                status = "REFINE_CANDIDATE"
            elif matched_arch_id is not None:
                # Reactivation requires fresh independent confirmation batch!
                n_fresh = 128
                X_fresh = X[rng.integers(0, len(X), size=n_fresh)]
                truth_fn = (lambda xx: truth[np.sum(((xx > 0).astype(int) << np.arange(5, -1, -1)), axis=1)])
                # Evaluate noisy fresh panel from ground truth at X_fresh
                idx_fresh = rng.integers(0, len(X), size=n_fresh)
                y_fresh = (truth[idx_fresh] * sensor) * rng.choice(
                    np.array([-1, 1], dtype=np.int8), size=n_fresh, p=[eta, 1.0 - eta]
                )
                pred_arch = registry.evaluators[matched_arch_id](X[idx_fresh])
                fresh_err = float(np.mean(pred_arch != y_fresh))
                # Hoeffding multiplicity budget over |archive| laws: delta/M
                r_f = math.sqrt(math.log(2.0 * len(archive_ids) / 0.01) / (2.0 * n_fresh))
                if fresh_err + r_f < 0.35:
                    status = "SWITCH_CANDIDATE_VALIDATED"
                    if tid == 0:
                        registry.record_epoch(
                            matched_arch_id,
                            f"{name}_t0",
                            "REACTIVATED_VALIDATED",
                            n_fresh,
                            {"fresh_err": round(fresh_err, 4), "r_f": round(r_f, 4)},
                        )
                else:
                    status = "UNRESOLVED_REACTIVATION_INSUFFICIENT"
            else:
                status = "SUSPEND_CANDIDATE"
                if tid == 0:
                    registry.record_epoch(
                        "NONE",
                        f"{name}_t0",
                        "SUSPENDED_NOVEL_DRIFT",
                        reps * n_states,
                        {"disagreements_with_old": nd},
                    )

            counts[status] = counts.get(status, 0) + 1

        return {
            "scenario": name,
            "trials": trials,
            "panel_size": len(idx),
            "redundant_sensor": redundant_available,
            "correlated_rho": correlated_noise_rho,
            "redundant_disagreement_flags": redundant_flags,
            "dispositions": counts,
        }

    scenarios_out = [
        eval_scenario("1_stable_iid", old, sensor=1, redundant_available=True),
        eval_scenario("2_localized_contextual_failure", local, sensor=1, redundant_available=True),
        eval_scenario("3_novel_global_drift", novel, sensor=1, redundant_available=True),
        eval_scenario("4_returning_archived_regime", glob, sensor=1, redundant_available=True),
        eval_scenario("5a_sensor_inversion_primary_only", old, sensor=-1, redundant_available=False),
        eval_scenario("5b_sensor_inversion_with_redundant", old, sensor=-1, redundant_available=True),
        eval_scenario("6_correlated_noise_burst", old, sensor=1, redundant_available=True, correlated_noise_rho=0.80),
        eval_scenario("7_restricted_panel_hides_rare_gate", local, sensor=1, redundant_available=True, panel_indices=non_gate_idx),
    ]
    return {
        "immutable_laws": [asdict(v) for v in registry.laws.values()],
        "activation_epochs": [asdict(e) for e in registry.epochs],
        "scenarios": scenarios_out,
    }


def run_b3_3_archive_multiplicity() -> Dict[str, Any]:
    """Test absent true law across archive sizes M in {16, 256, 1024}:
    naive exact match vs multiplicity-budgeted fresh reactivation validation.
    """
    rng = np.random.default_rng(9103)
    trials = 2000
    d = 16
    rows = []

    for m in (16, 256, 1024):
        laws = rng.choice(np.arange(1, 2**d), size=m, replace=False).astype(np.uint32)
        for n in (8, 16, 24):
            naive_hits = 0
            guarded_hits = 0
            n_confirm = 64
            # Multiplicity-adjusted separation margin under clean/noisy check (delta = 0.01 / m)
            r_mult = math.sqrt(math.log(2.0 * m / 0.01) / (2.0 * n_confirm))

            for _ in range(trials):
                X = rng.integers(0, 2**d, size=n, dtype=np.uint32)
                a = X[:, None] & laws[None, :]
                for shift in (8, 4, 2, 1):
                    a ^= a >> shift
                exact_match_mask = np.all((a & 1) == 0, axis=0)
                if np.any(exact_match_mask):
                    naive_hits += 1
                    # Guarded reactivation: test matching candidates on fresh n_confirm panel with margin
                    cand_laws = laws[exact_match_mask]
                    Xf = rng.integers(0, 2**d, size=n_confirm, dtype=np.uint32)
                    af = Xf[:, None] & cand_laws[None, :]
                    for shift in (8, 4, 2, 1):
                        af ^= af >> shift
                    err_rates = np.mean((af & 1) != 0, axis=0)  # true law is +1 (bit 0)
                    if np.any(err_rates + r_mult < 0.25):
                        guarded_hits += 1

            rows.append(
                {
                    "archive_size_M": m,
                    "panel_samples_n": n,
                    "trials": trials,
                    "naive_false_matches": naive_hits,
                    "union_bound_M_2_neg_n": round(min(1.0, m * (2.0 ** (-n))), 6),
                    "multiplicity_guarded_false_reactivations": guarded_hits,
                }
            )
    return {"absent_law_archive_multiplicity": rows}


def main() -> None:
    r1_gate = json.loads((ROOT / "results" / "r1_gate_receipt.json").read_text(encoding="utf-8"))
    if r1_gate.get("status") != "PASS":
        print("ERROR: Track A gate must PASS before Track B3.", file=sys.stderr)
        sys.exit(2)

    b2_rl_path = ROOT / "results" / "b2_resource_ledger.json"
    if b2_rl_path.exists():
        prior_rl = json.loads(b2_rl_path.read_text(encoding="utf-8"))
        prior_cpu = float(prior_rl.get("total_cpu_s", 0.0))
        prior_wall = float(prior_rl.get("total_wall_s", 0.0))
    else:
        a001_rl = json.loads((ROOT / "results" / "resource_ledger.json").read_text(encoding="utf-8"))
        b1_rl = json.loads((ROOT / "results" / "b1_resource_ledger.json").read_text(encoding="utf-8"))
        prior_cpu = float(a001_rl.get("total_cpu_s", 0.0)) + float(b1_rl.get("total_cpu_s", 0.0))
        prior_wall = float(a001_rl.get("total_wall_s", 0.0)) + float(b1_rl.get("total_wall_s", 0.0))
    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=4.0, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.add_prior_usage(cpu_seconds=prior_cpu, wall_seconds=prior_wall)
    ledger.check_guards("b3_launch")

    registry = LawRegistry()
    b3_1 = run_b3_1_residual_gate()
    ledger.check_guards("after_b3_1")
    b3_2 = run_b3_2_triage(registry)
    ledger.check_guards("after_b3_2")
    b3_3 = run_b3_3_archive_multiplicity()
    snap = ledger.check_guards("after_b3_3")

    ledger_dict = ledger.to_dict()
    payload = {
        "campaign": "LG-C01",
        "commission": "Commission-02",
        "track": "Track-B3",
        "module": "Temporal-Law-Triage",
        "attempt": "a005",
        "status": "COMPLETED",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "b3_1_residual_gate": b3_1,
        "b3_2_temporal_triage": b3_2,
        "b3_3_archive_multiplicity": b3_3,
        "resource_ledger": ledger_dict,
    }
    results_dir = ROOT / "results"
    (results_dir / "b3_triage_summary.json").write_text(json.dumps(payload, indent=2), encoding="utf-8")
    (results_dir / "b3_resource_ledger.json").write_text(json.dumps(ledger_dict, indent=2), encoding="utf-8")
    print(f"B3 Temporal Law Triage complete. comm02_cpu={snap['elapsed_cpu_s']:.2f}s rss={snap['process_rss_gib']:.3f}GiB")


if __name__ == "__main__":
    main()
