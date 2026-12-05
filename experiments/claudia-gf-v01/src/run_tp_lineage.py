"""CLI runner for the CLAUDIA-GF Tensor-Product Role-Binding (TP) Lineage.

Modes:
  --mode cpu-verify : CPU-only unit, invariance, target-leakage, parameter-matching,
                      and 10-step n=32 forward/backward smoke verification across
                      TPv0, TPv0Wide, TPv1, and TPv2.
  --mode train      : Serialized GPU/CPU training & evaluation pipeline:
                      1) n=128 small-subset overfit gate (>= 0.99 target check)
                      2) TRAIN growth curve (n=512, n=2048 -> TRAIN_val)
                      3) Full TRAIN fit -> family-disjoint TRAIN_val monitoring
                      4) Single frozen evaluation on DEV_IN, DEV_EXTRAP_DEPTH, DEV_EXTRAP_SIZE
                      5) R=1..8 depth sweep on TPv2
                      Writes artifacts under D:\\codex-runs\\claudia-gf-v01\\runs\\tp_lineage\\.

Usage:
  python -B C:\\code land\\clean-rust\\experiments\\claudia-gf-v01\\src\\run_tp_lineage.py --mode cpu-verify
"""
from __future__ import annotations

import argparse
import copy
import datetime as dt
import json
import math
import sys
import time
from pathlib import Path
from typing import Dict, List, Optional

sys.dont_write_bytecode = True

SRC_DIR = Path(__file__).resolve().parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

import numpy as np  # noqa: E402
import torch  # noqa: E402

from curriculum import gf_abi as abi  # noqa: E402
from curriculum import gf_curriculum as curr  # noqa: E402
from models.tp_lineage import TP_LINEAGE_MODELS, build_tp_model  # noqa: E402
import train_utils as tu  # noqa: E402

GF_ROOT = Path(r"C:\code land\clean-rust\experiments\claudia-gf-v01")
RUNS_DIR = Path(r"D:\codex-runs\claudia-gf-v01\runs\tp_lineage")

MODEL_SPECS = {
    "tp_v0": {"cfg": {"d": 128, "heads": 8, "hidden": 256, "gate_hop": True}, "lr": 1e-3},
    "tp_v0_wide": {"cfg": {"d": 208, "heads": 12, "hidden": 416, "gate_hop": True}, "lr": 1e-3},
    "tp_v1": {"cfg": {"d": 128, "heads": 8, "hidden": 256}, "lr": 1e-3},
    "tp_v2": {"cfg": {"d": 128, "heads": 8, "hidden": 256, "train_rounds": (4, 6), "eval_rounds": 6}, "lr": 1e-3},
    "tp_v3": {"cfg": {"d": 128, "heads": 4, "hidden": 256, "role_dim": 32, "sel_temp": 0.30, "train_rounds": (4, 6), "eval_rounds": 6}, "lr": 1e-3},
}


class _RoundsWrapper(torch.nn.Module):
    """Lightweight wrapper fixing `rounds=R` during evaluation via tu.evaluate_disaggregated."""

    def __init__(self, model: torch.nn.Module, rounds: int):
        super().__init__()
        self.model = model
        self.rounds = int(rounds)

    def forward(self, b: dict, ids: torch.Tensor, rounds: Optional[int] = None) -> dict:
        return self.model(b, ids, rounds=self.rounds if rounds is None else rounds)


