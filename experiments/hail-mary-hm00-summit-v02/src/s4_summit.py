"""HAIL-MARY-00 Summit V02 — Stage S4 Conditional Integrated Summit Campaign.

Requires `S3-EXAMINATION-RECEIPT.json` status == `PASS_AUTHORIZED_FOR_S4`.
Enforces prospective freeze before EVAL, masked recurrent PPO (gamma=1, clip=0.2, Adam 3e-4)
across 5 neural arms x 3 seeds = 15 fits inside strict CPU-only caps, plus paired EVAL
against H0, simple controls, and tractable HO.
"""

from __future__ import annotations

import json
import math
import os
from pathlib import Path
import random
import statistics
import time
import tracemalloc
from typing import Any

os.environ["CUDA_VISIBLE_DEVICES"] = ""
os.environ["OMP_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"

import torch
import torch.nn as nn

from eden_abi import stable_hash
from eden_env import CAND_FEAT_DIM, OBS_FEAT_DIM, EDENOrganismEnv
from eden_examiner import solve_ho_tractable_objective
from neural_policies import EDENNeuralAgent
from organs import H0NonNeuralCoordinator


ART_DIR = Path(r"c:\code land\clean-rust\experiments\hail-mary-hm00-summit-v02\artifacts")


def verify_s3_gate() -> dict[str, Any]:
    s3_path = ART_DIR / "S3-EXAMINATION-RECEIPT.json"
    if not s3_path.exists():
        raise RuntimeError("S3-EXAMINATION-RECEIPT.json missing; S4 blocked.")
    s3 = json.loads(s3_path.read_text(encoding="utf-8"))
    if s3.get("status") != "PASS_AUTHORIZED_FOR_S4":
        raise RuntimeError(f"S3 status is {s3.get('status')}; S4 halted.")
    return s3


def evaluate_h0_population(
    split: str,
    n_lifetimes: int,
    acquire_in_b12: bool = True,
    random_policy: bool = False,
    seed: int = 0,
) -> list[dict[str, Any]]:
    rng = random.Random(seed)
    h0 = H0NonNeuralCoordinator(acquire_in_block1_2=acquire_in_b12)
    rows: list[dict[str, Any]] = []
    for lid in range(n_lifetimes):
        t0_c = time.process_time()
        env = EDENOrganismEnv(split=split, lifetime_id=lid, has_organs=True)
        tot_r = 0.0
        inv_failed = False
        last_o = 0
        block_correct = [0, 0, 0, 0]
        block_total = [0, 0, 0, 0]
        ho_sum = 0.0
        ho_count = 0
        while not env.done:
            if env.obj_idx != last_o:
                inv_failed = False
                last_o = env.obj_idx
            cur_blk = env.pub_view["block_idx"]
            cur_o = env.obj_idx
            if cur_o in (0, 8, 16, 24) and env.step_in_obj == 0 and env.pub_view["num_hypotheses"] <= 32:
                ho_v, _ = solve_ho_tractable_objective(env.pub_view, env.pub_view["candidate_verdict_by_h"])
                ho_sum += float(ho_v)
                ho_count += 1
            _, _, mask, cands = env.encode_state_and_candidates()
            legal_acts = [(i, a) for i, a in enumerate(cands) if a["legal"]]
            if not legal_acts:
                ai = 0
            elif random_policy:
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
            r, _, info = env.step(ai)
            if info.get("refusal") == "VERIFICATION_FAILED":
                inv_failed = True
            if "exam" in info:
                block_total[cur_blk] += 1
                if info["exam"] in ("CERTIFIED_CORRECT", "CERTIFIED_ABSTAIN"):
                    block_correct[cur_blk] += 1
            tot_r += r

        m = env.metrics
        dt_c = time.process_time() - t0_c
        env_cost = m.obs_cost + m.comp_cost + m.acq_cost + m.gate_fees
        total_obj = m.resolvable_total + m.unresolvable_total
        cert_ok = m.certified_correct + m.certified_abstain
        rows.append({
            "lifetime_id": lid,
            "certified_rate": cert_ok / max(1, total_obj),
            "correct": m.certified_correct,
            "abstain": m.certified_abstain,
            "illegal": m.illegal_commits,
            "unjust_defer": m.unjustified_defer,
            "obs_cost": m.obs_cost,
            "comp_cost": m.comp_cost,
            "acq_cost": m.acq_cost,
            "gate_fees": m.gate_fees,
            "env_cost": env_cost,
            "transitions": m.transitions,
            "return": tot_r,
            "cpu_s": dt_c,
            "block_cert_rates": [bc / max(1, bt) for bc, bt in zip(block_correct, block_total)],
            "ho_sample_cost": ho_sum / max(1, ho_count),
        })
    return rows


def evaluate_neural_population(
    agent: EDENNeuralAgent,
    split: str,
    n_lifetimes: int,
    has_organs: bool,
    eval_seed: int = 999,
) -> list[dict[str, Any]]:
    """Scored evaluation with slow weights strictly frozen (no optimizer updates)."""
    agent.eval()
    torch.manual_seed(eval_seed)
    rows: list[dict[str, Any]] = []
    with torch.no_grad():
        for lid in range(n_lifetimes):
            t0_c = time.process_time()
            env = EDENOrganismEnv(split=split, lifetime_id=lid, has_organs=has_organs)
            rec = agent.init_recurrent(1)
            last_blk = 0
            tot_r = 0.0
            block_correct = [0, 0, 0, 0]
            block_total = [0, 0, 0, 0]
            while not env.done:
                cur_blk = env.pub_view["block_idx"]
                wipe = (cur_blk == 2 and last_blk != 2)
                last_blk = cur_blk
                s_vec, e_list, mask, _ = env.encode_state_and_candidates()
                s_t = torch.tensor([s_vec], dtype=torch.float32)
                e_t = torch.tensor([e_list], dtype=torch.float32)
                m_t = torch.tensor([mask], dtype=torch.bool)
                h_out, rec, _, _, _ = agent.forward_step(s_t, rec, wipe_context=wipe)
                logits = agent.score_candidates(h_out, e_t, m_t)
                # Sample stochastically or greedy? Use greedy argmax of legal logits for eval determinism!
                act = int(logits[0].argmax().item())
                r, _, info = env.step(act)
                if "exam" in info:
                    block_total[cur_blk] += 1
                    if info["exam"] in ("CERTIFIED_CORRECT", "CERTIFIED_ABSTAIN"):
                        block_correct[cur_blk] += 1
                tot_r += r
            m = env.metrics
            dt_c = time.process_time() - t0_c
            env_cost = m.obs_cost + m.comp_cost + m.acq_cost + m.gate_fees
            total_obj = m.resolvable_total + m.unresolvable_total
            cert_ok = m.certified_correct + m.certified_abstain
            rows.append({
                "lifetime_id": lid,
                "certified_rate": cert_ok / max(1, total_obj),
                "correct": m.certified_correct,
                "abstain": m.certified_abstain,
                "illegal": m.illegal_commits,
                "unjust_defer": m.unjustified_defer,
                "obs_cost": m.obs_cost,
                "comp_cost": m.comp_cost,
                "acq_cost": m.acq_cost,
                "gate_fees": m.gate_fees,
                "env_cost": env_cost,
                "transitions": m.transitions,
                "return": tot_r,
                "cpu_s": dt_c,
                "block_cert_rates": [bc / max(1, bt) for bc, bt in zip(block_correct, block_total)],
            })
    return rows


def _detach_rec(rec: Any) -> Any:
    if isinstance(rec, torch.Tensor):
        return rec.detach()
    if isinstance(rec, tuple):
        return tuple(_detach_rec(x) for x in rec)
    return rec


def train_masked_ppo_fit(
    arm: str,
    seed: int,
    n_updates: int,
    batch_lifetimes: int,
    ppo_epochs: int,
    ctm_ticks: int,
    cost_lambda: float,
    aux_weight: float,
    bptt_chunk: int = 16,
    max_cpu_s: float = 1800.0,
    max_wall_s: float = 3600.0,
    max_transitions: int = 200000,
) -> tuple[EDENNeuralAgent, dict[str, Any]]:
    """Trains one seed of one neural arm using masked recurrent PPO (gamma=1, full-lifetime RTG)."""
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    has_organs = arm in ("H1", "H2", "H3")
    agent = EDENNeuralAgent(arm=arm, d_model=64, ctm_ticks=ctm_ticks, seed=seed)
    opt = torch.optim.Adam(agent.parameters(), lr=3e-4)

    t0_cpu, t0_wall = time.process_time(), time.perf_counter()
    total_trans = 0
    total_lifetimes = 0
    censored_reason: str | None = None
    curve: list[dict[str, Any]] = []
    lid_cursor = seed * 10000

    for upd_idx in range(n_updates):
        # Collect batch_lifetimes rollouts with frozen policy
        agent.eval()
        rollouts = []
        batch_cert, batch_cost, batch_ret = [], [], []
        for _ in range(batch_lifetimes):
            lid = lid_cursor
            lid_cursor += 1
            env = EDENOrganismEnv("TRAIN", lid, has_organs=has_organs, cost_lambda=cost_lambda)
            rec = agent.init_recurrent(1)
            last_blk = 0
            traj = []
            ep_ret = 0.0
            while not env.done:
                cur_blk = env.pub_view["block_idx"]
                wipe = (cur_blk == 2 and last_blk != 2)
                last_blk = cur_blk
                s_vec, e_list, mask, _ = env.encode_state_and_candidates()
                s_t = torch.tensor([s_vec], dtype=torch.float32)
                e_t = torch.tensor([e_list], dtype=torch.float32)
                m_t = torch.tensor([mask], dtype=torch.bool)
                with torch.no_grad():
                    h_out, rec, v_curr, v_cont, _ = agent.forward_step(s_t, rec, wipe_context=wipe)
                    logits = agent.score_candidates(h_out, e_t, m_t)
                    dist = torch.distributions.Categorical(logits=logits)
                    act_t = dist.sample()
                    logp_old = float(dist.log_prob(act_t).item())
                    v_old = float((v_curr + v_cont).item())
                r, _, _ = env.step(int(act_t.item()))
                s_next, _, _, _ = env.encode_state_and_candidates()
                aux_tgt = [s_next[16], s_next[19], s_next[18], max(0.0, min(1.0, -r / 20.0))]
                traj.append((s_t, e_t, m_t, int(act_t.item()), logp_old, v_old, float(r), wipe, aux_tgt))
                ep_ret += r
                total_trans += 1
            # Exact undiscounted gamma=1 full-lifetime return-to-go G_t
            G = 0.0
            rtgs = [0.0] * len(traj)
            for ti in range(len(traj) - 1, -1, -1):
                G += traj[ti][6]
                rtgs[ti] = G
            rollouts.append((traj, rtgs))
            total_lifetimes += 1
            m = env.metrics
            batch_cert.append((m.certified_correct + m.certified_abstain) / max(1, m.resolvable_total + m.unresolvable_total))
            batch_cost.append(m.obs_cost + m.comp_cost + m.acq_cost + m.gate_fees)
            batch_ret.append(ep_ret)

        # PPO chunked-BPTT sequence updates (preserving exact forward recurrent state & full-lifetime RTG targets)
        agent.train()
        for _ in range(ppo_epochs):
            for traj, rtgs in rollouts:
                rec = agent.init_recurrent(1)
                advs = [g - step[5] for step, g in zip(traj, rtgs)]
                mean_a = sum(advs) / max(1, len(advs))
                std_a = math.sqrt(sum((a - mean_a) ** 2 for a in advs) / max(1, len(advs))) + 1e-6
                for start in range(0, len(traj), bptt_chunk):
                    rec = _detach_rec(rec)
                    loss_terms = []
                    for idx_s in range(start, min(len(traj), start + bptt_chunk)):
                        s_t, e_t, m_t, act_i, logp_old, _, _, wipe, aux_tgt = traj[idx_s]
                        h_out, rec, v_c, v_cont, preds = agent.forward_step(s_t, rec, wipe_context=wipe)
                        logits = agent.score_candidates(h_out, e_t, m_t)
                        dist = torch.distributions.Categorical(logits=logits)
                        logp_new = dist.log_prob(torch.tensor([act_i]))
                        ratio = torch.exp(logp_new - logp_old)
                        adv_n = (advs[idx_s] - mean_a) / std_a
                        surr1 = ratio * adv_n
                        surr2 = torch.clamp(ratio, 0.8, 1.2) * adv_n
                        pol_loss = -torch.min(surr1, surr2).squeeze()
                        val_loss = 0.5 * ((v_c + v_cont).squeeze() - rtgs[idx_s]) ** 2
                        ent_bonus = -0.01 * dist.entropy().squeeze()
                        term = pol_loss + val_loss + ent_bonus
                        if preds is not None:
                            tgt_t = torch.tensor(aux_tgt, dtype=torch.float32)
                            term = term + aux_weight * torch.nn.functional.mse_loss(preds.squeeze(0), tgt_t)
                        loss_terms.append(term)
                    opt.zero_grad()
                    torch.stack(loss_terms).mean().backward()
                    torch.nn.utils.clip_grad_norm_(agent.parameters(), 1.0)
                    opt.step()

        cur_cpu = time.process_time() - t0_cpu
        cur_wall = time.perf_counter() - t0_wall
        curve.append({
            "update": upd_idx,
            "lifetimes": total_lifetimes,
            "transitions": total_trans,
            "mean_cert": round(sum(batch_cert) / len(batch_cert), 4),
            "mean_cost": round(sum(batch_cost) / len(batch_cost), 2),
            "mean_return": round(sum(batch_ret) / len(batch_ret), 3),
            "cpu_s": round(cur_cpu, 2),
        })
        if cur_cpu >= max_cpu_s:
            censored_reason = "CPU_CAP_1800S"
            break
        if cur_wall >= max_wall_s:
            censored_reason = "WALL_CAP_3600S"
            break
        if total_trans >= max_transitions:
            censored_reason = "MAX_TRANSITIONS_200K"
            break

    dt_cpu = time.process_time() - t0_cpu
    dt_wall = time.perf_counter() - t0_wall
    return agent, {
        "arm": arm,
        "seed": seed,
        "lifetimes_trained": total_lifetimes,
        "transitions": total_trans,
        "cpu_s": round(dt_cpu, 3),
        "wall_s": round(dt_wall, 3),
        "censored_reason": censored_reason,
        "curve": curve,
    }


def summarize_paired_eval(
    arm_rows: dict[str, list[dict[str, Any]]],
    ref_arm: str = "H0",
) -> dict[str, Any]:
    summary: dict[str, Any] = {}
    ref = arm_rows[ref_arm]
    for arm, rows in arm_rows.items():
        n = len(rows)
        certs = [r["certified_rate"] for r in rows]
        costs = [r["env_cost"] for r in rows]
        ills = [r["illegal"] for r in rows]
        diff_cert = [r["certified_rate"] - ref[i]["certified_rate"] for i, r in enumerate(rows)]
        diff_cost = [r["env_cost"] - ref[i]["env_cost"] for i, r in enumerate(rows)]
        mean_c = sum(certs) / n
        mean_cost = sum(costs) / n
        mean_dc = sum(diff_cert) / n
        mean_dcost = sum(diff_cost) / n
        se_dc = (statistics.stdev(diff_cert) / math.sqrt(n)) if n > 1 else 0.0
        se_dcost = (statistics.stdev(diff_cost) / math.sqrt(n)) if n > 1 else 0.0
        b_rates = [sum(r["block_cert_rates"][b] for r in rows) / n for b in range(4)]
        summary[arm] = {
            "n_lifetimes": n,
            "mean_certified_rate": round(mean_c, 4),
            "mean_env_cost": round(mean_cost, 2),
            "mean_illegal_commits": round(sum(ills) / n, 3),
            "block_cert_rates": [round(x, 4) for x in b_rates],
            f"diff_cert_vs_{ref_arm}": round(mean_dc, 4),
            f"diff_cert_ci95_half": round(1.96 * se_dc, 4),
            f"diff_cost_vs_{ref_arm}": round(mean_dcost, 2),
            f"diff_cost_ci95_half": round(1.96 * se_dcost, 2),
            f"pct_cost_saving_vs_{ref_arm}": round(100.0 * (sum(r["env_cost"] for r in ref) - sum(costs)) / max(1, sum(r["env_cost"] for r in ref)), 2),
        }
    return summary


def main() -> None:
    tracemalloc.start()
    s3_receipt = verify_s3_gate()
    t_s4_start_cpu = time.process_time()
    t_s4_start_wall = time.perf_counter()

    # Prospective freeze BEFORE EVAL!
    # Sized safely from S3 preflight (~38.4 ms/trans H3 at T=4, ppo_epochs=3; at ppo_epochs=2, 80 lifetimes
    # (~13k trans/fit) takes ~350 CPU-s per H3 fit & ~75 CPU-s per GRU/H4 fit -> ~2,000 CPU-s total, well below caps).
    frozen_cfg = {
        "schema": "hm00-s4-frozen-config-v02",
        "attempt": "a002",
        "prior_halted_attempt": "a001 (crashed in EVAL H0_random before neural EVAL; CPU=3619.891s preserved)",
        "ctm_ticks": 4,
        "d_model": 64,
        "cost_lambda": 0.01,
        "aux_weight_h2": 0.1,
        "n_updates_per_fit": 20,
        "batch_lifetimes": 4,
        "ppo_epochs": 2,
        "bptt_chunk": 16,
        "seeds": [101, 202, 303],
        "n_dev_lifetimes": 16,
        "n_eval_lifetimes": 32,
        "s3_preflight_ref_cpu_s": s3_receipt["s3_total_cpu_s"],
    }
    (ART_DIR / "S4-FROZEN-CONFIG.json").write_text(json.dumps(frozen_cfg, indent=2), encoding="utf-8")
    ckpt_dir = ART_DIR / "checkpoints" / "a002"
    ckpt_dir.mkdir(parents=True, exist_ok=True)

    # Step 1: DEV baseline checks (tuned/verified prior to touching EVAL)
    dev_h0 = evaluate_h0_population("DEV", frozen_cfg["n_dev_lifetimes"], acquire_in_b12=True)
    dev_h0_noacq = evaluate_h0_population("DEV", frozen_cfg["n_dev_lifetimes"], acquire_in_b12=False)

    # Step 2: Execute 15 sequential PPO training fits (5 neural arms x 3 seeds) strictly inside budget
    arms = ["H1", "H2", "H3", "H4-P", "H4-M"]
    train_ledger: list[dict[str, Any]] = []
    trained_agents: dict[tuple[str, int], EDENNeuralAgent] = {}
    total_train_cpu = 0.0
    prog_path = ART_DIR / "S4-PROGRESS.jsonl"
    if prog_path.exists():
        prog_path.unlink()

    for arm in arms:
        for sd in frozen_cfg["seeds"]:
            ag, meta = train_masked_ppo_fit(
                arm=arm,
                seed=sd,
                n_updates=frozen_cfg["n_updates_per_fit"],
                batch_lifetimes=frozen_cfg["batch_lifetimes"],
                ppo_epochs=frozen_cfg["ppo_epochs"],
                ctm_ticks=frozen_cfg["ctm_ticks"],
                cost_lambda=frozen_cfg["cost_lambda"],
                aux_weight=frozen_cfg["aux_weight_h2"],
                bptt_chunk=frozen_cfg["bptt_chunk"],
            )
            trained_agents[(arm, sd)] = ag
            torch.save(ag.state_dict(), ckpt_dir / f"{arm}_seed{sd}.pt")
            train_ledger.append(meta)
            total_train_cpu += meta["cpu_s"]
            with prog_path.open("a", encoding="utf-8") as pf:
                pf.write(json.dumps({"arm": arm, "seed": sd, "cpu_s": meta["cpu_s"], "transitions": meta["transitions"], "last": meta["curve"][-1]}) + "\n")
            print(f"[TRAIN] arm={arm} seed={sd} lifetimes={meta['lifetimes_trained']} trans={meta['transitions']} cpu={meta['cpu_s']}s last_cert={meta['curve'][-1]['mean_cert']} cost={meta['curve'][-1]['mean_cost']}", flush=True)

    # Step 3: Locked Held-Out EVAL (paired across 32 fresh out-of-sample lifetimes)
    eval_t0_cpu = time.process_time()
    n_eval = frozen_cfg["n_eval_lifetimes"]
    eval_rows: dict[str, list[dict[str, Any]]] = {}
    eval_rows["H0"] = evaluate_h0_population("EVAL", n_eval, acquire_in_b12=True)
    eval_rows["H0_noacq"] = evaluate_h0_population("EVAL", n_eval, acquire_in_b12=False)
    eval_rows["H0_random"] = evaluate_h0_population("EVAL", n_eval, acquire_in_b12=True, random_policy=True, seed=777)

    # Evaluate each neural arm across all 3 seeds on the SAME n_eval paired lifetimes
    eval_by_arm_seed: dict[str, list[dict[str, Any]]] = {arm: [] for arm in arms}
    for arm in arms:
        has_org = arm in ("H1", "H2", "H3")
        for sd in frozen_cfg["seeds"]:
            rows = evaluate_neural_population(trained_agents[(arm, sd)], "EVAL", n_eval, has_organs=has_org)
            eval_by_arm_seed[arm].extend(rows)
        # Paired seed-averaged per-lifetime row for exact 32-lifetime paired contrast against H0
        paired_avg = []
        for lid in range(n_eval):
            sub = [eval_by_arm_seed[arm][si * n_eval + lid] for si in range(len(frozen_cfg["seeds"]))]
            paired_avg.append({
                "lifetime_id": lid,
                "certified_rate": sum(x["certified_rate"] for x in sub) / 3.0,
                "illegal": sum(x["illegal"] for x in sub) / 3.0,
                "env_cost": sum(x["env_cost"] for x in sub) / 3.0,
                "obs_cost": sum(x["obs_cost"] for x in sub) / 3.0,
                "comp_cost": sum(x["comp_cost"] for x in sub) / 3.0,
                "acq_cost": sum(x["acq_cost"] for x in sub) / 3.0,
                "block_cert_rates": [sum(x["block_cert_rates"][b] for x in sub) / 3.0 for b in range(4)],
            })
        eval_rows[arm] = paired_avg

    eval_cpu_s = time.process_time() - eval_t0_cpu
    paired_summary = summarize_paired_eval(eval_rows, ref_arm="H0")

    # Counterfactual library/acquisition ROI on EVAL (H0 with/without Block-1/2 retention & H3 frozen-plasticity control)
    cf_h0_mean_cost = paired_summary["H0"]["mean_env_cost"]
    cf_h0_noacq_cost = paired_summary["H0_noacq"]["mean_env_cost"]
    cf_acquisition_net_saving = round(cf_h0_noacq_cost - cf_h0_mean_cost, 2)

    # Screening & Reverse-Descent Failure Diagnosis
    h3_sum = paired_summary["H3"]
    h0_sum = paired_summary["H0"]
    cert_diff_pp = (h3_sum["mean_certified_rate"] - h0_sum["mean_certified_rate"]) * 100.0
    cost_save_pct = h3_sum["pct_cost_saving_vs_H0"]
    passed_screen = (
        h3_sum["mean_illegal_commits"] == 0.0
        and cert_diff_pp >= -2.0
        and cost_save_pct >= 5.0
    )

    _, peak_py_bytes = tracemalloc.get_traced_memory()
    tracemalloc.stop()

    total_s4_cpu = time.process_time() - t_s4_start_cpu
    total_s4_wall = time.perf_counter() - t_s4_start_wall
    a001_sunk_cpu = 3619.891
    agg_cpu = s3_receipt["s3_total_cpu_s"] + a001_sunk_cpu + total_s4_cpu

    # Diagnose Failure Localization if H3 underperforms H0 or H1/H2
    descent_diagnosis = []
    if not passed_screen:
        if h3_sum["mean_illegal_commits"] > 0:
            descent_diagnosis.append("Oculus/Logos boundary: H3 attempted uncertified submissions despite mask.")
        if h3_sum["block_cert_rates"][2] < h3_sum["block_cert_rates"][0] - 0.15:
            descent_diagnosis.append("Exodus (Block 3 Rupture): degradation under transient wipe/shift.")
        if paired_summary["H1"]["mean_certified_rate"] > h3_sum["mean_certified_rate"] + 0.02:
            descent_diagnosis.append("Instinct/Synapse: Dense Plastic CTM (T=4) underperformed simpler GRU H1 within CPU/horizon budget.")
        if paired_summary["H4-M"]["mean_certified_rate"] < paired_summary["H1"]["mean_certified_rate"] - 0.15:
            descent_diagnosis.append("Positive Organ Contribution Confirmed: H0..H3 + AccountableEye/Grimoire substantially outperformed neural-only H4-P/H4-M.")
        if not descent_diagnosis:
            descent_diagnosis.append("Instinct/Genesis: Learned policy completed tasks cleanly but failed to match H0 exact info-gain efficiency within 160-lifetime PPO horizon.")

    final_results = {
        "schema": "hm00-s4-summit-results-v02",
        "config_sha256": stable_hash(frozen_cfg),
        "dev_summary": {
            "h0_cert_rate": round(sum(r["certified_rate"] for r in dev_h0) / len(dev_h0), 4),
            "h0_mean_cost": round(sum(r["env_cost"] for r in dev_h0) / len(dev_h0), 2),
            "h0_noacq_mean_cost": round(sum(r["env_cost"] for r in dev_h0_noacq) / len(dev_h0_noacq), 2),
        },
        "eval_paired_summary": paired_summary,
        "counterfactual_acquisition_roi_h0": {
            "h0_with_acq_mean_cost": cf_h0_mean_cost,
            "h0_without_acq_mean_cost": cf_h0_noacq_cost,
            "net_lifetime_saving": cf_acquisition_net_saving,
        },
        "screening_h3_vs_h0": {
            "cert_diff_pp": round(cert_diff_pp, 2),
            "cost_saving_pct": cost_save_pct,
            "h3_mean_illegal": h3_sum["mean_illegal_commits"],
            "passed_exploratory_screen": passed_screen,
        },
        "reverse_descent_diagnosis": descent_diagnosis,
        "train_ledger": train_ledger,
        "resource_ledger": {
            "s3_cpu_s": s3_receipt["s3_total_cpu_s"],
            "s4_a001_halted_cpu_s": a001_sunk_cpu,
            "s4_a002_train_cpu_s": round(total_train_cpu, 2),
            "s4_a002_eval_cpu_s": round(eval_cpu_s, 2),
            "s4_a002_total_cpu_s": round(total_s4_cpu, 2),
            "combined_aggregate_cpu_s": round(agg_cpu, 2),
            "aggregate_envelope_cap_cpu_s": 34200.0,
            "s4_a002_total_wall_s": round(total_s4_wall, 2),
            "peak_python_traced_mb": round(peak_py_bytes / (1024 * 1024), 2),
        },
    }
    (ART_DIR / "S4-SUMMIT-RESULTS.json").write_text(json.dumps(final_results, indent=2), encoding="utf-8")
    print(json.dumps({k: v for k, v in final_results.items() if k != "train_ledger"}, indent=2))


if __name__ == "__main__":
    main()
