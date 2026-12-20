"""Runner for CLAUDIA-GF Wave 3 R-GCN & Recurrent Graph Lineage.

Modes:
  --mode cpu-verify : Strict CPU-only verification suite (invariances on all 5 models,
                      0-target-leakage audit, 10-step CPU smoke forward/backward on n=32 roots,
                      RecurrentCondv0 repeated-entity deterministic parity check, and
                      n_ent<=48 / R=1..8 forward sanity check).
  --mode train      : Serialized GPU/CPU training (n=128 small-subset overfit check ->
                      full TRAIN with TRAIN-val growth curve -> frozen disaggregated evaluation
                      on DEV_IN, DEV_EXTRAP_DEPTH, DEV_EXTRAP_SIZE -> R=1..8 depth sweep ->
                      CPU/GPU latency & VRAM telemetry -> D:\\codex-runs\\claudia-gf-v01\\runs\\rgcn_lineage\\).
"""
from __future__ import annotations

import argparse
import copy
import datetime as dt
import json
import sys
import time
from pathlib import Path
from typing import Dict, List

sys.dont_write_bytecode = True

SRC_DIR = Path(__file__).resolve().parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

import numpy as np  # noqa: E402
import torch  # noqa: E402
import torch.nn as nn  # noqa: E402

from curriculum import gf_abi as abi  # noqa: E402
from curriculum import gf_curriculum as curr  # noqa: E402
from models.rgcn_lineage import build_rgcn_model  # noqa: E402
import train_utils as tu  # noqa: E402

RUNS_DIR = Path(r"D:\codex-runs\claudia-gf-v01\runs\rgcn_lineage")

MODEL_ORDER = [
    "rgcn_v0",
    "recurrent_graph_v0",
    "recurrent_cond_v0",
    "rgcn_v1",
    "rgcn_v2",
    "rgcn_v3",
]

MODEL_SPECS = {
    "rgcn_v0": {
        "cfg": {"d": 128, "rounds": 3},
        "lr": 1e-3,
        "recurrent": False,
        "class_name": "RGCNv0",
    },
    "recurrent_graph_v0": {
        "cfg": {"d": 128, "train_max": 4, "eval_rounds": 4},
        "lr": 1e-3,
        "recurrent": True,
        "class_name": "RecurrentGraphv0",
    },
    "recurrent_cond_v0": {
        "cfg": {"d": 128, "train_max": 4, "eval_rounds": 4, "chunk_size": 64},
        "lr": 1e-3,
        "recurrent": True,
        "class_name": "RecurrentCondv0",
    },
    "rgcn_v1": {
        "cfg": {"d": 128, "d_e": 48, "layers": 3, "b_basis": 8, "r_comp": 16},
        "lr": 1e-3,
        "recurrent": False,
        "class_name": "RGCNv1",
    },
    "rgcn_v2": {
        "cfg": {"d": 128, "d_e": 48, "train_max": 6, "eval_rounds": 6, "b_basis": 8, "r_comp": 16, "heads": 4},
        "lr": 1e-3,
        "recurrent": True,
        "class_name": "RGCNv2",
    },
    "rgcn_v3": {
        "cfg": {"d": 128, "d_e": 48, "train_max": 6, "eval_rounds": 6, "b_basis": 8, "r_comp": 16, "r_att": 8, "heads": 4},
        "lr": 1e-3,
        "recurrent": True,
        "class_name": "RGCNv3",
    },
}


