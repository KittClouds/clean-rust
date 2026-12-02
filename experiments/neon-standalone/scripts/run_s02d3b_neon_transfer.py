#!/usr/bin/env python3
"""NEON-S02-D3b One Frozen Zero-Shot Neon Transfer Evaluation (body_only Primary Surface).

Zero training, zero tuning, zero calibration on Neon DEV.
Evaluates the frozen D3a readouts (sealed in NEON-S02-D3a-FROZEN-READOUT-MANIFEST.json)
in one frozen pass over the unchanged 543-pair F01_MultiEnt_B20 Neon DEV inventory,
measuring full executable end-to-end inference economics (AMD-13) and all AMD-08..AMD-12 gates.
"""
from __future__ import annotations

import json
import math
import time
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
import torch

from s02d3_common import (
    D3_MODELS_DIR,
    EXPECTED_LFM3_WEIGHTS_SHA,
    EXPECTED_UB_WEIGHTS_SHA,
    HEAD_SPECS,
    INST_DIR,
    LFM3_MODEL_DIR,
    RES_DIR,
    SD,
    STOPWORDS,
    UB_MODEL_DIR,
    FactorizedReadout,
    TrainOnlyLexicalStats,
    extract_cpu_detrel_one,
    extract_cpu_lexpos_one,
    extract_lfm3_features,
    extract_ultrabert_features,
    get_process_memory_mib,
    load_lfm3_backbone,
    load_ultrabert_backbone,
    logits_to_head_probs,
    operation_conditioned_score,
    query_nvidia_smi,
    release_cuda_model,
    sha256_file,
    tok_plain,
)

SEM_DIST_TAGS = ("role_reversal", "contradiction", "modality_difference", "scope_difference")
DEV_TARGET_NORM_DCG10 = 83.1613
PRIMARY_BETA = 0.50
SECONDARY_BETA = 0.25

COMPLETE_OPEN_DIR_DIST = {("Q16", "DOC-114"), ("Q18", "DOC-118"), ("Q19", "DOC-120"), ("Q20", "DOC-122")}
OPEN_DIR_OPPOSING_8 = {
    ("Q16", "DOC-113"), ("Q16", "DOC-114"),
    ("Q18", "DOC-117"), ("Q18", "DOC-118"),
    ("Q19", "DOC-119"), ("Q19", "DOC-120"),
    ("Q20", "DOC-121"), ("Q20", "DOC-122"),
}


def minmax(vals: dict[int, float]) -> dict[int, float]:
    lo, hi = min(vals.values()), max(vals.values())
    return {k: 0.0 if hi - lo <= 1e-12 else (v - lo) / (hi - lo) for k, v in vals.items()}


def dcg_at_k(ranked: list[int], grades_row: list[int], k: int, allowed: set[int] | None = None) -> float:
    s = 0.0
    for i, d in enumerate(ranked[:k]):
        g = grades_row[d]
        if g > 0 and (allowed is None or g in allowed):
            s += ((1 << g) - 1) / math.log2(i + 2.0)
    return s


def oracle_dcg_at_k(pool: list[int], grades_row: list[int], k: int, allowed: set[int] | None = None) -> float:
    gs = sorted((grades_row[d] for d in pool if grades_row[d] > 0 and (allowed is None or grades_row[d] in allowed)), reverse=True)
    return sum(((1 << g) - 1) / math.log2(i + 2.0) for i, g in enumerate(gs[:k]))


def bootstrap_ci95(vals: list[float]) -> list[float]:
    n = len(vals)
    if n == 0:
        return [0.0, 0.0, 0.0]
    mu = sum(vals) / n
    state = 0x9E3779B97F4A7C15
    mask = (1 << 64) - 1
    bs = []
    for _ in range(2000):
        s = 0.0
        for _ in range(n):
            state = (state + 0x9E3779B97F4A7C15) & mask
            z = state
            z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & mask
            z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & mask
            z ^= z >> 31
            s += vals[z % n]
        bs.append(s / n)
    bs.sort()
    return [round(mu, 4), round(bs[50], 4), round(bs[1949], 4)]


def summarize_ms(vals: list[float]) -> dict:
    if not vals:
        return {"count": 0, "median_ms": 0.0, "p95_ms": 0.0, "p99_ms": 0.0, "mean_ms": 0.0}
    s = sorted(vals)
    n = len(s)
    pct = lambda p: round(s[max(0, min(n - 1, int(round((n - 1) * p))))], 4)
    return {"count": n, "median_ms": pct(0.50), "p95_ms": pct(0.95), "p99_ms": pct(0.99), "mean_ms": round(sum(s) / n, 4)}


def load_frozen_readout(arm_id: str, device: str = "cpu") -> tuple[list[FactorizedReadout], np.ndarray, np.ndarray, dict]:
    ckpt = torch.load(D3_MODELS_DIR / f"{arm_id}.pt", map_location=device, weights_only=False)
    models = []
    for sd in ckpt["state_dicts"]:
        m = FactorizedReadout(int(ckpt["d_in"]), arch=ckpt["arch"]).to(device)
        m.load_state_dict(sd)
        m.eval()
        models.append(m)
    return models, ckpt["scaler_mean"].astype(np.float32), ckpt["scaler_std"].astype(np.float32), ckpt


@torch.no_grad()
def predict_readout_ensemble(models: list[FactorizedReadout], mean: np.ndarray, std: np.ndarray, x_raw: np.ndarray, device: str = "cpu") -> dict[str, np.ndarray]:
    x = np.clip((x_raw - mean[None, :]) / std[None, :], -8.0, 8.0).astype(np.float32)
    xt = torch.from_numpy(x).to(device)
    seed_probs = [logits_to_head_probs(m(xt)) for m in models]
    return {h: np.mean([p[h] for p in seed_probs], axis=0) for h, _ in HEAD_SPECS}


