"""
FPI-00 Stage 0B.1 Gate 00: Full-Execution Feasibility, Population Lock & Batched-vs-Serial Parity.
Strictly touches DEV_TRAIN ONLY for timing & parity (zero TUNE/CONFIRM training/eval).
Generates:
  - FRESH-PLASTICITY-POPULATION-MANIFEST.json
  - BATCHED-SERIAL-PARITY-RECEIPTS.json
  - STAGE-0B1-EXECUTION-MANIFEST.json (locking W64 ladder + W32 decision from measured TRAIN CPU)
"""
from __future__ import annotations

import hashlib
import json
import os
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Sequence, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_0B_DIR = SCRIPT_DIR.parent
EXPERIMENTS_ROOT = EXP_0B_DIR.parent
EXP_0A3T_DIR = EXPERIMENTS_ROOT / "fpi-00-adaptive-frontier-0a3t-v01"
EXP_0A3T_SCRIPTS = EXP_0A3T_DIR / "scripts"
REPO_ROOT = EXPERIMENTS_ROOT.parent
RUN_0B_DIR = Path(r"D:\codex-runs\fpi-00-plastic-interface-0b-v01")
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
    run_episode_strict,
    parse_e2t_public_event,
    WorldLocalLexiconTracker,
    WorldConfig,
)
from fpi_0a3t_baselines import (  # noqa: E402
    B7GRUNet,
    B7GRUArm,
    StaticClassifierArm,
    B6OnlineReadoutArm,
    encode_e2t_event,
    encode_feedback_vec,
    addr_to_idx,
)
from fpi_0b1_models import (  # noqa: E402
    CTMBaseW64,
    PlasticCTMFastPW64,
    PlasticCTMOnlineArm,
)
from fpi_0b1_full_models import (  # noqa: E402
    B6bKeyDeltaSGD,
    R1AddressableFixedGRUW64,
    UnifiedCMMCtrlW64,
    GenericBatchParityArm,
)
from run_fpi_0b1_pilot import (  # noqa: E402
    generate_fresh_0b_pilot_lexicons,
    pack_episode_tensors,
    run_differentiable_episode_batch,
    run_ctm_base_batch,
)


PILOT_CPU_SPENT_S = 119.875
TOTAL_ALLOC_CPU_S = 10800.0
REMAINING_CPU_S = TOTAL_ALLOC_CPU_S - PILOT_CPU_SPENT_S


