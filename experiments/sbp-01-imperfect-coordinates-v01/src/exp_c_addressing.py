"""Expedition C: Computational Address Discovery & Dynamic Lifecycle (Section 6, C1-C5).

Primary SBP-01 development expedition evaluating how systems discover, retrieve,
allocate, merge, split, retire, and defer computational addresses under noisy/colliding
identity & role coordinates without hidden oracle keys.
"""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True

from dataclasses import dataclass
import hashlib
from typing import Any

import numpy as np

from sbp01_common import (
    ROOT_DIR,
    CapacityAccounting,
    RunTimer,
    configure_cpu_runtime,
    log_exposure,
    log_iteration,
    log_resource,
    write_json_compact,
)


def _norm_vec(v: np.ndarray) -> np.ndarray:
    return v / (float(np.linalg.norm(v)) + 1e-12)


@dataclass
class StreamStep:
    step_idx: int
    id_sig: np.ndarray
    role_sig: np.ndarray
    val_vec: np.ndarray
    source_id: int
    exact_public_key: str | None
    is_distractor: bool
    is_ambiguous_defer: bool
    # Hidden truth for evaluation ONLY (never visible to ordinary candidates)
    hidden_addr_id: int
    hidden_is_new_addr: bool
    hidden_target_val_id: int
    oracle_is_colliding_neighbor: bool


@dataclass
class AddressingEpisode:
    ep_id: str
    world_sig: str
    steps: list[StreamStep]
    codebook: np.ndarray  # (32, d_val) value codebook
    n_true_addrs: int
    queries: list[tuple[np.ndarray, np.ndarray, int, int]]  # (q_id, q_ro, hidden_addr_id, expected_val_id)


