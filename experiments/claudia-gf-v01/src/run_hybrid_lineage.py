"""Runner for CLAUDIA-GF Expedition E (E1-E4 TP + R-GCN Hybrid Lineage).

Modes:
  --mode cpu-verify : Strict CPU-only verification suite (cuda_initialized=False):
                      - E1-E4 parameter counts vs TP/R-GCN reference budgets (~0.95M-1.5M)
                      - zero target leakage audit
                      - verify_invariances (id_redraw_flip_rate=0.0, perm/pad/relab) + R=1,6,8
                      - encode_world / query_candidates / query_fact_queries parity
                      - d=6 / n_ent<=48 DEV_EXTRAP_SIZE + R=1..8 finite forward sweep
                      - 10-step CPU smoke optimization on gf_curriculum_v01 (n=32 TRAIN)
                      - 10-step CPU smoke optimization of BankUnifiedModel (TP, RGCN, E1-E4,
                        baselines) on BANK-v4 and BANK-v5 integrated (n=32 TRAIN)
                      - Receipt -> D:\\codex-runs\\claudia-gf-v01\\runs\\hybrid_lineage\\cpu_verify_receipt.json
  --mode train      : Serialized GPU/CPU training (n=128 subset gate -> 512/2048/full
                      TRAIN growth curve -> frozen DEV_IN, DEV_EXTRAP_DEPTH, DEV_EXTRAP_SIZE ->
                      R=1..8 depth sweep -> latency & VRAM telemetry -> failure localization).
"""
from __future__ import annotations

import argparse
import copy
import datetime as dt
import json
import os
import sys
import time
from pathlib import Path
from typing import Dict, List, Sequence

sys.dont_write_bytecode = True


def _early_cpu_guard() -> None:
    """Force CPU-only before importing torch when --mode cpu-verify or --device cpu."""
    argv = sys.argv[1:]
    req_cpu = ("--device" in argv and len(argv) > argv.index("--device") + 1 and argv[argv.index("--device") + 1] == "cpu")
    if "--device=cpu" in argv:
        req_cpu = True
    is_verify = "--mode" not in argv or ("--mode" in argv and len(argv) > argv.index("--mode") + 1 and argv[argv.index("--mode") + 1] == "cpu-verify") or "--mode=cpu-verify" in argv
    if req_cpu or is_verify:
        os.environ["CUDA_VISIBLE_DEVICES"] = "-1"


_early_cpu_guard()

SRC_DIR = Path(__file__).resolve().parent
GF_ROOT = SRC_DIR.parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

import numpy as np  # noqa: E402
import torch  # noqa: E402
import torch.nn as nn  # noqa: E402

from curriculum import gf_abi as abi  # noqa: E402
from curriculum import gf_curriculum as curr  # noqa: E402
from models.hybrid_lineage import (  # noqa: E402
    HYBRID_LINEAGE_MODELS,
    build_hybrid_model,
    encode_world_dispatch,
    query_candidates_dispatch,
    supports_encode_once,
)
import run_bank_benchmarks as rbb  # noqa: E402
import train_utils as tu  # noqa: E402

RUNS_DIR = Path(r"D:\codex-runs\claudia-gf-v01\runs\hybrid_lineage")

MODEL_ORDER = [
    "e1_tp_to_rgcn",
    "e2_rgcn_to_tp",
    "e3_parallel_fusion",
    "e4_coupled_recurrent",
]

MODEL_SPECS = {
    "e1_tp_to_rgcn": {
        "class_name": "E1_TPToRGCN",
        "cfg": {},
        "lr": 1e-3,
        "recurrent": True,
    },
    "e2_rgcn_to_tp": {
        "class_name": "E2_RGCNToTP",
        "cfg": {},
        "lr": 1e-3,
        "recurrent": True,
    },
    "e3_parallel_fusion": {
        "class_name": "E3_ParallelFusion",
        "cfg": {},
        "lr": 1e-3,
        "recurrent": True,
    },
    "e4_coupled_recurrent": {
        "class_name": "E4_CoupledRecurrent",
        "cfg": {},
        "lr": 1e-3,
        "recurrent": True,
    },
}

DEFAULT_BANK_VERIFY_BACKBONES = (
    "typed_mlp",
    "ruler_baseline",
    "tp_v2",
    "rgcn_v3",
    "e1_tp_to_rgcn",
    "e2_rgcn_to_tp",
    "e3_parallel_fusion",
    "e4_coupled_recurrent",
)


class RoundsWrapper(nn.Module):
    """Thin wrapper forcing an explicit evaluation depth R during invariance/eval calls."""

    def __init__(self, model: nn.Module, rounds: int):
        super().__init__()
        self.model = model
        self.rounds = int(rounds)

    def forward(self, b: dict, ids: torch.Tensor, rounds=None) -> dict:
        return self.model(b, ids, rounds=self.rounds)


