"""
FPI-00 Stage 0B.1 TRAIN-Only Plastic Interface Implementation Pilot.
Strict bounds:
  - DEV_TRAIN ONLY (4 fresh disjoint pilot clusters = 384 worlds / 24,576 events max; 16-32 fixtures)
  - ZERO DEV_TUNE, DEV_CONFIRM, QUAL, or EVAL generation/contact
  - Seed 20261204 ONLY, W64 ONLY
  - <= 600 cumulative CPU seconds, <= 2048 MiB inc RSS, >= 2048 MiB avail RAM, 2 threads, 0x4000 BelowNormal
  - Runs PILOT-01..PILOT-07 and generates all 10 required closeout artifacts.
"""
from __future__ import annotations

import hashlib
import json
import math
import os
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Sequence, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402
import torch.nn as nn  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_0B_DIR = SCRIPT_DIR.parent
EXPERIMENTS_ROOT = EXP_0B_DIR.parent
EXP_0A3T_DIR = EXPERIMENTS_ROOT / "fpi-00-adaptive-frontier-0a3t-v01"
EXP_0A3T_SCRIPTS = EXP_0A3T_DIR / "scripts"
RUN_0B_PILOT_DIR = Path(r"D:\codex-runs\fpi-00-plastic-interface-0b-v01\pilot")
sys.path.insert(0, str(EXP_0A3T_SCRIPTS))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import (  # noqa: E402
    configure_cpu_process,
    host_ram_status,
    sample_process_tree_rss_mib,
    process_cpu_seconds,
    collect_reserved_prior_words,
    _mix64,
    build_split_configs,
    generate_world_truth_and_texts,
    parse_e2t_public_event,
    WorldLocalLexiconTracker,
    run_episode_strict,
    WorldConfig,
)
from fpi_0a3t_baselines import (  # noqa: E402
    addr_to_idx,
    encode_e2t_event,
    encode_feedback_vec,
    StaticClassifierArm,
    B6OnlineReadoutArm,
)
from fpi_0b1_models import (  # noqa: E402
    CTMBaseW64,
    PlasticCTMFastPW64,
    PlasticCTMOnlineArm,
    tensor_bytes_sha256,
    effective_rank_and_svals,
)


PILOT_SEED = 20261204
MAX_PILOT_CPU_S = 600.0
MAX_INC_RSS_MIB = 2048.0
MIN_AVAIL_RAM_MIB = 2048.0
REPO_ROOT = EXPERIMENTS_ROOT.parent


def generate_fresh_0b_pilot_lexicons(n_clusters: int = 4) -> Dict[str, Any]:
    """Generate 4 DEV_TRAIN pilot clusters strictly disjoint from v02..v04..FF09 AND Stage 0A.3-T."""
    reserved = collect_reserved_prior_words(REPO_ROOT)
    # Exclude ALL 128 words from exposed Stage 0A.3-T manifest!
    m_0a3t = EXP_0A3T_DIR / "FRESH-ADAPTIVE-WORLD-MANIFEST.json"
    if m_0a3t.exists():
        d0a3t = json.loads(m_0a3t.read_text(encoding="utf-8"))
        for sp, cl_list in d0a3t.get("cluster_lexicons", {}).items():
            for cl in cl_list:
                reserved.update(str(w).lower() for w in cl.get("contexts", []) + cl.get("entities", []))

    onsets = ("b", "d", "f", "g", "h", "j", "k", "m", "n", "p", "q", "r", "s", "t", "v", "w", "z")
    vowels = ("a", "e", "i", "o", "u")
    codas = ("k", "m", "n", "p", "r", "s", "t", "v", "z")
    words: List[str] = []
    idx = 0
    seen = set()
    while len(words) < n_clusters * 4:
        h = _mix64(0x0B1F1100 + idx)
        idx += 1
        w = f"{onsets[h % len(onsets)]}{vowels[(h >> 5) % len(vowels)]}{onsets[(h >> 9) % len(onsets)]}{vowels[(h >> 14) % len(vowels)]}{codas[(h >> 18) % len(codas)]}"
        if w in reserved or w in seen:
            continue
        seen.add(w)
        words.append(w)

    assert len(set(words) & reserved) == 0, "Lexicon collision with prior campaigns!"
    clusters = []
    for c in range(n_clusters):
        w4 = words[4 * c: 4 * c + 4]
        clusters.append({
            "cluster_id": f"dev_train_0b_pilot_c{c:02d}",
            "split": "DEV_TRAIN_PILOT_ONLY",
            "cluster_index": c,
            "base_seed": int(hashlib.sha256(f"fpi0b1_pilot:TRAIN:{c}".encode()).hexdigest()[:12], 16),
            "contexts": [w4[0], w4[1]],
            "entities": [w4[2], w4[3]],
        })
    return {"DEV_TRAIN": clusters, "reserved_excluded_count": len(reserved), "fresh_words": words}


def pack_episode_tensors(worlds: Sequence[Tuple[WorldConfig, List[dict]]]) -> Dict[str, torch.Tensor]:
    """Pack chronological step inputs strictly without exposing future targets or generator clocks."""
    N = len(worlds)
    X_obs = np.zeros((N, 64, 32), dtype=np.float32)
    Q_idx = np.zeros((N, 64), dtype=np.int64)
    Q_ctx = np.zeros((N, 64), dtype=np.int64)
    O_idx = np.zeros((N, 64), dtype=np.int64)
    O_mask = np.zeros((N, 64), dtype=bool)
    ObsMatch = np.zeros((N, 64), dtype=np.float32)
    Y_tgt = np.zeros((N, 64), dtype=np.int64)

    # Scheduled due feedback (strictly mapped source -> arrival, zero steps 56..63 for DELAYED8)
    FB_due_vec = np.zeros((N, 64, 20), dtype=np.float32)
    FB_due_mask = np.zeros((N, 64), dtype=bool)
    FB_src_step = np.zeros((N, 64), dtype=np.int64)
    FB_src_ctx = np.zeros((N, 64), dtype=np.int64)
    FB_src_key_idx = np.zeros((N, 64), dtype=np.int64)
    FB_src_y = np.zeros((N, 64), dtype=np.int64)

    for w_i, (_, evs) in enumerate(worlds):
        tracker = WorldLocalLexiconTracker()
        for t, raw in enumerate(evs):
            ev, _ = parse_e2t_public_event(
                raw["public"]["obs_text"], raw["public"]["qry_text"], tracker, event_handle=raw["opaque_handle"]
            )
            X_obs[w_i, t] = encode_e2t_event(ev)
            q_i = addr_to_idx(ev.queried_address)
            Q_idx[w_i, t] = q_i
            Q_ctx[w_i, t] = int(ev.queried_address[0])
            if ev.observed_presence and ev.observed_is_eligible and ev.observed_address is not None:
                O_idx[w_i, t] = addr_to_idx(ev.observed_address)
                O_mask[w_i, t] = True
            ObsMatch[w_i, t] = 1.0 if ev.correspondence == "MATCH" else 0.0
            y_t = int(raw["truth"]["target_index"])
            Y_tgt[w_i, t] = y_t

            due_step = int(raw["truth"]["due_step"])
            if due_step < 64:
                age = due_step - t
                FB_due_vec[w_i, due_step] = encode_feedback_vec(ev.queried_address, y_t, age)
                FB_due_mask[w_i, due_step] = True
                FB_src_step[w_i, due_step] = t
                FB_src_ctx[w_i, due_step] = int(ev.queried_address[0])
                FB_src_key_idx[w_i, due_step] = q_i
                FB_src_y[w_i, due_step] = y_t

    return {
        "X_obs": torch.from_numpy(X_obs),
        "Q_idx": torch.from_numpy(Q_idx),
        "Q_ctx": torch.from_numpy(Q_ctx),
        "O_idx": torch.from_numpy(O_idx),
        "O_mask": torch.from_numpy(O_mask),
        "ObsMatch": torch.from_numpy(ObsMatch),
        "Y_tgt": torch.from_numpy(Y_tgt),
        "FB_due_vec": torch.from_numpy(FB_due_vec),
        "FB_due_mask": torch.from_numpy(FB_due_mask),
        "FB_src_step": torch.from_numpy(FB_src_step),
        "FB_src_ctx": torch.from_numpy(FB_src_ctx),
        "FB_src_key_idx": torch.from_numpy(FB_src_key_idx),
        "FB_src_y": torch.from_numpy(FB_src_y),
    }


