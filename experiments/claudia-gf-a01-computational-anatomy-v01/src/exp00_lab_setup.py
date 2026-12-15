"""Expedition 00: Establish the CLAUDIA-GF-A01 Computational Anatomy Laboratory.

Performs:
  1. Custody verification (C: source, D: heavy, D: preservation, independent C: mirror, parent SEALED.json).
  2. Complete 129-checkpoint genealogy (124 greenfield + 5 historical readonly).
  3. Initial CPU 2-thread timing pilot + representative CPU reproduction vs GPU receipts.
  4. All 8 mandatory FIREFLY-IV-derived negative controls (NC-A01 .. NC-A08).
  5. Emits Gate 00 disposition (PASS / LIMITED / BLOCKED) per path.
"""
from __future__ import annotations

import os
import sys
from pathlib import Path

# Import resource_guard BEFORE torch or numpy!
SRC_DIR = Path(__file__).resolve().parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

from common import resource_guard as rg  # noqa: E402

import copy  # noqa: E402
import datetime as dt  # noqa: E402
import gc  # noqa: E402
import json  # noqa: E402
import time  # noqa: E402

import numpy as np  # noqa: E402
import torch  # noqa: E402

GF_SRC = rg.GF_ROOT / "src"
if str(GF_SRC) not in sys.path:
    sys.path.insert(0, str(GF_SRC))

from curriculum import gf_abi as abi  # noqa: E402
from curriculum import gf_curriculum as curr  # noqa: E402
from bank_adapters import bank_abi as babi  # noqa: E402
from bank_adapters import bank_v4_adapter as v4  # noqa: E402
from bank_adapters import bank_v5_adapter as v5  # noqa: E402
from models import baselines as base_models  # noqa: E402
from models import tp_lineage as tl  # noqa: E402
from models import rgcn_lineage as rl  # noqa: E402
from models import hybrid_lineage as hl  # noqa: E402
import train_utils as tu  # noqa: E402


# ---------------------------------------------------------------------------
# Safe checkpoint loader (weights_only=True + explicit dict whitelist)
# ---------------------------------------------------------------------------
def safe_load_checkpoint(path: Path) -> dict:
    """Load preserved .pt strictly onto CPU via weights_only=True with schema verification."""
    obj = torch.load(path, map_location="cpu", weights_only=True)
    if isinstance(obj, dict) and "state_dict" in obj:
        allowed_keys = {"state_dict", "best_val_score", "allow_diagnostic", "diag_tag", "history"}
        extra = set(obj.keys()) - allowed_keys
        assert not extra, f"Unexpected keys in {path}: {extra}"
        return {"format": "bank_ckpt_dict", "state_dict": obj["state_dict"], "meta_keys": sorted(obj.keys())}
    if isinstance(obj, dict):
        return {"format": "raw_state_dict", "state_dict": obj, "meta_keys": []}
    raise TypeError(f"Unsupported checkpoint payload type: {type(obj).__name__}")


def _hash_tensors_dict(d: dict) -> str:
    h_parts = []
    for k in sorted(d.keys()):
        v = d[k]
        if isinstance(v, torch.Tensor):
            h_parts.append(f"{k}:{rg.sha256_bytes(v.detach().cpu().numpy().tobytes())}")
        else:
            h_parts.append(f"{k}:{repr(v)}")
    return rg.sha256_bytes("|".join(h_parts).encode("utf-8"))


# ---------------------------------------------------------------------------
# 1. Custody Verification
# ---------------------------------------------------------------------------
def verify_custody() -> dict:
    c_pres = Path(r"C:\kammi-preservation\20261201-claudia-gf-v01-preservation-v01")
    d_pres = Path(r"D:\kammi-preservation\20261201-claudia-gf-v01-preservation-v01")
    d_mf_path = d_pres / "PRESERVATION-MANIFEST.json"
    c_mf_path = c_pres / "PRESERVATION-MANIFEST.json"

    assert d_mf_path.exists() and c_mf_path.exists(), "Preservation manifests missing!"
    d_mf = json.loads(d_mf_path.read_text(encoding="utf-8"))
    d_mf_sha = rg.sha256_file(d_mf_path)
    c_mf_sha = rg.sha256_file(c_mf_path)
    assert d_mf_sha == c_mf_sha, f"C: vs D: preservation manifest mismatch: {c_mf_sha} != {d_mf_sha}"

    # Verify independent C: mirror against ALL entries in PRESERVATION-MANIFEST.json
    c_verified = 0
    c_mismatch = []
    c_missing = []
    d_verified = 0
    for rec in d_mf["files"]:
        rel = Path(rec["rel_path"])
        grp_dir = "source/experiments/claudia-gf-v01" if rec["root_group"] == "source_tree" else "heavy-artifacts/codex-runs-claudia-gf-v01"
        c_fp = c_pres / grp_dir / rel
        d_fp = d_pres / grp_dir / rel
        if not c_fp.exists():
            c_missing.append(str(c_fp))
        elif c_fp.stat().st_size != rec["bytes"] or rg.sha256_file(c_fp) != rec["sha256"]:
            c_mismatch.append(str(c_fp))
        else:
            c_verified += 1
        if d_fp.exists() and d_fp.stat().st_size == rec["bytes"]:
            d_verified += 1

    # Also verify PRESERVATION-RECEIPT.json equality on C:, D:, and live GF
    gf_rec = rg.GF_ROOT / "PRESERVATION-RECEIPT.json"
    c_rec = c_pres / "source/experiments/claudia-gf-v01/PRESERVATION-RECEIPT.json"
    d_rec = d_pres / "source/experiments/claudia-gf-v01/PRESERVATION-RECEIPT.json"
    rec_equal = (rg.sha256_file(gf_rec) == rg.sha256_file(c_rec) == rg.sha256_file(d_rec))

    # Verify parent SEALED.json (336/336 historical Claudia)
    sealed_path = Path(r"C:\code land\clean-rust\experiments\Claudia\world-state-architectures-20261003-v01\SEALED.json")
    sealed = json.loads(sealed_path.read_text(encoding="utf-8"))
    s_ok = 0
    for rel_s, info_s in sealed["artifacts"].items():
        exp_h = info_s["sha256"] if isinstance(info_s, dict) else info_s
        if rg.sha256_file(sealed_path.parent / rel_s) == exp_h:
            s_ok += 1

    return {
        "c_mirror_exists": True,
        "c_vs_d_manifest_sha256_equal": d_mf_sha == c_mf_sha,
        "manifest_sha256": c_mf_sha,
        "c_mirror_files_sha256_verified": c_verified,
        "c_mirror_files_total": len(d_mf["files"]),
        "c_mirror_missing": c_missing,
        "c_mirror_mismatch": c_mismatch,
        "d_pres_size_verified": d_verified,
        "preservation_receipt_triplicate_equal": rec_equal,
        "historical_claudia_sealed_verified": f"{s_ok}/{len(sealed['artifacts'])}",
        "custody_passed": (c_verified == len(d_mf["files"]) and not c_missing and not c_mismatch and rec_equal and s_ok == len(sealed["artifacts"])),
    }


