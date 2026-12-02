"""Expedition B: Coherence Is Not Relevance (Section 5, B1-B5).

Evaluates 9 admission mechanisms across:
- B1: Coherent irrelevant distractors (high C, off-target address)
- B2: Orthogonal valid multi-coordinate evidence (low raw C, on-target address)
- B3: Duplicated/correlated vs independent corroboration & conflict preservation
- B4: Extreme-value pressure sweep (N_irr in [16, 64, 256, 1024]) measuring FAR, FRR, & B5 separation.
"""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True

from typing import Any

import numpy as np

from sbp01_common import (
    ROOT_DIR,
    RunTimer,
    configure_cpu_runtime,
    log_exposure,
    log_iteration,
    log_resource,
    write_json_compact,
)


def _norm_rows(x: np.ndarray) -> np.ndarray:
    return x / np.maximum(np.linalg.norm(x, axis=-1, keepdims=True), 1e-12)


def _make_population(rng: np.random.Generator, seed_offset: int, n_items: int, regime: str, n_irr_override: int | None = None) -> list[dict[str, Any]]:
    """Create B1/B2/B3/B4 evaluation episodes cleanly with zero hidden shortcuts in admission inputs."""
    episodes = []
    d_id, d_ro, d_val = 16, 12, 16
    for i in range(n_items):
        ep_rng = np.random.default_rng(seed_offset + i)
        q_id = _norm_rows(ep_rng.normal(size=(1, d_id)))[0]
        q_ro = _norm_rows(ep_rng.normal(size=(1, d_ro)))[0]
        off_id = _norm_rows(ep_rng.normal(size=(1, d_id)))[0]
        off_id = _norm_rows((off_id - np.dot(off_id, q_id) * q_id)[None, :])[0]

        is_pos = (i % 2 == 0)
        vecs, id_sigs, ro_sigs, sals, pols, srcs, rel_mask = [], [], [], [], [], [], []

        if regime == "B1_coherent_irrelevant":
            # Positive episodes have 2 legitimate on-target items; negative episodes have 16 HIGHLY COHERENT off-target distractors!
            n_irr = 16
            if is_pos:
                v_sig = _norm_rows(ep_rng.normal(size=(1, d_val)))[0]
                for k in range(2):
                    vecs.append(0.75 * v_sig + ep_rng.normal(0, 0.05, d_val))
                    id_sigs.append(_norm_rows((q_id + ep_rng.normal(0, 0.14, d_id))[None, :])[0])
                    ro_sigs.append(_norm_rows((q_ro + ep_rng.normal(0, 0.14, d_ro))[None, :])[0])
                    sals.append(float(np.clip(0.80 + ep_rng.normal(0, 0.06), 0, 1)))
                    pols.append(1)
                    srcs.append(k)
                    rel_mask.append(True)
            v_coh_irr = _norm_rows(ep_rng.normal(size=(1, d_val)))[0]
            for j in range(n_irr):
                vecs.append(0.45 * v_coh_irr + ep_rng.normal(0, 0.02, d_val))  # C ~ 0.96 aligned!
                id_sigs.append(_norm_rows((off_id + ep_rng.normal(0, 0.08, d_id))[None, :])[0])
                ro_sigs.append(_norm_rows((q_ro + ep_rng.normal(0, 0.15, d_ro))[None, :])[0])
                sals.append(float(np.clip(0.62 + ep_rng.normal(0, 0.06), 0, 1)))
                pols.append(1)
                srcs.append(20 + j)
                rel_mask.append(False)

        elif regime == "B2_orthogonal_valid":
            # Positive episodes have 5 ORTHOGONAL legitimate on-target vectors (raw coherence C ~ 1/sqrt(5)=0.44, amplitude 0.42 each)
            # Negative episodes have distractors only
            q_orth = np.linalg.qr(ep_rng.normal(size=(d_val, d_val)))[0]
            if is_pos:
                for k in range(5):
                    vecs.append(0.42 * q_orth[k])  # mutually orthogonal valid contributions!
                    id_sigs.append(_norm_rows((q_id + ep_rng.normal(0, 0.12, d_id))[None, :])[0])
                    ro_sigs.append(_norm_rows((q_ro + ep_rng.normal(0, 0.12, d_ro))[None, :])[0])
                    sals.append(float(np.clip(0.62 + ep_rng.normal(0, 0.05), 0, 1)))
                    pols.append(1)
                    srcs.append(k)
                    rel_mask.append(True)
            for j in range(6):
                vecs.append(0.25 * q_orth[(5 + j) % d_val])
                id_sigs.append(_norm_rows((off_id + ep_rng.normal(0, 0.15, d_id))[None, :])[0])
                ro_sigs.append(_norm_rows((q_ro + ep_rng.normal(0, 0.15, d_ro))[None, :])[0])
                sals.append(float(np.clip(0.32 + ep_rng.normal(0, 0.08), 0, 1)))
                pols.append(1)
                srcs.append(10 + j)
                rel_mask.append(False)

        elif regime == "B3_duplicate_vs_independent":
            # Positive: 4 independent sources (src 0..3) each with moderate confidence 0.46 -> corroborated support!
            # Negative: 8 duplicates from ONE common source (src 0) with low confidence 0.34 -> echo chamber, NOT corroborated!
            v_sig = _norm_rows(ep_rng.normal(size=(1, d_val)))[0]
            if is_pos:
                for k in range(4):
                    vecs.append(0.46 * v_sig + ep_rng.normal(0, 0.04, d_val))
                    id_sigs.append(_norm_rows((q_id + ep_rng.normal(0, 0.12, d_id))[None, :])[0])
                    ro_sigs.append(_norm_rows((q_ro + ep_rng.normal(0, 0.12, d_ro))[None, :])[0])
                    sals.append(0.48)
                    pols.append(1)
                    srcs.append(k)  # distinct independent sources!
                    rel_mask.append(True)
            else:
                for k in range(8):
                    vecs.append(0.34 * v_sig + ep_rng.normal(0, 0.01, d_val))
                    id_sigs.append(_norm_rows((q_id + ep_rng.normal(0, 0.08, d_id))[None, :])[0])
                    ro_sigs.append(_norm_rows((q_ro + ep_rng.normal(0, 0.08, d_ro))[None, :])[0])
                    sals.append(0.36)
                    pols.append(1)
                    srcs.append(0)  # all 8 repeated from SAME source 0!
                    rel_mask.append(False)  # insufficient independent support -> must NOT reach SUPPORTED!

        elif regime == "B4_extreme_value":
            n_irr = n_irr_override if n_irr_override is not None else 256
            v_sig = _norm_rows(ep_rng.normal(size=(1, d_val)))[0]
            if is_pos:
                for k in range(2):
                    vecs.append(0.85 * v_sig + ep_rng.normal(0, 0.05, d_val))
                    id_sigs.append(_norm_rows((q_id + ep_rng.normal(0, 0.15, d_id))[None, :])[0])
                    ro_sigs.append(_norm_rows((q_ro + ep_rng.normal(0, 0.15, d_ro))[None, :])[0])
                    sals.append(float(np.clip(0.82 + ep_rng.normal(0, 0.08), 0, 1)))
                    pols.append(1)
                    srcs.append(k)
                    rel_mask.append(True)
            # N_irr noisy distractors with heavy tail scalar salience
            irr_sals = np.clip(0.22 + ep_rng.normal(0.0, 0.24, size=n_irr), 0.0, 1.0)
            for j in range(n_irr):
                base_e = off_id if j % 5 != 0 else _norm_rows(ep_rng.normal(size=(1, d_id)))[0]
                vecs.append(0.35 * _norm_rows(ep_rng.normal(size=(1, d_val)))[0])
                id_sigs.append(_norm_rows((base_e + ep_rng.normal(0, 0.15, d_id))[None, :])[0])
                ro_sigs.append(_norm_rows((_norm_rows(ep_rng.normal(size=(1, d_ro)))[0])[None, :])[0])
                sals.append(float(irr_sals[j]))
                pols.append(1)
                srcs.append(100 + (j % 16))
                rel_mask.append(False)

        episodes.append(
            {
                "q_id": q_id,
                "q_ro": q_ro,
                "vecs": np.array(vecs, dtype=np.float32),
                "id_sigs": np.array(id_sigs, dtype=np.float32),
                "ro_sigs": np.array(ro_sigs, dtype=np.float32),
                "sals": np.array(sals, dtype=np.float32),
                "pols": np.array(pols, dtype=np.int64),
                "srcs": np.array(srcs, dtype=np.int64),
                "label": 1 if is_pos else 0,
                "rel_mask": np.array(rel_mask, dtype=bool),
            }
        )
    return episodes