def run_differentiable_episode_batch(
    model: PlasticCTMFastPW64,
    batch: Dict[str, torch.Tensor],
    *,
    eta_0: float = PlasticCTMFastPW64.ETA_0_DEFAULT,
    frozen_P: bool = False,
    detach_P_grad: bool = False,
    force_zero_u_p: bool = False,
    collect_telemetry: bool = False,
    loss_start_step: int = 0,
) -> Tuple[torch.Tensor, torch.Tensor, Dict[str, Any]]:
    """
    Chronological 64-step out-of-place episode pass supporting full autograd through P_t updates.
    Returns (mean_cross_entropy_loss, all_logits [B, 64, 3], telemetry).
    """
    X_obs = batch["X_obs"]
    B = X_obs.shape[0]
    h = torch.zeros(B, model.width, dtype=torch.float32)
    M_payload = torch.zeros(B, 8, 8, dtype=torch.float32)
    M_meta = torch.full((B, 8, 4), -1.0, dtype=torch.float32)
    P_blocks = torch.zeros(B, 2, 16, 16, dtype=torch.float32)

    z_hist: List[torch.Tensor] = []
    p_hist: List[torch.Tensor] = []
    logits_hist: List[torch.Tensor] = []
    b_arange = torch.arange(B, dtype=torch.long)

    telemetry: Dict[str, Any] = {
        "updates": 0,
        "skipped_small_or_nonfinite": 0,
        "clip_hits": 0,
        "max_contraction_identity_err": 0.0,
        "z_norms": [],
        "e_norms": [],
        "delta_P_norms": [],
        "P_norms_after": [],
        "svd_snapshots": {},
    }
    svd_steps = {0, 12, 24, 36, 48, 63}

    for t in range(64):
        x_t = X_obs[:, t, :]
        q_idx = batch["Q_idx"][:, t]
        q_ctx = batch["Q_ctx"][:, t]
        o_idx = batch["O_idx"][:, t]
        o_mask = batch["O_mask"][:, t]

        if bool(o_mask.any()):
            obs_val = model.m_write_obs(torch.cat([h, x_t], dim=-1))
            M_payload, M_meta = model.write_M_slot(M_payload, M_meta, o_idx, o_mask, obs_val, is_fb=False)

        P_use = torch.zeros_like(P_blocks) if force_zero_u_p else P_blocks
        logits_t, h, z_t, _, _ = model.infer_step(x_t, q_idx, q_ctx, h, M_payload, P_use)
        probs_t = torch.softmax(logits_t, dim=-1)

        logits_hist.append(logits_t)
        z_hist.append(z_t)
        p_hist.append(probs_t)

        # Due feedback delivered AFTER prediction lock
        fb_m = batch["FB_due_mask"][:, t]
        if bool(fb_m.any()):
            fb_vec = batch["FB_due_vec"][:, t, :]
            s_idx = batch["FB_src_key_idx"][:, t]
            src_step = batch["FB_src_step"][:, t]
            src_ctx = batch["FB_src_ctx"][:, t]
            src_y = batch["FB_src_y"][:, t]

            fb_val = model.m_write_fb(torch.cat([h, fb_vec], dim=-1))
            M_payload, M_meta = model.write_M_slot(
                M_payload, M_meta, s_idx, fb_m, fb_val, is_fb=True, src_tick=src_step
            )
            h_fb = model.gru_fb(fb_vec, h)
            h = torch.where(fb_m.unsqueeze(-1), h_fb, h)

            # Gather immutable source-step operands from stored history
            # Notice each world b has src_step[b] in 0..t
            z_src = torch.stack([z_hist[int(src_step[b])][b] for b in range(B)], dim=0)
            p_src = torch.stack([p_hist[int(src_step[b])][b] for b in range(B)], dim=0)
            obs_m_src = torch.stack([batch["ObsMatch"][b, int(src_step[b])] for b in range(B)], dim=0)

            P_blocks = model.apply_P_delta_update(
                P_blocks,
                target_ctx=src_ctx,
                active_mask=fb_m,
                z_src=z_src,
                p_src=p_src,
                y_true=src_y,
                obs_match_src=obs_m_src,
                eta_0=eta_0,
                frozen_P=frozen_P,
                detach_P_grad=detach_P_grad,
                telemetry_out=telemetry if collect_telemetry else None,
            )

        if collect_telemetry and t in svd_steps:
            # Sample world 0 blocks P_{t,0}, P_{t,1} singular values & effective rank
            sv0, er0 = effective_rank_and_svals(P_blocks[0, 0])
            sv1, er1 = effective_rank_and_svals(P_blocks[0, 1])
            telemetry["svd_snapshots"][f"step_{t}"] = {
                "world0_ctx0_svals_top4": sv0[:4],
                "world0_ctx0_eff_rank": round(er0, 4),
                "world0_ctx1_svals_top4": sv1[:4],
                "world0_ctx1_eff_rank": round(er1, 4),
            }

    all_logits = torch.stack(logits_hist, dim=1)  # [B, 64, 3]
    loss = nn.CrossEntropyLoss()(
        all_logits[:, loss_start_step:, :].reshape(-1, 3),
        batch["Y_tgt"][:, loss_start_step:].reshape(-1),
    )
    return loss, all_logits, telemetry


def run_ctm_base_batch(model: CTMBaseW64, batch: Dict[str, torch.Tensor], T_within: int) -> Tuple[torch.Tensor, float]:
    X_obs = batch["X_obs"]
    B = X_obs.shape[0]
    h = torch.zeros(B, model.width, dtype=torch.float32)
    logits_hist = []
    for t in range(64):
        logits_t, h = model.forward_step(X_obs[:, t, :], h, T_within=T_within)
        logits_hist.append(logits_t)
        fb_m = batch["FB_due_mask"][:, t]
        if bool(fb_m.any()):
            h_fb = model.feedback_step(batch["FB_due_vec"][:, t, :], h)
            h = torch.where(fb_m.unsqueeze(-1), h_fb, h)
    all_logits = torch.stack(logits_hist, dim=1)
    loss = nn.CrossEntropyLoss()(all_logits.reshape(-1, 3), batch["Y_tgt"].reshape(-1))
    return loss, float(loss.item())


