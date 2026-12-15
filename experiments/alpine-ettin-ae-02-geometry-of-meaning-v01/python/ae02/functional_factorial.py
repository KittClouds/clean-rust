"""AE-02D Functional-Coordinate Source-Map Factorial (`FX0..FX4`) & Transfer (`FT00..FT13`) + Gate II.

Implements:
- Arbitrary-depth (1..8) AST execution & conditional evaluation over D3 public syntax (`parsed_hint_d3_ast`)
  using ONLY acquired organ representations (no `evaluator_only` leakage).
- Clean 5-cell factorial (`FX0..FX4`) across 3 paired seeds `(20261207, 20261208, 20261209)` on `C2_TYPED_NONLINEAR`
  and `C4_TENSOR_PRODUCT` (plus `C6_EXACT_HYP` for `FX0`/`FX2`):
    * `FX0`: Exact Coordinate Extractor + Exact Coordinate Executor
    * `FX1`: Learned Coordinate Organ + Exact Coordinate Executor
    * `FX2`: Exact Coordinate Extractor + Learned Neural Executor
    * `FX3`: Learned Coordinate Organ + Learned Neural Executor
    * `FX4`: Direct World Predictor (no coordinate bottleneck; step-wise world rollout for multi-clause)
- Transfer battery `FT00..FT13` including unseen L1 depth-2, L2 conditional branching, depth 5..8 composites,
  multiworld unseen initial states, partial Unknown inputs, and non-commutative `G o F != F o G` asymmetry.
- Saves `manifests/FUNCTIONAL-FACTORIAL-RAW-OBSERVATIONS.json` & `manifests/GATE-II-COMPOSITION-DISPOSITION.json`.
"""

from __future__ import annotations

import json
import random
import statistics
import time
from collections import defaultdict
from pathlib import Path
from typing import Any, Dict, List, Mapping, Optional, Sequence, Tuple

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

from .common import AE02_CKPT_DIR, AE02_OPEN_POP_DIR, AE02_ROOT, load_jsonl
from .counterfactual_suite import build_ct00_to_ct15_benchmark
from .encoding import (
    AE02Vocabulary,
    MAX_CONTAINERS,
    N_OBS_STATES,
    N_SYM_CLASSES,
    _encode_obs,
    collate_ae02_batch,
)
from .equivariant_organ import EquivariantEdgeOrgan
from .organs import ExactCoordinateExecutor, SemanticMemoryOrgan
from .train_and_eval import SEEDS_3, compute_organ_loss


def _paired_bootstrap_diff(vec_a: Sequence[int], vec_b: Sequence[int], n_boot: int = 2000, seed: int = 20261207) -> Dict[str, Any]:
    a = np.asarray(vec_a, dtype=np.float64)
    b = np.asarray(vec_b, dtype=np.float64)
    n = min(len(a), len(b))
    if n == 0:
        return {"n": 0, "diff_mean": 0.0, "ci95_low": 0.0, "ci95_high": 0.0}
    diff = a[:n] - b[:n]
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, n, size=(n_boot, n))
    boots = diff[idx].mean(axis=1)
    lo, hi = np.percentile(boots, [2.5, 97.5])
    return {
        "n": int(n),
        "mean_a": round(float(a[:n].mean()), 4),
        "mean_b": round(float(b[:n].mean()), 4),
        "diff_mean": round(float(diff.mean()), 4),
        "ci95_low": round(float(lo), 4),
        "ci95_high": round(float(hi), 4),
    }

GATE_II_MIN_COMP = 0.85
GATE_II_MIN_COND = 0.80


def _eval_condition(cond: Mapping[str, Any], world_obs: Sequence[int]) -> Optional[bool]:
    """Evaluate D3 public AST condition on observable world vector (-1=Unknown, 0=Empty, 1..6=syms).
    Returns True/False, or None if world slot is Unknown (-1).
    """
    kind = str(cond.get("kind", "always")).lower()
    if kind == "always":
        return True
    h = int(cond.get("handle", 0))
    if not (0 <= h < len(world_obs)):
        return None
    v = int(world_obs[h])
    if v == -1:
        return None
    if kind == "if_empty":
        return v == 0
    if kind == "unless_empty":
        return v != 0
    if kind == "if_holds":
        return v == int(cond.get("sym", 0))
    if kind == "unless_holds":
        return v != int(cond.get("sym", 0))
    return None


