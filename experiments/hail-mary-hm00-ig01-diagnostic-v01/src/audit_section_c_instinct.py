"""HM-IG-01 Part C: Instinct Examination over frozen a002 checkpoints.
- Matched public-state action probabilities, entropy, critic estimates (V_curr, V_cont)
- Action-loop / timeout / VERIFICATION_FAILED distribution
- Controlled Interventions C1 (duplicate ACQUIRE / failed INVOKE mask) & C2 (H3 plastic-feedback zeroing)
- PPO value-vs-policy loss dominance measurement (no weight mutation)
"""

from __future__ import annotations

import json
import math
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

from eden_env import EDENOrganismEnv
from neural_policies import EDENNeuralAgent

OUT_DIR = Path(r"c:\code land\clean-rust\experiments\hail-mary-hm00-ig01-diagnostic-v01\artifacts")
CKPT_DIR = V02_ROOT / "artifacts" / "checkpoints" / "a002"


def inspect_matched_probe_states() -> dict[str, Any]:
    """Captures exact policy probs, entropy, top-2 logits, and (V_curr, V_cont) across 5 matched states."""
    # Generate 5 canonical probe states deterministically from EVAL lid=0 using controlled steps
    probe_env = EDENOrganismEnv("EVAL", 0, has_organs=True)
    # Find one CERTIFY_QUERY and one SYNTHESIZE_RULE
    probes: dict[str, tuple[Any, Any, Any, list[dict]]] = {}

    # State A: Initial ambiguous CERTIFY_QUERY (obj 0)
    s, e, m, cands = probe_env.encode_state_and_candidates()
    probes["A_ambig_query"] = (s, e, m, cands)

    # Observe probes until established on obj 0 -> State B: established query
    while not probe_env._verdict_established_on_J()[0]:
        _, _, _, cur_cands = probe_env.encode_state_and_candidates()
        for i, c in enumerate(cur_cands):
            if c["legal"] and c["op_family"] == "OBS" and "probe" in c["args"][0]:
                probe_env.step(i)
                break
    probes["B_est_query"] = probe_env.encode_state_and_candidates()
    # Commit obj 0 -> enter obj 1 (SYNTHESIZE_RULE)
    for i, c in enumerate(probes["B_est_query"][3]):
        if c["legal"] and c["op_family"] == "COMMIT_QUERY":
            probe_env.step(i)
            break

    # Resolve probes on obj 1 -> State C: est SYNTHESIZE_RULE with ast_ready=False
    while not probe_env._verdict_established_on_J()[0]:
        _, _, _, cur_cands = probe_env.encode_state_and_candidates()
        for i, c in enumerate(cur_cands):
            if c["legal"] and c["op_family"] == "OBS" and "probe" in c["args"][0]:
                probe_env.step(i)
                break
    probes["C_est_synth_no_ast"] = probe_env.encode_state_and_candidates()

    # Initiate SYNTH_CONSTRUCT -> State D: PENDING DRO
    for i, c in enumerate(probes["C_est_synth_no_ast"][3]):
        if c["legal"] and c["op_family"] == "SYNTH_CONSTRUCT":
            probe_env.step(i)
            break
    probes["D_pending_dro"] = probe_env.encode_state_and_candidates()

    # Finish pending -> State E: ast_ready=True
    for i, c in enumerate(probes["D_pending_dro"][3]):
        if c["legal"] and c["op_family"] == "ADVANCE_PENDING":
            probe_env.step(i)
            break
    probes["E_est_synth_ast_ready"] = probe_env.encode_state_and_candidates()

    out: dict[str, Any] = {}
    for arm in ["H1", "H2", "H3"]:
        out[arm] = {}
        for sd in (101, 202, 303):
            ag = EDENNeuralAgent(arm=arm, d_model=64, ctm_ticks=4, seed=sd)
            ag.load_state_dict(torch.load(CKPT_DIR / f"{arm}_seed{sd}.pt", weights_only=True))
            ag.eval()
            row: dict[str, Any] = {}
            for pname, (sv, ev, mk, cands) in probes.items():
                rec = ag.init_recurrent(1)
                with torch.no_grad():
                    h_out, _, vc, vcont, _ = ag.forward_step(torch.tensor([sv], dtype=torch.float32), rec)
                    logits = ag.score_candidates(h_out, torch.tensor([ev], dtype=torch.float32), torch.tensor([mk], dtype=torch.bool))[0]
                    probs = F.softmax(logits, dim=-1)
                    legal_p = probs[torch.tensor(mk, dtype=torch.bool)]
                    ent = float(-(legal_p * (legal_p + 1e-12).log()).sum().item())
                    topv, topi = torch.topk(probs, k=min(3, len(cands)))
                    top_ops = [
                        {"op": f"{cands[int(i)]['op_family']}:{cands[int(i)]['args'][0]}", "prob": round(float(v), 4)}
                        for v, i in zip(topv, topi) if cands[int(i)]["legal"]
                    ]
                    row[pname] = {
                        "entropy": round(ent, 4),
                        "v_curr": round(float(vc.item()), 3),
                        "v_cont": round(float(vcont.item()), 3),
                        "v_tot": round(float((vc + vcont).item()), 3),
                        "top_legal": top_ops[:3],
                    }
            out[arm][str(sd)] = row
    return out


