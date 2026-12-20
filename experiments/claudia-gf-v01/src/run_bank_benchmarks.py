"""Unified BANK-v4 / BANK-v5 benchmark runner for Expedition D and Expedition E.

Evaluates TypedMLP, RulerBaseline, TP (tp_v1/tp_v2), R-GCN (rgcn_v2/rgcn_v3),
and E1-E4 TP+R-GCN hybrids on BANK-v4 (7 lanes, D1/D2) and BANK-v5 (10 lanes, D3)
via claudia-gf.bank_abi.v1 (TRAIN and DEV only; zero contact with forbidden splits).

Modes:
  --mode cpu-verify : Strict CPU-only verification (cuda_initialized=False),
                      invariances, zero-target-leakage, encode_world/query_candidates
                      parity, 10-step TRAIN-only smoke optimization on v4 & v5 (n=32),
                      and labeled DIAGNOSTIC_GOLD_SUBSTITUTION smoke check.
  --mode train      : Serialized GPU/CPU training (n=128 subset gate -> 512/2048
                      growth curve -> full TRAIN_fit/TRAIN_val -> single frozen
                      DEV disaggregated evaluation across all domain lanes, full/partial
                      modes, and V5 partial_zero_unresolved slices).
"""
from __future__ import annotations

import argparse
import copy
import datetime as dt
import gc
import json
import math
import os
import sys
import time
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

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

from bank_adapters import bank_abi as ba  # noqa: E402
from bank_adapters import bank_v4_adapter as v4  # noqa: E402
from bank_adapters import bank_v5_adapter as v5  # noqa: E402
from models import hybrid_lineage as hl  # noqa: E402
import train_utils as tu  # noqa: E402

RUNS_DIR = Path(r"D:\codex-runs\claudia-gf-v01\runs\bank_benchmarks")
BANK_BACKBONE_ORDER = list(hl.BANK_BACKBONES)
CPU_VERIFY_DEFAULT_BACKBONES = (
    "typed_mlp",
    "ruler_baseline",
    "tp_v2",
    "rgcn_v3",
    "e1_tp_to_rgcn",
    "e2_rgcn_to_tp",
    "e3_parallel_fusion",
    "e4_coupled_recurrent",
)


def _select_backbones(arg: str) -> List[str]:
    s = arg.strip().lower()
    if s == "all":
        return list(BANK_BACKBONE_ORDER)
    if s == "verify-default":
        return list(CPU_VERIFY_DEFAULT_BACKBONES)
    names = [x.strip() for x in arg.split(",") if x.strip()]
    for n in names:
        if n not in hl.BANK_BACKBONES:
            raise KeyError(f"Unknown BANK backbone '{n}'. Valid: {hl.BANK_BACKBONES}")
    return names