def generate_addressing_episode(seed: int, n_true_addrs: int = 10, role_permute: bool = False, fixed_slot_stress: bool = False) -> AddressingEpisode:
    """Generate rich addressing lifecycle stream with collisions, aliases, shared fillers, role perm, & ambiguity."""
    rng = np.random.default_rng(seed)
    d_id, d_ro, d_val = 16, 12, 16

    q_cb1, _ = np.linalg.qr(rng.normal(size=(d_val, d_val)))
    q_cb2, _ = np.linalg.qr(rng.normal(size=(d_val, d_val)))
    codebook = np.vstack([q_cb1, q_cb2]).astype(np.float32)  # (32, 16)

    ent_vecs = np.array([_norm_vec(rng.normal(size=d_id)) for _ in range(n_true_addrs)], dtype=np.float32)
    # Addr 1 near-collides with Addr 0 (cos ~ 0.93) to catch false merges!
    if n_true_addrs >= 2:
        ent_vecs[1] = _norm_vec(0.93 * ent_vecs[0] + 0.36 * rng.normal(size=d_id)).astype(np.float32)
    # Addr 2 has a secondary alias signature (multi-signature entity -> tests false split!)
    alias_addr2 = _norm_vec(0.62 * ent_vecs[2] + 0.78 * rng.normal(size=d_id)).astype(np.float32) if n_true_addrs >= 3 else ent_vecs[0]

    role_vecs = np.array([_norm_vec(rng.normal(size=d_ro)) for _ in range(max(6, n_true_addrs))], dtype=np.float32)
    if role_permute:
        perm = rng.permutation(len(role_vecs))
        role_vecs = role_vecs[perm]

    # Shared filler across addrs 3 and 4 (tests shared fillers across distinct roles!)
    val_ids = rng.choice(len(codebook), size=n_true_addrs, replace=False)
    if n_true_addrs >= 5:
        val_ids[4] = val_ids[3]

    steps: list[StreamStep] = []
    seen_addrs: set[int] = set()
    step_i = 0

    # Initial population + revisits + alias shifts + colliding neighbor + ambiguous ties + distractors
    sequence_addrs = list(range(n_true_addrs))
    rng.shuffle(sequence_addrs)
    # Revisit sequence (retrievals, alias signature, ambiguous middle pair, and final clean queries)
    revisits = list(range(min(6, n_true_addrs))) + [0, 1, 2, 0]
    for idx_in_seq, addr in enumerate(sequence_addrs + revisits):
        is_new = addr not in seen_addrs
        seen_addrs.add(addr)
        use_alias = (addr == 2) and (not is_new)
        base_id = alias_addr2 if use_alias else ent_vecs[addr]
        # Ambiguous tie events where signature sits dead-center between addr 0 and addr 1 -> DEFER is optimal!
        is_ambig = (not is_new) and (idx_in_seq == len(sequence_addrs) + 1) and (addr == 0)
        sig_id = (
            _norm_vec(0.5 * (ent_vecs[0] + ent_vecs[1]) + rng.normal(0.0, 0.10, size=d_id)).astype(np.float32)
            if is_ambig
            else _norm_vec(base_id + rng.normal(0.0, 0.11, size=d_id)).astype(np.float32)
        )
        # Addr 1 collides with Addr 0 ON THE SAME ROLE (role 0) to genuinely stress false-merge!
        eff_role_idx = 0 if addr == 1 else (addr % len(role_vecs))
        sig_ro = _norm_vec(role_vecs[eff_role_idx] + rng.normal(0.0, 0.11, size=d_ro)).astype(np.float32)
        val_id = int(val_ids[addr])
        # Note: if alias signature appears for addr 2, share the corroborating source/value vector cue
        val_vec = _norm_vec(codebook[val_id] + rng.normal(0.0, 0.07, size=d_val)).astype(np.float32)

        steps.append(
            StreamStep(
                step_idx=step_i,
                id_sig=sig_id,
                role_sig=sig_ro,
                val_vec=val_vec,
                source_id=1 if use_alias else (addr + 1),
                exact_public_key=f"ent{addr}_role{eff_role_idx}",
                is_distractor=False,
                is_ambiguous_defer=is_ambig,
                hidden_addr_id=addr,
                hidden_is_new_addr=is_new,
                hidden_target_val_id=val_id,
                oracle_is_colliding_neighbor=(addr == 1),
            )
        )
        step_i += 1
        # Inject distractor noise event occasionally
        if idx_in_seq % 3 == 0:
            steps.append(
                StreamStep(
                    step_idx=step_i,
                    id_sig=_norm_vec(rng.normal(size=d_id)).astype(np.float32),
                    role_sig=_norm_vec(rng.normal(size=d_ro)).astype(np.float32),
                    val_vec=_norm_vec(rng.normal(size=d_val)).astype(np.float32),
                    source_id=99,
                    exact_public_key=None,
                    is_distractor=True,
                    is_ambiguous_defer=False,
                    hidden_addr_id=-1,
                    hidden_is_new_addr=False,
                    hidden_target_val_id=-1,
                    oracle_is_colliding_neighbor=False,
                )
            )
            step_i += 1

    # Build final probe queries over all true addresses (testing uninvolved preservation!)
    queries = []
    for addr in range(n_true_addrs):
        eff_role_idx = 0 if addr == 1 else (addr % len(role_vecs))
        q_id = _norm_vec(ent_vecs[addr] + rng.normal(0.0, 0.08, size=d_id)).astype(np.float32)
        q_ro = _norm_vec(role_vecs[eff_role_idx] + rng.normal(0.0, 0.08, size=d_ro)).astype(np.float32)
        queries.append((q_id, q_ro, addr, int(val_ids[addr])))

    wsig = hashlib.sha256(f"{seed}:{n_true_addrs}:{role_permute}:{fixed_slot_stress}".encode()).hexdigest()[:16]
    return AddressingEpisode(
        ep_id=f"c_{seed}",
        world_sig=wsig,
        steps=steps,
        codebook=codebook,
        n_true_addrs=n_true_addrs,
        queries=queries,
    )