class RoundsWrapper(nn.Module):
    """Thin wrapper forcing an explicit evaluation depth R during predict/evaluate_disaggregated."""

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
            raise KeyError(f"Unknown model name '{n}'. Valid: {MODEL_ORDER}")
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
            # Pick whole families across GATED_REACH, REACH_CHAIN, CONTAINS_CHAIN
            fam_groups = {}
            for it in mod_items:
                fam_groups.setdefault(it["family"], []).append(it)
            by_kind = {}
            for fam, grp in fam_groups.items():
                k = grp[0]["root_meta"].get("b3_kind", "REACH_CHAIN")
                by_kind.setdefault(k, []).append(grp)
            chosen = []
            # Round-robin across B3 kinds so all three appear in smoke_32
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
def verify_recurrent_cond_determinism(model: nn.Module, train_items: List[dict]) -> dict:
    """Verify RecurrentCondv0 repeated-entity deterministic additive scatter & non-overwrite."""
    model.eval()
    rep_items = [
        it for it in train_items
        if it["module"] == "B2_ROLE_BINDING"
        and any(cm.get("b2_swap_type") == "repeated_entity" for cm in it["c_meta"])
    ]
    assert rep_items, "Expected B2 repeated_entity roots in TRAIN"

    # Find a root and candidate index where at least one entity repeats across >=2 roles
    target_it = None
    target_ci = None
    for it in rep_items:
        for ci, cm in enumerate(it["c_meta"]):
            if cm.get("b2_swap_type") != "repeated_entity":
                continue
            ents = [int(e) for e in it["c_ent"][ci] if e >= 0]
            if len(ents) > len(set(ents)):
                target_it = it
                target_ci = ci
                break
        if target_it is not None:
            break
    assert target_it is not None and target_ci is not None, "No repeated-entity candidate found"

    # 1. Single-candidate item vs full multi-root batch
    solo = copy.deepcopy(target_it)
    for k in ("c_type", "c_role", "c_ent", "y_clause", "y_perm", "y_c_conflict"):
        solo[k] = target_it[k][target_ci : target_ci + 1]

    other_items = [it for it in train_items[:7] if it is not target_it]
    batch_items = [target_it] + other_items

    b_solo = abi.collate([solo], device="cpu", include_targets=False)
    b_batch = abi.collate(batch_items, device="cpu", include_targets=False)
    ids_batch = abi.make_ids(b_batch, torch.Generator().manual_seed(55), device="cpu")
    ids_solo = ids_batch[:1]

    out_solo_1 = model(b_solo, ids_solo, rounds=4)
    out_solo_2 = model(b_solo, ids_solo, rounds=4)
    out_batch = model(b_batch, ids_batch, rounds=4)

    repeat_run_diff = max(
        float((out_solo_1[k] - out_solo_2[k]).abs().max().item())
        for k in ("clause", "perm", "c_conflict")
    )
    solo_vs_batch_diff = max(
        float((out_solo_1["clause"][0, 0] - out_batch["clause"][0, target_ci]).abs().max().item()),
        float((out_solo_1["perm"][0, 0] - out_batch["perm"][0, target_ci]).abs().max().item()),
        float((out_solo_1["c_conflict"][0, 0] - out_batch["c_conflict"][0, target_ci]).abs().max().item()),
    )

    # 2. Argument slot permutation: verify additive scatter `_accumulate_role_marks` is slot-order invariant
    #    (while GraphReadoutV0 itself assumes canonical ROLE_INDEX-sorted j<k ordering per gf_abi.py).
    solo_perm = copy.deepcopy(solo)
    valid_slots = [j for j in range(4) if solo["c_ent"][0, j] >= 0]
    rev_slots = list(reversed(valid_slots)) + [j for j in range(4) if j not in valid_slots]
    solo_perm["c_role"] = solo["c_role"][:, rev_slots]
    solo_perm["c_ent"] = solo["c_ent"][:, rev_slots]
    b_perm = abi.collate([solo_perm], device="cpu", include_targets=False)
    ent1, role1 = b_solo["c_ent"][:, 0], b_solo["c_role"][:, 0]
    ent2, role2 = b_perm["c_ent"][:, 0], b_perm["c_role"][:, 0]
    mk1 = model._accumulate_role_marks(ent1, role1, torch.float32)
    mk2 = model._accumulate_role_marks(ent2, role2, torch.float32)
    slot_perm_mk_diff = float((mk1 - mk2).abs().max().item())

    # 3. Verify BOTH repeated roles contribute (neither role overwrote the other in mk)
    ents = solo["c_ent"][0]
    dup_positions = [j for j in valid_slots if int((ents == ents[j]).sum()) >= 2]
    assert len(dup_positions) >= 2
    alt_ent = next(e for e in range(solo["n_ent"]) if e not in set(int(x) for x in ents if x >= 0))
    mut_diffs = []
    for pos in dup_positions[:2]:
        solo_mut = copy.deepcopy(solo)
        solo_mut["c_ent"][0, pos] = alt_ent
        b_mut = abi.collate([solo_mut], device="cpu", include_targets=False)
        out_mut = model(b_mut, ids_solo, rounds=4)
        mut_diffs.append(float((out_solo_1["clause"] - out_mut["clause"]).abs().max().item()))

    # 4. Regression check: prove naive overwrite (`mk[bi, ent] = ...`) fails slot permutation
    n, J = ent1.shape
    bi = torch.arange(n)[:, None].expand(n, J)
    mk_bug1 = torch.zeros(n, 68, model.d)
    v1 = ent1 >= 0
    mk_bug1[bi[v1], ent1[v1]] = model.mark(role1[v1])
    mk_bug2 = torch.zeros(n, 68, model.d)
    v2 = ent2 >= 0
    mk_bug2[bi[v2], ent2[v2]] = model.mark(role2[v2])
    historical_overwrite_bug_diff = float((mk_bug1 - mk_bug2).abs().max().item())

    tol = 1e-5
    passed = bool(
        repeat_run_diff == 0.0
        and solo_vs_batch_diff < tol
        and slot_perm_mk_diff < tol
        and min(mut_diffs) > 1e-4
        and historical_overwrite_bug_diff > 1e-2
    )
    return {
        "passed": passed,
        "root": target_it["root"],
        "cand_idx": int(target_ci),
        "repeat_run_max_diff": repeat_run_diff,
        "solo_vs_batch_max_diff": solo_vs_batch_diff,
        "slot_perm_mk_max_diff": slot_perm_mk_diff,
        "both_duplicate_roles_active_diffs": mut_diffs,
        "historical_overwrite_bug_slot_perm_diff": historical_overwrite_bug_diff,
    }


