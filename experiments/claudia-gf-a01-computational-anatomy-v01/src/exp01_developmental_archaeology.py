"""Expedition 01: Developmental Archaeology Across the CLAUDIA-GF Lineage.

Evaluates:
  - All 17 full gf_curriculum_v01 checkpoints across DEV_IN, DEV_EXTRAP_DEPTH, DEV_EXTRAP_SIZE
  - Independent cold-start budget comparisons (sub128, n512, n2048 vs full)
  - Horizon stability (R=6 vs R=8) across recurrent models on DEV_IN and DEV_EXTRAP_DEPTH
  - Historical Stage-0 (BANK-v3-expanded) reproduced receipts (clearly distinct from gf_curriculum)
  - All 12 disaggregated functional coordinates without collapsing into a single composite score

Outputs:
  - DEVELOPMENTAL-ARCHAEOLOGY.json
  - DEVELOPMENTAL-CAPABILITY-ATLAS.md
  - Updates EXPOSURE-LEDGER.jsonl & DEVELOPMENT-ITERATIONS.jsonl
"""
from __future__ import annotations

import datetime as dt
import gc
import json
import sys
import time
from pathlib import Path
from typing import Dict, List, Optional

SRC_DIR = Path(__file__).resolve().parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

from common import resource_guard as rg  # noqa: E402

import numpy as np  # noqa: E402
import torch  # noqa: E402

GF_SRC = rg.GF_ROOT / "src"
if str(GF_SRC) not in sys.path:
    sys.path.insert(0, str(GF_SRC))

from curriculum import gf_abi as abi  # noqa: E402
from curriculum import gf_curriculum as curr  # noqa: E402
import train_utils as tu  # noqa: E402

from exp00_lab_setup import safe_load_checkpoint, _build_gf_model  # noqa: E402


FULL_CHECKPOINTS = [
    ("typed_mlp", rg.GF_RUNS / "runs/baselines/typed_mlp/typed_mlp_model.pt", "Baseline"),
    ("ruler_baseline", rg.GF_RUNS / "runs/baselines/ruler_baseline/ruler_baseline_model.pt", "Baseline"),
    ("tp_v0", rg.GF_RUNS / "runs/tp_lineage/tp_v0/tp_v0_model.pt", "TP"),
    ("tp_v0_wide", rg.GF_RUNS / "runs/tp_lineage/tp_v0_wide/tp_v0_wide_model.pt", "TP"),
    ("tp_v1", rg.GF_RUNS / "runs/tp_lineage/tp_v1/tp_v1_model.pt", "TP"),
    ("tp_v2", rg.GF_RUNS / "runs/tp_lineage/tp_v2/tp_v2_model.pt", "TP"),
    ("tp_v3", rg.GF_RUNS / "runs/tp_lineage/tp_v3/tp_v3_model.pt", "TP"),
    ("rgcn_v0", rg.GF_RUNS / "runs/rgcn_lineage/rgcn_v0/rgcn_v0_model.pt", "RGCN"),
    ("recurrent_graph_v0", rg.GF_RUNS / "runs/rgcn_lineage/recurrent_graph_v0/recurrent_graph_v0_model.pt", "RGCN"),
    ("recurrent_cond_v0", rg.GF_RUNS / "runs/rgcn_lineage/recurrent_cond_v0/recurrent_cond_v0_model.pt", "RGCN"),
    ("rgcn_v1", rg.GF_RUNS / "runs/rgcn_lineage/rgcn_v1/rgcn_v1_model.pt", "RGCN"),
    ("rgcn_v2", rg.GF_RUNS / "runs/rgcn_lineage/rgcn_v2/rgcn_v2_model.pt", "RGCN"),
    ("rgcn_v3", rg.GF_RUNS / "runs/rgcn_lineage/rgcn_v3/rgcn_v3_model.pt", "RGCN"),
    ("e1_tp_to_rgcn", rg.GF_RUNS / "runs/hybrid_lineage/e1_tp_to_rgcn/full/e1_tp_to_rgcn_model.pt", "Hybrid"),
    ("e2_rgcn_to_tp", rg.GF_RUNS / "runs/hybrid_lineage/e2_rgcn_to_tp/full/e2_rgcn_to_tp_model.pt", "Hybrid"),
    ("e3_parallel_fusion", rg.GF_RUNS / "runs/hybrid_lineage/e3_parallel_fusion/full/e3_parallel_fusion_model.pt", "Hybrid"),
    ("e4_coupled_recurrent", rg.GF_RUNS / "runs/hybrid_lineage/e4_coupled_recurrent/full/e4_coupled_recurrent_model.pt", "Hybrid"),
]

