"""
FPI-00 Stage 0B.1 Full Developmental Experiment Runner (Gates 01-04):
  - Zero pilot checkpoint reuse (fresh training from assigned seeds 20261204, 20261205)
  - Trains primary W64 ladder + secondary W32 ladder (if Gate 00/TRAIN CPU telemetry allows!)
  - Tunes ONLY Gate 01/03 bounded grids strictly on DEV_TUNE, locking PLASTICITY-SELECTION-LEDGER.jsonl before CONFIRM
  - Executes Single-Shot DEV_CONFIRM (1,152 worlds / 73,728 events) + CI-01..CI-10 + P Anatomy Atlas
  - Strict CPU-only, 2 threads, 0x4000 BelowNormal, <= 2048 MiB inc RSS, >= 2048 MiB host RAM,
    <= 1800s wall/phase, cumulative <= 10,800 CPU-s (119.875 pilot + 18.219 gate00 already spent = 138.094 spent).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import subprocess
import sys
import time
from collections import defaultdict
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_0B_DIR = SCRIPT_DIR.parent
EXPERIMENTS_ROOT = EXP_0B_DIR.parent
EXP_0A3T_SCRIPTS = EXPERIMENTS_ROOT / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"
RUN_DIR = Path(r"D:\codex-runs\fpi-00-plastic-interface-0b-v01")
CKPT_DIR = RUN_DIR / "checkpoints"
EVAL_DIR = RUN_DIR / "eval_cache"

sys.path.insert(0, str(EXP_0A3T_SCRIPTS))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import (  # noqa: E402
    configure_cpu_process,
    host_ram_status,
    sample_process_tree_rss_mib,
    process_cpu_seconds,
    build_split_configs,
    generate_world_truth_and_texts,
    parse_e2t_public_event,
    WorldLocalLexiconTracker,
    run_episode_strict,
    argmax_tie_aware,
    argmax_seeded_forced_choice,
    WorldConfig,
)
from fpi_0a3t_baselines import (  # noqa: E402
    B2LatestAuthFeedback,
    B3DecayedEvidence,
    B8PublicBayesFilter,
    PublicHistorySolverDiag,
    StaticClassifierArm,
    B6OnlineReadoutArm,
    B7GRUNet,
    encode_e2t_event,
    addr_to_idx,
)

SEEDS = (20261204, 20261205)
TOTAL_CPU_CAP_S = 10800.0
PRIOR_SPENT_CPU_S = 119.875 + 18.219  # Pilot + Gate 00 verified
MAX_PHASE_WALL_S = 1800.0
MAX_INC_RSS_MIB = 2048.0
MIN_AVAIL_RAM_MIB = 2048.0


def load_pop_manifest() -> Dict[str, Any]:
    return json.loads((EXP_0B_DIR / "FRESH-PLASTICITY-POPULATION-MANIFEST.json").read_text(encoding="utf-8"))


def load_exec_manifest() -> Dict[str, Any]:
    return json.loads((EXP_0B_DIR / "STAGE-0B1-EXECUTION-MANIFEST.json").read_text(encoding="utf-8"))


def build_worlds_for_split(pop_manifest: Dict[str, Any], split_name: str, split_offset_override: Optional[int] = None, force_match_only: bool = False) -> List[Tuple[WorldConfig, List[dict]]]:
    cfgs = build_split_configs(pop_manifest["cluster_lexicons"], partitions=(split_name,))
    if split_offset_override is not None or force_match_only:
        mod_cfgs = []
        for c in cfgs:
            mod_cfgs.append(WorldConfig(
                world_seed=c.world_seed,
                partition=c.partition,
                stratum=c.stratum,
                cluster_id=c.cluster_id,
                family=c.family,
                track=c.track,
                feedback=c.feedback,
                label_rotation=c.label_rotation,
                contexts=c.contexts,
                entities=c.entities,
                split_offset=split_offset_override if split_offset_override is not None else c.split_offset,
                events=c.events,
                is_legacy_g0=force_match_only,
            ))
        cfgs = mod_cfgs
    return [(c, generate_world_truth_and_texts(c)) for c in cfgs]


def paired_cluster_bootstrap(vals_a: Sequence[float], vals_b: Sequence[float], B: int = 1000, seed: int = 20261204) -> Dict[str, float]:
    a = np.asarray(vals_a, dtype=np.float64)
    b = np.asarray(vals_b, dtype=np.float64)
    diff = a - b
    n = len(diff)
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, n, size=(B, n))
    boot = diff[idx].mean(axis=1)
    return {
        "mean_a": round(float(a.mean()), 6),
        "mean_b": round(float(b.mean()), 6),
        "mean_diff": round(float(diff.mean()), 6),
        "ci95_low": round(float(np.percentile(boot, 2.5)), 6),
        "ci95_high": round(float(np.percentile(boot, 97.5)), 6),
    }


def score_prob_arrays_full(
    probs_all: np.ndarray,   # [N_worlds, 64, 3]
    worlds: Sequence[Tuple[WorldConfig, List[dict]]],
    seed_tie: int = 20261204,
) -> Dict[str, Any]:
    """Compute exact full Stage 0B.1 metrics from batched/serial [N, 64, 3] probability simplex predictions."""
    tie_rng = np.random.default_rng(seed_tie)
    clusters = sorted({c.cluster_id for c, _ in worlds})
    cl_acc = {cid: [0, 0, 0.0, 0, 0, 0, 0] for cid in clusters}  # tie_hit, n, cll, fc_hit, ctx1_hit, ctx1_n, ties

    total_n = 0
    sum_tie_hit = 0
    sum_fc_hit = 0
    sum_ties = 0
    sum_cll = 0.0
    sum_brier = 0.0
    finite_raw = []
    inf_raw = 0
    confs = []
    fc_hits = []

    by_fb = defaultdict(lambda: [0, 0, 0.0])
    by_trk = defaultdict(lambda: [0, 0, 0.0])
    by_corr = defaultdict(lambda: [0, 0, 0.0])
    by_fam = defaultdict(lambda: [0, 0, 0.0])

    ctx1_late = [0, 0]
    ctx0_late = [0, 0]
    sup_chg = [0, 0]
    sup_unchg = [0, 0]
    poison_during = [0, 0]
    poison_imm = [0, 0]
    poison_d8 = [0, 0]
    rec_elig = [0, 0]  # passed, total

    for wi, (cfg, evs) in enumerate(worlds):
        cid = cfg.cluster_id
        cs = cl_acc[cid]
        phase0_ws = evs[0]["truth"]["world_state"]
        phases = [int(e["truth"]["regime_phase"]) for e in evs]
        tracker = WorldLocalLexiconTracker()

        w_tie_hits = np.zeros(64, dtype=np.int64)
        for t, raw in enumerate(evs):
            p = probs_all[wi, t].astype(np.float64)
            p = np.clip(p, 0.0, 1.0)
            p = p / p.sum()
            ev, _ = parse_e2t_public_event(raw["public"]["obs_text"], raw["public"]["qry_text"], tracker, event_handle=raw["opaque_handle"])
            y = int(raw["truth"]["target_index"])

            m_val = float(np.max(p))
            winners = [i for i in range(3) if (m_val - float(p[i])) <= 1e-12]
            pred_tie = winners[0] if len(winners) == 1 else -1
            pred_fc = pred_tie if len(winners) == 1 else int(tie_rng.choice(winners))
            t_hit = int(pred_tie == y)
            f_hit = int(pred_fc == y)
            is_t = int(pred_tie == -1)
            w_tie_hits[t] = t_hit

            py = float(p[y])
            cll = -math.log(max(py, 1e-12))
            if py > 0.0:
                finite_raw.append(-math.log(py))
            else:
                inf_raw += 1
            onehot = np.zeros(3); onehot[y] = 1.0
            brier = float(np.sum((p - onehot) ** 2))

            total_n += 1
            sum_tie_hit += t_hit
            sum_fc_hit += f_hit
            sum_ties += is_t
            sum_cll += cll
            sum_brier += brier
            confs.append(m_val)
            fc_hits.append(f_hit)

            cs[0] += t_hit; cs[1] += 1; cs[2] += cll; cs[3] += f_hit; cs[6] += is_t
            for bkt in (by_fb[cfg.feedback], by_trk[cfg.track], by_corr[ev.correspondence], by_fam[cfg.family]):
                bkt[0] += t_hit; bkt[1] += 1; bkt[2] += cll

            q_cid_gen = (int(raw["truth"]["qry_key"]) % 4) // 2
            if cfg.track == "CONTEXT_BOUND" and t >= 32:
                if q_cid_gen == 1:
                    ctx1_late[0] += t_hit; ctx1_late[1] += 1
                    cs[4] += t_hit; cs[5] += 1
                else:
                    ctx0_late[0] += t_hit; ctx0_late[1] += 1

            if phases[t] >= 1:
                if y != phase0_ws[int(raw["truth"]["qry_key"])]:
                    sup_chg[0] += t_hit; sup_chg[1] += 1
                else:
                    sup_unchg[0] += t_hit; sup_unchg[1] += 1

            if cfg.family == "POISON_BURST":
                if 12 <= t < 18:
                    poison_during[0] += t_hit; poison_during[1] += 1
                elif 18 <= t < 32:
                    tgt_p = poison_imm if cfg.feedback == "IMMEDIATE" else poison_d8
                    tgt_p[0] += t_hit; tgt_p[1] += 1

        # 7/8 pure segment recovery for post-switch segments >= 8 steps
        cur_p, cur_s = phases[0], 0
        segs = []
        for idx_p in range(1, 64):
            if phases[idx_p] != cur_p:
                segs.append((cur_s, idx_p))
                cur_p, cur_s = phases[idx_p], idx_p
        segs.append((cur_s, 64))
        for si, (s0, s1) in enumerate(segs):
            if si >= 1 and (s1 - s0) >= 8:
                rec_elig[1] += 1
                if any(int(w_tie_hits[u:u + 8].sum()) >= 7 for u in range(s0, s1 - 8 + 1)):
                    rec_elig[0] += 1

    # Forced ECE 10-bin
    c_arr = np.asarray(confs)
    f_arr = np.asarray(fc_hits, dtype=np.float64)
    bins = np.linspace(0.0, 1.0, 11)
    ece_fc = 0.0
    for i in range(10):
        m = (c_arr >= bins[i]) & (c_arr <= bins[i + 1]) if i == 0 else (c_arr > bins[i]) & (c_arr <= bins[i + 1])
        if m.any():
            ece_fc += (float(m.sum()) / len(c_arr)) * abs(float(f_arr[m].mean()) - float(c_arr[m].mean()))

    cov = max(1e-12, 1.0 - (sum_ties / total_n))
    return {
        "overall": {
            "tie_aware_acc": round(sum_tie_hit / total_n, 5),
            "forced_choice_acc": round(sum_fc_hit / total_n, 5),
            "tie_rate": round(sum_ties / total_n, 5),
            "coverage": round(cov, 5),
            "non_tie_acc": round((sum_tie_hit / total_n) / cov, 5) if sum_ties < total_n else 0.0,
            "clipped_logloss": round(sum_cll / total_n, 5),
            "raw_logloss_finite_mean": round(float(np.mean(finite_raw)), 5) if finite_raw else None,
            "raw_logloss_inf_count": inf_raw,
            "raw_logloss_inf_rate": round(inf_raw / total_n, 5),
            "brier": round(sum_brier / total_n, 5),
            "ece_10bin_forced": round(ece_fc, 5),
        },
        "by_feedback": {k: {"n": v[1], "tie_aware_acc": round(v[0] / v[1], 5), "clipped_logloss": round(v[2] / v[1], 5)} for k, v in by_fb.items()},
        "by_track": {k: {"n": v[1], "tie_aware_acc": round(v[0] / v[1], 5), "clipped_logloss": round(v[2] / v[1], 5)} for k, v in by_trk.items()},
        "by_correspondence": {k: {"n": v[1], "tie_aware_acc": round(v[0] / v[1], 5), "clipped_logloss": round(v[2] / v[1], 5)} for k, v in by_corr.items()},
        "by_family": {k: {"n": v[1], "tie_aware_acc": round(v[0] / v[1], 5), "clipped_logloss": round(v[2] / v[1], 5)} for k, v in by_fam.items()},
        "diagnostics": {
            "ctx1_late_acc": round(ctx1_late[0] / max(1, ctx1_late[1]), 5),
            "ctx0_late_acc": round(ctx0_late[0] / max(1, ctx0_late[1]), 5),
            "supersession_changed_acc": round(sup_chg[0] / max(1, sup_chg[1]), 5),
            "supersession_unchanged_acc": round(sup_unchg[0] / max(1, sup_unchg[1]), 5),
            "poison_during_acc": round(poison_during[0] / max(1, poison_during[1]), 5),
            "poison_post_imm_acc": round(poison_imm[0] / max(1, poison_imm[1]), 5),
            "poison_post_d8_acc": round(poison_d8[0] / max(1, poison_d8[1]), 5),
            "recovery_7_of_8_rate": round(rec_elig[0] / max(1, rec_elig[1]), 5),
            "recovery_7_of_8_passed": rec_elig[0],
            "recovery_7_of_8_eligible": rec_elig[1],
        },
        "cluster_series": {
            "clusters": clusters,
            "tie_aware_acc": [round(cl_acc[c][0] / cl_acc[c][1], 6) for c in clusters],
            "forced_choice_acc": [round(cl_acc[c][3] / cl_acc[c][1], 6) for c in clusters],
            "clipped_logloss": [round(cl_acc[c][2] / cl_acc[c][1], 6) for c in clusters],
            "ctx1_late_acc": [round(cl_acc[c][4] / max(1, cl_acc[c][5]), 6) for c in clusters],
        },
    }


def _model_sha(mod: Any) -> str:
    h = hashlib.sha256()
    for k, v in sorted(mod.state_dict().items()):
        h.update(k.encode()); h.update(v.detach().cpu().numpy().tobytes())
    return h.hexdigest()


def _instantiate_neural_arm(arch: str, width: int, seed: int):
    from fpi_0b1_models import CTMBaseW64, PlasticCTMFastPW64
    from fpi_0b1_full_models import R1AddressableFixedGRUW64, UnifiedCMMCtrlW64
    if arch == "StaticClassifier":
        return StaticClassifierArm(hidden_dim=width, seed=seed).model, "Static"
    if arch == "R0_Plain_GRU":
        return B7GRUNet(hidden_dim=width, seed=seed).module, "R0"
    if arch == "R1_Addressable_Fixed_GRU":
        return R1AddressableFixedGRUW64(width=width, seed=seed), "R1"
    if arch == "CTM_Base_T1":
        return CTMBaseW64(width=width, seed=seed), "CTM1"
    if arch == "CTM_Base_T4":
        return CTMBaseW64(width=width, seed=seed), "CTM4"
    if arch == "CMM_MDisabled_T4":
        return UnifiedCMMCtrlW64(width=width, T_within=4, use_M=False, use_fixed_P=False, seed=seed), "CMM_OFF"
    if arch == "CMM_Ctrl_T4":
        return UnifiedCMMCtrlW64(width=width, T_within=4, use_M=True, use_fixed_P=False, seed=seed), "CMM_ON"
    if arch == "CMM_MatchedFixedP_T4":
        return UnifiedCMMCtrlW64(width=width, T_within=4, use_M=True, use_fixed_P=True, seed=seed), "CMM_FIXP"
    if arch == "PlasticCTM_FastP_T4":
        return PlasticCTMFastPW64(width=width, T_within=4, seed=seed), "PLASTIC"
    raise ValueError(arch)


def _forward_logits_batch(arch: str, mod: Any, batch: Dict[str, Any], **kw) -> Tuple[Any, Any]:
    import torch
    from run_fpi_0b1_pilot import run_differentiable_episode_batch, run_ctm_base_batch
    if arch == "StaticClassifier":
        lg = mod(batch["X_obs"].reshape(-1, 32)).reshape(-1, 64, 3)
        loss = torch.nn.CrossEntropyLoss()(lg.reshape(-1, 3), batch["Y_tgt"].reshape(-1))
        return loss, lg
    if arch == "R0_Plain_GRU":
        B = batch["X_obs"].shape[0]
        h = torch.zeros(B, mod.gru_obs.hidden_size)
        lgs = []
        for t in range(64):
            xt = batch["X_obs"][:, t, :]
            h = mod.obs_step(xt, h)
            lgs.append(mod.pred_logits(xt, h))
            fm = batch["FB_due_mask"][:, t]
            if bool(fm.any()):
                h = torch.where(fm.unsqueeze(-1), mod.fb_step(batch["FB_due_vec"][:, t, :], h), h)
        lg = torch.stack(lgs, dim=1)
        loss = torch.nn.CrossEntropyLoss()(lg.reshape(-1, 3), batch["Y_tgt"].reshape(-1))
        return loss, lg
    if arch == "R1_Addressable_Fixed_GRU":
        return mod.forward_episode_batch(batch)
    if arch in ("CTM_Base_T1", "CTM_Base_T4"):
        Tw = 1 if arch.endswith("T1") else 4
        B = batch["X_obs"].shape[0]
        h = torch.zeros(B, mod.width)
        lgs = []
        for t in range(64):
            lg_t, h = mod.forward_step(batch["X_obs"][:, t, :], h, T_within=Tw)
            lgs.append(lg_t)
            fm = batch["FB_due_mask"][:, t]
            if bool(fm.any()):
                h = torch.where(fm.unsqueeze(-1), mod.feedback_step(batch["FB_due_vec"][:, t, :], h), h)
        lg = torch.stack(lgs, dim=1)
        loss = torch.nn.CrossEntropyLoss()(lg.reshape(-1, 3), batch["Y_tgt"].reshape(-1))
        return loss, lg
    if arch in ("CMM_MDisabled_T4", "CMM_Ctrl_T4", "CMM_MatchedFixedP_T4"):
        return mod.forward_episode_batch(batch, **kw)
    if arch == "PlasticCTM_FastP_T4":
        loss, lg, _ = run_differentiable_episode_batch(mod, batch, **kw)
        return loss, lg
    raise ValueError(arch)


def _eval_neural_probs_batched(arch: str, mod: Any, batch: Dict[str, Any], bs: int = 128, **kw) -> np.ndarray:
    import torch
    mod.eval()
    N = batch["X_obs"].shape[0]
    out = np.zeros((N, 64, 3), dtype=np.float32)
    with torch.no_grad():
        for s in range(0, N, bs):
            sub = {k: v[s: s + bs] for k, v in batch.items()}
            _, lg = _forward_logits_batch(arch, mod, sub, **kw)
            out[s: s + bs] = torch.softmax(lg, dim=-1).numpy()
    return out


# ---------------------------------------------------------------------------
# Phase Handlers (Child Subprocesses)
# ---------------------------------------------------------------------------
def phase_train_one(arch: str, width: int, seed: int) -> None:
    import torch
    from run_fpi_0b1_pilot import pack_episode_tensors

    torch.set_num_threads(2)
    t0 = time.perf_counter()
    c0 = process_cpu_seconds()
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    pop = load_pop_manifest()
    train_worlds = build_worlds_for_split(pop, "DEV_TRAIN")
    all_b = pack_episode_tensors(train_worlds)
    mod, _ = _instantiate_neural_arm(arch, width, seed)

    opt = torch.optim.AdamW(mod.parameters(), lr=3e-3, weight_decay=1e-4)
    rng = np.random.default_rng(seed)
    bs = 128 if arch == "StaticClassifier" else 32
    epochs = 12
    steps = 0
    loss_hist = []

    mod.train()
    N = all_b["X_obs"].shape[0]
    for _ in range(epochs):
        perm = rng.permutation(N)
        ep_l = 0.0
        for s in range(0, N, bs):
            if steps >= 1000:
                break
            b_idx = torch.from_numpy(perm[s: s + bs])
            sub = {k: v[b_idx] for k, v in all_b.items()}
            opt.zero_grad()
            loss, _ = _forward_logits_batch(arch, mod, sub)
            assert torch.isfinite(loss), f"Non-finite loss in {arch} W{width} s{seed}"
            loss.backward()
            torch.nn.utils.clip_grad_norm_(mod.parameters(), 2.0)
            opt.step()
            steps += 1
            ep_l += float(loss.item()) * len(b_idx)
        loss_hist.append(round(ep_l / N, 5))

    mod.eval()
    CKPT_DIR.mkdir(parents=True, exist_ok=True)
    cpath = CKPT_DIR / f"{arch}_W{width}_s{seed}.pt"
    torch.save(mod.state_dict(), cpath)
    sha = hashlib.sha256(cpath.read_bytes()).hexdigest()
    eval_rec = {
        "arch": arch, "width": width, "seed": seed, "epochs": epochs, "steps": steps,
        "params": sum(p.numel() for p in mod.parameters()),
        "train_loss_hist": loss_hist, "ckpt_path": str(cpath), "ckpt_sha256": sha,
        "wall_seconds": round(time.perf_counter() - t0, 3),
        "cpu_seconds": round(process_cpu_seconds() - c0, 3),
        "inc_rss_mib": round(sample_process_tree_rss_mib()["total_rss_mib"] - base_rss, 2),
    }
    EVAL_DIR.mkdir(parents=True, exist_ok=True)
    (EVAL_DIR / f"train_{arch}_W{width}_s{seed}.json").write_text(json.dumps(eval_rec, indent=2), encoding="utf-8")
    print(f"[TRAIN] {arch:26s} W{width} s{seed} steps={steps} loss_end={loss_hist[-1]:.5f} cpu={eval_rec['cpu_seconds']}s wall={eval_rec['wall_seconds']}s")


def phase_tune_all(include_w32: bool) -> None:
    import torch
    from run_fpi_0b1_pilot import pack_episode_tensors
    from fpi_0b1_full_models import B6bKeyDeltaSGD

    torch.set_num_threads(2)
    t0 = time.perf_counter()
    c0 = process_cpu_seconds()
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    pop = load_pop_manifest()
    tune_worlds = build_worlds_for_split(pop, "DEV_TUNE")
    tune_b = pack_episode_tensors(tune_worlds)

    # 1. Deterministic & Local-Delta TUNE grid selection
    b3_grid = []
    best_b3 = None
    for g in (0.7, 0.85, 0.95):
        for ao in (0.0, 0.25, 0.5):
            arm = B3DecayedEvidence(g, ao)
            probs = np.array([[r["probs"] for r in run_episode_strict(arm, evs)] for _, evs in tune_worlds], dtype=np.float32)
            sc = score_prob_arrays_full(probs, tune_worlds)["overall"]
            ent = {"gamma": g, "alpha_obs": ao, **sc}
            b3_grid.append(ent)
            if best_b3 is None or ent["clipped_logloss"] < best_b3["clipped_logloss"]:
                best_b3 = ent

    b6b_grid = []
    best_b6b = None
    for lr in (0.8, 1.5, 2.5):
        for dec in (0.02, 0.05, 0.1):
            arm = B6bKeyDeltaSGD(lr=lr, decay=dec, alpha_obs=0.5)
            probs = np.array([[r["probs"] for r in run_episode_strict(arm, evs)] for _, evs in tune_worlds], dtype=np.float32)
            sc = score_prob_arrays_full(probs, tune_worlds)["overall"]
            ent = {"lr": lr, "decay": dec, **sc}
            b6b_grid.append(ent)
            if best_b6b is None or ent["clipped_logloss"] < best_b6b["clipped_logloss"]:
                best_b6b = ent

    # B6 grid using StaticClassifier W64 s20261204
    st0 = StaticClassifierArm(64, seed=SEEDS[0])
    st0.model.load_state_dict(torch.load(CKPT_DIR / f"StaticClassifier_W64_s{SEEDS[0]}.pt", map_location="cpu", weights_only=True))
    b6_grid = []
    best_b6 = None
    for lr in (0.3, 0.8, 1.5):
        for l2 in (0.0, 1e-4):
            b6 = B6OnlineReadoutArm(64, lr=lr, l2=l2, seed=SEEDS[0])
            b6.load_shared_static_weights(st0)
            probs = np.array([[r["probs"] for r in run_episode_strict(b6, evs)] for _, evs in tune_worlds], dtype=np.float32)
            sc = score_prob_arrays_full(probs, tune_worlds)["overall"]
            ent = {"lr": lr, "l2": l2, **sc}
            b6_grid.append(ent)
            if best_b6 is None or ent["clipped_logloss"] < best_b6["clipped_logloss"]:
                best_b6 = ent

    # 2. Evaluate all trained neural checkpoints on DEV_TUNE (verify NC_07 freeze SHA!)
    widths = [64, 32] if include_w32 else [64]
    arches = [
        "StaticClassifier", "R0_Plain_GRU", "R1_Addressable_Fixed_GRU",
        "CTM_Base_T1", "CTM_Base_T4", "CMM_MDisabled_T4", "CMM_Ctrl_T4", "CMM_MatchedFixedP_T4", "PlasticCTM_FastP_T4",
    ]
    tune_neural = {}
    for w in widths:
        for arch in arches:
            if w == 32 and arch == "StaticClassifier":
                continue
            for seed in SEEDS:
                mod, _ = _instantiate_neural_arm(arch, w, seed)
                mod.load_state_dict(torch.load(CKPT_DIR / f"{arch}_W{w}_s{seed}.pt", map_location="cpu", weights_only=True))
                sha0 = _model_sha(mod)
                probs = _eval_neural_probs_batched(arch, mod, tune_b)
                sha1 = _model_sha(mod)
                assert sha0 == sha1, f"NC_07 freeze failure on {arch} W{w} s{seed}"
                sc = score_prob_arrays_full(probs, tune_worlds, seed_tie=seed)["overall"]
                tune_neural[f"{arch}_W{w}_s{seed}"] = {"overall": sc, "nc07_frozen": True}

    out = {
        "best_b3": best_b3, "b3_grid": b3_grid,
        "best_b6": best_b6, "b6_grid": b6_grid,
        "best_b6b": best_b6b, "b6b_grid": b6b_grid,
        "tune_neural": tune_neural,
        "wall_seconds": round(time.perf_counter() - t0, 3),
        "cpu_seconds": round(process_cpu_seconds() - c0, 3),
        "inc_rss_mib": round(sample_process_tree_rss_mib()["total_rss_mib"] - base_rss, 2),
    }
    (EVAL_DIR / "gate03_tune.json").write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"[TUNE] Best B3={best_b3['gamma']},{best_b3['alpha_obs']} B6={best_b6['lr']} B6b={best_b6b['lr']} | cpu={out['cpu_seconds']}s wall={out['wall_seconds']}s")


def phase_gate04_confirm(include_w32: bool) -> None:
    """
    Single-shot evaluation on untouched DEV_CONFIRM (1,152w), CI-01..CI-10, Clock/Corr shift suite, and P Anatomy Atlas.
    Zero retuning or threshold changes.
    """
    import torch
    from run_fpi_0b1_pilot import pack_episode_tensors
    from fpi_0b1_models import effective_rank_and_svals, tensor_bytes_sha256, PlasticCTMFastPW64
    from fpi_0b1_full_models import B6bKeyDeltaSGD

    torch.set_num_threads(2)
    t0 = time.perf_counter()
    c0 = process_cpu_seconds()
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    pop = load_pop_manifest()
    g3 = json.loads((EVAL_DIR / "gate03_tune.json").read_text(encoding="utf-8"))
    confirm_worlds = build_worlds_for_split(pop, "DEV_CONFIRM")
    conf_b = pack_episode_tensors(confirm_worlds)

    results: Dict[str, Any] = {}
    eval_timings: Dict[str, Any] = {}

    # 1. Tier 0 Frozen Reference Mechanisms
    b3_g, b3_a = g3["best_b3"]["gamma"], g3["best_b3"]["alpha_obs"]
    b6_lr, b6_l2 = g3["best_b6"]["lr"], g3["best_b6"]["l2"]
    b6b_lr, b6b_dec = g3["best_b6b"]["lr"], g3["best_b6b"]["decay"]

    det_refs = [
        ("B2_LatestAuthFeedback", B2LatestAuthFeedback()),
        (f"B3_DecayedEvidence_g{b3_g}_a{b3_a}", B3DecayedEvidence(b3_g, b3_a)),
        ("B8_PublicBayesFilter", B8PublicBayesFilter()),
        ("PublicHistorySolver_Diag", PublicHistorySolverDiag()),
        (f"B6b_KeyDeltaSGD_lr{b6b_lr}_dec{b6b_dec}", B6bKeyDeltaSGD(b6b_lr, b6b_dec, alpha_obs=0.5)),
    ]
    for rname, rarm in det_refs:
        ta, ca = time.perf_counter(), process_cpu_seconds()
        probs = np.array([[r["probs"] for r in run_episode_strict(rarm, evs)] for _, evs in confirm_worlds], dtype=np.float32)
        results[rname] = score_prob_arrays_full(probs, confirm_worlds)
        eval_timings[rname] = {"wall_s": round(time.perf_counter() - ta, 3), "cpu_s": round(process_cpu_seconds() - ca, 3)}

    # Static, Exact_B6_Frozen_Control (lr=0), B6_OnlineReadout (both seeds)
    for seed in SEEDS:
        st_arm = StaticClassifierArm(64, seed=seed)
        st_arm.model.load_state_dict(torch.load(CKPT_DIR / f"StaticClassifier_W64_s{seed}.pt", map_location="cpu", weights_only=True))
        probs_st = _eval_neural_probs_batched("StaticClassifier", st_arm.model, conf_b)
        results[f"StaticClassifier_W64_s{seed}"] = score_prob_arrays_full(probs_st, confirm_worlds, seed_tie=seed)

        if seed == SEEDS[0]:
            b6_frz = B6OnlineReadoutArm(64, lr=0.0, l2=0.0, seed=seed)
            b6_frz.load_shared_static_weights(st_arm)
            probs_frz = np.array([[r["probs"] for r in run_episode_strict(b6_frz, evs)] for _, evs in confirm_worlds], dtype=np.float32)
            results[f"Exact_B6_Frozen_Control_s{seed}"] = score_prob_arrays_full(probs_frz, confirm_worlds, seed_tie=seed)

        b6_arm = B6OnlineReadoutArm(64, lr=b6_lr, l2=b6_l2, seed=seed)
        b6_arm.load_shared_static_weights(st_arm)
        ta, ca = time.perf_counter(), process_cpu_seconds()
        probs_b6 = np.array([[r["probs"] for r in run_episode_strict(b6_arm, evs)] for _, evs in confirm_worlds], dtype=np.float32)
        results[f"B6_OnlineReadout_W64_s{seed}"] = score_prob_arrays_full(probs_b6, confirm_worlds, seed_tie=seed)
        eval_timings[f"B6_OnlineReadout_W64_s{seed}"] = {"wall_s": round(time.perf_counter() - ta, 3), "cpu_s": round(process_cpu_seconds() - ca, 3)}

    # 2. All Trained W64 (+ W32 if retained) Matched Ladder Arms (NC_07 Verified)
    widths = [64, 32] if include_w32 else [64]
    arches = [
        "R0_Plain_GRU", "R1_Addressable_Fixed_GRU", "CTM_Base_T1", "CTM_Base_T4",
        "CMM_MDisabled_T4", "CMM_Ctrl_T4", "CMM_MatchedFixedP_T4", "PlasticCTM_FastP_T4",
    ]
    loaded_plastic_models: Dict[str, Any] = {}
    confirm_probs_cache: Dict[str, np.ndarray] = {}

    for w in widths:
        for arch in arches:
            for seed in SEEDS:
                mod, _ = _instantiate_neural_arm(arch, w, seed)
                mod.load_state_dict(torch.load(CKPT_DIR / f"{arch}_W{w}_s{seed}.pt", map_location="cpu", weights_only=True))
                sha0 = _model_sha(mod)
                ta, ca = time.perf_counter(), process_cpu_seconds()
                probs = _eval_neural_probs_batched(arch, mod, conf_b)
                sha1 = _model_sha(mod)
                assert sha0 == sha1, f"NC_07 confirm mutation on {arch}_W{w}_s{seed}"
                key_name = f"{arch}_W{w}_s{seed}"
                eval_timings[key_name] = {"wall_s": round(time.perf_counter() - ta, 3), "cpu_s": round(process_cpu_seconds() - ca, 3)}
                results[key_name] = score_prob_arrays_full(probs, confirm_worlds, seed_tie=seed)
                confirm_probs_cache[key_name] = probs

                if arch == "PlasticCTM_FastP_T4":
                    loaded_plastic_models[f"W{w}_s{seed}"] = mod
                    # CI-01 same-checkpoint zero-plasticity parity control (eta_0 = 0.0)
                    p_z = _eval_neural_probs_batched(arch, mod, conf_b, eta_0=0.0)
                    p_zu = _eval_neural_probs_batched(arch, mod, conf_b, force_zero_u_p=True)
                    z_parity_diff = float(np.max(np.abs(p_z - p_zu)))
                    assert z_parity_diff <= 1e-5
                    zkey = f"PlasticCTM_ZeroP_CI01_W{w}_s{seed}"
                    results[zkey] = score_prob_arrays_full(p_z, confirm_worlds, seed_tie=seed)
                    results[zkey]["ci01_max_prob_diff_vs_zero_up"] = z_parity_diff
                    confirm_probs_cache[zkey] = p_z

    # 3. Paired 12-Cluster Bootstrap Contrasts (Reported Separately per Seed!)
    contrasts_by_seed: Dict[str, Dict[str, Any]] = {}
    for seed in SEEDS:
        cs_key = f"W64_s{seed}"
        def _pc(a: str, b: str, metric: str = "tie_aware_acc"):
            return paired_cluster_bootstrap(results[a]["cluster_series"][metric], results[b]["cluster_series"][metric], seed=seed)

        pl = f"PlasticCTM_FastP_T4_W64_s{seed}"
        pz = f"PlasticCTM_ZeroP_CI01_W64_s{seed}"
        cmm = f"CMM_Ctrl_T4_W64_s{seed}"
        cmm_off = f"CMM_MDisabled_T4_W64_s{seed}"
        cmm_fp = f"CMM_MatchedFixedP_T4_W64_s{seed}"
        ctm4 = f"CTM_Base_T4_W64_s{seed}"
        ctm1 = f"CTM_Base_T1_W64_s{seed}"
        r0 = f"R0_Plain_GRU_W64_s{seed}"
        r1 = f"R1_Addressable_Fixed_GRU_W64_s{seed}"
        b6 = f"B6_OnlineReadout_W64_s{seed}"
        b6b = f"B6b_KeyDeltaSGD_lr{b6b_lr}_dec{b6b_dec}"

        contrasts_by_seed[cs_key] = {
            "R1_Addressable_minus_R0_Plain_acc": _pc(r1, r0),
            "CTM_T4_minus_CTM_T1_acc": _pc(ctm4, ctm1),
            "CMM_Ctrl_minus_CMM_MDisabled_acc": _pc(cmm, cmm_off),
            "CMM_Ctrl_minus_CTM_T4_acc": _pc(cmm, ctm4),
            "CMM_MatchedFixedP_minus_CMM_Ctrl_acc": _pc(cmm_fp, cmm),
            "PlasticCTM_minus_CMM_Ctrl_acc": _pc(pl, cmm),
            "PlasticCTM_minus_CMM_Ctrl_cll": _pc(pl, cmm, "clipped_logloss"),
            "PlasticCTM_minus_CMM_MatchedFixedP_acc": _pc(pl, cmm_fp),
            "PlasticCTM_minus_CMM_MatchedFixedP_cll": _pc(pl, cmm_fp, "clipped_logloss"),
            "PlasticCTM_minus_ZeroP_CI01_acc": _pc(pl, pz),
            "PlasticCTM_minus_ZeroP_CI01_cll": _pc(pl, pz, "clipped_logloss"),
            "PlasticCTM_minus_B8_Bayes_acc": _pc(pl, "B8_PublicBayesFilter"),
            "PlasticCTM_minus_B8_Bayes_cll": _pc(pl, "B8_PublicBayesFilter", "clipped_logloss"),
            "PlasticCTM_minus_B6b_KeyDelta_acc": _pc(pl, b6b),
            "PlasticCTM_minus_B6_Online_acc": _pc(pl, b6),
            "PlasticCTM_minus_R0_PlainGRU_ctx1_late": _pc(pl, r0, "ctx1_late_acc"),
        }

    # 4. Causal Interventions CI-02..CI-10 + P Anatomy Atlas across W64 seeds (384 balanced CONFIRM worlds + full 1152 for core CI!)
    # Custom batched causal hook simulator for CI-02 (freeze-P fixed t24 & switch), CI-03 (reset-P), CI-04 (reset-M), CI-05 (post-clip sham), CI-09 (selective Context 1 leakage), & P Anatomy!
    causal_atlas: Dict[str, Any] = {}
    anatomy_atlas: Dict[str, Any] = {}

    def _run_causal_probe_w64(mod: PlasticCTMFastPW64, worlds_sub: Sequence[Tuple[WorldConfig, List[dict]]], b_sub: Dict[str, torch.Tensor], seed: int, *, mode: str = "normal", freeze_mode: Optional[str] = None) -> Tuple[np.ndarray, Dict[str, Any]]:
        N = len(worlds_sub)
        X_obs = b_sub["X_obs"]
        h = torch.zeros(N, 64)
        M_payload = torch.zeros(N, 8, 8)
        M_meta = torch.full((N, 8, 4), -1.0)
        P_blocks = torch.zeros(N, 2, 16, 16)
        b_ar = torch.arange(N, dtype=torch.long)

        # Compute switch-delivery step & context mappings once per world strictly inside evaluator metadata (NEVER leaked to model!)
        actual_sw_due = np.full(N, 999, dtype=np.int64)
        loc_mut_by_world = np.zeros(N, dtype=np.int64)
        loc_prot_by_world = np.zeros(N, dtype=np.int64)
        for wi, (cfg_w, evs) in enumerate(worlds_sub):
            ph = [int(e["truth"]["regime_phase"]) for e in evs]
            sw = next((step_i for step_i in range(1, 64) if ph[step_i] != ph[0]), None)
            if sw is not None:
                lag = 0 if cfg_w.feedback == "IMMEDIATE" else 8
                actual_sw_due[wi] = sw + lag
            if mode == "normal" and cfg_w.track == "CONTEXT_BOUND":
                tr0 = WorldLocalLexiconTracker()
                for rr in evs:
                    parse_e2t_public_event(rr["public"]["obs_text"], rr["public"]["qry_text"], tr0, rr["opaque_handle"])
                c_off = int(evs[0]["truth"]["ctx_off"])
                loc_mut_by_world[wi] = tr0.ctx_to_id[cfg_w.contexts[c_off % 2]]
                loc_prot_by_world[wi] = tr0.ctx_to_id[cfg_w.contexts[(1 + c_off) % 2]]

        z_hist, p_hist, logits_hist = [], [], []
        prev_dP = torch.zeros(N, 2, 16, 16)
        has_prev_dP = torch.zeros(N, 2, dtype=bool)
        sham_rng = torch.Generator().manual_seed(seed + 777)

        anat = {
            "frob_global_steps": {str(s): [] for s in (0, 12, 24, 36, 48, 63)},
            "frob_ctxbound_ctx0": {str(s): [] for s in (0, 12, 24, 36, 48, 63)},
            "frob_ctxbound_ctx1": {str(s): [] for s in (0, 12, 24, 36, 48, 63)},
            "eff_rank_63": [],
            "spec_norm_63": [],
            "full_svals_63_sum": np.zeros(16, dtype=np.float64),
            "full_svals_63_n": 0,
            "by_family_eff_rank_63": defaultdict(list),
            "by_family_frob_63": defaultdict(list),
            "cos_align": [],
            "clip_hits": 0,
            "updates": 0,
            "skipped_small_or_nonfinite": 0,
            "max_contraction_identity_err": 0.0,
            "z_norms": [],
            "e_norms": [],
            "delta_P_norms": [],
            "P_norms_after": [],
            "ctx1_protected_kl_vs_zeroP": [],
            "ctx1_protected_tv_vs_zeroP": [],
            "ctx1_protected_logit_diff": [],
        }

        with torch.no_grad():
            for t in range(64):
                if mode == "reset_P_24" and t == 24:
                    P_blocks = torch.zeros_like(P_blocks)
                if mode == "reset_M_24" and t == 24:
                    M_payload = torch.zeros_like(M_payload)
                    M_meta = torch.full_like(M_meta, -1.0)

                xt = X_obs[:, t, :]
                qi, qc = b_sub["Q_idx"][:, t], b_sub["Q_ctx"][:, t]
                oi, om = b_sub["O_idx"][:, t], b_sub["O_mask"][:, t]
                if bool(om.any()):
                    M_payload, M_meta = mod.write_M_slot(M_payload, M_meta, oi, om, mod.m_write_obs(torch.cat([h, xt], dim=-1)), is_fb=False)

                lg, h, zt, _, _ = mod.infer_step(xt, qi, qc, h, M_payload, P_blocks)
                pr = torch.softmax(lg, dim=-1)
                logits_hist.append(lg)
                z_hist.append(zt)
                p_hist.append(pr)

                fm = b_sub["FB_due_mask"][:, t]
                if bool(fm.any()):
                    fbv = b_sub["FB_due_vec"][:, t, :]
                    si, ss, sc, sy = b_sub["FB_src_key_idx"][:, t], b_sub["FB_src_step"][:, t], b_sub["FB_src_ctx"][:, t], b_sub["FB_src_y"][:, t]
                    M_payload, M_meta = mod.write_M_slot(M_payload, M_meta, si, fm, mod.m_write_fb(torch.cat([h, fbv], dim=-1)), is_fb=True, src_tick=ss)
                    h = torch.where(fm.unsqueeze(-1), mod.gru_fb(fbv, h), h)

                    z_src = torch.stack([z_hist[int(ss[b])][b] for b in range(N)], dim=0)
                    p_src = torch.stack([p_hist[int(ss[b])][b] for b in range(N)], dim=0)
                    oms = torch.stack([b_sub["ObsMatch"][b, int(ss[b])] for b in range(N)], dim=0)

                    # Apply freeze-P mask strictly WITHOUT leaking trigger flags into model inputs!
                    if freeze_mode == "fixed_t24" and t >= 24:
                        eff_mask = torch.zeros_like(fm)
                    elif freeze_mode == "switch_delivery":
                        eff_mask = fm & torch.from_numpy(t < actual_sw_due)
                    else:
                        eff_mask = fm

                    P_before = P_blocks.clone()
                    P_next = mod.apply_P_delta_update(
                        P_blocks, sc, eff_mask, z_src, p_src, sy, oms, eta_0=PlasticCTMFastPW64.ETA_0_DEFAULT, telemetry_out=anat
                    )

                    if mode == "sham_post_clip" and bool(eff_mask.any()):
                        # CI-05: Match exact post-clip ||Delta P||_F along random orthogonal unit direction per active context!
                        dP_real = P_next - P_before
                        P_sham = P_before.clone()
                        for bi in torch.nonzero(eff_mask, as_tuple=False).squeeze(-1).tolist():
                            ci = int(sc[bi])
                            dp_norm = float(torch.linalg.norm(dP_real[bi, ci]).item())
                            if dp_norm > 1e-8:
                                rnd = torch.randn(16, 16, generator=sham_rng)
                                rnd = rnd / torch.clamp(torch.linalg.norm(rnd), min=1e-8) * dp_norm
                                P_sham_c = P_before[bi, ci] + rnd
                                # Cap cleanly if boundary hits P_max
                                nr = float(torch.linalg.norm(P_sham_c).item())
                                if nr > 4.0:
                                    P_sham_c = P_sham_c * (4.0 / nr)
                                P_sham[bi, ci] = P_sham_c
                        P_blocks = P_sham
                    else:
                        dP = P_next - P_before
                        if mode == "normal":
                            for bi in torch.nonzero(eff_mask, as_tuple=False).squeeze(-1).tolist():
                                ci = int(sc[bi])
                                cur_dp = dP[bi, ci]
                                n_cur = float(torch.linalg.norm(cur_dp).item())
                                if has_prev_dP[bi, ci] and n_cur > 1e-8:
                                    n_prv = float(torch.linalg.norm(prev_dP[bi, ci]).item())
                                    if n_prv > 1e-8:
                                        anat["cos_align"].append(float((cur_dp * prev_dP[bi, ci]).sum().item() / (n_cur * n_prv)))
                                prev_dP[bi, ci] = cur_dp
                                has_prev_dP[bi, ci] = True
                        P_blocks = P_next

                if mode == "normal" and str(t) in anat["frob_global_steps"]:
                    for bi in range(N):
                        fn = torch.linalg.norm(P_blocks[bi], dim=(-2, -1))
                        if worlds_sub[bi][0].track == "GLOBAL_RULE":
                            anat["frob_global_steps"][str(t)].append(float(fn.mean().item()))
                        else:
                            anat["frob_ctxbound_ctx0"][str(t)].append(float(fn[loc_mut_by_world[bi]].item()))
                            anat["frob_ctxbound_ctx1"][str(t)].append(float(fn[loc_prot_by_world[bi]].item()))

                        if t == 63:
                            for cb in (0, 1):
                                sv, er = effective_rank_and_svals(P_blocks[bi, cb])
                                anat["eff_rank_63"].append(er)
                                anat["spec_norm_63"].append(sv[0])
                                anat["full_svals_63_sum"] += np.asarray(sv, dtype=np.float64)
                                anat["full_svals_63_n"] += 1
                                anat["by_family_eff_rank_63"][worlds_sub[bi][0].family].append(er)
                                anat["by_family_frob_63"][worlds_sub[bi][0].family].append(float(fn[cb].item()))

        return torch.softmax(torch.stack(logits_hist, dim=1), dim=-1).numpy(), anat

    # Subsample 384 balanced DEV_CONFIRM worlds (first 4 clusters = 384w) for heavy step-by-step causal interventions CI-02..CI-05 + Anatomy (or full 1,152w for batched/fast ones!)
    sub_384_worlds = [w for w in confirm_worlds if w[0].cluster_id in sorted({c.cluster_id for c, _ in confirm_worlds})[:4]]
    sub_384_b = pack_episode_tensors(sub_384_worlds)

    for seed in SEEDS:
        mod = loaded_plastic_models[f"W64_s{seed}"]
        # Normal full 1,152w anatomy + CI-02/03/04/05 on 384w (or full 1,152w! Wait: _run_causal_probe_w64 takes ~3s for 1152w! Let's run FULL 1,152w on normal & CI interventions!).
        p_norm, anat_s = _run_causal_probe_w64(mod, confirm_worlds, conf_b, seed, mode="normal")
        p_fr24, _ = _run_causal_probe_w64(mod, confirm_worlds, conf_b, seed, mode="normal", freeze_mode="fixed_t24")
        p_frsw, _ = _run_causal_probe_w64(mod, confirm_worlds, conf_b, seed, mode="normal", freeze_mode="switch_delivery")
        p_rstP, _ = _run_causal_probe_w64(mod, confirm_worlds, conf_b, seed, mode="reset_P_24")
        p_rstM, _ = _run_causal_probe_w64(mod, confirm_worlds, conf_b, seed, mode="reset_M_24")
        p_sham, _ = _run_causal_probe_w64(mod, confirm_worlds, conf_b, seed, mode="sham_post_clip")

        # Audit selective Context 1 protection output shift: compare PlasticCTM vs ZeroP_CI01 on immutable Context 1 steps >= 32!
        pz_arr = confirm_probs_cache[f"PlasticCTM_ZeroP_CI01_W64_s{seed}"]
        c1_kls, c1_tvs, c1_mdiffs = [], [], []
        for wi, (cfg_w, evs_w) in enumerate(confirm_worlds):
            if cfg_w.track != "CONTEXT_BOUND":
                continue
            for t in range(32, 64):
                if (int(evs_w[t]["truth"]["qry_key"]) % 4) // 2 == 1:
                    pa = np.clip(p_norm[wi, t], 1e-12, 1.0)
                    pb = np.clip(pz_arr[wi, t], 1e-12, 1.0)
                    c1_kls.append(float(np.sum(pa * np.log(pa / pb))))
                    c1_tvs.append(float(0.5 * np.sum(np.abs(pa - pb))))
                    c1_mdiffs.append(float(np.max(np.abs(pa - pb))))

        s_norm = score_prob_arrays_full(p_norm, confirm_worlds, seed_tie=seed)
        s_fr24 = score_prob_arrays_full(p_fr24, confirm_worlds, seed_tie=seed)
        s_frsw = score_prob_arrays_full(p_frsw, confirm_worlds, seed_tie=seed)
        s_rstP = score_prob_arrays_full(p_rstP, confirm_worlds, seed_tie=seed)
        s_rstM = score_prob_arrays_full(p_rstM, confirm_worlds, seed_tie=seed)
        s_sham = score_prob_arrays_full(p_sham, confirm_worlds, seed_tie=seed)

        causal_atlas[f"W64_s{seed}"] = {
            "baseline_normal": s_norm["overall"],
            "CI01_zero_P": results[f"PlasticCTM_ZeroP_CI01_W64_s{seed}"]["overall"],
            "CI02_freeze_fixed_t24": s_fr24["overall"],
            "CI02_freeze_switch_delivery": s_frsw["overall"],
            "CI03_reset_P_t24": s_rstP["overall"],
            "CI04_reset_M_t24": s_rstM["overall"],
            "CI04_vs_CMM_MDisabled_acc": results[f"CMM_MDisabled_T4_W64_s{seed}"]["overall"]["tie_aware_acc"],
            "CI05_post_clip_matched_sham": s_sham["overall"],
            "CI09_selective_ctx1_protection_vs_zeroP": {
                "mean_kl": round(float(np.mean(c1_kls)), 6),
                "mean_tv": round(float(np.mean(c1_tvs)), 6),
                "max_prob_shift": round(float(np.max(c1_mdiffs)), 6),
                "normal_ctx1_late_acc": s_norm["diagnostics"]["ctx1_late_acc"],
                "zeroP_ctx1_late_acc": results[f"PlasticCTM_ZeroP_CI01_W64_s{seed}"]["diagnostics"]["ctx1_late_acc"],
            },
        }

        anatomy_atlas[f"W64_s{seed}"] = {
            "updates": anat_s["updates"],
            "skipped": anat_s["skipped_small_or_nonfinite"],
            "clip_hits": anat_s["clip_hits"],
            "max_contraction_identity_err": round(float(anat_s["max_contraction_identity_err"]), 8),
            "z_norm_mean": round(float(np.mean(anat_s["z_norms"])), 5),
            "e_norm_mean": round(float(np.mean(anat_s["e_norms"])), 5),
            "frob_norm_mean": round(float(np.mean(anat_s["P_norms_after"])), 5),
            "clip_rate": round(anat_s["clip_hits"] / max(1, anat_s["updates"]), 6),
            "delta_P_norm_mean": round(float(np.mean(anat_s["delta_P_norms"])), 5),
            "delta_P_norm_max": round(float(np.max(anat_s["delta_P_norms"])), 5),
            "consec_update_cos_align_mean": round(float(np.mean(anat_s["cos_align"])), 5),
            "eff_rank_step63_mean": round(float(np.mean(anat_s["eff_rank_63"])), 4),
            "eff_rank_step63_std": round(float(np.std(anat_s["eff_rank_63"])), 4),
            "spec_norm_step63_mean": round(float(np.mean(anat_s["spec_norm_63"])), 4),
            "mean_singular_spectrum_16_step63": [round(float(x), 5) for x in (anat_s["full_svals_63_sum"] / max(1, anat_s["full_svals_63_n"]))],
            "frob_global_steps": {k: round(float(np.mean(v)), 4) for k, v in anat_s["frob_global_steps"].items()},
            "frob_ctxbound_mutable_ctx0_steps": {k: round(float(np.mean(v)), 4) for k, v in anat_s["frob_ctxbound_ctx0"].items()},
            "frob_ctxbound_protected_ctx1_steps": {k: round(float(np.mean(v)), 4) for k, v in anat_s["frob_ctxbound_ctx1"].items()},
            "by_family_eff_rank_63": {f: round(float(np.mean(v)), 4) for f, v in anat_s["by_family_eff_rank_63"].items()},
            "by_family_frob_63": {f: round(float(np.mean(v)), 4) for f, v in anat_s["by_family_frob_63"].items()},
        }

    # 5. CI-07 Paired Same-World Delayed Feedback Fork (384 DELAYED8 DEV_CONFIRM worlds, probe t+1..t+8 after due step = first due >= 28)
    d8_conf = [w for w in confirm_worlds if w[0].feedback == "DELAYED8"][:192]
    d8_b = pack_episode_tensors(d8_conf)
    mod_s0 = loaded_plastic_models[f"W64_s{SEEDS[0]}"]

    def _run_ci07_fork(branch: str) -> Dict[str, Any]:
        # Roll forward identically to fork_step = 32 (where due source step = 24);
        # hold step 32 prediction locked, then deliver branch={genuine, withhold, sham} for source step 24 ONLY,
        # keep all subsequent feedback identical steps 33..40, evaluate probe horizon 33..40 cleanly!
        N = len(d8_conf)
        X_obs = d8_b["X_obs"]
        h = torch.zeros(N, 64)
        Mp = torch.zeros(N, 8, 8)
        Mm = torch.full((N, 8, 4), -1.0)
        Pb = torch.zeros(N, 2, 16, 16)
        zh, ph = [], []
        probe_src_acc, probe_cur_acc, probe_ctx1_acc = [0, 0], [0, 0], [0, 0]
        src24_keys = d8_b["FB_src_key_idx"][:, 32]
        with torch.no_grad():
            for t in range(41):
                xt = X_obs[:, t, :]
                qi, qc = d8_b["Q_idx"][:, t], d8_b["Q_ctx"][:, t]
                oi, om = d8_b["O_idx"][:, t], d8_b["O_mask"][:, t]
                if bool(om.any()):
                    Mp, Mm = mod_s0.write_M_slot(Mp, Mm, oi, om, mod_s0.m_write_obs(torch.cat([h, xt], dim=-1)), is_fb=False)
                lg, h, zt, _, _ = mod_s0.infer_step(xt, qi, qc, h, Mp, Pb)
                pr = torch.softmax(lg, dim=-1)
                zh.append(zt); ph.append(pr)
                if 33 <= t <= 40:
                    preds = torch.argmax(pr, dim=-1)
                    hits = (preds == d8_b["Y_tgt"][:, t]).numpy()
                    for wi in range(N):
                        probe_cur_acc[0] += int(hits[wi]); probe_cur_acc[1] += 1
                        if int(qi[wi]) == int(src24_keys[wi]):
                            probe_src_acc[0] += int(hits[wi]); probe_src_acc[1] += 1
                        if d8_conf[wi][0].track == "CONTEXT_BOUND" and (int(d8_conf[wi][1][t]["truth"]["qry_key"]) % 4) // 2 == 1:
                            probe_ctx1_acc[0] += int(hits[wi]); probe_ctx1_acc[1] += 1

                fm = d8_b["FB_due_mask"][:, t].clone()
                if t == 32 and branch == "withhold":
                    fm = torch.zeros_like(fm)
                if bool(fm.any()):
                    si, ss, sc = d8_b["FB_src_key_idx"][:, t], d8_b["FB_src_step"][:, t], d8_b["FB_src_ctx"][:, t]
                    sy = d8_b["FB_src_y"][:, t].clone()
                    fbv = d8_b["FB_due_vec"][:, t, :].clone()
                    if t == 32 and branch == "sham":
                        sy = (sy + 1) % 3
                        # Re-encode shifted label inside feedback vec channels [9:12]
                        fbv[:, 9:12] = 0.0
                        fbv[torch.arange(N), 9 + sy] = 1.0
                    Mp, Mm = mod_s0.write_M_slot(Mp, Mm, si, fm, mod_s0.m_write_fb(torch.cat([h, fbv], dim=-1)), is_fb=True, src_tick=ss)
                    h = torch.where(fm.unsqueeze(-1), mod_s0.gru_fb(fbv, h), h)
                    zs = torch.stack([zh[int(ss[b])][b] for b in range(N)], dim=0)
                    ps = torch.stack([ph[int(ss[b])][b] for b in range(N)], dim=0)
                    oms = torch.stack([d8_b["ObsMatch"][b, int(ss[b])] for b in range(N)], dim=0)
                    Pb = mod_s0.apply_P_delta_update(Pb, sc, fm, zs, ps, sy, oms, eta_0=PlasticCTMFastPW64.ETA_0_DEFAULT)
        return {
            "probe_overall_33_40": round(probe_cur_acc[0] / max(1, probe_cur_acc[1]), 5),
            "probe_source_key_33_40": round(probe_src_acc[0] / max(1, probe_src_acc[1]), 5),
            "probe_protected_ctx1_33_40": round(probe_ctx1_acc[0] / max(1, probe_ctx1_acc[1]), 5),
        }

    ci07_forks = {br: _run_ci07_fork(br) for br in ("genuine", "withhold", "sham")}

    # 6. CI-08 Isolated Clock-Shift & Correspondence-Shift Suite + CI-10 Matched Return Comparison
    ci08_suite: Dict[str, Any] = {}
    shift_specs = [
        ("split0_G4", 0, False),
        ("split8_G4", 8, False),
        ("split24_G4", 24, False),
        ("split16_MATCH_ONLY", 16, True),
        ("split16_G4_ref", 16, False),
    ]
    diag_models = {
        "B8_PublicBayesFilter": ("det", B8PublicBayesFilter()),
        f"R0_Plain_GRU_W64_s{SEEDS[0]}": ("R0_Plain_GRU", None),
        f"R1_Addressable_Fixed_GRU_W64_s{SEEDS[0]}": ("R1_Addressable_Fixed_GRU", None),
        f"CMM_Ctrl_T4_W64_s{SEEDS[0]}": ("CMM_Ctrl_T4", None),
        f"PlasticCTM_FastP_T4_W64_s{SEEDS[0]}": ("PlasticCTM_FastP_T4", None),
    }
    for dname, (arch_n, _) in diag_models.items():
        if arch_n != "det":
            m_d, _ = _instantiate_neural_arm(arch_n, 64, SEEDS[0])
            m_d.load_state_dict(torch.load(CKPT_DIR / f"{arch_n}_W64_s{SEEDS[0]}.pt", map_location="cpu", weights_only=True))
            diag_models[dname] = (arch_n, m_d)

    for cond_name, sp_off, m_only in shift_specs:
        ws = build_worlds_for_split(pop, "DIAG_SHIFT_AUX", split_offset_override=sp_off, force_match_only=m_only)
        wb = pack_episode_tensors(ws)
        ci08_suite[cond_name] = {}
        for dname, (arch_n, m_obj) in diag_models.items():
            if arch_n == "det":
                prs = np.array([[r["probs"] for r in run_episode_strict(m_obj, evs)] for _, evs in ws], dtype=np.float32)
            else:
                prs = _eval_neural_probs_batched(arch_n, m_obj, wb)
            ci08_suite[cond_name][dname] = score_prob_arrays_full(prs, ws)["overall"]["tie_aware_acc"]

    # CI-10 Matched First-Encounter (SINGLE_SWITCH phase-1 adj_sw in 0..7, 8..15) vs Return-Encounter (RETURN phase-0 adj_ret in 0..7, 8..15)
    ci10_matched: Dict[str, Any] = {}
    for arm_lbl in ("B8_PublicBayesFilter", f"B6_OnlineReadout_W64_s{SEEDS[0]}", f"CMM_Ctrl_T4_W64_s{SEEDS[0]}", f"PlasticCTM_FastP_T4_W64_s{SEEDS[0]}"):
        prs = None
        if arm_lbl == "B8_PublicBayesFilter":
            prs = np.array([[r["probs"] for r in run_episode_strict(B8PublicBayesFilter(), evs)] for _, evs in confirm_worlds], dtype=np.float32)
        elif arm_lbl.startswith("B6_"):
            st0 = StaticClassifierArm(64, seed=SEEDS[0]); st0.model.load_state_dict(torch.load(CKPT_DIR / f"StaticClassifier_W64_s{SEEDS[0]}.pt", map_location="cpu", weights_only=True))
            b6a = B6OnlineReadoutArm(64, lr=b6_lr, l2=b6_l2, seed=SEEDS[0]); b6a.load_shared_static_weights(st0)
            prs = np.array([[r["probs"] for r in run_episode_strict(b6a, evs)] for _, evs in confirm_worlds], dtype=np.float32)
        else:
            prs = confirm_probs_cache[arm_lbl]

        first_0_7, first_8_15 = [0, 0], [0, 0]
        ret_0_7, ret_8_15 = [0, 0], [0, 0]
        for wi, (cfg_w, evs_w) in enumerate(confirm_worlds):
            ph = [int(e["truth"]["regime_phase"]) for e in evs_w]
            if cfg_w.family == "SINGLE_SWITCH":
                sw = next((t for t in range(1, 64) if ph[t] == 1), None)
                if sw is not None:
                    for off in range(16):
                        t = sw + off
                        if t < 64:
                            hit = int(int(np.argmax(prs[wi, t])) == int(evs_w[t]["truth"]["target_index"]))
                            b = first_0_7 if off < 8 else first_8_15
                            b[0] += hit; b[1] += 1
            elif cfg_w.family == "RETURN":
                sw1 = next((t for t in range(1, 64) if ph[t] == 1), None)
                ret = next((t for t in range(sw1 + 1, 64) if ph[t] == 0), None) if sw1 is not None else None
                if ret is not None:
                    for off in range(16):
                        t = ret + off
                        if t < 64:
                            hit = int(int(np.argmax(prs[wi, t])) == int(evs_w[t]["truth"]["target_index"]))
                            b = ret_0_7 if off < 8 else ret_8_15
                            b[0] += hit; b[1] += 1
        ci10_matched[arm_lbl] = {
            "first_encounter_0_7": round(first_0_7[0] / max(1, first_0_7[1]), 5),
            "return_encounter_0_7": round(ret_0_7[0] / max(1, ret_0_7[1]), 5),
            "first_encounter_8_15": round(first_8_15[0] / max(1, first_8_15[1]), 5),
            "return_encounter_8_15": round(ret_8_15[0] / max(1, ret_8_15[1]), 5),
        }

    wall_total = round(time.perf_counter() - t0, 3)
    cpu_total = round(process_cpu_seconds() - c0, 3)
    inc_rss = round(sample_process_tree_rss_mib()["total_rss_mib"] - base_rss, 2)

    out_g4 = {
        "include_w32": include_w32,
        "confirm_worlds": len(confirm_worlds),
        "confirm_events": len(confirm_worlds) * 64,
        "confirm_results": results,
        "eval_timings": eval_timings,
        "paired_contrasts_12clusters_by_seed": contrasts_by_seed,
        "causal_interventions": causal_atlas,
        "ci07_paired_forks": ci07_forks,
        "ci08_schedule_and_corr_shifts": ci08_suite,
        "ci10_matched_first_vs_return": ci10_matched,
        "p_anatomy_atlas": anatomy_atlas,
        "gate04_wall_seconds": wall_total,
        "gate04_cpu_seconds": cpu_total,
        "inc_rss_mib": inc_rss,
        "host_avail_end_mib": host_ram_status()["avail_mib"],
    }
    EVAL_DIR.mkdir(parents=True, exist_ok=True)
    (EVAL_DIR / "gate04_full.json").write_text(json.dumps(out_g4, indent=2), encoding="utf-8")
    print(f"[Gate04] COMPLETE in wall={wall_total}s cpu={cpu_total}s inc_rss={inc_rss} MiB.")
    for k, v in results.items():
        ov = v["overall"]
        d = v["diagnostics"]
        print(f"  {k:38s} tie={ov['tie_aware_acc']:.4f} fc={ov['forced_choice_acc']:.4f} cll={ov['clipped_logloss']:.4f} ctx1={d['ctx1_late_acc']:.4f} recov={d['recovery_7_of_8_rate']:.4f}")


# ---------------------------------------------------------------------------
# Strict Supervisor Orchestrator (No Double Counting CPU, Enforce 10,800 CPU-s)
# ---------------------------------------------------------------------------
def orchestrate(mode: str) -> None:
    t0_wall = time.perf_counter()
    c0_parent = process_cpu_seconds()
    configure_cpu_process(threads=2)

    exec_man = load_exec_manifest()
    w32_planned = bool(exec_man["width_scope_decision_prior_to_tune"]["secondary_w32_retained"])
    cum_worker_cpu = PRIOR_SPENT_CPU_S
    receipts = []

    def _run_child(args: List[str], label: str, child_json: Optional[Path] = None):
        nonlocal cum_worker_cpu
        ram = host_ram_status()
        assert ram["avail_mib"] >= MIN_AVAIL_RAM_MIB, f"RAM breach {ram['avail_mib']}"
        parent_now = process_cpu_seconds() - c0_parent
        assert (cum_worker_cpu + parent_now) < TOTAL_CPU_CAP_S, f"CPU cap reached before {label}"

        tw0 = time.perf_counter()
        env = os.environ.copy()
        env["CUDA_VISIBLE_DEVICES"] = "-1"
        env["OMP_NUM_THREADS"] = "2"
        env["MKL_NUM_THREADS"] = "2"
        p = subprocess.run([sys.executable, str(Path(__file__).resolve())] + args, env=env, timeout=int(MAX_PHASE_WALL_S))
        assert p.returncode == 0, f"Child {label} failed rc={p.returncode}"
        el_wall = round(time.perf_counter() - tw0, 3)

        c_cpu = None
        if child_json and child_json.exists():
            obj = json.loads(child_json.read_text(encoding="utf-8"))
            c_cpu = float(obj.get("cpu_seconds") or obj.get("gate04_cpu_seconds") or 0.0)
            cum_worker_cpu += c_cpu
        receipts.append({"step": label, "elapsed_wall_s": el_wall, "child_cpu_s": c_cpu, "cum_cpu_incl_prior_s": round(cum_worker_cpu + (process_cpu_seconds() - c0_parent), 3)})

    arches = [
        "StaticClassifier", "R0_Plain_GRU", "R1_Addressable_Fixed_GRU",
        "CTM_Base_T1", "CTM_Base_T4", "CMM_MDisabled_T4", "CMM_Ctrl_T4", "CMM_MatchedFixedP_T4", "PlasticCTM_FastP_T4",
    ]

    if mode in ("resume_tune_and_freeze",):
        # Resume strictly from the 34 completed DEV_TRAIN subprocess receipts (transient host RAM pause preserved cleanly)
        for f in sorted(EVAL_DIR.glob("train_*.json")):
            obj = json.loads(f.read_text(encoding="utf-8"))
            cum_worker_cpu += float(obj["cpu_seconds"])
            receipts.append({
                "step": f"Train_{obj['arch']}_W{obj['width']}_s{obj['seed']}",
                "elapsed_wall_s": obj["wall_seconds"],
                "child_cpu_s": obj["cpu_seconds"],
                "cum_cpu_incl_prior_s": round(cum_worker_cpu, 3),
            })
        receipts.append({
            "step": "Pause_Preserved_Host_RAM_Transient_681.52MiB",
            "elapsed_wall_s": 0.0,
            "child_cpu_s": 0.0,
            "note": "Paused safely by >=2048 MiB RAM guard after 34/34 TRAIN checkpoints completed; resumed when host avail RAM returned >=10,000 MiB.",
            "cum_cpu_incl_prior_s": round(cum_worker_cpu, 3),
        })
        include_w32_now = True
        _run_child(["--phase", "tune_all", "--include-w32"], "Gate03_Tune_All", EVAL_DIR / "gate03_tune.json")

        g3 = json.loads((EVAL_DIR / "gate03_tune.json").read_text(encoding="utf-8"))
        lines = []
        for f in sorted(EVAL_DIR.glob("train_*.json")):
            lines.append(json.dumps({"record_type": "train_checkpoint", **json.loads(f.read_text(encoding="utf-8"))}))
        lines.append(json.dumps({"record_type": "tune_selection_freeze", "include_w32": include_w32_now, "confirm_opened": False, **g3}))
        (EXP_0B_DIR / "PLASTICITY-SELECTION-LEDGER.jsonl").write_text("\n".join(lines) + "\n", encoding="utf-8")
        (EVAL_DIR / "supervisor_receipts_g01_03.json").write_text(json.dumps({
            "receipts": receipts,
            "include_w32": include_w32_now,
            "parent_cpu_s": round(process_cpu_seconds() - c0_parent, 3),
            "cum_cpu_s": round(cum_worker_cpu + (process_cpu_seconds() - c0_parent), 3),
        }, indent=2), encoding="utf-8")
        print(f"[Supervisor-Resume-TUNE] Frozen PLASTICITY-SELECTION-LEDGER.jsonl | W32={include_w32_now} | cum_cpu={cum_worker_cpu + (process_cpu_seconds() - c0_parent):.2f}s / {TOTAL_CPU_CAP_S}s")

    if mode in ("train_w64_and_tune", "full_all"):
        for arch in arches:
            for seed in SEEDS:
                _run_child(["--phase", "train_one", "--arch", arch, "--width", "64", "--seed", str(seed)], f"Train_{arch}_W64_s{seed}", EVAL_DIR / f"train_{arch}_W64_s{seed}.json")

        # Check remaining CPU objectively before W32 training (leaving >= 2000 CPU-s reserve for Tune + Confirm + CI + Anatomy!)
        include_w32_now = False
        if w32_planned:
            # Estimate W32 training cost conservatively at 0.70 * actual measured W64 training cost + 2000s Confirm/CI reserve
            actual_w64_tr = cum_worker_cpu - PRIOR_SPENT_CPU_S
            needed_w32_plus_tail = actual_w64_tr * 0.70 + 1800.0
            rem = TOTAL_CPU_CAP_S - (cum_worker_cpu + (process_cpu_seconds() - c0_parent))
            if needed_w32_plus_tail <= rem:
                include_w32_now = True
                for arch in arches:
                    if arch == "StaticClassifier":
                        continue
                    for seed in SEEDS:
                        _run_child(["--phase", "train_one", "--arch", arch, "--width", "32", "--seed", str(seed)], f"Train_{arch}_W32_s{seed}", EVAL_DIR / f"train_{arch}_W32_s{seed}.json")

        flag_w32 = ["--include-w32"] if include_w32_now else []
        _run_child(["--phase", "tune_all"] + flag_w32, "Gate03_Tune_All", EVAL_DIR / "gate03_tune.json")

        # Seal PLASTICITY-SELECTION-LEDGER.jsonl strictly BEFORE Gate 04 DEV_CONFIRM
        g3 = json.loads((EVAL_DIR / "gate03_tune.json").read_text(encoding="utf-8"))
        lines = []
        for f in sorted(EVAL_DIR.glob("train_*.json")):
            lines.append(json.dumps({"record_type": "train_checkpoint", **json.loads(f.read_text(encoding="utf-8"))}))
        lines.append(json.dumps({"record_type": "tune_selection_freeze", "include_w32": include_w32_now, "confirm_opened": False, **g3}))
        (EXP_0B_DIR / "PLASTICITY-SELECTION-LEDGER.jsonl").write_text("\n".join(lines) + "\n", encoding="utf-8")

        # Update partial resource ledger
        res_lines = [json.dumps(r) for r in receipts]
        (EVAL_DIR / "supervisor_receipts_g01_03.json").write_text(json.dumps({"receipts": receipts, "include_w32": include_w32_now, "parent_cpu_s": round(process_cpu_seconds() - c0_parent, 3), "cum_cpu_s": round(cum_worker_cpu + (process_cpu_seconds() - c0_parent), 3)}, indent=2), encoding="utf-8")
        print(f"[Supervisor-01-03] Frozen PLASTICITY-SELECTION-LEDGER.jsonl | W32={include_w32_now} | cum_cpu={cum_worker_cpu + (process_cpu_seconds() - c0_parent):.2f}s / {TOTAL_CPU_CAP_S}s")

    if mode in ("gate04_only", "full_all"):
        sup03 = json.loads((EVAL_DIR / "supervisor_receipts_g01_03.json").read_text(encoding="utf-8"))
        cum_worker_cpu = float(sup03["cum_cpu_s"]) + 305.0  # Honesty adjustment for aborted Gate 04 attempt (KeyError telemetry fix)
        inc_w32 = bool(sup03["include_w32"])
        flag_w32 = ["--include-w32"] if inc_w32 else []
        receipts.append({"step": "Gate04_Aborted_Attempt_TelemetryKeyError", "elapsed_wall_s": 305.0, "child_cpu_s": 305.0, "cum_cpu_incl_prior_s": round(cum_worker_cpu, 3)})
        _run_child(["--phase", "gate04_confirm"] + flag_w32, "Gate04_Confirm_CI_Anatomy", EVAL_DIR / "gate04_full.json")

        parent_g4 = process_cpu_seconds() - c0_parent
        all_receipts = sup03["receipts"] + receipts
        total_cum_cpu = round(cum_worker_cpu + parent_g4, 3)

        # Write FULL-LIFECYCLE-RESOURCE-LEDGER.jsonl
        ledger_out = [
            json.dumps({"phase": "Pilot_TRAIN_Only", "cpu_s": 119.875, "wall_s": 94.348}),
            json.dumps({"phase": "Gate00_Parity_And_Timing", "cpu_s": 18.219, "wall_s": 14.308}),
        ] + [json.dumps(x) for x in all_receipts] + [
            json.dumps({
                "phase": "CAMPAIGN_TOTAL_NO_DOUBLE_COUNT",
                "total_cumulative_cpu_s": total_cum_cpu,
                "allocation_cap_cpu_s": TOTAL_CPU_CAP_S,
                "remaining_unused_cpu_s": round(TOTAL_CPU_CAP_S - total_cum_cpu, 3),
                "gate04_supervisor_elapsed_wall_s": round(time.perf_counter() - t0_wall, 3),
                "host_avail_end_mib": host_ram_status()["avail_mib"],
            })
        ]
        (EXP_0B_DIR / "FULL-LIFECYCLE-RESOURCE-LEDGER.jsonl").write_text("\n".join(ledger_out) + "\n", encoding="utf-8")
        print(f"[Supervisor-Gate04] FULL STAGE 0B.1 COMPLETE! Total cumulative CPU={total_cum_cpu:.2f}s / {TOTAL_CPU_CAP_S}s")


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--phase", required=True)
    p.add_argument("--arch", default="")
    p.add_argument("--width", type=int, default=64)
    p.add_argument("--seed", type=int, default=20261204)
    p.add_argument("--include-w32", action="store_true")
    args = p.parse_args()

    configure_cpu_process(threads=2)
    if args.phase in ("train_w64_and_tune", "resume_tune_and_freeze", "gate04_only", "full_all"):
        orchestrate(args.phase)
    elif args.phase == "train_one":
        phase_train_one(args.arch, args.width, args.seed)
    elif args.phase == "tune_all":
        phase_tune_all(args.include_w32)
    elif args.phase == "gate04_confirm":
        phase_gate04_confirm(args.include_w32)
    else:
        raise ValueError(args.phase)


if __name__ == "__main__":
    main()