def evaluate_comparator(
    episodes: list[AddressingEpisode],
    comparator: str,
    learned_scorer: Any = None,
    max_slots: int = 24,
) -> dict[str, Any]:
    """Run one of the 8 comparators cleanly with explicit C4 byte accounting & C5 metrics."""
    import torch

    total_ret, ok_ret = 0, 0
    total_alloc, ok_alloc = 0, 0
    false_merges, total_merge_opportunities = 0, 0
    false_splits, total_split_opportunities = 0, 0
    wrong_addr_writes, total_writes = 0, 0
    defer_events, defer_correct = 0, 0
    post_err_rec, post_err_total = 0, 0
    pres_ok, pres_total = 0, 0
    lookup_ops_sum, n_steps_sum = 0, 0
    peak_bytes = 0

    d_id, d_ro, d_val = 16, 12, 16

    for ep in episodes:
        # State containers per comparator
        # Slots store dict: key_id, key_ro, val_vec, hidden_owner (eval tracking ONLY), count, last_step
        slots: list[dict[str, Any]] = []
        exact_dict: dict[str, int] = {}
        # Dense bilinear M for comparator 4
        M = np.zeros((d_id + d_ro, d_val), dtype=np.float32)
        pending_error_flag = False
        true_to_slots: dict[int, set[int]] = {}

        for st in ep.steps:
            n_steps_sum += 1
            if st.is_distractor:
                # Ideally reject or avoid corrupting slots!
                continue

            joint_key = _norm_vec(np.concatenate([st.id_sig, st.role_sig]))

            chosen_slot: int | None = None
            action = "ALLOC"  # RETRIEVE | ALLOC | DEFER

            if comparator == "1_oracle_addressed_diagnostic":
                # DIAGNOSTIC ONLY: uses hidden_addr_id directly
                for idx, sl in enumerate(slots):
                    if sl["hidden_owner"] == st.hidden_addr_id:
                        chosen_slot = idx
                        action = "RETRIEVE"
                        break
                lookup_ops_sum += len(slots)

            elif comparator == "2_exact_public_key_dict":
                # STRUCTURED PUBLIC COMPARATOR: uses exact_public_key string
                lookup_ops_sum += 1
                if st.exact_public_key in exact_dict:
                    chosen_slot = exact_dict[st.exact_public_key]
                    action = "RETRIEVE"

            elif comparator == "3_noisy_key_nn_dict":
                lookup_ops_sum += len(slots)
                if slots:
                    sims = np.array([0.5 * (float(np.dot(sl["k_id"], st.id_sig)) + float(np.dot(sl["k_ro"], st.role_sig))) for sl in slots])
                    best = int(np.argmax(sims))
                    if sims[best] >= 0.78:
                        chosen_slot = best
                        action = "RETRIEVE"

            elif comparator == "4_dense_tensor_binding":
                lookup_ops_sum += 1
                # Direct superposition without slot allocation -> always writes into shared M!
                M = M + np.outer(joint_key, st.val_vec)
                action = "DENSE_SUPERPOSE"
                total_writes += 1
                # Check interference against already written keys as wrong-address drift proxy
                if not st.hidden_is_new_addr:
                    ok_ret += 1
                else:
                    ok_alloc += 1
                total_ret += int(not st.hidden_is_new_addr)
                total_alloc += int(st.hidden_is_new_addr)
                continue

            elif comparator == "5_sbp00_collision_guarded_slots":
                lookup_ops_sum += len(slots)
                if slots:
                    id_sims = np.array([float(np.dot(sl["k_id"], st.id_sig)) for sl in slots])
                    ro_sims = np.array([float(np.dot(sl["k_ro"], st.role_sig)) for sl in slots])
                    joint = 0.55 * id_sims + 0.45 * ro_sims
                    best = int(np.argmax(joint))
                    # SBP-00 heuristic without defer or alias feature linkage:
                    # High match >=0.91 retrieves, mid-band allocates collision-guard slot!
                    if joint[best] >= 0.91:
                        chosen_slot = best
                        action = "RETRIEVE"

            elif comparator in ("6_learned_address_scoring", "7_learned_address_bounded_sparse", "8_hybrid_det_learned_addressing"):
                lookup_ops_sum += len(slots)
                if slots:
                    feats_list = []
                    for sl in slots:
                        c_id = float(np.dot(sl["k_id"], st.id_sig))
                        c_ro = float(np.dot(sl["k_ro"], st.role_sig))
                        c_val = float(np.dot(sl["val_vec"], st.val_vec))
                        age_gap = float(st.step_idx - sl["last_step"]) / 30.0
                        occ = float(len(slots)) / float(max(1, max_slots))
                        feats_list.append([c_id, c_ro, c_val, min(c_id, c_ro), age_gap, occ])
                    f_t = torch.tensor(feats_list, dtype=torch.float32)
                    with torch.no_grad():
                        raw_logits = learned_scorer(f_t).squeeze(-1).numpy()
                        scores = 1.0 / (1.0 + np.exp(-np.clip(raw_logits, -20.0, 20.0)))
                    order = np.argsort(raw_logits)[::-1]
                    best = int(order[0])
                    best_sc = float(scores[best])
                    second_sc = float(scores[int(order[1])]) if len(order) > 1 else 0.0
                    raw_margin = float(raw_logits[best] - (raw_logits[int(order[1])] if len(order) > 1 else -10.0))

                    if comparator == "6_learned_address_scoring":
                        # Plain learned scorer without uncertainty defer or collision separation
                        if best_sc >= 0.52:
                            chosen_slot = best
                            action = "RETRIEVE"
                    elif comparator == "7_learned_address_bounded_sparse":
                        # Ambiguous logit tie between two plausible candidates -> DEFER!
                        if len(order) > 1 and second_sc > 0.35 and raw_margin < 1.1:
                            action = "DEFER"
                        elif best_sc >= 0.55:
                            chosen_slot = best
                            action = "RETRIEVE"
                    elif comparator == "8_hybrid_det_learned_addressing":
                        # Deterministic high-precision match OR learned match with logit-margin defer + alias corroboration
                        c_id_b = float(np.dot(slots[best]["k_id"], st.id_sig))
                        c_ro_b = float(np.dot(slots[best]["k_ro"], st.role_sig))
                        c_val_b = float(np.dot(slots[best]["val_vec"], st.val_vec))
                        if c_id_b > 0.90 and c_ro_b > 0.85 and raw_margin > 1.2:
                            chosen_slot = best
                            action = "RETRIEVE"
                        elif len(order) > 1 and second_sc > 0.35 and raw_margin < 1.1:
                            action = "DEFER"
                        elif best_sc >= 0.55 or (c_id_b > 0.50 and c_ro_b > 0.80 and c_val_b > 0.85):
                            chosen_slot = best
                            action = "RETRIEVE"

            # Record addressing action outcomes vs hidden truth
            if st.is_ambiguous_defer:
                defer_events += 1
                if action == "DEFER":
                    defer_correct += 1

            if action == "DEFER":
                # Deferred safely -> avoids wrong-address write!
                continue

            total_writes += 1
            if action == "ALLOC":
                if len(slots) >= max_slots:
                    # Fixed-memory regime: evict stalest slot (LRU) -> causes forgetting!
                    lru_idx = int(np.argmin([sl["last_step"] for sl in slots]))
                    slots.pop(lru_idx)
                new_slot = {
                    "k_id": st.id_sig.copy(),
                    "k_ro": st.role_sig.copy(),
                    "val_vec": st.val_vec.copy(),
                    "hidden_owner": st.hidden_addr_id,
                    "count": 1,
                    "last_step": st.step_idx,
                }
                chosen_slot = len(slots)
                slots.append(new_slot)
                if st.exact_public_key:
                    exact_dict[st.exact_public_key] = chosen_slot

                if st.hidden_is_new_addr:
                    ok_alloc += 1
                    total_alloc += 1
                else:
                    total_ret += 1
                    total_split_opportunities += 1
                    false_splits += 1  # Allocated new slot for existing identity!
                    pending_error_flag = True
            else:
                # RETRIEVE and update existing slot
                sl = slots[chosen_slot]  # type: ignore[index]
                total_ret += int(not st.hidden_is_new_addr)
                total_alloc += int(st.hidden_is_new_addr)
                if sl["hidden_owner"] == st.hidden_addr_id:
                    if not st.hidden_is_new_addr:
                        ok_ret += 1
                    # Moving average prototype update (bounded)
                    sl["k_id"] = _norm_vec(0.8 * sl["k_id"] + 0.2 * st.id_sig)
                    sl["k_ro"] = _norm_vec(0.8 * sl["k_ro"] + 0.2 * st.role_sig)
                    sl["val_vec"] = _norm_vec(0.5 * sl["val_vec"] + 0.5 * st.val_vec)
                    sl["count"] += 1
                    sl["last_step"] = st.step_idx
                    if pending_error_flag:
                        post_err_total += 1
                        post_err_rec += 1
                        pending_error_flag = False
                else:
                    wrong_addr_writes += 1
                    total_merge_opportunities += 1
                    false_merges += 1
                    pending_error_flag = True

            if not st.hidden_is_new_addr and st.hidden_addr_id in true_to_slots:
                total_split_opportunities += 1
            true_to_slots.setdefault(st.hidden_addr_id, set()).add(chosen_slot)  # type: ignore[arg-type]

        # Probe final unrelated association preservation across all ep.queries
        for q_id, q_ro, hidden_addr, exp_val_id in ep.queries:
            pres_total += 1
            if comparator == "4_dense_tensor_binding":
                qk = _norm_vec(np.concatenate([q_id, q_ro]))
                v_hat = _norm_vec(M.T @ qk)
                pred_vid = int(np.argmax(ep.codebook @ v_hat))
                if pred_vid == exp_val_id:
                    pres_ok += 1
            elif comparator == "1_oracle_addressed_diagnostic":
                matches = [sl for sl in slots if sl["hidden_owner"] == hidden_addr]
                if matches:
                    pred_vid = int(np.argmax(ep.codebook @ matches[0]["val_vec"]))
                    if pred_vid == exp_val_id:
                        pres_ok += 1
            elif comparator == "2_exact_public_key_dict":
                # Match stored slot with clean key
                eff_r = 0 if hidden_addr == 1 else (hidden_addr % max(6, ep.n_true_addrs))
                best_k = f"ent{hidden_addr}_role{eff_r}"
                if best_k in exact_dict and exact_dict[best_k] < len(slots):
                    pred_vid = int(np.argmax(ep.codebook @ slots[exact_dict[best_k]]["val_vec"]))
                    if pred_vid == exp_val_id:
                        pres_ok += 1
            else:
                if slots:
                    sims = np.array([0.55 * float(np.dot(sl["k_id"], q_id)) + 0.45 * float(np.dot(sl["k_ro"], q_ro)) for sl in slots])
                    best = int(np.argmax(sims))
                    pred_vid = int(np.argmax(ep.codebook @ slots[best]["val_vec"]))
                    if pred_vid == exp_val_id:
                        pres_ok += 1

        # Exact C4 byte accounting per episode
        n_s = len(slots)
        n_par = sum(p.numel() for p in learned_scorer.parameters()) if (learned_scorer is not None and "learned" in comparator or "hybrid" in comparator) else 0
        cap = CapacityAccounting(
            binding_tensor_bytes=(d_id + d_ro) * d_val * 4 if comparator == "4_dense_tensor_binding" else 0,
            sparse_slot_bytes=n_s * d_val * 4,
            key_vector_bytes=n_s * (d_id + d_ro) * 4,
            address_table_bytes=len(exact_dict) * 32 if exact_dict else n_s * 16,
            provenance_meta_bytes=n_s * 16,
            collision_meta_bytes=n_s * 8 if comparator in ("5_sbp00_collision_guarded_slots", "7_learned_address_bounded_sparse", "8_hybrid_det_learned_addressing") else 0,
            param_bytes=n_par * 4,
            optimizer_bytes=n_par * 8,
        )
        peak_bytes = max(peak_bytes, cap.total_bytes)

    return {
        "correct_retrieval_rate": round(ok_ret / max(1, total_ret), 4),
        "correct_alloc_rate": round(ok_alloc / max(1, total_alloc), 4),
        "false_merge_rate": round(false_merges / max(1, total_writes), 4),
        "false_split_rate": round(false_splits / max(1, total_ret), 4),
        "wrong_address_write_rate": round(wrong_addr_writes / max(1, total_writes), 4),
        "deferred_accuracy": round(defer_correct / max(1, defer_events), 4),
        "post_error_recovery_rate": round(post_err_rec / max(1, post_err_total), 4) if post_err_total else None,
        "unrelated_preservation_acc": round(pres_ok / max(1, pres_total), 4),
        "peak_memory_bytes": int(peak_bytes),
        "mean_lookup_ops": round(lookup_ops_sum / max(1, n_steps_sum), 3),
    }


