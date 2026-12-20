#!/usr/bin/env python3
"""NEON-S02-D3a-v2 Coordinated Readout Architecture, Operation-Aware Logical Consistency,
and Length-Shift-Audited LFM3 Feature Extraction (MAX_SEQ_LEN = 1024).

Imports unchanged v1 helpers from s02d3_common.py without modifying any v1 file.
"""
from __future__ import annotations

import copy
import time
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn

from s02d3_common import (
    HEAD_SIZES,
    HEAD_SPECS,
    SD,
    operation_conditioned_score,
)

D3V2_MODELS_DIR = SD / "d3_v2_models"
D3V2_CACHE_DIR = SD / "d3_v2_cache"

MAX_SEQ_LEN_V2 = 1024
MAX_Q_TOKENS_V2 = 128

OP_GROUPS = [
    "relation_direction",
    "neg_failure_prohibit",
    "pos_success",
    "modality_status",
    "scope_spec_other",
]
OP_GROUP_DIM = len(OP_GROUPS)  # 5


def op_to_group_idx(requested_op: str) -> int:
    if requested_op == "relation_direction":
        return 0
    if requested_op in ("failure_identification", "refutation_lookup", "policy_prohibition", "defect_identification"):
        return 1
    if requested_op == "success_identification":
        return 2
    if requested_op in ("contract_requirement", "status_distinction", "safety_invariant"):
        return 3
    return 4


def build_op_onehot_matrix(items: list[dict]) -> np.ndarray:
    mat = np.zeros((len(items), OP_GROUP_DIM), dtype=np.float32)
    for i, it in enumerate(items):
        mat[i, op_to_group_idx(it["requested_operation"])] = 1.0
    return mat


class CoordinatedReadoutV2(nn.Module):
    """Strict 2x2 matched readout separating parallel (V2-A/B) vs learned two-stage axis-coupled (V2-C/D).

    The ONLY architectural difference between coupled=False and coupled=True is the 12 softmax
    axis probabilities [z_role(3), z_pol(3), z_mod(3), z_scope(3)] fed into Stage 2 (+768 params).
    """

    def __init__(self, d_in: int, coupled: bool = False, hidden: int = 128, s2_hidden: int = 64, dropout: float = 0.15):
        super().__init__()
        self.d_in = d_in
        self.coupled = coupled
        self.hidden = hidden
        self.s2_hidden = s2_hidden

        self.trunk = nn.Sequential(
            nn.Linear(d_in, hidden),
            nn.LayerNorm(hidden),
            nn.GELU(),
            nn.Dropout(dropout),
        )
        # Stage 1: 4 relational axis heads (3 + 3 + 3 + 3 = 12 logits)
        self.axis_head = nn.Linear(hidden, 12)

        # Stage 2: decision heads [z_compatibility(4), z_sufficiency(4)] = 8 logits
        s2_in = hidden + OP_GROUP_DIM + (12 if coupled else 0)
        self.stage2 = nn.Sequential(
            nn.Linear(s2_in, s2_hidden),
            nn.LayerNorm(s2_hidden),
            nn.GELU(),
            nn.Dropout(0.10),
            nn.Linear(s2_hidden, 8),
        )

    def forward(self, x: torch.Tensor, op_oh: torch.Tensor) -> list[torch.Tensor]:
        h = self.trunk(x)
        axis_logits = self.axis_head(h)
        r_lg, p_lg, m_lg, s_lg = torch.split(axis_logits, [3, 3, 3, 3], dim=-1)
        if self.coupled:
            axis_probs = torch.cat(
                [
                    torch.softmax(r_lg, dim=-1),
                    torch.softmax(p_lg, dim=-1),
                    torch.softmax(m_lg, dim=-1),
                    torch.softmax(s_lg, dim=-1),
                ],
                dim=-1,
            )
            s2_inp = torch.cat([h, axis_probs, op_oh], dim=-1)
        else:
            s2_inp = torch.cat([h, op_oh], dim=-1)
        dec_logits = self.stage2(s2_inp)
        c_lg, suf_lg = torch.split(dec_logits, [4, 4], dim=-1)
        return [r_lg, p_lg, m_lg, s_lg, c_lg, suf_lg]


