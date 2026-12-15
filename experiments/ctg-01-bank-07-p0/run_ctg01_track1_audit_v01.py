#!/usr/bin/env python3
"""Track 1 — CTG-01 5,669-Edge Dataset Audit & Canonical Pre-Eval Feature Builder.

Strictly DEV-only. Zero access to 128 sealed JEV histories, R3 evaluation panel,
retired FF-LFM3 terminal partitions, or Neon heldout/validation/witness splits.
"""
from __future__ import annotations

import ctypes
import hashlib
import json
import math
import re
import time
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
import torch

JEV_D2_PATH = Path(r"D:\kammi-preservation\jev-l1-stage-b-v03\lane-2b-1-phase-d2-results-v01\ctg-dev-edges-v01.jsonl")
JEV_D3_PATH = Path(r"D:\kammi-preservation\jev-l1-stage-b-v03\lane-2b-1-phase-d3-results-v01\ctg-dev-edges-d3-v01.jsonl")
LFM3_EDGES_PATH = Path(r"D:\kammi-preservation\forge-lfm3-00-refinement-v01\ctg-lfm3-00-edges-v01.jsonl")
LFM3_FROZEN_NPZ = Path(r"C:\code land\clean-rust\experiments\neon-standalone\d3_cache\d3a_LFM3_Frozen.npz")
LFM3_EDIT_PT = Path(r"D:\kammi-preservation\forge-lfm3-00-refinement-v01\frozen-intervention-surface1-v01.pt")
NEON_TEACH_DIR = Path(r"C:\code land\clean-rust\experiments\neon-standalone\d3_teaching_data")

OUT_DIR = Path(r"D:\kammi-preservation\ctg-01-bank-07-p0-v01")
AUDIT_REPORT_PATH = OUT_DIR / "ctg-01-audit-report-v01.json"
CANONICAL_TABLE_PATH = OUT_DIR / "ctg-01-canonical-table-v01.json"


class PROCESS_MEMORY_COUNTERS(ctypes.Structure):
    _fields_ = [
        ("cb", ctypes.c_ulong),
        ("PageFaultCount", ctypes.c_ulong),
        ("PeakWorkingSetSize", ctypes.c_size_t),
        ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
        ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t),
        ("PeakPagefileUsage", ctypes.c_size_t),
    ]


_K32 = ctypes.WinDLL("kernel32", use_last_error=True)
_PSAPI = ctypes.WinDLL("psapi", use_last_error=True)
_K32.GetCurrentProcess.restype = ctypes.c_void_p
_PSAPI.GetProcessMemoryInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(PROCESS_MEMORY_COUNTERS), ctypes.c_ulong]
_PSAPI.GetProcessMemoryInfo.restype = ctypes.c_int


def get_process_memory_mib() -> dict:
    pmc = PROCESS_MEMORY_COUNTERS()
    pmc.cb = ctypes.sizeof(pmc)
    ok = _PSAPI.GetProcessMemoryInfo(_K32.GetCurrentProcess(), ctypes.byref(pmc), pmc.cb)
    if not ok:
        raise RuntimeError(f"GetProcessMemoryInfo failed: {ctypes.get_last_error()}")
    rss = round(pmc.WorkingSetSize / (1024**2), 3)
    peak = round(pmc.PeakWorkingSetSize / (1024**2), 3)
    assert rss > 10.0 and peak >= rss, f"Invalid memory telemetry: rss={rss}, peak={peak}"
    return {"method": "psapi.GetProcessMemoryInfo", "rss_mib": rss, "peak_rss_mib": peak}


def ensure_dev_only_path(path: Path) -> None:
    low = str(path).lower()
    for bad in ("terminal", "held_out", "heldout", "witness", "ff-wtns", "validation", "r3_eval"):
        if bad in low:
            raise RuntimeError(f"Custody guard triggered: refused protected path {path}")


def verify_writable_dir(path: Path) -> None:
    path.mkdir(parents=True, exist_ok=True)
    probe = path / ".writable_probe"
    probe.write_text("ok\n", encoding="utf-8")
    probe.unlink()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def parse_host_id(node_id: str | None) -> str | None:
    if node_id is None:
        return None
    m = re.search(r"jev:seed-(\d+)", node_id)
    if m:
        return f"jev_seed_{m.group(1)}"
    # LFM3 IDs like A1-Linear-s404, A1-SmallMLP-s101, Recip-BlockTanh-s404
    return f"lfm3_{node_id}"


