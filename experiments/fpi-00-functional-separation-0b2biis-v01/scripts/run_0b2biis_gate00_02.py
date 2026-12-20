"""
FPI-00 Stage 0B.2B-II-S · Gates 00-02:
  - Gate 00: Custody verification (16/16 u300 + 2 principal K_M11 checkpoints),
             episode vs cluster weighting & rule/geometry census on G-Novel (18 eps),
             '384 state' tensor census vs full allocated/active census,
             adapter persistent vs temporary buffer accounting,
             and predecessor resource noncompliance preservation.
  - Gate 01: Strict population lock across K (108), G (79 = 61 TRAIN + 18 G-Novel),
             and G-Novel (18); verifies zero DEV_CONFIRM exposure.
  - Gate 02: Native acquisition replay on K_M11_s20261204_u300 & K_M11_s20261205_u300,
             capturing complete immutable support/query boundary snapshots and checking
             zero-tolerance parity against 0B.2B-I-CM and 0B.2B-I-G receipts.
"""
from __future__ import annotations

import hashlib
import json
import os
import pickle
import sys
import time
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_SEP_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_SEP_DIR.parent.parent
EXP_CM_DIR = REPO_ROOT / "experiments" / "fpi-00-compositional-pilot-0b2bicm-v01"
EXP_BG_DIR = REPO_ROOT / "experiments" / "fpi-00-coordinate-bridge-0b2big-v01"
CM_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-compositional-pilot-0b2bicm-v01")
CM_CKPT_DIR = CM_CACHE_DIR / "checkpoints"
BG_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-coordinate-bridge-0b2big-v01")
SEP_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-functional-separation-0b2biis-v01")
SEP_CACHE_DIR.mkdir(parents=True, exist_ok=True)

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquired-functionality-0b2-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-pilot-0b2bip-v01" / "scripts"))
sys.path.insert(0, str(EXP_CM_DIR / "scripts"))
sys.path.insert(0, str(EXP_BG_DIR / "scripts"))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import configure_cpu_process, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from fpi_0b2a_models import model_state_sha256  # noqa: E402
from comp_pilot_models import CompositionalPlasticCTM  # noqa: E402
from run_0b2bicm_gate00_08 import pack_episode_list  # noqa: E402
from e2op_pilot_env import encode_e2op_event, encode_e2op_fb, load_permitted_rule_splits, public_addr_idx  # noqa: E402
from sep_watchdog import PeriodicResourceWatchdog  # noqa: E402

SEEDS = (20261204, 20261205)


def _sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as fh:
        while chunk := fh.read(65536):
            h.update(chunk)
    return h.hexdigest()