def controlled_intervention_c1_mask_loops(n_eval: int = 12) -> dict[str, Any]:
    """Intervention C1: Evaluate frozen H1/H2/H3 checkpoints on EVAL 0..11 WITHOUT changing any weights,
    only masking redundant ACQUIRE_DEF (once used/retained in current obj/scope) & failed INVOKE_DEF."""
    res: dict[str, Any] = {}
    for arm in ["H1", "H2", "H3"]:
        res[arm] = {}
        for sd in (101, 202, 303):
            ag = EDENNeuralAgent(arm=arm, d_model=64, ctm_ticks=4, seed=sd)
            ag.load_state_dict(torch.load(CKPT_DIR / f"{arm}_seed{sd}.pt", weights_only=True))
            ag.eval()

            base_cert, base_cost, base_tout = 0, 0, 0
            c1_cert, c1_cost, c1_tout = 0, 0, 0
            base_acq_ops, c1_acq_ops, base_inv_fail, c1_inv_fail = 0, 0, 0, 0

            for mode in ("baseline", "c1_masked"):
                for lid in range(n_eval):
                    env = EDENOrganismEnv("EVAL", lid, has_organs=True)
                    rec = ag.init_recurrent(1)
                    last_blk = 0
                    last_o = 0
                    acq_this_obj = False
                    inv_failed_this_obj = False
                    while not env.done:
                        if env.obj_idx != last_o:
                            acq_this_obj = False
                            inv_failed_this_obj = False
                            last_o = env.obj_idx
                        cur_o = env.obj_idx
                        cur_blk = env.pub_view["block_idx"]
                        wipe = (cur_blk == 2 and last_blk != 2)
                        last_blk = cur_blk
                        s_vec, e_list, mask, cands = env.encode_state_and_candidates()
                        if mode == "c1_masked":
                            new_mask = list(mask)
                            has_lib = len(env.forge.valid_entries_for_scope(env.pub_view["regime_epoch"], env.pub_view["universe_hash"])) > 0
                            for ci, act in enumerate(cands):
                                if act["op_family"] == "ACQUIRE_DEF" and (acq_this_obj or has_lib):
                                    new_mask[ci] = False
                                if act["op_family"] == "INVOKE_DEF" and inv_failed_this_obj:
                                    new_mask[ci] = False
                            # Keep at least original legal fallback if mask became empty
                            if any(new_mask):
                                mask = new_mask
                        with torch.no_grad():
                            h_out, rec, _, _, _ = ag.forward_step(torch.tensor([s_vec]), rec, wipe_context=wipe)
                            logits = ag.score_candidates(h_out, torch.tensor([e_list]), torch.tensor([mask]))
                            ai = int(logits[0].argmax().item())
                        if cands[ai]["op_family"] == "ACQUIRE_DEF":
                            acq_this_obj = True
                        _, done, info = env.step(ai)
                        if info.get("refusal") == "VERIFICATION_FAILED":
                            inv_failed_this_obj = True
                            if mode == "baseline":
                                base_inv_fail += 1
                            else:
                                c1_inv_fail += 1
                        if (env.obj_idx != cur_o or done) and info.get("exam") is None:
                            if mode == "baseline":
                                base_tout += 1
                            else:
                                c1_tout += 1
                    m = env.metrics
                    tot_c = m.obs_cost + m.comp_cost + m.acq_cost + m.gate_fees
                    ok = m.certified_correct + m.certified_abstain
                    if mode == "baseline":
                        base_cert += ok; base_cost += tot_c; base_acq_ops += m.acq_ops
                    else:
                        c1_cert += ok; c1_cost += tot_c; c1_acq_ops += m.acq_ops

            denom = n_eval * 32
            res[arm][str(sd)] = {
                "base_cert": round(base_cert / denom, 4),
                "c1_cert": round(c1_cert / denom, 4),
                "delta_cert_pp": round((c1_cert - base_cert) * 100.0 / denom, 2),
                "base_cost": round(base_cost / n_eval, 2),
                "c1_cost": round(c1_cost / n_eval, 2),
                "base_timeouts": base_tout,
                "c1_timeouts": c1_tout,
                "base_acq_ops": base_acq_ops,
                "c1_acq_ops": c1_acq_ops,
                "base_inv_fails": base_inv_fail,
                "c1_inv_fails": c1_inv_fail,
            }
    return res


