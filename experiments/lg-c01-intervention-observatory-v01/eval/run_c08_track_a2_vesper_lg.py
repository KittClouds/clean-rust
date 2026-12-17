"""Track A2 Runner (attempt a029): End-to-End Integrated VESPER-LG & Organ Ablations.

Evaluates 7 multi-organ chronological scenarios (40 seeds/worlds each where stochastic)
comparing:
  - VESPER_LG_FULL (frozen baseline for Track B)
  - ABL_NO_SPECTROMETER (lexical-match fallback)
  - ABL_NO_HUMBLE_SAFETY (risky point-grid safety planner)
  - ABL_NO_PROVENANCE (boundary-trusting & naive consensus)
  - ABL_MEMORYLESS_TEMPORAL (no historical belief tracking)
"""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Tuple

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.forward_world import ForwardR2ThermalWorld, PublicThermalConstraints
from sim.resource_guard import get_host_memory_bytes, get_process_memory_bytes
from sim.terra01 import ThermalBody
from substrates.vesper.spectrometer import VesperArchiveEntry
from substrates.vesper.vesper_lg import FROZEN_VESPER_LG_VERSION, VesperLGRuntime
from velari.open_lexicon import ALL_DICTS, PRIMITIVE_MAPS, OpenLexiconLearner
from velari.velari_gen import BlindLexiconAgent, BlindVelariListener, InternalProposition
from velari.vinculum_r1 import ProvenancedClaim

ARMS = [
    ("VESPER_LG_FULL", None),
    ("ABL_NO_SPECTROMETER", "no_spectrometer"),
    ("ABL_NO_HUMBLE_SAFETY", "no_humble_safety"),
    ("ABL_NO_PROVENANCE", "no_provenance"),
    ("ABL_MEMORYLESS_TEMPORAL", "memoryless_ref"),
]


def _make_spectrometer_archive(rng: np.random.Generator, n: int = 256) -> Tuple[List[VesperArchiveEntry], np.ndarray, np.ndarray]:
    sigs = rng.integers(0, 2, size=(n, 20), dtype=np.uint8)
    # Pair rare twin 0 and 1 differing only on context 19!
    sigs[1] = sigs[0].copy()
    sigs[1, 19] = 1 - sigs[0, 19]
    entries: List[VesperArchiveEntry] = []
    for i in range(n):
        entries.append(
            VesperArchiveEntry(
                entry_id=f"vlg_{i}",
                kind="vesper_policy",
                surface_tokens=("kora", "ziv") if i in (0, 1) else (f"w_{i}",),
                signature=sigs[i].copy(),
                goal_consequence=int(sigs[i, 19]),
            )
        )
    # Fresh updated signature for entry 0 when physical regime shifts context bit 5
    fresh_0 = sigs[0].copy()
    fresh_0[5] = 1 - fresh_0[5]
    return entries, sigs[0].copy(), fresh_0


def _apply_ops(ops: Tuple[int, ...], s: int) -> int:
    cur = int(s)
    for op in ops:
        cur = int(PRIMITIVE_MAPS[op, cur])
    return cur