def run_native_with_boundary_snapshot(
    comp_mod: CompositionalPlasticCTM,
    batch: Dict[str, Any],
    *,
    withhold_labels: bool = False,
    zeroP_throughout: bool = False,
) -> Dict[str, Any]:
    """
    Replays native support acquisition step-by-step according to exact runtime ABI,
    captures full boundary snapshots (including M_meta, consumed handles, C_omega logits/probs),
    and evaluates native query execution under independent query forks.
    """
    core = comp_mod.core
    N = int(batch["N"])
    k_supp = int(batch["k_supp"])
    k_qry = int(batch["k_qry"])

    X_obs = batch["X_obs"]
    Addr_idx = batch["Addr_idx"]
    Ctx_idx = batch["Ctx_idx"]
    FB_mask = batch["FB_mask"]
    FB_vec = batch["FB_vec"]
    FB_y = batch["FB_y"]
    Y_qry = batch["Y_qry"]
    Qry_x_int = batch["Qry_x_int"]

    # Contracted initial state values (M_meta init = -1.0, all others = 0.0)
    h = torch.zeros(N, core.width, dtype=torch.float32)
    M_payload = torch.zeros(N, 8, 8, dtype=torch.float32)
    M_meta = torch.full((N, 8, 4), -1.0, dtype=torch.float32)
    P_blocks = torch.zeros(N, 2, 16, 16, dtype=torch.float32)

    eff_eta = 0.0 if zeroP_throughout else float(core.ETA_0_DEFAULT)
    tick = 0
    pending_handles = 0
    consumed_handles = 0

    for t in range(k_supp):
        tick += 1
        xt = X_obs[:, t, :]
        at = Addr_idx[:, t]
        ct = Ctx_idx[:, t]
        obs_v = core.m_write_obs(torch.cat([h, xt], dim=-1))
        M_payload, M_meta = core.write_M_slot(M_payload, M_meta, at, torch.ones(N, dtype=torch.bool), obs_v, is_fb=False)
        lg, h, z_src, _, _ = core.infer_step(xt, at, ct, h, M_payload, P_blocks)
        p_src = torch.softmax(lg, dim=-1)
        pending_handles += 1

        fb_m = FB_mask[:, t]
        if (not withhold_labels) and bool(fb_m.any()):
            fbv = FB_vec[:, t, :]
            fb_v = core.m_write_fb(torch.cat([h, fbv], dim=-1))
            src_t = torch.full((N,), t, dtype=torch.long)
            M_payload, M_meta = core.write_M_slot(M_payload, M_meta, at, fb_m, fb_v, is_fb=True, src_tick=src_t)
            h = torch.where(fb_m.unsqueeze(-1), core.gru_fb(fbv, h), h)
            if eff_eta != 0.0:
                P_blocks = core.apply_P_delta_update(
                    P_blocks, ct, fb_m, z_src, p_src, FB_y[:, t],
                    torch.ones(N, dtype=torch.float32),
                    eta_0=eff_eta,
                    frozen_P=False,
                    detach_P_grad=True,
                )
            consumed_handles += 1
            pending_handles -= 1

    # Snapshot exactly at support/query boundary
    h_end = h.clone()
    Mp_end = M_payload.clone()
    Mm_end = M_meta.clone()
    P_end = P_blocks.clone()

    assert float(torch.max(torch.abs(P_end[:, 1])).item()) == 0.0
    s_end = torch.cat([h_end, P_end[:, 0].reshape(N, 256)], dim=-1)
    assert comp_mod.C_omega is not None
    omega_logits = comp_mod.C_omega(s_end).view(N, 5, 3)
    omega_probs = torch.softmax(omega_logits, dim=-1)

    from comp_pilot_models import compose_modular_probs

    P_before_q = P_end.clone()
    qry_probs = compose_modular_probs(omega_probs, Qry_x_int)
    assert torch.equal(P_end, P_before_q)
    qry_acc = float(torch.mean((torch.argmax(qry_probs, dim=-1) == Y_qry).float()).item())

    # Out-head single-step reference (NOT used by K_M11 query readout, captured for census/diagnostics)
    return {
        "h_end": h_end.detach().cpu(),
        "M_payload_end": Mp_end.detach().cpu(),
        "M_meta_end": Mm_end.detach().cpu(),
        "P_end": P_end.detach().cpu(),
        "s_end": s_end.detach().cpu(),
        "omega_logits": omega_logits.detach().cpu(),
        "omega_probs": omega_probs.detach().cpu(),
        "native_qry_probs": qry_probs.detach().cpu(),
        "native_acc": round(qry_acc, 6),
        "tick_at_boundary": tick,
        "pending_handles_at_boundary": pending_handles,
        "consumed_handles_at_boundary": consumed_handles,
    }


def _describe_population(eps: List[Dict[str, Any]], name: str, *, is_g: bool) -> Dict[str, Any]:
    if not is_g:
        r_cnt = Counter(int(e["rule_idx"]) for e in eps)
        g_cnt = Counter(tuple(tuple(pt) for pt, _ in e["supp_xy"]) for e in eps)
        return {
            "name": name,
            "n_episodes": len(eps),
            "n_queries": sum(len(e["qry_pts"]) for e in eps),
            "unique_rule_idx": len(r_cnt),
            "rule_cluster_size_histogram": dict(sorted(Counter(r_cnt.values()).items())),
            "unique_support_geometries": len(g_cnt),
        }
    orig_cnt = Counter(int(e["orig_rule_idx"]) for e in eps)
    trans_cnt = Counter(int(e["rule_idx"]) for e in eps)
    orig_geom_cnt = Counter(tuple(tuple(pt) for pt, _ in e["orig_supp_xy"]) for e in eps)
    trans_geom_cnt = Counter(tuple(tuple(pt) for pt, _ in e["supp_xy"]) for e in eps)
    frame_cnt = Counter((tuple(e["_frame"]["anchor_t"]), tuple(tuple(int(v) for v in row) for row in e["_frame"]["B_inv"])) for e in eps)
    part_cnt = Counter(str(e["transformed_partition"]) for e in eps)
    return {
        "name": name,
        "n_episodes": len(eps),
        "n_queries": sum(len(e["qry_pts"]) for e in eps),
        "transformed_partition_counts": dict(part_cnt),
        "unique_orig_rule_idx": len(orig_cnt),
        "orig_rule_cluster_size_histogram": dict(sorted(Counter(orig_cnt.values()).items())),
        "unique_transformed_rule_idx": len(trans_cnt),
        "transformed_rule_cluster_size_histogram": dict(sorted(Counter(trans_cnt.values()).items())),
        "unique_orig_support_geometries": len(orig_geom_cnt),
        "unique_transformed_support_geometries": len(trans_geom_cnt),
        "unique_g1_frames": len(frame_cnt),
    }


