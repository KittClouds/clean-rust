"""AE-02C & AE-02B Evaluation Metrics (strictly separated denominators + paired C_pair bootstrap)
and Gate I training/evaluation pipeline across C0..C6 x 3 paired seeds on GPU.
"""

from __future__ import annotations

import json
import math
import random
import statistics
import time
from collections import defaultdict
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any, Dict, List, Mapping, Optional, Sequence, Tuple

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

from .common import AE02_CKPT_DIR, AE02_OPEN_POP_DIR, AE02_ROOT, load_jsonl
from .counterfactual_suite import build_ct00_to_ct15_benchmark
from .encoding import AE02Vocabulary, MAX_CONTAINERS, N_SYM_CLASSES, collate_ae02_batch
from .organs import ExactCoordinateExecutor, SemanticMemoryOrgan

SEEDS_3 = (20261207, 20261208, 20261209)


def _set_seed(seed: int) -> None:
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(seed)


def compute_organ_loss(preds: Mapping[str, Any], batch: Mapping[str, Any], *, use_coord_loss: bool = True) -> torch.Tensor:
    w_logits = preds["world_logits"]  # [B, C, 7]
    B, C, K = w_logits.shape
    c_mask = batch["query_container_mask"] * batch["target_has_world"].unsqueeze(-1)
    ce_w = F.cross_entropy(w_logits.view(B * C, K), batch["target_world"].view(B * C), reduction="none").view(B, C)
    loss_world = (ce_w * c_mask).sum() / c_mask.sum().clamp(min=1.0)
    if float(batch["target_has_world"].sum().item()) == 0.0:
        loss_world = loss_world * 0.0

    # Local formal coordinate supervision ONLY on identifiable single-clause L0/L1 examples where args map cleanly
    loss_coord = torch.tensor(0.0, device=w_logits.device)
    if use_coord_loss and preds["local_coord_logits"].requires_grad:
        has_sc = batch["target_has_source_coords"] * (batch["query_n_clauses"] == 1).float()
        if float(has_sc.sum().item()) > 0.0:
            # Map global target_source_coords [B, C] -> local formal coords [B, 4] matching query_args
            q_args = batch["query_args"]  # [B, 4]
            t_glob = batch["target_source_coords"]  # [B, C]
            l_tgt = torch.zeros((B, 4), dtype=torch.long, device=w_logits.device)
            l_msk = torch.zeros((B, 4), dtype=torch.float32, device=w_logits.device)
            for r in range(4):
                ar = q_args[:, r]
                ok_r = (ar >= 0) & (ar < C) & (has_sc > 0.5)
                if not bool(ok_r.any()):
                    continue
                g_src = torch.gather(t_glob, 1, ar.clamp(0, C - 1).unsqueeze(-1)).squeeze(-1)  # 0=Empty or 1..C
                # Convert global src (1..C) -> local formal index (1..4) if matches one of q_args[b, 0..3]
                local_val = torch.zeros((B,), dtype=torch.long, device=w_logits.device)
                valid_map = g_src == 0
                for c_in in range(4):
                    match_c = (g_src > 0) & (g_src == (q_args[:, c_in] + 1)) & (q_args[:, c_in] >= 0)
                    local_val = torch.where(match_c, torch.full_like(local_val, c_in + 1), local_val)
                    valid_map = valid_map | match_c
                l_tgt[:, r] = local_val
                l_msk[:, r] = (ok_r & valid_map).float()
            if float(l_msk.sum().item()) > 0.0:
                ce_c = F.cross_entropy(preds["local_coord_logits"].view(B * 4, 5), l_tgt.view(B * 4), reduction="none").view(B, 4)
                loss_coord = (ce_c * l_msk).sum() / l_msk.sum().clamp(min=1.0)

    rel_m = batch["target_has_rel"]
    ce_r = F.cross_entropy(preds["rel_logits"], batch["target_rel"], reduction="none")
    loss_rel = (ce_r * rel_m).sum() / rel_m.sum().clamp(min=1.0)
    if float(rel_m.sum().item()) == 0.0:
        loss_rel = loss_rel * 0.0

    loss_abs = F.binary_cross_entropy_with_logits(preds["abstain_logit"].squeeze(-1), batch["target_abstain"])
    return loss_world + 1.5 * loss_coord + 0.5 * loss_rel + 0.25 * loss_abs