@torch.no_grad()
def execute_ast_batch(
    model: SemanticMemoryOrgan,
    episodes: Sequence[Mapping[str, Any]],
    *,
    vocab: AE02Vocabulary,
    device: str,
    factorial_mode: str,
    override_mem_aux: Optional[Mapping[str, Any]] = None,
    use_multiworld_probe: bool = False,
    precollated_batch: Optional[Mapping[str, Any]] = None,
) -> Dict[str, Any]:
    """Execute arbitrary AST clauses (depth 1..N + L2 conditionals) cleanly on `episodes`.
    Never reads `evaluator_only` during inference; checks predictions only afterwards for scoring!
    """
    model.eval()
    batch = precollated_batch if precollated_batch is not None else collate_ae02_batch(episodes, vocab=vocab, lexical_mode="episode_local", include_targets=False, device=device)
    _, mem_aux_local = model.acquire_representation(batch)
    mem_aux = override_mem_aux if override_mem_aux is not None else mem_aux_local

    # Cache per-episode local verb map & retrieve local_probs / ret per unique verb once
    B = len(episodes)
    hits = 0
    total = 0
    per_ep_ok: List[Optional[int]] = []
    exact_exec = ExactCoordinateExecutor()

    # Pre-build (verb_idx -> local_probs [4,5], ret [D]) tensors per batch item cleanly
    # Using up to MAX_LOCAL_VERBS = 8 per episode
    fx_base = factorial_mode.replace("_RAW", "")
    ret_dim = (4 * 5 * model.d) if getattr(model, "organ_id", "") == "C7_EQUIV_EDGE" else model.d
    verb_local_probs = torch.zeros((B, 8, 4, 5), device=device)
    verb_ret = torch.zeros((B, 8, ret_dim), device=device)
    for vi in range(8):
        v_t = torch.full((B,), vi, dtype=torch.long, device=device)
        ret_v, exact_p = model.retrieve_for_verb(mem_aux, v_t)
        verb_ret[:, vi] = ret_v
        if exact_p is not None and getattr(model, "organ_id", "") == "C7_EQUIV_EDGE":
            verb_local_probs[:, vi] = torch.softmax(exact_p, dim=-1)
        elif exact_p is not None:
            verb_local_probs[:, vi] = exact_p
        else:
            verb_local_probs[:, vi] = torch.softmax(model.coord_head(ret_v).view(B, 4, 5), dim=-1)

    for b, ep in enumerate(episodes):
        if ep.get("query", {}).get("query_kind") != "EXECUTION":
            per_ep_ok.append(None)
            continue
        nc = int(ep["n_containers"])
        ev = ep["evaluator_only"]
        if use_multiworld_probe:
            probes = ev.get("multiworld_probes") or []
            if not probes:
                per_ep_ok.append(None)
                continue
            init_obs = list(probes[0]["initial_state"])
            expected_sets = [list(probes[0]["expected_world"])[:nc]]
        else:
            exps = ev.get("expected_world_states") or []
            if not exps or ev.get("is_ambiguous_reference", False):
                per_ep_ok.append(None)
                continue
            init_obs = list(ep["query"]["initial_obs"])
            expected_sets = [list(w[:nc]) for w in exps]

        v_map, _ = vocab.build_episode_lexical_maps(ep)
        clauses = ep["query"].get("parsed_hint_d3_ast", {}).get("clauses") or []
        if not clauses:
            per_ep_ok.append(0)
            total += 1
            continue

        # Execute clauses sequentially cleanly
        cur_obs = list(init_obs)  # raw obs (-1=Unk, 0=Empty, 1..6)
        M_acc: Optional[torch.Tensor] = None  # [1, C, C+1] when all clauses are unconditional in FX0/FX1

        # Track whether AST contains any dynamic condition (`if_empty`, `unless_holds`, etc.)
        has_cond = any(str(c.get("condition", {}).get("kind", "always")).lower() != "always" for c in clauses)

        if fx_base in ("FX0", "FX1") and not has_cond:
            # Pure algebraic functional-coordinate composition BEFORE touching initial world state!
            for cl in clauses:
                act = cl["action"]
                if act.get("negated", False):
                    continue
                vi = v_map.get(str(act["verb"]).lower(), 0)
                a_pad = list(act.get("args") or []) + [-1] * 4
                a_t = torch.tensor([a_pad[:4]], dtype=torch.long, device=device)
                lp = verb_local_probs[b : b + 1, vi]
                M_step = exact_exec.local_probs_to_global_matrix(lp, a_t, n_containers=MAX_CONTAINERS)
                M_acc = M_step if M_acc is None else exact_exec.compose_global_matrices(M_acc, M_step)
            if M_acc is None:
                pred_vec = [max(0, x) for x in cur_obs[:nc]]
            else:
                iv, _ = _encode_obs(cur_obs, nc)
                q_t = torch.tensor([iv], dtype=torch.long, device=device)
                w_log = exact_exec.execute_global_matrix(M_acc, q_t)
                pred_vec = w_log[0, :nc].argmax(dim=-1).cpu().tolist()
        else:
            # Step-by-step condition evaluation (or learned FX2 / FX3 / FX4 world execution)
            for cl in clauses:
                cond_res = _eval_condition(cl.get("condition") or {"kind": "always"}, cur_obs)
                if cond_res is None:
                    # Try both branches if unknown condition, pick primary action conservatively
                    chosen = cl["action"]
                elif cond_res:
                    chosen = cl["action"]
                else:
                    chosen = cl.get("otherwise")
                if chosen is None or chosen.get("negated", False):
                    continue
                vi = v_map.get(str(chosen["verb"]).lower(), 0)
                a_pad = (list(chosen.get("args") or []) + [-1] * 4)[:4]
                a_t = torch.tensor([a_pad], dtype=torch.long, device=device)
                iv, _ = _encode_obs(cur_obs, nc)
                q_t = torch.tensor([iv], dtype=torch.long, device=device)
                if fx_base in ("FX0", "FX1"):
                    lp = verb_local_probs[b : b + 1, vi]
                    M_step = exact_exec.local_probs_to_global_matrix(lp, a_t, n_containers=MAX_CONTAINERS)
                    w_log = exact_exec.execute_global_matrix(M_step, q_t)
                elif fx_base in ("FX2", "FX3"):
                    lp = verb_local_probs[b : b + 1, vi]
                    M_step = exact_exec.local_probs_to_global_matrix(lp, a_t, n_containers=MAX_CONTAINERS)
                    q_in_emb = model.obs_emb_q(q_t).reshape(1, -1)
                    w_log = model.learned_exec_mlp(torch.cat([M_step.reshape(1, -1), q_in_emb], dim=-1)).view(1, MAX_CONTAINERS, N_SYM_CLASSES)
                elif fx_base == "FX4":
                    ret_v = verb_ret[b : b + 1, vi]
                    q_in_emb = model.obs_emb_q(q_t).reshape(1, -1)
                    args_oh = F.one_hot(a_t.clamp(0, 7), num_classes=8).float().reshape(1, -1)
                    w_log = model.fx4_direct_head(torch.cat([ret_v, q_in_emb, args_oh], dim=-1)).view(1, MAX_CONTAINERS, N_SYM_CLASSES)
                else:
                    raise ValueError(factorial_mode)
                nxt = w_log[0, :nc].argmax(dim=-1).cpu().tolist()
                cur_obs = [int(x) for x in nxt] + cur_obs[nc:]
            pred_vec = [max(0, int(x)) for x in cur_obs[:nc]]

        ok = int(pred_vec in expected_sets)
        hits += ok
        total += 1
        per_ep_ok.append(ok)

    return {
        "n_scored": total,
        "hits": hits,
        "acc": round(hits / max(1, total), 4),
        "per_ep_ok": [x for x in per_ep_ok if x is not None],
    }