def classify_operator_family(source: str, arm: str) -> str:
    if source == "LFM3_00":
        return "LFM3_Refinement"
    if arm in ("Unmodified-HALF", "Oracle-ONE_X"):
        return "JEV_Baseline_Oracle"
    if arm.startswith("R1-") and arm not in ("R1-randSubspace-k8", "R1-negSign-k8"):
        return "JEV_SameSeed_R1"
    if arm in ("R2-TopNorm-k4", "R2-TopNorm-k8", "R2-TopRaw-k8", "R2-GenEligPair-k8", "R2-Cyclic-k4", "R2-Cyclic-k8"):
        return "JEV_CrossSeed_R2_Subspace"
    if arm in ("Recip-SupRidge-MLP0", "FT-MLP0-LoRA8", "FT-FullHead", "D3-E-DirectFT"):
        return "JEV_Direct_FT_Ridge"
    if arm.startswith("D3-A-") or arm.startswith("D3-B-") or arm.startswith("D3-C-") or arm.startswith("D3-D-"):
        return "JEV_D3_FullHead_Transport"
    if arm.startswith("Dose-"):
        return "JEV_D3_DoseBounded"
    if "Rand" in arm or "Neg" in arm or "rand" in arm or "neg" in arm or "JointNeg" in arm:
        return "JEV_Negative_Controls"
    raise ValueError(f"Unclassified operator arm: {source} / {arm}")


def compute_lfm3_w1_w6_structural_contract() -> dict:
    """Compute E_diff and E_prod strictly on W1..W6 raw coordinates (zero W9..W10 contact)."""
    ensure_dev_only_path(LFM3_FROZEN_NPZ)
    ensure_dev_only_path(LFM3_EDIT_PT)
    z = np.load(LFM3_FROZEN_NPZ)
    tr_raw = z["tr_sp"].astype(np.float64)  # (1188, 8192), strictly W1..W6!
    hq0 = tr_raw[:, 0:2048]
    hd0 = tr_raw[:, 2048:4096]
    hdiff0 = tr_raw[:, 4096:6144]
    hprod0 = tr_raw[:, 6144:8192]

    e_diff_before = float(np.mean(np.linalg.norm(hdiff0 - (hq0 - hd0), axis=1)))
    e_prod_before = float(np.mean(np.linalg.norm(hprod0 - (hq0 * hd0), axis=1)))
    assert e_diff_before < 1e-4, f"Unexpected W1..W6 E_diff baseline: {e_diff_before}"
    assert e_prod_before < 1e-4, f"Unexpected W1..W6 E_prod baseline: {e_prod_before}"

    rms_diff0 = float(np.mean(np.linalg.norm(hdiff0, axis=1)))
    rms_prod0 = float(np.mean(np.linalg.norm(hprod0, axis=1)))

    # Invert W1..W6 scaler after applying standalone frozen edit
    s_mean = tr_raw.mean(axis=0, keepdims=True)
    s_std = np.where(tr_raw.std(axis=0, keepdims=True) < 1e-6, 1.0, tr_raw.std(axis=0, keepdims=True))
    x_tr = np.clip((tr_raw - s_mean) / s_std, -8.0, 8.0)

    ckpt = torch.load(LFM3_EDIT_PT, map_location="cpu", weights_only=False)
    V = ckpt["V"].numpy().astype(np.float64)
    U_norm = ckpt["U_norm"].numpy().astype(np.float64)
    alpha = float(ckpt["alpha"])

    def _measure_sign(sign: float) -> dict:
        if sign == 0.0:
            x_ed = x_tr
        else:
            x_ed = x_tr + (sign * alpha) * ((x_tr @ V) @ U_norm.T)
        h_raw_ed = x_ed * s_std + s_mean
        hq = h_raw_ed[:, 0:2048]
        hd = h_raw_ed[:, 2048:4096]
        hdiff = h_raw_ed[:, 4096:6144]
        hprod = h_raw_ed[:, 6144:8192]
        ed_l2 = float(np.mean(np.linalg.norm(hdiff - (hq - hd), axis=1)))
        ep_l2 = float(np.mean(np.linalg.norm(hprod - (hq * hd), axis=1)))
        return {
            "e_diff_l2_w1_w6": round(ed_l2, 6),
            "e_prod_l2_w1_w6": round(ep_l2, 6),
            "e_diff_rel_w1_w6": round(ed_l2 / max(rms_diff0, 1e-8), 6),
            "e_prod_rel_w1_w6": round(ep_l2 / max(rms_prod0, 1e-8), 6),
        }

    return {
        "split_used": "W1..W6_train_only (n=1188, ZERO W9..W10 contact)",
        "baseline_unmodified": {
            "e_diff_l2_w1_w6": round(e_diff_before, 8),
            "e_prod_l2_w1_w6": round(e_prod_before, 8),
            "mean_hdiff_norm": round(rms_diff0, 4),
            "mean_hprod_norm": round(rms_prod0, 4),
        },
        "A4_or_A3_MLP_Donor_pos_alpha0.05": _measure_sign(1.0),
        "A6_NegSign_MLP_Donor_neg_alpha0.05": _measure_sign(-1.0),
        "A7_Zero_Identity_alpha0.00": _measure_sign(0.0),
    }


