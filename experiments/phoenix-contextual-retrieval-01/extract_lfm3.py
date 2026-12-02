#!/usr/bin/env python3
"""Iteration 1 Step 3 (GPU Window 2): Frozen LFM3-1.7B-Base dual-depth 1-pass-per-text feature & LM extraction."""
from __future__ import annotations

import json
import os
import re
import subprocess
import time
from collections import defaultdict
from pathlib import Path

import numpy as np

ROOT = Path(r"c:\code land\clean-rust")
IT1_DIR = Path(__file__).resolve().parent
DATA_DIR = IT1_DIR / "cache" / "data"
OUT_DIR = IT1_DIR / "cache" / "lfm3"
HF_CACHE_DIR = IT1_DIR / ".hf_cache"
LFM3_MODEL_DIR = ROOT / "experiments" / "ff-lfm3-00" / "model"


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


def compile_negation_and_modality_flags(text: str) -> tuple[int, int]:
    """Matches FF-LFM3-09 compile_negation_and_modality polarity/modal cues + general query negation."""
    q = text.strip()
    is_neg = 0
    is_modal = 0
    if re.match(r"^Is it false that\s+", q) or re.match(r"^Is it disproven\b", q) or re.search(r"\bdeny that\b", q):
        is_neg = 1
    if re.search(r"\b(currently not hold|does not hold|do not hold|is not holding|not hold|not|never|neither|nor|without|cannot|can't|won't|isn't|aren't|wasn't|weren't|doesn't|don't|didn't)\b", q, re.IGNORECASE):
        is_neg = 1
    if re.search(r"\b(whether|must|may|might|should|could|would|confirm|verify|establish)\b", q, re.IGNORECASE):
        is_modal = 1
    return is_neg, is_modal


def load_lfm3_config_local():
    from transformers.dynamic_module_utils import get_class_from_dynamic_module

    cfg_cls = get_class_from_dynamic_module(
        "configuration_lfm3.Lfm3Config",
        str(LFM3_MODEL_DIR),
        local_files_only=True,
    )
    cfg_cls._rope_type_labels = cfg_cls._attention_layer_types
    cfg_cls.ignore_keys_at_rope_validation = {"partial_rotary_factor"}
    orig_convert = cfg_cls.convert_rope_params_to_dict

    def _patched_convert(self, **kwargs):
        res = orig_convert(self, **kwargs)
        if isinstance(self.rope_parameters, dict) and "full_attention" in self.rope_parameters:
            self.rope_parameters.pop("rope_theta", None)
            self.rope_parameters.pop("partial_rotary_factor", None)
        return res

    cfg_cls.convert_rope_params_to_dict = _patched_convert
    cfg = cfg_cls.from_pretrained(str(LFM3_MODEL_DIR), local_files_only=True)
    raw_cfg = json.loads((LFM3_MODEL_DIR / "config.json").read_text(encoding="utf-8"))
    cfg.layer_types = list(raw_cfg["layer_types"])
    return cfg