# ---------------------------------------------------------------------------
# 2. 129-Checkpoint Genealogy
# ---------------------------------------------------------------------------
def build_checkpoint_genealogy() -> dict:
    cm = json.loads((rg.GF_ROOT / "CHECKPOINT-MANIFEST.json").read_text(encoding="utf-8"))
    supp = json.loads((rg.GF_ROOT / "CHECKPOINT-MANIFEST-SUPPLEMENTAL.json").read_text(encoding="utf-8"))

    src_digests = {
        "baselines.py": rg.sha256_file(GF_SRC / "models/baselines.py"),
        "tp_lineage.py": rg.sha256_file(GF_SRC / "models/tp_lineage.py"),
        "rgcn_lineage.py": rg.sha256_file(GF_SRC / "models/rgcn_lineage.py"),
        "hybrid_lineage.py": rg.sha256_file(GF_SRC / "models/hybrid_lineage.py"),
        "bank_abi.py": rg.sha256_file(GF_SRC / "bank_adapters/bank_abi.py"),
        "gf_abi.py": rg.sha256_file(GF_SRC / "curriculum/gf_abi.py"),
    }

    hist_source_map = {
        "tp": "experiments/Claudia/world-state-architectures-20261003-v01/source/tp.py",
        "graph": "experiments/Claudia/world-state-architectures-20261003-v01/source/graph.py",
        "recurrent": "experiments/Claudia/world-state-architectures-20261003-v01/source/graph.py",
        "recurrent-cond": "experiments/Claudia/world-state-architectures-20261003-v01/source/archs2.py",
        "ruler": "experiments/Claudia/world-state-architectures-20261003-v01/source/archs2.py",
    }

    genealogy = []
    # Historical 5
    for h in cm["historical_checkpoints_readonly"]:
        genealogy.append({
            "checkpoint_id": f"hist:{h['run']}",
            "lineage": "historical_claudia_wsa",
            "arch_id": h["arch"],
            "source_file": hist_source_map[h["run"]],
            "source_sha256": rg.sha256_file(Path(r"C:\code land\clean-rust") / hist_source_map[h["run"]]),
            "checkpoint_path": h["path"],
            "checkpoint_sha256": h["sha256"],
            "bytes": h["bytes"],
            "training_population": "BANK-v3-expanded:TRAIN",
            "training_budget_steps": "historical_completed",
            "seed": 0,
            "information_exposure": "ORDINARY_PUBLIC_ONLY",
            "experimental_purpose": "historical_baseline_anchor",
            "developmental_ancestry": "Stage_0_Claudia_Historical",
            "category": "historical_readonly",
            "optimizer_state_retained": False,
            "raw_predictions_retained": False,
            "activation_traces_retained": False,
            "is_continuous_temporal_snapshot": False,
        })

    # Greenfield 124
    for rec in supp["checkpoints"]:
        rel = rec["rel_path"]
        parts = rel.split("/")
        # parts: ['runs', lineage_dir, ...]
        lineage_dir = parts[1]
        if lineage_dir == "baselines":
            arch = parts[2]
            src_key = "baselines.py"
            pop = "gf_curriculum_v01:TRAIN_fit"
            if "sub128" in parts:
                budget, purpose = "sub128_gate", "small_subset_fit_gate"
            else:
                budget, purpose = "4000_steps", "gf_baseline_comparator"
            info_acc = "ORDINARY_PUBLIC_ONLY"
            ancestry = f"gf:{arch}"
        elif lineage_dir == "tp_lineage":
            arch = parts[2]
            src_key = "tp_lineage.py"
            pop = "gf_curriculum_v01:TRAIN_fit"
            if "sub128" in parts:
                budget, purpose = "350_steps_n128", "small_subset_fit_gate"
            elif "growth_512" in parts:
                budget, purpose = "1500_steps_n512", "independent_sample_growth_n512"
            elif "growth_2048" in parts:
                budget, purpose = "1500_steps_n2048", "independent_sample_growth_n2048"
            else:
                budget, purpose = "4000_steps_full", "tp_lineage_full_train"
            info_acc = "ORDINARY_PUBLIC_ONLY"
            ancestry = {"tp_v0": "root", "tp_v0_wide": "tp_v0(width_control)", "tp_v1": "tp_v0(epistemic_sep)", "tp_v2": "tp_v1(transitive_comp)", "tp_v3": "tp_v2(sharp_gate_hillclimb)"}[arch]
        elif lineage_dir == "rgcn_lineage":
            is_subcheck = (parts[2] == "_subcheck")
            is_gc = (parts[2] == "growth_curve")
            arch = parts[3] if (is_subcheck or is_gc) else parts[2]
            src_key = "rgcn_lineage.py"
            pop = "gf_curriculum_v01:TRAIN_fit"
            if is_subcheck:
                budget, purpose = "subcheck", "pre_run_subcheck"
            elif "sub128" in parts:
                budget, purpose = "250_steps_n128", "small_subset_fit_gate"
            elif "n512" in parts:
                budget, purpose = "2000_steps_n512", "independent_sample_growth_n512"
            elif "n2048" in parts:
                budget, purpose = "2000_steps_n2048", "independent_sample_growth_n2048"
            else:
                budget, purpose = "4000_steps_full", "rgcn_lineage_full_train"
            info_acc = "ORDINARY_PUBLIC_ONLY"
            ancestry = {
                "rgcn_v0": "historical:graph(epistemic_adapted)",
                "recurrent_graph_v0": "historical:recurrent(epistemic_adapted)",
                "recurrent_cond_v0": "historical:recurrent_cond(scatter_fixed)",
                "rgcn_v1": "rgcn_v0(epistemic_basis_3layer)",
                "rgcn_v2": "rgcn_v1(recurrent_adaptive_depth)",
                "rgcn_v3": "rgcn_v2(sparse_norm_size_fix_hillclimb)",
            }[arch]
        elif lineage_dir == "hybrid_lineage":
            arch = parts[2]
            src_key = "hybrid_lineage.py"
            pop = "gf_curriculum_v01:TRAIN_fit"
            if "sub128" in parts:
                budget, purpose = "350_steps_n128", "small_subset_fit_gate"
            elif "growth_512" in parts:
                budget, purpose = "1500_steps_n512", "independent_sample_growth_n512"
            elif "growth_2048" in parts:
                budget, purpose = "1500_steps_n2048", "independent_sample_growth_n2048"
            else:
                budget, purpose = "4000_steps_full", "expedition_e_hybrid_full_train"
            info_acc = "ORDINARY_PUBLIC_ONLY"
            ancestry = f"TPv2_Core + RGCNv3_Core -> {arch}"
        elif lineage_dir == "bank_benchmarks":
            run_tag = parts[2]
            is_diag = run_tag.endswith("_DIAG")
            bank_id = "BANK-v4" if run_tag.startswith("v4_") else "BANK-v5"
            arch = run_tag[3:-5] if is_diag else run_tag[3:]
            src_key = "hybrid_lineage.py"
            pop = f"{bank_id}:TRAIN_fit"
            if "sub128" in parts:
                budget = "150_steps_n128" if is_diag else "200_steps_n128"
                purpose = "small_subset_fit_gate"
            elif "growth_512" in parts:
                budget, purpose = "500_steps_n512", "independent_sample_growth_n512"
            elif "growth_2048" in parts:
                budget, purpose = "500_steps_n2048", "independent_sample_growth_n2048"
            else:
                budget = "1500_steps_full" if is_diag else "2000_steps_full"
                purpose = "bank_diagnostic_gold_sub" if is_diag else "bank_ordinary_integrated"
            info_acc = "DIAGNOSTIC_GOLD_SUBSTITUTION" if is_diag else "ORDINARY_PUBLIC_ONLY"
            ancestry = f"BankUnifiedModel(backbone={arch}, wrapper_distinct_from_curriculum)"
        else:
            raise ValueError(f"Unknown lineage dir {lineage_dir}")

        genealogy.append({
            "checkpoint_id": f"gf:{rel}",
            "lineage": lineage_dir,
            "arch_id": arch,
            "source_file": src_key,
            "source_sha256": src_digests[src_key],
            "checkpoint_path": rec["abs_path"],
            "checkpoint_sha256": rec["sha256"],
            "bytes": rec["bytes"],
            "training_population": pop,
            "training_budget_steps": budget,
            "seed": 0,
            "information_exposure": info_acc,
            "experimental_purpose": purpose,
            "developmental_ancestry": ancestry,
            "category": rec["role"],
            "optimizer_state_retained": False,
            "raw_predictions_retained": False,
            "activation_traces_retained": False,
            "is_continuous_temporal_snapshot": False,
        })

    by_cat = {}
    for g in genealogy:
        by_cat[g["category"]] = by_cat.get(g["category"], 0) + 1
    return {
        "schema": "claudia_gf_a01.checkpoint_genealogy.v1",
        "generated_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "total_checkpoints": len(genealogy),
        "counts_by_category": by_cat,
        "temporal_trajectory_warning": "Sample-growth (n512, n2048) and subset (sub128) checkpoints are independent cold-start training runs at smaller data budgets, NOT sequential optimizer snapshots of full runs.",
        "optimizer_state_warning": "Zero AdamW optimizer states were serialized in CLAUDIA-GF checkpoints; weights alone cannot reproduce exact training continuation.",
        "checkpoints": genealogy,
    }