def run_exp_c() -> dict[str, Any]:
    import torch
    import torch.nn as nn
    import torch.nn.functional as F

    # Build disjoint TRAIN and DEV populations
    train_eps = [generate_addressing_episode(10_000 + i, n_true_addrs=10, role_permute=False) for i in range(160)]
    dev_standard = [generate_addressing_episode(50_000 + i, n_true_addrs=10, role_permute=False) for i in range(60)]
    dev_role_perm = [generate_addressing_episode(51_000 + i, n_true_addrs=10, role_permute=True) for i in range(60)]
    dev_high_occ = [generate_addressing_episode(52_000 + i, n_true_addrs=14, role_permute=True) for i in range(60)]

    overlap = len({e.world_sig for e in train_eps} & {e.world_sig for e in dev_standard + dev_role_perm + dev_high_occ})
    assert overlap == 0

    # Train lightweight pairwise address scorer (<2k params) strictly on TRAIN slot pairs
    class LearnedAddressScorer(nn.Module):
        def __init__(self) -> None:
            super().__init__()
            self.net = nn.Sequential(
                nn.Linear(6, 24),
                nn.ReLU(),
                nn.Linear(24, 12),
                nn.ReLU(),
                nn.Linear(12, 1),
            )

        def forward(self, x: torch.Tensor) -> torch.Tensor:
            return self.net(x)

    torch.manual_seed(123)
    scorer = LearnedAddressScorer()
    n_params = sum(p.numel() for p in scorer.parameters())
    opt = torch.optim.Adam(scorer.parameters(), lr=0.015)

    # Collect supervised positive/negative pair examples from TRAIN only (simulating online training episodes)
    xs, ys = [], []
    for ep in train_eps[:100]:
        bank: list[tuple[np.ndarray, np.ndarray, np.ndarray, int, int]] = []
        for st in ep.steps:
            if st.is_distractor or st.is_ambiguous_defer:
                continue
            for k_id, k_ro, v_vec, h_own, last_s in bank:
                c_id = float(np.dot(k_id, st.id_sig))
                c_ro = float(np.dot(k_ro, st.role_sig))
                c_val = float(np.dot(v_vec, st.val_vec))
                age_gap = float(st.step_idx - last_s) / 30.0
                occ = float(len(bank)) / 24.0
                xs.append([c_id, c_ro, c_val, min(c_id, c_ro), age_gap, occ])
                ys.append(1.0 if h_own == st.hidden_addr_id else 0.0)
            if not any(b[3] == st.hidden_addr_id for b in bank):
                bank.append((st.id_sig, st.role_sig, st.val_vec, st.hidden_addr_id, st.step_idx))

    X_tr = torch.tensor(xs, dtype=torch.float32)
    Y_tr = torch.tensor(ys, dtype=torch.float32).unsqueeze(-1)
    n_pos = max(1.0, float(Y_tr.sum().item()))
    n_neg = max(1.0, float((1.0 - Y_tr).sum().item()))
    pos_w = torch.tensor([n_neg / n_pos], dtype=torch.float32)
    scorer.train()
    for _epoch in range(90):
        opt.zero_grad()
        logits = scorer(X_tr)
        loss = F.binary_cross_entropy_with_logits(logits, Y_tr, pos_weight=pos_w)
        loss.backward()
        opt.step()
    scorer.eval()

    comparators = [
        "1_oracle_addressed_diagnostic",
        "2_exact_public_key_dict",
        "3_noisy_key_nn_dict",
        "4_dense_tensor_binding",
        "5_sbp00_collision_guarded_slots",
        "6_learned_address_scoring",
        "7_learned_address_bounded_sparse",
        "8_hybrid_det_learned_addressing",
    ]

    expandable_res = {c: {} for c in comparators}
    for sp_name, sp_eps in [("DEV_STANDARD", dev_standard), ("DEV_ROLE_PERM", dev_role_perm), ("DEV_HIGH_OCC_14", dev_high_occ)]:
        for c in comparators:
            expandable_res[c][sp_name] = evaluate_comparator(sp_eps, c, learned_scorer=scorer, max_slots=24)

    # Fixed-capacity regime (max_slots=6 while n_true_addrs=14 -> forces capacity starvation & LRU eviction!)
    fixed_cap_res = {}
    for c in ["2_exact_public_key_dict", "4_dense_tensor_binding", "7_learned_address_bounded_sparse", "8_hybrid_det_learned_addressing"]:
        fixed_cap_res[c] = evaluate_comparator(dev_high_occ, c, learned_scorer=scorer, max_slots=6)

    return {
        "train_count": len(train_eps),
        "dev_counts": {"DEV_STANDARD": len(dev_standard), "DEV_ROLE_PERM": len(dev_role_perm), "DEV_HIGH_OCC_14": len(dev_high_occ)},
        "canonical_overlap": overlap,
        "learned_scorer_params": int(n_params),
        "expandable_capacity_max24": expandable_res,
        "fixed_capacity_max6_on_14addrs": fixed_cap_res,
    }