def run_cpu_smoke_10steps(
    name: str,
    model: nn.Module,
    smoke_items: List[dict],
    extrap_size_sample: List[dict],
    is_recurrent: bool,
) -> dict:
    """Run 10-step CPU AdamW smoke forward/backward on n=32 roots and R=1..8 / n_ent<=48 forward check."""
    model.train()
    torch.manual_seed(123)
    opt = torch.optim.AdamW(model.parameters(), lr=1e-3, weight_decay=0.01)
    sampler = tu.FamilyBatchSampler(smoke_items, batch_size=8, seed=123)
    gen = torch.Generator().manual_seed(456)

    losses = []
    grad_norms = []
    any_nan_inf = False
    nonzero_grad_params = 0
    total_params = sum(1 for _ in model.parameters())

    round_schedule = [1, 2, 3, 4, 6, 2, 4, 6, 3, 4]
    t0 = time.perf_counter()
    for step in range(10):
        idx = sampler.draw_batch_indices()
        batch = abi.collate([smoke_items[k] for k in idx], device="cpu", include_targets=True)
        ids = abi.make_ids(batch, gen, device="cpu")
        r_arg = round_schedule[step] if is_recurrent else None
        out = model(batch, ids, rounds=r_arg)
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
        gn = float(torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0).item())
        if not np.isfinite(gn):
            any_nan_inf = True
        if step == 9:
            nonzero_grad_params = sum(1 for p in model.parameters() if p.grad is not None and p.grad.abs().max().item() > 0)
        opt.step()

        losses.append(round(float(loss.item()), 5))
        grad_norms.append(round(gn, 5))

    # Forward sanity check at n_ent up to 48 (DEV_EXTRAP_SIZE) and R=1..8 for recurrent models
    model.eval()
    b_size = abi.collate(extrap_size_sample, device="cpu", include_targets=False)
    ids_size = abi.make_ids(b_size, torch.Generator().manual_seed(789), device="cpu")
    depth_sweep_ok = True
    with torch.no_grad():
        r_list = list(range(1, 9)) if is_recurrent else [None]
        for r in r_list:
            o = model(b_size, ids_size, rounds=r)
            if not all(torch.isfinite(o[k]).all() for k in ("clause", "perm", "fq", "q_conflict", "c_conflict")):
                depth_sweep_ok = False
                any_nan_inf = True

    elapsed_s = time.perf_counter() - t0
    passed = bool(
        not any_nan_inf
        and depth_sweep_ok
        and all(g > 0.0 for g in grad_norms)
        and nonzero_grad_params > 0
    )
    return {
        "passed": passed,
        "steps": 10,
        "smoke_roots": len(smoke_items),
        "elapsed_s": round(elapsed_s, 3),
        "losses": losses,
        "grad_norms": grad_norms,
        "nonzero_grad_param_tensors": nonzero_grad_params,
        "total_param_tensors": total_params,
        "any_nan_inf": any_nan_inf,
        "extrap_size_and_r1_8_ok": depth_sweep_ok,
    }


