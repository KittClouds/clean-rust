#!/usr/bin/env python3
"""Iteration 1 Step 2 (GPU Window 1): Frozen UltraBERT-150M 1-pass-per-text feature & MLM extraction."""
from __future__ import annotations

import json
import os
import subprocess
import time
from collections import defaultdict
from pathlib import Path

import numpy as np

ROOT = Path(r"c:\code land\clean-rust")
IT1_DIR = Path(__file__).resolve().parent
DATA_DIR = IT1_DIR / "cache" / "data"
OUT_DIR = IT1_DIR / "cache" / "ub"
HF_CACHE_DIR = IT1_DIR / ".hf_cache"
UB_MODEL_DIR = Path(r"C:\phoenix-target-overgraph\ff-ub-01-20261014-v01\model")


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


def extract_vocab(tok, wrapper, vocab_words: list[str], device: str) -> dict:
    import torch

    space_ids = []
    bare_ids = []
    space_first = np.zeros(len(vocab_words), dtype=np.int32)
    bare_first = np.zeros(len(vocab_words), dtype=np.int32)
    space_len = np.zeros(len(vocab_words), dtype=np.int16)
    bare_len = np.zeros(len(vocab_words), dtype=np.int16)

    for i, w in enumerate(vocab_words):
        s_ids = tok(" " + w, add_special_tokens=False)["input_ids"]
        b_ids = tok(w, add_special_tokens=False)["input_ids"]
        if not s_ids:
            s_ids = [tok.unk_token_id or 0]
        if not b_ids:
            b_ids = [tok.unk_token_id or 0]
        space_ids.append(s_ids)
        bare_ids.append(b_ids)
        space_first[i] = int(s_ids[0])
        bare_first[i] = int(b_ids[0])
        space_len[i] = len(s_ids)
        bare_len[i] = len(b_ids)

    # Static embed_tokens average per word (using leading-space tokenization)
    emb_w = wrapper.ultrabert.embed_tokens.weight.detach().float().cpu().numpy()
    dim = emb_w.shape[1]
    emb_static = np.zeros((len(vocab_words), dim), dtype=np.float16)
    for i, s_ids in enumerate(space_ids):
        emb_static[i] = emb_w[s_ids].mean(axis=0).astype(np.float16)

    # Single-word contextualized hidden state through wrapper.ultrabert
    e_word = np.zeros((len(vocab_words), dim), dtype=np.float16)
    bs = 128
    for pos in range(0, len(vocab_words), bs):
        chunk = vocab_words[pos : pos + bs]
        enc = tok(chunk, padding=True, truncation=False, return_special_tokens_mask=True, return_tensors="pt")
        valid = (enc["attention_mask"].bool() & ~enc["special_tokens_mask"].bool()).to(device)
        inputs = {k: v.to(device) for k, v in enc.items() if k in ("input_ids", "attention_mask")}
        with torch.inference_mode():
            h = wrapper.ultrabert(**inputs)[0]
            m = valid.unsqueeze(-1)
            pooled = (h.float() * m).sum(1) / m.sum(1).clamp(min=1)
        assert torch.isfinite(pooled).all(), "Non-finite UB vocab embedding"
        e_word[pos : pos + len(chunk)] = pooled.cpu().numpy().astype(np.float16)

    return {
        "emb_static": emb_static,
        "e_word": e_word,
        "space_first": space_first,
        "bare_first": bare_first,
        "space_len": space_len,
        "bare_len": bare_len,
    }