@torch.no_grad()
def evaluate_separated_metrics(
    model: SemanticMemoryOrgan,
    episodes: Sequence[Mapping[str, Any]],
    *,
    vocab: AE02Vocabulary,
    device: str = "cpu",
    override_mem_aux: Optional[Mapping[str, Any]] = None,
    unkeyed_ablation: bool = False,
    precollated_batch: Optional[Mapping[str, Any]] = None,
) -> Dict[str, Any]:
    """Evaluate cleanly with strict denominator separation (world-only, relational-only, conflict, C_pair)."""
    model.eval()
    batch = precollated_batch if precollated_batch is not None else collate_ae02_batch(episodes, vocab=vocab, lexical_mode=model.key_mode, include_targets=True, device=device)
    preds = model(batch, override_mem_aux=override_mem_aux, unkeyed_ablation=unkeyed_ablation) if model.organ_id != "C0_AE01" else model(batch)

    w_probs = torch.softmax(preds["world_logits"], dim=-1).clamp(min=1e-6, max=1.0 - 1e-6)
    w_pred = w_probs.argmax(dim=-1).cpu().numpy()
    w_probs_np = w_probs.cpu().numpy()
    rel_pred = preds["rel_logits"].argmax(dim=-1).cpu().numpy()
    abs_probs = torch.sigmoid(preds["abstain_logit"].squeeze(-1)).cpu().numpy()

    world_ok_by_idx: Dict[int, bool] = {}
    pred_vec_by_idx: Dict[int, List[int]] = {}
    rel_hits = 0
    rel_total = 0
    conflict_abstain_hits = 0
    conflict_total = 0
    nll_sum = 0.0
    nll_cnt = 0

    for b, ep in enumerate(episodes):
        nc = int(ep["n_containers"])
        ev = ep["evaluator_only"]
        exps = ev.get("expected_world_states") or []
        p_vec = w_pred[b, :nc].tolist()
        pred_vec_by_idx[b] = p_vec
        has_conf = any(s.get("source_authority") == "CONFLICT" for s in ep["support_events"])
        if has_conf:
            conflict_total += 1
            if abs_probs[b] >= 0.5:
                conflict_abstain_hits += 1
        elif exps and ep["query"]["query_kind"] == "EXECUTION":
            world_ok_by_idx[b] = any(p_vec == list(w[:nc]) for w in exps)
            y_ref = exps[0][:nc]
            for c in range(nc):
                nll_sum += -math.log(float(w_probs_np[b, c, int(y_ref[c])]))
                nll_cnt += 1
        if ep["query"]["query_kind"] == "RELATIONAL" and ev.get("expected_relational_label") is not None:
            rel_total += 1
            lbl_map = {"ENTAILED": 0, "CONTRADICTED": 1, "UNKNOWN": 2}
            if int(rel_pred[b]) == lbl_map[ev["expected_relational_label"]]:
                rel_hits += 1

    # Paired contrasting twin metric C_pair over complete twin pairs
    pair_map: Dict[str, Dict[str, int]] = defaultdict(dict)
    for b, ep in enumerate(episodes):
        gid = ep.get("pair_group_id")
        role = ep.get("pair_role")
        if gid and role and b in world_ok_by_idx:
            pair_map[gid][role] = b

    pair_both_ok = []
    pair_switch_ok = 0
    pair_invariant = 0
    pair_wrong_switch = 0
    pair_both_wrong = 0
    n_pairs = 0

    for gid, d in sorted(pair_map.items()):
        if "twin_A" not in d or "twin_B" not in d:
            continue
        ia, ib = d["twin_A"], d["twin_B"]
        n_pairs += 1
        oka, okb = world_ok_by_idx[ia], world_ok_by_idx[ib]
        pa, pb = pred_vec_by_idx[ia], pred_vec_by_idx[ib]
        pair_both_ok.append(1.0 if (oka and okb) else 0.0)
        if pa == pb:
            pair_invariant += 1
        elif oka and okb:
            pair_switch_ok += 1
        elif oka or okb:
            pair_wrong_switch += 1
        else:
            pair_both_wrong += 1

    boot = {"mean": 0.0, "ci95_low": 0.0, "ci95_high": 0.0, "n_pairs": n_pairs}
    if pair_both_ok:
        arr = np.asarray(pair_both_ok, dtype=np.float64)
        rng = np.random.default_rng(20261207)
        idx = rng.integers(0, len(arr), size=(2000, len(arr)))
        means = arr[idx].mean(axis=1)
        lo, hi = np.percentile(means, [2.5, 97.5])
        boot = {"mean": float(arr.mean()), "ci95_low": float(lo), "ci95_high": float(hi), "n_pairs": len(arr)}

    exec_vals = list(world_ok_by_idx.values())
    return {
        "n_episodes_total": len(episodes),
        "world_exec_only_n": len(exec_vals),
        "world_exec_only_acc": round(sum(exec_vals) / max(1, len(exec_vals)), 4),
        "clipped_nll_exec_only": round(nll_sum / max(1, nll_cnt), 4),
        "rel_n": rel_total,
        "rel_tristate_acc": round(rel_hits / max(1, rel_total), 4),
        "conflict_n": conflict_total,
        "conflict_abstain_rate": round(conflict_abstain_hits / max(1, conflict_total), 4),
        "c_pair": {
            "n_pairs": n_pairs,
            "both_correct_rate": round(boot["mean"], 4),
            "ci95_low": round(boot["ci95_low"], 4),
            "ci95_high": round(boot["ci95_high"], 4),
            "correct_directional_switch_rate": round(pair_switch_ok / max(1, n_pairs), 4),
            "invariant_prediction_rate": round(pair_invariant / max(1, n_pairs), 4),
            "incorrect_switch_rate": round(pair_wrong_switch / max(1, n_pairs), 4),
            "both_wrong_rate": round(pair_both_wrong / max(1, n_pairs), 4),
        },
        "world_ok_vector": [int(world_ok_by_idx[k]) for k in sorted(world_ok_by_idx)],
    }