def _select_models(arg: str) -> List[str]:
    if arg.strip().lower() == "all":
        return list(MODEL_ORDER)
    names = [s.strip() for s in arg.split(",") if s.strip()]
    for n in names:
        if n not in MODEL_SPECS:
            raise KeyError(f"Unknown hybrid model '{n}'. Valid: {MODEL_ORDER}")
    return names


def _balanced_n_roots(items: List[dict], n_roots: int = 32) -> List[dict]:
    """Deterministically select n_roots balanced across B1..B4 (preserving whole families)."""
    per_mod = max(2, n_roots // len(abi.MODULES))
    picked: List[dict] = []
    for mod in abi.MODULES:
        mod_items = [it for it in items if it["module"] == mod]
        if mod == "B2_ROLE_BINDING":
            rep = [it for it in mod_items if any(cm.get("b2_swap_type") == "repeated_entity" for cm in it["c_meta"])]
            rep_roots = {it["root"] for it in rep}
            other = [it for it in mod_items if it["root"] not in rep_roots]
            chosen = (rep[:per_mod] + other)[:per_mod]
        elif mod == "B3_DEPTH":
            fam_groups = {}
            for it in mod_items:
                fam_groups.setdefault(it["family"], []).append(it)
            by_kind = {}
            for _, grp in fam_groups.items():
                k = grp[0]["root_meta"].get("b3_kind", "REACH_CHAIN")
                by_kind.setdefault(k, []).append(grp)
            chosen = []
            kind_lists = [by_kind.get("GATED_REACH", []), by_kind.get("REACH_CHAIN", []), by_kind.get("CONTAINS_CHAIN", [])]
            idx_k = 0
            while len(chosen) < per_mod and any(kind_lists):
                kl = kind_lists[idx_k % len(kind_lists)]
                if kl:
                    chosen.extend(kl.pop(0))
                idx_k += 1
                if idx_k > per_mod * 4:
                    break
            chosen = chosen[:per_mod]
        else:
            chosen = mod_items[:per_mod]
        picked.extend(chosen)
    return picked[:n_roots]


@torch.no_grad()
def verify_zero_target_leakage(model: nn.Module, items: List[dict], device: str = "cpu") -> dict:
    """Confirm forward accepts target-stripped public inputs and is invariant to arbitrary target mutation."""
    model.eval()
    sub = items[:4]
    b_pub = abi.collate(sub, device=device, include_targets=False)
    ids = abi.make_ids(b_pub, torch.Generator().manual_seed(303), device=device)
    out_pub = model(b_pub, ids)

    mutated = copy.deepcopy(sub)
    for it in mutated:
        it["y_clause"] = np.where(it["y_clause"] >= 0, (it["y_clause"] + 1) % 4, -1).astype(np.int8)
        it["y_perm"] = (1 - it["y_perm"]).astype(np.int8)
        it["y_c_conflict"] = (1 - it["y_c_conflict"]).astype(np.int8)
        it["y_q"] = ((it["y_q"] + 1) % 3).astype(np.int8)
        it["y_q_conflict"] = (1 - it["y_q_conflict"]).astype(np.int8)
    b_mut = abi.collate(mutated, device=device, include_targets=True)
    out_mut = model(b_mut, ids)

    keys = ("clause", "perm", "fq", "q_conflict", "c_conflict")
    max_diff = max(float((out_pub[k] - out_mut[k]).abs().max().item()) for k in keys)
    all_finite = all(bool(torch.isfinite(out_pub[k]).all().item()) for k in keys)
    return {
        "passed": bool(all_finite and max_diff == 0.0),
        "target_mutation_max_diff": max_diff,
        "all_outputs_finite": all_finite,
        "public_keys_only": [k for k in b_pub.keys()],
    }


@torch.no_grad()
def verify_encode_once_parity(model: nn.Module, items: List[dict], device: str = "cpu", rounds: int = 4) -> dict:
    """Verify separated encode_world + query_candidates / query_fact_queries -> heads matches full forward."""
    model.eval()
    sub = items[:4]
    b = abi.collate(sub, device=device, include_targets=False)
    ids = abi.make_ids(b, torch.Generator().manual_seed(404), device=device)
    full_out = model(b, ids, rounds=rounds)
    ws = encode_world_dispatch(model, b, ids, rounds=rounds)
    hc = query_candidates_dispatch(model, b, ws)
    hfq = model.query_fact_queries(b, ws)
    disp_out = model.heads(hc, hfq)
    max_diff = max(float((full_out[k] - disp_out[k]).abs().max().item()) for k in ("clause", "perm", "fq", "q_conflict", "c_conflict"))
    sup = supports_encode_once(model)
    return {
        "passed": bool(sup and max_diff <= 1e-5),
        "supports_encode_once": sup,
        "max_diff": max_diff,
    }


def _cpu_smoke_10steps(
    name: str,
    model: nn.Module,
    smoke_items: List[dict],
    extrap_sample: List[dict],
    lr: float = 1e-3,
    seed: int = 0,
) -> dict:
    """10-step CPU smoke optimization on n=32 TRAIN + finite d=6/n_ent<=48 R=1..8 sweep."""
    torch.manual_seed(seed)
    model = model.to("cpu")
    opt = torch.optim.AdamW(model.parameters(), lr=lr, weight_decay=1e-4)
    sampler = tu.FamilyBatchSampler(smoke_items, batch_size=len(smoke_items), seed=seed)
    gen = torch.Generator().manual_seed(seed + 111)

    losses: List[float] = []
    grad_norms: List[float] = []
    any_nan_inf = False
    nonzero_grad_params = 0
    total_params = sum(1 for _ in model.parameters())
    round_schedule = [1, 2, 3, 4, 6, 2, 4, 6, 3, 4]

    t0 = time.perf_counter()
    model.train()
    for step in range(10):
        idx = sampler.draw_batch_indices()
        batch = abi.collate([smoke_items[k] for k in idx], device="cpu", include_targets=True)
        ids = abi.make_ids(batch, gen, device="cpu")
        out = model(batch, ids, rounds=round_schedule[step])
        for k in ("clause", "perm", "fq", "q_conflict", "c_conflict"):
            if not torch.isfinite(out[k]).all():
                any_nan_inf = True

        loss, _ = abi.gf_loss_fn(out, batch)
        if not torch.isfinite(loss):
            any_nan_inf = True

        opt.zero_grad(set_to_none=True)
        loss.backward()
        for p in model.parameters():
            if p.grad is not None and not torch.isfinite(p.grad).all():
                any_nan_inf = True
        gn = float(nn.utils.clip_grad_norm_(model.parameters(), 1.0).item())
        if not np.isfinite(gn):
            any_nan_inf = True
        if step == 9:
            nonzero_grad_params = sum(1 for p in model.parameters() if p.grad is not None and p.grad.abs().max().item() > 0)
        opt.step()

        losses.append(round(float(loss.item()), 5))
        grad_norms.append(round(gn, 5))

    # Forward sanity across R=1..8 at DEV_EXTRAP_SIZE / d=6 / n_ent<=48 (target-stripped public only)
    model.eval()
    b_size = abi.collate(extrap_sample, device="cpu", include_targets=False)
    ids_size = abi.make_ids(b_size, torch.Generator().manual_seed(789), device="cpu")
    r_sweep_finite: Dict[str, bool] = {}
    depth_sweep_ok = True
    with torch.no_grad():
        for r in range(1, 9):
            o = model(b_size, ids_size, rounds=r)
            ok = all(bool(torch.isfinite(o[k]).all().item()) for k in ("clause", "perm", "fq", "q_conflict", "c_conflict"))
            r_sweep_finite[f"R{r}"] = ok
            if not ok:
                depth_sweep_ok = False
                any_nan_inf = True

    max_n_ent = max(int(it["n_ent"]) for it in extrap_sample)
    max_depth = max(int(it["root_meta"].get("required_depth", 0)) for it in extrap_sample)
    elapsed_s = time.perf_counter() - t0
    passed = bool(
        not any_nan_inf
        and depth_sweep_ok
        and all(g > 0.0 for g in grad_norms)
        and nonzero_grad_params > 0
        and losses[-1] < losses[0]
    )
    return {
        "passed": passed,
        "steps": 10,
        "smoke_roots": len(smoke_items),
        "elapsed_s": round(elapsed_s, 3),
        "losses": losses,
        "loss_step1": losses[0],
        "loss_step10": losses[-1],
        "loss_min": min(losses),
        "grad_norms": grad_norms,
        "nonzero_grad_param_tensors": nonzero_grad_params,
        "total_param_tensors": total_params,
        "any_nan_inf": any_nan_inf,
        "extrap_sample_max_n_ent": max_n_ent,
        "extrap_sample_max_depth": max_depth,
        "r1_8_finite": r_sweep_finite,
        "extrap_size_and_r1_8_ok": depth_sweep_ok,
    }


def run_cpu_verify(
    model_names: Sequence[str],
    cache_dir: Path,
    out_dir: Path,
    *,
    bank_backbones: Sequence[str] = DEFAULT_BANK_VERIFY_BACKBONES,
    include_bank_smoke: bool = True,
    seed: int = 0,
) -> dict:
    """Execute strict CPU-only Expedition E + BANK unified verification suite."""
    assert not torch.cuda.is_initialized(), "CUDA initialized before cpu-verify!"
    out_dir.mkdir(parents=True, exist_ok=True)
    t_start = dt.datetime.now(dt.timezone.utc).isoformat()
    print(f"[{t_start}] Expedition E CPU-ONLY Verification (models={list(model_names)})", flush=True)

    train_items = curr.load_split("TRAIN", cache_dir)
    dev_depth = curr.load_split("DEV_EXTRAP_DEPTH", cache_dir)
    dev_size = curr.load_split("DEV_EXTRAP_SIZE", cache_dir)
    smoke_32 = _balanced_n_roots(train_items, n_roots=32)

    # Pick target-stripped sample covering n_ent == 48 AND d == 6 for finite R=1..8 sweep
    size_48 = [it for it in dev_size if int(it["n_ent"]) == 48] or sorted(dev_size, key=lambda x: -int(x["n_ent"]))
    depth_6 = [it for it in dev_depth if int(it["root_meta"].get("required_depth", 0)) >= 6] or dev_depth
    extrap_sample = size_48[:2] + depth_6[:2]

    receipt = {
        "schema": "claudia-gf.hybrid_lineage_cpu_verify.v1",
        "started_utc": t_start,
        "device": "cpu",
        "cuda_initialized": bool(torch.cuda.is_initialized()),
        "torch_version": torch.__version__,
        "smoke_roots": len(smoke_32),
        "param_budget_band": [950_000, 1_500_000],
        "reference_params": {
            "tp_v2": 1_081_756,
            "tp_v0_wide": 1_086_055,
            "rgcn_v1": 1_324_532,
            "rgcn_v2": 952_582,
            "rgcn_v3": 954_534,
        },
        "models": {},
    }

    all_passed = True
    for name in model_names:
        spec = MODEL_SPECS[name]
        torch.manual_seed(seed)
        model = build_hybrid_model(name, **spec["cfg"]).to("cpu")
        n_params = abi.count_params(model)
        param_ok = 950_000 <= n_params <= 1_500_000

        leak = verify_zero_target_leakage(model, smoke_32, device="cpu")
        enc_par = verify_encode_once_parity(model, smoke_32, device="cpu", rounds=4)
        inv_default = tu.verify_invariances(model, smoke_32, device="cpu")
        inv_by_r = {
            f"R{r}": tu.verify_invariances(RoundsWrapper(model, r), smoke_32[:12], device="cpu")
            for r in (1, 6, 8)
        }
        inv_all_ok = bool(inv_default["passed"] and all(v["passed"] for v in inv_by_r.values()))
        smoke = _cpu_smoke_10steps(name, model, smoke_32, extrap_sample, lr=spec["lr"], seed=seed)

        model_ok = bool(
            param_ok
            and leak["passed"]
            and enc_par["passed"]
            and inv_all_ok
            and smoke["passed"]
        )
        all_passed = all_passed and model_ok

        receipt["models"][name] = {
            "class_name": spec["class_name"],
            "params": n_params,
            "param_in_950k_to_1500k": param_ok,
            "zero_target_leakage": leak,
            "encode_once_parity": enc_par,
            "invariances": inv_default,
            "invariances_r1_r6_r8": inv_by_r,
            "smoke_10steps": smoke,
            "passed": model_ok,
        }
        print(
            f"  [{name:22s}] params={n_params:,} (in_band={param_ok}) "
            f"id_redraw=({inv_default['id_redraw_clause_flip_rate']:.3f}/{inv_default['id_redraw_fq_flip_rate']:.3f}) "
            f"inv_R168={inv_all_ok} enc1={enc_par['passed']} leak={leak['passed']} "
            f"loss={smoke['loss_step1']:.3f}->{smoke['loss_step10']:.3f} "
            f"extrap_R1_8={smoke['extrap_size_and_r1_8_ok']} passed={model_ok}",
            flush=True,
        )

    if include_bank_smoke:
        print("\n=== Verifying Unified BANK-v4 / BANK-v5 Smoke Suite (CPU-only) ===", flush=True)
        bank_suite = rbb.run_bank_cpu_smoke_suite(bank_backbones, banks=("v4", "v5"), n_roots=32, steps=10, seed=seed)
        receipt["bank_unified_smoke"] = bank_suite
        all_passed = all_passed and bank_suite["passed"]

    assert not torch.cuda.is_initialized(), "CUDA initialized during cpu-verify!"
    receipt["cuda_initialized"] = bool(torch.cuda.is_initialized())
    receipt["all_passed"] = bool(all_passed)
    receipt["completed_utc"] = dt.datetime.now(dt.timezone.utc).isoformat()
    rpath = out_dir / "cpu_verify_receipt.json"
    rpath.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(f"\nSaved Expedition E CPU verify receipt -> {rpath} (sha256={tu.sha256_file(rpath)}, all_passed={all_passed})", flush=True)
    if not all_passed:
        raise SystemExit(1)
    return receipt


def _compact_headline(evals: dict) -> dict:
    h = {}
    for sp, sc in evals.items():
        ov = sc["overall"]
        entry = {
            "fq_acc": ov["fq_acc"],
            "clause_acc": ov["clause_acc"],
            "cand_exact": ov["cand_exact"],
            "legality_acc": ov["legality_acc"],
            "perm_acc": ov["perm_acc"],
            "root_exact_all": ov["root_exact_all"],
            "fq_unk_f1": ov["fq_unknown"]["f1"],
            "clause_unk_f1": ov["clause_unknown"]["f1"],
            "q_conflict_acc": ov["q_conflict_acc"],
            "q_conflict_f1": ov["q_conflict_f1"]["f1"],
        }
        if "b1_completeness" in sc:
            entry["b1_fq_cells"] = {k: v["acc"] for k, v in sc["b1_completeness"]["fq_by_cell"].items()}
        if "b2_role_binding" in sc:
            entry["b2_fq_swaps"] = {k: v["acc"] for k, v in sc["b2_role_binding"]["fq_by_swap_type"].items()}
            entry["b2_cand_swaps"] = {k: v["acc"] for k, v in sc["b2_role_binding"]["cand_exact_by_swap_type"].items()}
        if "b3_depth" in sc:
            entry["b3_fq_target_depths"] = {k: v["acc"] for k, v in sc["b3_depth"]["fq_target_by_depth"].items()}
            entry["b3_cand_depths"] = {k: v["acc"] for k, v in sc["b3_depth"]["cand_exact_by_depth"].items()}
        if "b4_revision" in sc:
            b4o = sc["b4_revision"]["overall"]
            entry["b4"] = {
                "pair_exact": b4o["pair_exact"],
                "fq_flip_recovered": b4o["fq_flip_recovered"],
                "fq_unaffected_preserved": b4o["fq_unaffected_preserved_correct"],
                "fq_cross_binding_interference": b4o["fq_cross_binding_interference"],
                "clause_flip_recovered": b4o["clause_flip_recovered"],
                "clause_unaffected_preserved": b4o["clause_unaffected_preserved_correct"],
                "perm_flip_recovered": b4o["perm_flip_recovered"],
                "perm_unaffected_preserved": b4o["perm_unaffected_preserved_correct"],
            }
        h[sp] = entry
    return h


def compute_failure_localization(evals: dict) -> dict:
    """Localize model weaknesses across B1 cells, B2 swaps, B3 depth decay, B4 interference, and extrap size."""
    sc_in = evals.get("DEV_IN", {})
    sc_dep = evals.get("DEV_EXTRAP_DEPTH", {})
    sc_sz = evals.get("DEV_EXTRAP_SIZE", {})

    b1_cells = {k: v["acc"] for k, v in sc_in.get("b1_completeness", {}).get("fq_by_cell", {}).items()}
    worst_b1 = sorted(b1_cells.items(), key=lambda kv: kv[1])[:3]

    b2_swaps = {k: v["acc"] for k, v in sc_in.get("b2_role_binding", {}).get("cand_exact_by_swap_type", {}).items()}
    worst_b2 = sorted(b2_swaps.items(), key=lambda kv: kv[1])

    b3_in = {k: v["acc"] for k, v in sc_in.get("b3_depth", {}).get("fq_target_by_depth", {}).items()}
    b3_ext = {k: v["acc"] for k, v in sc_dep.get("b3_depth", {}).get("fq_target_by_depth", {}).items()}
    b3_all = {**b3_in, **b3_ext}

    b4o = sc_in.get("b4_revision", {}).get("overall", {})
    ov_in = sc_in.get("overall", {})
    ov_sz = sc_sz.get("overall", {})
    ov_dep = sc_dep.get("overall", {})

    size_gap = {
        m: round(float(ov_sz.get(m, 0.0)) - float(ov_in.get(m, 0.0)), 4)
        for m in ("fq_acc", "clause_acc", "cand_exact", "root_exact_all")
        if m in ov_in and m in ov_sz
    }
    depth_gap = {
        m: round(float(ov_dep.get(m, 0.0)) - float(ov_in.get(m, 0.0)), 4)
        for m in ("fq_acc", "clause_acc", "cand_exact", "root_exact_all")
        if m in ov_in and m in ov_dep
    }

    error_candidates = {}
    if worst_b1:
        error_candidates[f"b1_cell:{worst_b1[0][0]}"] = round(1.0 - float(worst_b1[0][1]), 4)
    if worst_b2:
        error_candidates[f"b2_swap:{worst_b2[0][0]}"] = round(1.0 - float(worst_b2[0][1]), 4)
    if ov_dep:
        error_candidates["b3_extrap_depth_cand_err"] = round(1.0 - float(ov_dep.get("cand_exact", 1.0)), 4)
    if b4o:
        error_candidates["b4_pair_err"] = round(1.0 - float(b4o.get("pair_exact", 1.0)), 4)
        error_candidates["b4_cross_binding_interference"] = round(float(b4o.get("fq_cross_binding_interference", 0.0)), 4)
    if ov_sz:
        error_candidates["extrap_size_cand_err"] = round(1.0 - float(ov_sz.get("cand_exact", 1.0)), 4)

    ranked = sorted(error_candidates.items(), key=lambda kv: -kv[1])
    return {
        "worst_b1_fq_cells": worst_b1,
        "b2_cand_swap_ranking": worst_b2,
        "b3_fq_target_by_depth": b3_all,
        "b4_failure_rates": {
            "pair_error": round(1.0 - float(b4o.get("pair_exact", 1.0)), 4) if b4o else None,
            "fq_flip_missed": round(1.0 - float(b4o.get("fq_flip_recovered", 1.0)), 4) if b4o else None,
            "fq_cross_binding_interference": round(float(b4o.get("fq_cross_binding_interference", 0.0)), 4) if b4o else None,
        },
        "extrap_depth_minus_dev_in": depth_gap,
        "extrap_size_minus_dev_in": size_gap,
        "ranked_failure_modes": ranked,
        "primary_bottleneck": ranked[0][0] if ranked else None,
    }


def _run_depth_sweep(
    model: nn.Module,
    dev_in_b3: List[dict],
    dev_depth: List[dict],
    dev_size_b3: List[dict],
    device: str,
    batch_size: int,
) -> dict:
    """Evaluate R=1..8 on B3_DEPTH across DEV_IN (d=1..4), DEV_EXTRAP_DEPTH (d=5..6), DEV_EXTRAP_SIZE (d=1..6)."""
    sweep = {}
    for r in range(1, 9):
        wrapped = RoundsWrapper(model, r)
        sc_in = tu.evaluate_disaggregated(wrapped, dev_in_b3, device=device, batch_size=batch_size)
        sc_dep = tu.evaluate_disaggregated(wrapped, dev_depth, device=device, batch_size=batch_size)
        sc_sz = tu.evaluate_disaggregated(wrapped, dev_size_b3, device=device, batch_size=batch_size)
        sweep[str(r)] = {
            "DEV_IN_B3": {
                "fq_acc": sc_in["overall"]["fq_acc"],
                "cand_exact": sc_in["overall"]["cand_exact"],
                "fq_target_by_depth": sc_in["b3_depth"]["fq_target_by_depth"],
            },
            "DEV_EXTRAP_DEPTH": {
                "fq_acc": sc_dep["overall"]["fq_acc"],
                "cand_exact": sc_dep["overall"]["cand_exact"],
                "fq_target_by_depth": sc_dep["b3_depth"]["fq_target_by_depth"],
            },
            "DEV_EXTRAP_SIZE_B3": {
                "fq_acc": sc_sz["overall"]["fq_acc"],
                "cand_exact": sc_sz["overall"]["cand_exact"],
                "fq_target_by_depth": sc_sz["b3_depth"]["fq_target_by_depth"],
            },
        }
    return sweep


def run_train(
    model_names: Sequence[str],
    out_dir: Path,
    cache_dir: Path,
    *,
    batch_size: int = 32,
    subset_steps: int = 350,
    growth_sizes: Sequence[int] = (512, 2048),
    growth_steps: int = 1500,
    train_steps: int = 4000,
    seed: int = 0,
    device_req: str = "auto",
    log_ledgers: bool = False,
) -> dict:
    device, gpu_info = tu.select_device(device_req)
    out_dir.mkdir(parents=True, exist_ok=True)
    print(f"Device={device}, gpu_telemetry={gpu_info}", flush=True)

    train_items = curr.load_split("TRAIN", cache_dir)
    dev_in = curr.load_split("DEV_IN", cache_dir)
    dev_depth = curr.load_split("DEV_EXTRAP_DEPTH", cache_dir)
    dev_size = curr.load_split("DEV_EXTRAP_SIZE", cache_dir)
    fit_items, val_items = tu.split_train_families(train_items, val_frac=0.1)
    sub_128 = tu.select_subset(fit_items, n_roots=128)

    eval_splits = {
        "DEV_IN": dev_in,
        "DEV_EXTRAP_DEPTH": dev_depth,
        "DEV_EXTRAP_SIZE": dev_size,
    }
    dev_in_b3 = [it for it in dev_in if it["module"] == "B3_DEPTH"]
    dev_size_b3 = [it for it in dev_size if it["module"] == "B3_DEPTH"]

    summary = {
        "schema": "claudia-gf.hybrid_lineage_run.v1",
        "started_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "device": device,
        "gpu_telemetry_start": gpu_info,
        "batch_size": batch_size,
        "growth_sizes": list(growth_sizes),
        "runs": {},
    }
    summary_path = out_dir / "hybrid_lineage_summary.json"

    for name in model_names:
        spec = MODEL_SPECS[name]
        cfg = spec["cfg"]
        lr = spec["lr"]
        run_sub = out_dir / name

        # (a) n=128 subset gate
        torch.manual_seed(seed)
        m_sub = build_hybrid_model(name, **cfg).to(device)
        n_params = abi.count_params(m_sub)
        print(f"\n=== [{name}] ({spec['class_name']}, params={n_params:,}) ===", flush=True)
        sub_stats = tu.train_model(
            m_sub, sub_128, sub_128, run_sub / "sub128",
            steps=subset_steps, batch_size=min(32, batch_size), lr=lr,
            warmup=min(50, max(10, subset_steps // 6)), seed=seed,
            eval_every=subset_steps, device=device, run_label=f"{name}_sub128",
        )
        sub_eval = tu.evaluate_disaggregated(m_sub, sub_128, device=device, batch_size=min(32, batch_size))

        # (b) Growth curves (512 / 2048 -> TRAIN_val)
        growth_curve = {}
        for gsz in growth_sizes:
            g_items = tu.select_subset(fit_items, n_roots=gsz)
            torch.manual_seed(seed)
            m_g = build_hybrid_model(name, **cfg).to(device)
            g_stats = tu.train_model(
                m_g, g_items, val_items, run_sub / f"growth_{gsz}",
                steps=growth_steps, batch_size=batch_size, lr=lr,
                warmup=min(200, growth_steps // 6), seed=seed,
                eval_every=max(250, growth_steps // 2), device=device, run_label=f"{name}_n{gsz}",
            )
            g_val = tu.evaluate_disaggregated(m_g, val_items, device=device, batch_size=min(48, batch_size))
            growth_curve[str(gsz)] = {
                "roots": len(g_items),
                "train_stats": g_stats,
                "train_val_overall": g_val["overall"],
            }

        # (c) Full TRAIN -> TRAIN_val
        torch.manual_seed(seed)
        m_full = build_hybrid_model(name, **cfg).to(device)
        inv_pre = tu.verify_invariances(m_full, val_items, device=device)
        assert inv_pre["passed"], f"Pre-train invariances failed for {name}: {inv_pre}"
        train_stats = tu.train_model(
            m_full, fit_items, val_items, run_sub / "full",
            steps=train_steps, batch_size=batch_size, lr=lr,
            warmup=250, seed=seed, eval_every=500, device=device, run_label=name,
        )
        inv_post = tu.verify_invariances(m_full, val_items, device=device)

        # (d) Single frozen DEV evaluation + R=1..8 sweep + latency + failure localization
        val_sc = tu.evaluate_disaggregated(m_full, val_items, device=device, batch_size=min(48, batch_size))
        evals = {}
        for sp, items in eval_splits.items():
            t0 = time.time()
            sc = tu.evaluate_disaggregated(m_full, items, device=device, batch_size=min(48, batch_size))
            sc["eval_seconds"] = round(time.time() - t0, 3)
            evals[sp] = sc

        r_sweep = _run_depth_sweep(m_full, dev_in_b3, dev_depth, dev_size_b3, device=device, batch_size=min(48, batch_size))
        lat_in = tu.benchmark_latency(m_full, dev_in, devices=("cpu", "cuda") if device == "cuda" else ("cpu",), batch_size=batch_size)
        lat_size = tu.benchmark_latency(m_full, dev_size, devices=("cpu", "cuda") if device == "cuda" else ("cpu",), batch_size=batch_size)
        fail_loc = compute_failure_localization(evals)

        res_payload = {
            "model": name,
            "class_name": spec["class_name"],
            "cfg": cfg,
            "params": n_params,
            "lr": lr,
            "invariances_pre": inv_pre,
            "invariances_post": inv_post,
            "sub128_fit": {"steps": subset_steps, "train_stats": sub_stats, "sub128_overall": sub_eval["overall"]},
            "growth_curve": growth_curve,
            "full_train_stats": train_stats,
            "eval_train_val": val_sc,
            "evals": evals,
            "headline": _compact_headline(evals),
            "failure_localization": fail_loc,
            "r_sweep": r_sweep,
            "latency_dev_in": lat_in,
            "latency_dev_extrap_size": lat_size,
        }
        res_path = out_dir / f"{name}_results.json"
        res_path.write_text(json.dumps(res_payload, indent=2) + "\n", encoding="utf-8")

        summary["runs"][name] = {
            "class_name": spec["class_name"],
            "params": n_params,
            "invariances_post": inv_post,
            "sub128_overall": sub_eval["overall"],
            "train_elapsed_s": train_stats["elapsed_s"],
            "train_peak_vram_mb": train_stats["peak_vram_mb"],
            "train_rss_peak_mb": train_stats["rss_peak_mb"],
            "checkpoint_path": train_stats["checkpoint_path"],
            "checkpoint_sha256": train_stats["checkpoint_sha256"],
            "headline": res_payload["headline"],
            "failure_localization": fail_loc,
            "r_sweep": r_sweep,
            "latency_dev_in": lat_in,
            "latency_dev_extrap_size": lat_size,
            "results_path": str(res_path),
            "results_sha256": tu.sha256_file(res_path),
        }
        summary["completed_utc"] = dt.datetime.now(dt.timezone.utc).isoformat()
        summary_path.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")

        for sp, h in res_payload["headline"].items():
            print(f"  [{name}] {sp:17s} fq={h['fq_acc']:.4f} clause={h['clause_acc']:.4f} cand={h['cand_exact']:.4f} root_all={h['root_exact_all']:.4f}", flush=True)
        print(f"  [{name}] primary_bottleneck={fail_loc['primary_bottleneck']}", flush=True)

    if log_ledgers:
        tu.append_jsonl(GF_ROOT / "EXPOSURE-LEDGER.jsonl", {
            "timestamp_utc": summary["completed_utc"],
            "stage": "Expedition_E_Hybrid_Lineage",
            "event_type": "GF_CURRICULUM_HYBRID_EVAL_AND_TRAIN",
            "splits_evaluated": ["TRAIN_val", "DEV_IN", "DEV_EXTRAP_DEPTH", "DEV_EXTRAP_SIZE"],
            "forbidden_splits_touched": False,
            "models": {
                n: {
                    "params": summary["runs"][n]["params"],
                    "checkpoint_sha256": summary["runs"][n]["checkpoint_sha256"],
                }
                for n in model_names
            },
            "summary_path": str(summary_path),
            "summary_sha256": tu.sha256_file(summary_path),
        })
        tu.append_jsonl(GF_ROOT / "RESOURCE-LEDGER.jsonl", {
            "timestamp_utc": summary["completed_utc"],
            "stage": "Expedition_E_Hybrid_Lineage",
            "device": device,
            "gpu_telemetry_start": gpu_info,
            "runs": {
                n: {
                    "params": summary["runs"][n]["params"],
                    "train_elapsed_s": summary["runs"][n]["train_elapsed_s"],
                    "train_peak_vram_mb": summary["runs"][n]["train_peak_vram_mb"],
                    "train_rss_peak_mb": summary["runs"][n]["train_rss_peak_mb"],
                }
                for n in model_names
            },
        })

    return summary


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", default="cpu-verify", choices=["cpu-verify", "train"])
    ap.add_argument("--models", default=",".join(MODEL_ORDER))
    ap.add_argument("--bank_backbones", default=",".join(DEFAULT_BANK_VERIFY_BACKBONES))
    ap.add_argument("--skip_bank_verify", action="store_true")
    ap.add_argument("--out", default=str(RUNS_DIR))
    ap.add_argument("--cache", default=str(curr.CACHE_DIR))
    ap.add_argument("--batch_size", type=int, default=32)
    ap.add_argument("--subset_steps", type=int, default=350)
    ap.add_argument("--growth_sizes", default="512,2048")
    ap.add_argument("--growth_steps", type=int, default=1500)
    ap.add_argument("--train_steps", type=int, default=4000)
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--device", default="auto", choices=["auto", "cuda", "cpu"])
    ap.add_argument("--log_ledgers", action="store_true")
    args = ap.parse_args()

    model_names = _select_models(args.models)
    out_dir = Path(args.out)
    cache_dir = Path(args.cache)

    if args.mode == "cpu-verify":
        if args.device != "cpu":
            print("[cpu-verify] Enforcing CPU-only execution (CUDA_VISIBLE_DEVICES=-1).", flush=True)
        b_list = rbb._select_backbones(args.bank_backbones)
        run_cpu_verify(
            model_names=model_names,
            cache_dir=cache_dir,
            out_dir=out_dir,
            bank_backbones=b_list,
            include_bank_smoke=not args.skip_bank_verify,
            seed=args.seed,
        )
    else:
        gsizes = [int(x.strip()) for x in args.growth_sizes.split(",") if x.strip()]
        run_train(
            model_names=model_names,
            out_dir=out_dir,
            cache_dir=cache_dir,
            batch_size=args.batch_size,
            subset_steps=args.subset_steps,
            growth_sizes=gsizes,
            growth_steps=args.growth_steps,
            train_steps=args.train_steps,
            seed=args.seed,
            device_req=args.device,
            log_ledgers=args.log_ledgers,
        )


if __name__ == "__main__":
    main()