def operation_aware_violation_detected(probs_by_head: dict[str, np.ndarray], idx: int, req_op: str) -> tuple[bool, str]:
    """Operation-aware axis inconsistency check (NEVER unconditional contradiction veto!).
    Returns (violated_bool, reason_str).
    """
    pr = probs_by_head["z_role"][idx]       # [match, reversed, unresolved_or_na]
    pp = probs_by_head["z_polarity"][idx]   # [affirmed, negated_or_contradicted, na]
    pm = probs_by_head["z_modality"][idx]   # [match, mismatch, na]
    ps = probs_by_head["z_scope"][idx]      # [match, mismatch, na]

    if req_op == "relation_direction" and float(pr[1]) >= 0.50:
        return True, "role_reversed_on_direction_op"

    if req_op in ("contract_requirement", "status_distinction", "safety_invariant", "policy_prohibition", "failure_identification"):
        if float(pm[1]) >= 0.50:
            return True, "modality_mismatch_on_modality_op"

    if req_op in ("spec_lookup", "incident_diagnosis", "identifier_lookup", "flag_lookup", "config_lookup", "version_lookup"):
        if float(ps[1]) >= 0.50:
            return True, "scope_mismatch_on_scope_op"

    # Operation-aware polarity alignment: NEVER veto negated_or_contradicted unconditionally!
    if req_op in ("failure_identification", "refutation_lookup", "policy_prohibition", "defect_identification"):
        if float(pp[0]) >= 0.65 and float(pm[0]) < 0.50:
            return True, "affirmed_conflicts_with_neg_failure_prohib_op"
    elif req_op == "success_identification":
        if float(pp[1]) >= 0.65:
            return True, "negated_conflicts_with_success_op"

    return False, "none"


def count_cross_head_inconsistencies(probs_by_head: dict[str, np.ndarray], items: list[dict]) -> dict:
    """Counts items where z_compatibility argmax is 'compatible' despite an operation-relevant axis violation."""
    total_inc = 0
    by_reason: dict[str, int] = {}
    for i, it in enumerate(items):
        pc = probs_by_head["z_compatibility"][i]
        ps = probs_by_head["z_sufficiency"][i]
        # Exclude unresolved & neutral_unrelated
        if max(float(pc[3]), float(ps[3])) >= 0.45:
            continue
        if int(pc.argmax()) != 0:  # not predicted compatible
            continue
        viol, reason = operation_aware_violation_detected(probs_by_head, i, it["requested_operation"])
        if viol:
            total_inc += 1
            by_reason[reason] = by_reason.get(reason, 0) + 1
    return {"count": total_inc, "denominator": len(items), "rate_pct": round(100.0 * total_inc / max(1, len(items)), 2), "by_reason": by_reason}


def apply_operation_aware_consistency(probs_by_head: dict[str, np.ndarray], items: list[dict]) -> tuple[dict[str, np.ndarray], dict]:
    """Explicit operation-aware logical consistency layer for V2-B and V2-D.

    1. Preserves unresolved factual assertions (max(p_compat[unres], p_suff[unres]) >= 0.45) UNCHANGED.
    2. Preserves neutral_unrelated (argmax == neutral_unrelated & p >= 0.50) UNCHANGED.
    3. Otherwise, when an operation-relevant axis violation fires, shifts compatible mass -> incompatible
       and sufficient/partial mass -> insufficient so decision heads logically respect axis observations.
    """
    adj = {h: arr.copy() for h, arr in probs_by_head.items()}
    repaired = 0
    preserved_unresolved = 0
    preserved_neutral = 0
    by_reason: dict[str, int] = {}

    for i, it in enumerate(items):
        pc = adj["z_compatibility"][i]
        ps = adj["z_sufficiency"][i]
        if max(float(pc[3]), float(ps[3])) >= 0.45:
            preserved_unresolved += 1
            continue
        if int(pc.argmax()) == 2 and float(pc[2]) >= 0.50:
            preserved_neutral += 1
            continue

        viol, reason = operation_aware_violation_detected(adj, i, it["requested_operation"])
        if viol:
            # Shift compatible mass into incompatible while preserving normalization & unresolved/neutral mass
            if pc[0] > pc[1]:
                repaired += 1
                by_reason[reason] = by_reason.get(reason, 0) + 1
            comp_mass = float(pc[0])
            pc[1] = float(pc[1]) + comp_mass
            pc[0] = 0.0
            s_c = float(pc.sum())
            if s_c > 1e-12:
                pc /= s_c

            # Shift sufficient/partial mass into insufficient
            suf_mass = float(ps[0]) + float(ps[1])
            ps[2] = float(ps[2]) + suf_mass
            ps[0] = 0.0
            ps[1] = 0.0
            s_s = float(ps.sum())
            if s_s > 1e-12:
                ps /= s_s

    return adj, {
        "repaired_count": repaired,
        "preserved_unresolved_count": preserved_unresolved,
        "preserved_neutral_count": preserved_neutral,
        "by_reason": by_reason,
    }