def _check_zero_target_leakage(model: torch.nn.Module, items: List[dict], device: str = "cpu") -> dict:
    """Verify public-input-only forward has zero dependency on target tensors (even under adversarial mutation)."""
    model.eval()
    sub = items[:min(len(items), 16)]
    mut = copy.deepcopy(sub)
    for it in mut:
        it["y_clause"] = np.where(it["y_clause"] >= 0, (it["y_clause"] + 1) % 4, -1).astype(np.int8)
        it["y_perm"] = (1 - it["y_perm"]).astype(np.int8)
        it["y_c_conflict"] = (1 - it["y_c_conflict"]).astype(np.int8)
        it["y_q"] = ((it["y_q"] + 1) % 3).astype(np.int8)
        it["y_q_conflict"] = (1 - it["y_q_conflict"]).astype(np.int8)

    b_orig = abi.collate(sub, device=device, include_targets=False)
    b_mut = abi.collate(mut, device=device, include_targets=False)
    for k in b_orig:
        assert torch.equal(b_orig[k], b_mut[k]), f"Public input tensor mismatch on key {k}"

    ids = abi.make_ids(b_orig, torch.Generator().manual_seed(31415), device=device)
    with torch.no_grad():
        o1 = model(b_orig, ids)
        o2 = model(b_mut, ids)

    max_diff = max(float((o1[k] - o2[k]).abs().max().item()) for k in ("clause", "perm", "fq", "q_conflict", "c_conflict"))
    target_keys_in_batch = [k for k in b_orig if k.startswith("y_")]
    return {
        "zero_target_keys_in_collate": len(target_keys_in_batch) == 0,
        "mutated_target_max_diff": max_diff,
        "passed": len(target_keys_in_batch) == 0 and max_diff == 0.0,
    }


def _check_extra_invariances(model: torch.nn.Module, val_items: List[dict], device: str = "cpu") -> dict:
    """Run tu.verify_invariances on default sample plus targeted B1-conflicting and B3-gated items."""
    res_main = tu.verify_invariances(model, val_items, device=device)
    b3_gated = [it for it in val_items if it["module"] == "B3_DEPTH" and (it["tok"][:, 0] == abi.KIND_INDEX["GATE"]).any()]
    res_b3 = tu.verify_invariances(model, b3_gated[:4] if b3_gated else val_items[:4], device=device)
    b1_items = [it for it in val_items if it["module"] == "B1_COMPLETENESS"]
    res_b1 = tu.verify_invariances(model, b1_items[:4] if b1_items else val_items[:4], device=device)
    return {
        "main": res_main,
        "b3_gated": res_b3,
        "b1_conflicting": res_b1,
        "all_passed": bool(res_main["passed"] and res_b3["passed"] and res_b1["passed"]),
    }


def _cpu_smoke_10_steps(
    model: torch.nn.Module,
    sub_32: List[dict],
    steps: int = 10,
    batch_size: int = 16,
    lr: float = 1e-3,
    seed: int = 42,
) -> dict:
    """Run 10 CPU forward/backward optimization steps on n=32 roots; verify zero NaNs & finite gradients."""
    torch.manual_seed(seed)
    model = model.to("cpu")
    sampler = tu.FamilyBatchSampler(sub_32, batch_size=batch_size, seed=seed)
    opt = torch.optim.AdamW(model.parameters(), lr=lr, weight_decay=0.01)
    gen = torch.Generator().manual_seed(seed + 7)

    named_params = [(n, p) for n, p in model.named_parameters() if p.requires_grad]
    nonzero_seen = {n: False for n, _ in named_params}
    nonfinite_grad_params = set()
    losses = []
    grad_norms = []

    t0 = time.perf_counter()
    for step in range(1, steps + 1):
        model.train()
        idx = sampler.draw_batch_indices()
        batch = abi.collate([sub_32[k] for k in idx], device="cpu", include_targets=True)
        ids = abi.make_ids(batch, gen, device="cpu")

        out = model(batch, ids)
        for k, v in out.items():
            if not torch.isfinite(v).all():
                raise RuntimeError(f"Non-finite output '{k}' at smoke step {step}")

        loss, _ = abi.gf_loss_fn(out, batch)
        if not torch.isfinite(loss):
            raise RuntimeError(f"Non-finite loss at smoke step {step}: {loss.item()}")

        opt.zero_grad(set_to_none=True)
        loss.backward()

        for n, p in named_params:
            if p.grad is not None:
                if not torch.isfinite(p.grad).all():
                    nonfinite_grad_params.add(n)
                elif p.grad.abs().max().item() > 0.0:
                    nonzero_seen[n] = True

        gn = float(torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0).item())
        if not math.isfinite(gn):
            raise RuntimeError(f"Non-finite grad norm at smoke step {step}: {gn}")
        opt.step()

        losses.append(float(loss.item()))
        grad_norms.append(gn)

    elapsed_s = time.perf_counter() - t0
    dead_params = [n for n, seen in nonzero_seen.items() if not seen]
    loss_dropped = (sum(losses[-3:]) / 3.0) < losses[0]
    passed = (
        len(nonfinite_grad_params) == 0
        and len(dead_params) == 0
        and all(math.isfinite(x) for x in losses)
        and all(math.isfinite(x) for x in grad_norms)
    )
    return {
        "passed": passed,
        "steps": steps,
        "n_roots": len(sub_32),
        "batch_size": batch_size,
        "elapsed_s": round(elapsed_s, 3),
        "loss_step1": round(losses[0], 5),
        "loss_step10": round(losses[-1], 5),
        "loss_min": round(min(losses), 5),
        "loss_dropped": bool(loss_dropped),
        "losses": [round(x, 5) for x in losses],
        "grad_norms": [round(x, 4) for x in grad_norms],
        "total_param_tensors": len(named_params),
        "nonzero_grad_param_tensors": sum(1 for v in nonzero_seen.values() if v),
        "dead_param_tensors": dead_params,
        "nonfinite_grad_tensors": sorted(nonfinite_grad_params),
    }