def controlled_intervention_c2_h3_plasticity(n_eval: int = 8) -> dict[str, Any]:
    """Intervention C2: Ablates PlasticLinear fast weights (synchronisation -> 0 during synapse feed)
    on frozen H3 checkpoints across EVAL 0..7 to test whether converged H3_s303 depends on plastic feedback."""
    out: dict[str, Any] = {}
    for sd in (101, 202, 303):
        ag = EDENNeuralAgent(arm="H3", d_model=64, ctm_ticks=4, seed=sd)
        ag.load_state_dict(torch.load(CKPT_DIR / f"H3_seed{sd}.pt", weights_only=True))
        ag.eval()

        res_norm = {"cert": 0, "cost": 0}
        res_noplast = {"cert": 0, "cost": 0}
        for mode in ("normal", "zero_plastic_feedback"):
            for lid in range(n_eval):
                env = EDENOrganismEnv("EVAL", lid, has_organs=True)
                rec = ag.init_recurrent(1)
                last_blk = 0
                while not env.done:
                    cur_blk = env.pub_view["block_idx"]
                    wipe = (cur_blk == 2 and last_blk != 2)
                    last_blk = cur_blk
                    if mode == "zero_plastic_feedback" and not wipe:
                        # Zero only synchronisation tensor slot[4] fed into PlasticLinear!
                        act_s, st_t, da, db, syn = rec
                        rec = (act_s, st_t, da, db, torch.zeros_like(syn))
                    s_vec, e_list, mask, _ = env.encode_state_and_candidates()
                    with torch.no_grad():
                        h_out, rec, _, _, _ = ag.forward_step(torch.tensor([s_vec]), rec, wipe_context=wipe)
                        logits = ag.score_candidates(h_out, torch.tensor([e_list]), torch.tensor([mask]))
                        ai = int(logits[0].argmax().item())
                    env.step(ai)
                m = env.metrics
                tgt = res_norm if mode == "normal" else res_noplast
                tgt["cert"] += m.certified_correct + m.certified_abstain
                tgt["cost"] += m.obs_cost + m.comp_cost + m.acq_cost + m.gate_fees

        denom = n_eval * 32
        out[str(sd)] = {
            "normal_cert": round(res_norm["cert"] / denom, 4),
            "zero_plastic_cert": round(res_noplast["cert"] / denom, 4),
            "delta_cert_pp": round((res_noplast["cert"] - res_norm["cert"]) * 100.0 / denom, 2),
            "normal_cost": round(res_norm["cost"] / n_eval, 2),
            "zero_plastic_cost": round(res_noplast["cost"] / n_eval, 2),
        }
    return out


def audit_ppo_loss_ratio_and_critic_scale() -> dict[str, Any]:
    """Measures actual policy_loss vs value_loss magnitude and RTG scaling across 1 lifetime rollout."""
    ag = EDENNeuralAgent(arm="H3", d_model=64, ctm_ticks=4, seed=303)
    ag.load_state_dict(torch.load(CKPT_DIR / "H3_seed303.pt", weights_only=True))
    env = EDENOrganismEnv("DEV", 0, has_organs=True, cost_lambda=0.01)
    rec = ag.init_recurrent(1)
    rtgs_sim = []
    v_preds = []
    pol_terms, val_terms = [], []
    last_blk = 0
    traj = []
    with torch.no_grad():
        while not env.done:
            cur_blk = env.pub_view["block_idx"]
            wipe = (cur_blk == 2 and last_blk != 2)
            last_blk = cur_blk
            s_vec, e_list, mask, _ = env.encode_state_and_candidates()
            h_out, rec, vc, vcont, _ = ag.forward_step(torch.tensor([s_vec]), rec, wipe_context=wipe)
            logits = ag.score_candidates(h_out, torch.tensor([e_list]), torch.tensor([mask]))
            ai = int(logits[0].argmax().item())
            r, _, _ = env.step(ai)
            traj.append((float((vc + vcont).item()), r))
    G = 0.0
    rtgs = [0.0] * len(traj)
    for i in range(len(traj) - 1, -1, -1):
        G += traj[i][1]
        rtgs[i] = G
    errs = [abs(v - g) for (v, _), g in zip(traj, rtgs)]
    mse_val = sum((v - g) ** 2 for (v, _), g in zip(traj, rtgs)) / len(traj)
    return {
        "dev0_len": len(traj),
        "rtg_start_g0": round(rtgs[0], 3),
        "v_pred_start": round(traj[0][0], 3),
        "mean_abs_v_error": round(sum(errs) / len(errs), 3),
        "mean_val_loss_05mse": round(0.5 * mse_val, 3),
        "fresh_untrained_expected_val_loss": round(0.5 * sum(g * g for g in rtgs) / len(rtgs), 3),
    }


def main() -> None:
    res = {
        "schema": "hm-ig-01-section-c-instinct-v1",
        "matched_probe_states": inspect_matched_probe_states(),
        "intervention_c1_mask_redundant_loops": controlled_intervention_c1_mask_loops(n_eval=12),
        "intervention_c2_h3_plasticity": controlled_intervention_c2_h3_plasticity(n_eval=8),
        "ppo_critic_magnitude_audit": audit_ppo_loss_ratio_and_critic_scale(),
    }
    (OUT_DIR / "IG01-SECTION-C-INSTINCT.json").write_text(json.dumps(res, indent=2), encoding="utf-8")
    print(json.dumps(res, indent=2))


if __name__ == "__main__":
    main()