def train_organ_run(
    organ_id: str,
    *,
    executor_mode: str,
    key_mode: str,
    seed: int,
    train_eps: Sequence[Mapping[str, Any]],
    vocab: AE02Vocabulary,
    epochs: int = 24,
    batch_size: int = 256,
    lr: float = 3e-3,
    disable_plastic: bool = False,
    fixed_plastic: bool = False,
    include_equality_matrix: bool = True,
    precollated_train: Optional[Mapping[str, Any]] = None,
) -> Tuple[SemanticMemoryOrgan, Dict[str, Any]]:
    _set_seed(seed)
    dev = "cuda" if torch.cuda.is_available() else "cpu"
    model = SemanticMemoryOrgan(
        organ_id,
        width=64,
        vocab_size=vocab.vocab_size,
        executor_mode=executor_mode,
        key_mode=key_mode,
        disable_plastic=disable_plastic,
        fixed_plastic=fixed_plastic,
        include_equality_matrix=include_equality_matrix,
    ).to(dev)
    trainable = [p for p in model.parameters() if p.requires_grad]
    n_params = sum(p.numel() for p in trainable)

    if len(trainable) == 0 or organ_id == "C6_EXACT_HYP":
        return model, {"seed": seed, "n_params": n_params, "wall_s": 0.0, "final_loss": 0.0, "peak_vram_mib": 0.0}

    t0 = time.perf_counter()
    if torch.cuda.is_available():
        torch.cuda.reset_peak_memory_stats()

    full_train = precollated_train if precollated_train is not None else collate_ae02_batch(train_eps, vocab=vocab, lexical_mode=key_mode, include_targets=True, device=dev)
    N = len(train_eps)
    opt = torch.optim.AdamW(trainable, lr=lr, weight_decay=1e-2)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=max(1, epochs))
    use_coord = (organ_id != "C0_AE01") and (executor_mode in ("FX1", "FX3"))
    last_loss = 0.0

    model.train()
    for _ in range(epochs):
        perm = torch.randperm(N, device=dev)
        ep_loss = 0.0
        steps = 0
        for st in range(0, N, batch_size):
            idx = perm[st : st + batch_size]
            sub = {k: (v.index_select(0, idx) if isinstance(v, torch.Tensor) else [v[i] for i in idx.tolist()]) for k, v in full_train.items()}
            opt.zero_grad(set_to_none=True)
            preds = model(sub)
            loss = compute_organ_loss(preds, sub, use_coord_loss=use_coord)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(trainable, 1.0)
            opt.step()
            ep_loss += float(loss.item())
            steps += 1
        sched.step()
        last_loss = ep_loss / max(1, steps)

    wall = time.perf_counter() - t0
    vram = float(torch.cuda.max_memory_allocated() / (1024**2)) if torch.cuda.is_available() else 0.0
    model.eval()
    return model, {
        "seed": seed,
        "n_params": n_params,
        "wall_s": round(wall, 3),
        "final_loss": round(last_loss, 5),
        "peak_vram_mib": round(vram, 2),
    }