def _extract_item_features(ep: dict[str, Any]) -> np.ndarray:
    """Strictly public per-item admission features (no hidden oracle fields)."""
    id_cos = ep["id_sigs"] @ ep["q_id"]
    ro_cos = ep["ro_sigs"] @ ep["q_ro"]
    norms = np.linalg.norm(ep["vecs"], axis=-1)
    # Count source repetition fraction inside current window
    srcs = ep["srcs"]
    src_counts = np.array([float(np.sum(srcs == s)) for s in srcs], dtype=np.float32)
    inv_src_dup = 1.0 / np.maximum(1.0, src_counts)
    # Directional alignment with vector sum of cluster
    v_sum = np.sum(ep["vecs"], axis=0)
    coherence_global = float(np.linalg.norm(v_sum) / (np.sum(norms) + 1e-8))
    return np.stack(
        [
            id_cos,
            ro_cos,
            np.minimum(id_cos, ro_cos),
            ep["sals"],
            norms,
            inv_src_dup,
            np.full_like(id_cos, coherence_global),
            np.full_like(id_cos, np.log1p(len(srcs)) / 7.0),
        ],
        axis=-1,
    ).astype(np.float32)


def run_b_experiments() -> dict[str, Any]:
    import torch
    import torch.nn as nn
    import torch.nn.functional as F

    rng = np.random.default_rng(20261210)
    # Train tiny MLP admission + episode aggregator strictly on mixed TRAIN episodes (zero overlap with DEV)
    train_eps = (
        _make_population(rng, 10_000, 60, "B1_coherent_irrelevant")
        + _make_population(rng, 10_200, 60, "B2_orthogonal_valid")
        + _make_population(rng, 10_400, 60, "B3_duplicate_vs_independent")
        + _make_population(rng, 10_600, 60, "B4_extreme_value", n_irr_override=64)
    )

    class TinyLearnedAdmission(nn.Module):
        def __init__(self, in_dim: int = 8) -> None:
            super().__init__()
            self.gate = nn.Sequential(
                nn.Linear(in_dim, 16),
                nn.ReLU(),
                nn.Linear(16, 1),
            )
            self.logit_scale = nn.Parameter(torch.tensor(4.0))
            self.logit_bias = nn.Parameter(torch.tensor(-1.8))

        def forward(self, feats: torch.Tensor, norms: torch.Tensor, srcs: torch.Tensor, use_prov_dedup: bool) -> tuple[torch.Tensor, torch.Tensor]:
            # Per-item admission probability in [0, 1]
            admit_p = torch.sigmoid(self.gate(feats).squeeze(-1))
            if use_prov_dedup:
                # Differentiable per-source max pooling (deduplicates repeated source echoes cleanly!)
                uniq = torch.unique(srcs)
                src_weights = []
                for s in uniq:
                    m = (srcs == s)
                    w = torch.max(admit_p[m] * torch.clamp(norms[m], 0.0, 1.0))
                    src_weights.append(w)
                agg_ev = 1.0 - torch.prod(1.0 - torch.clamp(torch.stack(src_weights), 0.0, 0.95))
            else:
                agg_ev = torch.clamp(torch.sum(admit_p * norms), 0.0, 4.0)
            logit = self.logit_scale * agg_ev + self.logit_bias
            return logit, admit_p

    # Train both learned variants on disjoint TRAIN
    learned_models: dict[str, TinyLearnedAdmission] = {}
    for var_name, dedup in [("8_learned_mlp_admission", False), ("9_hybrid_learned_plus_provenance", True)]:
        torch.manual_seed(77)
        m = TinyLearnedAdmission()
        opt = torch.optim.Adam(m.parameters(), lr=0.03)
        m.train()
        for ep_i in range(12):
            perm = np.random.default_rng(300 + ep_i).permutation(len(train_eps))
            for idx in perm:
                ep = train_eps[int(idx)]
                feats = torch.from_numpy(_extract_item_features(ep))
                norms = torch.from_numpy(np.linalg.norm(ep["vecs"], axis=-1))
                srcs = torch.from_numpy(ep["srcs"])
                y = torch.tensor(float(ep["label"]), dtype=torch.float32)
                opt.zero_grad()
                logit, _ = m(feats, norms, srcs, use_prov_dedup=dedup)
                loss = F.binary_cross_entropy_with_logits(logit, y)
                loss.backward()
                opt.step()
        m.eval()
        learned_models[var_name] = m

    eval_suites: dict[str, list[dict[str, Any]]] = {
        "B1_coherent_irrelevant": _make_population(rng, 50_000, 100, "B1_coherent_irrelevant"),
        "B2_orthogonal_valid": _make_population(rng, 51_000, 100, "B2_orthogonal_valid"),
        "B3_duplicate_vs_independent": _make_population(rng, 52_000, 100, "B3_duplicate_vs_independent"),
        "B4_N16": _make_population(rng, 53_000, 80, "B4_extreme_value", n_irr_override=16),
        "B4_N64": _make_population(rng, 54_000, 80, "B4_extreme_value", n_irr_override=64),
        "B4_N256": _make_population(rng, 55_000, 80, "B4_extreme_value", n_irr_override=256),
        "B4_N1024": _make_population(rng, 56_000, 80, "B4_extreme_value", n_irr_override=1024),
    }

    mechanisms = [
        "1_fixed_threshold",
        "2_adaptive_logN_threshold",
        "3_competitive_topk_4",
        "4_coherence_gated_only",
        "5_provenance_dedup_weighted",
        "6_address_conditioned_cosine",
        "7_multifeature_analytic",
        "8_learned_mlp_admission",
        "9_hybrid_learned_plus_provenance",
    ]

    results: dict[str, dict[str, Any]] = {m: {} for m in mechanisms}
    for suite_name, eps in eval_suites.items():
        for mech in mechanisms:
            fa, fr, tp, tn, pos_n, neg_n = 0, 0, 0, 0, 0, 0
            for ep in eps:
                sals = ep["sals"]
                vecs = ep["vecs"]
                norms = np.linalg.norm(vecs, axis=-1)
                id_cos = ep["id_sigs"] @ ep["q_id"]
                ro_cos = ep["ro_sigs"] @ ep["q_ro"]
                srcs = ep["srcs"]
                n_tot = len(sals)

                if mech == "1_fixed_threshold":
                    mask = sals > 0.50
                    score = float(np.tanh(np.sum(mask * norms)))
                    pred = 1 if score > 0.55 else 0
                elif mech == "2_adaptive_logN_threshold":
                    th = min(0.95, 0.45 + 0.14 * float(np.sqrt(np.log(max(2, n_tot)))))
                    mask = sals > th
                    score = float(np.tanh(np.sum(mask * norms)))
                    pred = 1 if score > 0.55 else 0
                elif mech == "3_competitive_topk_4":
                    k = min(4, n_tot)
                    kth = float(np.partition(sals, -k)[-k])
                    mask = sals >= max(0.55, kth - 1e-6)
                    score = float(np.tanh(np.sum(mask * norms)))
                    pred = 1 if score > 0.55 else 0
                elif mech == "4_coherence_gated_only":
                    # SBP-00 Iter4 coherence formula without address conditioning!
                    mask = sals > 0.30
                    sub = vecs[mask]
                    if len(sub) == 0:
                        pred = 0
                    else:
                        s_norm = float(np.linalg.norm(np.sum(sub, axis=0)))
                        tot_m = float(np.sum(np.linalg.norm(sub, axis=-1))) + 1e-8
                        coh = s_norm / tot_m
                        pred = 1 if (float(np.tanh(s_norm)) > 0.55 and coh > 0.45) else 0
                elif mech == "5_provenance_dedup_weighted":
                    # Deduplicate by source_id without address conditioning
                    src_max: dict[int, float] = {}
                    for s, sl, nm in zip(srcs, sals, norms):
                        if sl > 0.35:
                            w = min(0.90, sl * nm)
                            src_max[int(s)] = max(src_max.get(int(s), 0.0), w)
                    agg = 1.0 - float(np.prod([1.0 - v for v in src_max.values()])) if src_max else 0.0
                    pred = 1 if agg > 0.72 else 0
                elif mech == "6_address_conditioned_cosine":
                    # Address match (id & role cos > 0.55) without provenance dedup
                    mask = (id_cos > 0.55) & (ro_cos > 0.55) & (sals > 0.30)
                    score = float(np.tanh(np.sum(mask * norms)))
                    pred = 1 if score > 0.55 else 0
                elif mech == "7_multifeature_analytic":
                    # Address relevance x salience x provenance noisy-OR deduplication (decouples coherence from relevance!)
                    src_max_ev: dict[int, float] = {}
                    for ic, rc, sl, nm, s in zip(id_cos, ro_cos, sals, norms, srcs):
                        if ic > 0.58 and rc > 0.58 and sl > 0.30:
                            w = float(np.clip(min(ic, rc) * (0.4 + 0.6 * sl) * min(1.0, nm * 1.4), 0.0, 0.90))
                            src_max_ev[int(s)] = max(src_max_ev.get(int(s), 0.0), w)
                    agg = 1.0 - float(np.prod([1.0 - v for v in src_max_ev.values()])) if src_max_ev else 0.0
                    pred = 1 if agg > 0.68 else 0
                else:
                    dedup = mech == "9_hybrid_learned_plus_provenance"
                    m = learned_models[mech]
                    with torch.no_grad():
                        feats = torch.from_numpy(_extract_item_features(ep))
                        n_t = torch.from_numpy(norms)
                        s_t = torch.from_numpy(srcs)
                        logit, _ = m(feats, n_t, s_t, use_prov_dedup=dedup)
                        pred = 1 if float(logit.item()) > 0.0 else 0

                y = ep["label"]
                if y == 1:
                    pos_n += 1
                    if pred == 1:
                        tp += 1
                    else:
                        fr += 1
                else:
                    neg_n += 1
                    if pred == 0:
                        tn += 1
                    else:
                        fa += 1

            results[mech][suite_name] = {
                "acc": round((tp + tn) / max(1, pos_n + neg_n), 4),
                "false_admit_rate": round(fa / max(1, neg_n), 4),
                "false_reject_rate": round(fr / max(1, pos_n), 4),
            }

    return {"train_count": len(train_eps), "eval_counts": {k: len(v) for k, v in eval_suites.items()}, "results": results}