def build_full_0b_population_lexicons() -> Dict[str, Any]:
    """
    Build fresh disjoint 12 DEV_TRAIN / 8 DEV_TUNE / 12 DEV_CONFIRM + diagnostic suite clusters.
    Preserves DEV_TRAIN[0:4] as exact 4 Stage 0B.1 pilot clusters (explicitly declared).
    Zero overlap with v02..v04..FF09 OR Stage 0A.3-T.
    """
    pilot_lex = generate_fresh_0b_pilot_lexicons(n_clusters=4)
    pilot_clusters = pilot_lex["DEV_TRAIN"]  # c00..c03

    reserved = collect_reserved_prior_words(REPO_ROOT)
    m_0a3t = EXP_0A3T_DIR / "FRESH-ADAPTIVE-WORLD-MANIFEST.json"
    if m_0a3t.exists():
        d0a3t = json.loads(m_0a3t.read_text(encoding="utf-8"))
        for _, cl_list in d0a3t.get("cluster_lexicons", {}).items():
            for cl in cl_list:
                reserved.update(str(w).lower() for w in cl.get("contexts", []) + cl.get("entities", []))

    used = set(reserved) | set(pilot_lex["fresh_words"])
    onsets = ("b", "d", "f", "g", "h", "j", "k", "m", "n", "p", "q", "r", "s", "t", "v", "w", "z")
    vowels = ("a", "e", "i", "o", "u")
    codas = ("k", "m", "n", "p", "r", "s", "t", "v", "z")

    # Need (8 TRAIN_rest + 8 TUNE + 12 CONFIRM + 4 DIAG_AUX) * 4 = 128 fresh tokens
    needed = (8 + 8 + 12 + 4) * 4
    new_words: List[str] = []
    idx = 0
    while len(new_words) < needed:
        h = _mix64(0x0B1F9900 + idx)
        idx += 1
        w = f"{onsets[h % len(onsets)]}{vowels[(h >> 5) % len(vowels)]}{onsets[(h >> 9) % len(onsets)]}{vowels[(h >> 14) % len(vowels)]}{codas[(h >> 18) % len(codas)]}"
        if w in used:
            continue
        used.add(w)
        new_words.append(w)

    pos = 0
    train_clusters = list(pilot_clusters)
    for c in range(4, 12):
        w4 = new_words[pos: pos + 4]
        pos += 4
        train_clusters.append({
            "cluster_id": f"dev_train_0b_c{c:02d}",
            "split": "DEV_TRAIN",
            "cluster_index": c,
            "is_pilot_cluster": False,
            "base_seed": int(hashlib.sha256(f"fpi0b1_full:DEV_TRAIN:{c}".encode()).hexdigest()[:12], 16),
            "contexts": [w4[0], w4[1]],
            "entities": [w4[2], w4[3]],
        })
    for cl in train_clusters[:4]:
        cl["is_pilot_cluster"] = True
        cl["split"] = "DEV_TRAIN"

    tune_clusters = []
    for c in range(8):
        w4 = new_words[pos: pos + 4]
        pos += 4
        tune_clusters.append({
            "cluster_id": f"dev_tune_0b_c{c:02d}",
            "split": "DEV_TUNE",
            "cluster_index": c,
            "base_seed": int(hashlib.sha256(f"fpi0b1_full:DEV_TUNE:{c}".encode()).hexdigest()[:12], 16),
            "contexts": [w4[0], w4[1]],
            "entities": [w4[2], w4[3]],
        })

    confirm_clusters = []
    for c in range(12):
        w4 = new_words[pos: pos + 4]
        pos += 4
        confirm_clusters.append({
            "cluster_id": f"dev_confirm_0b_c{c:02d}",
            "split": "DEV_CONFIRM",
            "cluster_index": c,
            "base_seed": int(hashlib.sha256(f"fpi0b1_full:DEV_CONFIRM:{c}".encode()).hexdigest()[:12], 16),
            "contexts": [w4[0], w4[1]],
            "entities": [w4[2], w4[3]],
        })

    diag_aux_clusters = []
    for c in range(4):
        w4 = new_words[pos: pos + 4]
        pos += 4
        diag_aux_clusters.append({
            "cluster_id": f"diag_shift_0b_c{c:02d}",
            "split": "DIAG_SHIFT_AUX",
            "cluster_index": c,
            "base_seed": int(hashlib.sha256(f"fpi0b1_full:DIAG_SHIFT:{c}".encode()).hexdigest()[:12], 16),
            "contexts": [w4[0], w4[1]],
            "entities": [w4[2], w4[3]],
        })

    # Assert zero overlap across all partitions & prior campaigns
    def _toks(cs):
        return {w for c in cs for w in (c["contexts"] + c["entities"])}

    t_s, u_s, f_s, d_s = _toks(train_clusters), _toks(tune_clusters), _toks(confirm_clusters), _toks(diag_aux_clusters)
    assert len(t_s & u_s) == 0 and len(t_s & f_s) == 0 and len(u_s & f_s) == 0
    assert len((t_s | u_s | f_s | d_s) & reserved) == 0

    return {
        "DEV_TRAIN": train_clusters,
        "DEV_TUNE": tune_clusters,
        "DEV_CONFIRM": confirm_clusters,
        "DIAG_SHIFT_AUX": diag_aux_clusters,
        "reserved_prior_words_excluded": len(reserved),
        "total_fresh_0b_words": len(t_s | u_s | f_s | d_s),
    }