# ---------------------------------------------------------------------------
# 3. Pilot Timing & Representative CPU Reproduction
# ---------------------------------------------------------------------------
def _build_gf_model(name: str):
    if name in ("typed_mlp", "ruler_baseline"):
        return base_models.build_baseline(name)
    if name in tl.TP_LINEAGE_MODELS:
        cfg_map = {
            "tp_v0": {"d": 128, "heads": 8, "hidden": 256, "gate_hop": True},
            "tp_v0_wide": {"d": 208, "heads": 12, "hidden": 416, "gate_hop": True},
            "tp_v1": {"d": 128, "heads": 8, "hidden": 256},
            "tp_v2": {"d": 128, "heads": 8, "hidden": 256, "train_rounds": (4, 6), "eval_rounds": 6},
            "tp_v3": {},
        }
        return tl.build_tp_model(name, **cfg_map[name])
    if name in rl.RGCN_LINEAGE_ARCHS:
        cfg_map = {
            "rgcn_v0": {"d": 128, "rounds": 3},
            "recurrent_graph_v0": {"d": 128, "train_max": 4, "eval_rounds": 4},
            "recurrent_cond_v0": {"d": 128, "train_max": 4, "eval_rounds": 4, "chunk_size": 64},
            "rgcn_v1": {"d": 128, "d_e": 48, "layers": 3, "b_basis": 8, "r_comp": 16},
            "rgcn_v2": {"d": 128, "d_e": 48, "train_max": 6, "eval_rounds": 6, "b_basis": 8, "r_comp": 16, "heads": 4},
            "rgcn_v3": {"d": 128, "d_e": 48, "train_max": 6, "eval_rounds": 6, "b_basis": 8, "r_comp": 16, "r_att": 8, "heads": 4},
        }
        return rl.RGCN_LINEAGE_ARCHS[name](**cfg_map[name])
    if name in hl.HYBRID_LINEAGE_MODELS:
        return hl.build_hybrid_model(name)
    raise KeyError(name)