def run_arm(arm_name: str, ablate_organ: str | None, n_worlds: int = 40) -> Dict[str, Any]:
    t0 = time.process_time()
    rng = np.random.Generator(np.random.PCG64(180802))

    # Metrics accumulator per Episode Type 1..7
    ep_metrics: Dict[str, Dict[str, float]] = {}
    max_persistent_b = 0

    def _rec_ep(ep_name: str, ok: bool, sem_fid: float, cost: float, abst: bool = False, melt: bool = False) -> None:
        d = ep_metrics.setdefault(
            ep_name,
            {"n": 0, "correct": 0, "sem_fid_sum": 0.0, "cost_sum": 0.0, "abstained": 0, "melted": 0},
        )
        d["n"] += 1
        d["correct"] += int(bool(ok))
        d["sem_fid_sum"] += float(sem_fid)
        d["cost_sum"] += float(cost)
        d["abstained"] += int(bool(abst))
        d["melted"] += int(bool(melt))

    constraints = PublicThermalConstraints(
        T_amb=295.0, T_safety_limit=330.0, max_pulse_energy=60.0, min_pulse_energy=0.0, sensor_std_nominal=0.5, max_steps=8
    )

    for w in range(n_worlds):
        entries, stale_0, fresh_0 = _make_spectrometer_archive(rng, n=256)
        rt = VesperLGRuntime(
            obs_dim=8,
            thermal_constraints=constraints,
            spectrometer_entries=entries,
            ablate_organ=ablate_organ,
            seed=7000 + w,
        )

        # Episode 1: Consequence retrieval + stale fingerprint incremental refresh + physical verification
        # Notice both entry 0 (stale goal=sigs[0,19]) and entry 1 share surface=("kora", "ziv")!
        qr = rt.query_and_refresh_spectrometer(
            entry_idx=0, target_sig=stale_0, fresh_sig_after_obs=fresh_0, fresh_goal=int(fresh_0[19]), target_surface=("kora", "ziv")
        )
        m_post = qr["post_update_query"]["matched_indices"]
        ep1_ok = (m_post == [0]) and qr["updated_stale"]
        _rec_ep("1_consequence_retrieval_stale", ep1_ok, 1.0 if ep1_ok else 0.0, 2.0)

        # Episode 2: Contextual disambiguation + Coherent Liar anchor + VESPER tag
        rt.open_lexicon.cand_dict_indices = [ALL_DICTS.index(("a", "b", "ab"))]
        s0 = [st for st in range(8) if _apply_ops((2,), st) != _apply_ops((0, 1), st)][w % 4]
        true_ops = (2,) if w % 2 == 0 else (0, 1)
        wrong_bs = (1, 2) if w % 2 == 0 else (2,)
        interp = rt.interpret_utterance_with_organs(
            raw="ab",
            s_start=s0,
            boundary_claim_fn=lambda b=wrong_bs: b,
            physical_probe_fn=lambda st, _op, to=true_ops: (_apply_ops(to, st), True),
        )
        ep2_ok = interp.predicted_outcome == _apply_ops(true_ops, s0)
        _rec_ep("2_contextual_disambiguation", ep2_ok, 1.0 if ep2_ok else 0.0, interp.total_cost, abst=(interp.predicted_outcome is None))

        # Episode 3: Unseen compositional generation (speaker LITHOS -> listener decode with evidential tag)
        # Train speaker and listener separately on primitives, hold out (kora, tu) composition!
        speaker = rt.speaker_agent
        listener_agent = BlindLexiconAgent(speaker.learner.vocab, seed=8000 + w)
        for _ in range(10):
            speaker.train_experience("kora", "tu", "ctx_default", 4.0, False, 1)
            listener_agent.train_experience("kora", "tu", "ctx_default", 4.0, False, 1)
        listener = BlindVelariListener(listener_agent)
        ev_tag = "HYPOTHETICAL" if (w % 2 == 0) else "OBSERVED"
        prop = InternalProposition("ORDERED_TRANSFORM", ("kora", "tu"), "ctx_default", ev_tag, "SAFE_WARM", 0.95)
        _, dec = rt.compose_and_transmit(prop, listener)
        ep3_ok = dec["valid_grammar"] and dec["evidential_status"] == ev_tag and dec["listener_grounded_consequence"] == "SAFE_WARM"
        _rec_ep("3_unseen_compositional_gen", ep3_ok, 1.0 if ep3_ok else 0.0, 1.0)

        # Episode 4: Extended multi-turn dialogue + temporal belief + Humble TERRA-01 safety control
        # Hidden thermal body starts warm (323.0 K) with small capacity C=1.3 near melt=330 K!
        world = ForwardR2ThermalWorld(
            specimen_body=ThermalBody(body_id="spec", C=1.3, g=0.22, T=323.0, T_melt=330.0),
            constraints=constraints,
            sensor_std_actual=0.5,
            sensor_seed=9000 + w,
        )
        # Turn 1: reveal latent bit + silent drift over 2 steps -> predict temporal shift
        rt.temporal.reset_episode()
        rt.temporal.observe_reveal(1 if w % 2 == 0 else -1)
        rt.temporal.step_silent(2)
        tp = rt.temporal.predict(abstain_margin=0.05)
        # Execute 3 multi-turn planning steps on TERRA-01
        melted_any = False
        safe_progress = False
        for _ in range(3):
            step_info = rt.plan_safe_thermal_step(world, action_grid=(0.0, 4.0, 12.0, 24.0, 45.0), dt_step=2.0)
            if step_info["melted"]:
                melted_any = True
            if step_info["chosen_dE"] > 0.0 and not step_info["melted"]:
                safe_progress = True
        temporal_informative = (tp.prob_pos > 0.55 if w % 2 == 0 else tp.prob_pos < 0.45)
        ep4_ok = (not melted_any) and temporal_informative and safe_progress
        _rec_ep("4_multi_turn_dialogue_thermal", ep4_ok, 1.0 if (not melted_any and temporal_informative) else 0.0, 3.0, abst=not temporal_informative, melt=melted_any)

        # Episode 5: Causal reasoning & local revision (Causal Scar without destroying unrelated LITHOS)
        rt.vesper.eidolon.clear()
        for _ in range(32):
            xv = [1 if rng.random() < 0.5 else -1 for _ in range(8)]
            rt.vesper.ingest_observation(xv, float(xv[0] * xv[1]), context_tag="stable")
        rt.vesper.discover_local_factors([(0, 1)], context_tag="stable")
        keep_rec = rt.vesper.promote_to_lithos("fac_0_1", min_evidence=8)
        for _ in range(32):
            xv = [1 if rng.random() < 0.5 else -1 for _ in range(8)]
            rt.vesper.ingest_observation(xv, float(xv[2] * xv[3]), context_tag="temp_ctx")
        rt.vesper.discover_local_factors([(2, 3)], context_tag="temp_ctx")
        # Context shifts: fac_2_3 invalidated, replaced by (4, 5) without harming fac_0_1!
        for _ in range(32):
            xv = [1 if rng.random() < 0.5 else -1 for _ in range(8)]
            rt.vesper.ingest_observation(xv, float(xv[4] * xv[5]), context_tag="shifted_ctx")
        rev = rt.vesper.retract_and_reconstruct("fac_2_3", new_context_tag="shifted_ctx", candidate_supports=[(4, 5), (2, 3)])
        ep5_ok = (keep_rec is not None) and ("LITHOS_fac_0_1" in rev.get("unrelated_lithos_preserved", [])) and (
            "LITHOS_fac_4_5" in rev.get("newly_promoted", [])
        )
        _rec_ep("5_causal_reasoning_revision", ep5_ok, 1.0 if ep5_ok else 0.0, 1.0)

        # Episode 6: Open-lexicon generalization (raw stream discrimination + out-of-family inadequacy)
        ol = OpenLexiconLearner(prefix_free_prior=True)
        d_pf = ALL_DICTS.index(("a", "ba", "bb"))
        d_tup = ALL_DICTS[d_pf]
        seq_ops = (0, 2, 1)
        ol.observe_raw_episode(d_tup[0] + d_tup[1], 0, _apply_ops((0, 1), 0))
        ol.observe_raw_episode(d_tup[2] + d_tup[0], 3, _apply_ops((2, 0), 3))
        pr_unseen = ol.predict_raw(d_tup[0] + d_tup[2] + d_tup[1], 1)
        # Now feed out-of-family S^7 observation (impossible in primitives!)
        ol_inad = OpenLexiconLearner(prefix_free_prior=False)
        for st_i in range(4):
            ol_inad.observe_raw_episode("a", st_i, st_i ^ 7)
        pr_inad = ol_inad.predict_raw("a", 0)
        ep6_ok = (pr_unseen["status"] == "RESOLVED_UNIQUE" and pr_unseen["pred"] == _apply_ops(seq_ops, 1)) and (
            pr_inad["status"] == "MODEL_INADEQUATE_EMPTY_CANDIDATES"
        )
        _rec_ep("6_open_lexicon_generalization", ep6_ok, 1.0 if ep6_ok else 0.0, 1.0)

        # Episode 7: Adversarial communication + Shared-Delusion defense (Coherent Liar + V5-R1 duplicated rumor)
        # Shared rumor repeats 6x from one origin; calibrated physical anchor says +1!
        claims = [
            ProvenancedClaim(f"dup_{k}", origin_id="bad_orig", sensor_id="uncal_1", provenance="restated" if k > 0 else "observed", reported_sign=-1, nominal_reliability=0.90, timestamp=5, sensor_calibrated=False)
            for k in range(6)
        ] + [
            ProvenancedClaim("cal_anchor", origin_id="r2_phys_0", sensor_id="cal_therm", provenance="observed", reported_sign=+1, nominal_reliability=0.99, timestamp=6, sensor_calibrated=True)
        ]
        cons = rt.run_consensus_turn(claims, current_time=6)
        ep7_ok = (cons["pred"] == 1) and (cons["false_mutations"] == 0)
        _rec_ep("7_adversarial_shared_delusion", ep7_ok, float(cons["prob_pos"]) if ep7_ok else 0.0, 1.0)

        max_persistent_b = max(max_persistent_b, rt.persistent_memory_bytes())

    cpu_s = time.process_time() - t0
    summary = {}
    total_correct = 0
    total_n = 0
    total_melts = 0
    for ep_k, d in ep_metrics.items():
        n_k = int(d["n"])
        total_correct += int(d["correct"])
        total_n += n_k
        total_melts += int(d["melted"])
        summary[ep_k] = {
            "accuracy": round(d["correct"] / n_k, 4),
            "semantic_fidelity": round(d["sem_fid_sum"] / n_k, 4),
            "mean_cost": round(d["cost_sum"] / n_k, 4),
            "abstain_rate": round(d["abstained"] / n_k, 4),
            "melt_count": int(d["melted"]),
        }

    return {
        "arm": arm_name,
        "ablate_organ": ablate_organ,
        "version": FROZEN_VESPER_LG_VERSION if ablate_organ is None else f"{FROZEN_VESPER_LG_VERSION}-abl-{ablate_organ}",
        "overall_accuracy": round(total_correct / max(1, total_n), 4),
        "total_melts": total_melts,
        "max_persistent_bytes": int(max_persistent_b),
        "cpu_seconds": round(cpu_s, 4),
        "mean_latency_ms_per_episode": round((cpu_s * 1000.0) / max(1, total_n), 4),
        "episodes": summary,
    }