def run_cpu_verify(model_names: List[str], cache_dir: Path, out_dir: Path) -> dict:
    """Run strict CPU-only verification suite across all selected models."""
    out_dir.mkdir(parents=True, exist_ok=True)
    t_start = dt.datetime.now(dt.timezone.utc).isoformat()
    print(f"[{t_start}] Wave 3A CPU-ONLY Verification starting (models={model_names})", flush=True)

    train_items = curr.load_split("TRAIN", cache_dir)
    dev_size = curr.load_split("DEV_EXTRAP_SIZE", cache_dir)
    smoke_32 = _balanced_n_roots(train_items, n_roots=32)
    extrap_sample = dev_size[:4]

    receipt = {
        "schema": "claudia_gf.rgcn_cpu_verify.v1",
        "started_utc": t_start,
        "device": "cpu",
        "torch_version": torch.__version__,
        "smoke_roots": len(smoke_32),
        "models": {},
    }

    all_passed = True
    for name in model_names:
        spec = MODEL_SPECS[name]
        torch.manual_seed(0)
        model = build_rgcn_model(name, **spec["cfg"]).to("cpu")
        n_params = abi.count_params(model)

        leak = verify_zero_target_leakage(model, smoke_32, device="cpu")
        inv = tu.verify_invariances(model, smoke_32, device="cpu")
        cond_det = verify_recurrent_cond_determinism(model, train_items) if name == "recurrent_cond_v0" else None
        smoke = run_cpu_smoke_10steps(name, model, smoke_32, extrap_sample, is_recurrent=spec["recurrent"])

        m_passed = bool(leak["passed"] and inv["passed"] and smoke["passed"] and (cond_det["passed"] if cond_det else True))
        if not m_passed:
            all_passed = False

        receipt["models"][name] = {
            "class_name": spec["class_name"],
            "cfg": spec["cfg"],
            "params": n_params,
            "passed": m_passed,
            "zero_target_leakage": leak,
            "invariances": inv,
            "smoke_10step_cpu": smoke,
        }
        if cond_det is not None:
            receipt["models"][name]["recurrent_cond_determinism"] = cond_det

        print(
            f"  [{ 'PASS' if m_passed else 'FAIL' }] {name:18s} params={n_params:,} "
            f"inv={inv['passed']} (cand={inv['cand_perm_max_diff']:.2e} tok={inv['tok_perm_max_diff']:.2e} "
            f"pad={inv['padding_batch_max_diff']:.2e} ent={inv['entity_relabelling_max_diff']:.2e} "
            f"id_flip={inv['id_redraw_clause_flip_rate']:.4f}/{inv['id_redraw_fq_flip_rate']:.4f}) "
            f"leak={leak['passed']} smoke={smoke['passed']} ({smoke['elapsed_s']:.2f}s)",
            flush=True,
        )
        if cond_det is not None:
            print(
                f"    RecurrentCondv0 repeated_entity check: passed={cond_det['passed']} "
                f"repeat_diff={cond_det['repeat_run_max_diff']:.2e} "
                f"solo_vs_batch={cond_det['solo_vs_batch_max_diff']:.2e} "
                f"slot_perm_mk={cond_det['slot_perm_mk_max_diff']:.2e} "
                f"role_diffs={[round(x, 4) for x in cond_det['both_duplicate_roles_active_diffs']]} "
                f"hist_bug_diff={cond_det['historical_overwrite_bug_slot_perm_diff']:.4f}",
                flush=True,
            )

    receipt["all_passed"] = all_passed
    receipt["completed_utc"] = dt.datetime.now(dt.timezone.utc).isoformat()
    rpath = out_dir / "cpu_verify_receipt.json"
    rpath.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(f"\nSaved CPU verify receipt -> {rpath} (sha256={tu.sha256_file(rpath)}, all_passed={all_passed})", flush=True)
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
    model_names: List[str],
    cache_dir: Path,
    out_dir: Path,
    batch_size: int = 32,
    subset_steps: int = 250,
    train_steps: int = 4000,
    seed: int = 0,
    device_req: str = "auto",
) -> dict:
    """Run serialized GPU/CPU training & frozen disaggregated DEV evaluation (Wave 3B)."""
    assert batch_size <= 64, f"Preflight requires batch_size <= 64, got {batch_size}"
    out_dir.mkdir(parents=True, exist_ok=True)
    device, gpu_info = tu.select_device(device_req)
    t_start = dt.datetime.now(dt.timezone.utc).isoformat()
    print(f"[{t_start}] RGCN Lineage Training starting: device={device} models={model_names} batch_size={batch_size}", flush=True)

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
    dev_in_b3 = [it for it in dev_in if it["module"] == "B3_DEPTH"]
    dev_size_b3 = [it for it in dev_size if it["module"] == "B3_DEPTH"]

    summary_path = out_dir / "rgcn_lineage_summary.json"
    if summary_path.exists():
        summary_report = json.loads(summary_path.read_text(encoding="utf-8"))
    else:
        summary_report = {
            "schema": "claudia_gf.rgcn_lineage.v1",
            "started_utc": t_start,
            "device": device,
            "gpu_telemetry_start": gpu_info,
            "batch_size": batch_size,
            "train_steps": train_steps,
            "subset_steps": subset_steps,
            "seed": seed,
            "runs": {},
        }

    for name in model_names:
        spec = MODEL_SPECS[name]
        cfg = spec["cfg"]
        lr = spec["lr"]
        run_sub_dir = out_dir / name
        run_sub_dir.mkdir(parents=True, exist_ok=True)
        print(f"\n=== Training {name} ({spec['class_name']}) ===", flush=True)

        # (a) Mandatory n=128 small-subset overfit gate
        torch.manual_seed(seed)
        m_sub = build_rgcn_model(name, **cfg)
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
        print(
            f"  [{name} n=128] params={n_params:,} fq={sub_eval['overall']['fq_acc']:.4f} "
            f"clause={sub_eval['overall']['clause_acc']:.4f} cand={sub_eval['overall']['cand_exact']:.4f}",
            flush=True,
        )

        # (b) Full TRAIN -> TRAIN-val prospective training
        torch.manual_seed(seed)
        m_full = build_rgcn_model(name, **cfg).to(device)
        inv_pre = tu.verify_invariances(m_full, val_items, device=device)
        assert inv_pre["passed"], f"Pre-train invariances failed for {name}: {inv_pre}"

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

        # (c) Single frozen disaggregated DEV evaluation + latency benchmarks
        evals = {}
        for sp, items in eval_splits.items():
            t0 = time.time()
            sc = tu.evaluate_disaggregated(m_full, items, device=device, batch_size=min(48, batch_size))
            sc["eval_seconds"] = round(time.time() - t0, 3)
            evals[sp] = sc

        r_sweep = (
            _run_depth_sweep(m_full, dev_in_b3, dev_depth, dev_size_b3, device=device, batch_size=min(48, batch_size))
            if spec["recurrent"]
            else None
        )
        lat_in = tu.benchmark_latency(m_full, dev_in, devices=("cpu", "cuda"), batch_size=batch_size)
        lat_size = tu.benchmark_latency(m_full, dev_size, devices=("cpu", "cuda"), batch_size=batch_size)

        res_payload = {
            "arch": name,
            "class_name": spec["class_name"],
            "cfg": cfg,
            "params": n_params,
            "lr": lr,
            "invariances_pre": inv_pre,
            "invariances_post": inv_post,
            "sub128_fit": {
                "steps": subset_steps,
                "train_stats": sub_stats,
                "sub128_overall": sub_eval["overall"],
            },
            "full_train_stats": train_stats,
            "latency_dev_in": lat_in,
            "latency_dev_extrap_size": lat_size,
            "evals": evals,
            "headline": _compact_headline(evals),
            "r_sweep": r_sweep,
        }
        res_path = out_dir / f"{name}_results.json"
        res_path.write_text(json.dumps(res_payload, indent=2) + "\n", encoding="utf-8")

        summary_report["runs"][name] = {
            "class_name": spec["class_name"],
            "cfg": cfg,
            "params": n_params,
            "invariances_post": inv_post,
            "sub128_overall": sub_eval["overall"],
            "train_elapsed_s": train_stats["elapsed_s"],
            "train_peak_vram_mb": train_stats["peak_vram_mb"],
            "train_rss_peak_mb": train_stats["rss_peak_mb"],
            "checkpoint_path": train_stats["checkpoint_path"],
            "checkpoint_sha256": train_stats["checkpoint_sha256"],
            "latency_dev_in": lat_in,
            "latency_dev_extrap_size": lat_size,
            "headline": res_payload["headline"],
            "r_sweep": r_sweep,
            "results_path": str(res_path),
            "results_sha256": tu.sha256_file(res_path),
        }
        summary_report["updated_utc"] = dt.datetime.now(dt.timezone.utc).isoformat()
        summary_path.write_text(json.dumps(summary_report, indent=2) + "\n", encoding="utf-8")

        for sp, h in res_payload["headline"].items():
            print(f"  [{name}] {sp:17s} fq={h['fq_acc']:.4f} clause={h['clause_acc']:.4f} cand={h['cand_exact']:.4f} root_all={h['root_exact_all']:.4f}", flush=True)

    return summary_report