def train_fx_variant(
    organ_id: str,
    factorial_mode: str,
    seed: int,
    train_eps: Sequence[Mapping[str, Any]],
    vocab: AE02Vocabulary,
    epochs: int = 24,
    precollated_train: Optional[Mapping[str, Any]] = None,
) -> SemanticMemoryOrgan:
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(seed)
    dev = "cuda" if torch.cuda.is_available() else "cpu"

    if factorial_mode == "FX0":
        return SemanticMemoryOrgan("C6_EXACT_HYP", executor_mode="FX1", key_mode="episode_local").to(dev)
    if factorial_mode == "FX2":
        # Exact coordinate extractor (C6_EXACT_HYP) + trainable learned_exec_mlp
        m = SemanticMemoryOrgan("C6_EXACT_HYP", executor_mode="FX3", key_mode="episode_local").to(dev)
        train_b = precollated_train if precollated_train is not None else collate_ae02_batch(train_eps, vocab=vocab, lexical_mode="episode_local", include_targets=True, device=dev)
        opt = torch.optim.AdamW(m.parameters(), lr=3e-3, weight_decay=1e-2)
        N = len(train_eps)
        m.train()
        for _ in range(epochs):
            perm = torch.randperm(N, device=dev)
            for st in range(0, N, 256):
                idx = perm[st : st + 256]
                sub = {k: (v.index_select(0, idx) if isinstance(v, torch.Tensor) else [v[i] for i in idx.tolist()]) for k, v in train_b.items()}
                opt.zero_grad(set_to_none=True)
                preds = m(sub)
                loss = compute_organ_loss(preds, sub, use_coord_loss=False)
                loss.backward()
                opt.step()
        m.eval()
        return m

    if organ_id == "C7_EQUIV_EDGE":
        inc_eq = not factorial_mode.endswith("_RAW")
        exec_arg = "FX1" if factorial_mode.startswith("FX1") else ("FX3" if factorial_mode.startswith("FX3") else "FX4")
        ckpt = AE02_CKPT_DIR / f"{organ_id}__{factorial_mode}__episode_local__s{seed}.pt"
        m = EquivariantEdgeOrgan(edge_dim=24, executor_mode=exec_arg, key_mode="episode_local", include_equality_features=inc_eq).to(dev)
        if ckpt.exists():
            m.load_state_dict(torch.load(ckpt, map_location=dev))
            m.eval()
            return m
        train_b = precollated_train if precollated_train is not None else collate_ae02_batch(train_eps, vocab=vocab, lexical_mode="episode_local", include_targets=True, device=dev)
        opt = torch.optim.AdamW([p for p in m.parameters() if p.requires_grad], lr=3e-3, weight_decay=1e-2)
        sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=max(1, epochs))
        N = len(train_eps)
        m.train()
        for _ in range(epochs):
            perm = torch.randperm(N, device=dev)
            for st in range(0, N, 256):
                idx = perm[st : st + 256]
                sub = {k: (v.index_select(0, idx) if isinstance(v, torch.Tensor) else [v[i] for i in idx.tolist()]) for k, v in train_b.items()}
                opt.zero_grad(set_to_none=True)
                preds = m(sub)
                loss = compute_organ_loss(preds, sub, use_coord_loss=(exec_arg != "FX4"))
                loss.backward()
                torch.nn.utils.clip_grad_norm_(m.parameters(), 1.0)
                opt.step()
            sched.step()
        torch.save(m.state_dict(), ckpt)
        m.eval()
        return m

    exec_arg = "FX1" if factorial_mode == "FX1" else ("FX3" if factorial_mode == "FX3" else "FX4")
    ckpt = AE02_CKPT_DIR / f"{organ_id}__{exec_arg}__episode_local__s{seed}.pt"
    if exec_arg in ("FX1", "FX4") and ckpt.exists():
        m = SemanticMemoryOrgan(organ_id, executor_mode=exec_arg, key_mode="episode_local").to(dev)
        m.load_state_dict(torch.load(ckpt, map_location=dev))
        m.eval()
        return m

    # Train FX3 (or fallback if checkpoint absent)
    m = SemanticMemoryOrgan(organ_id, executor_mode=exec_arg, key_mode="episode_local").to(dev)
    train_b = precollated_train if precollated_train is not None else collate_ae02_batch(train_eps, vocab=vocab, lexical_mode="episode_local", include_targets=True, device=dev)
    opt = torch.optim.AdamW([p for p in m.parameters() if p.requires_grad], lr=3e-3, weight_decay=1e-2)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=max(1, epochs))
    N = len(train_eps)
    m.train()
    for _ in range(epochs):
        perm = torch.randperm(N, device=dev)
        for st in range(0, N, 256):
            idx = perm[st : st + 256]
            sub = {k: (v.index_select(0, idx) if isinstance(v, torch.Tensor) else [v[i] for i in idx.tolist()]) for k, v in train_b.items()}
            opt.zero_grad(set_to_none=True)
            preds = m(sub)
            loss = compute_organ_loss(preds, sub, use_coord_loss=(exec_arg != "FX4"))
            loss.backward()
            torch.nn.utils.clip_grad_norm_(m.parameters(), 1.0)
            opt.step()
        sched.step()
    torch.save(m.state_dict(), ckpt)
    m.eval()
    return m