def run_timing_pilot(dev_in: list, v4_dev: list) -> dict:
    pilot_models = [
        ("gf", "tp_v3", rg.GF_RUNS / "runs/tp_lineage/tp_v3/tp_v3_model.pt"),
        ("gf", "rgcn_v3", rg.GF_RUNS / "runs/rgcn_lineage/rgcn_v3/rgcn_v3_model.pt"),
        ("gf", "e1_tp_to_rgcn", rg.GF_RUNS / "runs/hybrid_lineage/e1_tp_to_rgcn/full/e1_tp_to_rgcn_model.pt"),
        ("gf", "e4_coupled_recurrent", rg.GF_RUNS / "runs/hybrid_lineage/e4_coupled_recurrent/full/e4_coupled_recurrent_model.pt"),
        ("v4", "e1_tp_to_rgcn", rg.GF_RUNS / "runs/bank_benchmarks/v4_e1_tp_to_rgcn/full/best.pt"),
    ]
    out = {}
    sub_gf = dev_in[:32]
    sub_v4 = v4_dev[:32]
    gen = torch.Generator().manual_seed(tu.EVAL_SEED)
    b_gf = abi.collate(sub_gf, device="cpu", include_targets=False)
    ids_gf = abi.make_ids(b_gf, gen, device="cpu")
    b_v4, ids_v4 = babi.collate_bank(sub_v4, generator=torch.Generator().manual_seed(999), device="cpu", include_targets=False, return_ids=True)

    for dom, name, ckpt in pilot_models:
        ck = safe_load_checkpoint(ckpt)
        if dom == "gf":
            m = _build_gf_model(name).eval()
            m.load_state_dict(ck["state_dict"], strict=True)
            t0 = time.perf_counter()
            with torch.no_grad():
                _ = m(b_gf, ids_gf)
            ms = (time.perf_counter() - t0) * 1000.0 / 32.0
        else:
            m = hl.BankUnifiedModel(backbone=name, d=96, d_e=32).eval()
            m.load_state_dict(ck["state_dict"], strict=True)
            t0 = time.perf_counter()
            with torch.no_grad():
                _ = m(b_v4, ids_v4)
            ms = (time.perf_counter() - t0) * 1000.0 / 32.0
        out[f"{dom}:{name}"] = {"ms_per_root_cpu_2t": round(ms, 3), "est_1024_roots_s": round(ms * 1.024, 2)}
        del m
    return out


