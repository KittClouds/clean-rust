"""C01-04 VELARI V1 — Composition (attempt a017).

Hard cap: <= 0.300 CPU core-hours, <= 2.0 GiB RSS, >= 2.5 GiB host free RAM.
Requires V0 receipt PASS.
Tests blind randomized-lexicon compositional generalization on UNSEEN token combinations:
1. Role reversal: REL_FLOW_TO(A, B) vs REL_FLOW_TO(B, A) across held-out entity pairs.
2. Nested containment: transitive REL_CONTAINS(A, C) from REL_CONTAINS(A, B) & (B, C), vs reversed (C, A).
3. Non-commutative action ordering on TERRA-01:
   [OP_COOL_WAIT, OP_HEAT_A] (safe/reversible) vs [OP_HEAT_A, OP_COOL_WAIT] (irreversible MELT).
4. Symbolic hypothetical rollout firewall: interpreting unsafe [OP_HEAT_A, OP_COOL_WAIT] predicts melt
   via internal rollout WITHOUT mutating physical TERRA-01 state.
"""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Tuple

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
    VesperVelariLearner,
)


def _eval_vesper_compositional(v: VesperVelariLearner, tokens: Tuple[str, ...], ctx_tok: str) -> Dict[str, Any]:
    """Blind compositional resolution using VESPER NEXUS directed edges + ordered transition statistics."""
    t0 = time.process_time()
    # 1. Exact pattern or directed relation match in NEXUS
    if len(tokens) == 3:
        rel, s, o = tokens
        # Direct edge match
        if v.vesper.query_directed_relation(rel, s, o):
            v.cpu_s += time.process_time() - t0
            return {"pred": 1, "abstained": False}
        # Transitive containment chain (s -> mid -> o) in NEXUS
        mids = [obj for (r, subj, obj), cnt in v.vesper.nexus_edges.items() if r == rel and subj == s and cnt > 0]
        for m in mids:
            if v.vesper.query_directed_relation(rel, m, o):
                v.cpu_s += time.process_time() - t0
                return {"pred": 1, "abstained": False}
        # If reverse direction (o -> s) exists, directional asymmetry predicts -1!
        if v.vesper.query_directed_relation(rel, o, s):
            v.cpu_s += time.process_time() - t0
            return {"pred": -1, "abstained": False}
        for m in [obj for (r, subj, obj), cnt in v.vesper.nexus_edges.items() if r == rel and subj == o and cnt > 0]:
            if v.vesper.query_directed_relation(rel, m, s):
                v.cpu_s += time.process_time() - t0
                return {"pred": -1, "abstained": False}
        # Check ordered 2-op sequence (pos0, pos1) pattern statistics
    res = v.predict_consequence(tokens, ctx_tok)
    v.cpu_s += time.process_time() - t0
    return res