@torch.no_grad()
def extract_lfm3_features_maxlen(
    items: list[dict],
    tok,
    model,
    max_seq_len: int = MAX_SEQ_LEN_V2,
    batch_size: int = 16,
    doc_field: str = "doc_body",
) -> tuple[np.ndarray, dict]:
    """Extracts 0.5 * (L14_full_attention + L15_conv) joint span pooling [N, 8192]
    at an explicit registered context limit max_seq_len, returning a full truncation & span audit.
    """
    pad_id = tok.pad_token_id if tok.pad_token_id is not None else 0
    bos_ids = [tok.bos_token_id] if tok.bos_token_id is not None else []
    q_pref = tok.encode("Query: ", add_special_tokens=False)
    d_pref = tok.encode("\nDocument: ", add_special_tokens=False)

    span_out = []
    q_trunc_cnt = 0
    d_trunc_cnt = 0
    raw_tot_lens = []
    eff_tot_lens = []
    min_d_span = 10**9

    torch.cuda.reset_peak_memory_stats()
    t0 = time.perf_counter()

    for start in range(0, len(items), batch_size):
        batch = items[start : start + batch_size]
        seqs, q_spans, d_spans = [], [], []
        for it in batch:
            q_raw = tok.encode(it["query_text"], add_special_tokens=False)
            d_raw = tok.encode(it[doc_field], add_special_tokens=False)
            raw_tot_lens.append(len(bos_ids) + len(q_pref) + len(q_raw) + len(d_pref) + len(d_raw))

            q_ids = q_raw[:MAX_Q_TOKENS_V2]
            if len(q_raw) > MAX_Q_TOKENS_V2:
                q_trunc_cnt += 1
            budget_d = max(4, max_seq_len - len(bos_ids) - len(q_pref) - len(q_ids) - len(d_pref))
            d_ids = d_raw[:budget_d]
            if len(d_raw) > budget_d:
                d_trunc_cnt += 1
            if not q_ids:
                q_ids = [pad_id]
            if not d_ids:
                d_ids = [pad_id]
            qs = len(bos_ids) + len(q_pref)
            qe = qs + len(q_ids)
            ds = qe + len(d_pref)
            de = ds + len(d_ids)
            min_d_span = min(min_d_span, de - ds)
            seq = bos_ids + q_pref + q_ids + d_pref + d_ids
            eff_tot_lens.append(len(seq))
            seqs.append(seq)
            q_spans.append((qs, qe))
            d_spans.append((ds, de))

        max_l = max(len(s) for s in seqs)
        input_ids = torch.full((len(seqs), max_l), pad_id, dtype=torch.long, device="cuda")
        attn_mask = torch.zeros((len(seqs), max_l), dtype=torch.long, device="cuda")
        for i, s in enumerate(seqs):
            input_ids[i, : len(s)] = torch.tensor(s, dtype=torch.long, device="cuda")
            attn_mask[i, : len(s)] = 1

        out = model(input_ids=input_ids, attention_mask=attn_mask, output_hidden_states=True, use_cache=False)
        # Verified config.json: hidden_states[15] = L14 (full_attention), hidden_states[16] = L15 (conv)
        H = 0.5 * (out.hidden_states[15].float() + out.hidden_states[16].float())
        for i in range(len(batch)):
            qs, qe = q_spans[i]
            ds, de = d_spans[i]
            hq = H[i, qs:qe].mean(dim=0)
            hd = H[i, ds:de].mean(dim=0)
            sv = torch.cat([hq, hd, hq - hd, hq * hd], dim=0).cpu().numpy().astype(np.float32)
            span_out.append(sv)

    torch.cuda.synchronize()
    elapsed_ms = (time.perf_counter() - t0) * 1000.0
    raw_sorted = sorted(raw_tot_lens)
    audit = {
        "n_items": len(items),
        "max_seq_len": max_seq_len,
        "batch_size": batch_size,
        "query_truncated_count": q_trunc_cnt,
        "doc_truncated_count": d_trunc_cnt,
        "raw_token_len_min_med_p95_max": [
            raw_sorted[0],
            raw_sorted[len(raw_sorted) // 2],
            raw_sorted[min(len(raw_sorted) - 1, int(0.95 * (len(raw_sorted) - 1)))],
            raw_sorted[-1],
        ] if raw_sorted else [0, 0, 0, 0],
        "effective_max_seq_len_observed": max(eff_tot_lens) if eff_tot_lens else 0,
        "min_doc_span_tokens": min_d_span if items else 0,
        "total_elapsed_ms": round(elapsed_ms, 3),
        "per_item_mean_ms": round(elapsed_ms / max(1, len(items)), 4),
        "gpu_peak_alloc_mib": round(torch.cuda.max_memory_allocated() / (1024**2), 2),
        "gpu_peak_reserved_mib": round(torch.cuda.max_memory_reserved() / (1024**2), 2),
    }
    return np.stack(span_out, axis=0), audit