def extract_vocab(tok, wrapper, vocab_words: list[str], device: str) -> dict:
    import torch

    space_ids = []
    bare_ids = []
    space_first = np.zeros(len(vocab_words), dtype=np.int32)
    bare_first = np.zeros(len(vocab_words), dtype=np.int32)
    space_len = np.zeros(len(vocab_words), dtype=np.int16)
    bare_len = np.zeros(len(vocab_words), dtype=np.int16)

    unk_or_eos = tok.unk_token_id if tok.unk_token_id is not None else (tok.eos_token_id or 0)
    for i, w in enumerate(vocab_words):
        s_ids = tok(" " + w, add_special_tokens=False)["input_ids"]
        b_ids = tok(w, add_special_tokens=False)["input_ids"]
        if not s_ids:
            s_ids = [unk_or_eos]
        if not b_ids:
            b_ids = [unk_or_eos]
        space_ids.append(s_ids)
        bare_ids.append(b_ids)
        space_first[i] = int(s_ids[0])
        bare_first[i] = int(b_ids[0])
        space_len[i] = len(s_ids)
        bare_len[i] = len(b_ids)

    emb_w = wrapper.model.embed_tokens.weight.detach().float().cpu().numpy()
    dim = emb_w.shape[1]
    emb_static = np.zeros((len(vocab_words), dim), dtype=np.float16)
    for i, s_ids in enumerate(space_ids):
        emb_static[i] = emb_w[s_ids].mean(axis=0).astype(np.float16)

    # Single-word dual-depth (L14_conv, L15_global) prototypes using leading-space canonical tokenization
    e14_word = np.zeros((len(vocab_words), dim), dtype=np.float16)
    e15_word = np.zeros((len(vocab_words), dim), dtype=np.float16)

    captured = {}
    h14 = wrapper.model.layers[13].register_forward_hook(lambda _m, _a, out: captured.__setitem__("L14", out.detach()))
    h15 = wrapper.model.layers[14].register_forward_hook(lambda _m, _a, out: captured.__setitem__("L15", out.detach()))
    try:
        bs = 128
        for pos in range(0, len(vocab_words), bs):
            chunk = [" " + w for w in vocab_words[pos : pos + bs]]
            enc = tok(chunk, padding=True, truncation=False, return_special_tokens_mask=True, return_tensors="pt")
            valid = (enc["attention_mask"].bool() & ~enc["special_tokens_mask"].bool()).to(device)
            with torch.inference_mode():
                _ = wrapper.model(
                    input_ids=enc["input_ids"].to(device),
                    attention_mask=enc["attention_mask"].to(device),
                    use_cache=False,
                )
                m = valid.unsqueeze(-1)
                denom = m.sum(1).clamp(min=1)
                p14 = (captured["L14"].float() * m).sum(1) / denom
                p15 = (captured["L15"].float() * m).sum(1) / denom
            assert torch.isfinite(p14).all() and torch.isfinite(p15).all(), "Non-finite LFM3 vocab embedding"
            e14_word[pos : pos + len(chunk)] = p14.cpu().numpy().astype(np.float16)
            e15_word[pos : pos + len(chunk)] = p15.cpu().numpy().astype(np.float16)
    finally:
        h14.remove()
        h15.remove()

    return {
        "emb_static": emb_static,
        "e14_word": e14_word,
        "e15_word": e15_word,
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

    n_texts = len(texts)
    hidden_dim = int(wrapper.config.hidden_size)
    h15_end = np.zeros((n_texts, hidden_dim), dtype=np.float16)
    h14_focal = np.zeros((n_occs, hidden_dim), dtype=np.float16)
    h15_focal = np.zeros((n_occs, hidden_dim), dtype=np.float16)
    h_prefix_norm = np.zeros((n_occs, hidden_dim), dtype=np.float16)
    occ_space_mode = np.ones(n_occs, dtype=np.int8)
    occ_src_tok_in_seq = np.zeros(n_occs, dtype=np.int32)
    text_neg_flag = np.zeros(n_texts, dtype=np.int8)
    text_modal_flag = np.zeros(n_texts, dtype=np.int8)
    occ_fallback_spans = 0
    truncated_texts = 0

    tokenized = []
    lengths = []
    for ti, txt in enumerate(texts):
        is_neg, is_modal = compile_negation_and_modality_flags(txt)
        text_neg_flag[ti] = is_neg
        text_modal_flag[ti] = is_modal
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

    pad_id = tok.pad_token_id if tok.pad_token_id is not None else (tok.eos_token_id or 0)
    order = sorted(range(n_texts), key=lambda i: lengths[i])

    captured = {}
    hook14 = wrapper.model.layers[13].register_forward_hook(lambda _m, _a, out: captured.__setitem__("L14", out.detach()))
    hook15 = wrapper.model.layers[14].register_forward_hook(lambda _m, _a, out: captured.__setitem__("L15", out.detach()))

    try:
        pos = 0
        while pos < n_texts:
            max_l = lengths[order[min(n_texts - 1, pos + 15)]]
            bs = 16 if max_l <= 256 else (8 if max_l <= 512 else 4)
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
                out = wrapper.model(input_ids=t_ids, attention_mask=t_mask, use_cache=False)
                l14_np = captured["L14"].float().cpu().numpy()
                l15_np = captured["L15"].float().cpu().numpy()
                lnorm_np = out.last_hidden_state.float().cpu().numpy()
                assert np.isfinite(l14_np).all() and np.isfinite(l15_np).all() and np.isfinite(lnorm_np).all(), "Non-finite LFM3 states"

            for bi, ti in enumerate(chunk):
                li = lengths[ti]
                v_mask = valid_masks[bi, :li]
                valid_idxs = np.where(v_mask)[0]
                end_idx = int(valid_idxs[-1]) if len(valid_idxs) > 0 else max(0, li - 1)
                h15_end[ti] = l15_np[bi, end_idx, :].astype(np.float16)

                occ_list = occs_by_text.get(ti)
                if not occ_list:
                    continue
                offs = np.asarray(tokenized[ti]["offset_mapping"], dtype=np.int64)
                ids_row = tokenized[ti]["input_ids"]
                for oid, cs, ce in occ_list:
                    span_mask = (offs[:, 1] > cs) & (offs[:, 0] < ce) & v_mask & (offs[:, 1] > offs[:, 0])
                    tok_idxs = np.where(span_mask)[0]
                    if len(tok_idxs) == 0:
                        occ_fallback_spans += 1
                        if len(valid_idxs) > 0:
                            mid = 0.5 * (cs + ce)
                            centers = 0.5 * (offs[valid_idxs, 0] + offs[valid_idxs, 1])
                            tok_idxs = np.array([valid_idxs[int(np.argmin(np.abs(centers - mid)))]], dtype=np.int64)
                        else:
                            tok_idxs = np.array([0], dtype=np.int64)
                    first_idx = int(tok_idxs[0])
                    prefix_idx = first_idx - 1 if first_idx > 0 else 0
                    h14_focal[oid] = l14_np[bi, tok_idxs, :].mean(axis=0).astype(np.float16)
                    h15_focal[oid] = l15_np[bi, tok_idxs, :].mean(axis=0).astype(np.float16)
                    h_prefix_norm[oid] = lnorm_np[bi, prefix_idx, :].astype(np.float16)
                    tid_seq = int(ids_row[first_idx])
                    occ_src_tok_in_seq[oid] = tid_seq
                    tok_str = tok.convert_ids_to_tokens([tid_seq])[0]
                    occ_space_mode[oid] = 1 if (tok_str.startswith("\u0120") or tok_str.startswith("\u2581")) else 0
    finally:
        hook14.remove()
        hook15.remove()

    return {
        "h15_end": h15_end,
        "h14_focal": h14_focal,
        "h15_focal": h15_focal,
        "h_prefix_norm": h_prefix_norm,
        "occ_space_mode": occ_space_mode,
        "occ_src_tok_in_seq": occ_src_tok_in_seq,
        "text_neg_flag": text_neg_flag,
        "text_modal_flag": text_modal_flag,
        "occ_fallback_spans": occ_fallback_spans,
        "truncated_texts": truncated_texts,
        "max_seq_len": max(lengths) if lengths else 0,
    }


def score_lm_pairs(
    wrapper,
    h_prefix_norm: np.ndarray,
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

    n_occs = len(h_prefix_norm)
    n_pairs = len(pair_occ_idx)
    occ_entropy = np.zeros(n_occs, dtype=np.float16)
    occ_max_other_logp = np.zeros(n_occs, dtype=np.float16)
    occ_src_logp = np.zeros(n_occs, dtype=np.float16)

    pair_logp_src = np.zeros(n_pairs, dtype=np.float16)
    pair_logp_dst = np.zeros(n_pairs, dtype=np.float16)
    pair_margin = np.zeros(n_pairs, dtype=np.float16)
    pair_gap_best = np.zeros(n_pairs, dtype=np.float16)
    pair_single_subword = np.zeros(n_pairs, dtype=np.int8)

    pairs_by_occ: dict[int, list[int]] = defaultdict(list)
    for pi, oid in enumerate(pair_occ_idx.tolist()):
        pairs_by_occ[oid].append(pi)

    space_first = vocab["space_first"]
    bare_first = vocab["bare_first"]
    space_len = vocab["space_len"]
    bare_len = vocab["bare_len"]

    bs = 128
    for start in range(0, n_occs, bs):
        end = min(n_occs, start + bs)
        h_batch = torch.as_tensor(h_prefix_norm[start:end], device=device, dtype=torch.bfloat16)
        with torch.inference_mode():
            logits = wrapper.lm_head(h_batch).float()
            log_probs = F.log_softmax(logits, dim=-1)
            probs = log_probs.exp()
            ent = -(probs * log_probs).sum(dim=-1)
            assert torch.isfinite(log_probs).all() and torch.isfinite(ent).all(), "Non-finite LFM3 LM logits"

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
    if smi_before["memory_free_mib"] < 4500:
        raise RuntimeError(f"Insufficient free VRAM for LFM3-1.7B (<4500 MiB): {smi_before}")

    import torch
    import transformers.utils as _tf_utils
    import transformers.utils.import_utils as _tf_import_utils

    _tf_import_utils._triton_available = False
    _tf_utils.is_triton_available = lambda: False

    from transformers import AutoModelForCausalLM, AutoTokenizer

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    device = "cuda"
    t0 = time.perf_counter()

    lfm3_cfg = load_lfm3_config_local()
    tok = AutoTokenizer.from_pretrained(str(LFM3_MODEL_DIR), config=lfm3_cfg, local_files_only=True)
    if tok.pad_token_id is None:
        tok.pad_token_id = tok.eos_token_id
    wrapper, loading_info = AutoModelForCausalLM.from_pretrained(
        str(LFM3_MODEL_DIR),
        config=lfm3_cfg,
        local_files_only=True,
        trust_remote_code=True,
        dtype=torch.bfloat16,
        output_loading_info=True,
    )
    if loading_info.get("missing_keys") or loading_info.get("mismatched_keys") or loading_info.get("unexpected_keys"):
        raise RuntimeError(f"LFM3 load error: {loading_info}")
    backbone_params = sum(p.numel() for p in wrapper.model.parameters())
    for p in wrapper.parameters():
        p.requires_grad_(False)
    wrapper.eval().to(device)
    torch.cuda.reset_peak_memory_stats()
    load_s = time.perf_counter() - t0
    print(f"Loaded LFM3-1.7B-Base wrapper ({backbone_params} backbone params) in {load_s:.2f}s", flush=True)

    # 1. Vocab
    vocab_words = json.loads((DATA_DIR / "vocab_words.json").read_text(encoding="utf-8"))
    word_to_id = {w: i for i, w in enumerate(vocab_words)}
    vocab = extract_vocab(tok, wrapper, vocab_words, device)
    np.savez(OUT_DIR / "vocab.npz", **vocab)
    print(f"Extracted LFM3 vocab ({len(vocab_words)} words)", flush=True)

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
    sup_lm = score_lm_pairs(
        wrapper,
        sup_ext["h_prefix_norm"],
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
        h15_end=sup_ext["h15_end"],
        h14_focal=sup_ext["h14_focal"],
        h15_focal=sup_ext["h15_focal"],
        text_neg_flag=sup_ext["text_neg_flag"],
        text_modal_flag=sup_ext["text_modal_flag"],
        occ_entropy=sup_lm["occ_entropy"],
        occ_src_logp=sup_lm["occ_src_logp"],
        occ_max_other_logp=sup_lm["occ_max_other_logp"],
        pair_logp_src=sup_lm["pair_logp_src"],
        pair_logp_dst=sup_lm["pair_logp_dst"],
        pair_margin=sup_lm["pair_margin"],
        pair_gap_best=sup_lm["pair_gap_best"],
        pair_single_subword=sup_lm["pair_single_subword"],
    )
    print(f"Extracted LFM3 supervision ({len(sup_ctxs)} ctxs, {len(sup_occs)} occs, fallbacks={sup_ext['occ_fallback_spans']})", flush=True)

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
    beir_lm = score_lm_pairs(
        wrapper,
        beir_ext["h_prefix_norm"],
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
        h15_end=beir_ext["h15_end"],
        h14_focal=beir_ext["h14_focal"],
        h15_focal=beir_ext["h15_focal"],
        text_neg_flag=beir_ext["text_neg_flag"],
        text_modal_flag=beir_ext["text_modal_flag"],
        occ_entropy=beir_lm["occ_entropy"],
        occ_src_logp=beir_lm["occ_src_logp"],
        occ_max_other_logp=beir_lm["occ_max_other_logp"],
        pair_logp_src=beir_lm["pair_logp_src"],
        pair_logp_dst=beir_lm["pair_logp_dst"],
        pair_margin=beir_lm["pair_margin"],
        pair_gap_best=beir_lm["pair_gap_best"],
        pair_single_subword=beir_lm["pair_single_subword"],
    )
    print(f"Extracted LFM3 BEIR DEV ({len(beir_qs)} qs, {len(beir_occs)} occs, fallbacks={beir_ext['occ_fallback_spans']})", flush=True)

    # 4. Adversarial 36
    adv_cases = json.loads((DATA_DIR / "adv_cases.json").read_text(encoding="utf-8"))
    adv_occs_by_i = {i: [(i, c["char_start"], c["char_end"])] for i, c in enumerate(adv_cases)}
    adv_ext = extract_texts_and_occs(
        tok, wrapper, [c["query"] for c in adv_cases], adv_occs_by_i, len(adv_cases), device
    )
    adv_occ_idx = np.arange(len(adv_cases), dtype=np.int32)
    adv_src_id = np.array([word_to_id[c["src_tok"]] for c in adv_cases], dtype=np.int32)
    adv_dst_id = np.array([word_to_id[c["dst_tok"]] for c in adv_cases], dtype=np.int32)
    adv_lm = score_lm_pairs(
        wrapper,
        adv_ext["h_prefix_norm"],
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
        h15_end=adv_ext["h15_end"],
        h14_focal=adv_ext["h14_focal"],
        h15_focal=adv_ext["h15_focal"],
        text_neg_flag=adv_ext["text_neg_flag"],
        text_modal_flag=adv_ext["text_modal_flag"],
        occ_entropy=adv_lm["occ_entropy"],
        occ_src_logp=adv_lm["occ_src_logp"],
        occ_max_other_logp=adv_lm["occ_max_other_logp"],
        pair_logp_src=adv_lm["pair_logp_src"],
        pair_logp_dst=adv_lm["pair_logp_dst"],
        pair_margin=adv_lm["pair_margin"],
        pair_gap_best=adv_lm["pair_gap_best"],
        pair_single_subword=adv_lm["pair_single_subword"],
    )

    torch.cuda.synchronize()
    peak_alloc = round(torch.cuda.max_memory_allocated() / (1024**2), 2)
    peak_res = round(torch.cuda.max_memory_reserved() / (1024**2), 2)
    total_s = round(time.perf_counter() - t0, 3)

    del wrapper
    torch.cuda.empty_cache()
    smi_after = query_nvidia_smi()

    receipt = {
        "schema": "phoenix.contextual_retrieval.lfm3_extract_receipt/v1",
        "model": "LiquidAI/LFM3-1.7B-Base",
        "dtype": "bf16",
        "backbone_parameters": backbone_params,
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
    print(f"LFM3 GPU Window 2 complete in {total_s}s (peak alloc={peak_alloc} MiB)", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
