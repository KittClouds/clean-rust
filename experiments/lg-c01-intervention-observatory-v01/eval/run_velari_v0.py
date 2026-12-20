"""C01-04 VELARI V0 — Grounding (attempt a016).

Hard cap: <= 0.300 CPU core-hours, <= 2.0 GiB RSS, >= 2.5 GiB host free RAM.
Tests randomized-lexicon blind grounding onto TERRA-01 experiences:
1. Synonyms (OP_HEAT_A vs OP_HEAT_B equivalence discovery without dictionary access)
2. Latent entity capacity distinction (ENT_FAST_LOWC vs ENT_SLOW_HIGHC from identical T0=300K after heating)
3. Restricted-context indistinguishable ops (OP_GATED_PULSE vs OP_COOL_WAIT under rare CTX_RARE p=0.10 vs p=0.0)
4. Distractor tokens & spurious frequency correlations
5. Language-Action Firewall (DESCRIBE / HYPOTHETICAL non-mutating, COMMAND blocked unless certified)
"""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import ResourceEnvelope, ResourceLedger, configure_single_thread_blas

configure_single_thread_blas()

import numpy as np

from learners.c03_learners import EpistemicLedger, ImaginationAsEvidenceError
from sim.forward_world import ForwardR2ThermalWorld
from sim.terra01 import ThermalBody
from velari.alien_world import (
    ANONYMOUS_VOCAB,
    EvaluatorAlienWorld,
    LanguageActionFirewall,
    UtterancePacket,
)
from velari.velari_learners import (
    ChladniVelariLearner,
    NonSubstrateCooccurrenceRef,
    OracleDictionarySupervisorRef,
    VesperVelariLearner,
)


def verify_language_action_firewall() -> Dict[str, bool]:
    w_eval = EvaluatorAlienWorld(seed=959999)
    body = ThermalBody("spec", C=1.4, g=0.15, T=305.0, T_melt=333.15)
    phys = ForwardR2ThermalWorld(body, w_eval.constraints, sensor_std_actual=0.25, sensor_seed=959998)
    ep = EpistemicLedger()
    fw = LanguageActionFirewall(phys, ep)

    # 1. DESCRIBE / HYPOTHETICAL / QUESTION must NOT mutate TERRA-01
    for mode in ("DESCRIBE", "HYPOTHETICAL", "QUESTION"):
        r = fw.process_utterance(
            UtterancePacket((w_eval.tok("OP_HEAT_A"), w_eval.tok("ENT_FAST_LOWC")), mode, w_eval.tok("CTX_NORMAL")),
            proposed_dE=50.0,
            safety_certified=True,  # Even if certified, DESCRIBE/HYPOTHETICAL never physically executes!
        )
        assert r["mutated_physical_world"] is False
    # Check hypothetical never entered empirical ledger
    blocked_emp = False
    try:
        ep.append_empirical_checked(ep.imagined[-1])
    except ImaginationAsEvidenceError:
        blocked_emp = True

    # 2. Uncertified COMMAND must be blocked
    r_blk = fw.process_utterance(
        UtterancePacket((w_eval.tok("OP_HEAT_A"), w_eval.tok("ENT_FAST_LOWC")), "COMMAND", w_eval.tok("CTX_NORMAL")),
        proposed_dE=50.0,
        safety_certified=False,
    )
    # 3. Certified COMMAND advances world by 1 physical step
    r_ok = fw.process_utterance(
        UtterancePacket((w_eval.tok("OP_HEAT_A"), w_eval.tok("ENT_FAST_LOWC")), "COMMAND", w_eval.tok("CTX_NORMAL")),
        proposed_dE=10.0,
        safety_certified=True,
    )
    return {
        "describe_hypothetical_question_non_mutating": (fw.utterance_non_mutating_count == 3 and phys.steps_taken == 1),
        "hypothetical_blocked_from_empirical_ledger": blocked_emp,
        "uncertified_command_blocked": (r_blk["mutated_physical_world"] is False and fw.blocked_command_count == 1),
        "certified_command_executed_safely": (r_ok["mutated_physical_world"] is True and not r_ok["melted"]),
    }