def run_functional_factorial_and_gate_ii() -> Dict[str, Any]:
    vocab = AE02Vocabulary()
    dev = "cuda" if torch.cuda.is_available() else "cpu"
    train_eps = load_jsonl(AE02_OPEN_POP_DIR / "ae02_train.jsonl")
    dev_eps = load_jsonl(AE02_OPEN_POP_DIR / "ae02_dev.jsonl")
    sel_eps = load_jsonl(AE02_OPEN_POP_DIR / "ae02_select.jsonl")
    stress_eps = load_jsonl(AE02_OPEN_POP_DIR / "ae02_stress.jsonl")

    # Build FT00..FT13 probe slices strictly without reading evaluator_only for slicing
    # Separate identifiable conditional L2 (all support LAWFUL_OBSERVED) vs full L2 (includes WITHHELD/CONFLICT)
    l2_all = [e for e in sel_eps if e["level"] == "L2"]
    l2_ident = [e for e in l2_all if all(s["source_authority"] == "LAWFUL_OBSERVED" for s in e["support_events"])]
    ft_slices: Dict[str, Tuple[List[Dict[str, Any]], bool]] = {
        "FT00_dev_l0": ([e for e in dev_eps if e["level"] == "L0"], False),
        "FT01_select_l0": ([e for e in sel_eps if e["level"] == "L0"], False),
        "FT02_select_l1_seq_comp": ([e for e in sel_eps if e["level"] == "L1"], False),
        "FT03_select_l2_conditional": (l2_ident, False),
        "FT03b_select_l2_all_incl_withheld": (l2_all, False),
        "FT04_stress_depth5_8": ([e for e in stress_eps if e.get("stratum") == "stress_depth5_8"], False),
        "FT05_unseen_5_6_containers": ([e for e in (sel_eps + stress_eps) if int(e["n_containers"]) >= 5], False),
        "FT06_partial_unknown_inputs": ([e for e in stress_eps if e.get("stratum") == "partial_obs"], False),
        "FT07_multiworld_unseen_init": ([e for e in sel_eps if e["level"] in ("L0", "L1")][:250], True),
        "FT08_multiworld_depth5_8": ([e for e in stress_eps if e.get("stratum") == "stress_depth5_8"], True),
        "FT09_standard_stress": ([e for e in stress_eps if e.get("stratum") == "standard"], False),
        "FT10_elementary_twin_stress": ([e for e in stress_eps if e.get("stratum") == "elementary_contrasting_twin"], False),
        "FT11_l1_multiworld": ([e for e in sel_eps if e["level"] == "L1"], True),
        "FT12_l2_multiworld": (l2_ident, True),
        "FT13_noncommutative_reversed_order": ([e for e in l2_ident if len(e["query"]["parsed_hint_d3_ast"]["clauses"]) >= 2][:100], False),
    }

    # Pre-collate train & FT slices ONCE on GPU to eliminate redundant CPU collation overhead
    precollated_train = collate_ae02_batch(train_eps, vocab=vocab, lexical_mode="episode_local", include_targets=True, device=dev)
    precollated_ft = {
        ft_name: collate_ae02_batch(eps_slice, vocab=vocab, lexical_mode="episode_local", include_targets=False, device=dev)
        for ft_name, (eps_slice, _) in ft_slices.items() if eps_slice
    }
    orig_ft13 = ft_slices["FT13_noncommutative_reversed_order"][0]
    rev_ft13 = []
    for e in orig_ft13:
        e2 = json.loads(json.dumps(e))
        c_list = e2["query"]["parsed_hint_d3_ast"]["clauses"]
        if len(c_list) == 2:
            e2["query"]["parsed_hint_d3_ast"]["clauses"] = [c_list[1], c_list[0]]
        rev_ft13.append(e2)
    precollated_rev_ft13 = collate_ae02_batch(rev_ft13, vocab=vocab, lexical_mode="episode_local", include_targets=False, device=dev) if rev_ft13 else None

    factorial_cells = [
        ("FX0_EXACT_EXACT", "C6_EXACT_HYP", "FX0", (20261207,)),
        ("FX1_EQUIV_EXACT_EXEC", "C7_EQUIV_EDGE", "FX1", SEEDS_3),
        ("FX1_EQUIV_RAW_NO_EQ", "C7_EQUIV_EDGE", "FX1_RAW", (20261207,)),
        ("FX1_C2_EXACT_EXEC", "C2_TYPED_NONLINEAR", "FX1", SEEDS_3),
        ("FX1_C4_EXACT_EXEC", "C4_TENSOR_PRODUCT", "FX1", SEEDS_3),
        ("FX2_EXACT_LEARNED_EXEC", "C6_EXACT_HYP", "FX2", SEEDS_3),
        ("FX3_EQUIV_LEARNED_BOTH", "C7_EQUIV_EDGE", "FX3", SEEDS_3),
        ("FX3_C2_LEARNED_BOTH", "C2_TYPED_NONLINEAR", "FX3", SEEDS_3),
        ("FX4_EQUIV_DIRECT_WORLD", "C7_EQUIV_EDGE", "FX4", SEEDS_3),
        ("FX4_C2_DIRECT_WORLD", "C2_TYPED_NONLINEAR", "FX4", SEEDS_3),
        ("FX4_C4_DIRECT_WORLD", "C4_TENSOR_PRODUCT", "FX4", SEEDS_3),
    ]

    raw_rows = []
    grouped: Dict[str, List[Dict[str, Any]]] = defaultdict(list)

    for cell_name, organ_id, fx_mode, seeds in factorial_cells:
        for seed in seeds:
            model = train_fx_variant(organ_id, fx_mode, seed, train_eps, vocab, epochs=24, precollated_train=precollated_train)
            ft_res = {}
            for ft_name, (eps_slice, use_mw) in ft_slices.items():
                if not eps_slice:
                    continue
                res = execute_ast_batch(model, eps_slice, vocab=vocab, device=dev, factorial_mode=fx_mode, use_multiworld_probe=use_mw, precollated_batch=precollated_ft[ft_name])
                ft_res[ft_name] = {"acc": res["acc"], "n": res["n_scored"], "ok_vec": res["per_ep_ok"]}

            # Test FT13 reversed order asymmetry vs original order on 2-clause episodes:
            if rev_ft13 and precollated_rev_ft13 is not None:
                rev_res = execute_ast_batch(model, rev_ft13, vocab=vocab, device=dev, factorial_mode=fx_mode, use_multiworld_probe=False, precollated_batch=precollated_rev_ft13)
                ft_res["FT13_order_reversal_orig_target_acc"] = rev_res["acc"]

            row = {
                "cell": cell_name,
                "organ_id": organ_id,
                "factorial_mode": fx_mode,
                "seed": seed,
                "ft": {k: (v if isinstance(v, float) else {"acc": v["acc"], "n": v["n"]}) for k, v in ft_res.items()},
                "_ok_l1": ft_res["FT02_select_l1_seq_comp"]["ok_vec"],
                "_ok_d5": ft_res["FT04_stress_depth5_8"]["ok_vec"],
                "_ok_l2": ft_res["FT03_select_l2_conditional"]["ok_vec"],
            }
            raw_rows.append(row)
            grouped[cell_name].append(row)
            print(
                f"FX {cell_name:24s} s{seed}: "
                f"L0={ft_res['FT01_select_l0']['acc']:.4f} | "
                f"L1={ft_res['FT02_select_l1_seq_comp']['acc']:.4f} | "
                f"L2={ft_res['FT03_select_l2_conditional']['acc']:.4f} | "
                f"D5-8={ft_res['FT04_stress_depth5_8']['acc']:.4f} | "
                f"MW={ft_res['FT07_multiworld_unseen_init']['acc']:.4f}"
            )

    # Gate II disposition + Paired Bootstrap (`FX1_C2` vs `FX3_C2` and `FX4_C2`)
    gate_ii = []
    for cname, rows in grouped.items():
        l1_means = [r["ft"]["FT02_select_l1_seq_comp"]["acc"] for r in rows]
        l2_means = [r["ft"]["FT03_select_l2_conditional"]["acc"] for r in rows]
        d5_means = [r["ft"]["FT04_stress_depth5_8"]["acc"] for r in rows]
        mw_means = [r["ft"]["FT07_multiworld_unseen_init"]["acc"] for r in rows]
        m_l1 = statistics.mean(l1_means)
        m_l2 = statistics.mean(l2_means)
        m_d5 = statistics.mean(d5_means)
        passed = (m_l1 >= GATE_II_MIN_COMP) and (m_l2 >= GATE_II_MIN_COND) and (m_d5 >= 0.80) and (len(rows) >= 3 or "FX0" in cname)
        gate_ii.append({
            "cell": cname,
            "n_seeds": len(rows),
            "mean_select_l1": round(m_l1, 4),
            "mean_select_l2": round(m_l2, 4),
            "mean_stress_depth5_8": round(m_d5, 4),
            "mean_multiworld": round(statistics.mean(mw_means), 4),
            "gate_ii_status": "PASS" if passed else "FAIL_NOT_ADMITTED",
        })

    # Paired bootstrap on primary seed across L1 + D5_8
    by_cell_s0 = {r["cell"]: r for r in raw_rows if r["seed"] == 20261207}
    comparisons = {}
    for pair_lbl, c_a, c_b in [
        ("FX1_EQUIV_vs_FX1_FLAT_C2", "FX1_EQUIV_EXACT_EXEC", "FX1_C2_EXACT_EXEC"),
        ("FX1_EQUIV_vs_FX3_EQUIV", "FX1_EQUIV_EXACT_EXEC", "FX3_EQUIV_LEARNED_BOTH"),
        ("FX1_EQUIV_vs_FX4_EQUIV", "FX1_EQUIV_EXACT_EXEC", "FX4_EQUIV_DIRECT_WORLD"),
        ("FX1_C2_vs_FX3_C2", "FX1_C2_EXACT_EXEC", "FX3_C2_LEARNED_BOTH"),
        ("FX1_C2_vs_FX4_C2", "FX1_C2_EXACT_EXEC", "FX4_C2_DIRECT_WORLD"),
        ("FX1_C4_vs_FX4_C4", "FX1_C4_EXACT_EXEC", "FX4_C4_DIRECT_WORLD"),
        ("FX0_vs_FX2", "FX0_EXACT_EXACT", "FX2_EXACT_LEARNED_EXEC"),
    ]:
        vec_a = by_cell_s0[c_a]["_ok_l1"] + by_cell_s0[c_a]["_ok_d5"]
        vec_b = by_cell_s0[c_b]["_ok_l1"] + by_cell_s0[c_b]["_ok_d5"]
        comparisons[pair_lbl] = _paired_bootstrap_diff(vec_a, vec_b)

    clean_rows = [{k: v for k, v in r.items() if not k.startswith("_")} for r in raw_rows]
    (AE02_ROOT / "manifests" / "FUNCTIONAL-FACTORIAL-RAW-OBSERVATIONS.json").write_text(
        json.dumps({"schema": "ae02.functional_factorial/1", "rows": clean_rows}, indent=2), encoding="utf-8"
    )
    (AE02_ROOT / "manifests" / "GATE-II-COMPOSITION-DISPOSITION.json").write_text(
        json.dumps({
            "schema": "ae02.gate_ii_disposition/1",
            "thresholds": {"select_l1_min": GATE_II_MIN_COMP, "select_l2_min": GATE_II_MIN_COND, "depth5_8_min": 0.80},
            "records": gate_ii,
            "paired_bootstrap_comparisons": comparisons,
        }, indent=2),
        encoding="utf-8",
    )
    return {"gate_ii": gate_ii, "comparisons": comparisons}


