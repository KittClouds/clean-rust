"""Read-only post-hoc evaluator over frozen a002 checkpoints for exact per-block, per-seed,
and uncollapsed metabolic breakdown (never modifies slow weights or EVAL RNG)."""

import json
import os
from pathlib import Path
import statistics
import sys

os.environ["CUDA_VISIBLE_DEVICES"] = ""
os.environ["OMP_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"

import torch

from eden_env import EDENOrganismEnv
from neural_policies import EDENNeuralAgent
from organs import H0NonNeuralCoordinator
import random

ART_DIR = Path(r"c:\code land\clean-rust\experiments\hail-mary-hm00-summit-v02\artifacts")
CKPT_DIR = ART_DIR / "checkpoints" / "a002"
N_EVAL = 32


def eval_arm_detailed(name: str, agent: EDENNeuralAgent | None, has_organs: bool, acq: bool = True, rand_pol: bool = False):
    rng = random.Random(777)
    h0 = H0NonNeuralCoordinator(acquire_in_block1_2=acq)
    block_cert = [0, 0, 0, 0]
    block_timeout = [0, 0, 0, 0]
    block_ill = [0, 0, 0, 0]
    fam_cert = {}
    fam_tot = {}

    obs_c, comp_c, acq_c, gate_c, tot_c, trans_c = 0, 0, 0, 0, 0, 0
    cert_ok_sum, ill_sum, inv_fail_sum = 0, 0, 0

    for lid in range(N_EVAL):
        env = EDENOrganismEnv("EVAL", lid, has_organs=has_organs)
        rec = agent.init_recurrent(1) if agent is not None else None
        last_blk = 0
        inv_failed = False
        last_o = 0

        while not env.done:
            if env.obj_idx != last_o:
                inv_failed = False
                last_o = env.obj_idx
            cur_o = env.obj_idx
            cur_blk = env.pub_view["block_idx"]
            cur_fam = env.engine.objectives[cur_o].family

            if agent is not None:
                wipe = (cur_blk == 2 and last_blk != 2)
                last_blk = cur_blk
                s_vec, e_list, mask, _ = env.encode_state_and_candidates()
                s_t = torch.tensor([s_vec], dtype=torch.float32)
                e_t = torch.tensor([e_list], dtype=torch.float32)
                m_t = torch.tensor([mask], dtype=torch.bool)
                with torch.no_grad():
                    h_out, rec, _, _, _ = agent.forward_step(s_t, rec, wipe_context=wipe)
                    logits = agent.score_candidates(h_out, e_t, m_t)
                    ai = int(logits[0].argmax().item())
            else:
                _, _, _, cands = env.encode_state_and_candidates()
                legal_acts = [(i, a) for i, a in enumerate(cands) if a["legal"]]
                if not legal_acts:
                    ai = 0
                elif rand_pol:
                    ai = rng.choice([i for i, _ in legal_acts])
                else:
                    est, _ = env._verdict_established_on_J()
                    summary = {
                        "verdict_established": est,
                        "has_valid_lib": len(env.forge.valid_entries_for_scope(env.pub_view["regime_epoch"], env.pub_view["universe_hash"])) > 0,
                        "has_ast_ready": env.current_candidate_ast is not None,
                        "invoke_failed_this_obj": inv_failed,
                    }
                    ai = h0.select_action(legal_acts, env.eye, env.forge, env.pub_view, summary)

            _, done, info = env.step(ai)
            if info.get("refusal") == "VERIFICATION_FAILED":
                inv_failed = True
                inv_fail_sum += 1
            if env.obj_idx != cur_o or done:
                fam_tot[cur_fam] = fam_tot.get(cur_fam, 0) + 1
                ex = info.get("exam")
                if ex in ("CERTIFIED_CORRECT", "CERTIFIED_ABSTAIN"):
                    block_cert[cur_blk] += 1
                    fam_cert[cur_fam] = fam_cert.get(cur_fam, 0) + 1
                elif ex is None:
                    block_timeout[cur_blk] += 1
                else:
                    block_ill[cur_blk] += 1

        m = env.metrics
        obs_c += m.obs_cost
        comp_c += m.comp_cost
        acq_c += m.acq_cost
        gate_c += m.gate_fees
        tot_c += (m.obs_cost + m.comp_cost + m.acq_cost + m.gate_fees)
        trans_c += m.transitions
        cert_ok_sum += (m.certified_correct + m.certified_abstain)
        ill_sum += m.illegal_commits

    per_blk_total = N_EVAL * 8
    return {
        "name": name,
        "overall_cert_rate": round(cert_ok_sum / (N_EVAL * 32), 4),
        "unconditional_block_cert_rates": [round(x / per_blk_total, 4) for x in block_cert],
        "block_timeout_rates": [round(x / per_blk_total, 4) for x in block_timeout],
        "mean_illegal_commits": round(ill_sum / N_EVAL, 3),
        "mean_invoke_verif_fails": round(inv_fail_sum / N_EVAL, 3),
        "mean_costs": {
            "obs": round(obs_c / N_EVAL, 2),
            "comp": round(comp_c / N_EVAL, 2),
            "acq": round(acq_c / N_EVAL, 2),
            "gate": round(gate_c / N_EVAL, 2),
            "total": round(tot_c / N_EVAL, 2),
            "transitions": round(trans_c / N_EVAL, 2),
        },
        "family_cert_rates": {k: round(fam_cert.get(k, 0) / v, 4) for k, v in sorted(fam_tot.items())},
    }


def main():
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    out = {}
    out["H0"] = eval_arm_detailed("H0", None, True, acq=True)
    out["H0_noacq"] = eval_arm_detailed("H0_noacq", None, True, acq=False)
    out["H0_random"] = eval_arm_detailed("H0_random", None, True, acq=True, rand_pol=True)

    for arm in ["H1", "H2", "H3", "H4-P", "H4-M"]:
        has_org = arm in ("H1", "H2", "H3")
        seed_rows = []
        for sd in (101, 202, 303):
            ag = EDENNeuralAgent(arm=arm, d_model=64, ctm_ticks=4, seed=sd)
            ag.load_state_dict(torch.load(CKPT_DIR / f"{arm}_seed{sd}.pt", weights_only=True))
            ag.eval()
            seed_rows.append(eval_arm_detailed(f"{arm}_s{sd}", ag, has_org))
        out[arm] = {
            "per_seed": seed_rows,
            "mean_overall_cert": round(sum(r["overall_cert_rate"] for r in seed_rows) / 3, 4),
            "mean_uncond_blocks": [round(sum(r["unconditional_block_cert_rates"][b] for r in seed_rows) / 3, 4) for b in range(4)],
            "mean_block_timeouts": [round(sum(r["block_timeout_rates"][b] for r in seed_rows) / 3, 4) for b in range(4)],
            "mean_cost_total": round(sum(r["mean_costs"]["total"] for r in seed_rows) / 3, 2),
        }

    (ART_DIR / "S4-DETAILED-BREAKDOWN.json").write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out, indent=2))


if __name__ == "__main__":
    main()