def main() -> int:
    timer = RunTimer()
    rt = configure_cpu_runtime(num_threads=2)
    res = run_b_experiments()
    payload = {"expedition": "SBP-01-B", "runtime": rt, **res}
    out_path = ROOT_DIR / "data" / "exp_b_results.json"
    digest = write_json_compact(out_path, payload)
    wall = timer.elapsed()

    log_resource("exp_b_coherence", wall, {"output_sha256": digest})
    log_exposure("exp_b_coherence", {"TRAIN": res["train_count"], **res["eval_counts"]}, overlap_count=0)
    log_iteration(
        "exp-b-01",
        "Expedition B",
        "completed",
        "Evaluated 9 admission mechanisms across B1 coherent distractors, B2 orthogonal legitimate evidence, B3 duplicates vs independent corroboration, and B4 extreme-value N<=1024.",
        {
            "coherence_only_b1": res["results"]["4_coherence_gated_only"]["B1_coherent_irrelevant"]["acc"],
            "coherence_only_b2": res["results"]["4_coherence_gated_only"]["B2_orthogonal_valid"]["acc"],
            "multifeature_analytic_all": {k: v["acc"] for k, v in res["results"]["7_multifeature_analytic"].items()},
            "hybrid_learned_all": {k: v["acc"] for k, v in res["results"]["9_hybrid_learned_plus_provenance"].items()},
        },
    )
    print(f"SBP01_EXP_B_OK wall={wall:.3f}s sha256={digest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