GROWTH_CHECKPOINTS = [
    ("typed_mlp", "sub128", rg.GF_RUNS / "runs/baselines/typed_mlp/sub128/typed_mlp_sub128_model.pt"),
    ("ruler_baseline", "sub128", rg.GF_RUNS / "runs/baselines/ruler_baseline/sub128/ruler_baseline_sub128_model.pt"),
    ("tp_v2", "n512", rg.GF_RUNS / "runs/tp_lineage/tp_v2/growth_512/tp_v2_g512_model.pt"),
    ("tp_v2", "n2048", rg.GF_RUNS / "runs/tp_lineage/tp_v2/growth_2048/tp_v2_g2048_model.pt"),
    ("tp_v3", "n512", rg.GF_RUNS / "runs/tp_lineage/tp_v3/growth_512/tp_v3_g512_model.pt"),
    ("tp_v3", "n2048", rg.GF_RUNS / "runs/tp_lineage/tp_v3/growth_2048/tp_v3_g2048_model.pt"),
    ("rgcn_v3", "n512", rg.GF_RUNS / "runs/rgcn_lineage/growth_curve/rgcn_v3/n512/rgcn_v3_n512_model.pt"),
    ("rgcn_v3", "n2048", rg.GF_RUNS / "runs/rgcn_lineage/growth_curve/rgcn_v3/n2048/rgcn_v3_n2048_model.pt"),
    ("e1_tp_to_rgcn", "n512", rg.GF_RUNS / "runs/hybrid_lineage/e1_tp_to_rgcn/growth_512/e1_tp_to_rgcn_n512_model.pt"),
    ("e1_tp_to_rgcn", "n2048", rg.GF_RUNS / "runs/hybrid_lineage/e1_tp_to_rgcn/growth_2048/e1_tp_to_rgcn_n2048_model.pt"),
    ("e4_coupled_recurrent", "n512", rg.GF_RUNS / "runs/hybrid_lineage/e4_coupled_recurrent/growth_512/e4_coupled_recurrent_n512_model.pt"),
    ("e4_coupled_recurrent", "n2048", rg.GF_RUNS / "runs/hybrid_lineage/e4_coupled_recurrent/growth_2048/e4_coupled_recurrent_n2048_model.pt"),
]

HORIZON_MODELS = [
    "tp_v2",
    "tp_v3",
    "rgcn_v2",
    "rgcn_v3",
    "e1_tp_to_rgcn",
    "e2_rgcn_to_tp",
    "e3_parallel_fusion",
    "e4_coupled_recurrent",
]


@torch.no_grad()
def predict_with_rounds(model: torch.nn.Module, items: List[dict], rounds: Optional[int] = None, batch_size: int = 48) -> List[dict]:
    """Deterministic inference on public inputs, optionally overriding recurrent evaluation rounds."""
    model.eval()
    gen = torch.Generator().manual_seed(tu.EVAL_SEED)
    order = np.argsort([len(it["c_type"]) + len(it["q"]) for it in items], kind="stable")
    res = [None] * len(items)
    ct_dev = tu.CLAUSE_TYPE_T

    for s in range(0, len(items), batch_size):
        idx = order[s : s + batch_size]
        b = abi.collate([items[k] for k in idx], device="cpu", include_targets=False)
        ids = abi.make_ids(b, gen, device="cpu")
        out = model(b, ids, rounds=rounds) if rounds is not None else model(b, ids)

        cl = out["clause"].argmax(-1)
        cl = torch.where(ct_dev[None, None, :] == b["c_type"][..., None], cl, torch.full_like(cl, -1))
        pm = out["perm"].argmax(-1)
        fq = out["fq"].argmax(-1)
        qc = out["q_conflict"].argmax(-1)
        cc = out["c_conflict"].argmax(-1)

        cl_np = cl.cpu().numpy()
        pm_np = pm.cpu().numpy()
        fq_np = fq.cpu().numpy()
        qc_np = qc.cpu().numpy()
        cc_np = cc.cpu().numpy()

        for r, k in enumerate(idx):
            C, Q = len(items[k]["c_type"]), len(items[k]["q"])
            res[k] = {
                "clause": cl_np[r, :C].astype(np.int8),
                "perm": pm_np[r, :C].astype(np.int8),
                "fq": fq_np[r, :Q].astype(np.int8),
                "q_conflict": qc_np[r, :Q].astype(np.int8),
                "c_conflict": cc_np[r, :C].astype(np.int8),
            }
    return res