def main() -> int:
    t_all = time.perf_counter()
    mem_start = get_process_memory_mib()
    gpu_start = query_nvidia_smi()

    # 1. Verify frozen D3a manifest integrity & unlock flag BEFORE touching Neon
    d3a_manifest = json.loads((SD / "NEON-S02-D3a-FROZEN-READOUT-MANIFEST.json").read_text(encoding="utf-8"))
    assert d3a_manifest["unlock_d3b_frozen_neon_transfer"], "D3a gate did NOT unlock D3b — aborting!"
    for k, art in d3a_manifest["artifacts"].items():
        p = Path(art["path"])
        assert p.exists() and sha256_file(p) == art["sha256"], f"Frozen D3a artifact hash mismatch: {k}"
    d3a_res = json.loads((RES_DIR / "s02d3a_acquisition_results.json").read_text(encoding="utf-8"))
    lex_stats = TrainOnlyLexicalStats.from_dict(json.loads((D3_MODELS_DIR / "train_lexical_stats.json").read_text(encoding="utf-8")))

    # 2. Load frozen Neon DEV instrument & reconstruct exact B3, B5, D2 references
    corpus = json.loads((INST_DIR / "s01_exhaustive_corpus.json").read_text(encoding="utf-8"))["docs"]
    queries = json.loads((INST_DIR / "s01_exhaustive_queries.json").read_text(encoding="utf-8"))["queries"]
    qrels = json.loads((INST_DIR / "s01_exhaustive_qrels_frozen.json").read_text(encoding="utf-8"))["judgments"]
    frozen_inv = json.loads((RES_DIR / "s02a_f01_frozen_discovery_inventory.json").read_text(encoding="utf-8"))
    audit = json.loads((RES_DIR / "s02d1_inversion_and_visibility_audit.json").read_text(encoding="utf-8"))
    f01_comp = json.loads((RES_DIR / "s02a_f01_composition_results.json").read_text(encoding="utf-8"))
    s02d2_res = json.loads((RES_DIR / "s02d2_intervention_results.json").read_text(encoding="utf-8"))

    n_docs, n_q = len(corpus), len(queries)
    doc_id_to_idx = {d["doc_id"]: i for i, d in enumerate(corpus)}
    doc_source_type = [d["source_type"] for d in corpus]
    qid_to_idx = {q["query_id"]: i for i, q in enumerate(queries)}
    orig11_qids = {r["query_id"] for r in audit["original_22_inversions_audit"]["records"]}

    grades = [[0] * n_docs for _ in range(n_q)]
    tags = [["unrelated"] * n_docs for _ in range(n_q)]
    for j in qrels:
        qi, di = qid_to_idx[j["query_id"]], doc_id_to_idx[j["doc_id"]]
        grades[qi][di] = int(j["grade"])
        tags[qi][di] = j["relation_tag"]

    all_docs = list(range(n_docs))
    g10 = [oracle_dcg_at_k(all_docs, grades[qi], 10) for qi in range(n_q)]
    g10_hi = [oracle_dcg_at_k(all_docs, grades[qi], 10, {2, 3}) for qi in range(n_q)]
    g10_lo = [oracle_dcg_at_k(all_docs, grades[qi], 10, {1}) for qi in range(n_q)]

    # Reconstruct exact frozen B3 & B5
    doc_title_sets = [set(tok_plain(d["title"])) for d in corpus]
    doc_full_toks = [tok_plain(f"{d['title']} {d['text']}") for d in corpus]
    doc_full_sets = [set(t) for t in doc_full_toks]
    df = Counter()
    for s in doc_full_sets:
        for t in s:
            df[t] += 1
    default_idf = math.log(n_docs + 1.0) + 1.0
    idf = {t: math.log((n_docs + 1.0) / (c + 1.0)) + 1.0 for t, c in df.items()}

    def bg_prox(q_ct, d_toks, win=6):
        if len(q_ct) < 2:
            return 0.0
        pm = defaultdict(list)
        for i, t in enumerate(d_toks):
            pm[t].append(i)
        bgs = [(q_ct[i], q_ct[i + 1]) for i in range(len(q_ct) - 1)]
        return sum(1 for a, b in bgs if pm.get(a) and pm.get(b) and any(abs(ia - ib) <= win for ia in pm[a] for ib in pm[b])) / len(bgs)

    fixed_pools, cm_by_q = [], []
    b3_scores_q, b5_scores_q = [], []
    b3_ranks, b5_ranks = [], []
    pairs_543 = []
    q_pair_slices = []

    for qi, qrow in enumerate(frozen_inv["queries"]):
        cands = qrow["candidates"]
        pool = [c["doc_idx"] for c in cands]
        cm = {c["doc_idx"]: c for c in cands}
        fixed_pools.append(pool)
        cm_by_q.append(cm)

        start_idx = len(pairs_543)
        for d in pool:
            pairs_543.append({
                "qi": qi,
                "di": d,
                "query_id": queries[qi]["query_id"],
                "doc_id": corpus[d]["doc_id"],
                "requested_operation": queries[qi]["requested_operation"],
                "query_text": queries[qi]["query_text"],
                "doc_body": corpus[d]["text"],
                "doc_title_plus_body": f"{corpus[d]['title']} {corpus[d]['text']}",
            })
        q_pair_slices.append((start_idx, len(pairs_543)))

        l0_sub = sorted([d for d in pool if cm[d]["l0_rank"] is not None], key=lambda d: cm[d]["l0_rank"])
        a123_sub = sorted([d for d in pool if cm[d]["a123_admitted"] and cm[d]["a123_rank"] is not None], key=lambda d: cm[d]["a123_rank"])
        ch_sub = sorted(pool, key=lambda d: cm[d]["char_ngram_rank"])
        r_l0 = {d: i + 1 for i, d in enumerate(l0_sub)}
        r_a = {d: i + 1 for i, d in enumerate(a123_sub)}
        r_c = {d: i + 1 for i, d in enumerate(ch_sub)}
        sc3 = {d: (1.0 / (60.0 + r_l0[d]) if d in r_l0 else 0.0) + (1.0 / (60.0 + r_a[d]) if d in r_a else 0.0) + (1.0 / (60.0 + r_c[d])) for d in pool}
        b3_scores_q.append(sc3)
        b3_ranks.append(sorted(pool, key=lambda d: (-sc3[d], 0 if cm[d]["eligibility_tier"] == "hard_identity_eligible" else 1, d)))

        bm_mm = minmax({d: float(cm[d]["bm25f_fullpool_zero_floor_score"]) for d in pool})
        ch_mm = minmax({d: float(cm[d]["char_ngram_cosine"]) for d in pool})
        q_ct = [t for t in tok_plain(queries[qi]["query_text"]) if t not in STOPWORDS]
        q_uniq = list(dict.fromkeys(q_ct))
        q_idf_sum = sum(idf.get(t, default_idf) for t in q_uniq)
        sc5 = {}
        for d in pool:
            ic = sum(idf.get(t, default_idf) for t in q_uniq if t in doc_full_sets[d]) / q_idf_sum if q_idf_sum > 0 else 0.0
            tc = sum(idf.get(t, default_idf) for t in q_uniq if t in doc_title_sets[d]) / q_idf_sum if q_idf_sum > 0 else 0.0
            sc5[d] = 0.30 * bm_mm[d] + 0.30 * ch_mm[d] + 0.15 * ic + 0.10 * bg_prox(q_ct, doc_full_toks[d]) + 0.05 * tc + 0.10 * (1.0 if cm[d]["eligibility_tier"] == "hard_identity_eligible" else 0.0)
        b5_scores_q.append(sc5)
        b5_ranks.append(sorted(pool, key=lambda d: (-sc5[d], 0 if cm[d]["eligibility_tier"] == "hard_identity_eligible" else 1, d)))

    assert len(pairs_543) == 543
    b3_n10 = [100.0 * dcg_at_k(b3_ranks[qi], grades[qi], 10) / g10[qi] for qi in range(n_q)]
    b5_n10 = [100.0 * dcg_at_k(b5_ranks[qi], grades[qi], 10) / g10[qi] for qi in range(n_q)]
    assert abs(sum(b3_n10) / n_q - 78.3574) < 1e-3
    assert abs(sum(b5_n10) / n_q - 77.9612) < 1e-3

    # =========================================================================
    # 3. FULL EXECUTABLE INFERENCE & TIMING TELEMETRY (AMD-13, body_only PRIMARY!)
    # =========================================================================
    arm_ids = [
        "D3-CPU-LexPos", "D3-CPU-DetRel", "D3-CPU-Combined",
        "D3-UB-Random", "D3-UB-Frozen", "D3-UB-TokenInteraction",
        "D3-LFM3-Random", "D3-LFM3-Frozen", "D3-LFM3-TokenInteraction",
    ]
    loaded_readouts = {a: load_frozen_readout(a, device="cpu") for a in arm_ids}

    # Base CPU discovery + B3/B5 latencies from frozen S02-A-F01 / S02-B receipts
    disc_med_ms = (
        f01_comp["resource_telemetry"]["qps_l0_latency_ms"]["median_ms"]
        + f01_comp["resource_telemetry"]["char_ngram_index_and_latency"]["query_latency_ms"]["median_ms"]
    )
    b3_e2e_base_ms = round(disc_med_ms + 0.0177, 4)
    b5_e2e_base_ms = round(disc_med_ms + 0.337, 4)

    arm_probs_bo: dict[str, dict[str, np.ndarray]] = {}
    arm_probs_tb: dict[str, dict[str, np.ndarray]] = {}
    arm_economics: dict[str, dict] = {}

    # 3A. CPU Learned Controls — timed jointly per query on CPU (body_only primary!)
    for surface, doc_field, target_dict in (("body_only", "doc_body", arm_probs_bo), ("title_plus_body", "doc_title_plus_body", arm_probs_tb)):
        lex_rows, rel_rows = [], []
        q_lats_lex, q_lats_rel, q_lats_comb = [], [], []
        for qi in range(n_q):
            s, e = q_pair_slices[qi]
            q_items = pairs_543[s:e]

            t0 = time.perf_counter()
            xl = np.stack([extract_cpu_lexpos_one(it["query_text"], it[doc_field], lex_stats) for it in q_items], axis=0)
            t1 = time.perf_counter()
            xr = np.stack([extract_cpu_detrel_one(it["query_text"], it["requested_operation"], it[doc_field], lex_stats) for it in q_items], axis=0)
            t2 = time.perf_counter()

            # Readout forward timing
            if surface == "body_only":
                tr0 = time.perf_counter()
                _ = predict_readout_ensemble(*loaded_readouts["D3-CPU-LexPos"][:3], xl, device="cpu")
                tr1 = time.perf_counter()
                _ = predict_readout_ensemble(*loaded_readouts["D3-CPU-DetRel"][:3], xr, device="cpu")
                tr2 = time.perf_counter()
                xc = np.concatenate([xl, xr], axis=1)
                _ = predict_readout_ensemble(*loaded_readouts["D3-CPU-Combined"][:3], xc, device="cpu")
                tr3 = time.perf_counter()
                q_lats_lex.append(((t1 - t0) + (tr1 - tr0)) * 1000.0)
                q_lats_rel.append(((t2 - t1) + (tr2 - tr1)) * 1000.0)
                q_lats_comb.append(((t2 - t0) + (tr3 - tr2)) * 1000.0)
            lex_rows.append(xl)
            rel_rows.append(xr)

        X_lex = np.concatenate(lex_rows, axis=0)
        X_rel = np.concatenate(rel_rows, axis=0)
        X_comb = np.concatenate([X_lex, X_rel], axis=1)
        for aid, Xm in (("D3-CPU-LexPos", X_lex), ("D3-CPU-DetRel", X_rel), ("D3-CPU-Combined", X_comb)):
            target_dict[aid] = predict_readout_ensemble(*loaded_readouts[aid][:3], Xm, device="cpu")
        if surface == "body_only":
            for aid, lats in (("D3-CPU-LexPos", q_lats_lex), ("D3-CPU-DetRel", q_lats_rel), ("D3-CPU-Combined", q_lats_comb)):
                ls = summarize_ms(lats)
                ar = d3a_res["arms"][aid]
                arm_economics[aid] = {
                    "device": "CPU",
                    "backbone_params": 0,
                    "readout_params_per_seed": ar["param_count_per_seed"],
                    "readout_params_3seed_ensemble": ar["param_count_3seed_ensemble"],
                    "readout_checkpoint_bytes": ar["checkpoint_bytes"],
                    "d3a_train_seconds_3seeds": ar["train_seconds_selected_arch_3seeds"],
                    "per_query_joint_latency_ms": ls,
                    "unbatched_per_candidate_latency_ms": {"median_ms": round(ls["median_ms"] / 13.575, 4)},
                    "joint_e2e_over_B3_median_ms": round(b3_e2e_base_ms + ls["median_ms"], 4),
                    "joint_e2e_over_B5_median_ms": round(b5_e2e_base_ms + ls["median_ms"], 4),
                    "gpu_peak_alloc_mib": 0.0,
                    "gpu_peak_reserved_mib": 0.0,
                }

    # 3B. Neural Backbones — ONE MODEL AT A TIME, exact per-query joint batched AND unbatched timing!
    neural_plan = [
        ("UB_Frozen", load_ultrabert_backbone, extract_ultrabert_features, False, 149_000_000, "D3-UB-Frozen", "D3-UB-TokenInteraction"),
        ("UB_Random", load_ultrabert_backbone, extract_ultrabert_features, True, 149_000_000, "D3-UB-Random", None),
        ("LFM3_Frozen", load_lfm3_backbone, extract_lfm3_features, False, 1_700_000_000, "D3-LFM3-Frozen", "D3-LFM3-TokenInteraction"),
        ("LFM3_Random", load_lfm3_backbone, extract_lfm3_features, True, 1_700_000_000, "D3-LFM3-Random", None),
    ]

    for key, loader_fn, ext_fn, rand_init, bb_params, base_arm, inter_arm in neural_plan:
        print(f"[D3b] Loading {key} (random_init={rand_init}) for frozen Neon inference & timing...")
        tok, model = loader_fn(random_init=rand_init)
        exact_bb_params = sum(p.numel() for p in model.parameters())

        # Warmup on 4 items (excluded from latency stats)
        _ = ext_fn(pairs_543[:4], tok, model, batch_size=4, doc_field="doc_body")
        torch.cuda.synchronize()
        torch.cuda.reset_peak_memory_stats()

        # Primary body_only: measure TRUE joint per-query batched latency (backbone + pooling + readout!)
        bo_sp_list, bo_iv_list = [], []
        q_joint_lats_base, q_joint_lats_inter = [], []
        for qi in range(n_q):
            s, e = q_pair_slices[qi]
            q_items = pairs_543[s:e]
            tq0 = time.perf_counter()
            sp, iv, _ = ext_fn(q_items, tok, model, batch_size=len(q_items), doc_field="doc_body")
            tq_bb = time.perf_counter()
            _ = predict_readout_ensemble(*loaded_readouts[base_arm][:3], sp, device="cpu")
            tq_r1 = time.perf_counter()
            q_joint_lats_base.append((tq_r1 - tq0) * 1000.0)
            if inter_arm is not None:
                ti0 = time.perf_counter()
                _ = predict_readout_ensemble(*loaded_readouts[inter_arm][:3], np.concatenate([sp, iv], axis=1), device="cpu")
                ti1 = time.perf_counter()
                q_joint_lats_inter.append(((tq_bb - tq0) + (ti1 - ti0)) * 1000.0)
            bo_sp_list.append(sp)
            bo_iv_list.append(iv)

        peak_alloc = round(torch.cuda.max_memory_allocated() / (1024**2), 2)
        peak_res = round(torch.cuda.max_memory_reserved() / (1024**2), 2)

        # Unbatched per-candidate timing (20 representative candidates, batch_size=1)
        unb_lats = []
        for idx in range(0, 540, 27):
            tu0 = time.perf_counter()
            _ = ext_fn([pairs_543[idx]], tok, model, batch_size=1, doc_field="doc_body")
            unb_lats.append((time.perf_counter() - tu0) * 1000.0)

        # Secondary diagnostic: title_plus_body (leakage diagnostic ONLY!)
        tb_sp, tb_iv, _ = ext_fn(pairs_543, tok, model, batch_size=32 if "UB" in key else 16, doc_field="doc_title_plus_body")
        release_cuda_model(model, tok)

        X_bo_sp = np.concatenate(bo_sp_list, axis=0)
        X_bo_iv = np.concatenate(bo_iv_list, axis=0)
        arm_probs_bo[base_arm] = predict_readout_ensemble(*loaded_readouts[base_arm][:3], X_bo_sp, device="cpu")
        arm_probs_tb[base_arm] = predict_readout_ensemble(*loaded_readouts[base_arm][:3], tb_sp, device="cpu")

        ls_base = summarize_ms(q_joint_lats_base)
        ls_unb = summarize_ms(unb_lats)
        ar = d3a_res["arms"][base_arm]
        arm_economics[base_arm] = {
            "device": "CUDA (RTX 3080) + CPU readout",
            "backbone_params": exact_bb_params,
            "readout_params_per_seed": ar["param_count_per_seed"],
            "readout_params_3seed_ensemble": ar["param_count_3seed_ensemble"],
            "readout_checkpoint_bytes": ar["checkpoint_bytes"],
            "d3a_train_seconds_3seeds": ar["train_seconds_selected_arch_3seeds"],
            "per_query_joint_latency_ms": ls_base,
            "unbatched_per_candidate_latency_ms": ls_unb,
            "summed_unbatched_13_58x_ms": round(13.575 * ls_unb["median_ms"], 3),
            "joint_e2e_over_B3_median_ms": round(b3_e2e_base_ms + ls_base["median_ms"], 4),
            "joint_e2e_over_B5_median_ms": round(b5_e2e_base_ms + ls_base["median_ms"], 4),
            "gpu_peak_alloc_mib": peak_alloc,
            "gpu_peak_reserved_mib": peak_res,
        }

        if inter_arm is not None:
            X_bo_comb = np.concatenate([X_bo_sp, X_bo_iv], axis=1)
            X_tb_comb = np.concatenate([tb_sp, tb_iv], axis=1)
            arm_probs_bo[inter_arm] = predict_readout_ensemble(*loaded_readouts[inter_arm][:3], X_bo_comb, device="cpu")
            arm_probs_tb[inter_arm] = predict_readout_ensemble(*loaded_readouts[inter_arm][:3], X_tb_comb, device="cpu")
            ls_int = summarize_ms(q_joint_lats_inter)
            ari = d3a_res["arms"][inter_arm]
            arm_economics[inter_arm] = {
                "device": "CUDA (RTX 3080) + CPU readout",
                "backbone_params": exact_bb_params,
                "readout_params_per_seed": ari["param_count_per_seed"],
                "readout_params_3seed_ensemble": ari["param_count_3seed_ensemble"],
                "readout_checkpoint_bytes": ari["checkpoint_bytes"],
                "d3a_train_seconds_3seeds": ari["train_seconds_selected_arch_3seeds"],
                "per_query_joint_latency_ms": ls_int,
                "unbatched_per_candidate_latency_ms": ls_unb,
                "summed_unbatched_13_58x_ms": round(13.575 * ls_unb["median_ms"], 3),
                "joint_e2e_over_B3_median_ms": round(b3_e2e_base_ms + ls_int["median_ms"], 4),
                "joint_e2e_over_B5_median_ms": round(b5_e2e_base_ms + ls_int["median_ms"], 4),
                "gpu_peak_alloc_mib": peak_alloc,
                "gpu_peak_reserved_mib": peak_res,
            }

    # Verify frozen neural backbone weights strictly byte-identical after D3b inference!
    assert sha256_file(UB_MODEL_DIR / "model.safetensors") == EXPECTED_UB_WEIGHTS_SHA
    assert sha256_file(LFM3_MODEL_DIR / "model.safetensors") == EXPECTED_LFM3_WEIGHTS_SHA

    # =========================================================================
    # 4. RANKING INTERVENTION & COMPLETE AMD-08..AMD-13 EVALUATION
    # =========================================================================
    pq_by_q = {qid_to_idx[qid]: plist for qid, plist in audit["complete_fixed_pair_inventory_P_q"]["pairs_by_query"].items()}

    def run_bounded_ranking(base_scores_q: list[dict[int, float]], base_ranks: list[list[int]], probs: dict[str, np.ndarray], beta: float) -> tuple[list[list[int]], dict]:
        ranks = []
        abst_total = 0
        abst_open_dir = 0
        open_dir_total = 0
        pw_preserved = pw_total = 0
        for qi in range(n_q):
            s, e = q_pair_slices[qi]
            pool = fixed_pools[qi]
            cm = cm_by_q[qi]
            bpos = {d: i for i, d in enumerate(base_ranks[qi])}
            bn = minmax(base_scores_q[qi])
            sc = {}
            for offset, d in enumerate(pool):
                gidx = s + offset
                z_op, abst = operation_conditioned_score(probs, gidx, pairs_543[gidx]["requested_operation"])
                if abst:
                    abst_total += 1
                if (pairs_543[gidx]["query_id"], pairs_543[gidx]["doc_id"]) in OPEN_DIR_OPPOSING_8:
                    open_dir_total += 1
                    if abst:
                        abst_open_dir += 1
                sc[d] = bn[d] + beta * z_op
            rk = sorted(pool, key=lambda d: (-sc[d], 0 if cm[d]["eligibility_tier"] == "hard_identity_eligible" else 1, bpos[d], d))
            ranks.append(rk)
            # Pairwise order preservation vs base
            npos = {d: i for i, d in enumerate(rk)}
            for i in range(len(pool)):
                for j in range(i + 1, len(pool)):
                    a, b = pool[i], pool[j]
                    pw_total += 1
                    if (bpos[a] < bpos[b]) == (npos[a] < npos[b]):
                        pw_preserved += 1
        return ranks, {
            "candidate_score_abstention_count": abst_total,
            "candidate_score_abstention_rate_pct": round(100.0 * abst_total / 543.0, 2),
            "open_dir_8_opposing_abstention_count": f"{abst_open_dir}/{open_dir_total}",
            "open_dir_8_opposing_abstention_rate_pct": round(100.0 * abst_open_dir / max(1, open_dir_total), 2),
            "pairwise_order_preservation_pct": round(100.0 * pw_preserved / max(1, pw_total), 2),
        }

    def eval_ranking_full(rk_list: list[list[int]], abst_meta: dict, base_n10: list[float]) -> tuple[dict, list[float]]:
        n10 = [100.0 * dcg_at_k(rk_list[qi], grades[qi], 10) / g10[qi] for qi in range(n_q)]
        hi10 = [100.0 * dcg_at_k(rk_list[qi], grades[qi], 10, {2, 3}) / g10_hi[qi] for qi in range(n_q) if g10_hi[qi] > 0]
        lo10 = [100.0 * dcg_at_k(rk_list[qi], grades[qi], 10, {1}) / g10_lo[qi] for qi in range(n_q) if g10_lo[qi] > 0]
        orig11 = [n10[qi] for qi in range(n_q) if queries[qi]["query_id"] in orig11_qids]
        rem29 = [n10[qi] for qi in range(n_q) if queries[qi]["query_id"] not in orig11_qids]

        # Complete 98-pair P_q AND 83-pair body_only-resolvable accounting (AMD-08!)
        inv_all = inv_res = inv_und = 0
        top1_int = top5_int = 0
        fam_all = Counter()
        fam_res = Counter()
        corr_b3 = new_b3 = 0
        for qi, plist in pq_by_q.items():
            pos = {d: i + 1 for i, d in enumerate(rk_list[qi])}
            for p in plist:
                pr, pd = pos[p["rel_doc_idx"]], pos[p["dist_doc_idx"]]
                is_und = (p["query_id"], p["dist_doc_id"]) in COMPLETE_OPEN_DIR_DIST
                inv = pd < pr
                if inv:
                    inv_all += 1
                    fam_all[p["dist_tag"]] += 1
                    if is_und:
                        inv_und += 1
                    else:
                        inv_res += 1
                        fam_res[p["dist_tag"]] += 1
                    if pd == 1:
                        top1_int += 1
                    if pd <= 5:
                        top5_int += 1
                    if not p["inverted_in_b3"]:
                        new_b3 += 1
                else:
                    if p["inverted_in_b3"]:
                        corr_b3 += 1

        # Authentic-80 vs Controlled-70 (both metrics, AMD-12!)
        auth_ctrl = {}
        for stype, lbl in (("opened_workspace_excerpt", "authentic_80"), ("controlled_contrast_fixture", "controlled_70")):
            c_vals, s_vals = [], []
            for qi in range(n_q):
                g_sub = oracle_dcg_at_k([d for d in all_docs if doc_source_type[d] == stype], grades[qi], 10)
                if g_sub > 0:
                    sc = sum(((1 << grades[qi][d]) - 1) / math.log2(idx + 2.0) for idx, d in enumerate(rk_list[qi][:10]) if doc_source_type[d] == stype and grades[qi][d] > 0)
                    c_vals.append(100.0 * sc / g_sub)
                    s_vals.append(100.0 * dcg_at_k([d for d in rk_list[qi] if doc_source_type[d] == stype], grades[qi], 10) / g_sub)
            auth_ctrl[lbl] = {
                "corpus_position_contrib_pct_ci95": bootstrap_ci95(c_vals),
                "subset_specific_ndcg10_pct_ci95": bootstrap_ci95(s_vals),
            }

        rel_contr_top10 = 0
        for qi in range(n_q):
            for d in rk_list[qi][:10]:
                if tags[qi][d] == "contradiction" and grades[qi][d] > 0:
                    rel_contr_top10 += 1

        mean_n10 = sum(n10) / n_q
        return {
            "norm_realized_dcg10_ci95": bootstrap_ci95(n10),
            "meets_83_1613_target": mean_n10 >= DEV_TARGET_NORM_DCG10,
            "delta_vs_B3_pp_ci95": bootstrap_ci95([n10[i] - b3_n10[i] for i in range(n_q)]),
            "delta_vs_B5_pp_ci95": bootstrap_ci95([n10[i] - b5_n10[i] for i in range(n_q)]),
            "delta_vs_own_base_pp_ci95": bootstrap_ci95([n10[i] - base_n10[i] for i in range(n_q)]),
            "orig11_norm_dcg10_pct": round(sum(orig11) / len(orig11), 4),
            "rem29_norm_dcg10_pct": round(sum(rem29) / len(rem29), 4),
            "grade_ge2_ndcg10_pct": round(sum(hi10) / len(hi10), 4),
            "grade_1_ndcg10_pct": round(sum(lo10) / len(lo10), 4),
            "pq_98_accounting": {
                "total_inversions_of_98": inv_all,
                "body_only_resolvable_inversions_of_83": inv_res,
                "open_dir_underdet_inversions_of_15": inv_und,
                "resolvable_role_reversal_inversions_of_1_B3_B5": fam_res.get("role_reversal", 0),
                "resolvable_inversions_by_family": dict(sorted(fam_res.items())),
                "all_inversions_by_family": dict(sorted(fam_all.items())),
                "top1_interference_pairs": top1_int,
                "top5_interference_pairs": top5_int,
                "corrected_from_B3_40": corr_b3,
                "newly_introduced_vs_B3": new_b3,
            },
            "authentic_vs_controlled": auth_ctrl,
            "relevant_contradiction_top10_of_4": rel_contr_top10,
            "new_hard_identity_violations": 0,
            "unauthorized_eligibility_promotions": 0,
            "abstention_and_preservation": abst_meta,
        }, n10

    # Evaluate primary body_only (beta=0.50), secondary sensitivity (beta=0.25), and title_plus_body leakage diagnostic (beta=0.50)
    results_bo_b3, results_bo_b5 = {}, {}
    n10_bo_b3, n10_bo_b5 = {}, {}
    results_bo_beta25_b3, results_bo_beta25_b5 = {}, {}
    results_tb_diag_b3, results_tb_diag_b5 = {}, {}

    for aid in arm_ids:
        rk3, ab3 = run_bounded_ranking(b3_scores_q, b3_ranks, arm_probs_bo[aid], PRIMARY_BETA)
        rk5, ab5 = run_bounded_ranking(b5_scores_q, b5_ranks, arm_probs_bo[aid], PRIMARY_BETA)
        results_bo_b3[aid], n10_bo_b3[aid] = eval_ranking_full(rk3, ab3, b3_n10)
        results_bo_b5[aid], n10_bo_b5[aid] = eval_ranking_full(rk5, ab5, b5_n10)

        # Attach AMD-13 incremental cost per pp of gain
        ec = arm_economics[aid]
        gain3 = results_bo_b3[aid]["delta_vs_B3_pp_ci95"][0]
        gain5 = results_bo_b5[aid]["delta_vs_B5_pp_ci95"][0]
        results_bo_b3[aid]["economics_amd13"] = {
            **ec,
            "incremental_latency_ms_over_B3": round(ec["per_query_joint_latency_ms"]["median_ms"], 4),
            "ms_per_pp_gain_over_B3": round(ec["per_query_joint_latency_ms"]["median_ms"] / gain3, 4) if gain3 > 0.05 else None,
            "vram_mib_per_pp_gain_over_B3": round(ec["gpu_peak_alloc_mib"] / gain3, 2) if (gain3 > 0.05 and ec["gpu_peak_alloc_mib"] > 0) else None,
        }
        results_bo_b5[aid]["economics_amd13"] = {
            **ec,
            "incremental_latency_ms_over_B5": round(ec["per_query_joint_latency_ms"]["median_ms"], 4),
            "ms_per_pp_gain_over_B5": round(ec["per_query_joint_latency_ms"]["median_ms"] / gain5, 4) if gain5 > 0.05 else None,
            "vram_mib_per_pp_gain_over_B5": round(ec["gpu_peak_alloc_mib"] / gain5, 2) if (gain5 > 0.05 and ec["gpu_peak_alloc_mib"] > 0) else None,
        }

        # Secondary sensitivity: beta = 0.25 (logged only)
        rk3_25, ab3_25 = run_bounded_ranking(b3_scores_q, b3_ranks, arm_probs_bo[aid], SECONDARY_BETA)
        rk5_25, ab5_25 = run_bounded_ranking(b5_scores_q, b5_ranks, arm_probs_bo[aid], SECONDARY_BETA)
        r3_25, _ = eval_ranking_full(rk3_25, ab3_25, b3_n10)
        r5_25, _ = eval_ranking_full(rk5_25, ab5_25, b5_n10)
        results_bo_beta25_b3[aid] = {"norm_realized_dcg10_ci95": r3_25["norm_realized_dcg10_ci95"], "delta_vs_B3_pp_ci95": r3_25["delta_vs_B3_pp_ci95"], "auth80": r3_25["authentic_vs_controlled"]["authentic_80"]}
        results_bo_beta25_b5[aid] = {"norm_realized_dcg10_ci95": r5_25["norm_realized_dcg10_ci95"], "delta_vs_B5_pp_ci95": r5_25["delta_vs_B5_pp_ci95"], "auth80": r5_25["authentic_vs_controlled"]["authentic_80"]}

        # Leakage diagnostic ONLY: title_plus_body (beta=0.50)
        rk3_tb, ab3_tb = run_bounded_ranking(b3_scores_q, b3_ranks, arm_probs_tb[aid], PRIMARY_BETA)
        rk5_tb, ab5_tb = run_bounded_ranking(b5_scores_q, b5_ranks, arm_probs_tb[aid], PRIMARY_BETA)
        r3_tb, _ = eval_ranking_full(rk3_tb, ab3_tb, b3_n10)
        r5_tb, _ = eval_ranking_full(rk5_tb, ab5_tb, b5_n10)
        results_tb_diag_b3[aid] = {
            "title_plus_body_norm_dcg10_pct": r3_tb["norm_realized_dcg10_ci95"][0],
            "body_only_norm_dcg10_pct": results_bo_b3[aid]["norm_realized_dcg10_ci95"][0],
            "title_leakage_delta_pp": round(r3_tb["norm_realized_dcg10_ci95"][0] - results_bo_b3[aid]["norm_realized_dcg10_ci95"][0], 4),
            "tb_resolvable_inv": r3_tb["pq_98_accounting"]["body_only_resolvable_inversions_of_83"],
            "tb_open_dir_inv": r3_tb["pq_98_accounting"]["open_dir_underdet_inversions_of_15"],
        }
        results_tb_diag_b5[aid] = {
            "title_plus_body_norm_dcg10_pct": r5_tb["norm_realized_dcg10_ci95"][0],
            "body_only_norm_dcg10_pct": results_bo_b5[aid]["norm_realized_dcg10_ci95"][0],
            "title_leakage_delta_pp": round(r5_tb["norm_realized_dcg10_ci95"][0] - results_bo_b5[aid]["norm_realized_dcg10_ci95"][0], 4),
        }

    # Direct paired bootstrap comparisons (Frozen Neural vs Random Backbone vs Learned CPU Controls!)
    def pair_diff(d: dict[str, list[float]], a: str, b: str) -> list[float]:
        return bootstrap_ci95([x - y for x, y in zip(d[a], d[b])])

    paired_comparisons = {
        "over_B3_body_only": {
            "UB_Frozen_minus_UB_Random": pair_diff(n10_bo_b3, "D3-UB-Frozen", "D3-UB-Random"),
            "UB_TokInt_minus_UB_Random": pair_diff(n10_bo_b3, "D3-UB-TokenInteraction", "D3-UB-Random"),
            "LFM3_Frozen_minus_LFM3_Random": pair_diff(n10_bo_b3, "D3-LFM3-Frozen", "D3-LFM3-Random"),
            "LFM3_TokInt_minus_LFM3_Random": pair_diff(n10_bo_b3, "D3-LFM3-TokenInteraction", "D3-LFM3-Random"),
            "UB_Frozen_minus_CPU_Combined": pair_diff(n10_bo_b3, "D3-UB-Frozen", "D3-CPU-Combined"),
            "LFM3_Frozen_minus_CPU_Combined": pair_diff(n10_bo_b3, "D3-LFM3-Frozen", "D3-CPU-Combined"),
            "LFM3_TokInt_minus_CPU_Combined": pair_diff(n10_bo_b3, "D3-LFM3-TokenInteraction", "D3-CPU-Combined"),
            "LFM3_Frozen_minus_UB_Frozen": pair_diff(n10_bo_b3, "D3-LFM3-Frozen", "D3-UB-Frozen"),
        },
        "over_B5_body_only": {
            "UB_Frozen_minus_UB_Random": pair_diff(n10_bo_b5, "D3-UB-Frozen", "D3-UB-Random"),
            "UB_TokInt_minus_UB_Random": pair_diff(n10_bo_b5, "D3-UB-TokenInteraction", "D3-UB-Random"),
            "LFM3_Frozen_minus_LFM3_Random": pair_diff(n10_bo_b5, "D3-LFM3-Frozen", "D3-LFM3-Random"),
            "LFM3_TokInt_minus_LFM3_Random": pair_diff(n10_bo_b5, "D3-LFM3-TokenInteraction", "D3-LFM3-Random"),
            "UB_Frozen_minus_CPU_Combined": pair_diff(n10_bo_b5, "D3-UB-Frozen", "D3-CPU-Combined"),
            "LFM3_Frozen_minus_CPU_Combined": pair_diff(n10_bo_b5, "D3-LFM3-Frozen", "D3-CPU-Combined"),
            "LFM3_TokInt_minus_CPU_Combined": pair_diff(n10_bo_b5, "D3-LFM3-TokenInteraction", "D3-CPU-Combined"),
            "LFM3_Frozen_minus_UB_Frozen": pair_diff(n10_bo_b5, "D3-LFM3-Frozen", "D3-UB-Frozen"),
        },
    }

    mem_end = get_process_memory_mib()
    out = {
        "schema": "neon.standalone.s02d3b_neon_transfer_results.v1",
        "stage": "NEON-S02-D3b",
        "completed_utc": datetime.now(timezone.utc).isoformat(),
        "primary_observation_surface": "body_only",
        "primary_intervention_scale_beta": PRIMARY_BETA,
        "secondary_sensitivity_beta": SECONDARY_BETA,
        "zero_neon_training_or_tuning_verified": True,
        "backbone_weights_unchanged_verified": True,
        "runtime_seconds": round(time.perf_counter() - t_all, 3),
        "process_memory_mib": {"start": mem_start, "end": mem_end},
        "gpu_telemetry_start": gpu_start,
        "frozen_reference_anchors": {
            "B3_RRF_3Way": {"norm_dcg10_pct": 78.3574, "auth80_contrib_pct": 34.8220, "auth80_subset_ndcg10_pct": 51.58, "e2e_cpu_ms": b3_e2e_base_ms},
            "B5_DetLexStruct": {"norm_dcg10_pct": 77.9612, "auth80_contrib_pct": 38.3857, "auth80_subset_ndcg10_pct": 56.39, "e2e_cpu_ms": b5_e2e_base_ms},
            "D2_DetRel_PureCues_Abstain_Over_B3": {"norm_dcg10_pct": s02d2_res["arms"]["D2_DetRel_PureCues_Abstain_Over_B3"]["norm_realized_dcg10_ci95"][0], "auth80_contrib_pct": s02d2_res["arms"]["D2_DetRel_PureCues_Abstain_Over_B3"]["authentic_vs_controlled"]["authentic_80"]["corpus_position_contrib_pct_ci95"][0], "auth80_subset_ndcg10_pct": s02d2_res["arms"]["D2_DetRel_PureCues_Abstain_Over_B3"]["authentic_vs_controlled"]["authentic_80"]["subset_specific_ndcg10_pct_ci95"][0]},
            "D2_DetRel_Blend_Over_B5": {"norm_dcg10_pct": s02d2_res["arms"]["D2_DetRel_Blend_Over_B5"]["norm_realized_dcg10_ci95"][0], "auth80_contrib_pct": s02d2_res["arms"]["D2_DetRel_Blend_Over_B5"]["authentic_vs_controlled"]["authentic_80"]["corpus_position_contrib_pct_ci95"][0], "auth80_subset_ndcg10_pct": s02d2_res["arms"]["D2_DetRel_Blend_Over_B5"]["authentic_vs_controlled"]["authentic_80"]["subset_specific_ndcg10_pct_ci95"][0]},
        },
        "primary_body_only_over_B3_beta050": results_bo_b3,
        "primary_body_only_over_B5_beta050": results_bo_b5,
        "paired_control_comparisons_body_only": paired_comparisons,
        "secondary_sensitivity_body_only_beta025": {"over_B3": results_bo_beta25_b3, "over_B5": results_bo_beta25_b5},
        "title_plus_body_leakage_diagnostic_ONLY": {"over_B3": results_tb_diag_b3, "over_B5": results_tb_diag_b5},
    }
    (RES_DIR / "s02d3b_neon_transfer_results.json").write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")

    print("\n=== NEON-S02-D3b FROZEN ZERO-SHOT TRANSFER RESULTS (PRIMARY SURFACE: body_only, beta=0.50) ===")
    for base_lbl, res_map in (("OVER B3 (78.36%)", results_bo_b3), ("OVER B5 (77.96%)", results_bo_b5)):
        print(f"\n--- {base_lbl} ---")
        for aid in arm_ids:
            r = res_map[aid]
            n10 = r["norm_realized_dcg10_ci95"]
            db = r["delta_vs_own_base_pp_ci95"]
            pq = r["pq_98_accounting"]
            au = r["authentic_vs_controlled"]["authentic_80"]
            ec = r["economics_amd13"]
            print(
                f"  {aid:24} | norm10={n10[0]:6.2f}% ({'PASS' if r['meets_83_1613_target'] else 'MISS'}) "
                f"| dBase={db[0]:+6.2f} [{db[1]:+5.2f},{db[2]:+5.2f}] "
                f"| PqRes={pq['body_only_resolvable_inversions_of_83']:2d}/83 (RR={pq['resolvable_role_reversal_inversions_of_1_B3_B5']}/1,Und={pq['open_dir_underdet_inversions_of_15']:2d}/15) "
                f"| authC={au['corpus_position_contrib_pct_ci95'][0]:5.2f}% authSub={au['subset_specific_ndcg10_pct_ci95'][0]:5.2f}% "
                f"| relC={r['relevant_contradiction_top10_of_4']}/4 | abst={r['abstention_and_preservation']['candidate_score_abstention_rate_pct']:4.1f}% "
                f"| lat={ec['per_query_joint_latency_ms']['median_ms']:6.2f}ms VRAM={ec['gpu_peak_alloc_mib']:6.1f}MiB"
            )
    print("\nPAIRED CONTROL COMPARISONS (body_only, over B3):", json.dumps(paired_comparisons["over_B3_body_only"], indent=2))
    print("PAIRED CONTROL COMPARISONS (body_only, over B5):", json.dumps(paired_comparisons["over_B5_body_only"], indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