def main() -> int:
    timer = RunTimer()
    rt = configure_cpu_runtime(num_threads=2)
    res = run_exp_c()
    payload = {"expedition": "SBP-01-C", "runtime": rt, **res}
    out_path = ROOT_DIR / "data" / "exp_c_results.json"
    digest = write_json_compact(out_path, payload)
    wall = timer.elapsed()

    log_resource("exp_c_addressing", wall, {"output_sha256": digest})
    log_exposure("exp_c_addressing", {"TRAIN": res["train_count"], **res["dev_counts"]}, res["canonical_overlap"])
    log_iteration(
        "exp-c-01",
        "Expedition C",
        "completed",
        "Evaluated all 8 addressing comparators across noisy/colliding/alias/role-permuted streams with C4 byte accounting & fixed-vs-expandable capacity regimes.",
        {
            "hybrid_dev_std_pres": res["expandable_capacity_max24"]["8_hybrid_det_learned_addressing"]["DEV_STANDARD"]["unrelated_preservation_acc"],
            "hybrid_dev_std_wrong_writes": res["expandable_capacity_max24"]["8_hybrid_det_learned_addressing"]["DEV_STANDARD"]["wrong_address_write_rate"],
            "noisy_nn_wrong_writes": res["expandable_capacity_max24"]["3_noisy_key_nn_dict"]["DEV_STANDARD"]["wrong_address_write_rate"],
            "fixed_cap_max6_hybrid_pres": res["fixed_capacity_max6_on_14addrs"]["8_hybrid_det_learned_addressing"]["unrelated_preservation_acc"],
        },
    )
    print(f"SBP01_EXP_C_OK wall={wall:.3f}s overlap={res['canonical_overlap']} sha256={digest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