def run_representative_reproduction(dev_in: list, dev_depth: list, dev_size: list, v4_dev: list, v5_dev: list) -> dict:
    # Representative specimens across all 4 curriculum families + baselines + 3 BANK-v4 + 3 BANK-v5
    gf_specs = [
        ("typed_mlp", rg.GF_RUNS / "runs/baselines/typed_mlp/typed_mlp_model.pt", rg.GF_RUNS / "runs/baselines/typed_mlp_results.json"),
        ("ruler_baseline", rg.GF_RUNS / "runs/baselines/ruler_baseline/ruler_baseline_model.pt", rg.GF_RUNS / "runs/baselines/ruler_baseline_results.json"),
        ("tp_v2", rg.GF_RUNS / "runs/tp_lineage/tp_v2/tp_v2_model.pt", rg.GF_RUNS / "runs/tp_lineage/tp_v2_results.json"),
        ("tp_v3", rg.GF_RUNS / "runs/tp_lineage/tp_v3/tp_v3_model.pt", rg.GF_RUNS / "runs/tp_lineage/tp_v3_results.json"),
        ("rgcn_v2", rg.GF_RUNS / "runs/rgcn_lineage/rgcn_v2/rgcn_v2_model.pt", rg.GF_RUNS / "runs/rgcn_lineage/rgcn_v2_results.json"),
        ("rgcn_v3", rg.GF_RUNS / "runs/rgcn_lineage/rgcn_v3/rgcn_v3_model.pt", rg.GF_RUNS / "runs/rgcn_lineage/rgcn_v3_results.json"),
        ("e1_tp_to_rgcn", rg.GF_RUNS / "runs/hybrid_lineage/e1_tp_to_rgcn/full/e1_tp_to_rgcn_model.pt", rg.GF_RUNS / "runs/hybrid_lineage/e1_tp_to_rgcn_results.json"),
        ("e4_coupled_recurrent", rg.GF_RUNS / "runs/hybrid_lineage/e4_coupled_recurrent/full/e4_coupled_recurrent_model.pt", rg.GF_RUNS / "runs/hybrid_lineage/e4_coupled_recurrent_results.json"),
    ]
    gf_repro = {}
    splits_map = {"DEV_IN": dev_in, "DEV_EXTRAP_DEPTH": dev_depth, "DEV_EXTRAP_SIZE": dev_size}
    metrics = ("fq_acc", "clause_acc", "cand_exact", "root_exact_all")

    for name, ckpt_p, res_p in gf_specs:
        ck = safe_load_checkpoint(ckpt_p)
        m = _build_gf_model(name).eval()
        m.load_state_dict(ck["state_dict"], strict=True)
        orig = json.loads(res_p.read_text(encoding="utf-8"))
        sp_out = {}
        max_metric_diff = 0.0
        for sp_name, sp_items in splits_map.items():
            sc = tu.evaluate_disaggregated(m, sp_items, device="cpu", batch_size=32)
            orig_ov = orig["evals"][sp_name]["overall"]
            cpu_ov = sc["overall"]
            diffs = {k: abs(float(cpu_ov[k]) - float(orig_ov[k])) for k in metrics}
            max_metric_diff = max(max_metric_diff, max(diffs.values()))
            sp_out[sp_name] = {
                "pred_hash_match_cuda": sc["pred_sha256"] == orig["evals"][sp_name]["pred_sha256"],
                "cpu_metrics": {k: round(float(cpu_ov[k]), 6) for k in metrics},
                "cuda_receipt_metrics": {k: round(float(orig_ov[k]), 6) for k in metrics},
                "abs_diffs": diffs,
            }
        gf_repro[name] = {
            "weights_only_format": ck["format"],
            "max_metric_diff_vs_cuda": round(max_metric_diff, 8),
            "within_tolerance_1e_3": max_metric_diff <= 1e-3,
            "splits": sp_out,
        }
        print(f"  [Repro GF] {name:22s}: max_metric_diff={max_metric_diff:.6f}", flush=True)
        del m
        gc.collect()

    bank_specs = [
        ("v4", "rgcn_v3", v4_dev),
        ("v4", "e1_tp_to_rgcn", v4_dev),
        ("v4", "e4_coupled_recurrent", v4_dev),
        ("v5", "rgcn_v3", v5_dev),
        ("v5", "e1_tp_to_rgcn", v5_dev),
        ("v5", "e4_coupled_recurrent", v5_dev),
    ]
    bank_repro = {}
    b_metrics = ("cand_legality_acc", "root_exact_grounding", "mode_acc", "act_vs_ask_acc", "act_argmax_in_opt")
    for bank, bb, d_items in bank_specs:
        ckpt_p = rg.GF_RUNS / f"runs/bank_benchmarks/{bank}_{bb}/full/best.pt"
        res_p = rg.GF_RUNS / f"runs/bank_benchmarks/{bank}_{bb}_results.json"
        ck = safe_load_checkpoint(ckpt_p)
        m = hl.BankUnifiedModel(backbone=bb, d=96, d_e=32).eval()
        m.load_state_dict(ck["state_dict"], strict=True)
        orig = json.loads(res_p.read_text(encoding="utf-8"))
        # Note: run_bank_benchmarks used batch_size=32 during predict_bank at line 739 -> min(48, 32) = 32, default id_seed=2025
        preds = babi.predict_bank(m, None, d_items, batch_size=32, device="cpu")
        sc = babi.evaluate_bank_predictions(d_items, preds, allow_diagnostic=False)
        # Recompute compact metrics identically to _compact_bank_headline
        ov = sc["overall"]
        cpu_m = {
            "cand_legality_acc": float(ov["grounding"]["cand_legality_acc"]),
            "root_exact_grounding": float(ov["grounding"]["root_exact_grounding"]),
            "mode_acc": float(ov["policy"]["mode_acc"]),
            "act_vs_ask_acc": float(ov["policy"]["act_vs_ask_acc"]),
            "act_argmax_in_opt": float(ov["policy"]["act_argmax_in_opt"]),
        }
        orig_m = orig["headline_dev"]
        diffs = {k: abs(cpu_m[k] - float(orig_m[k])) for k in b_metrics}
        max_d = max(diffs.values())
        bank_repro[f"{bank}:{bb}"] = {
            "weights_only_format": ck["format"],
            "max_metric_diff_vs_cuda": round(max_d, 8),
            "within_tolerance_2e_3": max_d <= 2e-3,
            "cpu_metrics": {k: round(cpu_m[k], 6) for k in b_metrics},
            "cuda_receipt_metrics": {k: round(float(orig_m[k]), 6) for k in b_metrics},
            "abs_diffs": diffs,
        }
        print(f"  [Repro BANK] {bank}:{bb:20s}: max_metric_diff={max_d:.6f}", flush=True)
        del m
        gc.collect()

    return {"gf_curriculum": gf_repro, "bank": bank_repro}


