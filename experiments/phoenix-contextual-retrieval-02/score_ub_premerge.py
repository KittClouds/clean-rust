#!/usr/bin/env python3
"""Iteration 2 Step 4b (GPU Window 2): Frozen UltraBERT-150M pre-merge admission scoring and CPU evaluation."""
from __future__ import annotations

import json
import math
import os
import subprocess
import time
from collections import defaultdict
from pathlib import Path

import numpy as np

ROOT = Path(r"c:\code land\clean-rust")
IT0_ARTIFACTS = ROOT / "experiments" / "phoenix-contextual-retrieval-00" / "artifacts"
IT2_DIR = Path(__file__).resolve().parent
CACHE_DIR = IT2_DIR / "cache"
RESULTS_DIR = IT2_DIR / "results"
HF_CACHE_DIR = IT2_DIR / ".hf_cache"
UB_MODEL_DIR = Path(r"C:\phoenix-target-overgraph\ff-ub-01-20261014-v01\model")

DS_ORDER = ("arguana", "quora", "trec-covid", "scidocs")


def setup_hf_env() -> None:
    (HF_CACHE_DIR / "hub").mkdir(parents=True, exist_ok=True)
    (HF_CACHE_DIR / "modules").mkdir(parents=True, exist_ok=True)
    os.environ["HF_HOME"] = str(HF_CACHE_DIR)
    os.environ["HF_HUB_CACHE"] = str(HF_CACHE_DIR / "hub")
    os.environ["HF_MODULES_CACHE"] = str(HF_CACHE_DIR / "modules")
    os.environ["TRANSFORMERS_CACHE"] = str(HF_CACHE_DIR / "hub")