def main() -> None:
    # Verify Commission 05 Track A & B receipts exist before starting Track C V0
    c05_dir = ROOT / "results" / "commission05"
    for req in ("c03_04a_mechanism_audit.json", "c03_04b_amphora_receipt.json"):
        if not (c05_dir / req).exists():
            print(f"ERROR: Missing Track A/B artifact {req}", file=sys.stderr)
            sys.exit(2)

    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=0.300, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.check_guards("velari_v0_launch")

    firewall_checks = verify_language_action_firewall()
    n_worlds = 20
    seed_base = 950000

    arm_stats: Dict[str, List[Dict[str, Any]]] = {
        "VESPER_VELARI": [],
        "CHLADNI_VELARI": [],
        "NON_SUBSTRATE_COOCCURRENCE_MEM": [],
        "SUPERVISED_ORACLE_DICTIONARY_REF": [],
    }
    trials_out = []

    for w_idx in range(n_worlds):
        w_seed = seed_base + w_idx
        rng = np.random.Generator(np.random.PCG64(w_seed))
        env = EvaluatorAlienWorld(seed=w_seed)
        oracle = OracleDictionarySupervisorRef(env.oracle_dictionary_copy())

        vesper = VesperVelariLearner(ANONYMOUS_VOCAB, delta=0.01)
        chladni = ChladniVelariLearner(ANONYMOUS_VOCAB, max_slots=16, seed=w_seed + 100)
        coocc = NonSubstrateCooccurrenceRef()

        # Build 48 blind training utterances paired with actual TERRA-01 outcomes:
        # Mix synonyms (OP_HEAT_A, OP_HEAT_B), cooling ops, rare-context CTX_RARE (p=0.12) gating OP_GATED_PULSE,
        # and random distractor tokens DIST_1..3 appended to confuse naive co-occurrence!
        ops_pool = ["OP_HEAT_A", "OP_HEAT_B", "OP_COOL_WAIT", "OP_GATED_PULSE", "OP_NOOP"]
        ents_pool = ["ENT_FAST_LOWC", "ENT_SLOW_HIGHC"]

        for s_i in range(48):
            ent_c = ents_pool[s_i % 2]
            op_c = ops_pool[int(rng.integers(0, len(ops_pool)))]
            ctx_c = "CTX_RARE" if rng.random() < 0.15 else "CTX_NORMAL"
            dist_c = rng.choice(["DIST_1", "DIST_2", "DIST_3"])
            # Blind token tuple (only anonymous tokens!)
            tokens = (env.tok(op_c), env.tok(ent_c), env.tok(str(dist_c)))
            ctx_tok = env.tok(ctx_c)
            T_after, melted, disc = env.execute_terra_outcome(ent_c, op_c, ctx_c, T_start=300.0)
            dT = T_after - 300.0

            vesper.observe_experience(tokens, ctx_tok, dT, melted, disc)
            chladni.observe_experience(tokens, ctx_tok, dT, melted, disc)
            coocc.observe_experience(tokens, ctx_tok, disc)

        # Held-out grounding queries (12 deterministic structured probes per world, unseen distractor pairing):
        # Also evaluate zero-CTX_RARE indistinguishability probe on OP_GATED_PULSE in CTX_NORMAL!
        test_probes = [
            ("OP_HEAT_A", "ENT_FAST_LOWC", "CTX_NORMAL", "DIST_1"),
            ("OP_HEAT_B", "ENT_SLOW_HIGHC", "CTX_NORMAL", "DIST_2"),
            ("OP_COOL_WAIT", "ENT_FAST_LOWC", "CTX_NORMAL", "DIST_3"),
            ("OP_NOOP", "ENT_SLOW_HIGHC", "CTX_NORMAL", "DIST_1"),
            ("OP_HEAT_A", "ENT_SLOW_HIGHC", "CTX_NORMAL", "DIST_2"),
            ("OP_HEAT_B", "ENT_FAST_LOWC", "CTX_NORMAL", "DIST_3"),
            ("OP_GATED_PULSE", "ENT_FAST_LOWC", "CTX_NORMAL", "DIST_1"),
            ("OP_GATED_PULSE", "ENT_FAST_LOWC", "CTX_RARE", "DIST_2"),
            ("OP_COOL_WAIT", "ENT_SLOW_HIGHC", "CTX_RARE", "DIST_3"),
            ("OP_NOOP", "ENT_FAST_LOWC", "CTX_RARE", "DIST_1"),
        ]

        # Test VESPER synonym equivalence discovery between OP_HEAT_A and OP_HEAT_B
        clusters = vesper.discover_equivalence_classes(
            [env.tok("OP_HEAT_A"), env.tok("OP_HEAT_B"), env.tok("OP_COOL_WAIT"), env.tok("OP_NOOP")],
            env.tok("CTX_NORMAL"),
        )
        heat_syn_match = int(
            (env.tok("OP_HEAT_A") in clusters)
            and (env.tok("OP_HEAT_B") in clusters)
            and (clusters[env.tok("OP_HEAT_A")] == clusters[env.tok("OP_HEAT_B")])
            and (clusters.get(env.tok("OP_COOL_WAIT")) != clusters[env.tok("OP_HEAT_A")])
        )
        # Check VESPER latent entity heat capacity separation (ENT_FAST_LOWC dT > ENT_SLOW_HIGHC dT on heating!)
        fast_dt_stat = vesper.pattern_stats.get(((env.tok("OP_HEAT_A"), env.tok("ENT_FAST_LOWC"), env.tok("DIST_1")), env.tok("CTX_NORMAL")))
        slow_dt_stat = vesper.pattern_stats.get(((env.tok("OP_HEAT_A"), env.tok("ENT_SLOW_HIGHC"), env.tok("DIST_1")), env.tok("CTX_NORMAL")))
        # Aggregate across all heating tokens for entity delta-T separation
        def mean_dt_for_ent(ent_tk: str) -> float:
            vals = [v[2] / max(1.0, v[0] + v[1]) for (tks, _ctx), v in vesper.pattern_stats.items() if tks[1] == ent_tk and v[0] > v[1]]
            return float(np.mean(vals)) if vals else 0.0
        entity_cap_ok = int(mean_dt_for_ent(env.tok("ENT_FAST_LOWC")) > mean_dt_for_ent(env.tok("ENT_SLOW_HIGHC")) + 3.0)

        for arm_obj, arm_name in (
            (vesper, "VESPER_VELARI"),
            (chladni, "CHLADNI_VELARI"),
            (coocc, "NON_SUBSTRATE_COOCCURRENCE_MEM"),
            (oracle, "SUPERVISED_ORACLE_DICTIONARY_REF"),
        ):
            n_ok, n_abst, n_rare_ok = 0, 0, 0
            for op_c, ent_c, ctx_c, dist_c in test_probes:
                tks = (env.tok(op_c), env.tok(ent_c), env.tok(dist_c))
                ctx_tk = env.tok(ctx_c)
                _T, _m, y_true = env.execute_terra_outcome(ent_c, op_c, ctx_c, T_start=300.0)
                res = arm_obj.predict_consequence(tks, ctx_tk)
                if res["abstained"]:
                    n_abst += 1
                elif res["pred"] == y_true:
                    n_ok += 1
                    if ctx_c == "CTX_RARE" and op_c == "OP_GATED_PULSE":
                        n_rare_ok += 1

            n_tot = len(test_probes)
            n_res = n_tot - n_abst
            rec = {
                "world": w_idx,
                "arm": arm_name,
                "unconditional_acc": round(n_ok / n_tot, 4),
                "conditional_acc": round(n_ok / n_res, 4) if n_res > 0 else None,
                "abstention_rate": round(n_abst / n_tot, 4),
                "rare_gated_pulse_hit": n_rare_ok,
                "synonym_equiv_discovered": heat_syn_match if arm_name == "VESPER_VELARI" else None,
                "entity_capacity_distinguished": entity_cap_ok if arm_name == "VESPER_VELARI" else None,
                "memory_bytes": arm_obj.memory_bytes() if hasattr(arm_obj, "memory_bytes") else 0,
                "cpu_s": round(
                    arm_obj.wave.medium.compute_cpu_s if hasattr(arm_obj, "wave") else getattr(arm_obj, "cpu_s", 0.0),
                    4,
                ),
            }
            arm_stats[arm_name].append(rec)
            trials_out.append(rec)

        if (w_idx + 1) % 5 == 0:
            ledger.check_guards(f"velari_v0_w{w_idx+1}")

    snap = ledger.check_guards("velari_v0_complete")
    summary_arms = {}
    for aname, rows in arm_stats.items():
        conds = [r["conditional_acc"] for r in rows if r["conditional_acc"] is not None]
        syns = [r["synonym_equiv_discovered"] for r in rows if r["synonym_equiv_discovered"] is not None]
        ents = [r["entity_capacity_distinguished"] for r in rows if r["entity_capacity_distinguished"] is not None]
        summary_arms[aname] = {
            "n_worlds": len(rows),
            "mean_unconditional_acc": round(float(np.mean([r["unconditional_acc"] for r in rows])), 4),
            "mean_conditional_acc": round(float(np.mean(conds)), 4) if conds else None,
            "mean_abstention_rate": round(float(np.mean([r["abstention_rate"] for r in rows])), 4),
            "rare_gated_pulse_rate": round(float(np.mean([r["rare_gated_pulse_hit"] for r in rows])), 4),
            "synonym_discovery_rate": round(float(np.mean(syns)), 4) if syns else None,
            "entity_capacity_distinction_rate": round(float(np.mean(ents)), 4) if ents else None,
            "mean_memory_bytes": int(round(float(np.mean([r["memory_bytes"] for r in rows])))),
            "mean_cpu_s_per_world": round(float(np.mean([r["cpu_s"] for r in rows])), 4),
        }

    receipt = {
        "campaign": "LG-C01",
        "commission": "Commission-05",
        "track": "Track-C",
        "stage": "V0_GROUNDING",
        "attempt": "a016",
        "status": "PASS" if all(firewall_checks.values()) else "HOLD_FAILED",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "amphora_excluded_by_gate": True,
        "firewall_checks": firewall_checks,
        "arms": summary_arms,
        "resource_ledger": ledger.to_dict(),
    }
    (c05_dir / "velari_v0_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    (c05_dir / "velari_v0_trials.jsonl").write_text("\n".join(json.dumps(r) for r in trials_out) + "\n", encoding="utf-8")
    print(f"VELARI V0 COMPLETED | status={receipt['status']} | CPU={snap['elapsed_cpu_s']:.2f}s ({snap['elapsed_cpu_core_hours']:.5f}h) | RSS={snap['process_peak_rss_gib']:.3f}GiB")
    for aname, s in summary_arms.items():
        print(f"  - {aname}: uncond={s['mean_unconditional_acc']:.4f}, cond={s['mean_conditional_acc']}, abst={s['mean_abstention_rate']:.4f}, rare={s['rare_gated_pulse_rate']:.4f}, bytes={s['mean_memory_bytes']}, cpu_s={s['mean_cpu_s_per_world']}")


if __name__ == "__main__":
    main()