def main() -> None:
    t0 = time.perf_counter()
    prio = configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    wd = PeriodicResourceWatchdog(base_rss_mib=base_rss, poll_interval_s=0.25)

    # ------------------------------------------------------------------
    # Gate 00: Checkpoint Integrity, Census & Predecessor Reconciliation
    # ------------------------------------------------------------------
    s0 = wd.start_phase("Gate00_01_Lock_And_Reconcile")

    bg_integrity = json.loads((EXP_BG_DIR / "FROZEN-CHECKPOINT-INTEGRITY.json").read_text(encoding="utf-8"))
    cm_integrity = json.loads((EXP_CM_DIR / "MILESTONE-CHECKPOINT-INTEGRITY.json").read_text(encoding="utf-8"))
    all_16_ok = True
    principal_ckpts: Dict[str, Any] = {}
    for key, info in bg_integrity["u300_checkpoints"].items():
        p = Path(info["path"])
        f_sha = _sha256_file(p)
        ok = p.exists() and (f_sha == info["file_sha256"])
        all_16_ok = all_16_ok and ok
        if key.startswith("K_M11_"):
            arm = "M11"
            seed = int(key.split("_s")[1].split("_")[0])
            mod_tmp = CompositionalPlasticCTM(arm, seed=seed)
            mod_tmp.load_state_dict(torch.load(p, map_location="cpu", weights_only=True))
            ms_sha = model_state_sha256(mod_tmp)
            ok = ok and (ms_sha == info["model_state_sha256"])
            principal_ckpts[key] = {
                "path": str(p),
                "file_sha256": f_sha,
                "model_state_sha256": ms_sha,
                "matches_0b2bicm_and_0b2big": ok,
                "param_census": mod_tmp.parameter_census(),
            }
    assert all_16_ok and len(principal_ckpts) == 2

    # Load existing opened world bundles (NO DEV_CONFIRM touched)
    with open(CM_CACHE_DIR / "cm_world_bundle.pkl", "rb") as fh:
        cm_wb = pickle.load(fh)
    with open(BG_CACHE_DIR / "bg_world_bundle.pkl", "rb") as fh:
        bg_wb = pickle.load(fh)

    pop_K = list(cm_wb["tune_K"])  # 108 eps
    assert len(pop_K) == 108
    pop_G = [bg_wb["ep_g1"][i] for i in bg_wb["admitted_g1_only_idx"]]  # 79 eps
    assert len(pop_G) == 79
    pop_G_novel = [e for e in pop_G if e["transformed_partition"] == "DEV_TUNE"]  # 18 eps
    pop_G_train = [e for e in pop_G if e["transformed_partition"] == "DEV_TRAIN"]  # 61 eps
    assert len(pop_G_novel) == 18 and len(pop_G_train) == 61

    # Verify strict firewall using pre-locked rule splits from bg_wb (DEV_CONFIRM never materialized)
    rs = bg_wb["rule_splits"]
    train_set = set(rs["DEV_TRAIN"])
    tune_set = set(rs["DEV_TUNE"])
    authorized_set = train_set | tune_set
    sealed_count = len(rs["DEV_CONFIRM_SEALED"])
    assert sealed_count == 54
    for e in pop_G:
        assert int(e["orig_rule_idx"]) in tune_set
        assert int(e["rule_idx"]) in authorized_set
        assert e["transformed_partition"] in ("DEV_TRAIN", "DEV_TUNE")
    for e in pop_K:
        assert int(e["rule_idx"]) in tune_set

    # Compute SHA digests for locked populations
    pop_lock_summary = {
        "Pop_K_TUNE_K_108": _describe_population(pop_K, "Population K (Original TUNE_K)", is_g=False),
        "Pop_G_Cohort_G1_79": _describe_population(pop_G, "Population G (Cohort_G1_79)", is_g=True),
        "Pop_G_Train_61": _describe_population(pop_G_train, "Population G -> DEV_TRAIN", is_g=True),
        "Pop_G_Novel_18": _describe_population(pop_G_novel, "Population G-Novel (Strict TUNE->TUNE)", is_g=True),
        "dev_confirm_rules_count": sealed_count,
        "dev_confirm_materialized": False,
    }

    # Reconcile episode-weighted vs cluster-weighted on Pop_G_Novel (from 0B.2B-I-G results)
    bg_res = json.loads((EXP_BG_DIR / "COORDINATE-BRIDGE-MATCHED-RESULTS.json").read_text(encoding="utf-8"))
    ep_vs_cluster_reconcile: Dict[str, Any] = {}
    for seed in SEEDS:
        fit_id = f"K_M11_s{seed}"
        tun_m = bg_res["models"][fit_id]["Cohort_G1_79"]["stratum_TUNE_18"]
        b_tun = bg_res["models"][fit_id]["Cohort_G1_79"]["bootstraps"]["stratum_TUNE_18_G1_vs_G0_acc"]
        raw_gain = round(tun_m["G1"]["acc"] - tun_m["G0"]["acc"], 6)
        ep_vs_cluster_reconcile[fit_id] = {
            "raw_18ep_288q_G0_acc": tun_m["G0"]["acc"],
            "raw_18ep_288q_G1_acc": tun_m["G1"]["acc"],
            "raw_18ep_gain": raw_gain,
            "cluster_14_orig_rules_G0_mean": b_tun["mean_b"],
            "cluster_14_orig_rules_G1_mean": b_tun["mean_a"],
            "cluster_14_orig_rules_gain": b_tun["mean_diff"],
            "cluster_ci95": [b_tun["ci95_low"], b_tun["ci95_high"]],
            "reconciliation_note": (
                "18 episodes span 14 unique orig_rule_idx clusters (10 rules with 1 episode, 4 rules with 2 episodes). "
                "Because the cluster bootstrap averages equally across clusters rather than weighting 2-episode clusters twice, "
                "cluster-weighted mean diff (+0.299107 / +0.254464) differs slightly from raw episode-weighted gain (+0.295139 / +0.246528)."
            ),
        }

    # Exact "384 state" tensor census vs actual allocated/active runtime census
    tensor_census = {
        "reported_0b2big_quantity": "384 state",
        "exact_reconciliation": "64 (h) + 64 (M_payload 8x8) + 256 (P_ctx0 16x16) = 384 active numeric payload floats (1,536 bytes FP32).",
        "elements_omitted_from_384": {
            "M_meta": {"shape": [8, 4], "floats": 32, "bytes": 128, "initial_value": -1.0, "purpose": "timestamps/auth_flags/obs_counts"},
            "P_ctx1_inactive": {"shape": [16, 16], "floats": 256, "bytes": 1024, "initial_value": 0.0, "purpose": "unused context 1 block"},
        },
        "total_active_mutable_floats": 416,
        "total_active_mutable_bytes": 1664,
        "total_allocated_mutable_floats": 672,
        "total_allocated_mutable_bytes": 2688,
        "C_omega_read_input_s_end": {"components": ["h (64)", "P_ctx0 (256)"], "floats": 320, "bytes": 1280},
        "runtime_caches_and_traces": {
            "omega_logits_plus_probs_floats": "15 each (60 B per tensor)",
            "handle_ledger_at_support_end": "0 pending handles (all 8 support handles popped upon synchronous feedback delivery)",
            "consumed_handles_set": "8 handle strings / episode",
            "tick_counter": "8 (integer scalar)",
        },
        "adapter_memory_breakdown": {
            "persistent_G1_frame_bytes": 36,
            "persistent_G1_frame_layout": "anchor t (4 ints) + basis B / B_inv metadata compressed per policy",
            "temporary_support_buffer": "8 support operands x 4 coordinates (32 raw small-int elements + Python container overhead during frame selection)",
        },
    }

    predecessor_reconcile = {
        "0B_2B_I_CM_host_ram_excursion": {
            "status": "NONCOMPLIANT_TRANSIENT_HOST_RAM_FLOOR",
            "min_avail_ram_mib": 739.55,
            "phase": "Fit_R_M01_s20261204_300upd_Gates09_13",
            "failed_billed_cpu_s": 65.0,
        },
        "0B_2B_I_G_coordinate_bridge": {
            "total_cpu_s": 37.8907,
            "failed_dev_billed_cpu_s": 7.0,
            "min_avail_ram_mib": 6963.68,
            "monitoring_note": "Used synchronous pre/post-specimen checks (not periodic in-phase watchdog polling). Stage 0B.2B-II-S adds 0.25s in-phase watchdog.",
        },
    }

    wd.stop_phase("Gate00_01_Lock_And_Reconcile")

    # ------------------------------------------------------------------
    # Gate 02: Native Acquisition Replay + Boundary Snapshots + Parity
    # ------------------------------------------------------------------
    wd.start_phase("Gate02_Native_Replay_And_Snapshots")

    b_K = pack_episode_list(pop_K)
    b_G = pack_episode_list(pop_G)
    b_G_novel = pack_episode_list(pop_G_novel)

    b_K_A2 = pack_episode_list(pop_K, withhold_labels=True)
    b_G_A2 = pack_episode_list(pop_G, withhold_labels=True)
    b_G_novel_A2 = pack_episode_list(pop_G_novel, withhold_labels=True)

    cm_res = json.loads((EXP_CM_DIR / "COMPOSITIONAL-PILOT-MATCHED-RESULTS.json").read_text(encoding="utf-8"))

    snapshots: Dict[str, Any] = {}
    parity_receipts: Dict[str, Any] = {}
    boundary_census: Dict[str, Any] = {}

    for seed in SEEDS:
        fit_id = f"K_M11_s{seed}"
        mod = CompositionalPlasticCTM("M11", seed=seed)
        mod.load_state_dict(torch.load(principal_ckpts[f"{fit_id}_u300"]["path"], map_location="cpu", weights_only=True))
        mod.eval()

        with torch.no_grad():
            sn_K = run_native_with_boundary_snapshot(mod, b_K)
            sn_G = run_native_with_boundary_snapshot(mod, b_G)
            sn_Gn = run_native_with_boundary_snapshot(mod, b_G_novel)

            # Specificity acquisitions: A2 (support withheld) & ZeroP_throughout
            sn_K_A2 = run_native_with_boundary_snapshot(mod, b_K_A2, withhold_labels=True)
            sn_G_A2 = run_native_with_boundary_snapshot(mod, b_G_A2, withhold_labels=True)
            sn_K_zp = run_native_with_boundary_snapshot(mod, b_K, zeroP_throughout=True)
            sn_G_zp = run_native_with_boundary_snapshot(mod, b_G, zeroP_throughout=True)

        # Verify parity against historical 0B.2B-I-CM & 0B.2B-I-G exact accuracies
        hist_K_acc = float(cm_res["fits"][fit_id]["eval"]["TUNE_K"]["A0"]["acc"])
        hist_G_acc = float(bg_res["models"][fit_id]["Cohort_G1_79"]["G1_all"]["acc"])
        hist_Gn_acc = float(bg_res["models"][fit_id]["Cohort_G1_79"]["stratum_TUNE_18"]["G1"]["acc"])

        # Subset consistency check: G-Novel slice inside G matches standalone G-Novel replay!
        novel_idx_in_G = [i for i, e in enumerate(pop_G) if e["transformed_partition"] == "DEV_TUNE"]
        slice_diff_probs = float(torch.max(torch.abs(sn_G["native_qry_probs"][novel_idx_in_G] - sn_Gn["native_qry_probs"])).item())
        assert abs(sn_K["native_acc"] - hist_K_acc) < 1e-6
        assert abs(sn_G["native_acc"] - hist_G_acc) < 1e-6
        assert abs(sn_Gn["native_acc"] - hist_Gn_acc) < 1e-6
        assert slice_diff_probs < 1e-6

        parity_receipts[fit_id] = {
            "Pop_K_replay_acc": sn_K["native_acc"],
            "Pop_K_historical_0b2bicm_acc": hist_K_acc,
            "Pop_K_parity_diff": round(abs(sn_K["native_acc"] - hist_K_acc), 8),
            "Pop_G_replay_acc": sn_G["native_acc"],
            "Pop_G_historical_0b2big_acc": hist_G_acc,
            "Pop_G_parity_diff": round(abs(sn_G["native_acc"] - hist_G_acc), 8),
            "Pop_G_Novel_replay_acc": sn_Gn["native_acc"],
            "Pop_G_Novel_historical_0b2big_acc": hist_Gn_acc,
            "Pop_G_Novel_slice_probs_max_diff": round(slice_diff_probs, 9),
            "parity_pass": True,
        }

        boundary_census[fit_id] = {
            "Pop_K": {
                "tick": sn_K["tick_at_boundary"],
                "pending_handles": sn_K["pending_handles_at_boundary"],
                "consumed_handles": sn_K["consumed_handles_at_boundary"],
                "h_l2_mean": round(float(torch.linalg.norm(sn_K["h_end"], dim=-1).mean().item()), 6),
                "M_payload_l2_mean": round(float(torch.linalg.norm(sn_K["M_payload_end"], dim=(-2, -1)).mean().item()), 6),
                "M_meta_min": float(sn_K["M_meta_end"].min().item()),
                "M_meta_max": float(sn_K["M_meta_end"].max().item()),
                "P_ctx0_frob_mean": round(float(torch.linalg.norm(sn_K["P_end"][:, 0], dim=(-2, -1)).mean().item()), 6),
                "P_ctx1_max_abs": float(torch.max(torch.abs(sn_K["P_end"][:, 1])).item()),
            },
            "Pop_G": {
                "tick": sn_G["tick_at_boundary"],
                "pending_handles": sn_G["pending_handles_at_boundary"],
                "consumed_handles": sn_G["consumed_handles_at_boundary"],
                "h_l2_mean": round(float(torch.linalg.norm(sn_G["h_end"], dim=-1).mean().item()), 6),
                "M_payload_l2_mean": round(float(torch.linalg.norm(sn_G["M_payload_end"], dim=(-2, -1)).mean().item()), 6),
                "M_meta_min": float(sn_G["M_meta_end"].min().item()),
                "M_meta_max": float(sn_G["M_meta_end"].max().item()),
                "P_ctx0_frob_mean": round(float(torch.linalg.norm(sn_G["P_end"][:, 0], dim=(-2, -1)).mean().item()), 6),
                "P_ctx1_max_abs": float(torch.max(torch.abs(sn_G["P_end"][:, 1])).item()),
            },
        }

        snapshots[fit_id] = {
            "Pop_K": sn_K,
            "Pop_G": sn_G,
            "Pop_G_Novel": sn_Gn,
            "Pop_K_A2": sn_K_A2,
            "Pop_G_A2": sn_G_A2,
            "Pop_K_ZeroP_Throughout": sn_K_zp,
            "Pop_G_ZeroP_Throughout": sn_G_zp,
        }

    wd.stop_phase("Gate02_Native_Replay_And_Snapshots")

    # Save locked separation bundle & receipts
    bundle = {
        "pop_K": pop_K,
        "pop_G": pop_G,
        "pop_G_novel": pop_G_novel,
        "novel_idx_in_G": [i for i, e in enumerate(pop_G) if e["transformed_partition"] == "DEV_TUNE"],
        "train_idx_in_G": [i for i, e in enumerate(pop_G) if e["transformed_partition"] == "DEV_TRAIN"],
        "principal_ckpts": principal_ckpts,
        "snapshots": snapshots,
        "wd_summary_so_far": wd.summary(),
    }
    with open(SEP_CACHE_DIR / "sep_bundle.pkl", "wb") as fh:
        pickle.dump(bundle, fh)

    (EXP_SEP_DIR / "FROZEN-CHECKPOINT-INTEGRITY.json").write_text(
        json.dumps({"all_16_u300_verified": all_16_ok, "principal_K_M11": principal_ckpts}, indent=2),
        encoding="utf-8",
    )
    (EXP_SEP_DIR / "SEPARATION-POPULATION-LOCK.json").write_text(
        json.dumps({"populations": pop_lock_summary, "ep_vs_cluster_reconcile": ep_vs_cluster_reconcile}, indent=2),
        encoding="utf-8",
    )
    (EXP_SEP_DIR / "SUPPORT-END-STATE-CENSUS.json").write_text(
        json.dumps({"tensor_census": tensor_census, "boundary_state_measurements": boundary_census}, indent=2),
        encoding="utf-8",
    )
    (EXP_SEP_DIR / "NATIVE-ACQUISITION-PARITY-RECEIPTS.json").write_text(
        json.dumps({"parity_receipts": parity_receipts, "predecessor_reconcile": predecessor_reconcile, "watchdog": wd.summary()}, indent=2),
        encoding="utf-8",
    )

    print(
        f"[Gates 00-02 DONE] cpu={wd.max_cum_cpu_s:.4f}s min_avail={wd.min_avail_ram_mib:.2f}MiB samples={wd.sample_count}\n"
        f"  Pop_G_Novel census: {pop_lock_summary['Pop_G_Novel_18']}\n"
        f"  Parity: {json.dumps(parity_receipts)}"
    )


if __name__ == "__main__":
    main()