def run_cpu_verify(
    model_names: List[str],
    cache_dir: Path = curr.CACHE_DIR,
    out_dir: Path = RUNS_DIR,
    seed: int = 0,
) -> dict:
    """Execute strict CPU-only verification across all selected TP lineage architectures."""
    out_dir.mkdir(parents=True, exist_ok=True)
    t_start = dt.datetime.now(dt.timezone.utc).isoformat()
    print(f"[{t_start}] Starting CPU-ONLY verification (no CUDA calls) for models={model_names}", flush=True)

    train_items = curr.load_split("TRAIN", cache_dir)
    fit_items, val_items = tu.split_train_families(train_items, val_frac=0.1)
    sub_32 = tu.select_subset(fit_items, n_roots=32)
    print(f"Loaded TRAIN={len(train_items)} -> fit={len(fit_items)} val={len(val_items)} sub32={len(sub_32)}", flush=True)

    report = {
        "schema": "claudia_gf.tp_lineage.cpu_verify.v1",
        "started_utc": t_start,
        "device": "cpu",
        "cache_dir": str(cache_dir),
        "models": {},
    }

    param_counts = {}
    all_ok = True

    for name in model_names:
        spec = MODEL_SPECS[name]
        cfg = dict(spec["cfg"])
        torch.manual_seed(seed)
        model = build_tp_model(name, **cfg).to("cpu")
        n_params = abi.count_params(model)
        param_counts[name] = n_params

        leak_res = _check_zero_target_leakage(model, sub_32, device="cpu")
        inv_res = _check_extra_invariances(model, val_items, device="cpu")

        extra_rounds_inv = {}
        if name in ("tp_v2", "tp_v3"):
            for r_chk in (1, 8):
                extra_rounds_inv[f"R={r_chk}"] = tu.verify_invariances(_RoundsWrapper(model, r_chk), val_items, device="cpu")
                if not extra_rounds_inv[f"R={r_chk}"]["passed"]:
                    all_ok = False

        smoke_res = _cpu_smoke_10_steps(model, sub_32, steps=10, batch_size=16, lr=spec["lr"], seed=seed + 101)

        model_ok = bool(leak_res["passed"] and inv_res["all_passed"] and smoke_res["passed"])
        if not model_ok:
            all_ok = False

        m_main = inv_res["main"]
        print(
            f"  [{name:10s}] params={n_params:9,d} | leak_diff={leak_res['mutated_target_max_diff']:.1e} "
            f"| inv={'PASS' if inv_res['all_passed'] else 'FAIL'} "
            f"(cand={m_main['cand_perm_max_diff']:.1e}, tok={m_main['tok_perm_max_diff']:.1e}, "
            f"pad={m_main['padding_batch_max_diff']:.1e}, ent={m_main['entity_relabelling_max_diff']:.1e}, "
            f"id_flip_cl={m_main['id_redraw_clause_flip_rate']:.4f}, id_flip_fq={m_main['id_redraw_fq_flip_rate']:.4f}) "
            f"| smoke10={'PASS' if smoke_res['passed'] else 'FAIL'} "
            f"loss {smoke_res['loss_step1']:.4f}->{smoke_res['loss_step10']:.4f} "
            f"grads={smoke_res['nonzero_grad_param_tensors']}/{smoke_res['total_param_tensors']} "
            f"t={smoke_res['elapsed_s']:.2f}s",
            flush=True,
        )
        if extra_rounds_inv:
            for rk, rv in extra_rounds_inv.items():
                print(
                    f"    [{name} {rk}] inv={'PASS' if rv['passed'] else 'FAIL'} "
                    f"(ent={rv['entity_relabelling_max_diff']:.1e}, tok={rv['tok_perm_max_diff']:.1e}, "
                    f"id_flip_cl={rv['id_redraw_clause_flip_rate']:.4f}, id_flip_fq={rv['id_redraw_fq_flip_rate']:.4f})",
                    flush=True,
                )

        report["models"][name] = {
            "cfg": cfg,
            "params": n_params,
            "target_leakage": leak_res,
            "invariances": inv_res,
            "extra_rounds_invariances": extra_rounds_inv,
            "smoke_10_steps": smoke_res,
            "passed": model_ok,
        }

    # Capacity-control check: TPv0Wide within 10% of TPv2
    if "tp_v0_wide" in param_counts and "tp_v2" in param_counts:
        p_w, p_2 = param_counts["tp_v0_wide"], param_counts["tp_v2"]
        rel_diff = (p_w - p_2) / max(p_2, 1)
        cap_ok = abs(rel_diff) <= 0.10
        if not cap_ok:
            all_ok = False
        report["capacity_control_check"] = {
            "tp_v0_wide_params": p_w,
            "tp_v2_params": p_2,
            "relative_diff": round(rel_diff, 5),
            "within_10pct": cap_ok,
        }
        print(f"  [Capacity Control] TPv0Wide={p_w:,} vs TPv2={p_2:,} (rel_diff={rel_diff:+.3%}, within_10pct={cap_ok})", flush=True)

    report["overall_passed"] = all_ok
    report["completed_utc"] = dt.datetime.now(dt.timezone.utc).isoformat()

    out_path = out_dir / "cpu_verify_receipt.json"
    out_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"Saved CPU verification receipt -> {out_path} (overall_passed={all_ok})", flush=True)
    if not all_ok:
        raise SystemExit(1)
    return report