def run_growth_curve(
    model_name: str,
    cache_dir: Path,
    out_dir: Path,
    sizes: List[int],
    steps: int = 2000,
    batch_size: int = 32,
    seed: int = 0,
    device_req: str = "auto",
) -> dict:
    """Run TRAIN sample-complexity growth curve (e.g. 512, 2048, 8192) on the target RGCN model."""
    spec = MODEL_SPECS[model_name]
    cfg = spec["cfg"]
    lr = spec["lr"]
    device, gpu_info = tu.select_device(device_req)
    t_start = dt.datetime.now(dt.timezone.utc).isoformat()
    print(f"[{t_start}] Growth curve for {model_name} (sizes={sizes}, steps={steps}, device={device})", flush=True)

    train_items = curr.load_split("TRAIN", cache_dir)
    dev_in = curr.load_split("DEV_IN", cache_dir)
    dev_depth = curr.load_split("DEV_EXTRAP_DEPTH", cache_dir)
    dev_size = curr.load_split("DEV_EXTRAP_SIZE", cache_dir)
    fit_items, val_items = tu.split_train_families(train_items, val_frac=0.1)

    eval_splits = {
        "TRAIN_val": val_items,
        "DEV_IN": dev_in,
        "DEV_EXTRAP_DEPTH": dev_depth,
        "DEV_EXTRAP_SIZE": dev_size,
    }

    gc_dir = out_dir / "growth_curve" / model_name
    gc_dir.mkdir(parents=True, exist_ok=True)
    points = {}

    for sz in sizes:
        if sz >= len(train_items):
            # Reuse full-TRAIN run if already materialized, else train full fit_items
            full_res_path = out_dir / f"{model_name}_results.json"
            if full_res_path.exists():
                full_res = json.loads(full_res_path.read_text(encoding="utf-8"))
                points[str(sz)] = {
                    "n_train_split": len(train_items),
                    "n_fit_roots": len(fit_items),
                    "steps": full_res["full_train_stats"]["steps"],
                    "reused_full_run": True,
                    "val_curve": full_res["full_train_stats"]["curve"],
                    "headline": full_res["headline"],
                    "checkpoint_sha256": full_res["full_train_stats"]["checkpoint_sha256"],
                }
                print(f"  [growth n={sz}] reused full-TRAIN run -> DEV_IN root_all={full_res['headline']['DEV_IN']['root_exact_all']:.4f}", flush=True)
                continue
            sub_fit = fit_items
        else:
            sub_fit = tu.select_subset(fit_items, n_roots=sz)

        torch.manual_seed(seed)
        m = build_rgcn_model(model_name, **cfg).to(device)
        t_stats = tu.train_model(
            m,
            sub_fit,
            val_items,
            gc_dir / f"n{sz}",
            steps=steps,
            batch_size=batch_size,
            lr=lr,
            warmup=min(150, steps // 5),
            seed=seed,
            eval_every=500,
            device=device,
            run_label=f"{model_name}_n{sz}",
        )
        evals = {
            sp: tu.evaluate_disaggregated(m, items, device=device, batch_size=min(48, batch_size))
            for sp, items in eval_splits.items()
        }
        hl = _compact_headline(evals)
        points[str(sz)] = {
            "n_train_split": sz,
            "n_fit_roots": len(sub_fit),
            "steps": steps,
            "reused_full_run": False,
            "elapsed_s": t_stats["elapsed_s"],
            "peak_vram_mb": t_stats["peak_vram_mb"],
            "val_curve": t_stats["curve"],
            "headline": hl,
            "checkpoint_path": t_stats["checkpoint_path"],
            "checkpoint_sha256": t_stats["checkpoint_sha256"],
        }
        for sp in ("TRAIN_val", "DEV_IN", "DEV_EXTRAP_DEPTH", "DEV_EXTRAP_SIZE"):
            h = hl[sp]
            print(f"  [growth n={sz}] {sp:17s} fq={h['fq_acc']:.4f} clause={h['clause_acc']:.4f} cand={h['cand_exact']:.4f} root_all={h['root_exact_all']:.4f}", flush=True)

    payload = {
        "schema": "claudia_gf.growth_curve.v1",
        "model": model_name,
        "params": abi.count_params(build_rgcn_model(model_name, **cfg)),
        "device": device,
        "gpu_telemetry_start": gpu_info,
        "started_utc": t_start,
        "completed_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "points": points,
    }
    gc_path = out_dir / f"{model_name}_growth_curve.json"
    gc_path.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")

    summary_path = out_dir / "rgcn_lineage_summary.json"
    if summary_path.exists():
        sr = json.loads(summary_path.read_text(encoding="utf-8"))
        sr.setdefault("growth_curves", {})[model_name] = {
            "path": str(gc_path),
            "sha256": tu.sha256_file(gc_path),
            "sizes": {
                k: {
                    "n_fit_roots": v["n_fit_roots"],
                    "steps": v["steps"],
                    "TRAIN_val_root_all": v["headline"]["TRAIN_val"]["root_exact_all"],
                    "DEV_IN_root_all": v["headline"]["DEV_IN"]["root_exact_all"],
                    "DEV_IN_fq": v["headline"]["DEV_IN"]["fq_acc"],
                    "DEV_IN_cand": v["headline"]["DEV_IN"]["cand_exact"],
                    "DEV_EXTRAP_DEPTH_root_all": v["headline"]["DEV_EXTRAP_DEPTH"]["root_exact_all"],
                    "DEV_EXTRAP_SIZE_root_all": v["headline"]["DEV_EXTRAP_SIZE"]["root_exact_all"],
                }
                for k, v in points.items()
            },
        }
        sr["updated_utc"] = dt.datetime.now(dt.timezone.utc).isoformat()
        summary_path.write_text(json.dumps(sr, indent=2) + "\n", encoding="utf-8")

    print(f"Saved growth curve -> {gc_path} (sha256={tu.sha256_file(gc_path)})", flush=True)
    return payload


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", required=True, choices=["cpu-verify", "train", "growth-curve"])
    ap.add_argument("--models", default="all", help="Comma-separated model names or 'all'")
    ap.add_argument("--out", default=str(RUNS_DIR))
    ap.add_argument("--cache", default=str(curr.CACHE_DIR))
    ap.add_argument("--batch_size", type=int, default=32)
    ap.add_argument("--subset_steps", type=int, default=250)
    ap.add_argument("--train_steps", type=int, default=4000)
    ap.add_argument("--growth_sizes", default="512,2048,8192")
    ap.add_argument("--growth_steps", type=int, default=2000)
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--device", default="auto", choices=["auto", "cuda", "cpu"])
    args = ap.parse_args()

    model_names = _select_models(args.models)
    if args.mode == "cpu-verify":
        run_cpu_verify(model_names, cache_dir=Path(args.cache), out_dir=Path(args.out))
    elif args.mode == "growth-curve":
        sizes = [int(x.strip()) for x in args.growth_sizes.split(",") if x.strip()]
        for mname in model_names:
            run_growth_curve(
                model_name=mname,
                cache_dir=Path(args.cache),
                out_dir=Path(args.out),
                sizes=sizes,
                steps=args.growth_steps,
                batch_size=args.batch_size,
                seed=args.seed,
                device_req=args.device,
            )
    else:
        run_train(
            model_names=model_names,
            cache_dir=Path(args.cache),
            out_dir=Path(args.out),
            batch_size=args.batch_size,
            subset_steps=args.subset_steps,
            train_steps=args.train_steps,
            seed=args.seed,
            device_req=args.device,
        )


if __name__ == "__main__":
    main()