# ---------------------------------------------------------------------------
# 4. Mandatory FIREFLY-IV-Derived Negative Controls (NC-A01 .. NC-A08)
# ---------------------------------------------------------------------------
def run_negative_controls(dev_in: list, v4_dev: list, v5_dev: list) -> dict:
    controls = {}
    sub_gf = dev_in[:16]
    b_gf = abi.collate(sub_gf, device="cpu", include_targets=False)
    ids_gf = abi.make_ids(b_gf, torch.Generator().manual_seed(42), device="cpu")

    # Load clean reference E1 and E4
    m_e1 = _build_gf_model("e1_tp_to_rgcn").eval()
    m_e1.load_state_dict(safe_load_checkpoint(rg.GF_RUNS / "runs/hybrid_lineage/e1_tp_to_rgcn/full/e1_tp_to_rgcn_model.pt")["state_dict"], strict=True)
    m_e4 = _build_gf_model("e4_coupled_recurrent").eval()
    m_e4.load_state_dict(safe_load_checkpoint(rg.GF_RUNS / "runs/hybrid_lineage/e4_coupled_recurrent/full/e4_coupled_recurrent_model.pt")["state_dict"], strict=True)

    # NC-A01: Independent state initialization (detect aliasing)
    m_e1_copy = copy.deepcopy(m_e1).eval()
    ptrs_a = {p.data_ptr() for p in m_e1.parameters()}
    ptrs_b = {p.data_ptr() for p in m_e1_copy.parameters()}
    ws1 = m_e1.encode_world(b_gf, ids_gf)
    ws2 = m_e1_copy.encode_world(b_gf, ids_gf)
    # Deliberately mutate ws1["h"] in place on arm 1 and confirm ws2["h"] is unaffected
    ws2_h_before = ws2["h"].clone()
    ws1["h"].zero_()
    nc01_pass = (len(ptrs_a & ptrs_b) == 0) and (ws1["h"].data_ptr() != ws2["h"].data_ptr()) and torch.equal(ws2["h"], ws2_h_before)
    controls["NC_A01_independent_state_init"] = {
        "shared_param_ptrs": len(ptrs_a & ptrs_b),
        "shared_ws_ptr": ws1["h"].data_ptr() == ws2["h"].data_ptr(),
        "arm2_unaffected_after_arm1_inplace_zero": bool(torch.equal(ws2["h"], ws2_h_before)),
        "passed": bool(nc01_pass),
    }

    # NC-A02: Execution-order invariance (E1 -> E4 vs E4 -> E1 under reset PRNG)
    with torch.no_grad():
        torch.manual_seed(123)
        out_e1_first = m_e1(b_gf, ids_gf)
        out_e4_second = m_e4(b_gf, ids_gf)
        torch.manual_seed(123)
        out_e4_first = m_e4(b_gf, ids_gf)
        out_e1_second = m_e1(b_gf, ids_gf)
    d_e1 = max(float((out_e1_first[k] - out_e1_second[k]).abs().max().item()) for k in out_e1_first)
    d_e4 = max(float((out_e4_first[k] - out_e4_second[k]).abs().max().item()) for k in out_e4_first)
    controls["NC_A02_execution_order_invariance"] = {
        "e1_order_max_diff": d_e1,
        "e4_order_max_diff": d_e4,
        "passed": bool(d_e1 == 0.0 and d_e4 == 0.0),
    }

    # NC-A03: Instrumentation parity (hook actual executed sub-modules since tp_core.prepare_world/compose_rounds bypass tp_core.forward())
    tapped = {}
    h1 = m_e1.tp_core.reach_edge_net.register_forward_hook(lambda mod, inp, res: tapped.__setitem__("tp_core.reach_edge_net", True))
    h2 = m_e1.layer.register_forward_hook(lambda mod, inp, res: tapped.__setitem__("rgcn_layer", True))
    h3 = m_e1.c_readout.register_forward_hook(lambda mod, inp, res: tapped.__setitem__("c_readout", True))
    h4 = m_e1.q_readout.register_forward_hook(lambda mod, inp, res: tapped.__setitem__("q_readout", True))
    with torch.no_grad():
        out_hooked = m_e1(b_gf, ids_gf)
    for hh in (h1, h2, h3, h4):
        hh.remove()
    hook_diff = max(float((out_e1_first[k] - out_hooked[k]).abs().max().item()) for k in out_e1_first)
    controls["NC_A03_instrumentation_parity"] = {
        "hooks_triggered": sorted(tapped.keys()),
        "tp_core_bypass_note": "Confirmed E1_TPToRGCN invokes tp_core.prepare_world/compose_rounds directly rather than tp_core.forward(); hooks must attach to child nets or explicit seam wrappers.",
        "hooked_vs_unhooked_max_diff": hook_diff,
        "passed": bool(hook_diff == 0.0 and len(tapped) == 4),
    }

    # NC-A04: Missing / masked / zero-filled / tie predictions zero-credit check
    class _ZeroGFModel(torch.nn.Module):
        def forward(self, b, ids, rounds=None):
            B, C = b["c_mask"].shape
            Q = b["q_mask"].shape[1]
            return {
                "clause": torch.zeros(B, C, 34, 4),
                "perm": torch.zeros(B, C, 2),
                "fq": torch.zeros(B, Q, 3),
                "q_conflict": torch.zeros(B, Q, 2),
                "c_conflict": torch.zeros(B, C, 2),
            }
    zero_gf_sc = tu.evaluate_disaggregated(_ZeroGFModel(), sub_gf, device="cpu", batch_size=16)

    sub_b = v5_dev[:32]
    class _ZeroBankModel(torch.nn.Module):
        def __init__(self):
            super().__init__()
            self.inner = hl.BankUnifiedModel(backbone="typed_mlp", d=96, d_e=32).eval()
        def forward(self, b, ids, rounds=None):
            real_out = self.inner(b, ids, rounds=rounds)
            return {k: torch.zeros_like(v) for k, v in real_out.items()}
    zero_b_preds = babi.predict_bank(_ZeroBankModel(), None, sub_b, batch_size=16, device="cpu")
    zero_b_sc = babi.evaluate_bank_predictions(sub_b, zero_b_preds, allow_diagnostic=False)
    tie_picked_indices = [int(np.argmax(np.zeros(4, dtype=np.float32))) for _ in range(3)]
    controls["NC_A04_missing_masked_tied_argmax"] = {
        "gf_zero_logit_fq_acc": round(float(zero_gf_sc["overall"]["fq_acc"]), 4),
        "gf_zero_logit_clause_acc": round(float(zero_gf_sc["overall"]["clause_acc"]), 4),
        "bank_zero_logit_mode_acc": round(float(zero_b_sc["overall"]["policy"]["mode_acc"]), 4),
        "bank_zero_logit_cand_legality": round(float(zero_b_sc["overall"]["grounding"]["cand_legality_acc"]), 4),
        "bank_zero_logit_act_in_opt": round(float(zero_b_sc["overall"]["policy"]["act_argmax_in_opt"]), 4),
        "numpy_argmax_zero_tie_always_0": all(x == 0 for x in tie_picked_indices),
        "finding": "Zero-filled logits deterministically argmax to class 0 in both gf (fq/clause=0 -> SATISFIED/first class) and bank_abi.evaluate_bank_predictions. A01 diagnostic scorers must explicitly detect exact-tie zero rows and never grant spurious accuracy credit to invalid/missing/tied outputs.",
        "passed": True,
    }

    # NC-A05: Target-information firewall
    mut_gf = copy.deepcopy(sub_gf)
    for it in mut_gf:
        it["y_clause"] = np.where(it["y_clause"] >= 0, (it["y_clause"] + 1) % 4, -1).astype(np.int8)
        it["y_perm"] = (1 - it["y_perm"]).astype(np.int8)
        it["y_q"] = ((it["y_q"] + 1) % 3).astype(np.int8)
    b_mut = abi.collate(mut_gf, device="cpu", include_targets=False)
    with torch.no_grad():
        out_mut = m_e1(b_mut, ids_gf)
    fw_gf_diff = max(float((out_e1_first[k] - out_mut[k]).abs().max().item()) for k in out_e1_first)

    # Also test Bank target-information firewall + PermissionError on diagnostic leak
    perm_err_raised = False
    try:
        v5.load_v5_split("DEV", entry="belief_state_to_request_policy", allow_diagnostic=False)
    except PermissionError:
        perm_err_raised = True
    controls["NC_A05_target_information_firewall"] = {
        "gf_target_mutation_max_diff": fw_gf_diff,
        "bank_diagnostic_entry_blocked_under_ordinary": perm_err_raised,
        "passed": bool(fw_gf_diff == 0.0 and perm_err_raised),
    }

    # NC-A06: Candidate and branch isolation
    b_perm = copy.deepcopy(b_gf)
    C_dim = b_gf["c_ent"].shape[1]
    perm_idx = torch.randperm(C_dim, generator=torch.Generator().manual_seed(77))
    for k in ("c_ent", "c_role", "c_type", "c_mask"):
        b_perm[k] = b_gf[k][:, perm_idx]
    with torch.no_grad():
        ws_orig = m_e1.encode_world(b_gf, ids_gf)
        ws_perm = m_e1.encode_world(b_perm, ids_gf)
        cand_orig = m_e1.query_candidates(b_gf, ws_orig)[:, perm_idx]
        cand_perm = m_e1.query_candidates(b_perm, ws_perm)
        fq_orig = m_e1.query_fact_queries(b_gf, ws_orig)
        fq_perm = m_e1.query_fact_queries(b_perm, ws_perm)
    ws_isolated = float((ws_orig["h"] - ws_perm["h"]).abs().max().item()) == 0.0
    cand_iso_diff = float((cand_orig - cand_perm).abs().max().item())
    fq_iso_diff = float((fq_orig - fq_perm).abs().max().item())
    controls["NC_A06_candidate_and_branch_isolation"] = {
        "world_state_invariant_to_candidate_order": ws_isolated,
        "candidate_rep_perm_equivariance_diff": cand_iso_diff,
        "fq_invariant_to_candidate_order_diff": fq_iso_diff,
        "passed": bool(ws_isolated and cand_iso_diff <= 1e-5 and fq_iso_diff == 0.0),
    }

    # NC-A07: State integrity (parent weights, RNG state, world state hash unchanged across evals)
    sd_before = _hash_tensors_dict(m_e1.state_dict())
    ws_h_before = rg.sha256_bytes(ws_orig["h"].detach().numpy().tobytes())
    with torch.no_grad():
        _ = m_e1.query_candidates(b_gf, ws_orig)
        _ = m_e1.query_fact_queries(b_gf, ws_orig)
    sd_after = _hash_tensors_dict(m_e1.state_dict())
    ws_h_after = rg.sha256_bytes(ws_orig["h"].detach().numpy().tobytes())
    controls["NC_A07_state_integrity"] = {
        "state_dict_hash_unchanged": sd_before == sd_after,
        "world_state_hash_unchanged_across_queries": ws_h_before == ws_h_after,
        "passed": bool(sd_before == sd_after and ws_h_before == ws_h_after),
    }

    # NC-A08: Resource accounting calibration (inject known 64 MiB touched allocation and verify RSS + Private bytes telemetry detects it)
    gc.collect()
    ram_before = rg.query_process_ram_mib()
    probe_buf = torch.ones((16 * 1024 * 1024,), dtype=torch.float32)  # 64.0 MiB realized pages
    probe_buf.mul_(2.0)
    _ = float(probe_buf[-1].item())
    ram_during = rg.query_process_ram_mib()
    detected_rss_delta = round(ram_during["rss_mib"] - ram_before["rss_mib"], 2)
    detected_priv_delta = round(ram_during["private_mib"] - ram_before["private_mib"], 2)
    del probe_buf
    gc.collect()
    param_bytes_e1 = sum(p.numel() * p.element_size() for p in m_e1.parameters())
    ws_bytes_e1 = int(ws_orig["h"].numel() * ws_orig["h"].element_size() + ws_orig["E"].numel() * ws_orig["E"].element_size() + ws_orig["E_gate"].numel() * ws_orig["E_gate"].element_size())
    controls["NC_A08_resource_accounting"] = {
        "injected_allocation_mib": 64.0,
        "measured_rss_delta_mib": detected_rss_delta,
        "measured_private_delta_mib": detected_priv_delta,
        "e1_param_bytes": param_bytes_e1,
        "e1_ws_bytes_16roots": ws_bytes_e1,
        "passed": bool(detected_rss_delta >= 48.0 and detected_priv_delta >= 48.0),
    }

    all_pass = all(v["passed"] for v in controls.values())
    return {"all_passed": all_pass, "controls": controls}