def _eval_all_splits(model: torch.nn.Module, splits: dict, device: str, batch_size: int) -> dict:
    out = {}
    for sp, items in splits.items():
        t0 = time.time()
        sc = tu.evaluate_disaggregated(model, items, device=device, batch_size=batch_size)
        sc["eval_seconds"] = round(time.time() - t0, 3)
        out[sp] = sc
    return out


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
            "c_conflict_acc": ov["c_conflict_acc"],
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


def _run_depth_sweep_r1_to_8(model: torch.nn.Module, dev_splits: dict, device: str, batch_size: int) -> dict:
    """Evaluate TPv2 across R = 1..8 recurrence rounds on DEV splits."""
    sweep = {}
    for r in range(1, 9):
        wrapper = _RoundsWrapper(model, r).to(device)
        r_res = {}
        for sp, items in dev_splits.items():
            sc = tu.evaluate_disaggregated(wrapper, items, device=device, batch_size=min(48, batch_size))
            entry = {
                "fq_acc": sc["overall"]["fq_acc"],
                "clause_acc": sc["overall"]["clause_acc"],
                "cand_exact": sc["overall"]["cand_exact"],
                "root_exact_all": sc["overall"]["root_exact_all"],
            }
            if "b3_depth" in sc:
                entry["b3_fq_target_depths"] = {k: v["acc"] for k, v in sc["b3_depth"]["fq_target_by_depth"].items()}
                entry["b3_cand_depths"] = {k: v["acc"] for k, v in sc["b3_depth"]["cand_exact_by_depth"].items()}
            r_res[sp] = entry
        sweep[f"R={r}"] = r_res
        d_in = r_res.get("DEV_IN", {})
        d_dep = r_res.get("DEV_EXTRAP_DEPTH", {})
        print(
            f"    [TPv2 R={r}] DEV_IN fq={d_in.get('fq_acc', 0):.4f} b3={d_in.get('b3_fq_target_depths')} "
            f"| DEV_DEPTH fq={d_dep.get('fq_acc', 0):.4f} b3={d_dep.get('b3_fq_target_depths')}",
            flush=True,
        )
    return sweep