class BankFamilyBatchSampler:
    """Whole-family preserving epoch batch sampler stratified by (domain_lane, family_id)."""

    def __init__(self, items: List[dict], batch_size: int = 32, seed: int = 0):
        self.batch_size = int(batch_size)
        self.seed = int(seed)
        fam_to_indices: Dict[Tuple[str, str], List[int]] = {}
        for idx, it in enumerate(items):
            key = (str(it["domain_lane"]), str(it["family_id"]))
            fam_to_indices.setdefault(key, []).append(idx)
        self.families = list(fam_to_indices.values())
        self.epoch = 0

    def __iter__(self):
        rng = np.random.default_rng(self.seed + self.epoch)
        self.epoch += 1
        order = rng.permutation(len(self.families))
        batch: List[int] = []
        for fi in order:
            grp = self.families[int(fi)]
            if batch and len(batch) + len(grp) > self.batch_size:
                yield batch
                batch = []
            batch.extend(grp)
            while len(batch) > self.batch_size:
                yield batch[: self.batch_size]
                batch = batch[self.batch_size :]
        if batch:
            yield batch

    def __len__(self) -> int:
        total = sum(len(g) for g in self.families)
        return max(1, (total + self.batch_size - 1) // self.batch_size)


def _load_bank_split(
    bank: str,
    split: str,
    *,
    entry: str = "integrated",
    allow_diagnostic: bool = False,
) -> List[dict]:
    ba.assert_safe_bank_split(split)
    if bank == "v4":
        return v4.load_v4_split(split, entry=entry, allow_diagnostic=allow_diagnostic, use_cache=True, build_cache=True)
    if bank == "v5":
        return v5.load_v5_split(split, entry=entry, allow_diagnostic=allow_diagnostic, use_cache=True, build_cache=True)
    raise ValueError(f"Unknown bank '{bank}'; expected 'v4' or 'v5'")


def load_bank_train_subset_fast(
    bank: str,
    n_roots: int = 32,
    *,
    entry: str = "integrated",
    allow_diagnostic: bool = False,
    seed: int = 0,
) -> Tuple[List[dict], dict]:
    """Load a balanced TRAIN-only subset from cached bank pkls (or max_roots fallback), freeing full list."""
    ba.assert_safe_bank_split("TRAIN")
    diag_suffix = "_diag" if allow_diagnostic else ""
    cache_dir = v4.V4_CACHE_DIR if bank == "v4" else v5.V5_CACHE_DIR
    cache_path = cache_dir / f"{bank}_TRAIN_{entry}{diag_suffix}.pkl"
    if cache_path.exists():
        all_items = _load_bank_split(bank, "TRAIN", entry=entry, allow_diagnostic=allow_diagnostic)
        sub = ba.select_bank_subset(all_items, n_roots=n_roots, seed=seed)
        total_roots = len(all_items)
        del all_items
        gc.collect()
        meta = {"source": "cache_pkl", "cache_path": str(cache_path), "total_train_roots": total_roots, "selected_roots": len(sub)}
        return sub, meta
    max_per_lane = max(2, (n_roots + 6) // (7 if bank == "v4" else 10))
    if bank == "v4":
        raw = v4.load_v4_split("TRAIN", entry=entry, allow_diagnostic=allow_diagnostic, use_cache=False, build_cache=False, verify_views=False, max_roots_per_lane=max_per_lane)
    else:
        raw = v5.load_v5_split("TRAIN", entry=entry, allow_diagnostic=allow_diagnostic, use_cache=False, build_cache=False, verify_views=False, max_roots_per_lane=max_per_lane)
    sub = ba.select_bank_subset(raw, n_roots=n_roots, seed=seed)
    meta = {"source": "loader_slice", "max_roots_per_lane": max_per_lane, "selected_roots": len(sub)}
    return sub, meta


@torch.no_grad()
def verify_bank_zero_leakage(
    model: nn.Module,
    items: List[dict],
    *,
    allow_diagnostic: bool = False,
    device: str = "cpu",
) -> dict:
    """Confirm ordinary-mode target stripping, zero gold diag contamination, and invariance to target scrambling."""
    model.eval()
    sub = items[: min(8, len(items))]
    b_pub, ids = ba.collate_bank(sub, generator=torch.Generator().manual_seed(41), device=device, include_targets=False, return_ids=True)
    y_keys_in_pub = [k for k in b_pub.keys() if k.startswith("y_") or k.startswith("mask_")]

    diag_keys = ("has_diag_ground_inputs", "cand_diag_ground", "has_diag_conseq_inputs", "cand_diag_conseq")
    diag_ok = True
    if not allow_diagnostic:
        if any(k in b_pub for k in diag_keys):
            diag_ok = False
        if bool((b_pub["tok_kind"] >= ba.DIAG_TOK_KIND_START).any().item()):
            diag_ok = False

    out_pub = model(b_pub, ids, rounds=3)
    scrambled = copy.deepcopy(sub)
    for it in scrambled:
        for k, v in list(it.items()):
            if k.startswith("y_") and isinstance(v, np.ndarray):
                it[k] = np.zeros_like(v)
            elif k.startswith("y_") and isinstance(v, (int, float)):
                it[k] = 0
        for tk in ("grounding_targets", "consequence_targets", "policy_targets", "request_targets"):
            if tk in it and isinstance(it[tk], dict):
                it[tk] = {}
    b_scr = ba.collate_bank(scrambled, generator=torch.Generator().manual_seed(41), device=device, include_targets=True)
    out_scr = model(b_scr, ids, rounds=3)

    max_diff = max(float((out_pub[k] - out_scr[k]).abs().max().item()) for k in out_pub)
    all_finite = all(bool(torch.isfinite(out_pub[k]).all().item()) for k in out_pub)
    passed = bool(all_finite and diag_ok and not y_keys_in_pub and max_diff == 0.0)
    return {
        "passed": passed,
        "allow_diagnostic": bool(allow_diagnostic),
        "diag_tag": ba.DIAG_TAG if allow_diagnostic else None,
        "diag_inputs_clean": bool(diag_ok),
        "y_keys_in_public_batch": y_keys_in_pub,
        "target_scramble_max_diff": max_diff,
        "all_outputs_finite": all_finite,
    }


@torch.no_grad()
def verify_bank_invariances(
    model: nn.Module,
    items: List[dict],
    *,
    device: str = "cpu",
    rounds: Optional[int] = 3,
) -> dict:
    """Verify BANK ID-redraw invariance, encode_world/query_candidates parity, and candidate equivariance."""
    model.eval()
    sub = items[: min(8, len(items))]
    b, ids1 = ba.collate_bank(sub, generator=torch.Generator().manual_seed(17), device=device, include_targets=False, return_ids=True)
    ids2 = ba.make_bank_ids(b, generator=torch.Generator().manual_seed(29), device=device)

    o1 = model(b, ids1, rounds=rounds)
    o2 = model(b, ids2, rounds=rounds)
    id_max_diff = max(float((o1[k] - o2[k]).abs().max().item()) for k in o1)

    cm = b["cand_mask"]
    sm = b["slot_mask"]
    mode_flips = float((o1["mode"].argmax(-1) != o2["mode"].argmax(-1)).float().mean().item())
    cleg_flips = float((((o1["cand_legality"].argmax(-1) != o2["cand_legality"].argmax(-1)) & cm).sum().item()) / max(1, int(cm.sum().item())))
    obs_flips = float((((o1["obs_status"].argmax(-1) != o2["obs_status"].argmax(-1)) & sm).sum().item()) / max(1, int(sm.sum().item())))
    opt_p1 = o1["opt_actions"].masked_fill(~cm, -1e9).argmax(-1)
    opt_p2 = o2["opt_actions"].masked_fill(~cm, -1e9).argmax(-1)
    opt_flips = float((opt_p1 != opt_p2).float().mean().item())

    # encode_world + query_candidates parity
    ws = model.encode_world(b, ids1, rounds=rounds)
    rep = model.query_candidates(b, ws)
    o_cw = model.heads(rep, b)
    encode_once_diff = max(float((o1[k] - o_cw[k]).abs().max().item()) for k in o1)

    # Candidate ordering equivariance on valid candidate slice
    C = b["cand_mask"].shape[1]
    perm = torch.arange(C - 1, -1, -1, device=device)
    b_perm = {k: (v.clone() if torch.is_tensor(v) else v) for k, v in b.items()}
    for ck in ("cand_mask", "cand_act_idx", "cand_pre_slot", "cand_pre_op", "cand_pre_val", "cand_pre_mask", "cand_perm_slot", "cand_perm_op", "cand_perm_val", "cand_perm_mask", "cand_diag_ground", "cand_diag_conseq"):
        if ck in b_perm and torch.is_tensor(b_perm[ck]):
            b_perm[ck] = b_perm[ck][:, perm]
    o_perm = model(b_perm, ids1, rounds=rounds)
    cm_p = b_perm["cand_mask"]
    cand_perm_diff = max(
        float(((o1["cand_legality"][:, perm] - o_perm["cand_legality"]) * cm_p[..., None].to(o1["cand_legality"].dtype)).abs().max().item()),
        float(((o1["opt_actions"][:, perm] - o_perm["opt_actions"]) * cm_p.to(o1["opt_actions"].dtype)).abs().max().item()),
        float((o1["mode"] - o_perm["mode"]).abs().max().item()),
    )

    passed = (
        mode_flips == 0.0
        and cleg_flips == 0.0
        and obs_flips == 0.0
        and opt_flips == 0.0
        and id_max_diff < 1e-4
        and encode_once_diff < 1e-5
        and cand_perm_diff < 1e-4
    )
    return {
        "passed": bool(passed),
        "rounds": rounds,
        "id_redraw_max_diff": id_max_diff,
        "id_redraw_mode_flip_rate": mode_flips,
        "id_redraw_cand_legality_flip_rate": cleg_flips,
        "id_redraw_obs_flip_rate": obs_flips,
        "id_redraw_opt_act_flip_rate": opt_flips,
        "encode_once_parity_diff": encode_once_diff,
        "cand_perm_equiv_diff": cand_perm_diff,
    }


def _compact_bank_headline(sc: dict) -> dict:
    ov = sc["overall"]
    g = ov["grounding"]
    p = ov["policy"]
    c = ov["consequences"]
    out = {
        "roots": ov["roots"],
        "obs_status_acc": g["obs_status_acc"],
        "cand_legality_acc": g["cand_legality_acc"],
        "cand_exact_grounding": g["cand_exact_grounding"],
        "root_exact_grounding": g["root_exact_grounding"],
        "partial_unresolved_cand_f1": g["partial_unresolved_cand"]["f1"],
        "partial_unresolved_root_exact": g["partial_unresolved_root_exact"],
        "mode_acc": p["mode_acc"],
        "act_vs_ask_acc": p["act_vs_ask_acc"],
        "act_argmax_in_opt": p["act_argmax_in_opt"],
        "act_set_exact": p["act_set_exact"],
        "act_set_f1": p["act_set_f1"]["f1"],
        "v4_ask_slot_acc": p["v4_ask_slot_acc"],
        "v5_ask_argmax_in_opt": p["v5_ask_argmax_in_opt"],
        "v5_ask_set_exact": p["v5_ask_set_exact"],
        "v5_ask_set_f1": p["v5_ask_set_f1"]["f1"],
        "legal_acc": c["legal_acc"],
        "next_state_acc": c["next_state_acc"],
        "goal_delta_acc": c["goal_delta_acc"],
        "by_mode": {
            m: {
                "roots": d["roots"],
                "cand_legality_acc": d["grounding"]["cand_legality_acc"],
                "act_vs_ask_acc": d["policy"]["act_vs_ask_acc"],
                "act_argmax_in_opt": d["policy"]["act_argmax_in_opt"],
            }
            for m, d in sc.get("by_mode", {}).items()
        },
        "by_domain": {
            ln: {
                "roots": d["roots"],
                "obs_status_acc": d["grounding"]["obs_status_acc"],
                "cand_legality_acc": d["grounding"]["cand_legality_acc"],
                "act_vs_ask_acc": d["policy"]["act_vs_ask_acc"],
                "act_argmax_in_opt": d["policy"]["act_argmax_in_opt"],
            }
            for ln, d in sc.get("by_domain", {}).items()
        },
    }
    if "v5_partial_unresolved_slices" in sc:
        out["v5_partial_unresolved_slices"] = {
            k: {
                "roots": d["roots"],
                "partial_unresolved_root_exact": d["grounding"]["partial_unresolved_root_exact"],
                "act_vs_ask_acc": d["policy"]["act_vs_ask_acc"],
                "act_argmax_in_opt": d["policy"]["act_argmax_in_opt"],
                "v5_ask_argmax_in_opt": d["policy"]["v5_ask_argmax_in_opt"],
            }
            for k, d in sc["v5_partial_unresolved_slices"].items()
        }
    return out


def _smoke_10_steps(
    backbone: str,
    train_items: List[dict],
    *,
    allow_diagnostic: bool = False,
    steps: int = 10,
    d: int = 96,
    d_e: int = 32,
    lr: float = 1e-3,
    seed: int = 0,
    device: str = "cpu",
) -> dict:
    """Run a 10-step CPU smoke optimization strictly on TRAIN items."""
    torch.manual_seed(seed)
    model = hl.BankUnifiedModel(backbone=backbone, d=d, d_e=d_e).to(device)
    n_params = sum(p.numel() for p in model.parameters())
    opt = torch.optim.AdamW(model.parameters(), lr=lr, weight_decay=1e-4)
    gen = torch.Generator().manual_seed(seed + 100)
    b, _ = ba.collate_bank(train_items, generator=gen, device=device, include_targets=True, return_ids=True)

    losses: List[float] = []
    last_parts: Dict[str, float] = {}
    t0 = time.time()
    model.train()
    for _ in range(steps):
        ids = ba.make_bank_ids(b, generator=gen, device=device)
        opt.zero_grad(set_to_none=True)
        out = model(b, ids)
        loss, parts = ba.compute_bank_loss(out, b, allow_diagnostic=allow_diagnostic)
        loss.backward()
        nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        opt.step()
        losses.append(float(loss.item()))
        last_parts = {k: round(float(v), 6) for k, v in parts.items()}

    # Quick evaluate_bank_predictions check on the trained batch to confirm metric pipeline works
    model.eval()
    preds = ba.predict_bank(model, None, train_items, batch_size=len(train_items), device=device, id_seed=seed + 77)
    sc = ba.evaluate_bank_predictions(train_items, preds, allow_diagnostic=allow_diagnostic)

    all_finite = all(math.isfinite(x) for x in losses)
    passed = bool(all_finite and losses[-1] < losses[0])
    return {
        "backbone": backbone,
        "params": n_params,
        "allow_diagnostic": bool(allow_diagnostic),
        "diag_tag": ba.DIAG_TAG if allow_diagnostic else None,
        "steps": steps,
        "n_roots": len(train_items),
        "loss_step1": round(losses[0], 6),
        "loss_step_last": round(losses[-1], 6),
        "loss_min": round(min(losses), 6),
        "loss_delta": round(losses[-1] - losses[0], 6),
        "loss_parts_final": last_parts,
        "all_losses_finite": all_finite,
        "elapsed_s": round(time.time() - t0, 3),
        "smoke_train_headline": _compact_bank_headline(sc),
        "passed": passed,
    }


def run_bank_cpu_smoke_suite(
    backbones: Sequence[str],
    *,
    banks: Sequence[str] = ("v4", "v5"),
    n_roots: int = 32,
    steps: int = 10,
    d: int = 96,
    d_e: int = 32,
    seed: int = 0,
) -> dict:
    """Reusable CPU-only BANK smoke suite (also called by run_hybrid_lineage.py --mode cpu-verify)."""
    assert not torch.cuda.is_initialized(), "CUDA initialized during BANK CPU smoke suite!"
    results: Dict[str, dict] = {}
    all_passed = True

    for bank in banks:
        sub32, load_meta = load_bank_train_subset_fast(bank, n_roots=n_roots, entry="integrated", allow_diagnostic=False, seed=seed)
        bank_res = {"load_meta": load_meta, "train_summary": ba.summarize_bank_items(sub32), "backbones": {}}
        for bb in backbones:
            torch.manual_seed(seed)
            m_check = hl.BankUnifiedModel(backbone=bb, d=d, d_e=d_e)
            inv = verify_bank_invariances(m_check, sub32[:8], device="cpu", rounds=3)
            leak = verify_bank_zero_leakage(m_check, sub32[:8], allow_diagnostic=False, device="cpu")
            smoke = _smoke_10_steps(bb, sub32, allow_diagnostic=False, steps=steps, d=d, d_e=d_e, seed=seed, device="cpu")
            bb_ok = bool(inv["passed"] and leak["passed"] and smoke["passed"])
            all_passed = all_passed and bb_ok
            bank_res["backbones"][bb] = {
                "params": smoke["params"],
                "invariances": inv,
                "zero_leakage": leak,
                "smoke": smoke,
                "passed": bb_ok,
            }
            print(
                f"  [BANK-{bank} {bb:22s}] params={smoke['params']:,} inv={inv['passed']} "
                f"leak={leak['passed']} loss={smoke['loss_step1']:.3f}->{smoke['loss_step_last']:.3f} "
                f"({smoke['elapsed_s']:.2f}s)",
                flush=True,
            )
        results[bank] = bank_res

    # Also verify strictly labeled DIAGNOSTIC_GOLD_SUBSTITUTION forward/loss/backward on v4 slice
    diag_sub, diag_meta = load_bank_train_subset_fast("v4", n_roots=14, entry="integrated", allow_diagnostic=True, seed=seed)
    diag_model = hl.BankUnifiedModel(backbone="e4_coupled_recurrent", d=d, d_e=d_e)
    diag_leak = verify_bank_zero_leakage(diag_model, diag_sub[:4], allow_diagnostic=True, device="cpu")
    diag_smoke = _smoke_10_steps("e4_coupled_recurrent", diag_sub, allow_diagnostic=True, steps=min(5, steps), d=d, d_e=d_e, seed=seed, device="cpu")
    diag_ok = bool(diag_smoke["all_losses_finite"] and diag_leak["all_outputs_finite"] and diag_smoke["loss_step_last"] < diag_smoke["loss_step1"])
    all_passed = all_passed and diag_ok

    assert not torch.cuda.is_initialized(), "CUDA initialized after BANK CPU smoke suite!"
    return {
        "passed": bool(all_passed),
        "cuda_initialized": bool(torch.cuda.is_initialized()),
        "n_roots": n_roots,
        "steps": steps,
        "banks": results,
        "diagnostic_gold_substitution_check": {
            "label": ba.DIAG_TAG,
            "load_meta": diag_meta,
            "leakage_audit": diag_leak,
            "smoke": diag_smoke,
            "passed": diag_ok,
        },
    }


def run_cpu_verify(
    backbones: Sequence[str],
    out_dir: Path,
    *,
    d: int = 96,
    d_e: int = 32,
    seed: int = 0,
) -> dict:
    assert not torch.cuda.is_initialized(), "CUDA must not be initialized in cpu-verify"
    out_dir.mkdir(parents=True, exist_ok=True)
    print(f"=== BANK Unified Benchmarks CPU-ONLY Verification (backbones={list(backbones)}) ===", flush=True)
    suite = run_bank_cpu_smoke_suite(backbones, banks=("v4", "v5"), n_roots=32, steps=10, d=d, d_e=d_e, seed=seed)
    receipt = {
        "schema": "claudia-gf.bank_benchmarks_cpu_verify.v1",
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "device": "cpu",
        "cuda_initialized": bool(torch.cuda.is_initialized()),
        "train_only_verified": True,
        "dev_split_touched": False,
        "forbidden_splits_touched": False,
        "d": d,
        "d_e": d_e,
        "seed": seed,
        **suite,
    }
    rpath = out_dir / "cpu_verify_receipt.json"
    rpath.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(f"\nSaved BANK benchmarks CPU verify receipt -> {rpath} (sha256={tu.sha256_file(rpath)}, passed={receipt['passed']})", flush=True)
    if not receipt["passed"]:
        raise SystemExit(1)
    return receipt


def train_bank_model(
    model: nn.Module,
    fit_items: List[dict],
    val_items: List[dict],
    save_dir: Path,
    *,
    allow_diagnostic: bool = False,
    steps: int = 4000,
    batch_size: int = 32,
    lr: float = 1e-3,
    warmup: int = 250,
    seed: int = 0,
    eval_every: int = 500,
    device: str = "cpu",
    run_label: str = "bank_model",
) -> dict:
    """Train BankUnifiedModel with TRAIN-val checkpoint selection and full telemetry."""
    save_dir = Path(save_dir)
    save_dir.mkdir(parents=True, exist_ok=True)
    torch.manual_seed(seed)
    model = model.to(device)
    opt = torch.optim.AdamW(model.parameters(), lr=lr, weight_decay=1e-4)

    def lr_fn(step: int) -> float:
        if step < warmup:
            return float(step + 1) / float(max(1, warmup))
        prog = (step - warmup) / float(max(1, steps - warmup))
        return 0.1 + 0.9 * 0.5 * (1.0 + math.cos(math.pi * min(1.0, prog)))

    sched = torch.optim.lr_scheduler.LambdaLR(opt, lr_fn)
    sampler = BankFamilyBatchSampler(fit_items, batch_size=batch_size, seed=seed)
    gen = torch.Generator().manual_seed(seed + 1000)

    if device == "cuda":
        torch.cuda.reset_peak_memory_stats()

    t0 = time.time()
    rss_peak = tu.get_process_ram_mb()[1]
    best_score = -1.0
    best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
    history: List[dict] = []
    it_loader = iter(sampler)
    loss_acc = 0.0
    loss_n = 0

    for step in range(1, steps + 1):
        model.train()
        try:
            idxs = next(it_loader)
        except StopIteration:
            it_loader = iter(sampler)
            idxs = next(it_loader)
        sub = [fit_items[i] for i in idxs]
        b, ids = ba.collate_bank(sub, generator=gen, device=device, include_targets=True, return_ids=True)
        opt.zero_grad(set_to_none=True)
        out = model(b, ids)
        loss, _ = ba.compute_bank_loss(out, b, allow_diagnostic=allow_diagnostic)
        loss.backward()
        nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        opt.step()
        sched.step()
        loss_acc += float(loss.item())
        loss_n += 1

        if step % eval_every == 0 or step == steps:
            preds = ba.predict_bank(model, None, val_items, batch_size=min(48, batch_size), device=device, id_seed=seed + 5000)
            sc = ba.evaluate_bank_predictions(val_items, preds, allow_diagnostic=allow_diagnostic)
            ov = sc["overall"]
            score = (
                ov["grounding"]["cand_legality_acc"]
                + ov["policy"]["act_vs_ask_acc"]
                + ov["policy"]["act_argmax_in_opt"]
            ) / 3.0
            if score >= best_score:
                best_score = score
                best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
            rss_peak = max(rss_peak, tu.get_process_ram_mb()[1])
            rec = {
                "step": step,
                "train_loss": round(loss_acc / max(1, loss_n), 4),
                "val_score": round(score, 4),
                "val_cand_leg": round(ov["grounding"]["cand_legality_acc"], 4),
                "val_act_ask": round(ov["policy"]["act_vs_ask_acc"], 4),
                "val_act_opt": round(ov["policy"]["act_argmax_in_opt"], 4),
            }
            history.append(rec)
            loss_acc = 0.0
            loss_n = 0
            print(
                f"  [{run_label}] step={step}/{steps} loss={rec['train_loss']:.4f} "
                f"cleg={rec['val_cand_leg']:.3f} ask={rec['val_act_ask']:.3f} opt={rec['val_act_opt']:.3f}",
                flush=True,
            )

    model.load_state_dict({k: v.to(device) for k, v in best_state.items()})
    ckpt_path = save_dir / "best.pt"
    torch.save(
        {
            "state_dict": best_state,
            "best_val_score": best_score,
            "allow_diagnostic": bool(allow_diagnostic),
            "diag_tag": ba.DIAG_TAG if allow_diagnostic else None,
            "history": history,
        },
        ckpt_path,
    )
    elapsed = time.time() - t0
    return {
        "best_val_score": best_score,
        "history": history,
        "elapsed_s": round(elapsed, 2),
        "peak_vram_mb": tu.get_peak_vram_mb(device),
        "rss_peak_mb": round(max(rss_peak, tu.get_process_ram_mb()[1]), 1),
        "checkpoint_path": str(ckpt_path),
        "checkpoint_sha256": tu.sha256_file(ckpt_path),
    }


def _benchmark_bank_latency(model: nn.Module, items: List[dict], *, batch_size: int = 32, devices: Sequence[str] = ("cpu",)) -> dict:
    sub = items[: min(batch_size * 2, len(items))]
    out = {}
    for dev in devices:
        if dev == "cuda" and not torch.cuda.is_available():
            continue
        m = copy.deepcopy(model).to(dev).eval()
        gen = torch.Generator().manual_seed(99)
        batches = [ba.collate_bank(sub[i : i + batch_size], generator=gen, device=dev, include_targets=False, return_ids=True) for i in range(0, len(sub), batch_size)]
        with torch.no_grad():
            for b, ids in batches:
                m(b, ids)
            if dev == "cuda":
                torch.cuda.synchronize()
            t0 = time.perf_counter()
            iters = 5
            for _ in range(iters):
                for b, ids in batches:
                    m(b, ids)
            if dev == "cuda":
                torch.cuda.synchronize()
            elapsed = time.perf_counter() - t0
        ms_per_root = (elapsed * 1000.0) / max(1, iters * len(sub))
        out[dev] = {"ms_per_root": round(ms_per_root, 3), "roots": len(sub)}
    return out


def run_train(
    banks: Sequence[str],
    backbones: Sequence[str],
    out_dir: Path,
    *,
    entry: str = "integrated",
    allow_diagnostic: bool = False,
    d: int = 96,
    d_e: int = 32,
    batch_size: int = 32,
    subset_steps: int = 350,
    growth_sizes: Sequence[int] = (512, 2048),
    growth_steps: int = 1200,
    train_steps: int = 4000,
    lr: float = 1e-3,
    seed: int = 0,
    device_req: str = "auto",
    log_ledgers: bool = False,
) -> dict:
    device, gpu_info = tu.select_device(device_req)
    out_dir.mkdir(parents=True, exist_ok=True)
    if entry == "belief_state_to_request_policy" and not allow_diagnostic:
        raise PermissionError("BELIEF_STATE_TO_REQUEST_POLICY_IS_DIAGNOSTIC_ONLY")

    diag_tag = ba.DIAG_TAG if allow_diagnostic else None
    summary = {
        "schema": "claudia-gf.bank_benchmarks_run.v1",
        "started_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "device": device,
        "gpu_telemetry_start": gpu_info,
        "entry": entry,
        "allow_diagnostic": bool(allow_diagnostic),
        "diag_tag": diag_tag,
        "d": d,
        "d_e": d_e,
        "batch_size": batch_size,
        "growth_sizes": list(growth_sizes),
        "runs": {},
    }

    for bank in banks:
        train_items = _load_bank_split(bank, "TRAIN", entry=entry, allow_diagnostic=allow_diagnostic)
        dev_items = _load_bank_split(bank, "DEV", entry=entry, allow_diagnostic=allow_diagnostic)
        fit_items, val_items = ba.split_bank_train_val(train_items, val_frac=0.1, seed=seed)
        growth = ba.get_bank_growth_splits(fit_items, sizes=(128, *growth_sizes), seed=seed)
        sub_128 = growth["128"]

        bank_runs = {}
        for bb in backbones:
            tag = f"{bank}_{bb}" + ("_DIAG" if allow_diagnostic else "")
            print(f"\n=== Training BANK-{bank} {bb} (allow_diagnostic={allow_diagnostic}, dev={device}) ===", flush=True)
            m_sub = hl.BankUnifiedModel(backbone=bb, d=d, d_e=d_e)
            sub_stats = train_bank_model(
                m_sub, sub_128, sub_128, out_dir / tag / "sub128",
                allow_diagnostic=allow_diagnostic, steps=subset_steps, batch_size=min(32, batch_size),
                lr=lr, warmup=min(50, max(10, subset_steps // 6)), seed=seed, eval_every=subset_steps,
                device=device, run_label=f"{tag}_sub128",
            )
            sub_sc = ba.evaluate_bank_predictions(sub_128, ba.predict_bank(m_sub, None, sub_128, batch_size=min(48, batch_size), device=device), allow_diagnostic=allow_diagnostic)

            growth_curve = {}
            for gsz in growth_sizes:
                g_items = growth[str(gsz)]
                m_g = hl.BankUnifiedModel(backbone=bb, d=d, d_e=d_e)
                g_st = train_bank_model(
                    m_g, g_items, val_items, out_dir / tag / f"growth_{gsz}",
                    allow_diagnostic=allow_diagnostic, steps=growth_steps, batch_size=batch_size,
                    lr=lr, warmup=min(150, growth_steps // 6), seed=seed, eval_every=max(200, growth_steps // 2),
                    device=device, run_label=f"{tag}_n{gsz}",
                )
                g_sc = ba.evaluate_bank_predictions(val_items, ba.predict_bank(m_g, None, val_items, batch_size=min(48, batch_size), device=device), allow_diagnostic=allow_diagnostic)
                growth_curve[str(gsz)] = {"roots": len(g_items), "train_stats": g_st, "train_val_headline": _compact_bank_headline(g_sc)}

            torch.manual_seed(seed)
            m_full = hl.BankUnifiedModel(backbone=bb, d=d, d_e=d_e)
            inv_pre = verify_bank_invariances(m_full, val_items, device="cpu")
            full_stats = train_bank_model(
                m_full, fit_items, val_items, out_dir / tag / "full",
                allow_diagnostic=allow_diagnostic, steps=train_steps, batch_size=batch_size,
                lr=lr, warmup=250, seed=seed, eval_every=500, device=device, run_label=tag,
            )
            inv_post = verify_bank_invariances(m_full.cpu(), val_items, device="cpu")
            m_full = m_full.to(device)

            val_sc = ba.evaluate_bank_predictions(val_items, ba.predict_bank(m_full, None, val_items, batch_size=min(48, batch_size), device=device), allow_diagnostic=allow_diagnostic)
            dev_sc = ba.evaluate_bank_predictions(dev_items, ba.predict_bank(m_full, None, dev_items, batch_size=min(48, batch_size), device=device), allow_diagnostic=allow_diagnostic)
            lat = _benchmark_bank_latency(m_full, dev_items, batch_size=batch_size, devices=("cpu", "cuda") if device == "cuda" else ("cpu",))

            res_payload = {
                "bank": bank,
                "backbone": bb,
                "entry": entry,
                "allow_diagnostic": bool(allow_diagnostic),
                "diag_tag": diag_tag,
                "params": sum(p.numel() for p in m_full.parameters()),
                "invariances_pre": inv_pre,
                "invariances_post": inv_post,
                "sub128": {"train_stats": sub_stats, "headline": _compact_bank_headline(sub_sc)},
                "growth_curve": growth_curve,
                "full_train_stats": full_stats,
                "latency": lat,
                "eval_train_val": val_sc,
                "eval_dev": dev_sc,
                "headline_dev": _compact_bank_headline(dev_sc),
            }
            rpath = out_dir / f"{tag}_results.json"
            rpath.write_text(json.dumps(res_payload, indent=2) + "\n", encoding="utf-8")
            bank_runs[bb] = {
                "params": res_payload["params"],
                "checkpoint_path": full_stats["checkpoint_path"],
                "checkpoint_sha256": full_stats["checkpoint_sha256"],
                "results_path": str(rpath),
                "results_sha256": tu.sha256_file(rpath),
                "headline_dev": res_payload["headline_dev"],
                "train_elapsed_s": full_stats["elapsed_s"],
                "train_peak_vram_mb": full_stats["peak_vram_mb"],
            }
        summary["runs"][bank] = bank_runs
        del train_items, dev_items, fit_items, val_items, growth
        gc.collect()

    summary["completed_utc"] = dt.datetime.now(dt.timezone.utc).isoformat()
    spath = out_dir / ("bank_benchmarks_diag_summary.json" if allow_diagnostic else "bank_benchmarks_summary.json")
    spath.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")

    if log_ledgers:
        tu.append_jsonl(GF_ROOT / "EXPOSURE-LEDGER.jsonl", {
            "timestamp_utc": summary["completed_utc"],
            "stage": "Expedition_D_E_Bank",
            "event_type": "BANK_BENCHMARKS_DEV_EVAL" if not allow_diagnostic else "BANK_BENCHMARKS_DIAGNOSTIC_GOLD_SUBSTITUTION",
            "diag_tag": diag_tag,
            "banks": list(banks),
            "splits": ["TRAIN", "DEV"],
            "forbidden_splits_touched": False,
            "summary_path": str(spath),
            "summary_sha256": tu.sha256_file(spath),
        })
        tu.append_jsonl(GF_ROOT / "RESOURCE-LEDGER.jsonl", {
            "timestamp_utc": summary["completed_utc"],
            "stage": "Expedition_D_E_Bank",
            "device": device,
            "gpu_telemetry_start": gpu_info,
            "summary_path": str(spath),
        })
    return summary


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", default="cpu-verify", choices=["cpu-verify", "train"])
    ap.add_argument("--bank", default="both", choices=["v4", "v5", "both"])
    ap.add_argument("--entry", default="integrated")
    ap.add_argument("--allow_diagnostic", action="store_true")
    ap.add_argument("--backbones", default="verify-default")
    ap.add_argument("--out", default=str(RUNS_DIR))
    ap.add_argument("--d", type=int, default=96)
    ap.add_argument("--d_e", type=int, default=32)
    ap.add_argument("--batch_size", type=int, default=32)
    ap.add_argument("--subset_steps", type=int, default=350)
    ap.add_argument("--growth_sizes", default="512,2048")
    ap.add_argument("--growth_steps", type=int, default=1200)
    ap.add_argument("--train_steps", type=int, default=4000)
    ap.add_argument("--lr", type=float, default=1e-3)
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--device", default="auto", choices=["auto", "cuda", "cpu"])
    ap.add_argument("--log_ledgers", action="store_true")
    args = ap.parse_args()

    backbones = _select_backbones(args.backbones)
    out_dir = Path(args.out)

    if args.mode == "cpu-verify":
        if args.device != "cpu":
            print("[cpu-verify] Enforcing CPU-only execution (CUDA_VISIBLE_DEVICES=-1).", flush=True)
        run_cpu_verify(backbones=backbones, out_dir=out_dir, d=args.d, d_e=args.d_e, seed=args.seed)
    else:
        banks = ("v4", "v5") if args.bank == "both" else (args.bank,)
        gsizes = [int(x.strip()) for x in args.growth_sizes.split(",") if x.strip()]
        run_train(
            banks=banks,
            backbones=backbones,
            out_dir=out_dir,
            entry=args.entry,
            allow_diagnostic=args.allow_diagnostic,
            d=args.d,
            d_e=args.d_e,
            batch_size=args.batch_size,
            subset_steps=args.subset_steps,
            growth_sizes=gsizes,
            growth_steps=args.growth_steps,
            train_steps=args.train_steps,
            lr=args.lr,
            seed=args.seed,
            device_req=args.device,
            log_ledgers=args.log_ledgers,
        )


if __name__ == "__main__":
    main()