def extract_texts_and_occs(
    tok,
    wrapper,
    texts: list[str],
    occs_by_text: dict[int, list[tuple[int, int, int]]],
    n_occs: int,
    device: str,
    max_tokens: int = 1024,
) -> dict:
    import torch
    import torch.nn.functional as F

    n_texts = len(texts)
    hidden_dim = int(wrapper.config.hidden_size)
    h_qmean = np.zeros((n_texts, hidden_dim), dtype=np.float16)
    h_focal = np.zeros((n_occs, hidden_dim), dtype=np.float16)
    occ_space_mode = np.ones(n_occs, dtype=np.int8)
    occ_fallback_spans = 0
    truncated_texts = 0

    tokenized = []
    lengths = []
    for txt in texts:
        enc = tok(
            txt,
            add_special_tokens=True,
            truncation=True,
            max_length=max_tokens,
            return_offsets_mapping=True,
            return_special_tokens_mask=True,
        )
        if len(enc["input_ids"]) >= max_tokens:
            truncated_texts += 1
        tokenized.append(enc)
        lengths.append(len(enc["input_ids"]))

    pad_id = tok.pad_token_id if tok.pad_token_id is not None else 0
    order = sorted(range(n_texts), key=lambda i: lengths[i])

    # Collect focal first-token hidden vectors for batched MLM head projection
    h_focal_first = np.zeros((n_occs, hidden_dim), dtype=np.float16)
    occ_src_tok_in_seq = np.zeros(n_occs, dtype=np.int32)

    pos = 0
    while pos < n_texts:
        max_l = lengths[order[min(n_texts - 1, pos + 31)]]
        bs = 32 if max_l <= 256 else (16 if max_l <= 512 else 8)
        chunk = order[pos : pos + bs]
        pos += bs

        L = max(lengths[i] for i in chunk)
        input_ids = np.full((len(chunk), L), pad_id, dtype=np.int64)
        attn_mask = np.zeros((len(chunk), L), dtype=np.int64)
        valid_masks = np.zeros((len(chunk), L), dtype=bool)
        for bi, ti in enumerate(chunk):
            ids = tokenized[ti]["input_ids"]
            spec = tokenized[ti]["special_tokens_mask"]
            li = len(ids)
            input_ids[bi, :li] = ids
            attn_mask[bi, :li] = 1
            valid_masks[bi, :li] = ~np.asarray(spec, dtype=bool)

        with torch.inference_mode():
            t_ids = torch.as_tensor(input_ids, device=device)
            t_mask = torch.as_tensor(attn_mask, device=device)
            h_seq = wrapper.ultrabert(input_ids=t_ids, attention_mask=t_mask)[0]
            assert torch.isfinite(h_seq).all(), "Non-finite UltraBERT hidden state"

            t_valid = torch.as_tensor(valid_masks, device=device).unsqueeze(-1)
            qmean = (h_seq.float() * t_valid).sum(1) / t_valid.sum(1).clamp(min=1)
            h_qmean[chunk] = qmean.cpu().numpy().astype(np.float16)

            h_seq_np = h_seq.float().cpu().numpy()

        for bi, ti in enumerate(chunk):
            occ_list = occs_by_text.get(ti)
            if not occ_list:
                continue
            offs = np.asarray(tokenized[ti]["offset_mapping"], dtype=np.int64)
            v_mask = valid_masks[bi, : len(offs)]
            ids_row = tokenized[ti]["input_ids"]
            for oid, cs, ce in occ_list:
                span_mask = (offs[:, 1] > cs) & (offs[:, 0] < ce) & v_mask & (offs[:, 1] > offs[:, 0])
                tok_idxs = np.where(span_mask)[0]
                if len(tok_idxs) == 0:
                    occ_fallback_spans += 1
                    valid_idxs = np.where(v_mask)[0]
                    if len(valid_idxs) > 0:
                        mid = 0.5 * (cs + ce)
                        centers = 0.5 * (offs[valid_idxs, 0] + offs[valid_idxs, 1])
                        tok_idxs = np.array([valid_idxs[int(np.argmin(np.abs(centers - mid)))]], dtype=np.int64)
                    else:
                        tok_idxs = np.array([0], dtype=np.int64)
                first_idx = int(tok_idxs[0])
                h_focal[oid] = h_seq_np[bi, tok_idxs, :].mean(axis=0).astype(np.float16)
                h_focal_first[oid] = h_seq_np[bi, first_idx, :].astype(np.float16)
                tid_seq = int(ids_row[first_idx])
                occ_src_tok_in_seq[oid] = tid_seq
                tok_str = tok.convert_ids_to_tokens([tid_seq])[0]
                occ_space_mode[oid] = 1 if (tok_str.startswith("\u0120") or tok_str.startswith("\u2581")) else 0

    return {
        "h_qmean": h_qmean,
        "h_focal": h_focal,
        "h_focal_first": h_focal_first,
        "occ_space_mode": occ_space_mode,
        "occ_src_tok_in_seq": occ_src_tok_in_seq,
        "occ_fallback_spans": occ_fallback_spans,
        "truncated_texts": truncated_texts,
        "max_seq_len": max(lengths) if lengths else 0,
    }