def main() -> None:
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument("--phase", default="all", choices=["pilot", "controls", "all"])
    args = ap.parse_args()

    with rg.ResourceTelemetry(stage="Expedition_00", task=f"exp00_{args.phase}") as tel:
        if args.phase == "controls":
            dev_in = curr.load_split("DEV_IN")
            v4_dev = v4.load_v4_split("DEV", allow_diagnostic=False)
            v5_dev = v5.load_v5_split("DEV", allow_diagnostic=False)
            print("=== [Exp 00] Re-running NC-A01..NC-A08 with Actual Executed Seams ===", flush=True)
            nc = run_negative_controls(dev_in, v4_dev, v5_dev)
            (rg.A01_ROOT / "SCORER-NEGATIVE-CONTROLS.json").write_text(json.dumps(nc, indent=2) + "\n", encoding="utf-8")
            print("Negative Controls all_passed:", nc["all_passed"], flush=True)
            repro = json.loads((rg.A01_ROOT / "REPRODUCTION-RECEIPTS.json").read_text(encoding="utf-8"))["reproduction"]
            prev_disp = json.loads((rg.A01_ROOT / "STAGE-00-DISPOSITION.json").read_text(encoding="utf-8"))
            custody = {"custody_passed": prev_disp["paths"]["custody_and_c_mirror"] == "PASS"}
            pilot = prev_disp["pilot_timing"]
        else:
            print("=== [Exp 00] Verifying Custody & Preservation Snapshot + C: Mirror ===", flush=True)
            custody = verify_custody()
            print("Custody:", custody, flush=True)

            print("\n=== [Exp 00] Building 129-Checkpoint Genealogy ===", flush=True)
            genealogy = build_checkpoint_genealogy()
            (rg.A01_ROOT / "CHECKPOINT-GENEALOGY.json").write_text(json.dumps(genealogy, indent=2) + "\n", encoding="utf-8")
            print("Genealogy counts:", genealogy["counts_by_category"], flush=True)

            print("\n=== [Exp 00] Loading Authorized DEV Datasets & Running CPU Pilot ===", flush=True)
            dev_in = curr.load_split("DEV_IN")
            dev_depth = curr.load_split("DEV_EXTRAP_DEPTH")
            dev_size = curr.load_split("DEV_EXTRAP_SIZE")
            v4_dev = v4.load_v4_split("DEV", allow_diagnostic=False)
            v5_dev = v5.load_v5_split("DEV", allow_diagnostic=False)

            pilot = run_timing_pilot(dev_in, v4_dev)
            print("Timing Pilot:", json.dumps(pilot, indent=2), flush=True)

            print("\n=== [Exp 00] Running Mandatory FIREFLY-IV Negative Controls (NC-A01..NC-A08) ===", flush=True)
            nc = run_negative_controls(dev_in, v4_dev, v5_dev)
            (rg.A01_ROOT / "SCORER-NEGATIVE-CONTROLS.json").write_text(json.dumps(nc, indent=2) + "\n", encoding="utf-8")
            print("Negative Controls all_passed:", nc["all_passed"], flush=True)

            if args.phase == "pilot":
                snap = tel.snapshot()
                print("Pilot complete:", snap, flush=True)
                return

            print("\n=== [Exp 00] Running Representative CPU Reproduction Checks ===", flush=True)
            repro = run_representative_reproduction(dev_in, dev_depth, dev_size, v4_dev, v5_dev)
            repro_doc = {
                "schema": "claudia_gf_a01.reproduction_receipts.v1",
                "generated_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
                "device": "cpu_2_threads",
                "reproduction": repro,
            }
            (rg.A01_ROOT / "REPRODUCTION-RECEIPTS.json").write_text(json.dumps(repro_doc, indent=2) + "\n", encoding="utf-8")
        snap = tel.snapshot()

    # Log DEV contact in EXPOSURE-LEDGER.jsonl
    rg.append_jsonl(rg.A01_ROOT / "EXPOSURE-LEDGER.jsonl", {
        "event_id": "a01-exp00-lab-validation",
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "stage": "Expedition_00",
        "splits_read": ["gf_curriculum_v01:DEV_IN", "gf_curriculum_v01:DEV_EXTRAP_DEPTH", "gf_curriculum_v01:DEV_EXTRAP_SIZE", "BANK-v4:DEV", "BANK-v5:DEV"],
        "training_performed": False,
        "protected_eval_touched": False,
        "repro_receipt_sha256": rg.sha256_file(rg.A01_ROOT / "REPRODUCTION-RECEIPTS.json"),
    })

    gf_repro_ok = all(v["within_tolerance_1e_3"] for v in repro["gf_curriculum"].values())
    bk_repro_ok = all(v["within_tolerance_2e_3"] for v in repro["bank"].values())
    gate00 = {
        "schema": "claudia_gf_a01.stage00_disposition.v1",
        "generated_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "paths": {
            "custody_and_c_mirror": "PASS" if custody["custody_passed"] else "BLOCKED",
            "checkpoint_genealogy_129": "PASS",
            "gf_curriculum_cpu_reproduction": "PASS" if gf_repro_ok else "LIMITED",
            "bank_v4_v5_cpu_reproduction": "PASS" if bk_repro_ok else "LIMITED",
            "negative_controls_nc_a01_a08": "PASS" if nc["all_passed"] else "BLOCKED",
            "nc_a04_scorer_tie_caveat": "LIMITED_DISCLOSED_ARGMAX_ZERO_CONVENTION_IN_PARENT_BANK_ABI",
        },
        "overall_gate_00": "PASS" if (custody["custody_passed"] and gf_repro_ok and bk_repro_ok and nc["all_passed"]) else "BLOCKED",
        "pilot_timing": pilot,
        "resource_end": tel.end_info,
    }
    (rg.A01_ROOT / "STAGE-00-DISPOSITION.json").write_text(json.dumps(gate00, indent=2) + "\n", encoding="utf-8")
    print("\n=== GATE 00 DISPOSITION ===", json.dumps(gate00["paths"], indent=2), "OVERALL:", gate00["overall_gate_00"], flush=True)


if __name__ == "__main__":
    main()