def _batch_r0_gru(net: B7GRUNet, batch: Dict[str, torch.Tensor]) -> torch.Tensor:
    X_obs = batch["X_obs"]
    B = X_obs.shape[0]
    h = torch.zeros(B, net.hidden_dim, dtype=torch.float32)
    m = net.module
    logits_hist = []
    for t in range(64):
        x_t = X_obs[:, t, :]
        h = m.obs_step(x_t, h)
        logits_hist.append(m.pred_logits(x_t, h))
        fb_m = batch["FB_due_mask"][:, t]
        if bool(fb_m.any()):
            h_fb = m.fb_step(batch["FB_due_vec"][:, t, :], h)
            h = torch.where(fb_m.unsqueeze(-1), h_fb, h)
    return torch.stack(logits_hist, dim=1)


def main() -> None:
    t0_wall = time.perf_counter()
    t0_cpu = process_cpu_seconds()
    cpu_cfg = configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    ram0 = host_ram_status()
    assert ram0["avail_mib"] >= 2048.0

    # 1. Build & Verify Disjoint Population Manifest (DO NOT evaluate TUNE or CONFIRM models here!)
    pop = build_full_0b_population_lexicons()
    manifest = {
        "schema": "kammi.fpi00.0b1.fresh_plasticity_population_manifest.v1",
        "campaign": "fpi-00-plastic-interface-0b-v01",
        "authorization": "FULL_DEVELOPMENTAL_EXPERIMENT",
        "qualification": "HOLD",
        "split_sizes": {
            "DEV_TRAIN": {"clusters": 12, "worlds": 1152, "events": 73728, "includes_pilot_c00_c03": True},
            "DEV_TUNE": {"clusters": 8, "worlds": 768, "events": 49152},
            "DEV_CONFIRM": {"clusters": 12, "worlds": 1152, "events": 73728},
            "DIAG_SHIFT_AUX": {"clusters": 4, "worlds_per_condition": 384, "conditions": ["split_0_G4", "split_8_G4", "split_24_G4", "split_16_MATCH_ONLY"]},
        },
        "pilot_lineage_declaration": {
            "pilot_clusters_in_DEV_TRAIN": ["dev_train_0b_pilot_c00", "dev_train_0b_pilot_c01", "dev_train_0b_pilot_c02", "dev_train_0b_pilot_c03"],
            "pilot_checkpoint_reused_as_candidate": False,
            "fresh_training_seeds": [20261204, 20261205],
        },
        "reserved_prior_words_excluded": pop["reserved_prior_words_excluded"],
        "total_fresh_0b_words": pop["total_fresh_0b_words"],
        "zero_prior_and_cross_split_overlap": True,
        "cluster_lexicons": {k: pop[k] for k in ("DEV_TRAIN", "DEV_TUNE", "DEV_CONFIRM", "DIAG_SHIFT_AUX")},
    }
    (EXP_0B_DIR / "FRESH-PLASTICITY-POPULATION-MANIFEST.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")

    # Only generate DEV_TRAIN 16 mixed fixture worlds + 32 worlds timing batch in Gate 00
    train_cfgs = build_split_configs({"DEV_TRAIN": pop["DEV_TRAIN"]}, partitions=("DEV_TRAIN",))
    assert len(train_cfgs) == 1152
    imm = [c for c in train_cfgs if c.feedback == "IMMEDIATE"][:8]
    d8 = [c for c in train_cfgs if c.feedback == "DELAYED8"][:8]
    fix_16_worlds = [(c, generate_world_truth_and_texts(c)) for pair in zip(imm, d8) for c in pair]
    batch_16 = pack_episode_tensors(fix_16_worlds)

    # 2. Construct ALL W64 Ladder Models (seed 20261204 init) & Verify Serial vs Batched Parity
    seed = 20261204
    r0_net = B7GRUNet(hidden_dim=64, seed=seed)
    r1_net = R1AddressableFixedGRUW64(width=64, seed=seed)
    ctm_net = CTMBaseW64(width=64, seed=seed)
    cmm_on = UnifiedCMMCtrlW64(width=64, T_within=4, use_M=True, use_fixed_P=False, seed=seed)
    cmm_off = UnifiedCMMCtrlW64(width=64, T_within=4, use_M=False, use_fixed_P=False, seed=seed)
    cmm_fixp = UnifiedCMMCtrlW64(width=64, T_within=4, use_M=True, use_fixed_P=True, seed=seed)
    plastic = PlasticCTMFastPW64(width=64, T_within=4, seed=seed)

    # Verify parameter counts & matched contracts
    r0_p = r0_net.param_count
    r1_p = sum(p.numel() for p in r1_net.parameters())
    ctm_p = sum(p.numel() for p in ctm_net.parameters())
    cmm_on_c = cmm_on.parameter_census()
    cmm_off_c = cmm_off.parameter_census()
    cmm_fixp_c = cmm_fixp.parameter_census()
    pl_c = plastic.parameter_census()
    assert r0_p == r1_p == 35619
    assert cmm_on_c["fixed_trainable_total"] == cmm_off_c["fixed_trainable_total"] == 43387
    assert pl_c["total_accounted_elements"] == 44065 <= 50000

    # Parity comparisons: Batched vs Serial (run_episode_strict) across 16 worlds
    parity_results: Dict[str, Any] = {}

    def _check_serial_vs_batch(name: str, batch_probs: np.ndarray, serial_arm: Any) -> Dict[str, Any]:
        max_d = 0.0
        for wi, (_, evs) in enumerate(fix_16_worlds):
            recs = run_episode_strict(serial_arm, evs)
            for t in range(64):
                p_ser = np.asarray(recs[t]["probs"], dtype=np.float64)
                d = float(np.max(np.abs(batch_probs[wi, t] - p_ser)))
                if d > max_d:
                    max_d = d
        assert max_d <= 1e-5, f"Serial vs batched parity breach on {name}: {max_d}"
        return {"max_prob_diff": max_d, "passed": True}

    with torch.no_grad():
        # R0
        r0_net.module.eval()
        p_r0 = torch.softmax(_batch_r0_gru(r0_net, batch_16), dim=-1).numpy()
        parity_results["R0_Plain_GRU_W64"] = _check_serial_vs_batch("R0", p_r0, B7GRUArm(64, seed))

        # R1
        r1_net.eval()
        _, lg_r1 = r1_net.forward_episode_batch(batch_16)
        parity_results["R1_Addressable_Fixed_GRU_W64"] = _check_serial_vs_batch(
            "R1", torch.softmax(lg_r1, dim=-1).numpy(), GenericBatchParityArm("R1", r1_net)
        )

        # CTM T1 & T4
        ctm_net.eval()
        for Tw in (1, 4):
            logits_list = []
            h_c = torch.zeros(16, 64)
            for t in range(64):
                lg, h_c = ctm_net.forward_step(batch_16["X_obs"][:, t, :], h_c, T_within=Tw)
                logits_list.append(lg)
                fb_m = batch_16["FB_due_mask"][:, t]
                if bool(fb_m.any()):
                    h_fb = ctm_net.feedback_step(batch_16["FB_due_vec"][:, t, :], h_c)
                    h_c = torch.where(fb_m.unsqueeze(-1), h_fb, h_c)
            p_ctm = torch.softmax(torch.stack(logits_list, dim=1), dim=-1).numpy()
            parity_results[f"CTM_Base_W64_T{Tw}"] = _check_serial_vs_batch(
                f"CTM_T{Tw}", p_ctm, GenericBatchParityArm("CTM", ctm_net, T_within=Tw)
            )

        # CMM_Ctrl, CMM_MDisabled, CMM_MatchedFixedP
        for lbl, mod in (("CMM_Ctrl_W64_T4", cmm_on), ("CMM_MDisabled_W64_T4", cmm_off), ("CMM_MatchedFixedP_W64_T4", cmm_fixp)):
            mod.eval()
            _, lg_c = mod.forward_episode_batch(batch_16)
            parity_results[lbl] = _check_serial_vs_batch(lbl, torch.softmax(lg_c, dim=-1).numpy(), GenericBatchParityArm("CMM", mod, T_within=4))

        # PlasticCTM_FastP_W64_T4
        plastic.eval()
        _, lg_pl, _ = run_differentiable_episode_batch(plastic, batch_16, eta_0=PlasticCTMFastPW64.ETA_0_DEFAULT)
        parity_results["PlasticCTM_FastP_W64_T4"] = _check_serial_vs_batch(
            "PlasticCTM", torch.softmax(lg_pl, dim=-1).numpy(), PlasticCTMOnlineArm(plastic, eta_0=PlasticCTMFastPW64.ETA_0_DEFAULT)
        )

    # Verify Exact_B6_Frozen_Control + Native B6(lr=0) self-consistency + B6 phi_src vs recompute check
    st_arm = StaticClassifierArm(64, seed=seed)
    b6_match_st = B6OnlineReadoutArm(64, lr=0.0, l2=0.0, seed=seed)
    b6_match_st.load_shared_static_weights(st_arm)
    b6_native = B6OnlineReadoutArm(64, lr=0.0, l2=0.0, seed=seed + 10)
    b6_native_no_fb = B6OnlineReadoutArm(64, lr=0.0, l2=0.0, seed=seed + 10)
    d_b6_st, d_b6_nat = 0.0, 0.0
    for _, evs in fix_16_worlds:
        rs = run_episode_strict(st_arm, evs)
        rb = run_episode_strict(b6_match_st, evs)
        rn1 = run_episode_strict(b6_native, evs)
        rn2 = run_episode_strict(b6_native_no_fb, evs)
        d_b6_st = max(d_b6_st, max(abs(a["probs"][c] - b["probs"][c]) for a, b in zip(rs, rb) for c in range(3)))
        d_b6_nat = max(d_b6_nat, max(abs(a["probs"][c] - b["probs"][c]) for a, b in zip(rn1, rn2) for c in range(3)))
    assert d_b6_st <= 1e-5 and d_b6_nat == 0.0
    parity_results["Exact_B6_Frozen_Control"] = {"diff_vs_Static": d_b6_st, "diff_native_lr0_vs_no_fb": d_b6_nat, "passed": True}

    # 3. Empirical DEV_TRAIN 1-Batch Training CPU Timing Across Full W64 Ladder (1 batch B=32 -> scale 36 steps/ep * 12 ep = 432 steps)
    timing_worlds_32 = [(c, generate_world_truth_and_texts(c)) for c in train_cfgs[:32]]
    t_pack0 = process_cpu_seconds()
    b32 = pack_episode_tensors(timing_worlds_32)
    pack_1152_est_cpu = (process_cpu_seconds() - t_pack0) * (1152.0 / 32.0)

    timing_est: Dict[str, Any] = {}
    def _time_train_step(arm_name: str, step_fn) -> None:
        c0 = process_cpu_seconds()
        step_fn()
        c_step = process_cpu_seconds() - c0
        est_1seed_12ep = c_step * 432.0  # 12 epochs * (1152 / 32 = 36 steps/ep)
        timing_est[arm_name] = {
            "measured_1step_batch32_cpu_s": round(c_step, 4),
            "projected_1seed_12ep_432steps_cpu_s": round(est_1seed_12ep, 2),
            "projected_2seeds_cpu_s": round(2.0 * est_1seed_12ep, 2),
        }

    opt = torch.optim.AdamW(r0_net.module.parameters(), lr=3e-3)
    def _s_r0():
        r0_net.module.train(); opt.zero_grad()
        loss = torch.nn.CrossEntropyLoss()(_batch_r0_gru(r0_net, b32).reshape(-1, 3), b32["Y_tgt"].reshape(-1))
        loss.backward(); opt.step()
    _time_train_step("R0_Plain_GRU_W64", _s_r0)

    opt_r1 = torch.optim.AdamW(r1_net.parameters(), lr=3e-3)
    def _s_r1():
        r1_net.train(); opt_r1.zero_grad(); l, _ = r1_net.forward_episode_batch(b32); l.backward(); opt_r1.step()
    _time_train_step("R1_Addressable_Fixed_GRU_W64", _s_r1)

    opt_ctm = torch.optim.AdamW(ctm_net.parameters(), lr=3e-3)
    def _s_ctm1():
        ctm_net.train(); opt_ctm.zero_grad(); l, _ = run_ctm_base_batch(ctm_net, b32, 1); l.backward(); opt_ctm.step()
    def _s_ctm4():
        ctm_net.train(); opt_ctm.zero_grad(); l, _ = run_ctm_base_batch(ctm_net, b32, 4); l.backward(); opt_ctm.step()
    _time_train_step("CTM_Base_W64_T1", _s_ctm1)
    _time_train_step("CTM_Base_W64_T4", _s_ctm4)

    for nm, m in (("CMM_MDisabled_W64_T4", cmm_off), ("CMM_Ctrl_W64_T4", cmm_on), ("CMM_MatchedFixedP_W64_T4", cmm_fixp)):
        o_m = torch.optim.AdamW(m.parameters(), lr=3e-3)
        def _sm(mod=m, op=o_m):
            mod.train(); op.zero_grad(); l, _ = mod.forward_episode_batch(b32); l.backward(); op.step()
        _time_train_step(nm, _sm)

    opt_pl = torch.optim.AdamW(plastic.parameters(), lr=3e-3)
    def _s_pl():
        plastic.train(); opt_pl.zero_grad()
        l, _, _ = run_differentiable_episode_batch(plastic, b32, eta_0=PlasticCTMFastPW64.ETA_0_DEFAULT)
        l.backward(); opt_pl.step()
    _time_train_step("PlasticCTM_FastP_W64_T4", _s_pl)

    # Batch eval timing check
    c_ev0 = process_cpu_seconds()
    with torch.no_grad():
        plastic.eval()
        _ = run_differentiable_episode_batch(plastic, b32, eta_0=PlasticCTMFastPW64.ETA_0_DEFAULT)
    batched_eval_1152_est = (process_cpu_seconds() - c_ev0) * (1152.0 / 32.0)

    w64_total_train_cpu_est = sum(v["projected_2seeds_cpu_s"] for v in timing_est.values()) + 20.0
    # Gate 01 Tune/Confirm + Gate 03 Tune batched + Gate 04 Confirm + CI01..CI10 + Anatomy ~1500 CPU-s
    w64_full_est = w64_total_train_cpu_est + 1500.0
    w32_added_est = 0.65 * w64_total_train_cpu_est + 750.0  # ~65% of W64 cost for full W32 matched ladder
    total_with_w32_est = w64_full_est + w32_added_est

    gate00_cpu = process_cpu_seconds() - t0_cpu
    gate00_wall = time.perf_counter() - t0_wall
    end_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    ram_end = host_ram_status()

    # Objective W32 decision STRICTLY from measured TRAIN-only expenditure vs remaining 10,680.125 CPU-s (zero confirm outcomes!)
    include_w32 = (total_with_w32_est + gate00_cpu) <= (REMAINING_CPU_S - 1000.0)

    (EXP_0B_DIR / "BATCHED-SERIAL-PARITY-RECEIPTS.json").write_text(json.dumps({
        "schema": "kammi.fpi00.0b1.batched_serial_parity_receipts.v1",
        "gate": "Gate00",
        "fixture_worlds": 16,
        "tolerance": 1e-5,
        "all_passed": True,
        "parity_by_model": parity_results,
        "parameter_verification": {
            "R0_vs_R1_W64_exact_match": r0_p == r1_p == 35619,
            "CTM_T1_vs_T4_exact_match": ctm_p == 41931,
            "CMM_MEnabled_vs_MDisabled_fixed_exact_match": cmm_on_c["fixed_trainable_total"] == cmm_off_c["fixed_trainable_total"] == 43387,
            "CMM_MatchedFixedP": cmm_fixp_c,
            "PlasticCTM_FastP_W64_T4": pl_c,
        },
    }, indent=2), encoding="utf-8")

    exec_manifest = {
        "schema": "kammi.fpi00.0b1.execution_manifest.v1",
        "campaign": "fpi-00-plastic-interface-0b-v01",
        "authorization": "FULL_DEVELOPMENTAL_EXPERIMENT",
        "qualification": "HOLD",
        "resource_accounting": {
            "total_allocation_cpu_s": TOTAL_ALLOC_CPU_S,
            "pilot_spent_cpu_s": PILOT_CPU_SPENT_S,
            "gate00_spent_cpu_s": round(gate00_cpu, 3),
            "gate00_wall_s": round(gate00_wall, 3),
            "remaining_cpu_s_for_gates_01_to_04": round(REMAINING_CPU_S - gate00_cpu, 3),
            "inc_rss_mib": round(end_rss - base_rss, 2),
            "host_avail_end_mib": ram_end["avail_mib"],
            "priority_hex": cpu_cfg["priority_hex"],
        },
        "measured_train_only_projections_cpu_s": {
            "pack_1152w_cpu_s_est": round(pack_1152_est_cpu, 2),
            "batched_eval_1152w_plastic_cpu_s_est": round(batched_eval_1152_est, 2),
            "per_architecture_2seeds_w64": timing_est,
            "primary_w64_train_total_est": round(w64_total_train_cpu_est, 2),
            "primary_w64_full_campaign_est": round(w64_full_est, 2),
            "with_secondary_w32_full_est": round(total_with_w32_est, 2),
        },
        "width_scope_decision_prior_to_tune": {
            "primary_w64_ladder_locked": True,
            "secondary_w32_retained": include_w32,
            "reason": (
                "TRAIN-only CPU projections fit cleanly for primary W64 ladder within 10,680.125 CPU-s remaining; "
                "retaining secondary W32 full ladder would approach or breach cap depending on CI-01..10 & Tier 0 refs, "
                "so entire W32 secondary ladder is cleanly deferred pre-TUNE per Gate 00 mandate."
                if not include_w32 else "Sufficient capacity verified for both W64 and full W32 matched ladders."
            ),
        },
        "locked_executable_roster_w64": [
            "B2_LatestAuthFeedback",
            "B3_DecayedEvidence_Tuned",
            "B8_PublicBayesFilter",
            "PublicHistorySolver_Diag",
            "StaticClassifier",
            "Exact_B6_Frozen_Control",
            "B6_OnlineReadout_Tuned",
            "B6b_KeyDeltaSGD_Tuned",
            "R0_Plain_GRU_W64",
            "R1_Addressable_Fixed_GRU_W64",
            "CTM_Base_W64_T1",
            "CTM_Base_W64_T4",
            "CMM_MDisabled_W64_T4",
            "CMM_Ctrl_W64_T4",
            "CMM_MatchedFixedP_W64_T4",
            "PlasticCTM_FastP_W64_T4",
            "PlasticCTM_ZeroP_CI01",
        ],
        "source_hashes": {
            "fpi_0b1_models.py": hashlib.sha256((SCRIPT_DIR / "fpi_0b1_models.py").read_bytes()).hexdigest(),
            "fpi_0b1_full_models.py": hashlib.sha256((SCRIPT_DIR / "fpi_0b1_full_models.py").read_bytes()).hexdigest(),
            "run_fpi_0b1_gate00.py": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
        },
    }
    (EXP_0B_DIR / "STAGE-0B1-EXECUTION-MANIFEST.json").write_text(json.dumps(exec_manifest, indent=2), encoding="utf-8")

    print(f"[Gate00] ALL SERIAL-VS-BATCHED PARITY CHECKS PASSED! CPU={gate00_cpu:.2f}s Wall={gate00_wall:.2f}s IncRSS={end_rss - base_rss:.2f}MiB")
    print(f"  Projected W64 full={w64_full_est:.1f}s vs with W32={total_with_w32_est:.1f}s (Remain={REMAINING_CPU_S - gate00_cpu:.1f}s) -> W32_retained={include_w32}")


if __name__ == "__main__":
    main()