def score_mlm_pairs(
    wrapper,
    h_focal_first: np.ndarray,
    occ_space_mode: np.ndarray,
    occ_src_tok_in_seq: np.ndarray,
    pair_occ_idx: np.ndarray,
    pair_src_id: np.ndarray,
    pair_dst_id: np.ndarray,
    vocab: dict,
    device: str,
) -> dict:
    import torch
    import torch.nn.functional as F

    n_occs = len(h_focal_first)
    n_pairs = len(pair_occ_idx)
    occ_entropy = np.zeros(n_occs, dtype=np.float16)
    occ_max_other_logp = np.zeros(n_occs, dtype=np.float16)
    occ_src_logp = np.zeros(n_occs, dtype=np.float16)

    pair_logp_dst = np.zeros(n_pairs, dtype=np.float16)
    pair_logp_src = np.zeros(n_pairs, dtype=np.float16)
    pair_margin = np.zeros(n_pairs, dtype=np.float16)
    pair_gap_best = np.zeros(n_pairs, dtype=np.float16)
    pair_single_subword = np.zeros(n_pairs, dtype=np.int8)

    # Group pair indices by occ_idx for fast batch lookup on GPU
    pairs_by_occ: dict[int, list[int]] = defaultdict(list)
    for pi, oid in enumerate(pair_occ_idx.tolist()):
        pairs_by_occ[oid].append(pi)

    space_first = vocab["space_first"]
    bare_first = vocab["bare_first"]
    space_len = vocab["space_len"]
    bare_len = vocab["bare_len"]

    bs = 256
    for start in range(0, n_occs, bs):
        end = min(n_occs, start + bs)
        h_batch = torch.as_tensor(h_focal_first[start:end], device=device, dtype=torch.bfloat16)
        with torch.inference_mode():
            logits = wrapper.cls(wrapper.head(h_batch)).float()
            log_probs = F.log_softmax(logits, dim=-1)
            probs = log_probs.exp()
            ent = -(probs * log_probs).sum(dim=-1)
            assert torch.isfinite(log_probs).all() and torch.isfinite(ent).all(), "Non-finite MLM logits"

            # Mask out actual sequence token at focal position to find best alternative token in vocab
            src_toks = torch.as_tensor(occ_src_tok_in_seq[start:end], device=device, dtype=torch.long)
            src_lp = log_probs.gather(1, src_toks.unsqueeze(1)).squeeze(1)
            masked_lp = log_probs.clone()
            masked_lp.scatter_(1, src_toks.unsqueeze(1), -1e9)
            max_other_lp = masked_lp.max(dim=-1).values

        lp_np = log_probs.cpu().numpy()
        occ_entropy[start:end] = ent.cpu().numpy().astype(np.float16)
        occ_src_logp[start:end] = src_lp.cpu().numpy().astype(np.float16)
        occ_max_other_logp[start:end] = max_other_lp.cpu().numpy().astype(np.float16)

        for oid in range(start, end):
            plist = pairs_by_occ.get(oid)
            if not plist:
                continue
            local_i = oid - start
            use_space = bool(occ_space_mode[oid])
            best_other = float(occ_max_other_logp[oid])
            lp_row = lp_np[local_i]
            for pi in plist:
                sid = int(pair_src_id[pi])
                did = int(pair_dst_id[pi])
                s_tok = int(space_first[sid] if use_space else bare_first[sid])
                d_tok = int(space_first[did] if use_space else bare_first[did])
                d_len = int(space_len[did] if use_space else bare_len[did])
                l_src = float(lp_row[s_tok])
                l_dst = float(lp_row[d_tok])
                pair_logp_src[pi] = np.float16(l_src)
                pair_logp_dst[pi] = np.float16(l_dst)
                pair_margin[pi] = np.float16(l_dst - l_src)
                pair_gap_best[pi] = np.float16(l_dst - best_other)
                pair_single_subword[pi] = 1 if d_len == 1 else 0

    return {
        "occ_entropy": occ_entropy,
        "occ_src_logp": occ_src_logp,
        "occ_max_other_logp": occ_max_other_logp,
        "pair_logp_src": pair_logp_src,
        "pair_logp_dst": pair_logp_dst,
        "pair_margin": pair_margin,
        "pair_gap_best": pair_gap_best,
        "pair_single_subword": pair_single_subword,
    }