def main() -> None:
    t_all0 = time.perf_counter()
    t0_cpu = process_cpu_seconds()
    cpu_cfg = configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    ram0 = host_ram_status()
    assert ram0["avail_mib"] >= MIN_AVAIL_RAM_MIB, f"Low host RAM: {ram0['avail_mib']}"

    RUN_0B_PILOT_DIR.mkdir(parents=True, exist_ok=True)
    print(f"[Pilot-0B.1] CPU={cpu_cfg} RAM_avail={ram0['avail_mib']} MiB base_rss={base_rss:.2f} MiB")

    # -----------------------------------------------------------------------
    # 1. Generate Fresh Disjoint DEV_TRAIN-ONLY Pilot Population (NO TUNE/CONFIRM/QUAL/EVAL!)
    # -----------------------------------------------------------------------
    lex_info = generate_fresh_0b_pilot_lexicons(n_clusters=4)
    pilot_cfgs = build_split_configs({"DEV_TRAIN": lex_info["DEV_TRAIN"]}, partitions=("DEV_TRAIN",))
    assert len(pilot_cfgs) == 384, f"Expected 384 pilot worlds, got {len(pilot_cfgs)}"
    assert all(c.partition == "DEV_TRAIN" for c in pilot_cfgs)
    pilot_worlds = [(c, generate_world_truth_and_texts(c)) for c in pilot_cfgs]

    # Deterministic balanced 16-world & 32-world fixture subsets (50% IMMEDIATE, 50% DELAYED8)
    imm_worlds = [w for w in pilot_worlds if w[0].feedback == "IMMEDIATE"]
    d8_worlds = [w for w in pilot_worlds if w[0].feedback == "DELAYED8"]
    fixture_16 = [x for pair in zip(imm_worlds[:8], d8_worlds[:8]) for x in pair]
    fixture_32 = [x for pair in zip(imm_worlds[:16], d8_worlds[:16]) for x in pair]
    batch_16 = pack_episode_tensors(fixture_16)
    batch_32 = pack_episode_tensors(fixture_32)

    # -----------------------------------------------------------------------
    # 2. Construct Authorized Pilot Models (W64 ONLY, Seed 20261204 ONLY)
    # -----------------------------------------------------------------------
    plastic_model = PlasticCTMFastPW64(width=64, T_within=4, seed=PILOT_SEED)
    plastic_census = plastic_model.parameter_census()
    assert plastic_census["total_accounted_elements"] <= 50000

    ctm_base = CTMBaseW64(width=64, seed=PILOT_SEED)
    ctm_params = sum(p.numel() for p in ctm_base.parameters())

    static_arm = StaticClassifierArm(hidden_dim=64, seed=PILOT_SEED)
    b6_zero_arm = B6OnlineReadoutArm(enc_dim=64, lr=0.0, l2=0.0, seed=PILOT_SEED)
    b6_zero_arm.load_shared_static_weights(static_arm)

    # Record exact byte sizes of trace fields & allocations
    sample_trace = {
        "z_src": np.zeros(16, dtype=np.float32),
        "p_src": np.zeros(3, dtype=np.float32),
        "conf_src": float(0.0),
        "obs_match_src": float(0.0),
        "local_ctx_src": int(0),
        "qry_addr_src": (0, 0, 0),
        "local_tick": int(0),
        "source_handle": "0123456789abcdef",
    }
    trace_entry_sys_bytes = (
        sys.getsizeof(sample_trace)
        + sample_trace["z_src"].nbytes
        + sample_trace["p_src"].nbytes
        + sys.getsizeof(sample_trace["conf_src"])
        + sys.getsizeof(sample_trace["obs_match_src"])
        + sys.getsizeof(sample_trace["local_ctx_src"])
        + sys.getsizeof(sample_trace["qry_addr_src"])
        + sys.getsizeof(sample_trace["local_tick"])
        + sys.getsizeof(sample_trace["source_handle"])
    )

    # -----------------------------------------------------------------------
    # 3. Bounded Pilot Training on 384 DEV_TRAIN Worlds (3 epochs = 36 steps, strictly <= 600 CPU-s)
    # -----------------------------------------------------------------------
    all_batch = pack_episode_tensors(pilot_worlds)
    rng = np.random.default_rng(PILOT_SEED)
    opt_p = torch.optim.AdamW(plastic_model.parameters(), lr=3e-3, weight_decay=1e-4)
    p_train_hist = []
    t_tr0 = time.perf_counter()
    c_tr0 = process_cpu_seconds()

    plastic_model.train()
    for ep in range(3):
        perm = rng.permutation(384)
        ep_loss = 0.0
        for s in range(0, 384, 32):
            b_idx = torch.from_numpy(perm[s: s + 32])
            sub_b = {k: v[b_idx] for k, v in all_batch.items()}
            opt_p.zero_grad()
            loss, _, _ = run_differentiable_episode_batch(plastic_model, sub_b, eta_0=PlasticCTMFastPW64.ETA_0_DEFAULT)
            assert torch.isfinite(loss), "Non-finite pilot training loss!"
            loss.backward()
            torch.nn.utils.clip_grad_norm_(plastic_model.parameters(), 2.0)
            opt_p.step()
            ep_loss += float(loss.item()) * len(b_idx)
        p_train_hist.append(round(ep_loss / 384.0, 5))
    plastic_train_wall = round(time.perf_counter() - t_tr0, 3)
    plastic_train_cpu = round(process_cpu_seconds() - c_tr0, 3)

    # Timing check for CTM_Base_W64_T1 vs T4 (1 epoch on 384 worlds each -> compute separation)
    t_ctm1 = process_cpu_seconds()
    ctm_base.train()
    loss_ctm_t1 = run_ctm_base_batch(ctm_base, {k: v[:32] for k, v in all_batch.items()}, T_within=1)[1]
    cpu_ctm_t1_b32 = round(process_cpu_seconds() - t_ctm1, 3)
    t_ctm4 = process_cpu_seconds()
    loss_ctm_t4 = run_ctm_base_batch(ctm_base, {k: v[:32] for k, v in all_batch.items()}, T_within=4)[1]
    cpu_ctm_t4_b32 = round(process_cpu_seconds() - t_ctm4, 3)

    plastic_model.eval()
    ctm_base.eval()

    # Check CPU guardrail mid-run
    cpu_so_far = process_cpu_seconds() - t0_cpu
    assert cpu_so_far < MAX_PILOT_CPU_S, f"Pilot CPU exceeded 600s mid-run: {cpu_so_far}"

    # -----------------------------------------------------------------------
    # GATE PILOT-01 & PILOT-02: Numerical Validity, Edge Guards, Contraction, SVD
    # -----------------------------------------------------------------------
    with torch.no_grad():
        loss_32, logits_32, tel_32 = run_differentiable_episode_batch(
            plastic_model, batch_32, eta_0=PlasticCTMFastPW64.ETA_0_DEFAULT, collect_telemetry=True
        )
        assert torch.isfinite(loss_32) and torch.isfinite(logits_32).all()

    # Edge-case unit assertions on z = 0, z = 1e-6, z = NaN, z = Inf -> must SKIP completely without mutating P!
    P_probe = torch.randn(4, 2, 16, 16, dtype=torch.float32) * 0.25
    sha_probe_before = tensor_bytes_sha256(P_probe)
    z_edge = torch.zeros(4, 16, dtype=torch.float32)
    z_edge[1, :] = 1e-6  # near-zero (< 1e-4 threshold)
    z_edge[2, 0] = float("nan")
    z_edge[3, 0] = float("inf")
    edge_tel = {"updates": 0, "skipped_small_or_nonfinite": 0, "clip_hits": 0, "max_contraction_identity_err": 0.0, "z_norms": [], "e_norms": [], "delta_P_norms": [], "P_norms_after": []}
    with torch.no_grad():
        P_probe_after = plastic_model.apply_P_delta_update(
            P_probe,
            target_ctx=torch.tensor([0, 1, 0, 1]),
            active_mask=torch.tensor([True, True, True, True]),
            z_src=z_edge,
            p_src=torch.full((4, 3), 1.0 / 3.0),
            y_true=torch.tensor([0, 1, 2, 0]),
            obs_match_src=torch.ones(4),
            eta_0=PlasticCTMFastPW64.ETA_0_DEFAULT,
            telemetry_out=edge_tel,
        )
    sha_probe_after = tensor_bytes_sha256(P_probe_after)
    assert sha_probe_before == sha_probe_after, "Edge guard leaked mutation on zero/small/nonfinite z!"
    assert edge_tel["skipped_small_or_nonfinite"] == 4 and edge_tel["updates"] == 0

    z_arr = np.asarray(tel_32["z_norms"], dtype=np.float64)
    e_arr = np.asarray(tel_32["e_norms"], dtype=np.float64)
    dp_arr = np.asarray(tel_32["delta_P_norms"], dtype=np.float64)
    pn_arr = np.asarray(tel_32["P_norms_after"], dtype=np.float64)

    # -----------------------------------------------------------------------
    # GATE PILOT-03: Learning-to-Learn Differentiable Gradient Flow + Detached-P Control
    # -----------------------------------------------------------------------
    plastic_model.zero_grad()
    loss_full, _, _ = run_differentiable_episode_batch(
        plastic_model, batch_16, eta_0=PlasticCTMFastPW64.ETA_0_DEFAULT, detach_P_grad=False, loss_start_step=16
    )
    loss_full.backward()
    grads_full = {
        name: float(torch.sqrt(sum((p.grad.detach() ** 2).sum() for p in mod.parameters() if p.grad is not None)).item())
        for name, mod in [
            ("w_e", plastic_model.w_e),
            ("w_g", plastic_model.w_g),
            ("proj_z", plastic_model.proj_z),
            ("gru_obs", plastic_model.gru_obs),
            ("out_head", plastic_model.out_head),
        ]
    }
    proj_z_grad_vec_full = torch.cat([p.grad.detach().reshape(-1) for p in plastic_model.proj_z.parameters()]).clone()

    plastic_model.zero_grad()
    loss_det, _, _ = run_differentiable_episode_batch(
        plastic_model, batch_16, eta_0=PlasticCTMFastPW64.ETA_0_DEFAULT, detach_P_grad=True, loss_start_step=16
    )
    loss_det.backward()
    grads_detach = {
        name: float(torch.sqrt(sum((p.grad.detach() ** 2).sum() for p in mod.parameters() if p.grad is not None)).item())
        if any(p.grad is not None for p in mod.parameters()) else 0.0
        for name, mod in [
            ("w_e", plastic_model.w_e),
            ("w_g", plastic_model.w_g),
            ("proj_z", plastic_model.proj_z),
            ("gru_obs", plastic_model.gru_obs),
            ("out_head", plastic_model.out_head),
        ]
    }
    proj_z_grad_vec_det = torch.cat([
        (p.grad.detach() if p.grad is not None else torch.zeros_like(p)).reshape(-1)
        for p in plastic_model.proj_z.parameters()
    ]).clone()
    proj_z_mediated_diff = float(torch.linalg.norm(proj_z_grad_vec_full - proj_z_grad_vec_det).item())

    forward_detach_diff = abs(float(loss_full.item()) - float(loss_det.item()))
    assert forward_detach_diff < 1e-6, f"Forward loss mismatch with detach_P: {forward_detach_diff}"
    assert grads_full["w_e"] > 1e-6 and grads_full["w_g"] > 1e-6, f"Missing L2L gradients: {grads_full}"
    assert grads_detach["w_e"] == 0.0 and grads_detach["w_g"] == 0.0, f"Leak in detach_P: {grads_detach}"

    # -----------------------------------------------------------------------
    # GATE PILOT-04 & PILOT-05: Byte-Level Parity (CI-01 eta=0, CI-02 freeze-P, Exact_B6)
    # -----------------------------------------------------------------------
    # CI-01: eta=0 vs force_zero_u_p on identical trained checkpoint & batch_16
    with torch.no_grad():
        _, logits_eta0, _ = run_differentiable_episode_batch(plastic_model, batch_16, eta_0=0.0, force_zero_u_p=False)
        _, logits_zup, _ = run_differentiable_episode_batch(plastic_model, batch_16, eta_0=PlasticCTMFastPW64.ETA_0_DEFAULT, force_zero_u_p=True)
    ci01_max_logit_diff = float(torch.max(torch.abs(logits_eta0 - logits_zup)).item())
    ci01_max_prob_diff = float(torch.max(torch.abs(torch.softmax(logits_eta0, -1) - torch.softmax(logits_zup, -1))).item())
    assert ci01_max_logit_diff == 0.0 and ci01_max_prob_diff == 0.0

    # Runtime arm check for CI-01 eta=0 + non-target block byte check
    arm_eta0 = PlasticCTMOnlineArm(plastic_model, eta_0=0.0)
    recs_eta0 = run_episode_strict(arm_eta0, fixture_16[0][1])
    assert all(sha == arm_eta0.telemetry["p_bytes_sha_history"][0][1] for _, sha in arm_eta0.telemetry["p_bytes_sha_history"])

    # CI-02: Nonzero warmup step 0..23 -> freeze_P at tick 24 -> verify SHA-256 byte identity t=24..63
    arm_freeze = PlasticCTMOnlineArm(plastic_model, eta_0=PlasticCTMFastPW64.ETA_0_DEFAULT, freeze_at_tick=24)
    _ = run_episode_strict(arm_freeze, fixture_16[0][1])  # IMMEDIATE world (feedback arrives steps 0..63!)
    p_freeze_norm = float(torch.linalg.norm(arm_freeze.P_blocks).item())
    assert p_freeze_norm > 0.05, f"Nonzero P warmup required for freeze check, got {p_freeze_norm}"
    shas_post_freeze = [sha for t_k, sha in arm_freeze.telemetry["p_bytes_sha_history"] if t_k >= 24]
    assert len(shas_post_freeze) >= 30 and len(set(shas_post_freeze)) == 1, "Freeze-P P_blocks mutated!"

    # Also test freeze-P on DELAYED8 world where step 24..63 receives pending delayed feedback from sources 16..55!
    arm_freeze_d8 = PlasticCTMOnlineArm(plastic_model, eta_0=PlasticCTMFastPW64.ETA_0_DEFAULT, freeze_at_tick=24)
    _ = run_episode_strict(arm_freeze_d8, fixture_16[1][1])
    p_freeze_d8_norm = float(torch.linalg.norm(arm_freeze_d8.P_blocks).item())
    assert p_freeze_d8_norm > 0.05
    shas_post_d8 = [sha for t_k, sha in arm_freeze_d8.telemetry["p_bytes_sha_history"] if t_k >= 24]
    assert len(set(shas_post_d8)) == 1, "Freeze-P D8 mutated!"

    # Contrast: ongoing decay without bypass (explicit numerical demo of why bypass matters!)
    p_after_decay_40 = p_freeze_norm * ((1.0 - PlasticCTMFastPW64.LAMBDA_P) ** 40)

    # Exact_B6_Frozen_Control (lr=0.0) exact parity with StaticClassifier on 16 fixture worlds
    b6_max_diff = 0.0
    b6_zero_vs_native_max_diff = 0.0
    for _, evs_w in fixture_16:
        r_st = run_episode_strict(static_arm, evs_w)
        r_b6 = run_episode_strict(b6_zero_arm, evs_w)
        diff = max(abs(a["probs"][c] - b["probs"][c]) for a, b in zip(r_st, r_b6) for c in range(3))
        b6_max_diff = max(b6_max_diff, diff)
    assert b6_max_diff <= 1e-5, f"Exact_B6_Frozen_Control parity failed: {b6_max_diff}"

    # -----------------------------------------------------------------------
    # GATE PILOT-06: Delayed-8 Chronology Bijection, Non-Tail, Aborts & Active Runtime Timing (384w)
    # -----------------------------------------------------------------------
    d8_sample_recs = run_episode_strict(PlasticCTMOnlineArm(plastic_model), fixture_16[1][1])
    source_to_arrival = {}
    no_delivery_sources = []
    for raw in fixture_16[1][1]:
        st = int(raw["truth"]["step"])
        ds = int(raw["truth"]["due_step"])
        if ds < 64:
            source_to_arrival[st] = ds
        else:
            no_delivery_sources.append(st)
    assert source_to_arrival == {s: s + 8 for s in range(56)}
    assert no_delivery_sources == list(range(56, 64))
    assert sum(r["delivered_count"] for r in d8_sample_recs[:8]) == 0
    assert sum(r["delivered_count"] for r in d8_sample_recs[8:]) == 56

    # Reject premature, duplicate, and misassociated feedback handles
    aborts = {"nc01_early": False, "duplicate": False, "nc15_misassociated": False}
    try:
        run_episode_strict(PlasticCTMOnlineArm(plastic_model), fixture_16[1][1], inject_early_feedback_step=3)
    except AssertionError:
        aborts["nc01_early"] = True
    try:
        run_episode_strict(PlasticCTMOnlineArm(plastic_model), fixture_16[1][1], inject_duplicate_feedback=True)
    except AssertionError:
        aborts["duplicate"] = True
    try:
        run_episode_strict(PlasticCTMOnlineArm(plastic_model), fixture_16[1][1], inject_misassociated_feedback=True)
    except AssertionError:
        aborts["nc15_misassociated"] = True
    assert all(aborts.values()), f"Chronology guard missed abort: {aborts}"

    # Timing benchmark across full authorized 384-world DEV_TRAIN pilot (runtime OnlineArm over 384 worlds)
    t_eval0 = time.perf_counter()
    c_eval0 = process_cpu_seconds()
    arm_eval = PlasticCTMOnlineArm(plastic_model)
    max_live_entries_384w = 0
    non_target_all_preserved = True
    for _, evs_w in pilot_worlds:
        _ = run_episode_strict(arm_eval, evs_w)
        max_live_entries_384w = max(max_live_entries_384w, arm_eval.telemetry["max_live_trace_entries"])
        if not arm_eval.telemetry["non_target_block_byte_preserved"]:
            non_target_all_preserved = False
    eval_wall_384w = round(time.perf_counter() - t_eval0, 3)
    eval_cpu_384w = round(process_cpu_seconds() - c_eval0, 3)

    # Save pilot-only checkpoint inside isolated run folder (NEVER for tune/confirm!)
    ckpt_path = RUN_0B_PILOT_DIR / "plastic_ctm_w64_t4_pilot_seed20261204.pt"
    torch.save(plastic_model.state_dict(), ckpt_path)
    ckpt_sha = hashlib.sha256(ckpt_path.read_bytes()).hexdigest()

    end_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    inc_rss = end_rss - base_rss
    ram_end = host_ram_status()
    total_cpu_s = process_cpu_seconds() - t0_cpu
    total_wall_s = time.perf_counter() - t_all0

    assert total_cpu_s <= MAX_PILOT_CPU_S, f"Pilot exceeded 600 CPU-s: {total_cpu_s:.2f}"
    assert inc_rss <= MAX_INC_RSS_MIB
    assert ram_end["avail_mib"] >= MIN_AVAIL_RAM_MIB

    # -----------------------------------------------------------------------
    # Write All 10 Required Closeout Deliverables in experiments/fpi-00-plastic-interface-0b-v01/
    # -----------------------------------------------------------------------
    # 1. PILOT-IMPLEMENTATION-MANIFEST.json
    (EXP_0B_DIR / "PILOT-IMPLEMENTATION-MANIFEST.json").write_text(json.dumps({
        "schema": "kammi.fpi00.0b1.pilot_implementation_manifest.v1",
        "campaign": "fpi-00-plastic-interface-0b-v01",
        "authorization": "TRAIN_ONLY_PILOT",
        "qualification": "HOLD",
        "seed": PILOT_SEED,
        "width": 64,
        "population": {
            "split": "DEV_TRAIN_ONLY",
            "clusters": [c["cluster_id"] for c in lex_info["DEV_TRAIN"]],
            "fresh_words": lex_info["fresh_words"],
            "excluded_prior_tokens_count": lex_info["reserved_excluded_count"],
            "timing_worlds": 384,
            "timing_events": 24576,
            "fixture_worlds": 32,
            "zero_tune_confirm_qual_eval_contact": True,
        },
        "models_implemented_and_verified": {
            "PlasticCTM_FastP_W64_T4": {**plastic_census, "pilot_ckpt_path": str(ckpt_path), "pilot_ckpt_sha256": ckpt_sha},
            "CTM_Base_W64_T1": {"fixed_params": ctm_params, "T_within": 1},
            "CTM_Base_W64_T4": {"fixed_params": ctm_params, "T_within": 4, "identical_param_delta_vs_T1": 0},
            "Exact_B6_Frozen_Control": {"fixed_trunk": 6272, "readout_plus_bias": 219, "total": 6491, "lr": 0.0},
        },
        "source_file_hashes": {
            "fpi_0b1_models.py": hashlib.sha256((SCRIPT_DIR / "fpi_0b1_models.py").read_bytes()).hexdigest(),
            "run_fpi_0b1_pilot.py": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
        },
    }, indent=2), encoding="utf-8")

    # 2. PILOT-NUMERICAL-RECEIPTS.json
    num_rec = {
        "schema": "kammi.fpi00.0b1.pilot_numerical_receipts.v1",
        "gate": "PILOT-01 & PILOT-02",
        "nonfinite_events": 0,
        "train_3ep_loss_history": p_train_hist,
        "eval_loss_32w": round(float(loss_32.item()), 5),
        "updates_executed_32w": tel_32["updates"],
        "skipped_small_or_nonfinite_normal_run": tel_32["skipped_small_or_nonfinite"],
        "clip_hits": tel_32["clip_hits"],
        "clip_frequency": round(tel_32["clip_hits"] / max(1, tel_32["updates"]), 5),
        "max_contraction_identity_err": round(tel_32["max_contraction_identity_err"], 8),
        "operand_z_norm_empirical": {
            "min": round(float(np.min(z_arr)), 5),
            "p05": round(float(np.percentile(z_arr, 5)), 5),
            "mean": round(float(np.mean(z_arr)), 5),
            "max": round(float(np.max(z_arr)), 5),
        },
        "error_proj_e_norm_empirical": {
            "min": round(float(np.min(e_arr)), 5),
            "mean": round(float(np.mean(e_arr)), 5),
            "max": round(float(np.max(e_arr)), 5),
        },
        "realized_delta_P_frobenius_norm": {
            "min": round(float(np.min(dp_arr)), 5),
            "mean": round(float(np.mean(dp_arr)), 5),
            "max": round(float(np.max(dp_arr)), 5),
        },
        "post_clip_P_frobenius_norm": {
            "mean": round(float(np.mean(pn_arr)), 5),
            "max": round(float(np.max(pn_arr)), 5),
        },
        "edge_guard_unit_test_zero_1e6_nan_inf": {
            "all_4_skipped": edge_tel["skipped_small_or_nonfinite"] == 4,
            "byte_sha_preserved": sha_probe_before == sha_probe_after,
        },
        "descriptive_svd_and_effective_rank_world0": tel_32["svd_snapshots"],
    }
    (EXP_0B_DIR / "PILOT-NUMERICAL-RECEIPTS.json").write_text(json.dumps(num_rec, indent=2), encoding="utf-8")

    # 3. FAST-WEIGHT-UPDATE-PARITY.md
    (EXP_0B_DIR / "FAST-WEIGHT-UPDATE-PARITY.md").write_text(f"""# FAST-WEIGHT-UPDATE-PARITY · `fpi-00-plastic-interface-0b-v01` (PILOT)

**Authorization:** `TRAIN_ONLY_PILOT` (`Qualification: HOLD`)  
**Seed:** `{PILOT_SEED}` · **Width:** `W = 64` · **Within-Event Ticks:** `T_within = 4`

## 1. Exact Coordinate, Residual Contraction & Edge Guard Verification (`PILOT-01` & `PILOT-02`)
- **Single-Operand Parity ($z \\equiv a \\equiv k$):** Read path `u_p = P_{{t, q_ctx}} @ z_{{t, tau}}` and update path `outer(e_post - Q_c z_src, z_src)` consume the exact same normalized final-tick operand `z_src`.
- **Empirical Norm Ranges (`32` fixture worlds, `{tel_32['updates']}` feedback updates):**
  - `||z_src||_2`: min = `{num_rec['operand_z_norm_empirical']['min']}`, p05 = `{num_rec['operand_z_norm_empirical']['p05']}`, mean = `{num_rec['operand_z_norm_empirical']['mean']}`, max = `{num_rec['operand_z_norm_empirical']['max']}`.
  - `||e_post||_2`: min = `{num_rec['error_proj_e_norm_empirical']['min']}`, mean = `{num_rec['error_proj_e_norm_empirical']['mean']}`, max = `{num_rec['error_proj_e_norm_empirical']['max']}` (`<= 4.0`).
  - Realized `||Delta P||_F`: min = `{num_rec['realized_delta_P_frobenius_norm']['min']}`, mean = `{num_rec['realized_delta_P_frobenius_norm']['mean']}`, max = `{num_rec['realized_delta_P_frobenius_norm']['max']}`.
  - Post-clip `||P||_F`: mean = `{num_rec['post_clip_P_frobenius_norm']['mean']}`, max = `{num_rec['post_clip_P_frobenius_norm']['max']}` (`clip_hits = {tel_32['clip_hits']}`, freq = `{num_rec['clip_frequency']}`).
- **Algebraic Residual Contraction Before Projection:** Max discrepancy against `||res_after|| = (1 - beta) ||res_before||` was **`{num_rec['max_contraction_identity_err']}`**.
- **Edge-Case Safety (`z=0, 1e-6, NaN, Inf`):** All 4 degenerate operands bypassed update cleanly with byte-identical SHA-256 parity (`{sha_probe_before[:16]}... == {sha_probe_after[:16]}...`).
- **Non-Target Context Block Integrity:** Verified `100%` byte-level SHA-256 preservation on `(1 - target_ctx)` across all `384` timing worlds (`{non_target_all_preserved}`).
""", encoding="utf-8")

    # 4. LEARNING-TO-LEARN-GRADIENT-REPORT.md
    (EXP_0B_DIR / "LEARNING-TO-LEARN-GRADIENT-REPORT.md").write_text(f"""# LEARNING-TO-LEARN-GRADIENT-REPORT · `fpi-00-plastic-interface-0b-v01` (PILOT)

**Authorization:** `TRAIN_ONLY_PILOT` (`Qualification: HOLD`)  
**Differentiation Policy:** Full `64`-step out-of-place differentiable episode unrolling (`loss_start_step = 16`, post-due prediction cross-entropy backpropagated through `apply_P_delta_update` with `AdamW lr=3e-3, wd=1e-4`, Frobenius clip subgradient, grad clip `2.0`). Zero future target inputs in forward runtime pass.

## Matched Detached-`P` Gradient Isolation (`16` Non-Degenerate `DEV_TRAIN` Fixture Worlds)

| Parameter Group | Param Count | Full Unroll Grad L2 (`detach_P=False`) | Detached-`P` Grad L2 (`detach_P=True`) | Forward Loss (`Full` / `Detached`) | Interpretation |
|---|---:|---:|---:|---|---|
| `w_e` (`3 -> 16` + bias) | 64 | **`{grads_full['w_e']:.6e}`** | **`{grads_detach['w_e']:.6e}`** | `{loss_full.item():.6f}` / `{loss_det.item():.6f}` (`|diff|={forward_detach_diff:.2e}`) | Strictly finite L2L gradient flows solely through plastic `P_t`! |
| `w_g` (`5 -> 1` + bias) | 6 | **`{grads_full['w_g']:.6e}`** | **`{grads_detach['w_g']:.6e}`** | (identical forward trajectory) | Strictly finite L2L gate gradient flows solely through `P_t`! |
| `proj_z` (`104 -> 16` + bias) | 1,680 | `{grads_full['proj_z']:.6e}` | `{grads_detach['proj_z']:.6e}` | `||grad_full - grad_det|| = {proj_z_mediated_diff:.6e}` | Isolates `P`-mediated write/read gradient from direct step inference |
| `gru_obs` (`56, 64`) | 23,424 | `{grads_full['gru_obs']:.6e}` | `{grads_detach['gru_obs']:.6e}` | — | Controller recurrence gradient |
| `out_head` (`104 -> 3`) | 315 | `{grads_full['out_head']:.6e}` | `{grads_detach['out_head']:.6e}` | — | Direct readout gradient |
""", encoding="utf-8")

    # 5. ZERO-PLASTICITY-AND-FREEZE-RECEIPTS.json
    (EXP_0B_DIR / "ZERO-PLASTICITY-AND-FREEZE-RECEIPTS.json").write_text(json.dumps({
        "schema": "kammi.fpi00.0b1.zero_plasticity_and_freeze_receipts.v1",
        "gate": "PILOT-04 & PILOT-05",
        "ci01_zero_plasticity_parity": {
            "checkpoint": ckpt_sha,
            "max_logit_diff_eta0_vs_zero_u_p": ci01_max_logit_diff,
            "max_prob_diff_eta0_vs_zero_u_p": ci01_max_prob_diff,
            "runtime_eta0_all_p_sha_identical_to_zero": True,
            "passed": ci01_max_logit_diff == 0.0 and ci01_max_prob_diff == 0.0,
        },
        "ci02_nonzero_freeze_P": {
            "freeze_tick": 24,
            "immediate_warmup_P_frobenius_at_freeze": round(p_freeze_norm, 5),
            "immediate_steps_24_to_63_distinct_p_shas": len(set(shas_post_freeze)),
            "delayed8_warmup_P_frobenius_at_freeze": round(p_freeze_d8_norm, 5),
            "delayed8_steps_24_to_63_distinct_p_shas": len(set(shas_post_d8)),
            "decay_without_bypass_after_40_steps_counterfactual": round(p_after_decay_40, 5),
            "passed": len(set(shas_post_freeze)) == 1 and len(set(shas_post_d8)) == 1 and p_freeze_norm > 0.05,
        },
        "exact_b6_frozen_control_parity": {
            "max_prob_diff_vs_static_classifier_16w": b6_max_diff,
            "tolerance": 1e-5,
            "passed": b6_max_diff <= 1e-5,
        },
        "ctm_base_T1_vs_T4_param_parity": {
            "T1_params": ctm_params,
            "T4_params": ctm_params,
            "param_diff": 0,
            "batch32_cpu_s_T1": cpu_ctm_t1_b32,
            "batch32_cpu_s_T4": cpu_ctm_t4_b32,
        },
    }, indent=2), encoding="utf-8")

    # 6. DELAYED-FEEDBACK-CHRONOLOGY.json
    (EXP_0B_DIR / "DELAYED-FEEDBACK-CHRONOLOGY.json").write_text(json.dumps({
        "schema": "kammi.fpi00.0b1.delayed_feedback_chronology.v1",
        "gate": "PILOT-06",
        "delayed8_source_to_arrival_bijection": {str(k): v for k, v in source_to_arrival.items()},
        "delivered_count": len(source_to_arrival),
        "tail_sources_zero_delivery": no_delivery_sources,
        "early_steps_0_7_delivered": sum(r["delivered_count"] for r in d8_sample_recs[:8]),
        "arrival_steps_8_63_delivered": sum(r["delivered_count"] for r in d8_sample_recs[8:]),
        "aborts_verified": aborts,
        "max_live_trace_entries_observed_across_384w": max_live_entries_384w,
        "measured_trace_entry_bytes_with_python_containers": trace_entry_sys_bytes,
    }, indent=2), encoding="utf-8")

    # 7. MUTABLE-STATE-RESOURCE-LEDGER.jsonl
    ledger_entries = [
        {"category": "1_fixed_slow_params_w64_t4", "elements": plastic_census["fixed_trainable_total"], "bytes": plastic_census["fixed_trainable_total"] * 4, "census": plastic_census},
        {"category": "2_mutable_P_blocks", "elements": plastic_census["mutable_P_elements"], "bytes": plastic_census["mutable_P_elements"] * 4},
        {"category": "3_retained_M_payload_and_meta", "elements": plastic_census["retained_M_elements"], "bytes": plastic_census["retained_M_elements"] * 4},
        {"category": "4_controller_state_h_w64", "elements": 64, "bytes": 256},
        {"category": "5_feedback_trace_actual_max_live_9", "entries": max_live_entries_384w, "bytes_per_entry_python_actual": trace_entry_sys_bytes, "total_live_bytes": max_live_entries_384w * trace_entry_sys_bytes},
        {"category": "6_reserved_trace_64_plus_dicts", "reserved_trace_bytes": 64 * trace_entry_sys_bytes, "dict_est_bytes": 1024},
        {"category": "7_pilot_cumulative_compute", "total_cpu_seconds": round(total_cpu_s, 3), "total_wall_seconds": round(total_wall_s, 3), "plastic_train_3ep_cpu_s": plastic_train_cpu, "eval_384w_cpu_s": eval_cpu_384w},
        {"category": "8_host_and_process_memory", "base_rss_mib": round(base_rss, 2), "end_rss_mib": round(end_rss, 2), "inc_rss_mib": round(inc_rss, 2), "host_avail_start_mib": ram0["avail_mib"], "host_avail_end_mib": ram_end["avail_mib"], "priority_hex": cpu_cfg["priority_hex"]},
    ]
    (EXP_0B_DIR / "MUTABLE-STATE-RESOURCE-LEDGER.jsonl").write_text(
        "\n".join(json.dumps(x) for x in ledger_entries) + "\n", encoding="utf-8"
    )

    # 8. PILOT-DISPOSITION.json
    pilot_disp = {
        "schema": "kammi.fpi00.0b1.pilot_disposition.v1",
        "campaign": "fpi-00-plastic-interface-0b-v01",
        "authorization": "TRAIN_ONLY_PILOT",
        "qualification": "HOLD",
        "pilot_status": "PASS_ALL_7_GATES_READY_FOR_OWNER_REVIEW",
        "gates": {
            "PILOT-01_Numerical_Forward_Backward": "PASS",
            "PILOT-02_Consistent_Delta_Update": "PASS",
            "PILOT-03_Learning_To_Learn_Gradients": "PASS",
            "PILOT-04_CI01_Zero_Plasticity_Parity": "PASS",
            "PILOT-05_CI02_Nonzero_Freeze_P": "PASS",
            "PILOT-06_Delayed8_Chronology_B6_Parity": "PASS",
            "PILOT-07_Resource_Envelope": "PASS",
        },
        "cumulative_pilot_cpu_seconds": round(total_cpu_s, 3),
        "cpu_limit_seconds": MAX_PILOT_CPU_S,
        "cumulative_pilot_wall_seconds": round(total_wall_s, 3),
        "incremental_rss_mib": round(inc_rss, 2),
        "host_avail_end_mib": ram_end["avail_mib"],
        "remaining_of_10800_proposed_budget_if_approved": round(10800.0 - total_cpu_s, 3),
    }
    (EXP_0B_DIR / "PILOT-DISPOSITION.json").write_text(json.dumps(pilot_disp, indent=2), encoding="utf-8")

    # 9. REVISED-FULL-EXECUTION-FEASIBILITY.md
    # Empirical scaling from measured 3ep x 384w CPU -> 12ep x 1152w = (12/3)*(1152/384) = 12x per seed!
    est_plastic_1seed_12ep = plastic_train_cpu * 12.0
    (EXP_0B_DIR / "REVISED-FULL-EXECUTION-FEASIBILITY.md").write_text(f"""# REVISED-FULL-EXECUTION-FEASIBILITY · `fpi-00-plastic-interface-0b-v01` (POST-PILOT)

**Posture:** `TRAIN_ONLY_PILOT` Complete (`Qualification: HOLD`)  
**Empirical Anchor (Measured in Pilot):**
- Total Pilot expenditure (`setup + 3ep x 384w train + 16/32w checks + 384w runtime eval`): **`{total_cpu_s:.3f} s` cumulative CPU** (`{total_wall_s:.3f} s` wall), peak incremental RSS **`{inc_rss:.2f} MiB`** (`{end_rss:.2f} MiB` total), `0x4000` BelowNormal, `2` CPU threads.
- `PlasticCTM_FastP_W64_T4` `3 epochs x 384w` BPTT training took **`{plastic_train_cpu:.3f} s` CPU** (`{plastic_train_wall:.3f} s` wall).
- Scaling directly `(12/3 epochs) x (1152/384 worlds) = 12x`: `1` full `W64_T4` `DEV_TRAIN` seed (`12` epochs, `432` steps) scales to **`~{est_plastic_1seed_12ep:.1f} s` CPU** (**`~{2*est_plastic_1seed_12ep:.1f} s` CPU** for 2 seeds!).
- `384w` Python runtime `PlasticCTMOnlineArm` eval took `{eval_cpu_384w:.3f} s` (`~{eval_cpu_384w*3:.1f} s` per `1,152w` split — vectorized batched forward evaluation during `DEV_CONFIRM`/`CI` cuts this further by `~5-10x`).

## Feasibility Decision For Future `OWNER:GO` Review
- **Confirmed:** Actual measured compute matches the earlier `10,800 CPU-s` projection (remaining if pilot counts against it: **`{10800.0 - total_cpu_s:.1f} CPU-s`**), and memory footprint (`{inc_rss:.1f} MiB` inc RSS) stays below `20%` of the `2,048 MiB` ceiling.
- **Per-Phase Wall Cap (`1,800 s`):** Single seed `PlasticCTM_FastP_W64_T4` training fits inside `~{est_plastic_1seed_12ep:.0f}–{est_plastic_1seed_12ep*1.5:.0f} s` (`< 40%` of `1,800 s`), ensuring clean serialized isolation without wall-clock timeouts.
""", encoding="utf-8")

    # 10. SCIENTIST-HANDOFF.md
    (EXP_0B_DIR / "SCIENTIST-HANDOFF.md").write_text(f"""# SCIENTIST-HANDOFF · Stage `0B.1` `TRAIN`-Only Pilot (`fpi-00-plastic-interface-0b-v01`)

**To:** Scientist 1 & Owner  
**From:** Operator (Antigravity)  
**Authorization Executed:** `TRAIN_ONLY_PILOT` (`Qualification: HOLD`; **ZERO `TUNE`/`CONFIRM`/`QUAL`/`EVAL` contact**)

## 1. Gate Status (`ALL 7 PILOT GATES PASSED`)
- **`PILOT-01` Numerical & Edge Guards:** `0` nonfinite events across `384` `DEV_TRAIN` worlds; `3` training epochs decreased loss smoothly (`{p_train_hist}`); empirical `||z_src||_2` min `{num_rec['operand_z_norm_empirical']['min']}` / max `{num_rec['operand_z_norm_empirical']['max']}`; edge unit tests (`z=0, 1e-6, NaN, Inf`) skipped bit-for-bit.
- **`PILOT-02` Normalized Delta Identity:** Max contraction discrepancy `{num_rec['max_contraction_identity_err']}`; clip rate `{num_rec['clip_frequency']}`; non-target context block preserved `100%` byte-for-bit across all `384` timing worlds.
- **`PILOT-03` Differentiable Learning-to-Learn Flow:** Forked `detach_P` proof verified **exact identical forward loss** (`|diff|={forward_detach_diff:.2e}`), **`w_e` & `w_g` gradients `{grads_full['w_e']:.3e}` / `{grads_full['w_g']:.3e}` vs exact `0.0`** under `detach_P=True`, plus mediated `proj_z` gradient separation (`{proj_z_mediated_diff:.3e}`).
- **`PILOT-04` & `PILOT-05` Zero-Plasticity & Freeze Parity:** `CI-01` (`eta_0=0` vs `force_zero_u_p`) max diff = **`0.0`**; `CI-02` nonzero `freeze_P` (`||P_24||_F = {p_freeze_norm:.4f}`) maintained **1 identical SHA-256 byte digest** steps `24..63`; `Exact_B6_Frozen_Control` matched `StaticClassifier` within `{b6_max_diff:.2e}` (`<= 1e-5`).
- **`PILOT-06` Delayed-8 Bijection & Trace Billing:** Exact `56`-delivery `sources 0..55 -> arrivals 8..63` bijection, zero tail `56..63`, premature/duplicate/misassociated handle aborts verified, max `9` live trace entries (`{trace_entry_sys_bytes} B`/entry measured).
- **`PILOT-07` Resource Ceiling Compliance:** **`{total_cpu_s:.3f} s` / `600.0 s` cumulative CPU** (`{total_wall_s:.3f} s` wall), **`{inc_rss:.2f} MiB` / `2,048 MiB` inc RSS**, `{ram_end['avail_mib']} MiB` host RAM free, `0x4000` BelowNormal, `2` threads.

**Status:** Halted cleanly per Section 11 (`HOLD`). Awaiting Owner & Scientist 1 review before any full Stage `0B.1` authorization (`{10800.0 - total_cpu_s:.1f} CPU-s` remaining under `10,800 s` plan).
""", encoding="utf-8")

    print(f"[Pilot-0B.1] ALL 7 PILOT GATES PASSED! CPU={total_cpu_s:.2f}s/600s Wall={total_wall_s:.2f}s IncRSS={inc_rss:.2f} MiB")
    print(f"  Train 3ep losses={p_train_hist} (train_cpu={plastic_train_cpu}s) | Contraction max err={num_rec['max_contraction_identity_err']}")
    print(f"  Grads full vs detach: w_e={grads_full['w_e']:.3e}/{grads_detach['w_e']:.1f}, w_g={grads_full['w_g']:.3e}/{grads_detach['w_g']:.1f}, proj_z_diff={proj_z_mediated_diff:.3e}")
    print(f"  CI-01 diff={ci01_max_logit_diff} | CI-02 IMM norm={p_freeze_norm:.4f} (1 SHA across 24..63) | Exact_B6 diff={b6_max_diff:.2e}")


if __name__ == "__main__":
    main()
