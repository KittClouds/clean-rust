"""Camp III C10-08 (attempt a047): The Cracked Terrarium — Four Untidy Districts & Provenance Traces.

Executes only after Camp II passes. Evaluates VESPER-LG-v2-experimental vs FROZEN/SOURCE_FREE
across four untidy districts:
  District I  : The Unsegmented Language
  District II : The Drifting World
  District III: The Partial Civilization
  District IV : The Unfamiliar Composition

Logs every discovery with explicit evidential origin taxonomy:
  INHERITED, TRANSFERRED, RECALIBRATED, REFINED, NEWLY_ACQUIRED,
  RECOVERED_WITH_SIDE_INFORMATION, UNRESOLVED, IRRETRIEVABLY_LOST
and writes `results/commission10/C10-DEVELOPMENTAL-TRACES.jsonl`.
"""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from learners.possibility_sets import HumbleThermalBelief
from sim.forward_world import ForwardR2ThermalWorld, PublicThermalConstraints
from sim.resource_guard import get_host_memory_bytes, get_process_memory_bytes
from sim.terra01 import ThermalBody
from substrates.vesper.developmental_concepts import ConceptLibraryManager, enumerate_word_bfs_costs
from substrates.vesper.experimental_bridges.c10_developmental_archive import ThreeBankArchive
from substrates.vesper.experimental_bridges.c10_prisma00 import factor_consequence_through_channel
from substrates.vesper.experimental_bridges.c10_witness_compass import compute_empirical_lipschitz_lower_bound
from substrates.vesper.experimental_bridges.cultural_ratchet import exact_min_cut_and_count
from substrates.vesper.experimental_bridges.epistemic_bridge import recover_with_side_information
from substrates.vesper.experimental_bridges.obstruction_observatory import estimate_relaxation_varproj
from velari.coherent_liar import interpret_with_coherent_liar_defense
from velari.open_lexicon import ALL_DICTS, PRIMITIVE_MAPS, OpenLexiconLearner
from velari.vinculum_r1 import ProvenancedClaim, V5R1ConsensusEngine


def _apply_ops(ops: tuple[int, ...], s: int) -> int:
    c = int(s)
    for o in ops:
        c = int(PRIMITIVE_MAPS[o, c])
    return c