def main() -> int:
    setup_hf_env()
    smi_before = query_nvidia_smi()
    print(f"GPU preflight: {smi_before}", flush=True)
    if smi_before["memory_free_mib"] < 1500:
        raise RuntimeError(f"Insufficient free VRAM for UltraBERT (<1500 MiB): {smi_before}")

    import torch
    from transformers import AutoModelForMaskedLM, AutoTokenizer

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    device = "cuda"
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
    enc_params = sum(p.numel() for p in wrapper.ultrabert.parameters())
    assert enc_params == 151_032_576, f"Unexpected param count: {enc_params}"
    for p in wrapper.parameters():
        p.requires_grad_(False)
    wrapper.eval().to(device)
    torch.cuda.reset_peak_memory_stats()
    load_s = time.perf_counter() - t0
    print(f"Loaded UltraBERT-150M MLM wrapper in {load_s:.2f}s", flush=True)

    # 1. Vocab
    vocab_words = json.loads((DATA_DIR / "vocab_words.json").read_text(encoding="utf-8"))
    word_to_id = {w: i for i, w in enumerate(vocab_words)}
    vocab = extract_vocab(tok, wrapper, vocab_words, device)
    np.savez(OUT_DIR / "vocab.npz", **vocab)
    print(f"Extracted vocab ({len(vocab_words)} words)", flush=True)

    # 2. Supervision
    sup_ctxs = [json.loads(line) for line in (DATA_DIR / "sup_contexts.jsonl").open("r", encoding="utf-8")]
    sup_occs = json.loads((DATA_DIR / "sup_occurrences.json").read_text(encoding="utf-8"))
    sup_pairs = np.load(DATA_DIR / "sup_pairs.npz")
    sup_occs_by_ctx: dict[int, list[tuple[int, int, int]]] = defaultdict(list)
    for o in sup_occs:
        sup_occs_by_ctx[o["ctx_idx"]].append((o["occ_idx"], o["char_start"], o["char_end"]))
    sup_ext = extract_texts_and_occs(
        tok, wrapper, [c["text"] for c in sup_ctxs], sup_occs_by_ctx, len(sup_occs), device
    )
    sup_mlm = score_mlm_pairs(
        wrapper,
        sup_ext["h_focal_first"],
        sup_ext["occ_space_mode"],
        sup_ext["occ_src_tok_in_seq"],
        sup_pairs["occ_idx"],
        sup_pairs["src_id"],
        sup_pairs["dst_id"],
        vocab,
        device,
    )
    np.savez(
        OUT_DIR / "sup_feats.npz",
        h_qmean=sup_ext["h_qmean"],
        h_focal=sup_ext["h_focal"],
        occ_entropy=sup_mlm["occ_entropy"],
        occ_src_logp=sup_mlm["occ_src_logp"],
        occ_max_other_logp=sup_mlm["occ_max_other_logp"],
        pair_logp_src=sup_mlm["pair_logp_src"],
        pair_logp_dst=sup_mlm["pair_logp_dst"],
        pair_margin=sup_mlm["pair_margin"],
        pair_gap_best=sup_mlm["pair_gap_best"],
        pair_single_subword=sup_mlm["pair_single_subword"],
    )
    print(f"Extracted supervision ({len(sup_ctxs)} ctxs, {len(sup_occs)} occs, fallbacks={sup_ext['occ_fallback_spans']})", flush=True)

    # 3. BEIR DEV
    beir_qs = [json.loads(line) for line in (DATA_DIR / "beir_dev_queries.jsonl").open("r", encoding="utf-8")]
    beir_occs = json.loads((DATA_DIR / "beir_dev_occurrences.json").read_text(encoding="utf-8"))
    beir_pairs = np.load(DATA_DIR / "beir_dev_pairs.npz")
    beir_occs_by_q: dict[int, list[tuple[int, int, int]]] = defaultdict(list)
    for o in beir_occs:
        beir_occs_by_q[o["q_idx"]].append((o["occ_idx"], o["char_start"], o["char_end"]))
    beir_ext = extract_texts_and_occs(
        tok, wrapper, [q["text"] for q in beir_qs], beir_occs_by_q, len(beir_occs), device
    )
    beir_mlm = score_mlm_pairs(
        wrapper,
        beir_ext["h_focal_first"],
        beir_ext["occ_space_mode"],
        beir_ext["occ_src_tok_in_seq"],
        beir_pairs["occ_idx"],
        beir_pairs["src_id"],
        beir_pairs["dst_id"],
        vocab,
        device,
    )
    np.savez(
        OUT_DIR / "beir_feats.npz",
        h_qmean=beir_ext["h_qmean"],
        h_focal=beir_ext["h_focal"],
        occ_entropy=beir_mlm["occ_entropy"],
        occ_src_logp=beir_mlm["occ_src_logp"],
        occ_max_other_logp=beir_mlm["occ_max_other_logp"],
        pair_logp_src=beir_mlm["pair_logp_src"],
        pair_logp_dst=beir_mlm["pair_logp_dst"],
        pair_margin=beir_mlm["pair_margin"],
        pair_gap_best=beir_mlm["pair_gap_best"],
        pair_single_subword=beir_mlm["pair_single_subword"],
    )
    print(f"Extracted BEIR DEV ({len(beir_qs)} qs, {len(beir_occs)} occs, fallbacks={beir_ext['occ_fallback_spans']})", flush=True)

    # 4. Adversarial 36
    adv_cases = json.loads((DATA_DIR / "adv_cases.json").read_text(encoding="utf-8"))
    adv_occs_by_i = {i: [(i, c["char_start"], c["char_end"])] for i, c in enumerate(adv_cases)}
    adv_ext = extract_texts_and_occs(
        tok, wrapper, [c["query"] for c in adv_cases], adv_occs_by_i, len(adv_cases), device
    )
    adv_occ_idx = np.arange(len(adv_cases), dtype=np.int32)
    adv_src_id = np.array([word_to_id[c["src_tok"]] for c in adv_cases], dtype=np.int32)
    adv_dst_id = np.array([word_to_id[c["dst_tok"]] for c in adv_cases], dtype=np.int32)
    adv_mlm = score_mlm_pairs(
        wrapper,
        adv_ext["h_focal_first"],
        adv_ext["occ_space_mode"],
        adv_ext["occ_src_tok_in_seq"],
        adv_occ_idx,
        adv_src_id,
        adv_dst_id,
        vocab,
        device,
    )
    np.savez(
        OUT_DIR / "adv_feats.npz",
        h_qmean=adv_ext["h_qmean"],
        h_focal=adv_ext["h_focal"],
        occ_entropy=adv_mlm["occ_entropy"],
        occ_src_logp=adv_mlm["occ_src_logp"],
        occ_max_other_logp=adv_mlm["occ_max_other_logp"],
        pair_logp_src=adv_mlm["pair_logp_src"],
        pair_logp_dst=adv_mlm["pair_logp_dst"],
        pair_margin=adv_mlm["pair_margin"],
        pair_gap_best=adv_mlm["pair_gap_best"],
        pair_single_subword=adv_mlm["pair_single_subword"],
    )

    torch.cuda.synchronize()
    peak_alloc = round(torch.cuda.max_memory_allocated() / (1024**2), 2)
    peak_res = round(torch.cuda.max_memory_reserved() / (1024**2), 2)
    total_s = round(time.perf_counter() - t0, 3)

    del wrapper
    torch.cuda.empty_cache()
    smi_after = query_nvidia_smi()

    receipt = {
        "schema": "phoenix.contextual_retrieval.ub_extract_receipt/v1",
        "model": "dmis-lab/UltraBERT-150M",
        "dtype": "bf16",
        "encoder_parameters": enc_params,
        "load_seconds": round(load_s, 3),
        "total_gpu_window_seconds": total_s,
        "peak_cuda_allocated_mib": peak_alloc,
        "peak_cuda_reserved_mib": peak_res,
        "nvidia_smi_before": smi_before,
        "nvidia_smi_after_cleanup": smi_after,
        "sup_stats": {
            "contexts": len(sup_ctxs),
            "occs": len(sup_occs),
            "fallbacks": sup_ext["occ_fallback_spans"],
            "truncated": sup_ext["truncated_texts"],
            "max_seq_len": sup_ext["max_seq_len"],
        },
        "beir_stats": {
            "queries": len(beir_qs),
            "occs": len(beir_occs),
            "fallbacks": beir_ext["occ_fallback_spans"],
            "truncated": beir_ext["truncated_texts"],
            "max_seq_len": beir_ext["max_seq_len"],
        },
    }
    (OUT_DIR / "extract_receipt.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(f"UltraBERT GPU Window 1 complete in {total_s}s (peak alloc={peak_alloc} MiB)", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