def audit_lfm3_teaching_splits() -> dict:
    res = {}
    for split in ("train", "dev_select", "internal_transfer_test"):
        p = NEON_TEACH_DIR / f"s02d3_teaching_{split}.json"
        ensure_dev_only_path(p)
        items = json.loads(p.read_text(encoding="utf-8"))["items"]
        res[split] = {
            "n_items": len(items),
            "worlds": sorted({it["world"] for it in items}),
            "transformation_families": sorted({it["transformation_family"] for it in items}),
            "template_families": sorted({it["template_family"] for it in items}),
        }
    w_tr = set(res["train"]["worlds"])
    w_dv = set(res["dev_select"]["worlds"])
    w_te = set(res["internal_transfer_test"]["worlds"])
    f_tr = set(res["train"]["transformation_families"])
    f_te = set(res["internal_transfer_test"]["transformation_families"])
    return {
        "splits": res,
        "world_disjoint_across_all_3_splits": len(w_tr & w_dv) == 0 and len(w_tr & w_te) == 0 and len(w_dv & w_te) == 0,
        "transformation_family_disjoint_train_vs_test": len(f_tr & f_te) == 0,
        "shared_transformation_families_count": len(f_tr & f_te),
    }


def main() -> int:
    t0 = time.perf_counter()
    verify_writable_dir(OUT_DIR)
    mem_start = get_process_memory_mib()
    for p in (JEV_D2_PATH, JEV_D3_PATH, LFM3_EDGES_PATH):
        ensure_dev_only_path(p)
        assert p.exists(), f"Missing CTG source: {p}"

    d2_rows = [json.loads(ln) for ln in JEV_D2_PATH.read_text(encoding="utf-8").splitlines()]
    d3_rows = [json.loads(ln) for ln in JEV_D3_PATH.read_text(encoding="utf-8").splitlines()]
    lfm_rows = [json.loads(ln) for ln in LFM3_EDGES_PATH.read_text(encoding="utf-8").splitlines()]

    assert len(d2_rows) == 2696, len(d2_rows)
    assert len(d3_rows) == 2902, len(d3_rows)
    assert len(lfm_rows) == 71, len(lfm_rows)

    for r in d2_rows + d3_rows:
        assert r["dependency_boundary"]["held_out_checkpoints_opened_or_bound"] is False
        assert r["dependency_boundary"]["r3_evaluation_panel_opened"] is False
    for r in lfm_rows:
        assert r["exposure_status"] == "dev_lfm3_00_sanity"
        assert r["dependency_boundary"]["zero_neon_contact"] is True
        assert r["dependency_boundary"]["retired_ff_lfm3_terminal_opened"] is False
        assert r["dependency_boundary"]["jev_128_sealed_opened"] is False
        assert r["dependency_boundary"]["r3_eval_panel_opened"] is False

    lfm3_struct = compute_lfm3_w1_w6_structural_contract()
    lfm3_splits = audit_lfm3_teaching_splits()

    # -------------------------------------------------------------------------
    # STAGE-TAGGED SCHEMA DEFINITION (STRICT BBT-M02 QUARANTINE)
    # -------------------------------------------------------------------------
    FEATURE_STAGE = {
        # PRE_COMPILE
        "dose_alpha": "PRE_COMPILE",
        "rank_k": "PRE_COMPILE",
        "is_negative_sign": "PRE_COMPILE",
        "is_random_control": "PRE_COMPILE",
        "is_same_seed": "PRE_COMPILE",
        "n_edited_layers": "PRE_COMPILE",
        "rec_stratum_weak": "PRE_COMPILE",
        "rec_denom_src": "PRE_COMPILE",
        "rec_S_norm_src": "PRE_COMPILE",
        "rec_rms_src": "PRE_COMPILE",
        "don_src_S_norm_delta": "PRE_COMPILE",
        "don_src_nll_delta": "PRE_COMPILE",
        "align_cos_proc": "PRE_COMPILE",
        "align_cos_pre_proc": "PRE_COMPILE",
        "align_cos_perm": "PRE_COMPILE",
        "gelu_non_equiv_rel": "PRE_COMPILE",
        "lfm3_pre_gap_6h_f1_pp": "PRE_COMPILE",
        "pre_headroom_z": "PRE_COMPILE",
        # POST_COMPILE_PRE_EVAL
        "src_u_rel_mse": "POST_COMPILE_PRE_EVAL",
        "src_l_rel_mse": "POST_COMPILE_PRE_EVAL",
        "rel_weight_edit_norm": "POST_COMPILE_PRE_EVAL",
        "mlp0_edit_norm": "POST_COMPILE_PRE_EVAL",
        "mlp2_edit_norm": "POST_COMPILE_PRE_EVAL",
        "proj_edit_norm": "POST_COMPILE_PRE_EVAL",
        "src_fit_gain_raw": "POST_COMPILE_PRE_EVAL",
        "src_fit_gain_norm": "POST_COMPILE_PRE_EVAL",
        "src_fit_nll_delta": "POST_COMPILE_PRE_EVAL",
        "src_fit_brier_delta": "POST_COMPILE_PRE_EVAL",
        "src_fit_acc_delta": "POST_COMPILE_PRE_EVAL",
        "src_fit_rms_ratio": "POST_COMPILE_PRE_EVAL",
        "src_fit_r3_delta": "POST_COMPILE_PRE_EVAL",
        "E_diff_rel_w1_w6": "POST_COMPILE_PRE_EVAL",
        "E_prod_rel_w1_w6": "POST_COMPILE_PRE_EVAL",
        "compile_wall_ms": "POST_COMPILE_PRE_EVAL",
    }
    TARGET_COLUMNS = {
        "target_delta_nll",
        "target_delta_norm_margin",
        "target_delta_decision_acc",
        "target_delta_raw_margin",
        "target_logit_rms_ratio",
        "target_cat_raw",
        "target_cat_Sn",
        "target_cat_nll",
        "target_cat_ANY",
        "target_cat_Sn_or_nll",
    }
    assert set(FEATURE_STAGE.keys()).isdisjoint(TARGET_COLUMNS)

    # First pass to get within-substrate pre_headroom stats strictly from PRE_COMPILE columns
    jev_sn_vals = [float(r["pre_intervention_features"]["S_norm_gap_src"]) for r in d2_rows] + [
        float(r["pre_intervention_features"]["rec_S_norm_src"]) for r in d3_rows
    ]
    jev_gap_mean = float(np.mean(jev_sn_vals))
    jev_gap_std = max(float(np.std(jev_sn_vals)), 1e-8)

    lfm_gap_vals = [float(r["pre_intervention_features"]["recipient_w7_w8_gap_vs_donor_6h_f1_pp"]) for r in lfm_rows]
    lfm_gap_mean = float(np.mean(lfm_gap_vals))
    lfm_gap_std = max(float(np.std(lfm_gap_vals)), 1e-8)

    canonical_rows = []

    def _add_jev_d2(r: dict) -> None:
        op = r["operator"]
        arm = op["arm"]
        pre = r["pre_intervention_features"]
        mc = r["measured_consequences"]
        cv = r["cost_vector"]
        don_id = r["nodes"].get("donor_id")
        rec_id = r["nodes"].get("recipient_before_id")
        don_host = parse_host_id(don_id)
        rec_host = parse_host_id(rec_id)
        is_same = 1.0 if (don_host is None or don_host == rec_host) else 0.0
        is_neg = 1.0 if ("negSign" in arm or "NegSign" in arm) else 0.0
        is_rand = 1.0 if ("randSub" in arm or "RandSub" in arm or "RandOrth" in arm) else 0.0
        dose = 0.0 if arm == "Unmodified-HALF" else 1.0
        s_norm_src = float(pre["S_norm_gap_src"])

        feats = {
            "dose_alpha": dose,
            "rank_k": float(op["rank_k"]) if op.get("rank_k") is not None else None,
            "is_negative_sign": is_neg,
            "is_random_control": is_rand,
            "is_same_seed": is_same,
            "n_edited_layers": float(len(op.get("edited_layers", []))),
            "rec_stratum_weak": 1.0 if pre.get("recipient_stratum_source") == "WEAK_SRC" else 0.0,
            "rec_denom_src": float(pre["denom_src"]),
            "rec_S_norm_src": s_norm_src,
            "rec_rms_src": None,
            "don_src_S_norm_delta": float(pre["S_norm_gap_don"]) if pre.get("S_norm_gap_don") is not None else None,
            "don_src_nll_delta": None,
            "align_cos_proc": float(pre["cos_proc_uh"]) if pre.get("cos_proc_uh") is not None else None,
            "align_cos_pre_proc": None,
            "align_cos_perm": None,
            "gelu_non_equiv_rel": None,
            "lfm3_pre_gap_6h_f1_pp": None,
            "pre_headroom_z": round((jev_gap_mean - s_norm_src) / jev_gap_std, 6),  # lower S_norm => higher headroom
            "src_u_rel_mse": float(pre["src_u_rel_mse"]) if pre.get("src_u_rel_mse") is not None else None,
            "src_l_rel_mse": None,
            "rel_weight_edit_norm": float(mc["mlp0_weight_l2_rel_delta"]) if mc.get("mlp0_weight_l2_rel_delta") is not None else None,
            "mlp0_edit_norm": float(mc["mlp0_weight_l2_rel_delta"]) if mc.get("mlp0_weight_l2_rel_delta") is not None else None,
            "mlp2_edit_norm": None,
            "proj_edit_norm": None,
            "src_fit_gain_raw": float(mc["source_fit_gain_raw"]),
            "src_fit_gain_norm": None,
            "src_fit_nll_delta": float(mc["source_fit_nll_delta"]),
            "src_fit_brier_delta": float(mc["source_fit_brier_delta"]),
            "src_fit_acc_delta": None,
            "src_fit_rms_ratio": None,
            "src_fit_r3_delta": None,
            "E_diff_rel_w1_w6": None,
            "E_prod_rel_w1_w6": None,
            "compile_wall_ms": float(cv["compile_wall_ms"]),
        }
        c_raw = bool(mc["regression_raw_flag"])
        c_sn = bool(mc["regression_norm_flag"])
        c_nll = bool(mc["regression_nll_flag"])
        targets = {
            "target_delta_nll": float(mc["unseen_nll_delta"]),
            "target_delta_norm_margin": float(mc["unseen_te_gain_norm"]),
            "target_delta_decision_acc": float(mc["unseen_4way_acc_delta"]),
            "target_delta_raw_margin": float(mc["unseen_te_gain_raw"]),
            "target_logit_rms_ratio": float(mc["logit_rms_ratio"]),
            "target_cat_raw": int(c_raw),
            "target_cat_Sn": int(c_sn),
            "target_cat_nll": int(c_nll),
            "target_cat_ANY": int(c_raw or c_sn or c_nll),
            "target_cat_Sn_or_nll": int(c_sn or c_nll),
        }
        canonical_rows.append(
            {
                "edge_id": r["edge_id"],
                "source": "JEV_D2",
                "substrate": "JEV",
                "exposure_status": "dev_64_calibration",
                "fold": r["fold"],
                "arm": arm,
                "operator_family": classify_operator_family("JEV_D2", arm),
                "donor_host": don_host,
                "recipient_host": rec_host,
                "features": feats,
                "targets": targets,
            }
        )

    def _add_jev_d3(r: dict) -> None:
        op = r["operator"]
        arm = op["arm"]
        pre = r["pre_intervention_features"]
        mc = r["measured_consequences"]
        dbi = r.get("donor_behavioral_improvement") or {}
        lenm = r.get("layer_edit_norms") or {}
        don_id = r["nodes"].get("donor_id")
        rec_id = r["nodes"].get("recipient_before_id")
        don_host = parse_host_id(don_id)
        rec_host = parse_host_id(rec_id)
        is_same = 1.0 if (don_host is None or don_host == rec_host) else 0.0
        is_neg = 1.0 if ("NegSign" in arm or "JointNeg" in arm) else 0.0
        is_rand = 1.0 if ("RandSub" in arm or "RandOrth" in arm or "JointNeg" in arm) else 0.0
        dose = float(mc["dose_alpha"]) if mc.get("dose_alpha") is not None else float(op["dose_alpha"])
        s_norm_src = float(pre["rec_S_norm_src"])

        sp_n = float(lenm.get("state_projection.weight", 0.0))
        cp_n = float(lenm.get("candidate_projection.weight", 0.0))
        m0_n = float(lenm.get("mlp.0.weight", 0.0))
        m2_n = float(lenm.get("mlp.2.weight", 0.0))
        comb_n = float(math.sqrt(sp_n**2 + cp_n**2 + m0_n**2 + m2_n**2))
        proj_n = float(math.sqrt(sp_n**2 + cp_n**2))

        feats = {
            "dose_alpha": dose,
            "rank_k": None,
            "is_negative_sign": is_neg,
            "is_random_control": is_rand,
            "is_same_seed": is_same,
            "n_edited_layers": float(len(op.get("edited_layers", []))),
            "rec_stratum_weak": 1.0 if pre.get("recipient_stratum_source") == "WEAK_SRC" else 0.0,
            "rec_denom_src": float(pre["rec_denom_src"]),
            "rec_S_norm_src": s_norm_src,
            "rec_rms_src": float(pre["rec_rms_src"]),
            "don_src_S_norm_delta": float(dbi["don_src_S_norm_delta"]) if dbi.get("don_src_S_norm_delta") is not None else None,
            "don_src_nll_delta": float(dbi["don_src_nll_delta"]) if dbi.get("don_src_nll_delta") is not None else None,
            "align_cos_proc": float(pre["cos_proj_proc"]) if pre.get("cos_proj_proc") is not None else None,
            "align_cos_pre_proc": float(pre["cos_pre_proc"]) if pre.get("cos_pre_proc") is not None else None,
            "align_cos_perm": float(pre["cos_proj_perm"]) if pre.get("cos_proj_perm") is not None else None,
            "gelu_non_equiv_rel": float(pre["gelu_non_equiv_rel"]) if pre.get("gelu_non_equiv_rel") is not None else None,
            "lfm3_pre_gap_6h_f1_pp": None,
            "pre_headroom_z": round((jev_gap_mean - s_norm_src) / jev_gap_std, 6),
            "src_u_rel_mse": float(pre["src_u_rel_mse"]) if pre.get("src_u_rel_mse") is not None else None,
            "src_l_rel_mse": float(pre["src_l_rel_mse"]) if pre.get("src_l_rel_mse") is not None else None,
            "rel_weight_edit_norm": comb_n,
            "mlp0_edit_norm": m0_n,
            "mlp2_edit_norm": m2_n,
            "proj_edit_norm": proj_n,
            "src_fit_gain_raw": float(mc["fit_gain_raw"]),
            "src_fit_gain_norm": float(mc["fit_gain_norm"]),
            "src_fit_nll_delta": float(mc["fit_nll_delta"]),
            "src_fit_brier_delta": float(mc["fit_brier_delta"]),
            "src_fit_acc_delta": float(mc["fit_4way_acc_delta"]),
            "src_fit_rms_ratio": float(mc["fit_rms_ratio"]),
            "src_fit_r3_delta": float(mc["fit_r3_delta"]),
            "E_diff_rel_w1_w6": None,
            "E_prod_rel_w1_w6": None,
            "compile_wall_ms": float(mc["compile_ms"]),
        }
        c_raw = bool(mc["cat_raw"])
        c_sn = bool(mc["cat_Sn"])
        c_nll = bool(mc["cat_nll"])
        targets = {
            "target_delta_nll": float(mc["te_nll_delta"]),
            "target_delta_norm_margin": float(mc["te_gain_norm"]),
            "target_delta_decision_acc": float(mc["te_4way_acc_delta"]),
            "target_delta_raw_margin": float(mc["te_gain_raw"]),
            "target_logit_rms_ratio": float(mc["logit_rms_ratio"]),
            "target_cat_raw": int(c_raw),
            "target_cat_Sn": int(c_sn),
            "target_cat_nll": int(c_nll),
            "target_cat_ANY": int(c_raw or c_sn or c_nll),
            "target_cat_Sn_or_nll": int(c_sn or c_nll),
        }
        canonical_rows.append(
            {
                "edge_id": r["edge_id"],
                "source": "JEV_D3",
                "substrate": "JEV",
                "exposure_status": "dev_64_calibration",
                "fold": r["fold"],
                "arm": arm,
                "operator_family": classify_operator_family("JEV_D3", arm),
                "donor_host": don_host,
                "recipient_host": rec_host,
                "features": feats,
                "targets": targets,
            }
        )

    def _add_lfm3(r: dict) -> None:
        op = r["operator"]
        arm = op["arm"]
        pre = r["pre_intervention_features"]
        mc = r["measured_consequences"]
        res = r["resource_expenditure"]
        don_id = r["nodes"].get("donor_id")
        rec_id = r["nodes"].get("recipient_before_id")
        don_host = parse_host_id(don_id)
        rec_host = parse_host_id(rec_id)
        is_same = 1.0 if (don_host is None or don_host == rec_host) else 0.0
        is_neg = 1.0 if "NegSign" in arm else 0.0
        is_rand = 0.0
        gap_pp = float(pre["recipient_w7_w8_gap_vs_donor_6h_f1_pp"])

        ed_rel = ep_rel = None
        if arm in ("A4_from_MLP_Donor", "A3-MLP-Donor"):
            ed_rel = lfm3_struct["A4_or_A3_MLP_Donor_pos_alpha0.05"]["e_diff_rel_w1_w6"]
            ep_rel = lfm3_struct["A4_or_A3_MLP_Donor_pos_alpha0.05"]["e_prod_rel_w1_w6"]
        elif arm == "A6_NegSign_MLP_Donor":
            ed_rel = lfm3_struct["A6_NegSign_MLP_Donor_neg_alpha0.05"]["e_diff_rel_w1_w6"]
            ep_rel = lfm3_struct["A6_NegSign_MLP_Donor_neg_alpha0.05"]["e_prod_rel_w1_w6"]
        elif arm == "A7_Zero_Identity":
            ed_rel = 0.0
            ep_rel = 0.0

        ret_d = mc.get("w1_w6_retention_delta_6h_f1_pp")
        feats = {
            "dose_alpha": abs(float(op["dose_alpha"])),
            "rank_k": float(op["rank"]) if op.get("rank") is not None else None,
            "is_negative_sign": is_neg,
            "is_random_control": is_rand,
            "is_same_seed": is_same,
            "n_edited_layers": None,
            "rec_stratum_weak": None,
            "rec_denom_src": None,
            "rec_S_norm_src": None,
            "rec_rms_src": None,
            "don_src_S_norm_delta": None,
            "don_src_nll_delta": None,
            "align_cos_proc": None,
            "align_cos_pre_proc": None,
            "align_cos_perm": None,
            "gelu_non_equiv_rel": None,
            "lfm3_pre_gap_6h_f1_pp": gap_pp,
            "pre_headroom_z": round((gap_pp - lfm_gap_mean) / lfm_gap_std, 6),
            "src_u_rel_mse": None,
            "src_l_rel_mse": None,
            "rel_weight_edit_norm": None,
            "mlp0_edit_norm": None,
            "mlp2_edit_norm": None,
            "proj_edit_norm": None,
            "src_fit_gain_raw": None,
            "src_fit_gain_norm": None,
            "src_fit_nll_delta": None,
            "src_fit_brier_delta": None,
            "src_fit_acc_delta": float(ret_d) / 100.0 if ret_d is not None else None,
            "src_fit_rms_ratio": None,
            "src_fit_r3_delta": None,
            "E_diff_rel_w1_w6": ed_rel,
            "E_prod_rel_w1_w6": ep_rel,
            "compile_wall_ms": float(res["wall_ms"]),
        }
        c_raw = bool(mc["cat_raw"])
        c_sn = bool(mc["cat_Sn"])
        c_nll = bool(mc["cat_nll"])
        targets = {
            "target_delta_nll": float(mc["delta_nll"]),
            "target_delta_norm_margin": float(mc["delta_norm_margin"]),
            "target_delta_decision_acc": float(mc["delta_6h_f1_pp"]) / 100.0,
            "target_delta_raw_margin": float(mc["delta_raw_margin"]),
            "target_logit_rms_ratio": float(mc["logit_rms_ratio"]),
            "target_cat_raw": int(c_raw),
            "target_cat_Sn": int(c_sn),
            "target_cat_nll": int(c_nll),
            "target_cat_ANY": int(c_raw or c_sn or c_nll),
            "target_cat_Sn_or_nll": int(c_sn or c_nll),
        }
        canonical_rows.append(
            {
                "edge_id": r["edge_id"],
                "source": "LFM3_00",
                "substrate": "LFM3",
                "exposure_status": r["exposure_status"],
                "fold": "LFM3_W9_W10",
                "arm": arm,
                "operator_family": "LFM3_Refinement",
                "donor_host": don_host,
                "recipient_host": rec_host,
                "recipient_arch": r["nodes"].get("recipient_arch"),
                "standalone_test_time": bool(r["dependency_boundary"]["standalone_test_time"]),
                "features": feats,
                "targets": targets,
            }
        )

    for r in d2_rows:
        _add_jev_d2(r)
    for r in d3_rows:
        _add_jev_d3(r)
    for r in lfm_rows:
        _add_lfm3(r)

    assert len(canonical_rows) == 5669

    # -------------------------------------------------------------------------
    # AUDIT SUMMARIES: AVAILABILITY MATRIX, DEPENDENCY GRAPH, CATASTROPHE RECON
    # -------------------------------------------------------------------------
    availability_matrix = {}
    for col, stage in FEATURE_STAGE.items():
        avail = {}
        for src in ("JEV_D2", "JEV_D3", "LFM3_00"):
            sub = [row for row in canonical_rows if row["source"] == src]
            n_pres = sum(1 for row in sub if row["features"][col] is not None)
            avail[src] = {"present": n_pres, "total": len(sub), "pct": round(100.0 * n_pres / len(sub), 2)}
        availability_matrix[col] = {"stage": stage, **avail}

    # Verify catastrophe predicates per source without mutating original records
    d2_raw_false_max_neg = max([r["measured_consequences"]["unseen_te_gain_raw"] for r in d2_rows if r["measured_consequences"]["regression_raw_flag"]], default=None)
    d2_raw_true_min_pos = min([r["measured_consequences"]["unseen_te_gain_raw"] for r in d2_rows if not r["measured_consequences"]["regression_raw_flag"]], default=None)
    d3_cat_mismatch = sum(
        1
        for r in d3_rows
        if (r["measured_consequences"]["cat_raw"] != (r["measured_consequences"]["te_gain_raw"] < -0.05))
        or (r["measured_consequences"]["cat_Sn"] != (r["measured_consequences"]["te_gain_norm"] < -0.05))
        or (r["measured_consequences"]["cat_nll"] != (r["measured_consequences"]["te_nll_delta"] > 0.05))
    )
    assert d3_cat_mismatch == 0

    lfm3_cat_raw_rows = [r for r in lfm_rows if r["measured_consequences"]["cat_raw"]]
    lfm3_scale_contraction_benign = sum(
        1
        for r in lfm3_cat_raw_rows
        if r["measured_consequences"]["delta_raw_margin"] < -0.05
        and r["measured_consequences"]["delta_norm_margin"] >= -0.05
        and r["measured_consequences"]["delta_nll"] <= 0.05
        and r["measured_consequences"]["logit_rms_ratio"] < 1.0
    )

    cat_summary = {}
    for src in ("JEV_D2", "JEV_D3", "LFM3_00"):
        sub = [row for row in canonical_rows if row["source"] == src]
        cat_summary[src] = {
            "total": len(sub),
            "cat_raw": sum(row["targets"]["target_cat_raw"] for row in sub),
            "cat_Sn": sum(row["targets"]["target_cat_Sn"] for row in sub),
            "cat_nll": sum(row["targets"]["target_cat_nll"] for row in sub),
            "cat_ANY": sum(row["targets"]["target_cat_ANY"] for row in sub),
            "cat_Sn_or_nll": sum(row["targets"]["target_cat_Sn_or_nll"] for row in sub),
        }

    # Dependency graph counts
    jev_rows = [row for row in canonical_rows if row["substrate"] == "JEV"]
    jev_donors = sorted({row["donor_host"] for row in jev_rows if row["donor_host"] is not None})
    jev_recips = sorted({row["recipient_host"] for row in jev_rows if row["recipient_host"] is not None})
    fam_counts = Counter(row["operator_family"] for row in canonical_rows)

    mem_end = get_process_memory_mib()
    audit_report = {
        "schema": "forge.ctg01.track1_dataset_audit.v1",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "runtime_seconds": round(time.perf_counter() - t0, 3),
        "memory_telemetry": {"start": mem_start, "end": mem_end},
        "custody_and_source_hashes": {
            "jev_d2": {"path": str(JEV_D2_PATH), "count": len(d2_rows), "sha256": sha256_file(JEV_D2_PATH)},
            "jev_d3": {"path": str(JEV_D3_PATH), "count": len(d3_rows), "sha256": sha256_file(JEV_D3_PATH)},
            "lfm3_00": {"path": str(LFM3_EDGES_PATH), "count": len(lfm_rows), "sha256": sha256_file(LFM3_EDGES_PATH)},
            "total_edges": len(canonical_rows),
            "held_out_128_opened": False,
            "r3_eval_panel_opened": False,
            "retired_ff_lfm3_terminal_opened": False,
        },
        "dependency_graph": {
            "jev_unique_donor_hosts": len(jev_donors),
            "jev_unique_recipient_hosts": len(jev_recips),
            "jev_host_overlap_donor_and_recip": len(set(jev_donors) & set(jev_recips)),
            "lfm3_unique_donor_hosts": len({row["donor_host"] for row in canonical_rows if row["substrate"] == "LFM3" and row["donor_host"]}),
            "lfm3_unique_recipient_hosts": len({row["recipient_host"] for row in canonical_rows if row["substrate"] == "LFM3" and row["recipient_host"]}),
            "operator_family_counts": dict(sorted(fam_counts.items())),
        },
        "lfm3_split_disjointness_audit": lfm3_splits,
        "lfm3_w1_w6_structural_contract_pre_eval": lfm3_struct,
        "catastrophe_predicate_reconciliation": {
            "counts_by_source": cat_summary,
            "jev_d2_raw_flag_boundary": {
                "max_te_gain_raw_where_flagged": d2_raw_false_max_neg,
                "min_te_gain_raw_where_unflagged": d2_raw_true_min_pos,
            },
            "jev_d3_predicate_exact_mismatch_count": d3_cat_mismatch,
            "lfm3_cat_raw_reconciliation": {
                "predicate": "(delta_raw_margin < -0.05) or (delta_6h_f1_pp < -2.0)",
                "total_cat_raw_rows": len(lfm3_cat_raw_rows),
                "rows_caused_solely_by_raw_margin_scale_contraction_with_benign_Sn_and_NLL": lfm3_scale_contraction_benign,
                "note": "Explains why LFM3 cat_raw=True occurred alongside positive d6hF1 and negative dNLL when logit_rms_ratio < 1.0.",
            },
        },
        "feature_availability_matrix": availability_matrix,
        "leakage_quarantine_verified": True,
        "excluded_target_columns": sorted(TARGET_COLUMNS),
    }

    CANONICAL_TABLE_PATH.write_text(
        json.dumps(
            {
                "schema": "forge.ctg01.canonical_table.v1",
                "feature_stages": FEATURE_STAGE,
                "target_columns": sorted(TARGET_COLUMNS),
                "rows": canonical_rows,
            },
            indent=1,
        )
        + "\n",
        encoding="utf-8",
    )
    AUDIT_REPORT_PATH.write_text(json.dumps(audit_report, indent=2) + "\n", encoding="utf-8")
    print(f"[TRACK-1] Audit OK: total={len(canonical_rows)} JEV={len(jev_rows)}({len(jev_recips)} hosts) LFM3={len(lfm_rows)} -> {AUDIT_REPORT_PATH}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