def extract_12_coordinates(sc_in: dict, sc_depth: dict, sc_size: dict) -> dict:
    """Project disaggregated scorecard onto the 12 explicit Expedition 01 coordinates."""
    ov = sc_in["overall"]
    b1_blk = sc_in["b1_completeness"]
    b1 = b1_blk["fq_by_cell"]
    b1c = b1_blk["cand_exact_by_cell"]
    b2_blk = sc_in["b2_role_binding"]
    b2q = b2_blk["fq_by_swap_type"]
    b2c = b2_blk["cand_exact_by_swap_type"]
    b3_in = sc_in["b3_depth"]["fq_all_by_depth"]
    b3_in_tgt = sc_in["b3_depth"]["fq_target_by_depth"]
    b3_kind_in = sc_in["b3_depth"]["fq_by_kind_x_depth"]
    b4_tot = sc_in["b4_revision"]["overall"]
    b4_cat = sc_in["b4_revision"]["by_edit_category"]

    dov = sc_depth["overall"]
    d_b3 = sc_depth["b3_depth"]["fq_all_by_depth"]
    d_b3_tgt = sc_depth["b3_depth"]["fq_target_by_depth"]
    d_b3_kind = sc_depth["b3_depth"]["fq_by_kind_x_depth"]
    sov = sc_size["overall"]

    def _acc(d, key):
        v = d.get(key, {})
        return v.get("acc")

    return {
        "coord01_overall_dev_in": {
            "fq_acc": ov["fq_acc"],
            "clause_acc": ov["clause_acc"],
            "cand_exact": ov["cand_exact"],
            "legality_acc": ov["legality_acc"],
            "root_exact_all": ov["root_exact_all"],
        },
        "coord02_polarity_pos_vs_neg": {
            "complete_present_fq": _acc(b1, "COMPLETE_PRESENT"),
            "complete_negated_fq": _acc(b1, "COMPLETE_NEGATED"),
            "incomplete_present_fq": _acc(b1, "INCOMPLETE_PRESENT"),
            "incomplete_negated_fq": _acc(b1, "INCOMPLETE_NEGATED"),
        },
        "coord03_completeness_vs_absent": {
            "complete_absent_fq": _acc(b1, "COMPLETE_ABSENT"),
            "incomplete_absent_fq": _acc(b1, "INCOMPLETE_ABSENT"),
            "complete_absent_cand": _acc(b1c, "COMPLETE_ABSENT"),
            "incomplete_absent_cand": _acc(b1c, "INCOMPLETE_ABSENT"),
            "fq_unknown_f1": ov["fq_unknown"]["f1"],
            "clause_unknown_f1": ov["clause_unknown"]["f1"],
        },
        "coord04_conflict_and_permission": {
            "complete_conflicting_fq": _acc(b1, "COMPLETE_CONFLICTING"),
            "incomplete_conflicting_fq": _acc(b1, "INCOMPLETE_CONFLICTING"),
            "q_conflict_acc": ov["q_conflict_acc"],
            "q_conflict_f1": ov["q_conflict_f1"]["f1"],
            "c_conflict_acc": ov["c_conflict_acc"],
            "perm_acc": ov["perm_acc"],
        },
        "coord05_declared_vs_undeclared_scope": {
            "b2_in_domain_fq": _acc(b2q, "in_domain"),
            "b2_undeclared_slot_fq": _acc(b2q, "undeclared_slot"),
            "b2_in_domain_cand": _acc(b2c, "in_domain"),
            "b2_undeclared_slot_cand": _acc(b2c, "undeclared_slot"),
            "b4_edit_slot_pair_exact": b4_cat.get("edit_slot", {}).get("pair_exact"),
        },
        "coord06_role_binding_and_swaps": {
            "original_fq": _acc(b2q, "original"),
            "in_domain_fq": _acc(b2q, "in_domain"),
            "multi_rel_same_pair_fq": _acc(b2q, "multi_rel_same_pair"),
            "repeated_entity_fq": _acc(b2q, "repeated_entity"),
            "original_cand": _acc(b2c, "original"),
            "repeated_entity_cand": _acc(b2c, "repeated_entity"),
            "multi_rel_same_pair_cand": _acc(b2c, "multi_rel_same_pair"),
        },
        "coord07_unary_vs_binary": {
            "complete_absent_unary": _acc(b1_blk["fq_unary_vs_binary"], "unary:COMPLETE_ABSENT"),
            "complete_absent_binary": _acc(b1_blk["fq_unary_vs_binary"], "binary:COMPLETE_ABSENT"),
            "incomplete_absent_unary": _acc(b1_blk["fq_unary_vs_binary"], "unary:INCOMPLETE_ABSENT"),
            "incomplete_absent_binary": _acc(b1_blk["fq_unary_vs_binary"], "binary:INCOMPLETE_ABSENT"),
        },
        "coord08_multihop_in_domain_b3": {
            "d1_all": _acc(b3_in, "1"),
            "d2_all": _acc(b3_in, "2"),
            "d3_all": _acc(b3_in, "3"),
            "d1_tgt": _acc(b3_in_tgt, "1"),
            "d2_tgt": _acc(b3_in_tgt, "2"),
            "d3_tgt": _acc(b3_in_tgt, "3"),
            "gated_reach_d2": _acc(b3_kind_in, "GATED_REACH:d2"),
            "gated_upstream_d3": _acc(b3_kind_in, "GATED_REACH_UPSTREAM:d3"),
        },
        "coord09_extrap_depth_d1_to_d6": {
            "extrap_depth_fq": dov["fq_acc"],
            "extrap_depth_cand": dov["cand_exact"],
            "extrap_depth_root_all": dov["root_exact_all"],
            "d4_all": _acc(d_b3, "4"),
            "d5_all": _acc(d_b3, "5"),
            "d6_all": _acc(d_b3, "6"),
            "d4_tgt": _acc(d_b3_tgt, "4"),
            "d5_tgt": _acc(d_b3_tgt, "5"),
            "d6_tgt": _acc(d_b3_tgt, "6"),
            "gated_upstream_d6": _acc(d_b3_kind, "GATED_REACH_UPSTREAM:d6"),
        },
        "coord10_b4_selective_revision": {
            "pair_exact": b4_tot.get("pair_exact"),
            "fq_changed_both_ok": b4_tot.get("fq_flip_recovered"),
            "fq_changed_flipped": b4_tot.get("fq_flip_detected_any"),
            "fq_unaffected_both_ok": b4_tot.get("fq_unaffected_preserved_correct"),
            "fq_unaffected_same": b4_tot.get("fq_unaffected_unchanged_pred"),
            "fq_cross_bind_both_ok": b4_tot.get("fq_cross_binding_preserved_correct"),
            "fq_cross_bind_interference": b4_tot.get("fq_cross_binding_interference"),
            "cl_changed_both_ok": b4_tot.get("clause_flip_recovered"),
            "cl_unaffected_both_ok": b4_tot.get("clause_unaffected_preserved_correct"),
            "cand_cross_bind_interference": b4_tot.get("cand_cross_binding_interference"),
        },
        "coord11_extrap_size_n24_to_48": {
            "extrap_size_fq": sov["fq_acc"],
            "extrap_size_clause": sov["clause_acc"],
            "extrap_size_cand": sov["cand_exact"],
            "extrap_size_root_all": sov["root_exact_all"],
        },
    }