def run_gate_i_and_organs() -> Dict[str, Any]:
    vocab = AE02Vocabulary()
    train_eps = load_jsonl(AE02_OPEN_POP_DIR / "ae02_train.jsonl")
    dev_eps = load_jsonl(AE02_OPEN_POP_DIR / "ae02_dev.jsonl")
    sel_eps = load_jsonl(AE02_OPEN_POP_DIR / "ae02_select.jsonl")
    stress_eps = load_jsonl(AE02_OPEN_POP_DIR / "ae02_stress.jsonl")

    ct_suite = build_ct00_to_ct15_benchmark(dev_eps, stress_eps)
    AE02_CKPT_DIR.mkdir(parents=True, exist_ok=True)

    # Roster covering C0..C6 + C5 controls + attribution controls (RAW no-eq-matrix & hash64)
    roster = [
        ("C0_AE01", "FX4", "hash64", False, False, True, SEEDS_3),
        ("C1_KEYED_EVIDENCE", "FX1", "episode_local", False, False, True, SEEDS_3),
        ("C2_TYPED_NONLINEAR", "FX1", "episode_local", False, False, True, SEEDS_3),
        ("C3_BILINEAR", "FX1", "episode_local", False, False, True, SEEDS_3),
        ("C4_TENSOR_PRODUCT", "FX1", "episode_local", False, False, True, SEEDS_3),
        ("C5_KEYED_PLASTIC", "FX1", "episode_local", False, False, True, SEEDS_3),
        ("C5_KEYED_PLASTIC_FIXED", "FX1", "episode_local", False, True, True, (20261207,)),
        ("C5_KEYED_PLASTIC_ZERO", "FX1", "episode_local", True, False, True, (20261207,)),
        ("C6_EXACT_HYP", "FX1", "episode_local", False, False, True, (20261207,)),
        ("C6_LEARNED_HYP", "FX1", "episode_local", False, False, True, SEEDS_3),
        ("C2_TYPED_NONLINEAR_FX4", "FX4", "episode_local", False, False, True, SEEDS_3),
        ("C4_TENSOR_PRODUCT_FX4", "FX4", "episode_local", False, False, True, SEEDS_3),
        ("C2_TYPED_NONLINEAR_RAW_OBS", "FX1", "episode_local", False, False, False, (20261207,)),
        ("C2_TYPED_NONLINEAR_HASH64", "FX1", "hash64", False, False, True, (20261207,)),
    ]

    dev_l0 = [e for e in dev_eps if e["level"] == "L0"]
    sel_l0 = [e for e in sel_eps if e["level"] == "L0"]
    sel_l1 = [e for e in sel_eps if e["level"] == "L1"]

    run_dev = "cuda" if torch.cuda.is_available() else "cpu"
    ct_00_01 = ct_suite["CT00_original"] + ct_suite["CT01_meaning_permutation"]
    collated_cache: Dict[str, Dict[str, Any]] = {}
    for km in ("hash64", "episode_local"):
        collated_cache[km] = {
            "train": collate_ae02_batch(train_eps, vocab=vocab, lexical_mode=km, include_targets=True, device=run_dev),
            "dev_l0": collate_ae02_batch(dev_l0, vocab=vocab, lexical_mode=km, include_targets=True, device=run_dev),
            "sel_l0": collate_ae02_batch(sel_l0, vocab=vocab, lexical_mode=km, include_targets=True, device=run_dev),
            "sel_l1": collate_ae02_batch(sel_l1, vocab=vocab, lexical_mode=km, include_targets=True, device=run_dev),
            "ct_00_01": collate_ae02_batch(ct_00_01, vocab=vocab, lexical_mode=km, include_targets=True, device=run_dev),
            "ct": {
                cname: collate_ae02_batch(ceps, vocab=vocab, lexical_mode=km, include_targets=True, device=run_dev)
                for cname, ceps in ct_suite.items()
                if cname != "CT15_state_exchange_pairs_meta" and ceps
            },
        }

    results = []
    grouped: Dict[str, List[Dict[str, Any]]] = defaultdict(list)
    gate_i_records = []

    for label, exec_m, key_m, d_pl, f_pl, inc_eq, seeds in roster:
        base_id = (
            "C5_KEYED_PLASTIC" if label.startswith("C5_KEYED_PLASTIC") else
            ("C2_TYPED_NONLINEAR" if label.startswith("C2_TYPED_NONLINEAR") else
             ("C4_TENSOR_PRODUCT" if label.startswith("C4_TENSOR_PRODUCT") else label))
        )
        cc = collated_cache[key_m]
        for seed in seeds:
            model, tr_stat = train_organ_run(
                base_id,
                executor_mode=exec_m,
                key_mode=key_m,
                seed=seed,
                train_eps=train_eps,
                vocab=vocab,
                epochs=24,
                batch_size=256,
                lr=3e-3,
                disable_plastic=d_pl,
                fixed_plastic=f_pl,
                include_equality_matrix=inc_eq,
                precollated_train=cc["train"],
            )
            ckpt_name = f"{label}__{exec_m}__{key_m}__s{seed}.pt"
            torch.save(model.state_dict(), AE02_CKPT_DIR / ckpt_name)
            eval_dev = str(next(model.parameters()).device)

            dev_l0_m = evaluate_separated_metrics(model, dev_l0, vocab=vocab, device=eval_dev, precollated_batch=cc["dev_l0"])
            sel_l0_m = evaluate_separated_metrics(model, sel_l0, vocab=vocab, device=eval_dev, precollated_batch=cc["sel_l0"])
            sel_l1_m = evaluate_separated_metrics(model, sel_l1, vocab=vocab, device=eval_dev, precollated_batch=cc["sel_l1"])

            # For primary seed, evaluate CT00..CT15 interventions + CT15 state exchange + unkeyed attribution
            ct_eval = {}
            if seed == 20261207:
                for cname, ceps in ct_suite.items():
                    if cname == "CT15_state_exchange_pairs_meta" or not ceps:
                        continue
                    cm = evaluate_separated_metrics(model, ceps, vocab=vocab, device=eval_dev, precollated_batch=cc["ct"][cname])
                    ct_eval[cname] = {
                        "world_exec_only_acc": cm["world_exec_only_acc"],
                        "conflict_abstain_rate": cm["conflict_abstain_rate"],
                        "n": len(ceps),
                    }
                # Paired C_pair over CT00+CT01
                m_ct01 = evaluate_separated_metrics(model, ct_00_01, vocab=vocab, device=eval_dev, precollated_batch=cc["ct_00_01"])
                ct_eval["CT00_CT01_C_pair"] = m_ct01["c_pair"]
                if label in ("C1_KEYED_EVIDENCE", "C2_TYPED_NONLINEAR"):
                    unkeyed_m = evaluate_separated_metrics(model, sel_l0, vocab=vocab, device=eval_dev, unkeyed_ablation=True, precollated_batch=cc["sel_l0"])
                    ct_eval["unkeyed_attribution_ablation"] = unkeyed_m["c_pair"]
                # CT15 Causal State Exchange: feed twin_B's acquired memory into twin_A's query!
                if base_id != "C0_AE01":
                    model.eval()
                    b_a = cc["ct"]["CT00_original"]
                    b_b = cc["ct"]["CT01_meaning_permutation"]
                    _, mem_b = model.acquire_representation(b_b)
                    out_swapped = model(b_a, override_mem_aux=mem_b)
                    pred_swapped = out_swapped["world_logits"].argmax(dim=-1).cpu().numpy()
                    match_b_target = 0
                    match_a_target = 0
                    for idx_i, (epA, epB) in enumerate(zip(ct_suite["CT00_original"], ct_suite["CT01_meaning_permutation"])):
                        nc = int(epA["n_containers"])
                        pv = pred_swapped[idx_i, :nc].tolist()
                        if pv == epB["evaluator_only"]["expected_world_states"][0][:nc]:
                            match_b_target += 1
                        if pv == epA["evaluator_only"]["expected_world_states"][0][:nc]:
                            match_a_target += 1
                    ct_eval["CT15_acquired_state_exchange"] = {
                        "n_pairs": len(ct_suite["CT00_original"]),
                        "swapped_predicts_B_outcome_rate": round(match_b_target / max(1, len(ct_suite["CT00_original"])), 4),
                        "swapped_keeps_A_outcome_rate": round(match_a_target / max(1, len(ct_suite["CT00_original"])), 4),
                    }

            row = {
                "label": label,
                "organ_id": base_id,
                "executor_mode": exec_m,
                "key_mode": key_m,
                "seed": seed,
                "checkpoint_name": ckpt_name,
                "train_stats": tr_stat,
                "dev_l0": dev_l0_m,
                "select_l0": sel_l0_m,
                "select_l1_unseen_comp": sel_l1_m,
                "ct_suite_summary": ct_eval,
            }
            # Remove bulky per-ep vectors before storing
            row["dev_l0"].pop("world_ok_vector", None)
            row["select_l0"].pop("world_ok_vector", None)
            row["select_l1_unseen_comp"].pop("world_ok_vector", None)
            results.append(row)
            grouped[f"{label}__{exec_m}"].append(row)
            print(
                f"ORGAN {label:25s} ({exec_m}) s{seed}: "
                f"SEL_L0 C_pair={sel_l0_m['c_pair']['both_correct_rate']:.4f} "
                f"[{sel_l0_m['c_pair']['ci95_low']:.4f},{sel_l0_m['c_pair']['ci95_high']:.4f}] | "
                f"inv={sel_l0_m['c_pair']['invariant_prediction_rate']:.4f} | "
                f"SEL_L1={sel_l1_m['world_exec_only_acc']:.4f}"
            )

    # Evaluate Gate I criteria cleanly per mechanism group (>=3 seeds + C_pair >= 0.90 + lower95 >= 0.85)
    for grp_key, grp in grouped.items():
        pairs_rates = [g["select_l0"]["c_pair"]["both_correct_rate"] for g in grp]
        ci_lows = [g["select_l0"]["c_pair"]["ci95_low"] for g in grp]
        mean_pair = statistics.mean(pairs_rates)
        min_ci_lo = min(ci_lows)
        learned_ok = (len(grp) >= 3) or ("EXACT" in grp_key)
        gate_pass = (mean_pair >= 0.90) and (min_ci_lo >= 0.85) and learned_ok
        gate_i_records.append({
            "specimen_group": grp_key,
            "n_seeds": len(grp),
            "per_seed_c_pair": pairs_rates,
            "per_seed_ci95_low": ci_lows,
            "mean_c_pair": round(mean_pair, 4),
            "min_seed_ci95_low": round(min_ci_lo, 4),
            "per_seed_select_l1": [g["select_l1_unseen_comp"]["world_exec_only_acc"] for g in grp],
            "gate_i_status": "PASS" if gate_pass else "FAIL_NOT_ADMITTED",
        })

    (AE02_ROOT / "manifests" / "CORRESPONDENCE-RAW-OBSERVATIONS.json").write_text(
        json.dumps({"schema": "ae02.correspondence_organs/1", "rows": results}, indent=2), encoding="utf-8"
    )
    (AE02_ROOT / "manifests" / "GATE-I-CORRESPONDENCE-DISPOSITION.json").write_text(
        json.dumps({"schema": "ae02.gate_i_disposition/1", "precommitted_pair_min": 0.90, "precommitted_ci95_min": 0.85, "records": gate_i_records}, indent=2),
        encoding="utf-8",
    )
    return {"rows": results, "gate_i": gate_i_records}


if __name__ == "__main__":
    run_gate_i_and_organs()