def query_nvidia_smi() -> dict:
    proc = subprocess.run(
        [
            "nvidia-smi",
            "--query-gpu=name,memory.total,memory.used,memory.free",
            "--format=csv,noheader,nounits",
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    parts = [p.strip() for p in proc.stdout.strip().splitlines()[0].split(",")]
    return {
        "gpu_name": parts[0],
        "memory_total_mib": int(parts[1]),
        "memory_used_mib": int(parts[2]),
        "memory_free_mib": int(parts[3]),
    }


def roc_auc_binary(scores: np.ndarray, labels: np.ndarray) -> float | None:
    """Exact rank-based ROC-AUC without scipy/sklearn; handles ties accurately."""
    pos_mask = labels > 0
    n_pos = int(pos_mask.sum())
    n_neg = int(len(labels) - n_pos)
    if n_pos == 0 or n_neg == 0:
        return None
    order = np.argsort(scores, kind="mergesort")
    sorted_s = scores[order]
    ranks = np.empty(len(scores), dtype=np.float64)
    i = 0
    n = len(sorted_s)
    while i < n:
        j = i + 1
        while j < n and sorted_s[j] == sorted_s[i]:
            j += 1
        avg_rank = 0.5 * ((i + 1) + j)
        ranks[order[i:j]] = avg_rank
        i = j
    sum_pos_ranks = float(ranks[pos_mask].sum())
    return float((sum_pos_ranks - n_pos * (n_pos + 1) / 2.0) / (n_pos * n_neg))


def load_l0_and_dev() -> tuple[list[dict], dict[tuple[str, str], int]]:
    dev = json.loads((IT0_ARTIFACTS / "dev_queries_and_qrels.json").read_text(encoding="utf-8"))
    ds_doc_map: dict[str, dict[str, int]] = {}
    queries: list[dict] = []
    q_lookup: dict[tuple[str, str], int] = {}

    for ds_name in DS_ORDER:
        ds = dev["datasets"][ds_name]
        doc_map: dict[str, int] = {}
        with Path(ds["corpus_path"]).open("r", encoding="utf-8") as f:
            for idx, line in enumerate(f):
                row = json.loads(line)
                doc_map[row["_id"]] = idx
        ds_doc_map[ds_name] = doc_map
        for q in ds["queries"]:
            rel_ids = {
                doc_map[did]
                for did, grade in q["relevant_docs"].items()
                if int(grade) > 0 and did in doc_map
            }
            qi = len(queries)
            q_lookup[(ds_name, q["query_id"])] = qi
            queries.append(
                {
                    "qi": qi,
                    "dataset": ds_name,
                    "query_id": q["query_id"],
                    "text": q["text"],
                    "qrels": rel_ids,
                    "l0_hits": [],
                    "l0_us": 0.0,
                    "tok_len": 0,
                    "top1_score": 0.0,
                }
            )

    l0_path = CACHE_DIR / "round1_candidates" / "l0_hits.jsonl"
    with l0_path.open("r", encoding="utf-8") as f:
        for line in f:
            if not line.strip():
                continue
            r = json.loads(line)
            qi = q_lookup[(r["dataset"], r["query_id"])]
            q = queries[qi]
            q["l0_hits"] = [(int(d), float(s)) for d, s in r["hits"]]
            q["l0_us"] = float(r["l0_us"])
            q["tok_len"] = int(r["tok_len"])
            q["top1_score"] = float(r["top1_score"])

    l0_rel10 = sum(
        1 for q in queries for d, _ in q["l0_hits"][:10] if d in q["qrels"]
    )
    l0_rel100 = sum(
        1 for q in queries for d, _ in q["l0_hits"][:100] if d in q["qrels"]
    )
    assert len(queries) == 10363, f"Expected 10363 queries, got {len(queries)}"
    assert l0_rel10 == 9586, f"L0 rel@10 parity mismatch: {l0_rel10} != 9586"
    assert l0_rel100 == 13489, f"L0 rel@100 parity mismatch: {l0_rel100} != 13489"
    return queries, q_lookup


def load_arm_hits(path: Path, q_lookup: dict[tuple[str, str], int], n_queries: int) -> tuple[list[list[tuple[int, float]]], list[float]]:
    hits_all: list[list[tuple[int, float]]] = [[] for _ in range(n_queries)]
    us_all: list[float] = [0.0] * n_queries
    if not path.exists():
        return hits_all, us_all
    with path.open("r", encoding="utf-8") as f:
        for line in f:
            if not line.strip():
                continue
            r = json.loads(line)
            qi = q_lookup[(r["dataset"], r["query_id"])]
            hits_all[qi] = [(int(d), float(s)) for d, s in r["hits"]]
            us_all[qi] = float(r["alt_us"])
    return hits_all, us_all


def load_snippets(paths: list[Path]) -> dict[tuple[str, int], str]:
    snippets: dict[tuple[str, int], str] = {}
    for p in paths:
        if not p.exists():
            continue
        with p.open("r", encoding="utf-8") as f:
            for line in f:
                if not line.strip():
                    continue
                r = json.loads(line)
                snippets[(r["dataset"], int(r["doc_idx"]))] = r["snippet"]
    return snippets


def select_cohort_indices(queries: list[dict]) -> list[int]:
    quora = [(q["top1_score"], q["query_id"], q["qi"]) for q in queries if q["dataset"] == "quora"]
    quora.sort(key=lambda x: (x[0], x[1]))
    chosen_quora = {qi for _, _, qi in quora[:1000]}
    cohort_qis = [
        q["qi"]
        for q in queries
        if q["dataset"] != "quora" or q["qi"] in chosen_quora
    ]
    assert len(cohort_qis) == 2479, f"Expected 2479 cohort queries, got {len(cohort_qis)}"
    return cohort_qis


def encode_texts_ultrabert(texts: list[str], batch_size: int = 128, max_length: int = 128) -> tuple[np.ndarray, dict]:
    import torch
    import torch.nn.functional as F
    from transformers import AutoModelForMaskedLM, AutoTokenizer

    setup_hf_env()
    smi_before = query_nvidia_smi()
    if smi_before["memory_free_mib"] < 2000:
        raise RuntimeError(f"Insufficient free VRAM for UltraBERT (<2000 MiB): {smi_before}")

    t0 = time.perf_counter()
    tok = AutoTokenizer.from_pretrained(str(UB_MODEL_DIR), local_files_only=True)
    wrapper, loading_info = AutoModelForMaskedLM.from_pretrained(
        str(UB_MODEL_DIR),
        local_files_only=True,
        trust_remote_code=True,
        dtype=torch.bfloat16,
        attn_implementation="sdpa",
        use_kernels=False,
        output_loading_info=True,
    )
    if loading_info.get("missing_keys") or loading_info.get("mismatched_keys"):
        raise RuntimeError(f"UltraBERT load error: {loading_info}")
    for p in wrapper.parameters():
        p.requires_grad_(False)
    wrapper.eval().to("cuda")
    torch.cuda.reset_peak_memory_stats()
    load_s = time.perf_counter() - t0

    t_enc = time.perf_counter()
    n = len(texts)
    embs = np.zeros((n, int(wrapper.config.hidden_size)), dtype=np.float32)
    order = sorted(range(n), key=lambda i: len(texts[i]))

    for start in range(0, n, batch_size):
        idxs = order[start : start + batch_size]
        batch_txt = [texts[i] for i in idxs]
        enc = tok(
            batch_txt,
            padding=True,
            truncation=True,
            max_length=max_length,
            return_tensors="pt",
        )
        input_ids = enc["input_ids"].to("cuda")
        attention_mask = enc["attention_mask"].to("cuda")
        with torch.inference_mode():
            out = wrapper.ultrabert(input_ids=input_ids, attention_mask=attention_mask)
            hs = out.last_hidden_state.float()
            mask = attention_mask.unsqueeze(-1).float()
            pooled = (hs * mask).sum(dim=1) / mask.sum(dim=1).clamp(min=1.0)
            normed = F.normalize(pooled, p=2, dim=-1)
            assert torch.isfinite(normed).all(), "Non-finite UltraBERT embeddings!"
        embs[idxs] = normed.cpu().numpy()

    torch.cuda.synchronize()
    enc_s = time.perf_counter() - t_enc
    peak_alloc = round(torch.cuda.max_memory_allocated() / (1024**2), 2)
    peak_res = round(torch.cuda.max_memory_reserved() / (1024**2), 2)
    del wrapper
    torch.cuda.empty_cache()
    smi_after = query_nvidia_smi()

    receipt = {
        "schema": "phoenix.contextual_retrieval_02.ub_premerge_receipt/v1",
        "model": str(UB_MODEL_DIR),
        "dtype": "bf16",
        "pooling": "masked_mean_l2",
        "max_length": max_length,
        "batch_size": batch_size,
        "unique_texts_encoded": n,
        "load_seconds": round(load_s, 3),
        "encode_seconds": round(enc_s, 3),
        "total_gpu_window_seconds": round(time.perf_counter() - t0, 3),
        "ms_per_unique_text": round((enc_s * 1000.0) / max(1, n), 3),
        "peak_cuda_allocated_mib": peak_alloc,
        "peak_cuda_reserved_mib": peak_res,
        "nvidia_smi_before": smi_before,
        "nvidia_smi_after_cleanup": smi_after,
    }
    return embs, receipt


def eval_cohort_policy(
    queries: list[dict],
    cohort_qis: list[int],
    alt_hits_all: list[list[tuple[int, float]]],
    cos_lookup: dict[tuple[int, int], float],
    k_lock: int,
    mode: str,
    alpha: float,
    tau_cos: float,
    max_novel: int,
    beta_ub: float = 0.0,
) -> dict:
    """
    Evaluate pre-merge admission + top-k locked merge purely on the 2,479-query cohort.
    Modes:
      - 'qps_rel_anchor': score novel alt by alpha * (alt_s / alt_top1) * l0_anchor
      - 'ub_filter_rel': drop novel alt with cos < tau_cos, then QPS RelAnchor
      - 'ub_rescore_anchor': score novel alt by alpha * (beta_ub * cos_norm + (1-beta_ub) * (alt_s / alt_top1)) * l0_anchor for cos >= tau_cos
      - 'ub_rrf_lock': lock k_lock L0 docs, fuse L0[k_lock..] + filtered/rescored novel alt via RRF weight alpha
    """
    rel10_total = 0
    rel100_total = 0
    new10 = 0
    disp10 = 0
    new100 = 0
    disp100 = 0
    qnp10 = 0
    qnp100 = 0
    hit10_sum = 0.0
    rec100_sum = 0.0
    mrr10_sum = 0.0
    per_ds = {
        d: {
            "queries": 0,
            "rel10": 0,
            "new10": 0,
            "disp10": 0,
            "qnp10": 0,
            "net100": 0,
        }
        for d in DS_ORDER
    }

    for qi in cohort_qis:
        q = queries[qi]
        l0 = q["l0_hits"]
        alt = alt_hits_all[qi]
        qrels = q["qrels"]
        ds_name = q["dataset"]
        per_ds[ds_name]["queries"] += 1

        l0_10_docs = [d for d, _ in l0[:10]]
        l0_10_set = set(l0_10_docs)
        l0_100_set = {d for d, _ in l0[:100]}

        locked_docs: list[int] = []
        locked_set: set[int] = set()
        for d, _ in l0[:k_lock]:
            if d not in locked_set:
                locked_set.add(d)
                locked_docs.append(d)

        # Remaining L0 candidates (rank >= k_lock)
        tail_scores: dict[int, tuple[float, int]] = {}
        for r_idx, (d, s) in enumerate(l0):
            if d in locked_set:
                continue
            if mode == "ub_rrf_lock":
                tail_scores[d] = (1.0 / (60.0 + r_idx + 1), 1)
            else:
                tail_scores[d] = (s, 1)

        if alt:
            alt_top1 = max(alt[0][1], 1e-4)
            l0_anchor = l0[min(k_lock, len(l0)) - 1][1] if l0 else alt_top1
            novel_cands: list[tuple[int, float, int]] = []
            for r_idx, (d, s) in enumerate(alt[:8]):
                if d in l0_10_set and d in tail_scores:
                    continue
                if d in locked_set:
                    continue
                is_novel_10 = d not in l0_10_set
                cos_v = cos_lookup.get((qi, d))
                if mode in ("ub_filter_rel", "ub_rescore_anchor") or (mode == "ub_rrf_lock" and tau_cos > -1.0):
                    if cos_v is None or cos_v < tau_cos:
                        continue
                rel_s = s / alt_top1
                if mode == "ub_rescore_anchor":
                    cos01 = max(0.0, min(1.0, (cos_v + 1.0) * 0.5)) if cos_v is not None else 0.0
                    comb = beta_ub * cos01 + (1.0 - beta_ub) * rel_s
                    mapped = alpha * comb * l0_anchor
                elif mode == "ub_rrf_lock":
                    mapped = alpha / (60.0 + r_idx + 1)
                    if cos_v is not None and beta_ub > 0.0:
                        cos01 = max(0.0, min(1.0, (cos_v + 1.0) * 0.5))
                        mapped *= (1.0 - beta_ub) + beta_ub * (0.5 + cos01)
                else:
                    mapped = alpha * rel_s * l0_anchor
                novel_cands.append((d, mapped, r_idx, is_novel_10))

            if mode in ("ub_rescore_anchor", "ub_rrf_lock"):
                novel_cands.sort(key=lambda x: (-x[1], x[2], x[0]))

            kept_novel = 0
            for d, mapped, _, is_novel_10 in novel_cands:
                if is_novel_10:
                    if kept_novel >= max_novel:
                        continue
                    kept_novel += 1
                if d in tail_scores:
                    old_s, in_l0 = tail_scores[d]
                    if mode == "ub_rrf_lock":
                        tail_scores[d] = (old_s + mapped, in_l0)
                    elif mapped > old_s:
                        tail_scores[d] = (mapped, in_l0)
                else:
                    tail_scores[d] = (mapped, 0)

        rem = sorted(tail_scores.items(), key=lambda kv: (-kv[1][0], -kv[1][1], kv[0]))
        merged = locked_docs + [d for d, _ in rem]
        merged = merged[:100]

        top10 = merged[:10]
        top10_set = set(top10)
        top100_set = set(merged)
        l0_rel10 = {d for d in l0_10_set if d in qrels}
        l0_rel100 = {d for d in l0_100_set if d in qrels}
        l0_qnp10 = {d for d in l0_10_set if d not in qrels}
        l0_qnp100 = {d for d in l0_100_set if d not in qrels}

        hit_rel = False
        rr = 0.0
        for rank, d in enumerate(top10, start=1):
            if d in qrels:
                rel10_total += 1
                per_ds[ds_name]["rel10"] += 1
                if not hit_rel:
                    hit_rel = True
                    rr = 1.0 / rank
                if d not in l0_rel10:
                    new10 += 1
                    per_ds[ds_name]["new10"] += 1
            elif d not in l0_qnp10:
                qnp10 += 1
                per_ds[ds_name]["qnp10"] += 1
        for d in l0_rel10:
            if d not in top10_set:
                disp10 += 1
                per_ds[ds_name]["disp10"] += 1

        for d in merged:
            if d in qrels:
                rel100_total += 1
                if d not in l0_rel100:
                    new100 += 1
                    per_ds[ds_name]["net100"] += 1
            elif d not in l0_qnp100:
                qnp100 += 1
        for d in l0_rel100:
            if d not in top100_set:
                disp100 += 1
                per_ds[ds_name]["net100"] -= 1

        if hit_rel:
            hit10_sum += 1.0
        mrr10_sum += rr
        if qrels:
            rec100_sum += len(top100_set & qrels) / len(qrels)

    nq = len(cohort_qis)
    for d_rec in per_ds.values():
        d_rec["net10"] = d_rec["new10"] - d_rec["disp10"]
    return {
        "mode": mode,
        "k_lock": k_lock,
        "alpha": alpha,
        "tau_cos": tau_cos,
        "max_novel": max_novel,
        "beta_ub": beta_ub,
        "rel_hits_at_10": rel10_total,
        "recovered_rel_at_10": new10,
        "displaced_l0_at_10": disp10,
        "net_gain_at_10": new10 - disp10,
        "qnp_pulls_at_10": qnp10,
        "rel_hits_at_100": rel100_total,
        "net_gain_at_100": new100 - disp100,
        "qnp_pulls_at_100": qnp100,
        "hit_at_10": round(hit10_sum / nq, 6),
        "recall_at_100": round(rec100_sum / nq, 6),
        "mrr_at_10": round(mrr10_sum / nq, 6),
        "per_dataset": per_ds,
    }


def summarize_budgets(points: list[dict], budgets: tuple[int, ...] = (0, 100, 250, 500, 1000, 2500)) -> dict:
    zero_disp = max(
        (p for p in points if p["displaced_l0_at_10"] == 0),
        key=lambda p: (p["net_gain_at_10"], -p["qnp_pulls_at_10"], p["net_gain_at_100"]),
        default=None,
    )
    matched = {}
    for b in budgets:
        best = max(
            (p for p in points if p["qnp_pulls_at_10"] <= b),
            key=lambda p: (p["net_gain_at_10"], -p["displaced_l0_at_10"], -p["qnp_pulls_at_10"], p["net_gain_at_100"]),
            default=None,
        )
        matched[f"qnp_le_{b}"] = best
    return {"zero_disp_best": zero_disp, "matched_budgets": matched}


def main() -> int:
    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    queries, q_lookup = load_l0_and_dev()
    cohort_qis = select_cohort_indices(queries)

    a123_hits, a123_us = load_arm_hits(
        CACHE_DIR / "round1_candidates" / "arm_A123_Combined_CPU_alts.jsonl",
        q_lookup,
        len(queries),
    )
    a4_hits, a4_us = load_arm_hits(
        CACHE_DIR / "round2_candidates" / "arm_A4_LFM3_Paraphrase_alts.jsonl",
        q_lookup,
        len(queries),
    )
    a123_p4_hits, a123_p4_us = load_arm_hits(
        CACHE_DIR / "round2_candidates" / "arm_A123_plus_A4_alts.jsonl",
        q_lookup,
        len(queries),
    )
    snippets = load_snippets(
        [
            CACHE_DIR / "round1_candidates" / "doc_snippets.jsonl",
            CACHE_DIR / "round2_candidates" / "doc_snippets.jsonl",
        ]
    )

    # Collect top-8 novel alternate candidates per cohort query (prioritizing non-quora first so unique texts <= 25,000)
    ds_priority = {"trec-covid": 0, "scidocs": 1, "arguana": 2, "quora": 3}
    ordered_cohort = sorted(
        cohort_qis,
        key=lambda qi: (ds_priority[queries[qi]["dataset"]], queries[qi]["top1_score"], qi),
    )

    pairs: list[tuple[int, int, str]] = []  # (qi, doc_idx, dataset)
    pair_seen: set[tuple[int, int]] = set()
    needed_q: set[int] = set(cohort_qis)
    needed_docs: set[tuple[str, int]] = set()
    missing_snippets = 0

    for max_rank in (4, 6, 8):
        # Incremental collection; we just run 1 clean pass up to 8 and break if text cap reached
        pass

    for qi in ordered_cohort:
        q = queries[qi]
        ds_name = q["dataset"]
        l0_10_set = {d for d, _ in q["l0_hits"][:10]}
        for arm_hits in (a123_p4_hits[qi], a123_hits[qi], a4_hits[qi]):
            novel_cnt = 0
            for d, _ in arm_hits:
                if d in l0_10_set:
                    continue
                if novel_cnt >= 8:
                    break
                novel_cnt += 1
                key_doc = (ds_name, d)
                if key_doc not in snippets:
                    missing_snippets += 1
                    continue
                if len(needed_q) + len(needed_docs) >= 25000 and key_doc not in needed_docs:
                    continue
                needed_docs.add(key_doc)
                if (qi, d) not in pair_seen:
                    pair_seen.add((qi, d))
                    pairs.append((qi, d, ds_name))

    unique_q_list = sorted(needed_q)
    unique_doc_list = sorted(needed_docs)
    all_texts = [queries[qi]["text"] for qi in unique_q_list] + [snippets[kd] for kd in unique_doc_list]
    q_to_row = {qi: idx for idx, qi in enumerate(unique_q_list)}
    doc_to_row = {kd: len(unique_q_list) + idx for idx, kd in enumerate(unique_doc_list)}

    print(
        f"Encoding {len(unique_q_list)} queries + {len(unique_doc_list)} unique docs = {len(all_texts)} texts "
        f"({len(pairs)} pairs, missing_snippets={missing_snippets}) with UltraBERT-150M...",
        flush=True,
    )
    embs, receipt = encode_texts_ultrabert(all_texts, batch_size=128, max_length=128)
    receipt["cohort_queries"] = len(cohort_qis)
    receipt["unique_queries_encoded"] = len(unique_q_list)
    receipt["unique_docs_encoded"] = len(unique_doc_list)
    receipt["candidate_pairs_scored"] = len(pairs)
    receipt["missing_snippets"] = missing_snippets

    # Compute cosines vectorized on CPU
    q_rows = np.array([q_to_row[qi] for qi, _, _ in pairs], dtype=np.int32)
    d_rows = np.array([doc_to_row[(ds, d)] for _, d, ds in pairs], dtype=np.int32)
    cos_vals = np.sum(embs[q_rows] * embs[d_rows], axis=1).astype(np.float32)

    cos_lookup: dict[tuple[int, int], float] = {}
    for (qi, d, _), cv in zip(pairs, cos_vals.tolist()):
        cos_lookup[(qi, d)] = float(cv)

    np.savez_compressed(
        CACHE_DIR / "ub_premerge_scores.npz",
        pair_qi=np.array([p[0] for p in pairs], dtype=np.int32),
        pair_doc=np.array([p[1] for p in pairs], dtype=np.int32),
        cos=cos_vals,
    )
    (CACHE_DIR / "ub_premerge_receipt.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(f"GPU Window 2 cleaned VRAM: {receipt['nvidia_smi_after_cleanup']} ({receipt['encode_seconds']}s)", flush=True)

    # Cohort L0 baseline stats
    l0_cohort_rel10 = sum(1 for qi in cohort_qis for d, _ in queries[qi]["l0_hits"][:10] if d in queries[qi]["qrels"])
    l0_cohort_rel100 = sum(1 for qi in cohort_qis for d, _ in queries[qi]["l0_hits"][:100] if d in queries[qi]["qrels"])
    l0_cohort_hit10 = sum(
        1 for qi in cohort_qis if any(d in queries[qi]["qrels"] for d, _ in queries[qi]["l0_hits"][:10])
    ) / len(cohort_qis)

    # Standalone discrimination ROC-AUC on novel candidate sets
    auc_summary: dict[str, dict] = {}
    for arm_name, arm_hits in (
        ("A123_Combined_CPU", a123_hits),
        ("A4_LFM3_Paraphrase", a4_hits),
        ("A123_plus_A4", a123_p4_hits),
    ):
        cand_rows = []
        for qi in cohort_qis:
            q = queries[qi]
            alt = arm_hits[qi]
            if not alt:
                continue
            alt_top1 = max(alt[0][1], 1e-4)
            l0_10_set = {d for d, _ in q["l0_hits"][:10]}
            novel_cnt = 0
            for d, s in alt:
                if d in l0_10_set:
                    continue
                if novel_cnt >= 8:
                    break
                novel_cnt += 1
                cv = cos_lookup.get((qi, d))
                if cv is None:
                    continue
                cand_rows.append((q["dataset"], cv, s, s / alt_top1, 1 if d in q["qrels"] else 0))

        ds_aucs = {}
        for scope in ("all", *DS_ORDER):
            sub = cand_rows if scope == "all" else [r for r in cand_rows if r[0] == scope]
            if not sub:
                continue
            y = np.array([r[4] for r in sub], dtype=np.int32)
            ds_aucs[scope] = {
                "pairs": len(sub),
                "pos_rel": int(y.sum()),
                "auc_ub_cos": roc_auc_binary(np.array([r[1] for r in sub], dtype=np.float64), y),
                "auc_alt_raw_qps": roc_auc_binary(np.array([r[2] for r in sub], dtype=np.float64), y),
                "auc_alt_rel_qps": roc_auc_binary(np.array([r[3] for r in sub], dtype=np.float64), y),
            }
        auc_summary[arm_name] = ds_aucs

    # Sweep QPS-only vs UB-Filter vs UB-Rescore vs UB-RRF on matched cohort
    arms_out = {}
    for arm_name, arm_hits in (("A123_Combined_CPU", a123_hits), ("A123_plus_A4", a123_p4_hits), ("A4_LFM3_Paraphrase", a4_hits)):
        qps_pts = []
        ub_filter_pts = []
        ub_rescore_pts = []
        ub_rrf_pts = []

        for k_lock in (5, 6, 7, 8):
            for max_novel in (1, 2, 3, 8):
                for alpha in (0.75, 0.90, 1.00, 1.15, 1.35):
                    qps_pts.append(eval_cohort_policy(queries, cohort_qis, arm_hits, cos_lookup, k_lock, "qps_rel_anchor", alpha, -2.0, max_novel))
                    for tau in (0.25, 0.35, 0.45, 0.55, 0.65):
                        ub_filter_pts.append(eval_cohort_policy(queries, cohort_qis, arm_hits, cos_lookup, k_lock, "ub_filter_rel", alpha, tau, max_novel))
                for alpha in (0.85, 1.00, 1.20):
                    for tau in (0.25, 0.40, 0.55):
                        for beta in (0.25, 0.50, 0.75, 1.00):
                            ub_rescore_pts.append(eval_cohort_policy(queries, cohort_qis, arm_hits, cos_lookup, k_lock, "ub_rescore_anchor", alpha, tau, max_novel, beta_ub=beta))
                for w in (0.35, 0.65, 1.00):
                    qps_pts.append(eval_cohort_policy(queries, cohort_qis, arm_hits, cos_lookup, k_lock, "ub_rrf_lock", w, -2.0, max_novel, beta_ub=0.0))
                    for tau in (0.30, 0.45, 0.55):
                        for beta in (0.0, 0.50, 1.0):
                            ub_rrf_pts.append(eval_cohort_policy(queries, cohort_qis, arm_hits, cos_lookup, k_lock, "ub_rrf_lock", w, tau, max_novel, beta_ub=beta))

        arms_out[arm_name] = {
            "pure_qps_summary": summarize_budgets(qps_pts),
            "a5a_ub_filter_summary": summarize_budgets(ub_filter_pts),
            "a5b_ub_rescore_summary": summarize_budgets(ub_rescore_pts),
            "a5c_ub_rrf_summary": summarize_budgets(ub_rrf_pts),
            "ub_all_summary": summarize_budgets(ub_filter_pts + ub_rescore_pts + ub_rrf_pts),
        }

    out = {
        "schema": "phoenix.contextual_retrieval_02.round3_ub_premerge/v1",
        "cohort_queries": len(cohort_qis),
        "cohort_l0_baseline": {
            "rel_hits_at_10": l0_cohort_rel10,
            "rel_hits_at_100": l0_cohort_rel100,
            "hit_at_10": round(l0_cohort_hit10, 6),
        },
        "ub_receipt": receipt,
        "standalone_discrimination_auc": auc_summary,
        "arms": arms_out,
    }
    out_path = RESULTS_DIR / "round3_ub_premerge.json"
    out_path.write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
    print(f"Saved Round 3 UltraBERT pre-merge results to {out_path}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())