def _score_from_preds(items: List[dict], preds: List[dict]) -> dict:
    by_mod = {}
    for mod in abi.MODULES:
        idxs = [i for i, it in enumerate(items) if it["module"] == mod]
        if idxs:
            by_mod[mod] = tu._compute_slice_metrics([items[i] for i in idxs], [preds[i] for i in idxs])
    out = {
        "pred_sha256": tu.pred_hash(preds),
        "overall": tu._compute_slice_metrics(items, preds),
        "by_module": by_mod,
    }
    if any(it["module"] == "B1_COMPLETENESS" for it in items):
        out["b1_completeness"] = tu._eval_b1_disaggregated(items, preds)
    if any(it["module"] == "B2_ROLE_BINDING" for it in items):
        out["b2_role_binding"] = tu._eval_b2_disaggregated(items, preds)
    if any(it["module"] == "B3_DEPTH" for it in items):
        out["b3_depth"] = tu._eval_b3_disaggregated(items, preds)
    if any(it["module"] == "B4_REVISION" for it in items):
        out["b4_revision"] = tu._eval_b4_disaggregated(items, preds)
    return out


def eval_gf_checkpoint(name: str, ckpt_path: Path, splits: dict, rounds: Optional[int] = None) -> dict:
    ck = safe_load_checkpoint(ckpt_path)
    m = _build_gf_model(name).eval()
    m.load_state_dict(ck["state_dict"], strict=True)
    n_params = int(abi.count_params(m))

    scorecards = {}
    for sp_name, sp_items in splits.items():
        if rounds is None:
            sc = tu.evaluate_disaggregated(m, sp_items, device="cpu", batch_size=32)
        else:
            preds = predict_with_rounds(m, sp_items, rounds=rounds, batch_size=32)
            sc = _score_from_preds(sp_items, preds)
        scorecards[sp_name] = sc

    coords = extract_12_coordinates(scorecards["DEV_IN"], scorecards["DEV_EXTRAP_DEPTH"], scorecards["DEV_EXTRAP_SIZE"])
    out = {
        "model": name,
        "checkpoint_rel": str(ckpt_path.relative_to(rg.GF_RUNS)).replace("\\", "/"),
        "params": n_params,
        "default_eval_rounds": getattr(m, "eval_rounds", getattr(m, "rounds", None)),
        "rounds": rounds if rounds is not None else "default",
        "pred_sha256": {k: v["pred_sha256"] for k, v in scorecards.items()},
        "coords": coords,
    }
    del m, scorecards
    gc.collect()
    return out


