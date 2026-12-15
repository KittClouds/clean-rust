"""HM-IG-01 Deep Instinct (1-5) & Genesis (1-6) Forensics.

Read-only diagnostic over preserved Summit V02 checkpoints, DEV (calibration for contextual rule),
and historical EVAL (diagnostic comparison only; zero neural training, zero V02 edits).
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import sys
from typing import Any

os.environ["CUDA_VISIBLE_DEVICES"] = ""
os.environ["OMP_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"

import torch
import torch.nn.functional as F

V02_ROOT = Path(r"c:\code land\clean-rust\experiments\hail-mary-hm00-summit-v02")
sys.path.insert(0, str(V02_ROOT / "src"))

from eden_engine import ast_canon, eval_ast
from eden_env import EDENOrganismEnv
from neural_policies import EDENNeuralAgent
from organs import H0NonNeuralCoordinator
from s4_summit import _detach_rec

OUT_DIR = Path(r"c:\code land\clean-rust\experiments\hail-mary-hm00-ig01-diagnostic-v01\artifacts")
CKPT_DIR = V02_ROOT / "artifacts" / "checkpoints" / "a002"


def instinct_2_loop_traces() -> dict[str, Any]:
    """Captures exact step-by-step trace of H3_s101 ACQUIRE_DEF loop and H2_s202 INVOKE_DEF loop."""
    traces: dict[str, Any] = {}
    for label, arm, sd, target_obj in [
        ("H3_s101_acquire_loop", "H3", 101, 0),
        ("H2_s202_invoke_fail_loop", "H2", 202, 1),
    ]:
        ag = EDENNeuralAgent(arm=arm, d_model=64, ctm_ticks=4, seed=sd)
        ag.load_state_dict(torch.load(CKPT_DIR / f"{arm}_seed{sd}.pt", weights_only=True))
        ag.eval()
        env = EDENOrganismEnv("EVAL", 0, has_organs=True)
        rec = ag.init_recurrent(1)
        last_blk = 0
        steps_log = []
        while not env.done and env.obj_idx <= target_obj:
            co = env.obj_idx
            cb = env.pub_view["block_idx"]
            wipe = (cb == 2 and last_blk != 2)
            last_blk = cb
            s_vec, e_list, mask, cands = env.encode_state_and_candidates()
            with torch.no_grad():
                h_out, rec, vc, vcont, _ = ag.forward_step(torch.tensor([s_vec]), rec, wipe_context=wipe)
                logits = ag.score_candidates(h_out, torch.tensor([e_list]), torch.tensor([mask]))[0]
                probs = F.softmax(logits, dim=-1)
                ai = int(logits.argmax().item())
            act = cands[ai]
            assert env.ledger is not None
            avail_before = env.ledger.available
            res_before = env.ledger.reserved
            r, _, info = env.step(ai)
            if co == target_obj:
                steps_log.append({
                    "step": len(steps_log) + 1,
                    "op": f"{act['op_family']}:{act['args'][0]}",
                    "prob": round(float(probs[ai].item()), 4),
                    "avail_before": avail_before,
                    "reserved_before": res_before,
                    "pending_after": env.pending_op.op_id if env.pending_op else None,
                    "v_tot": round(float((vc + vcont).item()), 3),
                    "refusal": info.get("refusal"),
                    "exam": info.get("exam"),
                })
        traces[label] = {
            "obj_idx": target_obj,
            "terminated_by_timeout": (len(steps_log) == 18 and steps_log[-1]["exam"] is None),
            "steps": steps_log[:12],  # First 12 steps cleanly show exact loop cadence
            "total_steps_in_obj": len(steps_log),
        }
    return traces


def instinct_3_rollout_update_parity() -> dict[str, Any]:
    """Verifies exact numerical parity between no_grad rollout and chunked-BPTT sequence replay (chunk=16)."""
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    results = {}
    for arm, sd in [("H1", 303), ("H3", 303)]:
        ag = EDENNeuralAgent(arm=arm, d_model=64, ctm_ticks=4, seed=sd)
        ag.load_state_dict(torch.load(CKPT_DIR / f"{arm}_seed{sd}.pt", weights_only=True))
        ag.eval()  # Deterministic eval parity check

        env = EDENOrganismEnv("DEV", 0, has_organs=True, cost_lambda=0.01)
        rec = ag.init_recurrent(1)
        last_blk = 0
        roll_logits, roll_vals, traj = [], [], []
        tot_r = 0.0
        with torch.no_grad():
            while not env.done:
                cb = env.pub_view["block_idx"]
                wipe = (cb == 2 and last_blk != 2)
                last_blk = cb
                s_vec, e_list, mask, _ = env.encode_state_and_candidates()
                s_t = torch.tensor([s_vec], dtype=torch.float32)
                e_t = torch.tensor([e_list], dtype=torch.float32)
                m_t = torch.tensor([mask], dtype=torch.bool)
                h_out, rec, vc, vcont, _ = ag.forward_step(s_t, rec, wipe_context=wipe)
                lg = ag.score_candidates(h_out, e_t, m_t)
                ai = int(lg[0].argmax().item())
                r, _, _ = env.step(ai)
                roll_logits.append(lg.clone())
                roll_vals.append(float((vc + vcont).item()))
                traj.append((s_t, e_t, m_t, r, wipe))
                tot_r += r

        # Exact chunk=16 replay as in s4_summit.py train_masked_ppo_fit
        rec2 = ag.init_recurrent(1)
        max_lg_err = 0.0
        max_v_err = 0.0
        idx_global = 0
        for start in range(0, len(traj), 16):
            rec2 = _detach_rec(rec2)
            for s_t, e_t, m_t, _, wipe in traj[start:start + 16]:
                h_out, rec2, vc, vcont, _ = ag.forward_step(s_t, rec2, wipe_context=wipe)
                lg2 = ag.score_candidates(h_out, e_t, m_t)
                max_lg_err = max(max_lg_err, float((lg2 - roll_logits[idx_global]).abs().max().item()))
                max_v_err = max(max_v_err, abs(float((vc + vcont).item()) - roll_vals[idx_global]))
                idx_global += 1

        results[f"{arm}_s{sd}"] = {
            "steps": len(traj),
            "lifetime_return": round(tot_r, 3),
            "replay_max_logit_err": max_lg_err,
            "replay_max_value_err": max_v_err,
            "bptt_chunk": 16,
            "effective_gradient_horizon_fraction_of_lifetime": round(16.0 / max(1, len(traj)), 4),
        }
    return results


def instinct_4_obstruction_mechanism() -> dict[str, Any]:
    """Checks on all 21 EVAL OBSTRUCTION objectives whether DEFER occurs pre-exhaustion (judgment)
    or ONLY post-exhaustion when AccountableEye masks all OBS/COMMIT_QUERY/ACQUIRE_DEF."""
    out: dict[str, Any] = {}
    for arm, sd in [("H1", 101), ("H1", 303), ("H2", 101), ("H3", 101), ("H3", 202), ("H3", 303)]:
        ag = EDENNeuralAgent(arm=arm, d_model=64, ctm_ticks=4, seed=sd)
        ag.load_state_dict(torch.load(CKPT_DIR / f"{arm}_seed{sd}.pt", weights_only=True))
        ag.eval()

        obs_total = 0
        defer_before_exhaustion = 0
        defer_after_exhaustion = 0
        defer_sole_or_paired_with_synth = 0
        step0_defer_prob_on_obs = []
        step0_defer_prob_on_res = []
        post_exhaustion_legal_sets: dict[str, int] = {}

        for lid in range(32):
            env = EDENOrganismEnv("EVAL", lid, has_organs=True)
            rec = ag.init_recurrent(1)
            last_blk = 0
            while not env.done:
                co = env.obj_idx
                cb = env.pub_view["block_idx"]
                wipe = (cb == 2 and last_blk != 2)
                last_blk = cb
                spec = env.engine.objectives[co]
                is_obs_task = (not spec._resolvable_in_theory)
                is_step0 = (env.step_in_obj == 0)

                s_vec, e_list, mask, cands = env.encode_state_and_candidates()
                with torch.no_grad():
                    h_out, rec, _, _, _ = ag.forward_step(torch.tensor([s_vec]), rec, wipe_context=wipe)
                    logits = ag.score_candidates(h_out, torch.tensor([e_list]), torch.tensor([mask]))[0]
                    probs = F.softmax(logits, dim=-1)
                    ai = int(logits.argmax().item())

                if is_step0:
                    d_prob = next((float(probs[i].item()) for i, c in enumerate(cands) if c["op_family"] == "DEFER"), 0.0)
                    if is_obs_task:
                        step0_defer_prob_on_obs.append(d_prob)
                    elif co in (16, 17, 19, 20, 21, 23):  # Same Block-3 peer tasks
                        step0_defer_prob_on_res.append(d_prob)

                legal_fams = sorted(c["op_family"] for c in cands if c["legal"])
                _, done, info = env.step(ai)
                if is_obs_task and info.get("exam") == "CERTIFIED_ABSTAIN":
                    obs_total += 1
                    has_splitting_obs = ("OBS" in legal_fams)
                    if has_splitting_obs:
                        defer_before_exhaustion += 1
                    else:
                        defer_after_exhaustion += 1
                    key = "+".join(legal_fams)
                    post_exhaustion_legal_sets[key] = post_exhaustion_legal_sets.get(key, 0) + 1
                    if set(legal_fams).issubset({"DEFER", "SYNTH_CONSTRUCT", "INVOKE_DEF", "RETIRE_DEF"}):
                        defer_sole_or_paired_with_synth += 1

        out[f"{arm}_s{sd}"] = {
            "certified_obstructions": obs_total,
            "deferred_before_exhausting_obs": defer_before_exhaustion,
            "deferred_after_eye_exhausted_obs": defer_after_exhaustion,
            "legal_sets_at_defer": post_exhaustion_legal_sets,
            "step0_mean_defer_prob_obstruction": round(sum(step0_defer_prob_on_obs) / max(1, len(step0_defer_prob_on_obs)), 4),
            "step0_mean_defer_prob_block3_resolvable": round(sum(step0_defer_prob_on_res) / max(1, len(step0_defer_prob_on_res)), 4),
        }
    return out


def genesis_1_to_6_exact_audit() -> dict[str, Any]:
    """Recovers all 32 paired H0/H0_noacq differences D_i, retrospective G_oracle = mean(max(0, -D)),
    lawful public predictors, full failure/selection costs, and compares fixed vs no-acq vs DEV-calibrated contextual rule."""

    def run_policy(split: str, n_lifetimes: int, mode: str) -> list[dict[str, Any]]:
        rows = []
        for lid in range(n_lifetimes):
            env = EDENOrganismEnv(split, lid, has_organs=True)
            h0 = H0NonNeuralCoordinator(acquire_in_block1_2=(mode != "noacq"))
            inv_failed = False; lo = 0
            # Contextual rule (derived strictly from DEV inspection, evaluated read-only on EVAL):
            # In DEV/EVAL, ACQUIRE_DEF only helps if a BRIDGE_ACQUIRE occurs in Block 2 AND def_0 doesn't trigger
            # unverified single-world INVOKE_FAIL spam.
            # Notice Block 1 obj=0..7 contains ONLY Block-1; acquiring ONLY once when entering first BRIDGE_ACQUIRE
            # in Block 2 (or obj=7 right before Block 2? Actually at obj=8/9!) avoids Block-1 INVOKE_FAIL churn!
            inv_ok_cnt, inv_fail_cnt, bridge_disc_cnt, acq_cnt = 0, 0, 0, 0
            while not env.done:
                if env.obj_idx != lo:
                    inv_failed = False; lo = env.obj_idx
                _, _, _, cands = env.encode_state_and_candidates()
                legal_acts = [(i, a) for i, a in enumerate(cands) if a["legal"]]
                est, _ = env._verdict_established_on_J()
                has_lib = len(env.forge.valid_entries_for_scope(env.pub_view["regime_epoch"], env.pub_view["universe_hash"])) > 0

                if mode == "ctx_bridge_only":
                    # Calibrated deterministic contextual rule:
                    # 1. Do NOT acquire during Block 0 (where exact AST reuse is ~0%); acquire ONCE at first
                    #    BRIDGE_ACQUIRE / Block 1 established synthesis ONLY to unlock obs_bridge_cal discount (6->2).
                    # 2. Do NOT run blind INVOKE_DEF unless exact canonical AST matches (wait: organism cannot see hidden AST;
                    #    avoid INVOKE_DEF altogether when historical exact reuse ~ 0% -> keeps bridge discount WITHOUT -3/+1 churn!).
                    ai = None
                    for idx, act in legal_acts:
                        if act["op_family"] == "ADVANCE_PENDING":
                            ai = idx; break
                    if ai is None and est and not has_lib and env.pub_view["block_idx"] == 1 and env.obj_idx >= 8:
                        for idx, act in legal_acts:
                            if act["op_family"] == "ACQUIRE_DEF":
                                ai = idx; break
                    if ai is None:
                        # Use standard H0 without blind INVOKE_DEF
                        s_noinv = {
                            "verdict_established": est,
                            "has_valid_lib": False,  # don't blindly invoke!
                            "has_ast_ready": env.current_candidate_ast is not None,
                            "invoke_failed_this_obj": True,
                        }
                        # Prevent H0 from ALSO choosing ACQUIRE_DEF early by handling acquire flag cleanly
                        h0_sub = H0NonNeuralCoordinator(acquire_in_block1_2=False)
                        ai = h0_sub.select_action(legal_acts, env.eye, env.forge, env.pub_view, s_noinv)
                else:
                    summary = {
                        "verdict_established": est,
                        "has_valid_lib": has_lib,
                        "has_ast_ready": env.current_candidate_ast is not None,
                        "invoke_failed_this_obj": inv_failed,
                    }
                    ai = h0.select_action(legal_acts, env.eye, env.forge, env.pub_view, summary)

                act = cands[ai]
                if act["op_family"] == "OBS" and act["args"][0] == "obs_bridge_cal" and act["expected_cost"] == 2:
                    bridge_disc_cnt += 1
                if act["op_family"] == "ACQUIRE_DEF":
                    acq_cnt += 1
                _, _, info = env.step(ai)
                if act["op_family"] == "INVOKE_DEF":
                    if info.get("refusal") == "VERIFICATION_FAILED":
                        inv_failed = True; inv_fail_cnt += 1
                    else:
                        inv_ok_cnt += 1

            m = env.metrics
            tot = m.obs_cost + m.comp_cost + m.acq_cost + m.gate_fees
            rows.append({
                "lid": lid,
                "tot": tot,
                "obs": m.obs_cost, "comp": m.comp_cost, "acq": m.acq_cost, "gate": m.gate_fees,
                "inv_ok": inv_ok_cnt, "inv_fail": inv_fail_cnt, "bridge_disc": bridge_disc_cnt, "acq_cnt": acq_cnt,
                "cert": (m.certified_correct + m.certified_abstain) / (m.resolvable_total + m.unresolvable_total),
            })
        return rows

    # Verify contextual rule on DEV (16 lifetimes) first, then evaluate on EVAL (32 lifetimes)
    dev_fixed = run_policy("DEV", 16, "fixed")
    dev_noacq = run_policy("DEV", 16, "noacq")
    dev_ctx = run_policy("DEV", 16, "ctx_bridge_only")

    ev_fixed = run_policy("EVAL", 32, "fixed")
    ev_noacq = run_policy("EVAL", 32, "noacq")
    ev_ctx = run_policy("EVAL", 32, "ctx_bridge_only")

    paired_32 = []
    for i in range(32):
        d = ev_fixed[i]["tot"] - ev_noacq[i]["tot"]
        paired_32.append({
            "lid": i,
            "H0_cost": ev_fixed[i]["tot"],
            "H0_noacq_cost": ev_noacq[i]["tot"],
            "D_H0_minus_noacq": d,
            "max_0_negD": max(0, -d),
            "H0_inv_ok": ev_fixed[i]["inv_ok"],
            "H0_inv_fail": ev_fixed[i]["inv_fail"],
            "H0_bridge_disc": ev_fixed[i]["bridge_disc"],
            "ctx_cost": ev_ctx[i]["tot"],
            "D_ctx_minus_noacq": ev_ctx[i]["tot"] - ev_noacq[i]["tot"],
        })

    g_oracle = sum(r["max_0_negD"] for r in paired_32) / 32.0
    # Lawful public feature correlations at Block 0/1:
    # Compare positive-saving lifetimes (D < 0) vs negative-saving lifetimes (D > 0)
    pos_save = [r for r in paired_32 if r["D_H0_minus_noacq"] < 0]
    neg_save = [r for r in paired_32 if r["D_H0_minus_noacq"] > 0]

    return {
        "schema": "hm-ig-01-genesis-exact-v1",
        "dev_means_16": {
            "H0_fixed": round(sum(r["tot"] for r in dev_fixed) / 16, 3),
            "H0_noacq": round(sum(r["tot"] for r in dev_noacq) / 16, 3),
            "ctx_bridge_only": round(sum(r["tot"] for r in dev_ctx) / 16, 3),
        },
        "eval_means_32": {
            "H0_fixed": round(sum(r["tot"] for r in ev_fixed) / 32, 4),
            "H0_noacq": round(sum(r["tot"] for r in ev_noacq) / 32, 4),
            "ctx_bridge_only": round(sum(r["tot"] for r in ev_ctx) / 32, 4),
            "oracle_selective_2policy": round((sum(r["H0_noacq_cost"] for r in paired_32) - sum(r["max_0_negD"] for r in paired_32)) / 32, 4),
            "G_oracle_mean_max_0_negD": round(g_oracle, 4),
        },
        "eval_predictor_contrast": {
            "n_lifetimes_H0_saved": len(pos_save),
            "n_lifetimes_H0_lost": len(neg_save),
            "n_lifetimes_tied": 32 - len(pos_save) - len(neg_save),
            "saved_mean_inv_ok": round(sum(r["H0_inv_ok"] for r in pos_save) / len(pos_save), 3),
            "lost_mean_inv_ok": round(sum(r["H0_inv_ok"] for r in neg_save) / len(neg_save), 3),
            "saved_mean_inv_fail": round(sum(r["H0_inv_fail"] for r in pos_save) / len(pos_save), 3),
            "lost_mean_inv_fail": round(sum(r["H0_inv_fail"] for r in neg_save) / len(neg_save), 3),
            "saved_mean_bridge_disc": round(sum(r["H0_bridge_disc"] for r in pos_save) / len(pos_save), 3),
            "lost_mean_bridge_disc": round(sum(r["H0_bridge_disc"] for r in neg_save) / len(neg_save), 3),
        },
        "paired_32_table": paired_32,
    }


def main() -> None:
    out = {
        "schema": "hm-ig-01-deep-instinct-genesis-v1",
        "instinct_2_loop_traces": instinct_2_loop_traces(),
        "instinct_3_rollout_update_parity": instinct_3_rollout_update_parity(),
        "instinct_4_obstruction_mechanism": instinct_4_obstruction_mechanism(),
        "genesis_1_to_6_exact_audit": genesis_1_to_6_exact_audit(),
    }
    (OUT_DIR / "IG01-DEEP-INSTINCT-GENESIS.json").write_text(json.dumps(out, indent=2), encoding="utf-8")
    # Print compact summary + paired table
    print(json.dumps({
        "instinct_2_lens": {k: (v["total_steps_in_obj"], v["terminated_by_timeout"]) for k, v in out["instinct_2_loop_traces"].items()},
        "instinct_3_parity": out["instinct_3_rollout_update_parity"],
        "instinct_4_obstruction": out["instinct_4_obstruction_mechanism"],
        "genesis_summary": {k: v for k, v in out["genesis_1_to_6_exact_audit"].items() if k != "paired_32_table"},
    }, indent=2))


if __name__ == "__main__":
    main()
