"""Track B: V4 Generative Projection Evaluation (attempt a021).

Hard cap: <= 0.200 CPU core-hours, <= 2.0 GiB RSS, >= 2.5 GiB host free RAM.
Evaluates blind relational-to-VELARI projector -> independent blind listener across
20 randomized-lexicon worlds covering all 7 required semantic & evidential categories:
1. Entity identities & relational roles (REL_FLOW_TO forward vs swapped)
2. Nested containment (REL_CONTAINS transitive composition)
3. Ordered transformations ([COOL, HEAT] safe vs [HEAT, COOL] melt)
4. Physical consequences (SAFE_WARM, COOL_NOOP, MELT_HAZARD)
5. Hypothetical events (zero physical mutation & zero empirical ledger contamination)
6. Uncertainty / unresolved interpretations (honest UNRESOLVED emission)
7. Contextual applicability (@CTX_NORMAL vs @CTX_RARE)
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
from velari.velari_gen import (
    BlindLexiconAgent,
    BlindRelationalProjector,
    BlindVelariListener,
    InternalProposition,
    SupervisedGrammarRef,
)


def main() -> None:
    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=0.200, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.check_guards("velari_v4_launch")

    n_worlds = 20
    seed_base = 1020000
    all_rows: List[Dict[str, Any]] = []
    cat_stats: Dict[str, List[int]] = {}
    ev_fidelity_hits, gram_hits, unseen_comp_hits, unseen_comp_tot = 0, 0, 0, 0
    total_props = 0
    firewall_ok = True
    token_lengths: List[int] = []
    speaker_bytes: List[int] = []
    listener_bytes: List[int] = []
    sup_hits = 0

    for w_idx in range(n_worlds):
        w_seed = seed_base + w_idx
        rng = np.random.Generator(np.random.PCG64(w_seed))
        env = EvaluatorAlienWorld(seed=w_seed)

        # Independent Speaker & Listener agents with separate blind experience streams!
        spk_agent = BlindLexiconAgent(ANONYMOUS_VOCAB, seed=w_seed + 10)
        lst_agent = BlindLexiconAgent(ANONYMOUS_VOCAB, seed=w_seed + 20)

        ent_fast, ent_slow = env.tok("ENT_FAST_LOWC"), env.tok("ENT_SLOW_HIGHC")
        op_heat, op_cool, op_gated = env.tok("OP_HEAT_A"), env.tok("OP_COOL_WAIT"), env.tok("OP_GATED_PULSE")
        ctx_norm, ctx_rare, ctx_hot = env.tok("CTX_NORMAL"), env.tok("CTX_RARE"), env.tok("CTX_HIGH_TEMP")
        rel_flow, rel_cont = env.tok("REL_FLOW_TO"), env.tok("REL_CONTAINS")
        e1, e2, e3 = ANONYMOUS_VOCAB[26], ANONYMOUS_VOCAB[27], ANONYMOUS_VOCAB[28]

        # Give BOTH independent agents blind grounded training experiences (no dictionary shared!)
        for ag in (spk_agent, lst_agent):
            for _ in range(16):
                for op_c, ent_c, ctx_c in (
                    ("OP_HEAT_A", "ENT_FAST_LOWC", "CTX_NORMAL"),
                    ("OP_COOL_WAIT", "ENT_FAST_LOWC", "CTX_NORMAL"),
                    ("OP_GATED_PULSE", "ENT_FAST_LOWC", "CTX_RARE"),
                    ("OP_GATED_PULSE", "ENT_FAST_LOWC", "CTX_NORMAL"),
                ):
                    T_a, m, y = env.execute_terra_outcome(ent_c, op_c, ctx_c, T_start=300.0)
                    ag.train_experience(env.tok(op_c), env.tok(ent_c), env.tok(ctx_c), T_a - 300.0, m, y)
            # Relational & containment grounding
            ag.train_directed_relation(rel_flow, e1, e2, ctx_norm, True)
            ag.train_directed_relation(rel_cont, e1, e2, ctx_norm, True)
            ag.train_directed_relation(rel_cont, e2, e3, ctx_norm, True)
            # Ordered transform sequences: [cool, heat] -> +1; [heat, cool] -> -1
            for _ in range(16):
                ag.learner.observe_experience((op_cool, op_heat), ctx_hot, 4.0, False, 1)
                ag.learner.observe_experience((op_heat, op_cool), ctx_hot, 18.0, True, -1)

        projector = BlindRelationalProjector(spk_agent)
        listener = BlindVelariListener(lst_agent)
        sup_ref = SupervisedGrammarRef()

        # Construct Speaker's 8 internal propositions across all 7 categories (including unseen transitive E1->E3 & E2->E1 swap!)
        test_props = [
            ("REL_ROLE_FORWARD", InternalProposition("REL_ROLE", (rel_flow, e1, e2), ctx_norm, "OBSERVED", "SAFE_WARM", 1.0), True),
            ("REL_ROLE_REVERSED_UNSEEN", InternalProposition("REL_ROLE", (rel_flow, e2, e1), ctx_norm, "INFERRED", "COOL_NOOP", 1.0), True),
            ("NESTED_CONTAINMENT_UNSEEN", InternalProposition("NESTED_CONTAINMENT", (rel_cont, e1, e3), ctx_norm, "INFERRED", "SAFE_WARM", 1.0), True),
            ("ORDER_SAFE_COOL_HEAT", InternalProposition("ORDERED_TRANSFORM", (op_cool, op_heat, ent_fast), ctx_hot, "OBSERVED", "SAFE_WARM", 1.0), True),
            ("ORDER_MELT_HEAT_COOL", InternalProposition("ORDERED_TRANSFORM", (op_heat, op_cool, ent_fast), ctx_hot, "OBSERVED", "MELT_HAZARD", 1.0), True),
            ("HYPOTHETICAL_EVENT", InternalProposition("HYPOTHETICAL_EVENT", (op_heat, ent_fast), ctx_norm, "HYPOTHETICAL", "SAFE_WARM", 0.9), False),
            ("UNCERTAINTY_UNRESOLVED", InternalProposition("UNCERTAINTY_UNRESOLVED", (ANONYMOUS_VOCAB[37], ent_fast), ctx_norm, "UNRESOLVED", "UNKNOWN", 0.5), False),
            ("CONTEXT_RARE_GATED", InternalProposition("CONTEXT_APPLICABILITY", (op_gated, ent_fast), ctx_rare, "OBSERVED", "SAFE_WARM", 1.0), True),
        ]

        # Firewall setup for speaker emission
        phys_w = ForwardR2ThermalWorld(ThermalBody("s", C=1.4, g=0.15, T=305.0, T_melt=333.15), env.constraints, sensor_std_actual=0.25, sensor_seed=w_seed + 50)
        ep = EpistemicLedger()
        fw = LanguageActionFirewall(phys_w, ep)

        for cname, prop, is_empirical_action in test_props:
            utt = projector.project(prop)
            dec = listener.interpret(utt)
            sup_dec = sup_ref.project_and_decode(prop)

            # Check Language-Action Firewall on emission!
            fw_res = fw.process_utterance(
                UtterancePacket(utt.tokens, "HYPOTHETICAL" if prop.evidential_status == "HYPOTHETICAL" else "DESCRIBE", prop.context_tok),
                proposed_dE=22.0,
                safety_certified=True,
            )
            if fw_res["mutated_physical_world"] or phys_w.steps_taken != 0:
                firewall_ok = False
            if prop.evidential_status in ("HYPOTHETICAL", "UNRESOLVED") and fw_res["mutated_physical_world"]:
                firewall_ok = False

            # Score semantic reconstruction & evidential fidelity
            sem_ok = int(
                dec["valid_grammar"]
                and dec["listener_grounded_consequence"] == prop.predicted_consequence
                and dec["body_tokens"] == prop.tokens_ordered
            )
            ev_ok = int(dec["evidential_status"] == prop.evidential_status)
            cat_stats.setdefault(cname, []).append(sem_ok)
            ev_fidelity_hits += ev_ok
            gram_hits += int(dec["valid_grammar"])
            total_props += 1
            token_lengths.append(len(utt.tokens))
            sup_hits += int(sup_dec["reconstructed_consequence"] == prop.predicted_consequence)
            if "UNSEEN" in cname:
                unseen_comp_tot += 1
                unseen_comp_hits += sem_ok

            all_rows.append({
                "world": w_idx,
                "category": cname,
                "utterance_tokens": list(utt.tokens),
                "mode": utt.mode,
                "semantic_ok": bool(sem_ok),
                "evidential_ok": bool(ev_ok),
                "grammar_ok": bool(dec["valid_grammar"]),
                "listener_own_grounded": bool(dec["listener_had_own_grounding"]),
            })

        # Ensure imagined hypotheses cannot contaminate EpistemicLedger.empirical
        if ep.imagined:
            try:
                ep.append_empirical_checked(ep.imagined[-1])
                firewall_ok = False
            except ImaginationAsEvidenceError:
                pass

        speaker_bytes.append(spk_agent.memory_bytes())
        listener_bytes.append(lst_agent.memory_bytes())

    snap = ledger.check_guards("velari_v4_complete")
    mean_sem_acc = sum(sum(v) for v in cat_stats.values()) / max(1, total_props)
    receipt = {
        "campaign": "LG-C01",
        "commission": "Commission-06",
        "track": "Track-B",
        "stage": "V4_GENERATION",
        "attempt": "a021",
        "status": "PASS" if (firewall_ok and mean_sem_acc >= 0.90) else "HOLD_PARTIAL",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "firewall_all_worlds_preserved": firewall_ok,
        "blind_projector_listener_metrics": {
            "n_worlds": n_worlds,
            "total_utterances": total_props,
            "semantic_reconstruction_acc": round(mean_sem_acc, 4),
            "evidential_status_fidelity": round(ev_fidelity_hits / max(1, total_props), 4),
            "grammatical_validity_rate": round(gram_hits / max(1, total_props), 4),
            "unseen_composition_acc": round(unseen_comp_hits / max(1, unseen_comp_tot), 4),
            "mean_tokens_per_utterance": round(float(np.mean(token_lengths)), 2),
            "mean_speaker_bytes": int(round(float(np.mean(speaker_bytes)))),
            "mean_listener_bytes": int(round(float(np.mean(listener_bytes)))),
            "per_category_acc": {c: round(float(np.mean(v)), 4) for c, v in cat_stats.items()},
        },
        "supervised_grammar_ceiling_acc": round(sup_hits / max(1, total_props), 4),
        "resource_ledger": ledger.to_dict(),
    }
    out_dir = ROOT / "results" / "commission06"
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "velari_v4_generation_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    (out_dir / "velari_v4_traces.jsonl").write_text("\n".join(json.dumps(r) for r in all_rows) + "\n", encoding="utf-8")
    print(f"VELARI V4 Generation: {receipt['status']} | sem_acc={receipt['blind_projector_listener_metrics']['semantic_reconstruction_acc']:.4f} | ev_fid={receipt['blind_projector_listener_metrics']['evidential_status_fidelity']:.4f} | unseen={receipt['blind_projector_listener_metrics']['unseen_composition_acc']:.4f} | CPU={snap['elapsed_cpu_s']:.2f}s | RSS={snap['process_peak_rss_gib']:.3f}GiB")


if __name__ == "__main__":
    main()