def collect_historical_stage0() -> dict:
    files = {
        "hist:ruler": rg.GF_RUNS / "runs/repro_historical_ruler.json",
        "hist:tp": rg.GF_RUNS / "runs/repro_historical_tp.json",
        "hist:graph": rg.GF_RUNS / "runs/repro_historical_graph.json",
        "hist:recurrent": rg.GF_RUNS / "runs/repro_historical_recurrent.json",
        "hist:recurrent_cond": rg.GF_RUNS / "runs/repro_historical_recurrent-cond.json",
    }
    out = {}
    for k, fp in files.items():
        d = json.loads(fp.read_text(encoding="utf-8"))
        out[k] = {
            "params": d["params"],
            "status": d["status"],
            "population": "BANK-v3-expanded:DEV (evaluator distinct from gf_curriculum_v01)",
            "reproduced_metrics": d["reproduced_metrics"],
        }
    return out


def fmt(v: Optional[float], w: int = 6) -> str:
    if v is None:
        return "—".rjust(w)
    return f"{v:.4f}"


def write_atlas(data: dict) -> str:
    full = data["full_models"]
    growth = data["growth_models"]
    horizon = data["horizon_stability"]
    hist = data["historical_stage0"]

    lines = [
        "# DEVELOPMENTAL-CAPABILITY-ATLAS · `CLAUDIA-GF-A01`",
        "",
        f"**Generated UTC:** {data['generated_utc']}  ",
        "**Scope:** All `17` full `gf_curriculum_v01` models + `12` independent `sub128`/`n512`/`n2048` budget specimens + `8` `R=6` vs `R=8` horizon checks + `5` Stage-0 `BANK-v3-expanded` historical anchors.",
        "**Non-Scalarized Rule:** Every capability coordinate is reported independently; no composite scalar score is computed.",
        "**Exposure Disclosure:** `gf_curriculum_v01` `DEV_IN` (`1024`), `DEV_EXTRAP_DEPTH` (`256`), `DEV_EXTRAP_SIZE` (`256`) — logged in [EXPOSURE-LEDGER.jsonl](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a01-computational-anatomy-v01/EXPOSURE-LEDGER.jsonl).",
        "",
        "---",
        "",
        "## 1. Stage-0 Historical Baseline (`BANK-v3-expanded`, Distinct Schema)",
        "",
        "> Parent historical models evaluated on the Stage-0 `BANK-v3-expanded` schema (`deletion_a/b`, `role_swap_*`). Do not equate numerically with `gf_curriculum_v01`.",
        "",
        "| Specimen | Params | `root_all` | `cand_ex` | `fq_acc` | `unk_f1` | `del_a` | `del_b` | `swap_in_dom` | `swap_undec` |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for k, rec in hist.items():
        rm = rec["reproduced_metrics"]
        lines.append(
            f"| `{k}` | {rec['params']:,} | {fmt(rm.get('root_exact_all'))} | {fmt(rm.get('cand_exact'))} | "
            f"{fmt(rm.get('fq_acc'))} | {fmt(rm.get('unk_f1'))} | {fmt(rm.get('deletion_a'))} | "
            f"{fmt(rm.get('deletion_b'))} | {fmt(rm.get('role_swap_in_domain'))} | {fmt(rm.get('role_swap_undeclared'))} |"
        )

    lines += [
        "",
        "---",
        "",
        "## 2. Primary `gf_curriculum_v01` Capability Matrix (17 Full Models)",
        "",
        "### 2.1 Overall & Out-of-Distribution Generalization (`DEV_IN`, `DEV_EXTRAP_DEPTH`, `DEV_EXTRAP_SIZE`)",
        "",
        "| Model | Family | Params | `DEV_IN fq` | `DEV_IN cl` | `DEV_IN cand` | `DEV_IN root` | `DEPTH fq` | `DEPTH root` | `SIZE fq` | `SIZE root` | `B4 pair_ex` |",
        "|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for r in full:
        c = r["coords"]
        c1, c9, c10, c11 = c["coord01_overall_dev_in"], c["coord09_extrap_depth_d1_to_d6"], c["coord10_b4_selective_revision"], c["coord11_extrap_size_n24_to_48"]
        lines.append(
            f"| `{r['model']}` | {r['family']} | {r['params']:,} | {fmt(c1['fq_acc'])} | {fmt(c1['clause_acc'])} | "
            f"{fmt(c1['cand_exact'])} | {fmt(c1['root_exact_all'])} | {fmt(c9['extrap_depth_fq'])} | {fmt(c9['extrap_depth_root_all'])} | "
            f"{fmt(c11['extrap_size_fq'])} | {fmt(c11['extrap_size_root_all'])} | {fmt(c10['pair_exact'])} |"
        )

    lines += [
        "",
        "### 2.2 Coordinates 2–5: Polarity, Completeness, Conflict, and Scope Declaration (`B1` & `B2`)",
        "",
        "| Model | `C_POS` | `C_NEG` | `C_ABS` | `I_ABS` | `unk_f1` | `C_CONF` | `I_CONF` | `q_conf_f1` | `perm_acc` | `B2_in_dom` | `B2_undec` |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for r in full:
        c = r["coords"]
        c2, c3, c4, c5 = c["coord02_polarity_pos_vs_neg"], c["coord03_completeness_vs_absent"], c["coord04_conflict_and_permission"], c["coord05_declared_vs_undeclared_scope"]
        lines.append(
            f"| `{r['model']}` | {fmt(c2['complete_present_fq'])} | {fmt(c2['complete_negated_fq'])} | {fmt(c3['complete_absent_fq'])} | "
            f"{fmt(c3['incomplete_absent_fq'])} | {fmt(c3['fq_unknown_f1'])} | {fmt(c4['complete_conflicting_fq'])} | {fmt(c4['incomplete_conflicting_fq'])} | "
            f"{fmt(c4['q_conflict_f1'])} | {fmt(c4['perm_acc'])} | {fmt(c5['b2_in_domain_fq'])} | {fmt(c5['b2_undeclared_slot_fq'])} |"
        )

    lines += [
        "",
        "### 2.3 Coordinates 6–7: Role Swaps, `repeated_entity`, and Unary vs Binary Completeness",
        "",
        "| Model | `orig_fq` | `in_dom_fq` | `multi_rel_fq` | `rep_ent_fq` | `orig_cand` | `rep_ent_cand` | `u:C_ABS` | `b:C_ABS` | `u:I_ABS` | `b:I_ABS` |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for r in full:
        c = r["coords"]
        c6, c7 = c["coord06_role_binding_and_swaps"], c["coord07_unary_vs_binary"]
        lines.append(
            f"| `{r['model']}` | {fmt(c6['original_fq'])} | {fmt(c6['in_domain_fq'])} | {fmt(c6['multi_rel_same_pair_fq'])} | "
            f"{fmt(c6['repeated_entity_fq'])} | {fmt(c6['original_cand'])} | {fmt(c6['repeated_entity_cand'])} | "
            f"{fmt(c7['complete_absent_unary'])} | {fmt(c7['complete_absent_binary'])} | {fmt(c7['incomplete_absent_unary'])} | {fmt(c7['incomplete_absent_binary'])} |"
        )

    lines += [
        "",
        "### 2.4 Coordinates 8–10: Multi-Hop Depth (`d=1..6`), Gated Upstream, and `B4` Selective Revision",
        "",
        "| Model | `d1_tgt` | `d2_tgt` | `d3_tgt` | `d4_tgt` | `d5_tgt` | `d6_tgt` | `up_d6` | `B4 fq_ch` | `B4 fq_un` | `B4 fq_xb` | `B4 xb_int` | `B4 cl_ch` | `B4 cl_un` |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for r in full:
        c = r["coords"]
        c8, c9, c10 = c["coord08_multihop_in_domain_b3"], c["coord09_extrap_depth_d1_to_d6"], c["coord10_b4_selective_revision"]
        lines.append(
            f"| `{r['model']}` | {fmt(c8['d1_tgt'])} | {fmt(c8['d2_tgt'])} | {fmt(c8['d3_tgt'])} | "
            f"{fmt(c9['d4_tgt'])} | {fmt(c9['d5_tgt'])} | {fmt(c9['d6_tgt'])} | {fmt(c9['gated_upstream_d6'])} | "
            f"{fmt(c10['fq_changed_both_ok'])} | {fmt(c10['fq_unaffected_both_ok'])} | {fmt(c10['fq_cross_bind_both_ok'])} | "
            f"{fmt(c10['fq_cross_bind_interference'])} | {fmt(c10['cl_changed_both_ok'])} | {fmt(c10['cl_unaffected_both_ok'])} |"
        )

    lines += [
        "",
        "---",
        "",
        "## 3. Independent Sample-Budget Regimes (`sub128`, `n512`, `n2048` vs `full`)",
        "",
        "> Strictly independent cold-start training runs at smaller data budgets (not continuous optimizer snapshots).",
        "",
        "| Model | Regime | `DEV_IN fq` | `DEV_IN root` | `rep_ent_fq` | `DEPTH fq` | `d6_tgt` | `SIZE fq` | `B4 pair_ex` |",
        "|---|---|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for r in growth:
        c = r["coords"]
        lines.append(
            f"| `{r['model']}` | `{r['regime']}` | {fmt(c['coord01_overall_dev_in']['fq_acc'])} | "
            f"{fmt(c['coord01_overall_dev_in']['root_exact_all'])} | {fmt(c['coord06_role_binding_and_swaps']['repeated_entity_fq'])} | "
            f"{fmt(c['coord09_extrap_depth_d1_to_d6']['extrap_depth_fq'])} | {fmt(c['coord09_extrap_depth_d1_to_d6']['d6_tgt'])} | "
            f"{fmt(c['coord11_extrap_size_n24_to_48']['extrap_size_fq'])} | {fmt(c['coord10_b4_selective_revision']['pair_exact'])} |"
        )

    lines += [
        "",
        "---",
        "",
        "## 4. Coordinate 12: Horizon Extrapolation Stability (`R=6` Default vs `R=8` Stress)",
        "",
        "| Model | `DEV_IN fq (R=6 -> R=8)` | `DEPTH fq (R=6 -> R=8)` | `d6_tgt (R=6 -> R=8)` | `DEPTH cand (R=6 -> R=8)` |",
        "|---|---|---|---|---|",
    ]
    for h in horizon:
        c6, c8 = h["r6"], h["r8"]
        lines.append(
            f"| `{h['model']}` | {fmt(c6['coord01_overall_dev_in']['fq_acc'])} -> {fmt(c8['coord01_overall_dev_in']['fq_acc'])} | "
            f"{fmt(c6['coord09_extrap_depth_d1_to_d6']['extrap_depth_fq'])} -> {fmt(c8['coord09_extrap_depth_d1_to_d6']['extrap_depth_fq'])} | "
            f"{fmt(c6['coord09_extrap_depth_d1_to_d6']['d6_tgt'])} -> {fmt(c8['coord09_extrap_depth_d1_to_d6']['d6_tgt'])} | "
            f"{fmt(c6['coord09_extrap_depth_d1_to_d6']['extrap_depth_cand'])} -> {fmt(c8['coord09_extrap_depth_d1_to_d6']['extrap_depth_cand'])} |"
        )

    lines.append("")
    return "\n".join(lines)


def main():
    with rg.ResourceTelemetry(stage="Expedition_01", task="exp01_developmental_archaeology") as tel:
        dev_in = curr.load_split("DEV_IN")
        dev_depth = curr.load_split("DEV_EXTRAP_DEPTH")
        dev_size = curr.load_split("DEV_EXTRAP_SIZE")
        splits = {"DEV_IN": dev_in, "DEV_EXTRAP_DEPTH": dev_depth, "DEV_EXTRAP_SIZE": dev_size}

        full_results = []
        full_by_name = {}
        for name, ckpt_p, fam in FULL_CHECKPOINTS:
            rec = eval_gf_checkpoint(name, ckpt_p, splits, rounds=None)
            rec["family"] = fam
            full_results.append(rec)
            full_by_name[name] = rec
            print(f"[Exp01 full] {name:22s} fq={rec['coords']['coord01_overall_dev_in']['fq_acc']:.4f} root={rec['coords']['coord01_overall_dev_in']['root_exact_all']:.4f} depth_d6={rec['coords']['coord09_extrap_depth_d1_to_d6']['d6_tgt']:.4f}")

        growth_results = []
        for name, regime, ckpt_p in GROWTH_CHECKPOINTS:
            rec = eval_gf_checkpoint(name, ckpt_p, splits, rounds=None)
            rec["regime"] = regime
            growth_results.append(rec)
            print(f"[Exp01 growth] {name:20s} {regime:6s} fq={rec['coords']['coord01_overall_dev_in']['fq_acc']:.4f} root={rec['coords']['coord01_overall_dev_in']['root_exact_all']:.4f}")

        horizon_results = []
        in_depth_splits = {"DEV_IN": dev_in, "DEV_EXTRAP_DEPTH": dev_depth, "DEV_EXTRAP_SIZE": dev_size}
        ckpt_lookup = {n: p for n, p, _ in FULL_CHECKPOINTS}
        for name in HORIZON_MODELS:
            def_r = full_by_name[name].get("default_eval_rounds")
            rec6 = full_by_name[name] if def_r == 6 else eval_gf_checkpoint(name, ckpt_lookup[name], in_depth_splits, rounds=6)
            rec8 = eval_gf_checkpoint(name, ckpt_lookup[name], in_depth_splits, rounds=8)
            horizon_results.append({
                "model": name,
                "default_eval_rounds": def_r,
                "r6": rec6["coords"],
                "r8": rec8["coords"],
            })
            d6_6 = rec6["coords"]["coord09_extrap_depth_d1_to_d6"]["extrap_depth_fq"]
            d6_8 = rec8["coords"]["coord09_extrap_depth_d1_to_d6"]["extrap_depth_fq"]
            print(f"[Exp01 R=6->8 (def={def_r})] {name:22s} DEPTH_fq {d6_6:.4f} -> {d6_8:.4f}")

        hist = collect_historical_stage0()

        payload = {
            "schema": "claudia_gf_a01.developmental_archaeology.v1",
            "generated_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
            "historical_stage0": hist,
            "full_models": full_results,
            "growth_models": growth_results,
            "horizon_stability": horizon_results,
        }
        (rg.A01_ROOT / "DEVELOPMENTAL-ARCHAEOLOGY.json").write_text(json.dumps(payload, indent=2), encoding="utf-8")
        atlas_md = write_atlas(payload)
        (rg.A01_ROOT / "DEVELOPMENTAL-CAPABILITY-ATLAS.md").write_text(atlas_md, encoding="utf-8")

        rg.append_jsonl(
            rg.A01_ROOT / "EXPOSURE-LEDGER.jsonl",
            {
                "timestamp_utc": payload["generated_utc"],
                "stage": "Expedition_01",
                "task": "developmental_archaeology",
                "splits_accessed": ["gf_curriculum:DEV_IN", "gf_curriculum:DEV_EXTRAP_DEPTH", "gf_curriculum:DEV_EXTRAP_SIZE"],
                "models_evaluated": len(FULL_CHECKPOINTS) + len(GROWTH_CHECKPOINTS) + len(HORIZON_MODELS),
                "mode": "READ_ONLY_INFERENCE",
            },
        )
        rg.append_jsonl(
            rg.A01_ROOT / "DEVELOPMENT-ITERATIONS.jsonl",
            {
                "iteration": 1,
                "stage": "Expedition_01",
                "event": "developmental_archaeology_complete",
                "timestamp_utc": payload["generated_utc"],
                "details": f"Evaluated {len(FULL_CHECKPOINTS)} full GF models, {len(GROWTH_CHECKPOINTS)} growth/sub128 models, {len(HORIZON_MODELS)} R=6->8 checks across 12 functional coordinates.",
            },
        )


if __name__ == "__main__":
    main()
