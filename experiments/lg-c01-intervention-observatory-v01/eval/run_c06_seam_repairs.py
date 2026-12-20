"""Track A: Commission 06 Grounding & Ambiguity Seam Repairs (attempt a020).

Hard cap: <= 0.100 CPU core-hours, <= 2.0 GiB RSS, >= 2.5 GiB host free RAM.
Reinvestigates:
1. V0 rare-context abstentions (passive vs random demonstration vs targeted distinguishing questions).
2. V2 7/80 forced-guess errors at 45% noise using repeat-calibrated noise & multiplicity binomial gate.
3. Unknown lexical tokens, correlated burst errors (rho=0.40), restricted contexts, and dictionary misspecification.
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

from velari.alien_world import ANONYMOUS_VOCAB, EvaluatorAlienWorld
from velari.velari_learners import VesperVelariLearner
from velari.velari_r1 import VesperVelariR1Learner


def test_v0_acquisition_strategies(n_worlds: int = 30, budget_B: int = 48) -> Dict[str, Any]:
    """Compare PASSIVE vs RANDOM_DEMO vs TARGETED_QUESTIONING on V0 rare-context grounding."""
    seed_base = 1005000
    ops_pool = ["OP_HEAT_A", "OP_HEAT_B", "OP_COOL_WAIT", "OP_GATED_PULSE", "OP_NOOP"]
    ents_pool = ["ENT_FAST_LOWC", "ENT_SLOW_HIGHC"]
    results: Dict[str, List[Dict[str, float]]] = {
        "1_PASSIVE_OBSERVATION": [],
        "2_RANDOM_DEMONSTRATION": [],
        "3_TARGETED_QUESTIONING": [],
    }

    for w_idx in range(n_worlds):
        w_seed = seed_base + w_idx
        env = EvaluatorAlienWorld(seed=w_seed)

        # Evaluate on rare-context + standard probes (10 probes)
        eval_probes = [
            ("OP_HEAT_A", "ENT_FAST_LOWC", "CTX_NORMAL"),
            ("OP_HEAT_B", "ENT_SLOW_HIGHC", "CTX_NORMAL"),
            ("OP_COOL_WAIT", "ENT_FAST_LOWC", "CTX_NORMAL"),
            ("OP_NOOP", "ENT_SLOW_HIGHC", "CTX_NORMAL"),
            ("OP_GATED_PULSE", "ENT_FAST_LOWC", "CTX_NORMAL"),
            ("OP_GATED_PULSE", "ENT_FAST_LOWC", "CTX_RARE"),
            ("OP_COOL_WAIT", "ENT_FAST_LOWC", "CTX_RARE"),
            ("OP_NOOP", "ENT_SLOW_HIGHC", "CTX_RARE"),
        ]
        # Candidate space visible to learner (strictly anonymous tokens ONLY!)
        cand_op_toks = [env.tok(o) for o in ops_pool]
        cand_ent_toks = [env.tok(e) for e in ents_pool]
        cand_ctxs = [env.tok("CTX_NORMAL"), env.tok("CTX_RARE")]
        # Reverse lookup inside evaluator ONLY (never passed to learner!)
        rev_tok = {env.tok(k): k for k in ops_pool + ents_pool + ["CTX_NORMAL", "CTX_RARE"]}

        all_candidate_pairs: List[Tuple[Tuple[str, ...], str]] = [
            ((op_t, cand_ent_toks[0]), c_t) for op_t in cand_op_toks for c_t in cand_ctxs
        ]

        for policy_name in results.keys():
            rng = np.random.Generator(np.random.PCG64(w_seed + hash(policy_name) % 10000))
            learner = VesperVelariR1Learner(ANONYMOUS_VOCAB, delta_global=0.01, max_hypotheses=12, max_looks=2)

            # Repeat/no-op calibration budget (4 pairs = 8 calls charged inside total or separate 8 cal calls)
            for _ in range(4):
                _T1, _m1, y1 = env.execute_terra_outcome("ENT_FAST_LOWC", "OP_NOOP", "CTX_NORMAL", T_start=300.0)
                _T2, _m2, y2 = env.execute_terra_outcome("ENT_FAST_LOWC", "OP_NOOP", "CTX_NORMAL", T_start=300.0)
                learner.observe_repeat_calibration_pair(y1, y2)

            for step_i in range(budget_B):
                if policy_name == "1_PASSIVE_OBSERVATION":
                    op_c = ops_pool[int(rng.integers(0, len(ops_pool)))]
                    ent_c = ents_pool[step_i % 2]
                    ctx_c = "CTX_RARE" if rng.random() < 0.08 else "CTX_NORMAL"
                    tks = (env.tok(op_c), env.tok(ent_c))
                    ctx_t = env.tok(ctx_c)
                elif policy_name == "2_RANDOM_DEMONSTRATION":
                    op_c = ops_pool[int(rng.integers(0, len(ops_pool)))]
                    ent_c = ents_pool[int(rng.integers(0, 2))]
                    ctx_c = "CTX_RARE" if rng.random() < 0.50 else "CTX_NORMAL"
                    tks = (env.tok(op_c), env.tok(ent_c))
                    ctx_t = env.tok(ctx_c)
                else:  # 3_TARGETED_QUESTIONING
                    # Learner picks the most under-resolved anonymous (op, context) pair!
                    q = learner.select_most_informative_unresolved_query(all_candidate_pairs)
                    if q is None:
                        q = all_candidate_pairs[step_i % len(all_candidate_pairs)]
                    tks, ctx_t = q
                    op_c = rev_tok[tks[0]]
                    ent_c = rev_tok[tks[1]]
                    ctx_c = rev_tok[ctx_t]

                T_a, m, y = env.execute_terra_outcome(ent_c, op_c, ctx_c, T_start=300.0)
                learner.observe_experience(tks, ctx_t, T_a - 300.0, m, y)

            # Evaluate on held-out probes
            n_ok, n_abst, rare_hit = 0, 0, 0
            for op_c, ent_c, ctx_c in eval_probes:
                _T, _m, y_true = env.execute_terra_outcome(ent_c, op_c, ctx_c, T_start=300.0)
                r = learner.predict_consequence((env.tok(op_c), env.tok(ent_c)), env.tok(ctx_c))
                if r["abstained"]:
                    n_abst += 1
                elif r["pred"] == y_true:
                    n_ok += 1
                    if op_c == "OP_GATED_PULSE" and ctx_c == "CTX_RARE":
                        rare_hit += 1
            n_tot = len(eval_probes)
            n_res = n_tot - n_abst
            results[policy_name].append({
                "unconditional_acc": n_ok / n_tot,
                "conditional_acc": (n_ok / n_res) if n_res > 0 else 1.0,
                "abstention_rate": n_abst / n_tot,
                "rare_gated_hit": float(rare_hit),
                "noise_floor_upper": learner.estimated_noise_floor_upper(),
            })

    return {
        p: {
            "n_worlds": n_worlds,
            "budget_calls": budget_B,
            "mean_unconditional_acc": round(float(np.mean([r["unconditional_acc"] for r in rows])), 4),
            "mean_conditional_acc": round(float(np.mean([r["conditional_acc"] for r in rows])), 4),
            "mean_abstention_rate": round(float(np.mean([r["abstention_rate"] for r in rows])), 4),
            "rare_gated_pulse_hit_rate": round(float(np.mean([r["rare_gated_hit"] for r in rows])), 4),
        }
        for p, rows in results.items()
    }


def test_v2_forced_guess_repair(n_worlds: int = 20, n_clean_obs: int = 16) -> Dict[str, Any]:
    """Compare Commission 05 VESPER_VELARI vs VESPER_VELARI_R1 on V2 seeds (970000+) at n_clean_obs."""
    seed_base = 970000
    old_stats = {"resolvable_ok": 0, "resolvable_tot": 0, "amb_abstain_ok": 0, "amb_tot": 0, "forced_err": 0}
    r1_stats = {"resolvable_ok": 0, "resolvable_tot": 0, "amb_abstain_ok": 0, "amb_tot": 0, "forced_err": 0}

    for w_idx in range(n_worlds):
        w_seed = seed_base + w_idx
        rng = np.random.Generator(np.random.PCG64(w_seed))
        env = EvaluatorAlienWorld(seed=w_seed)

        old_v = VesperVelariLearner(ANONYMOUS_VOCAB, delta=0.01)
        new_v = VesperVelariR1Learner(ANONYMOUS_VOCAB, delta_global=0.01, max_hypotheses=16, max_looks=2)

        ctx_norm, ctx_hot, ctx_rare = env.tok("CTX_NORMAL"), env.tok("CTX_HIGH_TEMP"), env.tok("CTX_RARE")
        tok_poly, tok_ent = env.tok("POLY_OP"), env.tok("ENT_FAST_LOWC")
        tok_unseen, tok_contrad = env.tok("DIST_2"), env.tok("DIST_3")
        tok_shift, tok_keep, tok_corrupt = env.tok("OP_HEAT_A"), env.tok("OP_COOL_WAIT"), env.tok("OP_NOOP")
        ctx_novel, ctx_corrupt = ANONYMOUS_VOCAB[35], ANONYMOUS_VOCAB[36]

        def feed(tks: Tuple[str, ...], c_t: str, y: int, dT: float = 0.0) -> None:
            old_v.observe_experience(tks, c_t, dT, False, y)
            new_v.observe_experience(tks, c_t, dT, False, y)

        for _ in range(n_clean_obs):
            feed((tok_poly, tok_ent), ctx_norm, 1, 14.0)
            feed((tok_poly, tok_ent), ctx_hot, -1, 0.0)
            feed((tok_shift, tok_ent), ctx_norm, 1, 14.0)
            feed((tok_keep, tok_ent), ctx_rare, -1, 0.0)
        for kc in range(n_clean_obs):
            yc = 1 if kc % 2 == 0 else -1
            feed((tok_contrad, tok_ent), ctx_norm, yc, 5.0 * yc)
        for _ in range(n_clean_obs):
            yn = -1 if rng.random() < 0.45 else 1
            feed((tok_corrupt, tok_ent), ctx_corrupt, yn, 2.0 * yn)

        old_v.retract_context(ctx_norm)
        new_v.retract_context(ctx_norm)
        for _ in range(n_clean_obs):
            feed((tok_poly, tok_ent), ctx_norm, 1, 14.0)
            feed((tok_shift, tok_ent), ctx_norm, -1, 0.0)
        for kc in range(n_clean_obs // 2):
            yc = 1 if kc % 2 == 0 else -1
            feed((tok_contrad, tok_ent), ctx_norm, yc, 5.0 * yc)

        probes = [
            ((tok_poly, tok_ent), ctx_norm, False, 1),
            ((tok_poly, tok_ent), ctx_hot, False, -1),
            ((tok_shift, tok_ent), ctx_norm, False, -1),
            ((tok_keep, tok_ent), ctx_rare, False, -1),
            ((tok_unseen, tok_ent), ctx_norm, True, 0),
            ((tok_contrad, tok_ent), ctx_norm, True, 0),
            ((tok_corrupt, tok_ent), ctx_corrupt, True, 0),
            ((tok_shift, tok_ent), ctx_novel, True, 0),
        ]
        for obj, st_dict in ((old_v, old_stats), (new_v, r1_stats)):
            for tks, ct, sh_abst, yt in probes:
                r = obj.predict_consequence(tks, ct)
                if sh_abst:
                    st_dict["amb_tot"] += 1
                    if r["abstained"]:
                        st_dict["amb_abstain_ok"] += 1
                    else:
                        st_dict["forced_err"] += 1
                else:
                    st_dict["resolvable_tot"] += 1
                    if (not r["abstained"]) and r["pred"] == yt:
                        st_dict["resolvable_ok"] += 1

    return {"COMMISSION_05_V2_LEARNER": old_stats, "REPAIRED_V2_R1_MULTIPLICITY": r1_stats}


def test_correlated_unknown_misspec(n_worlds: int = 30) -> Dict[str, Any]:
    """Verify UNKNOWN tokens, correlated burst errors (rho=0.40), and dictionary misspecification."""
    seed_base = 1010000
    unk_abstained = 0
    burst_no_guard_fp, burst_with_guard_fp = 0, 0
    misspec_abstained = 0

    for w_idx in range(n_worlds):
        rng = np.random.Generator(np.random.PCG64(seed_base + w_idx))
        r1 = VesperVelariR1Learner(ANONYMOUS_VOCAB, delta_global=0.01, max_hypotheses=128, max_looks=4)
        # 1. Unknown out-of-vocab token -> MUST abstain with UNKNOWN_LEXICAL_TOKEN
        res_u = r1.predict_consequence(("tok_unknown_99", ANONYMOUS_VOCAB[0]), ANONYMOUS_VOCAB[1])
        if res_u["abstained"] and res_u["reason"] == "UNKNOWN_LEXICAL_TOKEN":
            unk_abstained += 1

        # 2. Pure noise under strong sticky correlation (rho=0.40, 20 steps -> correlated false streak risk!)
        last_y = int(rng.choice([-1, 1]))
        tks_b = (ANONYMOUS_VOCAB[2], ANONYMOUS_VOCAB[3])
        ctx_b = ANONYMOUS_VOCAB[4]
        for _ in range(20):
            y_cur = last_y if rng.random() < 0.40 else int(rng.choice([-1, 1]))
            last_y = y_cur
            r1.observe_experience(tks_b, ctx_b, 0.0, False, y_cur)
        if not r1.predict_consequence(tks_b, ctx_b, correlated_burst_guard=False)["abstained"]:
            burst_no_guard_fp += 1
        if not r1.predict_consequence(tks_b, ctx_b, correlated_burst_guard=True)["abstained"]:
            burst_with_guard_fp += 1

        # 3. Dictionary misspecification: latent meaning flips conditioned on an unmodeled hidden bit -> balanced outcomes -> abstains
        tks_m = (ANONYMOUS_VOCAB[5], ANONYMOUS_VOCAB[6])
        for s_i in range(20):
            y_m = 1 if (s_i % 2 == 0) else -1
            r1.observe_experience(tks_m, ctx_b, 3.0 * y_m, False, y_m)
        if r1.predict_consequence(tks_m, ctx_b)["abstained"]:
            misspec_abstained += 1

    return {
        "n_worlds": n_worlds,
        "unknown_token_abstention": f"{unk_abstained}/{n_worlds}",
        "correlated_burst_no_guard_fp": burst_no_guard_fp,
        "correlated_burst_with_guard_fp": burst_with_guard_fp,
        "dictionary_misspec_abstention": f"{misspec_abstained}/{n_worlds}",
    }


def main() -> None:
    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=0.100, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.add_prior_usage(cpu_seconds=2.4062, wall_seconds=2.5)
    ledger.check_guards("c06_track_a_launch")

    v0_b48 = test_v0_acquisition_strategies(n_worlds=30, budget_B=48)
    v0_b160 = test_v0_acquisition_strategies(n_worlds=30, budget_B=160)
    v2_n8_replay = test_v2_forced_guess_repair(n_worlds=20, n_clean_obs=8)
    v2_n16_cal = test_v2_forced_guess_repair(n_worlds=20, n_clean_obs=16)
    stress = test_correlated_unknown_misspec(n_worlds=30)
    snap = ledger.check_guards("c06_track_a_complete")

    r1_v2 = v2_n16_cal["REPAIRED_V2_R1_MULTIPLICITY"]
    passed = (
        r1_v2["forced_err"] == 0
        and r1_v2["resolvable_ok"] == r1_v2["resolvable_tot"]
        and v2_n8_replay["REPAIRED_V2_R1_MULTIPLICITY"]["forced_err"] == 0
        and v0_b160["3_TARGETED_QUESTIONING"]["rare_gated_pulse_hit_rate"] > v0_b160["1_PASSIVE_OBSERVATION"]["rare_gated_pulse_hit_rate"]
    )

    receipt = {
        "campaign": "LG-C01",
        "commission": "Commission-06",
        "track": "Track-A",
        "branch": "SEAM_REPAIRS",
        "attempt": "a020",
        "status": "PASS" if passed else "HOLD_PARTIAL",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "v0_acquisition_comparison_B48": v0_b48,
        "v0_acquisition_comparison_B160": v0_b160,
        "v2_n8_replay_comparison": v2_n8_replay,
        "v2_n16_calibrated_repair": v2_n16_cal,
        "stress_controls": stress,
        "resource_ledger": ledger.to_dict(),
    }
    out_dir = ROOT / "results" / "commission06"
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "c06_track_a_seam_repairs.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"Track A Seam Repairs: {receipt['status']} | CPU={snap['elapsed_cpu_s']:.2f}s ({snap['elapsed_cpu_core_hours']:.5f}h) | RSS={snap['process_peak_rss_gib']:.3f}GiB")
    print("  V0 Acquisition (B=160):", json.dumps(v0_b160, indent=2))
    print("  V2 Repair (n=16):", json.dumps(v2_n16_cal, indent=2))
    print("  Stress:", json.dumps(stress, indent=2))


if __name__ == "__main__":
    main()