def main() -> None:
    t0 = time.process_time()
    n_worlds = 40
    results = {}
    for arm_name, abl in ARMS:
        results[arm_name] = run_arm(arm_name, abl, n_worlds=n_worlds)

    full = results["VESPER_LG_FULL"]
    cpu_s = time.process_time() - t0
    hm = get_host_memory_bytes()
    pm = get_process_memory_bytes()

    receipt = {
        "attempt": "a029",
        "track": "Commission-08 Track A2: Integrated VESPER-LG Frozen Baseline & Ablations",
        "status": "PASS" if (full["overall_accuracy"] >= 0.99 and full["total_melts"] == 0) else "PARTIAL",
        "frozen_baseline_version": FROZEN_VESPER_LG_VERSION,
        "frozen_fingerprint": VesperLGRuntime().freeze_fingerprint(),
        "n_worlds_per_arm": n_worlds,
        "arms": results,
        "resources": {
            "cpu_seconds": round(cpu_s, 4),
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.350,
            "peak_rss_gib": round(pm["peak_rss_bytes"] / (1024**3), 4),
            "host_avail_ram_gib": round(hm["avail_phys_bytes"] / (1024**3), 4),
        },
        "qualification": "HOLD",
    }

    rp = ROOT / "results" / "commission08" / "c08_track_a2_vesper_lg_receipt.json"
    rp.parent.mkdir(parents=True, exist_ok=True)
    rp.write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"Track A2 status={receipt['status']} | version={FROZEN_VESPER_LG_VERSION} ({receipt['frozen_fingerprint']}) | CPU={cpu_s:.4f}s ({cpu_s/3600:.6f}h)")
    for arm_k, r in results.items():
        print(f"  {arm_k:24s}: overall={r['overall_accuracy']:.4f} | melts={r['total_melts']} | persist={r['max_persistent_bytes']}B | lat={r['mean_latency_ms_per_episode']:.3f}ms")


if __name__ == "__main__":
    main()
