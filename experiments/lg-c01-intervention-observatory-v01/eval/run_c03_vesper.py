"""C03-01 VESPER-01 Substrate Qualification & Controls (attempt a011).

Hard cap: <= 0.250 CPU core-hours.
Tests: EIDOLON/NEXUS/LITHOS separation, role-reversal identity retention, reversible
transactions, causal scar reconstruction without destroying unrelated laws, competing
hypotheses, hypothetical transactions, and fixed-graph / oracle controls.
"""

from __future__ import annotations

import itertools
import json
import sys
import time
from pathlib import Path
from typing import Any, Dict

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import ResourceEnvelope, ResourceLedger, configure_single_thread_blas

configure_single_thread_blas()

import numpy as np

from substrates.vesper.vesper01 import NexusHypothesis, Vesper01Substrate


def main() -> None:
    m_path = ROOT / "results" / "commission04" / "c03_00_metrology_receipt.json"
    if not m_path.exists() or json.loads(m_path.read_text(encoding="utf-8")).get("status") != "PASS":
        print("ERROR: C03-00 gate must PASS before C03-01.", file=sys.stderr)
        sys.exit(2)

    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=0.250, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.check_guards("c03_01_launch")

    rng = np.random.Generator(np.random.PCG64(30100))
    v = Vesper01Substrate(obs_dim=8, delta=0.01)

    # 1. Role-reversal & directed identity retention (A->B != B->A)
    v.ingest_observation([1] * 8, 1.0, context_tag="rel", rel_triples=[("contains", "box", "crystal"), ("heats", "heater", "vial")])
    v.discover_local_factors([], context_tag="rel")
    role_ok = v.query_directed_relation("contains", "box", "crystal") and (not v.query_directed_relation("contains", "crystal", "box"))

    # 2. Reversible transaction rollback test
    v.begin_tx()
    v.nexus_edges[("contains", "crystal", "box")] = 99
    assert v.query_directed_relation("contains", "crystal", "box")
    v.rollback_tx()
    rollback_ok = not v.query_directed_relation("contains", "crystal", "box")

    # 3. Unrelated LITHOS law + Causal Scar reconstruction
    # Law 1 (unrelated): y = x0 * x1
    cands_2 = [(i, j) for i in range(8) for j in range(i + 1, 8)]
    for _ in range(48):
        x = rng.choice([-1, 1], size=8)
        v.ingest_observation(x, float(x[0] * x[1]), context_tag="law_A")
    hyps_a = v.discover_local_factors(cands_2, context_tag="law_A")
    lit_a = v.promote_to_lithos("fac_0_1", min_evidence=16)

    # Law 2 (scarred): initially y = x2 * x3, then world shifts to y = -x4 * x5!
    for _ in range(48):
        x = rng.choice([-1, 1], size=8)
        v.ingest_observation(x, float(x[2] * x[3]), context_tag="law_B_old")
    v.discover_local_factors(cands_2, context_tag="law_B_old")
    lit_b_old = v.promote_to_lithos("fac_2_3", min_evidence=16)

    for _ in range(48):
        x = rng.choice([-1, 1], size=8)
        v.ingest_observation(x, float(-x[4] * x[5]), context_tag="law_B_new")
    recon = v.retract_and_reconstruct("fac_2_3", new_context_tag="law_B_new", candidate_supports=cands_2)
    scar_ok = (
        lit_a is not None
        and lit_b_old is not None
        and (not v.lithos_active["LITHOS_fac_2_3"])
        and v.lithos_active["LITHOS_fac_0_1"]
        and ("LITHOS_fac_4_5" in recon["newly_promoted"])
    )

    # 4. Competing hypotheses ambiguity abstention
    v_amb = Vesper01Substrate(obs_dim=4)
    h1 = NexusHypothesis("h_C2", "thermal_param", (), 2.0, ("C",), 4, 0.9, 0.1)
    h2 = NexusHypothesis("h_C1", "thermal_param", (), 1.0, ("C",), 4, 0.9, 0.1)
    v_amb.register_competing_hypotheses(h1, h2)
    pred_amb, status_amb = v_amb.predict_parity([1, 1, 1, 1])
    ambig_ok = (pred_amb is None) and (status_amb == "ABSTAIN_COMPETING_HYPOTHESES")

    # 5. Hypothetical transaction isolation
    base_edges = {("in", "vial", "box"): True}
    imag = v.imagine_transaction(base_edges, [("add", "in", "box", "vault"), ("remove", "in", "vial", "box")])
    imag_ok = (imag["provenance"] == "imagined") and (("in", "vial", "box") in base_edges) and (imag["final_edge_count"] == 1)

    # 6. Fixed-graph reference vs VESPER-01 vs Oracle-structure ceiling on shifted Law B
    # Fixed-graph keeps fac_2_3 (0% on -x4*x5? 50% random!) while VESPER-01 reconstructs fac_4_5 (100%!)
    X_test = rng.choice([-1, 1], size=(200, 8))
    y_test = -X_test[:, 4] * X_test[:, 5]
    fixed_preds = X_test[:, 2] * X_test[:, 3]
    vesper_preds = np.array([v.predict_parity(row)[0] for row in X_test])
    oracle_preds = -X_test[:, 4] * X_test[:, 5]

    snap = ledger.check_guards("c03_01_complete")
    checks = {
        "role_reversal_asymmetric_preserved": role_ok,
        "reversible_tx_rollback": rollback_ok,
        "causal_scar_preserves_unrelated_lithos": scar_ok,
        "competing_hypotheses_abstains": ambig_ok,
        "hypothetical_tx_isolated": imag_ok,
    }
    receipt = {
        "campaign": "LG-C01",
        "commission": "Commission-04",
        "branch": "C03-01",
        "substrate": "VESPER-01",
        "attempt": "a011",
        "status": "PASS" if all(checks.values()) else "HOLD_FAILED",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "checks": checks,
        "reconstruction_trace": recon,
        "controls_acc_on_shifted_law": {
            "fixed_graph_ref_acc": round(float(np.mean(fixed_preds == y_test)), 4),
            "vesper01_reconstructed_acc": round(float(np.mean(vesper_preds == y_test)), 4),
            "oracle_structure_ceiling_acc": round(float(np.mean(oracle_preds == y_test)), 4),
        },
        "vesper_memory_bytes": v.memory_bytes(),
        "vesper_peak_temp_bytes": v.peak_temp_alloc_bytes,
        "resource_ledger": ledger.to_dict(),
    }
    out_dir = ROOT / "results" / "commission04"
    (out_dir / "c03_01_vesper_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"C03-01 VESPER-01: {receipt['status']} | controls={receipt['controls_acc_on_shifted_law']} | CPU={snap['elapsed_cpu_s']:.2f}s | mem={v.memory_bytes()}B")
    if receipt["status"] != "PASS":
        sys.exit(1)


if __name__ == "__main__":
    main()
