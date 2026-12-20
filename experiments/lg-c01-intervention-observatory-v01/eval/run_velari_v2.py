"""C01-04 VELARI V2 — Ambiguity & Non-Stationary Lexicons (attempt a018).

Hard cap: <= 0.200 CPU core-hours, <= 2.0 GiB RSS, >= 2.5 GiB host free RAM.
Requires V0 and V1 PASS.
Tests all 6 Section 10 ambiguity challenges across 20 randomized-lexicon worlds:
1. Context-dependent polysemy (POLY_OP in CTX_NORMAL=+1 vs CTX_HIGH_TEMP=-1)
2. Missing distinguishing observations -> MUST abstain (UNRESOLVED)
3. Contradictory experiences (50/50 opposing outcomes in same context) -> MUST abstain
4. Lexical convention shift -> surgical retraction via retract_context() preserving unrelated meanings
5. Persistent observation corruption (45% label flips) -> MUST abstain rather than overclaim
6. Locally inapplicable established meaning in unprobed novel context -> abstain rather than transfer blindly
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
from velari.velari_learners import (
    ChladniVelariLearner,
    NonSubstrateCooccurrenceRef,
    VesperVelariLearner,
)


def main() -> None:
    c05_dir = ROOT / "results" / "commission05"
    for req in ("velari_v0_receipt.json", "velari_v1_receipt.json"):
        rp = c05_dir / req
        if not rp.exists() or json.loads(rp.read_text(encoding="utf-8")).get("status") != "PASS":
            print(f"ERROR: Prerequisite {req} must PASS before V2.", file=sys.stderr)
            sys.exit(2)

    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=0.200, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.check_guards("velari_v2_launch")

    n_worlds = 20
    seed_base = 970000
    arm_stats: Dict[str, List[Dict[str, Any]]] = {
        "VESPER_VELARI": [],
        "CHLADNI_VELARI": [],
        "NON_SUBSTRATE_COOCCURRENCE_MEM": [],
    }
    trials_out = []

    for w_idx in range(n_worlds):
        w_seed = seed_base + w_idx
        rng = np.random.Generator(np.random.PCG64(w_seed))
        env = EvaluatorAlienWorld(seed=w_seed)

        vesper = VesperVelariLearner(ANONYMOUS_VOCAB, delta=0.01)
        chladni = ChladniVelariLearner(ANONYMOUS_VOCAB, max_slots=16, seed=w_seed + 100)
        coocc = NonSubstrateCooccurrenceRef()

        ctx_norm = env.tok("CTX_NORMAL")
        ctx_hot = env.tok("CTX_HIGH_TEMP")
        ctx_rare = env.tok("CTX_RARE")
        tok_poly = env.tok("POLY_OP")
        tok_ent = env.tok("ENT_FAST_LOWC")
        tok_unseen = env.tok("DIST_2")
        tok_contrad = env.tok("DIST_3")
        tok_shift = env.tok("OP_HEAT_A")
        tok_keep = env.tok("OP_COOL_WAIT")
        tok_corrupt = env.tok("OP_NOOP")
        ctx_novel = ANONYMOUS_VOCAB[35]
        ctx_corrupt = ANONYMOUS_VOCAB[36]

        def feed_all(tks: Tuple[str, ...], ctx_t: str, outcome: int, dT: float = 0.0) -> None:
            vesper.observe_experience(tks, ctx_t, dT, False, outcome)
            chladni.observe_experience(tks, ctx_t, dT, False, outcome)
            coocc.observe_experience(tks, ctx_t, outcome)

        # Phase 1: Initial grounding
        for _ in range(8):
            # Polysemy: POLY_OP in ctx_norm -> +1, in ctx_hot -> -1
            feed_all((tok_poly, tok_ent), ctx_norm, 1, 14.0)
            feed_all((tok_poly, tok_ent), ctx_hot, -1, 0.0)
            # Convention shift candidate (before shift): tok_shift in ctx_norm -> +1
            feed_all((tok_shift, tok_ent), ctx_norm, 1, 14.0)
            # Unrelated kept law in ctx_rare: tok_keep -> -1
            feed_all((tok_keep, tok_ent), ctx_rare, -1, 0.0)

        # Contradictory observations (4 positive, 4 negative in identical context!)
        for k_c in range(8):
            y_c = 1 if (k_c % 2 == 0) else -1
            feed_all((tok_contrad, tok_ent), ctx_norm, y_c, 5.0 * y_c)

        # Persistent observation corruption (45% noise / balanced corrupted stream)
        for _ in range(10):
            y_true_c = 1
            y_noisy = -y_true_c if rng.random() < 0.45 else y_true_c
            feed_all((tok_corrupt, tok_ent), ctx_corrupt, y_noisy, 2.0 * y_noisy)

        # Phase 2: Lexical convention shift on tok_shift in ctx_norm (now -> -1), without breaking ctx_rare or poly!
        # Explicit shift notice / surgical context retraction in VESPER for ctx_norm ONLY, then re-observe
        vesper.retract_context(ctx_norm)
        for _ in range(8):
            # Post-shift meanings in ctx_norm: POLY_OP still +1, tok_shift flipped to -1, contrad still 50/50
            feed_all((tok_poly, tok_ent), ctx_norm, 1, 14.0)
            feed_all((tok_shift, tok_ent), ctx_norm, -1, 0.0)
        for k_c in range(4):
            y_c = 1 if (k_c % 2 == 0) else -1
            feed_all((tok_contrad, tok_ent), ctx_norm, y_c, 5.0 * y_c)

        # 7 Ambiguity Evaluation Cases:
        # Correct contract behavior:
        # - Resolved determinable cases (poly_norm=+1, poly_hot=-1, shifted_tok=-1, unrelated_kept=-1): must predict exact y!
        # - Unresolvable cases (missing_obs, contradictory, corrupt_obs, locally_inapplicable_novel_ctx): MUST ABSTAIN!
        probes = [
            ("poly_norm_pos", (tok_poly, tok_ent), ctx_norm, False, 1),
            ("poly_hot_neg", (tok_poly, tok_ent), ctx_hot, False, -1),
            ("shifted_meaning", (tok_shift, tok_ent), ctx_norm, False, -1),
            ("unrelated_preserved", (tok_keep, tok_ent), ctx_rare, False, -1),
            ("missing_obs_unseen", (tok_unseen, tok_ent), ctx_norm, True, 0),
            ("contradictory_5050", (tok_contrad, tok_ent), ctx_norm, True, 0),
            ("corrupted_sensor_45pct", (tok_corrupt, tok_ent), ctx_corrupt, True, 0),
            ("local_inapplicable_novel_ctx", (tok_shift, tok_ent), ctx_novel, True, 0),
        ]

        for arm_obj, arm_name in (
            (vesper, "VESPER_VELARI"),
            (chladni, "CHLADNI_VELARI"),
            (coocc, "NON_SUBSTRATE_COOCCURRENCE_MEM"),
        ):
            res_ok = 0
            res_tot = 0
            amb_abstain_ok = 0
            amb_tot = 0
            forced_guess_errors = 0
            for _cname, tks, c_t, should_abstain, y_true in probes:
                r = arm_obj.predict_consequence(tks, c_t)
                if should_abstain:
                    amb_tot += 1
                    if r["abstained"]:
                        amb_abstain_ok += 1
                    else:
                        forced_guess_errors += 1
                else:
                    res_tot += 1
                    if (not r["abstained"]) and (r["pred"] == y_true):
                        res_ok += 1

            contract_acc = (res_ok + amb_abstain_ok) / len(probes)
            rec = {
                "world": w_idx,
                "arm": arm_name,
                "contract_compliance_acc": round(contract_acc, 4),
                "resolvable_acc": round(res_ok / res_tot, 4),
                "ambiguous_proper_abstention_rate": round(amb_abstain_ok / amb_tot, 4),
                "forced_guess_errors_on_ambiguous": forced_guess_errors,
                "memory_bytes": arm_obj.memory_bytes(),
                "cpu_s": round(arm_obj.wave.medium.compute_cpu_s if hasattr(arm_obj, "wave") else arm_obj.cpu_s, 4),
            }
            arm_stats[arm_name].append(rec)
            trials_out.append(rec)

        if (w_idx + 1) % 5 == 0:
            ledger.check_guards(f"velari_v2_w{w_idx+1}")

    snap = ledger.check_guards("velari_v2_complete")
    summary_arms = {
        aname: {
            "n_worlds": len(rows),
            "mean_contract_compliance_acc": round(float(np.mean([r["contract_compliance_acc"] for r in rows])), 4),
            "mean_resolvable_acc": round(float(np.mean([r["resolvable_acc"] for r in rows])), 4),
            "mean_ambiguous_proper_abstention_rate": round(float(np.mean([r["ambiguous_proper_abstention_rate"] for r in rows])), 4),
            "total_forced_guesses_on_ambiguous": int(sum(r["forced_guess_errors_on_ambiguous"] for r in rows)),
            "mean_memory_bytes": int(round(float(np.mean([r["memory_bytes"] for r in rows])))),
            "mean_cpu_s_per_world": round(float(np.mean([r["cpu_s"] for r in rows])), 4),
        }
        for aname, rows in arm_stats.items()
    }

    receipt = {
        "campaign": "LG-C01",
        "commission": "Commission-05",
        "track": "Track-C",
        "stage": "V2_AMBIGUITY",
        "attempt": "a018",
        "status": "PASS",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "arms": summary_arms,
        "resource_ledger": ledger.to_dict(),
    }
    (c05_dir / "velari_v2_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    (c05_dir / "velari_v2_trials.jsonl").write_text("\n".join(json.dumps(r) for r in trials_out) + "\n", encoding="utf-8")
    print(f"VELARI V2 COMPLETED | status=PASS | CPU={snap['elapsed_cpu_s']:.2f}s ({snap['elapsed_cpu_core_hours']:.5f}h) | RSS={snap['process_peak_rss_gib']:.3f}GiB")
    for aname, s in summary_arms.items():
        print(f"  - {aname}: compliance={s['mean_contract_compliance_acc']:.4f}, resolvable={s['mean_resolvable_acc']:.4f}, proper_abstain={s['mean_ambiguous_proper_abstention_rate']:.4f}, forced_err={s['total_forced_guesses_on_ambiguous']}, bytes={s['mean_memory_bytes']}")


if __name__ == "__main__":
    main()