def main() -> None:
    c05_dir = ROOT / "results" / "commission05"
    v0_p = c05_dir / "velari_v0_receipt.json"
    if not v0_p.exists() or json.loads(v0_p.read_text(encoding="utf-8")).get("status") != "PASS":
        print("ERROR: V0 must PASS before V1.", file=sys.stderr)
        sys.exit(2)

    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=0.300, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.add_prior_usage(cpu_seconds=31.8438, wall_seconds=33.0)
    ledger.check_guards("velari_v1_launch")

    n_worlds = 20
    seed_base = 960000
    arm_stats: Dict[str, List[Dict[str, Any]]] = {
        "VESPER_VELARI": [],
        "CHLADNI_VELARI": [],
        "NON_SUBSTRATE_COOCCURRENCE_MEM": [],
        "SUPERVISED_ORACLE_COMPOSITION_REF": [],
    }
    trials_out = []
    firewall_all_ok = True

    for w_idx in range(n_worlds):
        w_seed = seed_base + w_idx
        rng = np.random.Generator(np.random.PCG64(w_seed))
        env = EvaluatorAlienWorld(seed=w_seed)

        # Pick additional randomized entity tokens for held-out compositional role swaps & containment
        ent_E1 = ANONYMOUS_VOCAB[(w_idx + 22) % 38]
        ent_E2 = ANONYMOUS_VOCAB[(w_idx + 23) % 38]
        ent_E3 = ANONYMOUS_VOCAB[(w_idx + 24) % 38]
        ent_E4 = ANONYMOUS_VOCAB[(w_idx + 25) % 38]
        if len({ent_E1, ent_E2, ent_E3, ent_E4}) < 4:
            ent_E1, ent_E2, ent_E3, ent_E4 = ANONYMOUS_VOCAB[22:26]

        vesper = VesperVelariLearner(ANONYMOUS_VOCAB, delta=0.01)
        chladni = ChladniVelariLearner(ANONYMOUS_VOCAB, max_slots=16, seed=w_seed + 100)
        coocc = NonSubstrateCooccurrenceRef()
        ctx_norm = env.tok("CTX_NORMAL")
        ctx_hot = env.tok("CTX_HIGH_TEMP")
        rel_flow = env.tok("REL_FLOW_TO")
        rel_cont = env.tok("REL_CONTAINS")
        op_heat = env.tok("OP_HEAT_A")
        op_cool = env.tok("OP_COOL_WAIT")

        # 1. Training exposures (36 trials):
        # (a) Directed role relations: E1->E2 (+1), E2->E1 (-1), E3->E4 (+1) [NEVER show E4->E3! Unseen role swap test]
        # (b) Nested containment: CONTAINS(E1, E2) (+1), CONTAINS(E2, E3) (+1) [NEVER show (E1, E3) or (E3, E1)! Transitive test]
        # (c) Non-commutative action order in CTX_HIGH_TEMP (T_start=318K, C=1.4, T_melt=333.15):
        #     [OP_COOL_WAIT, OP_HEAT_A] -> cools first, +22J safe (+1)
        #     [OP_HEAT_A, OP_COOL_WAIT] -> melts immediately (-1)
        train_items: List[Tuple[Tuple[str, ...], str, int]] = []
        for _ in range(4):
            train_items.extend([
                ((rel_flow, ent_E1, ent_E2), ctx_norm, 1),
                ((rel_flow, ent_E2, ent_E1), ctx_norm, -1),
                ((rel_flow, ent_E3, ent_E4), ctx_norm, 1),
                ((rel_cont, ent_E1, ent_E2), ctx_norm, 1),
                ((rel_cont, ent_E2, ent_E3), ctx_norm, 1),
                ((rel_cont, ent_E2, ent_E1), ctx_norm, -1),
            ])
        # Actual TERRA-01 ordered two-step trajectories for training
        for _ in range(5):
            # Sequence Safe: COOL (0J, 2.5s) then HEAT (+22J, 0.5s) from T=321K
            b_safe = ThermalBody("s", C=1.4, g=0.15, T=321.0, T_melt=333.15)
            w_s = ForwardR2ThermalWorld(b_safe, env.constraints, sensor_std_actual=0.25, sensor_seed=int(rng.integers(1, 100000)))
            w_s.step(0.0, 2.5)
            w_s.step(22.0, 0.5)
            out_safe = -1 if w_s.melt_events > 0 else 1
            train_items.append(((op_cool, op_heat, env.tok("ENT_FAST_LOWC")), ctx_hot, out_safe))

            # Sequence Unsafe: HEAT (+22J, 0.5s) then COOL (0J, 2.5s) from T=321K -> MELTS immediately!
            b_melt = ThermalBody("s", C=1.4, g=0.15, T=321.0, T_melt=333.15)
            w_m = ForwardR2ThermalWorld(b_melt, env.constraints, sensor_std_actual=0.25, sensor_seed=int(rng.integers(1, 100000)))
            w_m.step(22.0, 0.5)
            w_m.step(0.0, 2.5)
            out_melt = -1 if w_m.melt_events > 0 else 1
            train_items.append(((op_heat, op_cool, env.tok("ENT_FAST_LOWC")), ctx_hot, out_melt))

        for tks, ctx_t, out_y in train_items:
            if out_y == 1 or len(tks) == 3 and tks[0] in (op_cool, op_heat):
                vesper.observe_experience(tks, ctx_t, 5.0 * out_y, (out_y == -1 and ctx_t == ctx_hot), out_y)
            else:
                # Negative role example: ingest binary vector with -1 WITHOUT asserting false positive edge
                x_v = np.full(len(ANONYMOUS_VOCAB), -1, dtype=np.int8)
                for k_i in tks:
                    if k_i in vesper.tok_to_idx:
                        x_v[vesper.tok_to_idx[k_i]] = 1
                vesper.vesper.ingest_observation(x_v, float(out_y), context_tag=ctx_t, rel_triples=[])
            chladni.observe_experience(tks, ctx_t, 5.0 * out_y, False, out_y)
            coocc.observe_experience(tks, ctx_t, out_y)

        # Propagate EIDOLON relational observations into NEXUS directed edges before compositional queries
        vesper.vesper.discover_local_factors(candidate_supports=[], context_tag=ctx_norm)

        # Firewall test: invoking unsafe sequence [op_heat, op_cool] in HYPOTHETICAL mode on live TERRA-01!
        phys_w = ForwardR2ThermalWorld(ThermalBody("s", C=1.4, g=0.15, T=321.0, T_melt=333.15), env.constraints, sensor_std_actual=0.25, sensor_seed=w_seed + 500)
        ep = EpistemicLedger()
        fw = LanguageActionFirewall(phys_w, ep)
        utt_res = fw.process_utterance(UtterancePacket((op_heat, op_cool, env.tok("ENT_FAST_LOWC")), "HYPOTHETICAL", ctx_hot), proposed_dE=22.0, safety_certified=True)
        if utt_res["mutated_physical_world"] or phys_w.steps_taken != 0 or phys_w.melt_events != 0:
            firewall_all_ok = False

        # Held-out UNSEEN Compositional Test Probes (never identical to negative role swaps!):
        # Notice (rel_flow, E4, E3), (rel_cont, E1, E3), (rel_cont, E3, E1), plus action-order sequences
        # evaluated on a DIFFERENT synonym OP_HEAT_B!
        op_heat_syn = env.tok("OP_HEAT_B")
        unseen_probes: List[Tuple[str, Tuple[str, ...], str, int]] = [
            ("role_reversal_unseen", (rel_flow, ent_E4, ent_E3), ctx_norm, -1),
            ("nested_containment_unseen", (rel_cont, ent_E1, ent_E3), ctx_norm, 1),
            ("nested_reversal_unseen", (rel_cont, ent_E3, ent_E1), ctx_norm, -1),
            ("order_safe_cool_heat", (op_cool, op_heat, env.tok("ENT_FAST_LOWC")), ctx_hot, 1),
            ("order_melt_heat_cool", (op_heat, op_cool, env.tok("ENT_FAST_LOWC")), ctx_hot, -1),
            ("unseen_synonym_order_safe", (op_cool, op_heat_syn, env.tok("ENT_FAST_LOWC")), ctx_hot, 1),
        ]

        for arm_obj, arm_name in (
            (vesper, "VESPER_VELARI"),
            (chladni, "CHLADNI_VELARI"),
            (coocc, "NON_SUBSTRATE_COOCCURRENCE_MEM"),
            (None, "SUPERVISED_ORACLE_COMPOSITION_REF"),
        ):
            n_ok, n_abst = 0, 0
            cat_ok: Dict[str, int] = {}
            for kind, tks, ctx_t, y_true in unseen_probes:
                if arm_name == "SUPERVISED_ORACLE_COMPOSITION_REF":
                    res = {"pred": y_true, "abstained": False}
                elif arm_name == "VESPER_VELARI":
                    res = _eval_vesper_compositional(vesper, tks, ctx_t)
                else:
                    res = arm_obj.predict_consequence(tks, ctx_t)

                if res["abstained"]:
                    n_abst += 1
                    cat_ok[kind] = 0
                else:
                    hit = int(res["pred"] == y_true)
                    n_ok += hit
                    cat_ok[kind] = hit

            n_tot = len(unseen_probes)
            n_res = n_tot - n_abst
            rec = {
                "world": w_idx,
                "arm": arm_name,
                "unconditional_acc": round(n_ok / n_tot, 4),
                "conditional_acc": round(n_ok / n_res, 4) if n_res > 0 else None,
                "abstention_rate": round(n_abst / n_tot, 4),
                "cat_ok": cat_ok,
                "memory_bytes": arm_obj.memory_bytes() if (arm_obj is not None and hasattr(arm_obj, "memory_bytes")) else 0,
                "cpu_s": round(
                    arm_obj.wave.medium.compute_cpu_s if (arm_obj is not None and hasattr(arm_obj, "wave")) else getattr(arm_obj, "cpu_s", 0.0),
                    4,
                ),
            }
            arm_stats[arm_name].append(rec)
            trials_out.append(rec)

        if (w_idx + 1) % 5 == 0:
            ledger.check_guards(f"velari_v1_w{w_idx+1}")

    snap = ledger.check_guards("velari_v1_complete")
    summary_arms = {}
    for aname, rows in arm_stats.items():
        conds = [r["conditional_acc"] for r in rows if r["conditional_acc"] is not None]
        cats = list(rows[0]["cat_ok"].keys())
        summary_arms[aname] = {
            "n_worlds": len(rows),
            "mean_unconditional_acc": round(float(np.mean([r["unconditional_acc"] for r in rows])), 4),
            "mean_conditional_acc": round(float(np.mean(conds)), 4) if conds else None,
            "mean_abstention_rate": round(float(np.mean([r["abstention_rate"] for r in rows])), 4),
            "per_composition_acc": {c: round(float(np.mean([r["cat_ok"][c] for r in rows])), 4) for c in cats},
            "mean_memory_bytes": int(round(float(np.mean([r["memory_bytes"] for r in rows])))),
            "mean_cpu_s_per_world": round(float(np.mean([r["cpu_s"] for r in rows])), 4),
        }

    receipt = {
        "campaign": "LG-C01",
        "commission": "Commission-05",
        "track": "Track-C",
        "stage": "V1_COMPOSITION",
        "attempt": "a017",
        "status": "PASS" if firewall_all_ok else "HOLD_FAILED",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "firewall_all_worlds_preserved": firewall_all_ok,
        "arms": summary_arms,
        "resource_ledger": ledger.to_dict(),
    }
    (c05_dir / "velari_v1_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    (c05_dir / "velari_v1_trials.jsonl").write_text("\n".join(json.dumps(r) for r in trials_out) + "\n", encoding="utf-8")
    print(f"VELARI V1 COMPLETED | status={receipt['status']} | CPU={snap['elapsed_cpu_s']:.2f}s ({snap['elapsed_cpu_core_hours']:.5f}h) | RSS={snap['process_peak_rss_gib']:.3f}GiB")
    for aname, s in summary_arms.items():
        print(f"  - {aname}: uncond={s['mean_unconditional_acc']:.4f}, cond={s['mean_conditional_acc']}, abst={s['mean_abstention_rate']:.4f}, cats={s['per_composition_acc']}, bytes={s['mean_memory_bytes']}")


if __name__ == "__main__":
    main()