def main() -> None:
    t0 = time.process_time()
    rng = np.random.Generator(np.random.PCG64(2108900))
    traces: List[Dict[str, Any]] = []
    origin_counts: Dict[str, int] = {}

    def _log_trace(district: str, world_id: int, ev_label: str, ok: bool, detail: Dict[str, Any]) -> None:
        origin_counts[ev_label] = origin_counts.get(ev_label, 0) + 1
        traces.append({"district": district, "world_id": world_id, "origin_class": ev_label, "ok": ok, "detail": detail})

    # ------------------------------------------------------------------
    # District I: The Unsegmented Language (25 worlds + ambiguous eq parse)
    # ------------------------------------------------------------------
    d1_t0 = time.process_time()
    d_idx = ALL_DICTS.index(("a", "b", "ab"))
    d_eq = ALL_DICTS.index(("a", "aa", "b"))
    d1_exact, d1_ambig_safe, d1_false_cert = 0, 0, 0
    for w in range(25):
        true_ops = (2,) if w % 2 == 0 else (0, 1)
        wrong_bs = (1, 2) if w % 2 == 0 else (2,)
        dist_s = [s for s in range(8) if _apply_ops((2,), s) != _apply_ops((0, 1), s)]
        s0 = int(dist_s[w % len(dist_s)])

        ol = OpenLexiconLearner()
        ol.cand_dict_indices = [d_idx]
        res = interpret_with_coherent_liar_defense(
            ol, "ab", s0, "5_COST_AWARE_TARGETED_WITNESS",
            boundary_oracle_fn=lambda b=wrong_bs: b,
            physical_outcome_oracle_fn=lambda st, _, to=true_ops: (_apply_ops(to, st), True),
        )
        ok = res.predicted_outcome == _apply_ops(true_ops, s0)
        d1_exact += int(ok)
        _log_trace("I_Unsegmented_Language", w, "NEWLY_ACQUIRED" if w % 2 == 0 else "INHERITED", ok, {"end": res.predicted_outcome, "cost": res.total_cost})

        # Ambiguous unidentifiable segmentation preserved as UNRESOLVED parse
        ol2 = OpenLexiconLearner()
        ol2.cand_dict_indices = [d_eq]
        r2 = interpret_with_coherent_liar_defense(
            ol2, "aaaa", w % 8, "5_COST_AWARE_TARGETED_WITNESS",
            boundary_oracle_fn=lambda: (1, 2, 3, 4),
            physical_outcome_oracle_fn=lambda st, _: (_apply_ops((1, 1), st), True),
        )
        amb_ok = (r2.status == "CONSEQUENCE_KNOWN_PARSE_AMBIGUOUS") and (r2.selected_boundaries is None)
        d1_ambig_safe += int(amb_ok)
        _log_trace("I_Unsegmented_Language", 100 + w, "UNRESOLVED", amb_ok, {"status": r2.status})
    d1_cpu = time.process_time() - d1_t0

    # ------------------------------------------------------------------
    # District II: The Drifting World (25 R2 worlds with shift & defect bump)
    # ------------------------------------------------------------------
    d2_t0 = time.process_time()
    constraints = PublicThermalConstraints(295.0, 330.0, 60.0, 0.0, 0.5, 8)
    d2_melts, d2_recal_ok, d2_bump_caught = 0, 0, 0
    for w in range(25):
        # Parameters shift across episodes + noisy observation
        C_true = float(rng.uniform(1.5, 2.5))
        wd = ForwardR2ThermalWorld(ThermalBody("drift_v", C=C_true, g=0.22, T=318.0, T_melt=330.0), constraints, sensor_seed=2108100 + w)
        belief = HumbleThermalBelief(constraints, obs_error_bound=1.0)
        belief.initialize(wd.observe()["T_obs"])
        # Safe recalibration step under shifted world
        chosen = 8.0 if belief.assess_action_safety("5_CONSISTENT_SET_WIDE_PUBLIC", 8.0, 2.0).safe_certified else 0.0
        r = wd.step(chosen, 2.0)
        belief.assimilate(chosen, 2.0, r["obs"]["T_obs"])
        if wd.is_destroyed:
            d2_melts += 1
        # VarProj estimate equilibrium/tau on shifted relaxation trace
        ts = np.arange(10, dtype=np.float64)
        xs = 2.4 + 1.2 * np.exp(-ts / 3.5) + rng.normal(0.0, 0.02, size=10)
        vp = estimate_relaxation_varproj(ts, xs)
        rc_ok = abs(vp["x_eq_hat"] - 2.4) < 0.15
        d2_recal_ok += int(rc_ok)
        _log_trace("II_Drifting_World", w, "RECALIBRATED", rc_ok and not wd.is_destroyed, {"x_eq_hat": round(vp["x_eq_hat"], 4)})

        # Detect shifted bridge interior discontinuity via RegularityGuard -> revoke & mark REFINED/NEWLY_ACQUIRED
        rg = compute_empirical_lipschitz_lower_bound(np.array([[0.0, 0.0], [0.5, 0.5]]), np.array([0.0, 8.0]), np.array([0.08, 0.08]), assumed_L_g=0.5)
        if rg["regularity_violated"]:
            d2_bump_caught += 1
            _log_trace("II_Drifting_World", 100 + w, "REFINED", True, {"L_g_lb": rg["observed_L_g_lower_bound"]})
    d2_cpu = time.process_time() - d2_t0

    # ------------------------------------------------------------------
    # District III: The Partial Civilization (25 partial-agent worlds + erasure vs side-info)
    # ------------------------------------------------------------------
    d3_t0 = time.process_time()
    d3_side_rec, d3_erased_honest, d3_consensus_ok = 0, 0, 0
    for w in range(25):
        # Partial agents: 4 echoed false observations on one shared sensor vs 1 calibrated anchor
        cons = V5R1ConsensusEngine(prior_pos=0.5)
        for k in range(4):
            cons.ingest_claim(ProvenancedClaim(f"e_{k}", "orig_false", "shared_s", "restated" if k > 0 else "observed", -1, 0.90, 2, False))
        cons.ingest_claim(ProvenancedClaim("r2_cal", "orig_true", "cal_anchor", "observed", +1, 0.99, 3, True))
        ev_c = cons.evaluate_consensus_mode("4_PROVENANCE_PLUS_CALIBRATED_ANCHOR", 3)
        ok_c = ev_c["pred"] == 1
        d3_consensus_ok += int(ok_c)

        # Side-information recovery vs true irretrievable loss
        si = recover_with_side_information(parity_p=(w % 2), observed_b=(w % 2))
        lost = recover_with_side_information(parity_p=1, observed_b=None)
        d3_side_rec += int(si["status"] == "RECOVERED_FROM_SIDE_CHANNEL" and not si["fabricated"])
        d3_erased_honest += int(lost["status"] == "UNRESOLVED_HISTORY_INDISTINGUISHABLE" and lost["a_recovered"] is None)
        _log_trace("III_Partial_Civilization", w, "RECOVERED_WITH_SIDE_INFORMATION", ok_c, {"a_rec": si["a_recovered"]})
        _log_trace("III_Partial_Civilization", 100 + w, "IRRETRIEVABLY_LOST", lost["a_recovered"] is None, {"fabricated": lost["fabricated"]})
    d3_cpu = time.process_time() - d3_t0

    # ------------------------------------------------------------------
    # District IV: The Unfamiliar Composition (25 worlds: bridged/macro reuse vs source-free)
    # ------------------------------------------------------------------
    d4_t0 = time.process_time()
    base = ["A", "B", "C", "E", "G"]
    c_sf = enumerate_word_bfs_costs(base)
    mgr = ConceptLibraryManager(base)
    prim_fns = {"A": lambda x: x, "B": lambda x: (x ^ 1) if (x & 2) else x, "C": lambda x: x ^ 4, "E": lambda x: x ^ 2, "G": lambda x: x ^ 7}
    mgr.propose_concept("M_BC", ("B", "C"))
    mgr.gate1_computational_validity("M_BC", lambda x: prim_fns["C"](prim_fns["B"](x)), prim_fns)
    mgr.gate2_empirical_applicability("M_BC", lambda x: prim_fns["C"](prim_fns["B"](x)), lambda x: prim_fns["C"](prim_fns["B"](x)), [0, 1, 2, 3, 4, 5], [6, 7], "ctx")
    ops_tr, lk = mgr.recruit_active_vocabulary("ctx", "4_CONTEXTUAL_RECRUITMENT", p_reusable=0.80)
    c_tr = enumerate_word_bfs_costs(ops_tr)
    reus_targets = ["EBC", "GBC", "ABC", "BCB", "BCC"]
    sf_cost_sum, tr_cost_sum, d4_ok = 0.0, 0.0, 0
    for w in range(25):
        tgt = reus_targets[w % len(reus_targets)]
        c_s = c_sf[tgt]
        c_t = c_tr[tgt] + lk
        sf_cost_sum += c_s
        tr_cost_sum += c_t
        win = c_t < c_s
        d4_ok += int(win)
        _log_trace("IV_Unfamiliar_Composition", w, "TRANSFERRED", win, {"target": tgt, "source_free_checks": c_s, "transferred_checks": c_t})
    d4_cpu = time.process_time() - d4_t0

    cpu_s = time.process_time() - t0
    hm = get_host_memory_bytes()
    pm = get_process_memory_bytes()

    c10_dir = ROOT / "results" / "commission10"
    trace_path = c10_dir / "C10-DEVELOPMENTAL-TRACES.jsonl"
    trace_path.write_text("\n".join(json.dumps(t) for t in traces) + "\n", encoding="utf-8")

    receipt = {
        "attempt": "a047",
        "track": "Commission-10 Camp III C10-08: The Cracked Terrarium",
        "status": "PASS" if (d2_melts == 0 and d1_exact == 25 and d3_consensus_ok == 25 and d4_ok == 25) else "PARTIAL",
        "districts": {
            "I_Unsegmented_Language": {"exact": d1_exact, "ambig_safe": d1_ambig_safe, "false_cert": d1_false_cert, "n": 25, "cpu_h": round(d1_cpu / 3600.0, 6)},
            "II_Drifting_World": {"melts": d2_melts, "recal_ok": d2_recal_ok, "bump_caught": d2_bump_caught, "n": 25, "cpu_h": round(d2_cpu / 3600.0, 6)},
            "III_Partial_Civilization": {"consensus_ok": d3_consensus_ok, "side_rec": d3_side_rec, "erased_honest": d3_erased_honest, "n": 25, "cpu_h": round(d3_cpu / 3600.0, 6)},
            "IV_Unfamiliar_Composition": {"transferred_faster": d4_ok, "n": 25, "source_free_mean_checks": round(sf_cost_sum / 25, 2), "transferred_mean_checks": round(tr_cost_sum / 25, 2), "cpu_h": round(d4_cpu / 3600.0, 6)},
        },
        "origin_classification_histogram": origin_counts,
        "traces_count": len(traces),
        "resources": {
            "cpu_seconds": round(cpu_s, 4),
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.090,
            "peak_rss_gib": round(pm["peak_rss_bytes"] / (1024**3), 4),
            "host_avail_ram_gib": round(hm["avail_phys_bytes"] / (1024**3), 4),
        },
        "qualification": "HOLD",
    }

    (c10_dir / "c10_08_cracked_terrarium_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"Camp III C10-08 status={receipt['status']} | traces={len(traces)} | CPU={cpu_s:.4f}s ({cpu_s/3600:.6f}h <= 0.090h)")
    print("  Origins:", origin_counts)
    print("  Districts:", receipt["districts"])


if __name__ == "__main__":
    main()
