"""HAIL MARY HM-00R / V03 — Stage S4 Controlled Campaign Execution.

Enforces fail-closed S3 gate check (`PASS_AUTHORIZED_FOR_V03_S4`) before any training or EVAL access.
Trains 5 independent seeds each of `CompactCandidateScorer` in both declared modes:
  - `S_C_direct`: direct_selection (logits = f_theta(s, e))
  - `S_C_residual`: baseline_relative (logits = prior_H0_R(s, a) + delta_theta(s, e))
Freezes checkpoints and selects via TRAIN/SELECT_V03 ONLY prior to once-only held-out evaluation on
EVAL_V03 (4000..4031) and LEGACY_V03_EVAL (1000..1031).
"""

from __future__ import annotations

import hashlib
import json
import math
import os
from pathlib import Path
import random
import statistics
import sys
import time
from typing import Any

os.environ["CUDA_VISIBLE_DEVICES"] = ""
os.environ["OMP_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"

import torch
import torch.nn as nn
import torch.nn.functional as F

SRC_DIR = Path(__file__).resolve().parent
V03_ROOT = SRC_DIR.parent
ART_DIR = V03_ROOT / "artifacts"
CKPT_DIR = ART_DIR / "checkpoints"
CKPT_DIR.mkdir(parents=True, exist_ok=True)
EXPS_ROOT = V03_ROOT.parent
V02_SRC = EXPS_ROOT / "hail-mary-hm00-summit-v02" / "src"
V02_CKPT = EXPS_ROOT / "hail-mary-hm00-summit-v02" / "artifacts" / "checkpoints" / "a002"

sys.path.insert(0, str(SRC_DIR))

from v03_engine import EngineSession, ast_canon, template_canon  # noqa: E402
from v03_env import CAND_FEAT_DIM, OBS_FEAT_DIM, EDENV03Env  # noqa: E402
from v03_examiner import solve_ho_exact_with_gates  # noqa: E402
from v03_models import CompactCandidateScorer  # noqa: E402
from v03_organs import H0RepairedCoordinator  # noqa: E402
from v03_s3_chamber import eval_policy_dev  # noqa: E402
from v03_supervision import check_host_headroom, record_supervisor_cell  # noqa: E402

SEEDS = [101, 202, 303, 404, 505]
CPU_CEILING_S = 20000.0


def verify_s3_freeze() -> dict[str, Any]:
    rp = ART_DIR / "S3-V03-EXAMINATION-RECEIPT.json"
    if not rp.exists():
        raise RuntimeError("Missing S3-V03-EXAMINATION-RECEIPT.json; S4 blocked.")
    s3 = json.loads(rp.read_text(encoding="utf-8"))
    if s3.get("status") != "PASS_AUTHORIZED_FOR_V03_S4":
        raise RuntimeError(f"S3 status invalid: {s3.get('status')}")
    for fname, exp in s3["source_sha256_freeze"].items():
        got = hashlib.sha256((SRC_DIR / fname).read_bytes()).hexdigest()
        assert got == exp, f"Source modified after S3 freeze: {fname}"
    return s3


def _run_scorer_lifetime(
    model: CompactCandidateScorer,
    split: str,
    lid: int,
    h0_helper: H0RepairedCoordinator,
    sample: bool,
    rng_seed: int = 0,
) -> tuple[list[dict[str, Any]], EDENV03Env]:
    env = EDENV03Env(split, lid)
    steps: list[dict[str, Any]] = []
    torch.manual_seed(rng_seed + lid)
    while not env.done:
        if env.fail_closed_if_exhausted():
            continue
        s_vec, e_list, mask, cands = env.encode_state_and_candidates()
        legal = [(i, c) for i, c in enumerate(cands) if c["legal"]]
        aro = env.get_aro_summary()
        valid_lib = env.forge.valid_entries_for_scope(aro.regime_epoch, aro.universe_hash)
        inv_fail = any(
            (env.obj_idx, e.def_id, aro.j_digest, aro.regime_epoch, aro.universe_hash) in env.failed_inv_states
            for e in valid_lib[: env.forge.max_probe]
        )
        acq_done = aro.continuation_key() in env.seen_acq_states or (
            env.current_candidate_ast is not None and env.forge.has_equivalent_entry(env.current_candidate_ast, env.pub_view)
        )
        _, prior_map = h0_helper.select_action_with_scores(legal, env.eye, env.forge, env.pub_view, aro, inv_fail, acq_done)
        prior_vec = [prior_map.get(i, -10.0) for i in range(len(cands))]

        st_t = torch.tensor([s_vec], dtype=torch.float32)
        et_t = torch.tensor([e_list], dtype=torch.float32)
        mk_t = torch.tensor([mask], dtype=torch.bool)
        bp_t = torch.tensor([prior_vec], dtype=torch.float32) if model.mode == "baseline_relative" else None

        with torch.no_grad():
            logits, vc, vt = model(st_t, et_t, mk_t, bp_t)
            probs = torch.softmax(logits, dim=-1)
            dist = torch.distributions.Categorical(probs=probs)
            if sample:
                act_t = dist.sample()
            else:
                act_t = logits.argmax(dim=-1)
            logp = dist.log_prob(act_t)
            ai = int(act_t.item())

        cur_obj = env.obj_idx
        rew, done, _ = env.step(ai)
        steps.append({
            "obj_idx": cur_obj,
            "s_vec": s_vec,
            "e_list": e_list,
            "mask": mask,
            "prior_vec": prior_vec,
            "action": ai,
            "logp": float(logp.item()),
            "v_curr": float(vc.item()),
            "v_cont": float(vt.item()),
            "reward": float(rew),
            "done": done,
        })
    return steps, env


def train_compact_scorer(mode: str, seed: int, total_cpu_used_so_far: float) -> dict[str, Any]:
    ok_hr, mm = check_host_headroom(2048)
    assert ok_hr, f"Headroom stop before training {mode} s{seed}: {mm}"
    if total_cpu_used_so_far > 0.85 * CPU_CEILING_S:
        raise RuntimeError(f"Approaching CPU ceiling: {total_cpu_used_so_far}")

    t0_w = time.perf_counter()
    t0_c = time.process_time()
    torch.set_num_threads(1)

    model = CompactCandidateScorer(64, mode=mode, seed=seed)
    opt = torch.optim.Adam(model.parameters(), lr=3e-4)
    # In baseline_relative, initialize output layer near zero so optimization starts cleanly at H0_R prior
    if mode == "baseline_relative":
        with torch.no_grad():
            model.score_out.weight.zero_()
            model.score_out.bias.zero_()

    h0_helper = H0RepairedCoordinator("selective", seed=seed)
    train_rng = random.Random(seed * 1009 + (1 if mode == "direct_selection" else 2))

    n_updates = 20
    batch_lifetimes = 4
    ppo_epochs = 2
    clip_eps = 0.2
    ent_coef = 0.002 if mode == "baseline_relative" else 0.01
    last_grad_pol = last_grad_val = last_mae_vc = last_mae_vt = 0.0
    total_transitions = 0

    for upd in range(n_updates):
        batch_steps: list[dict[str, Any]] = []
        for bi in range(batch_lifetimes):
            lid = (upd * batch_lifetimes + bi) % 400
            st_rows, _ = _run_scorer_lifetime(model, "TRAIN_V03", lid, h0_helper, sample=True, rng_seed=seed * 100 + upd * 10 + bi)
            total_transitions += len(st_rows)
            # Exact undiscounted (gamma=1.0) split returns:
            # rtg_total = full remaining lifetime return;
            # rtg_curr = remaining return inside current objective; rtg_cont = rtg_total - rtg_curr.
            T = len(st_rows)
            rtg_tot = [0.0] * T
            rtg_cur = [0.0] * T
            acc_tot = 0.0
            acc_cur = 0.0
            nxt_obj = -1
            for t in range(T - 1, -1, -1):
                r_t = st_rows[t]["reward"]
                acc_tot += r_t
                if st_rows[t]["obj_idx"] != nxt_obj:
                    acc_cur = r_t
                    nxt_obj = st_rows[t]["obj_idx"]
                else:
                    acc_cur += r_t
                rtg_tot[t] = acc_tot
                rtg_cur[t] = acc_cur
            for t, row in enumerate(st_rows):
                rc = rtg_cur[t] * 0.1
                rk = (rtg_tot[t] - rtg_cur[t]) * 0.1
                row["rtg_curr_s"] = rc
                row["rtg_cont_s"] = rk
                row["adv"] = (rtg_tot[t] * 0.1) - (row["v_curr"] + row["v_cont"])
                batch_steps.append(row)

        advs = torch.tensor([r["adv"] for r in batch_steps], dtype=torch.float32)
        advs = (advs - advs.mean()) / (advs.std(unbiased=False) + 1e-8)

        idxs = list(range(len(batch_steps)))
        model.train()
        for ep in range(ppo_epochs):
            train_rng.shuffle(idxs)
            # Pad to max_K in minibatch of 64 for fast vectorized forward/backward
            for start in range(0, len(idxs), 64):
                mb = [batch_steps[k] for k in idxs[start : start + 64]]
                max_k = max(len(r["e_list"]) for r in mb)
                B = len(mb)
                s_t = torch.tensor([r["s_vec"] for r in mb], dtype=torch.float32)
                e_pad = torch.zeros(B, max_k, CAND_FEAT_DIM, dtype=torch.float32)
                m_pad = torch.zeros(B, max_k, dtype=torch.bool)
                b_pad = torch.full((B, max_k), -10.0, dtype=torch.float32)
                for bi, r in enumerate(mb):
                    k = len(r["e_list"])
                    e_pad[bi, :k] = torch.tensor(r["e_list"], dtype=torch.float32)
                    m_pad[bi, :k] = torch.tensor(r["mask"], dtype=torch.bool)
                    b_pad[bi, :k] = torch.tensor(r["prior_vec"], dtype=torch.float32)
                act_t = torch.tensor([r["action"] for r in mb], dtype=torch.long)
                old_lp = torch.tensor([r["logp"] for r in mb], dtype=torch.float32)
                mb_adv = torch.tensor([float(advs[k].item()) for k in idxs[start : start + 64]], dtype=torch.float32)
                tgt_vc = torch.tensor([r["rtg_curr_s"] for r in mb], dtype=torch.float32)
                tgt_vt = torch.tensor([r["rtg_cont_s"] for r in mb], dtype=torch.float32)

                logits, vc, vt = model(s_t, e_pad, m_pad, b_pad if model.mode == "baseline_relative" else None)
                probs = torch.softmax(logits, dim=-1)
                dist = torch.distributions.Categorical(probs=probs)
                new_lp = dist.log_prob(act_t)
                ratio = torch.exp(new_lp - old_lp)
                s1 = ratio * mb_adv
                s2 = torch.clamp(ratio, 1.0 - clip_eps, 1.0 + clip_eps) * mb_adv
                pol_loss = -torch.min(s1, s2).mean() - ent_coef * dist.entropy().mean()
                val_loss = F.smooth_l1_loss(vc, tgt_vc) + F.smooth_l1_loss(vt, tgt_vt)

                if upd == n_updates - 1 and ep == ppo_epochs - 1 and start == 0:
                    # Measure gradient norms cleanly on final minibatch
                    opt.zero_grad()
                    pol_loss.backward(retain_graph=True)
                    last_grad_pol = math.sqrt(sum(float(p.grad.pow(2).sum().item()) for p in model.parameters() if p.grad is not None))
                    opt.zero_grad()
                    val_loss.backward(retain_graph=True)
                    last_grad_val = math.sqrt(sum(float(p.grad.pow(2).sum().item()) for p in model.parameters() if p.grad is not None))
                    last_mae_vc = float((vc - tgt_vc).abs().mean().item())
                    last_mae_vt = float((vt - tgt_vt).abs().mean().item())

                opt.zero_grad()
                (pol_loss + 0.5 * val_loss).backward()
                nn.utils.clip_grad_norm_(model.parameters(), 1.0)
                opt.step()

    ckpt_path = CKPT_DIR / f"SC_{mode}_seed{seed}.pt"
    torch.save(model.state_dict(), ckpt_path)

    # Validation calibration on DEV_V03 & SELECT_V03 only (pre-EVAL freeze!)
    model.eval()
    dev_eval = eval_scorer_split(model, "DEV_V03", 2000, 16, seed=seed)
    sel_eval = eval_scorer_split(model, "SELECT_V03", 3000, 16, seed=seed)

    cpu_s = time.process_time() - t0_c
    wall_s = time.perf_counter() - t0_w
    sup = record_supervisor_cell(
        ART_DIR / "SUPERVISOR-CELLS.jsonl",
        f"TRAIN_SC_{mode}_s{seed}",
        "OK",
        cpu_s,
        wall_s,
        {"transitions": total_transitions, "select_cert": sel_eval["cert_rate"], "select_cost": sel_eval["mean_cost"]},
    )
    return {
        "mode": mode,
        "seed": seed,
        "ckpt_path": str(ckpt_path),
        "ckpt_sha256": hashlib.sha256(ckpt_path.read_bytes()).hexdigest(),
        "train_lifetimes": n_updates * batch_lifetimes,
        "train_transitions": total_transitions,
        "train_cpu_s": round(cpu_s, 3),
        "wall_s": round(wall_s, 3),
        "peak_ws_mib": sup["peak_ws_mib"],
        "peak_commit_mib": sup["peak_commit_mib"],
        "final_grad_norm_policy": round(last_grad_pol, 4),
        "final_grad_norm_value": round(last_grad_val, 4),
        "grad_ratio_pol_to_val": round(last_grad_pol / max(1e-9, last_grad_val), 4),
        "final_mae_v_curr_scaled": round(last_mae_vc, 4),
        "final_mae_v_cont_scaled": round(last_mae_vt, 4),
        "dev_v03": {k: v for k, v in dev_eval.items() if k != "costs"},
        "select_v03": {k: v for k, v in sel_eval.items() if k != "costs"},
    }


def eval_scorer_split(model: CompactCandidateScorer, split: str, start_lid: int, n_lids: int, seed: int = 0) -> dict[str, Any]:
    model.eval()
    h0_helper = H0RepairedCoordinator("selective", seed=seed)
    costs = []
    corr = abst = abst_pre = undef = rej = inv_adm = tout = exh_exits = forced = decs = inv_hits_ex = inv_hits_pt = inv_fails = acq_n = 0
    t0_c = time.process_time()
    for off in range(n_lids):
        _, env = _run_scorer_lifetime(model, split, start_lid + off, h0_helper, sample=False, rng_seed=seed)
        m = env.metrics
        costs.append(m.env_cost_total())
        corr += m.certified_correct
        abst += m.certified_abstain
        abst_pre += m.certified_abstain_pre_exhaustion
        undef += m.unjustified_defer
        rej += m.illegal_commits + m.gate_rejects
        inv_adm += m.accepted_invalid_commits
        tout += m.timeouts
        exh_exits += m.budget_exhausted_exits
        forced += m.forced_decisions
        decs += m.total_decisions
        inv_hits_ex += m.invoke_hits_exhaustive
        inv_hits_pt += m.invoke_hits_partial
        inv_fails += m.invoke_fails
        acq_n += m.acq_ops
    cpu_s = time.process_time() - t0_c
    tot = n_lids * 32
    return {
        "split": split,
        "mode": model.mode,
        "seed": seed,
        "n_lids": n_lids,
        "costs": costs,
        "mean_cost": round(statistics.mean(costs), 4),
        "cert_rate": round((corr + abst) / tot, 6),
        "correct": corr,
        "abstain": abst,
        "abstain_pre_exhaustion": abst_pre,
        "unjustified_defer": undef,
        "rejected": rej,
        "accepted_invalid": inv_adm,
        "timeouts": tout,
        "budget_exits": exh_exits,
        "forced_action_rate": round(forced / max(1, decs), 6),
        "invoke_hits_exhaustive": inv_hits_ex,
        "invoke_hits_partial": inv_hits_pt,
        "invoke_fails": inv_fails,
        "acq_ops": acq_n,
        "eval_cpu_s": round(cpu_s, 3),
        "ms_cpu_per_decision": round(1000.0 * cpu_s / max(1, decs), 4),
    }


def eval_frozen_v02_split(split: str, start_lid: int, n_lids: int) -> dict[str, Any]:
    sys.path.insert(0, str(V02_SRC))
    from neural_policies import EDENNeuralAgent

    out: dict[str, Any] = {}
    for arm in ("H1", "H2", "H3"):
        for seed in (101, 202, 303):
            ag = EDENNeuralAgent(arm, d_model=64, ctm_ticks=4, seed=seed)
            ag.load_state_dict(torch.load(V02_CKPT / f"{arm}_seed{seed}.pt", map_location="cpu", weights_only=True))
            ag.eval()
            corr = abst = undef = rej = inv_adm = tout = exh = forced = decs = 0
            costs = []
            t0 = time.process_time()
            for off in range(n_lids):
                env = EDENV03Env(split, start_lid + off)
                rec = ag.init_recurrent(1)
                prev_blk = 0
                while not env.done:
                    if env.fail_closed_if_exhausted():
                        continue
                    blk = env.pub_view["block_idx"]
                    wipe = (blk == 2 and prev_blk < 2)
                    prev_blk = blk
                    s_vec, e_list, mask, _ = env.encode_state_and_candidates()
                    with torch.no_grad():
                        st_t = torch.tensor([s_vec], dtype=torch.float32)
                        et_t = torch.tensor([e_list], dtype=torch.float32)
                        mk_t = torch.tensor([mask], dtype=torch.bool)
                        h_out, rec, _, _, _ = ag.forward_step(st_t, rec, wipe_context=wipe)
                        ai = int(ag.score_candidates(h_out, et_t, mk_t).argmax(dim=-1).item())
                    env.step(ai)
                m = env.metrics
                costs.append(m.env_cost_total())
                corr += m.certified_correct
                abst += m.certified_abstain
                undef += m.unjustified_defer
                rej += m.illegal_commits + m.gate_rejects
                inv_adm += m.accepted_invalid_commits
                tout += m.timeouts
                exh += m.budget_exhausted_exits
                forced += m.forced_decisions
                decs += m.total_decisions
            out[f"{arm}_s{seed}"] = {
                "cert_rate": round((corr + abst) / (n_lids * 32), 6),
                "correct": corr,
                "abstain": abst,
                "unjustified_defer": undef,
                "rejected": rej,
                "accepted_invalid": inv_adm,
                "timeouts": tout,
                "budget_exits": exh,
                "forced_action_rate": round(forced / max(1, decs), 6),
                "mean_cost": round(statistics.mean(costs), 4),
                "eval_cpu_s": round(time.process_time() - t0, 3),
            }
    return out


def bootstrap_mean_ci(vals: list[float], n_boot: int = 2000, seed: int = 2026) -> list[float]:
    rng = random.Random(seed)
    n = len(vals)
    means = sorted(sum(vals[rng.randrange(n)] for _ in range(n)) / n for _ in range(n_boot))
    return [round(means[int(0.025 * n_boot)], 4), round(means[int(0.975 * n_boot)], 4)]


def summarize_5seeds(rows: list[dict[str, Any]], ref_costs: list[float]) -> dict[str, Any]:
    certs = [r["cert_rate"] for r in rows]
    costs = [r["mean_cost"] for r in rows]
    per_seed_diffs = [statistics.mean([c - b for c, b in zip(r["costs"], ref_costs)]) for r in rows]
    # Conditional evaluation CI pooled across the best/mean paired lifetimes (kept explicitly separate from 5-seed SD!)
    n = len(certs)
    mean_c = statistics.mean(certs)
    sd_c = statistics.stdev(certs) if n > 1 else 0.0
    mean_cost = statistics.mean(costs)
    sd_cost = statistics.stdev(costs) if n > 1 else 0.0
    return {
        "n_seeds": n,
        "cert_mean": round(mean_c, 6),
        "cert_sd": round(sd_c, 6),
        "cert_se": round(sd_c / math.sqrt(n), 6),
        "cost_mean": round(mean_cost, 4),
        "cost_sd": round(sd_cost, 4),
        "cost_se": round(sd_cost / math.sqrt(n), 4),
        "paired_vs_h0_r_seed_mean_diff": round(statistics.mean(per_seed_diffs), 4),
        "paired_vs_h0_r_seed_sd": round(statistics.stdev(per_seed_diffs), 4),
        "conditional_eval_cost_ci95_seed0": bootstrap_mean_ci(rows[0]["costs"]),
    }


def main() -> None:
    t0_w = time.perf_counter()
    t0_c = time.process_time()
    s3 = verify_s3_freeze()
    cpu_used = float(s3["gate_i5_supervisor"]["cpu_s"])

    # Stage S4A: Fit 5 seeds each of CompactCandidateScorer (direct_selection & baseline_relative)
    train_records: dict[str, list[dict[str, Any]]] = {"direct_selection": [], "baseline_relative": []}
    for mode in ("direct_selection", "baseline_relative"):
        for sd in SEEDS:
            rec = train_compact_scorer(mode, sd, cpu_used)
            cpu_used += rec["train_cpu_s"]
            train_records[mode].append(rec)
            print(
                f"TRAIN {mode} s{sd}: cert_sel={rec['select_v03']['cert_rate']*100:.2f}% "
                f"cost_sel={rec['select_v03']['mean_cost']} cpu={rec['train_cpu_s']}s "
                f"g_ratio={rec['grad_ratio_pol_to_val']}"
            )

    # Freeze trained checkpoint manifest BEFORE opening any EVAL_V03 / LEGACY_V03_EVAL objective!
    freeze_manifest = {
        "schema": "hail_mary.v03.pre_eval_freeze/1",
        "s3_status": s3["status"],
        "source_sha256_freeze": s3["source_sha256_freeze"],
        "trained_checkpoints": {
            f"{m}_s{r['seed']}": r["ckpt_sha256"]
            for m, rs in train_records.items()
            for r in rs
        },
        "eval_v03_touched": False,
    }
    (ART_DIR / "PRE-EVAL-FREEZE-MANIFEST.json").write_text(json.dumps(freeze_manifest, indent=2), encoding="utf-8")

    # Stage S4B: Once-only Held-Out Evaluation on EVAL_V03 (4000..4031) & LEGACY_V03_EVAL (1000..1031)
    # 1. Exact HO_with_gates & HO_depth2 on EVAL_V03 tractable objectives + genuine recurrence audit
    ev_synth = ev_alpha_rep = ev_exact_rep = ho_cnt = 0
    ho_sum = ho_d2_sum = 0.0
    for lid in range(4000, 4032):
        eng = EngineSession("EVAL_V03", lid)
        seen_a = set()
        seen_e = set()
        for obj in eng.objectives:
            pv = obj.public_view()
            if obj.obj_class == "SYNTHESIZE_RULE":
                ev_synth += 1
                rc = template_canon(obj.target_template_by_h[obj._w_true])
                ec = ast_canon(obj.target_ast_by_h[obj._w_true])
                if rc in seen_a:
                    ev_alpha_rep += 1
                if ec in seen_e:
                    ev_exact_rep += 1
                seen_a.add(rc)
                seen_e.add(ec)
            if pv["num_hypotheses"] <= 32:
                ho_cnt += 1
                v_opt, _ = solve_ho_exact_with_gates(pv, has_bridge_def=(obj.family == "BRIDGE"), gate_fee=1, lookahead_depth=None)
                v_d2, _ = solve_ho_exact_with_gates(pv, has_bridge_def=(obj.family == "BRIDGE"), gate_fee=1, lookahead_depth=2)
                ho_sum += float(v_opt)
                ho_d2_sum += float(v_d2)

    # 2. Constructed & non-neural comparators on EVAL_V03 (4000..4031)
    ev_noacq = eval_policy_dev("EVAL_V03", 4000, 32, "none")
    ev_sel = eval_policy_dev("EVAL_V03", 4000, 32, "selective")
    ev_blind = eval_policy_dev("EVAL_V03", 4000, 32, "always_b12")
    ev_r32 = eval_policy_dev("EVAL_V03", 4000, 32, "r32_obs", seed=77)
    ev_rand = eval_policy_dev("EVAL_V03", 4000, 32, "random", seed=777)

    # 3. Legacy fresh control slice LEGACY_V03_EVAL (1000..1031)
    leg_noacq = eval_policy_dev("LEGACY_V03_EVAL", 1000, 32, "none")
    leg_sel = eval_policy_dev("LEGACY_V03_EVAL", 1000, 32, "selective")

    # 4. Trained CompactCandidateScorer arms on EVAL_V03 & LEGACY_V03_EVAL
    eval_sc: dict[str, list[dict[str, Any]]] = {"direct_selection": [], "baseline_relative": []}
    leg_sc: dict[str, list[dict[str, Any]]] = {"direct_selection": [], "baseline_relative": []}
    for mode in ("direct_selection", "baseline_relative"):
        for sd in SEEDS:
            mod = CompactCandidateScorer(64, mode=mode, seed=sd)
            mod.load_state_dict(torch.load(CKPT_DIR / f"SC_{mode}_seed{sd}.pt", map_location="cpu", weights_only=True))
            ev_r = eval_scorer_split(mod, "EVAL_V03", 4000, 32, seed=sd)
            lg_r = eval_scorer_split(mod, "LEGACY_V03_EVAL", 1000, 32, seed=sd)
            eval_sc[mode].append(ev_r)
            leg_sc[mode].append(lg_r)

    # 5. Frozen V02 checkpoints under V03 repairs on EVAL_V03 & LEGACY_V03_EVAL
    frozen_v02_eval = eval_frozen_v02_split("EVAL_V03", 4000, 32)
    frozen_v02_legacy = eval_frozen_v02_split("LEGACY_V03_EVAL", 1000, 32)

    s4_cpu_s = time.process_time() - t0_c
    s4_wall_s = time.perf_counter() - t0_w
    sup = record_supervisor_cell(
        ART_DIR / "SUPERVISOR-CELLS.jsonl",
        "S4_V03_COMPLETE",
        "OK",
        s4_cpu_s,
        s4_wall_s,
        {"total_aggregate_cpu_s": round(cpu_used + s4_cpu_s, 3)},
    )

    # Exact G_oracle & amortization calculations
    diffs_sel_noacq = [a - b for a, b in zip(ev_sel["costs"], ev_noacq["costs"])]
    g_oracle_eval = sum(max(0.0, -d) for d in diffs_sel_noacq) / 32.0
    train_cpu_direct = sum(r["train_cpu_s"] for r in train_records["direct_selection"])
    train_cpu_res = sum(r["train_cpu_s"] for r in train_records["baseline_relative"])

    results = {
        "schema": "hail_mary.v03.s4_results/1",
        "qualification": "HOLD",
        "authority": "proposed",
        "resource_accounting": {
            "s3_cpu_s": round(float(s3["gate_i5_supervisor"]["cpu_s"]), 3),
            "s4_cpu_s": round(s4_cpu_s, 3),
            "aggregate_cpu_s": round(float(s3["gate_i5_supervisor"]["cpu_s"]) + s4_cpu_s, 3),
            "cpu_ceiling_s": CPU_CEILING_S,
            "s4_wall_s": round(s4_wall_s, 3),
            "peak_ws_mib": sup["peak_ws_mib"],
            "peak_commit_mib": sup["peak_commit_mib"],
            "train_cpu_direct_5seeds_s": round(train_cpu_direct, 3),
            "train_cpu_residual_5seeds_s": round(train_cpu_res, 3),
        },
        "eval_v03_recurrence_and_oracle": {
            "synth_total": ev_synth,
            "alpha_template_repeats": ev_alpha_rep,
            "alpha_repeat_rate": round(ev_alpha_rep / max(1, ev_synth), 4),
            "exact_canon_repeats": ev_exact_rep,
            "ho_tractable_objs": ho_cnt,
            "ho_with_gates_mean_lt": round(ho_sum / 32.0, 4),
            "ho_depth2_mean_lt": round(ho_d2_sum / 32.0, 4),
            "net_h0_r_vs_noacq_mean": round(statistics.mean(diffs_sel_noacq), 4),
            "net_h0_r_vs_noacq_ci95": bootstrap_mean_ci(diffs_sel_noacq),
            "g_oracle_h0_r_vs_noacq": round(g_oracle_eval, 4),
        },
        "eval_v03_baselines": {
            k: {fk: fv for fk, fv in v.items() if fk != "costs"}
            for k, v in [
                ("H0_R_selective", ev_sel),
                ("H0_R_noacq", ev_noacq),
                ("H0_blind_b12", ev_blind),
                ("R32_obs", ev_r32),
                ("H0_random", ev_rand),
            ]
        },
        "eval_v03_sc_summaries": {
            "direct_selection": summarize_5seeds(eval_sc["direct_selection"], ev_sel["costs"]),
            "baseline_relative": summarize_5seeds(eval_sc["baseline_relative"], ev_sel["costs"]),
        },
        "eval_v03_sc_per_seed": {
            mode: [{k: v for k, v in r.items() if k != "costs"} for r in rows]
            for mode, rows in eval_sc.items()
        },
        "train_audits": train_records,
        "legacy_v03_eval": {
            "H0_R_noacq": {k: v for k, v in leg_noacq.items() if k != "costs"},
            "H0_R_selective": {k: v for k, v in leg_sel.items() if k != "costs"},
            "S_C_direct_summary": summarize_5seeds(leg_sc["direct_selection"], leg_sel["costs"]),
            "S_C_residual_summary": summarize_5seeds(leg_sc["baseline_relative"], leg_sel["costs"]),
        },
        "frozen_v02_under_v03_repairs_eval_v03": frozen_v02_eval,
        "frozen_v02_under_v03_repairs_legacy_v03": frozen_v02_legacy,
    }
    (ART_DIR / "S4-V03-RESULTS.json").write_text(json.dumps(results, indent=2), encoding="utf-8")

    print("\n=== EVAL_V03 (4000..4031) COMPLETE SUMMARY ===")
    print("HO_with_gates:", results["eval_v03_recurrence_and_oracle"]["ho_with_gates_mean_lt"], "| alpha_repeat:", results["eval_v03_recurrence_and_oracle"]["alpha_repeat_rate"])
    print("H0_R_selective:", ev_sel["cert_rate"], "cost=", ev_sel["mean_cost"], "| H0_R_noacq:", ev_noacq["cert_rate"], "cost=", ev_noacq["mean_cost"], "| blind:", ev_blind["mean_cost"])
    print("S_C_direct (5-seed):", results["eval_v03_sc_summaries"]["direct_selection"])
    print("S_C_residual (5-seed):", results["eval_v03_sc_summaries"]["baseline_relative"])
    print("LEGACY_V03_EVAL H0_R:", leg_sel["mean_cost"], "noacq:", leg_noacq["mean_cost"], "S_C_res:", results["legacy_v03_eval"]["S_C_residual_summary"]["cost_mean"])
    print("TOTAL_AGGREGATE_CPU_S:", results["resource_accounting"]["aggregate_cpu_s"])


if __name__ == "__main__":
    main()
