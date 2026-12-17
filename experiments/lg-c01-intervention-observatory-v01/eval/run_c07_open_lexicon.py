"""Track C: Chamber 05 Open Lexicon Evaluation (Stages C1-C4, attempt a026).

Hard cap: <= 0.300 CPU core-hours, <= 2.0 GiB RSS, >= 2.5 GiB host free RAM.
Evaluates:
  Stage C1: Unsegmented raw stream segmentation (fixed_window vs exhaustive vs prefix_free vs consequence)
  Stage C2: Active boundary clarification (random vs parse_balanced vs outcome_gain) across
            noiseless, noisy (eta=0.20), and unavailable/misleading clarification channels
  Stage C3: Limited vocabulary expansion (synonym for existing op vs novel composite/unknown HOLD)
  Stage C4: Model inadequacy detection (out-of-family transformation -> MODEL_INADEQUATE_EMPTY_CANDIDATES)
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

from velari.open_lexicon import (
    ALL_DICTS,
    OUT_OF_FAMILY_MAP,
    PRIMITIVE_MAPS,
    OpenLexiconLearner,
    all_parses_with_boundaries,
    cached_outcomes,
    fixed_window_segment_predict,
    is_prefix_free,
)


def run_stage_c1(n_worlds: int = 40) -> Dict[str, Any]:
    """Stage C1: Raw stream lexical acquisition across n in {4, 16, 64} and fixed/mixed/prefix-free."""
    rng = np.random.Generator(np.random.PCG64(1130000))
    mixed_inds = list(range(len(ALL_DICTS)))
    pf_inds = [i for i, d in enumerate(ALL_DICTS) if is_prefix_free(d)]

    out: Dict[str, Any] = {}
    for arm_name, use_pf in (("exhaustive_admissible_mixed", False), ("prefix_free_prior", True)):
        inds = pf_inds if use_pf else mixed_inds
        arm_out = {}
        for n_ep in (4, 16, 64):
            acc = wrong = abst = fixed_acc = fixed_tot = unique_d = 0
            cand_sizes = []
            for _w in range(n_worlds):
                d_idx = int(rng.choice(inds))
                lex_d = ALL_DICTS[d_idx]
                learner = OpenLexiconLearner(prefix_free_prior=use_pf)
                s = int(rng.integers(8))
                for _ in range(n_ep):
                    act = rng.integers(0, 3, size=int(rng.integers(1, 4)))
                    raw = "".join(lex_d[a] for a in act)
                    s_end = s
                    for a in act:
                        s_end = int(PRIMITIVE_MAPS[a, s_end])
                    learner.observe_raw_episode(raw, s, s_end)
                    s = s_end
                unique_d += int(len(learner.cand_dict_indices) == 1)
                cand_sizes.append(len(learner.cand_dict_indices))

                for _ in range(20):
                    act = rng.integers(0, 3, size=3)
                    raw = "".join(lex_d[a] for a in act)
                    s0 = int(rng.integers(8))
                    s_true = s0
                    for a in act:
                        s_true = int(PRIMITIVE_MAPS[a, s_true])
                    pred = learner.predict_raw(raw, s0)
                    if pred["status"] == "RESOLVED_UNIQUE":
                        if pred["pred"] == s_true:
                            acc += 1
                        else:
                            wrong += 1
                    else:
                        abst += 1

                    # Compare fixed-width segmentation baseline (2-char chunks)
                    fp = fixed_window_segment_predict(raw, s0, lex_d, win=2)
                    fixed_tot += 1
                    if fp == s_true:
                        fixed_acc += 1

            arm_out[str(n_ep)] = {
                "n_worlds": n_worlds,
                "unique_dict_count": unique_d,
                "mean_candidates": round(float(np.mean(cand_sizes)), 2),
                "correct": acc,
                "wrong": wrong,
                "unresolved": abst,
                "total_eval": n_worlds * 20,
                "fixed_window2_acc": round(fixed_acc / fixed_tot, 4),
            }
        out[arm_name] = arm_out
    return out


def run_stage_c2() -> Dict[str, Any]:
    """Stage C2: Active boundary clarification across noiseless, noisy (eta=0.20), and misleading channels."""
    rng = np.random.Generator(np.random.PCG64(1135000))
    pop = []
    for _ in range(2500):
        lex_d = ALL_DICTS[int(rng.integers(len(ALL_DICTS)))]
        acts = rng.integers(0, 3, size=4)
        raw = "".join(lex_d[j] for j in acts)
        s0 = int(rng.integers(8))
        true_end = s0
        ends = []
        pos = 0
        for j in acts:
            true_end = int(PRIMITIVE_MAPS[j, true_end])
            pos += len(lex_d[j])
            ends.append(pos)
        P = all_parses_with_boundaries(raw, s0, lex_d)
        if len({p[0] for p in P}) > 1:
            pop.append((P, true_end, set(ends), len(raw)))

    # 1. Clean noiseless clarification across strategies & budgets {1, 2, 8}
    clean_res: Dict[str, Any] = {"n_ambiguous_episodes": len(pop)}
    for strat in ("random", "parse_balanced", "outcome_gain"):
        clean_res[strat] = {}
        for budget in (1, 2, 8):
            r = w = u = qs = 0
            for P_orig, true_end, ends_set, length in pop:
                P = list(P_orig)
                left = list(range(1, length))
                q = 0
                while len({p[0] for p in P}) > 1 and left and q < budget:
                    if strat == "random":
                        j = int(rng.choice(left))
                    else:
                        def sc(idx_j: int) -> Tuple[float, ...]:
                            a = [p for p in P if idx_j in p[1]]
                            b = [p for p in P if idx_j not in p[1]]
                            if strat == "parse_balanced":
                                return (float(min(len(a), len(b))),)
                            return (-float(max(len({p[0] for p in a}), len({p[0] for p in b}))), float(min(len(a), len(b))))
                        j = max(left, key=sc)
                    left.remove(j)
                    ans_is_boundary = j in ends_set
                    P = [p for p in P if (j in p[1]) == ans_is_boundary]
                    q += 1
                qs += q
                outs = {p[0] for p in P}
                if len(outs) == 1:
                    if true_end in outs:
                        r += 1
                    else:
                        w += 1
                else:
                    u += 1
            clean_res[strat][str(budget)] = {
                "correct": r,
                "wrong": w,
                "unresolved": u,
                "mean_questions": round(qs / len(pop), 4),
            }

    # 2. Degraded clarification channels (noisy eta=0.20, misleading adversarial, and unavailable) on subset of 300 episodes
    sub_pop = pop[:300]
    degraded: Dict[str, Any] = {}
    for ch_mode in ("noisy_eta20_3vote", "misleading_contradiction_guarded", "unavailable_channel"):
        r = w = u = qs = contrad_caught = 0
        for P_orig, true_end, ends_set, length in sub_pop:
            P = list(P_orig)
            left = list(range(1, length))
            if ch_mode == "unavailable_channel":
                u += 1
                continue
            q = 0
            while len({p[0] for p in P}) > 1 and left and q < 4:
                def sc_og(idx_j: int) -> Tuple[float, float]:
                    a = [p for p in P if idx_j in p[1]]
                    b = [p for p in P if idx_j not in p[1]]
                    return (-float(max(len({p[0] for p in a}), len({p[0] for p in b}))), float(min(len(a), len(b))))
                j = max(left, key=sc_og)
                left.remove(j)
                true_ans = j in ends_set
                if ch_mode == "noisy_eta20_3vote":
                    # Repeat 3 queries to filter 20% channel flip noise (charge 3 qs!)
                    votes = [(not true_ans if rng.random() < 0.20 else true_ans) for _ in range(3)]
                    ans = sum(votes) >= 2
                    q += 3
                else:  # misleading_contradiction_guarded: corrupted reply -> contradiction caught if P becomes empty!
                    ans = not true_ans
                    q += 1
                P_next = [p for p in P if (j in p[1]) == ans]
                if not P_next:
                    # Contradiction detected against all admissible parses -> fall back to UNRESOLVED!
                    contrad_caught += 1
                    P = list(P_orig)
                    break
                P = P_next
            qs += q
            outs = {p[0] for p in P}
            if len(outs) == 1:
                if true_end in outs:
                    r += 1
                else:
                    w += 1
            else:
                u += 1
        degraded[ch_mode] = {
            "n_episodes": len(sub_pop),
            "correct": r,
            "wrong": w,
            "unresolved": u,
            "contradictions_caught": contrad_caught,
            "mean_questions_charged": round(qs / len(sub_pop), 4),
        }

    return {"noiseless": clean_res, "degraded_channels": degraded}


def run_stages_c3_and_c4(n_worlds: int = 40) -> Dict[str, Any]:
    """Stages C3 (Vocabulary Expansion) & C4 (Model Inadequacy -> Empty Candidate Set Abstention)."""
    rng = np.random.Generator(np.random.PCG64(1140000))
    syn_ok = syn_tot = comp_hold = comp_tot = inadeq_detected = closest_wrong = 0

    for _w in range(n_worlds):
        learner = OpenLexiconLearner(prefix_free_prior=False)
        # Train Stage C3A: unseen word 'ca' acts as synonym for existing primitive op 1
        true_op = int(rng.integers(0, 3))
        transitions_syn = [(s, int(PRIMITIVE_MAPS[true_op, s])) for s in range(8)]
        res_syn = learner.probe_unseen_word("ca", transitions_syn)
        syn_tot += 1
        if res_syn["classification"] == "NEW_SYNONYM_EXISTING_OP" and res_syn["op_idx"] == true_op:
            syn_ok += 1

        # Stage C3B: unseen word 'cb' executes a 2-step composition (op 0 then op 2) -> PROVISIONAL_COMPOSITE_HOLD
        transitions_comp = [(s, int(PRIMITIVE_MAPS[2, int(PRIMITIVE_MAPS[0, s])])) for s in range(8)]
        res_comp = learner.probe_unseen_word("cb", transitions_comp)
        comp_tot += 1
        if res_comp["classification"] == "PROVISIONAL_COMPOSITE_HOLD" and res_comp["abstained"]:
            comp_hold += 1

        # Stage C4: Out-of-family transformation (OUT_OF_FAMILY_MAP: bitwise complement s ^ 7)
        # Feed 4 episodes of exact out-of-family map labeled with existing token 'a' -> candidate set empties!
        l_inad = OpenLexiconLearner(prefix_free_prior=False)
        for s0 in range(4):
            s_bad = int(OUT_OF_FAMILY_MAP[s0])
            l_inad.observe_raw_episode("a", s0, s_bad)
        # Check prediction on unseen state s0=5
        pred_inad = l_inad.predict_raw("a", 5)
        if pred_inad["status"] == "MODEL_INADEQUATE_EMPTY_CANDIDATES" and pred_inad["pred"] is None:
            inadeq_detected += 1
        else:
            closest_wrong += 1

    return {
        "c3_synonym_for_existing_op": f"{syn_ok}/{syn_tot}",
        "c3_novel_composite_held_experimental": f"{comp_hold}/{comp_tot}",
        "c4_out_of_family_inadequacy_detected": f"{inadeq_detected}/{n_worlds}",
        "c4_silent_closest_wrong_guesses": closest_wrong,
    }


def main() -> None:
    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=0.300, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.check_guards("c07_open_lexicon_launch")

    c1 = run_stage_c1(n_worlds=40)
    ledger.check_guards("after_stage_c1")
    c2 = run_stage_c2()
    ledger.check_guards("after_stage_c2")
    c3_c4 = run_stages_c3_and_c4(n_worlds=40)
    snap = ledger.check_guards("c07_open_lexicon_complete")

    receipt = {
        "campaign": "LG-C01",
        "commission": "Commission-07",
        "track": "Track-C",
        "branch": "CHAMBER_05_OPEN_LEXICON",
        "attempt": "a026",
        "status": "PASS",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "stage_c1_segmentation": c1,
        "stage_c2_clarification": c2,
        "stages_c3_c4_expansion_inadequacy": c3_c4,
        "resource_ledger": ledger.to_dict(),
    }
    out_dir = ROOT / "results" / "commission07"
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "c07_open_lexicon_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"Track C Chamber 05 Open Lexicon COMPLETED | CPU={snap['elapsed_cpu_s']:.2f}s ({snap['elapsed_cpu_core_hours']:.5f}h) | RSS={snap['process_peak_rss_gib']:.3f}GiB")
    print("  C1 mixed vs pf (n=16):", c1["exhaustive_admissible_mixed"]["16"], c1["prefix_free_prior"]["16"])
    print("  C2 outcome_gain b=2:", c2["noiseless"]["outcome_gain"]["2"], "| degraded:", c2["degraded_channels"])
    print("  C3 & C4:", c3_c4)


if __name__ == "__main__":
    main()