def run_train(
    model_names: List[str],
    out_dir: Path = RUNS_DIR,
    cache_dir: Path = curr.CACHE_DIR,
    batch_size: int = 32,
    subset_steps: int = 350,
    growth_sizes: List[int] = (512, 2048),
    growth_steps: int = 1500,
    train_steps: int = 4000,
    seed: int = 0,
    device_req: str = "auto",
    log_ledgers: bool = False,
) -> dict:
    """Serialized training & evaluation pipeline for Wave 3B."""
    assert batch_size <= 64, f"Preflight requires batch_size <= 64, got {batch_size}"
    out_dir.mkdir(parents=True, exist_ok=True)
    device, gpu_info = tu.select_device(device_req)
    t_start = dt.datetime.now(dt.timezone.utc).isoformat()
    print(f"[{t_start}] TP Lineage training starting: device={device} batch_size={batch_size} models={model_names}", flush=True)
    print(f"GPU telemetry: {json.dumps(gpu_info)}", flush=True)

    train_items = curr.load_split("TRAIN", cache_dir)
    dev_in = curr.load_split("DEV_IN", cache_dir)
    dev_depth = curr.load_split("DEV_EXTRAP_DEPTH", cache_dir)
    dev_size = curr.load_split("DEV_EXTRAP_SIZE", cache_dir)

    fit_items, val_items = tu.split_train_families(train_items, val_frac=0.1)
    sub_128 = tu.select_subset(fit_items, n_roots=128)
    eval_splits = {
        "TRAIN_val": val_items,
        "DEV_IN": dev_in,
        "DEV_EXTRAP_DEPTH": dev_depth,
        "DEV_EXTRAP_SIZE": dev_size,
    }
    dev_only_splits = {
        "DEV_IN": dev_in,
        "DEV_EXTRAP_DEPTH": dev_depth,
        "DEV_EXTRAP_SIZE": dev_size,
    }

    summary = {
        "schema": "claudia_gf.tp_lineage.train.v1",
        "started_utc": t_start,
        "device": device,
        "gpu_telemetry_start": gpu_info,
        "batch_size": batch_size,
        "subset_steps": subset_steps,
        "growth_sizes": list(growth_sizes),
        "growth_steps": growth_steps,
        "train_steps": train_steps,
        "seed": seed,
        "runs": {},
    }

    for name in model_names:
        spec = MODEL_SPECS[name]
        cfg = dict(spec["cfg"])
        lr = spec["lr"]
        run_sub_dir = out_dir / name
        run_sub_dir.mkdir(parents=True, exist_ok=True)
        print(f"\n=== Training {name} (cfg={cfg}) ===", flush=True)

        # 1) Mandatory n=128 small-subset overfit gate
        torch.manual_seed(seed)
        m_sub = build_tp_model(name, **cfg)
        n_params = abi.count_params(m_sub)
        sub_stats = tu.train_model(
            m_sub,
            sub_128,
            sub_128,
            run_sub_dir / "sub128",
            steps=subset_steps,
            batch_size=min(32, batch_size),
            lr=2e-3,
            warmup=30,
            seed=seed,
            eval_every=subset_steps,
            device=device,
            run_label=f"{name}_sub128",
        )
        sub_eval = tu.evaluate_disaggregated(m_sub, sub_128, device=device, batch_size=min(32, batch_size))
        sub_ov = sub_eval["overall"]
        gate_099_ok = bool(sub_ov["fq_acc"] >= 0.99 and sub_ov["clause_acc"] >= 0.99)
        print(
            f"  [{name} n=128] params={n_params:,} fq={sub_ov['fq_acc']:.4f} "
            f"clause={sub_ov['clause_acc']:.4f} cand={sub_ov['cand_exact']:.4f} gate>=0.99={gate_099_ok}",
            flush=True,
        )

        # 2) TRAIN growth curve (strictly fit_items subsets -> TRAIN_val, zero DEV contact)
        growth_curve = {}
        for g_n in growth_sizes:
            if g_n <= 0 or g_n >= len(fit_items):
                continue
            g_sub = tu.select_subset(fit_items, n_roots=g_n)
            torch.manual_seed(seed + g_n)
            m_g = build_tp_model(name, **cfg)
            g_stats = tu.train_model(
                m_g,
                g_sub,
                val_items,
                run_sub_dir / f"growth_{g_n}",
                steps=growth_steps,
                batch_size=batch_size,
                lr=lr,
                warmup=min(150, growth_steps // 10),
                seed=seed,
                eval_every=growth_steps,
                device=device,
                run_label=f"{name}_g{g_n}",
            )
            g_val = tu.evaluate_disaggregated(m_g, val_items, device=device, batch_size=min(48, batch_size))
            growth_curve[str(g_n)] = {
                "n_fit": len(g_sub),
                "train_stats": g_stats,
                "train_val_overall": g_val["overall"],
            }
            print(
                f"  [{name} growth n={len(g_sub)}] TRAIN_val fq={g_val['overall']['fq_acc']:.4f} "
                f"clause={g_val['overall']['clause_acc']:.4f} cand={g_val['overall']['cand_exact']:.4f}",
                flush=True,
            )

        # 3) Full TRAIN -> TRAIN_val prospective run
        torch.manual_seed(seed)
        m_full = build_tp_model(name, **cfg)
        inv_pre = tu.verify_invariances(m_full.to(device), val_items, device=device)
        train_stats = tu.train_model(
            m_full,
            fit_items,
            val_items,
            run_sub_dir,
            steps=train_steps,
            batch_size=batch_size,
            lr=lr,
            warmup=250,
            seed=seed,
            eval_every=500,
            device=device,
            run_label=name,
        )
        inv_post = tu.verify_invariances(m_full, val_items, device=device)

        # 4) Single frozen DEV evaluation + latency benchmarks + TPv2 R=1..8 sweep
        evals = _eval_all_splits(m_full, eval_splits, device=device, batch_size=min(48, batch_size))
        lat_in = tu.benchmark_latency(m_full, dev_in, devices=("cpu", "cuda"), batch_size=batch_size)
        lat_size = tu.benchmark_latency(m_full, dev_size, devices=("cpu", "cuda"), batch_size=batch_size)

        depth_sweep = None
        if name in ("tp_v2", "tp_v3"):
            print(f"  Running {name} R=1..8 depth sweep...", flush=True)
            depth_sweep = _run_depth_sweep_r1_to_8(m_full, dev_only_splits, device=device, batch_size=batch_size)

        headline = _compact_headline(evals)
        res_payload = {
            "arch": name,
            "cfg": cfg,
            "params": n_params,
            "lr": lr,
            "invariances_pre": inv_pre,
            "invariances_post": inv_post,
            "sub128_fit": {
                "steps": subset_steps,
                "gate_099_passed": gate_099_ok,
                "train_stats": sub_stats,
                "sub128_overall": sub_ov,
            },
            "growth_curve": growth_curve,
            "full_train_stats": train_stats,
            "latency_dev_in": lat_in,
            "latency_dev_extrap_size": lat_size,
            "evals": evals,
            "headline": headline,
            "depth_sweep_r1_to_8": depth_sweep,
        }
        res_path = out_dir / f"{name}_results.json"
        res_path.write_text(json.dumps(res_payload, indent=2) + "\n", encoding="utf-8")

        summary["runs"][name] = {
            "cfg": cfg,
            "params": n_params,
            "invariances_post": inv_post,
            "sub128_overall": sub_ov,
            "sub128_gate_099_passed": gate_099_ok,
            "growth_curve_val_overall": {k: v["train_val_overall"] for k, v in growth_curve.items()},
            "train_elapsed_s": train_stats["elapsed_s"],
            "train_peak_vram_mb": train_stats["peak_vram_mb"],
            "train_rss_peak_mb": train_stats["rss_peak_mb"],
            "checkpoint_path": train_stats["checkpoint_path"],
            "checkpoint_sha256": train_stats["checkpoint_sha256"],
            "latency_dev_in": lat_in,
            "latency_dev_extrap_size": lat_size,
            "headline": headline,
            "depth_sweep_r1_to_8": depth_sweep,
            "results_path": str(res_path),
            "results_sha256": tu.sha256_file(res_path),
        }
        for sp, h in headline.items():
            print(f"  [{name}] {sp:17s} fq={h['fq_acc']:.4f} clause={h['clause_acc']:.4f} cand={h['cand_exact']:.4f} root_all={h['root_exact_all']:.4f}", flush=True)

    sum_path = out_dir / "tp_lineage_summary.json"
    if sum_path.exists():
        try:
            prev_sum = json.loads(sum_path.read_text(encoding="utf-8"))
            merged_runs = dict(prev_sum.get("runs", {}))
            merged_runs.update(summary["runs"])
            summary["runs"] = merged_runs
        except Exception:
            pass
    summary["completed_utc"] = dt.datetime.now(dt.timezone.utc).isoformat()
    sum_path.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(f"\nSaved TP lineage summary -> {sum_path} (sha256={tu.sha256_file(sum_path)})", flush=True)

    if log_ledgers:
        tu.append_jsonl(
            GF_ROOT / "EXPOSURE-LEDGER.jsonl",
            {
                "timestamp_utc": summary["completed_utc"],
                "stage": "Stage_2_Wave3B",
                "event_type": "TP_LINEAGE_DEV_EVALUATION",
                "curriculum": "gf_curriculum_v01",
                "splits_evaluated": list(dev_only_splits.keys()),
                "models": {
                    n: {
                        "params": summary["runs"][n]["params"],
                        "checkpoint_sha256": summary["runs"][n]["checkpoint_sha256"],
                        "pred_sha256": {
                            sp: json.loads(Path(summary["runs"][n]["results_path"]).read_text(encoding="utf-8"))["evals"][sp]["pred_sha256"]
                            for sp in dev_only_splits
                        },
                    }
                    for n in model_names
                },
                "summary_path": str(sum_path),
                "summary_sha256": tu.sha256_file(sum_path),
            },
        )
        tu.append_jsonl(
            GF_ROOT / "RESOURCE-LEDGER.jsonl",
            {
                "timestamp_utc": summary["completed_utc"],
                "stage": "Stage_2_Wave3B",
                "task": "tp_lineage_train",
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
            },
        )

    return summary


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", default="cpu-verify", choices=["cpu-verify", "train"])
    ap.add_argument("--models", default=",".join(TP_LINEAGE_MODELS.keys()))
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

    model_names = [m.strip() for m in args.models.split(",") if m.strip()]
    for m in model_names:
        if m not in MODEL_SPECS:
            raise KeyError(f"Unknown model {m}; expected one of {list(MODEL_SPECS)}")

    if args.mode == "cpu-verify":
        run_cpu_verify(
            model_names=model_names,
            cache_dir=Path(args.cache),
            out_dir=Path(args.out),
            seed=args.seed,
        )
    else:
        gsizes = [int(x.strip()) for x in args.growth_sizes.split(",") if x.strip()]
        run_train(
            model_names=model_names,
            out_dir=Path(args.out),
            cache_dir=Path(args.cache),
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