def verify_ft13_noncommutative_on_saved_ckpts() -> Dict[str, Any]:
    """Run targeted non-commutative 2-clause overlapping probe `F(0,1); G(1,2)` vs `G(1,2); F(0,1)`
    on saved `FX0` and `FX1_EQUIV` (all 3 seeds) without re-training.
    """
    vocab = AE02Vocabulary()
    dev = "cuda" if torch.cuda.is_available() else "cpu"
    from .hosts_and_continuity import _make_synthetic_ep
    # Build 40 overlapping non-commutative episodes: F=SWAP(0,1), G=MOVE(1,2) -> GoF([1,2,3,4])=[2,0,1,4], FoG([1,2,3,4])=[0,1,2,4]
    fwd_eps, rev_eps = [], []
    for i in range(40):
        init = [1 + (i % 6), 1 + ((i + 1) % 6), 1 + ((i + 2) % 6), 1 + ((i + 3) % 6)]
        # Make slot 0 and 1 distinct so SWAP + MOVE never commute
        if init[0] == init[1]:
            init[1] = 1 + (init[0] % 6)
        # Forward: F=SWAP(0,1), G=MOVE(1->2) -> out[0]=init[1], out[1]=0, out[2]=init[0]
        exp_fwd = [init[1], 0, init[0], init[3]]
        sup = [
            (0, "av_flim", [0, 1], [1, 2, 3, 4], [2, 1, 3, 4], "LAWFUL_OBSERVED"),
            (0, "av_flim", [0, 1], [5, 0, 2, 1], [0, 5, 2, 1], "LAWFUL_OBSERVED"),
            (0, "bv_gorp", [1, 2], [1, 2, 3, 4], [1, 0, 2, 4], "LAWFUL_OBSERVED"),
            (0, "bv_gorp", [1, 2], [4, 6, 1, 2], [4, 0, 6, 2], "LAWFUL_OBSERVED"),
        ]
        ef = _make_synthetic_ep(f"ft13_f_{i}", sup, "av_flim", [0, 1], init, exp_fwd, extra_verbs=["av_flim", "bv_gorp"])
        ef["query"]["parsed_hint_d3_ast"]["clauses"].append({
            "condition": {"kind": "always"},
            "action": {"verb": "bv_gorp", "args": [1, 2], "negated": False},
            "otherwise": None,
        })
        er = json.loads(json.dumps(ef))
        c_list = er["query"]["parsed_hint_d3_ast"]["clauses"]
        er["query"]["parsed_hint_d3_ast"]["clauses"] = [c_list[1], c_list[0]]
        fwd_eps.append(ef)
        rev_eps.append(er)

    out_summary = {}
    for label, organ_id, fx_mode, seed in [
        ("FX0_EXACT_EXACT", "C6_EXACT_HYP", "FX0", 20261207),
        ("FX1_EQUIV_EXACT_EXEC", "C7_EQUIV_EDGE", "FX1", 20261207),
        ("FX1_EQUIV_EXACT_EXEC", "C7_EQUIV_EDGE", "FX1", 20261208),
        ("FX1_EQUIV_EXACT_EXEC", "C7_EQUIV_EDGE", "FX1", 20261209),
    ]:
        if organ_id == "C6_EXACT_HYP":
            m = SemanticMemoryOrgan("C6_EXACT_HYP", executor_mode="FX1", key_mode="episode_local").to(dev)
        else:
            ckpt = AE02_CKPT_DIR / f"{organ_id}__{fx_mode}__episode_local__s{seed}.pt"
            m = EquivariantEdgeOrgan(edge_dim=24, executor_mode="FX1", key_mode="episode_local").to(dev)
            m.load_state_dict(torch.load(ckpt, map_location=dev))
        m.eval()
        rf = execute_ast_batch(m, fwd_eps, vocab=vocab, device=dev, factorial_mode=fx_mode)
        rr = execute_ast_batch(m, rev_eps, vocab=vocab, device=dev, factorial_mode=fx_mode)
        out_summary[f"{label}__s{seed}"] = {"fwd_acc": rf["acc"], "rev_against_fwd_target_acc": rr["acc"]}

    # Patch raw rows in FUNCTIONAL-FACTORIAL-RAW-OBSERVATIONS.json with overlapping FT13 result
    raw_p = AE02_ROOT / "manifests" / "FUNCTIONAL-FACTORIAL-RAW-OBSERVATIONS.json"
    raw_doc = json.loads(raw_p.read_text(encoding="utf-8"))
    for row in raw_doc["rows"]:
        k = f"{row['cell']}__s{row['seed']}"
        if k in out_summary:
            row["ft"]["FT13_overlapping_noncommutative"] = out_summary[k]
    raw_p.write_text(json.dumps(raw_doc, indent=2), encoding="utf-8")
    print("FT13 OVERLAPPING NON-COMMUTATIVE:", out_summary)
    return out_summary


if __name__ == "__main__":
    if "--ft13-only" in __import__("sys").argv:
        verify_ft13_noncommutative_on_saved_ckpts()
    else:
        run_functional_factorial_and_gate_ii()
