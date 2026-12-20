import json
import math
import os
import re
import time
import numpy as np
import torch
import torch.nn.functional as F
from safetensors.torch import load_file
from tokenizers import Tokenizer


MODEL_SOURCE = r"D:\phoenix-models\gliner2.5-small-v1-source\model.safetensors"
TOKENIZER_PATH = r"D:\phoenix-models\gliner2.5-small-v1-onnx-fast\tokenizer.json"
PROBE_PASSAGES = r"C:\code land\clean-rust\experiments\phoenix-gliner25-eval\probe\passages.jsonl"
PROBE_ORACLE = r"C:\crystallis-ner-target\oracle\armd_gold_probe.jsonl"
FIXTURE_OUT = r"C:\crystallis-ner-target\oracle\gate_n1_tensor_fixture.npz"

GOLD_LABELS = ["character", "faction", "location", "item", "concept"]
BUCKETS = [64, 128, 256, 320, 384, 448, 512]
WORD_REGEX = re.compile(r"\w+(?:[-_]\w+)*|\S")


def split_words(text: str):
    """Exact WhitespaceTokenSplitter parity with UTF-8 byte offsets."""
    c2b = [0]
    for ch in text:
        c2b.append(c2b[-1] + len(ch.encode("utf-8")))
    return [(m.group(0), c2b[m.start()], c2b[m.end()]) for m in WORD_REGEX.finditer(text)]


def tokenize_and_pack(tokenizer: Tokenizer, text: str, labels: list[str]):
    words_info = split_words(text)
    words = [w[0].lower() for w in words_info]
    # Prompt tokens: ( [P] entities ( [E] l0 [E] l1 ... ) ) [SEP_TEXT]
    prompt_slots = ["(", "[P]", "entities", "("]
    for lbl in labels:
        prompt_slots.extend(["[E]", lbl])
    prompt_slots.extend([")", ")", "[SEP_TEXT]"])

    all_tokens = []
    query_idx = []
    word_idx = []

    for slot in prompt_slots:
        enc = tokenizer.encode(slot, add_special_tokens=False)
        if slot == "[E]":
            query_idx.append(len(all_tokens))
        all_tokens.extend(enc.ids)

    for w in words:
        enc = tokenizer.encode(w, add_special_tokens=False)
        if len(enc.ids) > 0:
            word_idx.append(len(all_tokens))
            all_tokens.extend(enc.ids)
        else:
            # fallback if tokenizer produces 0 ids for weird char
            word_idx.append(len(all_tokens) - 1 if all_tokens else 0)

    return {
        "input_ids": all_tokens,
        "word_idx": word_idx,
        "query_idx": query_idx,
        "words_info": words_info,
    }


def make_log_bucket_position(relative_pos: torch.Tensor, bucket_size: int = 256, max_position: int = 512):
    sign = torch.sign(relative_pos)
    mid = bucket_size // 2
    abs_pos = torch.where(
        (relative_pos < mid) & (relative_pos > -mid),
        torch.tensor(mid - 1, dtype=relative_pos.dtype, device=relative_pos.device),
        torch.abs(relative_pos),
    )
    log_pos = (
        torch.ceil(
            torch.log(abs_pos.float() / mid)
            / math.log((max_position - 1) / mid)
            * (mid - 1)
        )
        + mid
    )
    bucket_pos = torch.where(abs_pos <= mid, relative_pos.float(), log_pos * sign).long()
    return bucket_pos


def build_relative_position(seq_len: int, bucket_size: int = 256, max_position: int = 512, device="cpu"):
    q_ids = torch.arange(seq_len, dtype=torch.long, device=device)
    k_ids = torch.arange(seq_len, dtype=torch.long, device=device)
    rel_pos = q_ids[:, None] - k_ids[None, :]
    bucket_pos_raw = make_log_bucket_position(rel_pos, bucket_size, max_position)
    # c2p_pos[q, k] = clamp(bucket_pos[q, k] + 256, 0, 511)
    # p2c gathers K[r] at -bucket_pos[r, c] + 256, then transposes (r, c) -> (c, r) = (q, k)!
    att_span = bucket_size
    c2p_pos = torch.clamp(bucket_pos_raw + att_span, 0, 2 * att_span - 1)
    p2c_gather_pos = torch.clamp(-bucket_pos_raw + att_span, 0, 2 * att_span - 1)
    return c2p_pos, p2c_gather_pos


def run_deberta_fp16(st: dict, input_ids: torch.Tensor, attention_mask: torch.Tensor):
    """Exact DeBERTa-v3-xsmall forward matching encoder_fp16.onnx:
    linear weights/biases + word_emb in fp16, LayerNorm + rel_emb in fp32.
    """
    B, S = input_ids.shape
    device = input_ids.device

    # word_embeddings fp16 -> cast fp32 for LN
    w_emb = st["encoder.embeddings.word_embeddings.weight"].half()
    x = F.embedding(input_ids, w_emb).float()
    x = F.layer_norm(
        x,
        (384,),
        st["encoder.embeddings.LayerNorm.weight"].float(),
        st["encoder.embeddings.LayerNorm.bias"].float(),
        eps=1e-7,
    )
    x = x * attention_mask.unsqueeze(-1).float()

    # rel_embeddings normed (fp32)
    rel_emb = F.layer_norm(
        st["encoder.encoder.rel_embeddings.weight"].float(),
        (384,),
        st["encoder.encoder.LayerNorm.weight"].float(),
        st["encoder.encoder.LayerNorm.bias"].float(),
        eps=1e-7,
    ).half()  # cast to fp16 to match encoder_fp16 matmuls? Let's test fp16!

    # Disentangled attention masks
    # attn_mask: [B, 1, S, S]
    ext_mask = attention_mask[:, None, None, :] & attention_mask[:, None, :, None]
    c2p_pos, p2c_gather_pos = build_relative_position(S, bucket_size=256, max_position=512, device=device)  # [S, S]
    c2p_idx = c2p_pos[None, None, :, :].expand(B, 6, S, S)
    p2c_idx = p2c_gather_pos[None, None, :, :].expand(B, 6, S, S)

    scale = 1.0 / math.sqrt(64.0 * 3.0)  # 1 / sqrt(192) for c2c + c2p + p2c

    for l in range(12):
        p = f"encoder.encoder.layer.{l}"
        xh = x.half()
        q = F.linear(xh, st[f"{p}.attention.self.query_proj.weight"].half(), st[f"{p}.attention.self.query_proj.bias"].half())
        k = F.linear(xh, st[f"{p}.attention.self.key_proj.weight"].half(), st[f"{p}.attention.self.key_proj.bias"].half())
        v = F.linear(xh, st[f"{p}.attention.self.value_proj.weight"].half(), st[f"{p}.attention.self.value_proj.bias"].half())

        # [B, 6, S, 64]
        q_h = q.view(B, S, 6, 64).transpose(1, 2)
        k_h = k.view(B, S, 6, 64).transpose(1, 2)
        v_h = v.view(B, S, 6, 64).transpose(1, 2)

        rk = F.linear(rel_emb, st[f"{p}.attention.self.key_proj.weight"].half(), st[f"{p}.attention.self.key_proj.bias"].half())
        rq = F.linear(rel_emb, st[f"{p}.attention.self.query_proj.weight"].half(), st[f"{p}.attention.self.query_proj.bias"].half())
        rk_h = rk.view(512, 6, 64).permute(1, 2, 0)  # [6, 64, 512]
        rq_h = rq.view(512, 6, 64).permute(1, 2, 0)  # [6, 64, 512]

        # c2c: [B, 6, S, S]
        c2c = torch.matmul(q_h, k_h.transpose(-1, -2)).float()
        # c2p: Q @ rk^T -> [B, 6, S, 512] then gather c2p_idx
        c2p_scores = torch.matmul(q_h, rk_h[None, ...]).float()
        c2p = torch.gather(c2p_scores, -1, c2p_idx)
        # p2c: K @ rq^T -> [B, 6, K, 512] then gather p2c_idx then transpose [K, Q] -> [Q, K]
        p2c_scores = torch.matmul(k_h, rq_h[None, ...]).float()
        p2c = torch.gather(p2c_scores, -1, p2c_idx).transpose(-1, -2)

        scores = (c2c + c2p + p2c) * scale
        scores = scores.masked_fill(~ext_mask, -65504.0)
        probs = F.softmax(scores, dim=-1).half()
        ctx = torch.matmul(probs, v_h).transpose(1, 2).contiguous().view(B, S, 384)

        attn_out = F.linear(ctx, st[f"{p}.attention.output.dense.weight"].half(), st[f"{p}.attention.output.dense.bias"].half()).float()
        x = F.layer_norm(
            x + attn_out,
            (384,),
            st[f"{p}.attention.output.LayerNorm.weight"].float(),
            st[f"{p}.attention.output.LayerNorm.bias"].float(),
            eps=1e-7,
        )

        # FFN
        inter = F.linear(x.half(), st[f"{p}.intermediate.dense.weight"].half(), st[f"{p}.intermediate.dense.bias"].half()).float()
        inter = F.gelu(inter, approximate="none").half()
        ffn_out = F.linear(inter, st[f"{p}.output.dense.weight"].half(), st[f"{p}.output.dense.bias"].half()).float()
        x = F.layer_norm(
            x + ffn_out,
            (384,),
            st[f"{p}.output.LayerNorm.weight"].float(),
            st[f"{p}.output.LayerNorm.bias"].float(),
            eps=1e-7,
        )
    return x


def run_boundary_head_fp32(st: dict, hidden_state: torch.Tensor, word_idx: torch.Tensor, word_mask: torch.Tensor, query_idx: torch.Tensor, query_mask: torch.Tensor, L_bucket: int):
    """Exact translation of gather_boundary_L*_fp32.onnx."""
    B, S, _ = hidden_state.shape
    device = hidden_state.device

    # Gather word and query embeddings
    w_clamped = word_idx.clamp(0, S - 1).unsqueeze(-1).expand(-1, -1, 384)
    word_h = torch.gather(hidden_state, 1, w_clamped) * word_mask.float().unsqueeze(-1)

    q_clamped = query_idx.clamp(0, S - 1).unsqueeze(-1).expand(-1, -1, 384)
    query_h = torch.gather(hidden_state, 1, q_clamped) * query_mask.float().unsqueeze(-1)

    # W = word_idx.shape[1] (equals L_bucket or actual padded word count in bucket)
    W = L_bucket
    num_words = word_mask.long().sum(dim=1)  # [B]

    bos = st["boundary_head.boundary_encoder.bos_state"].float()
    eos = st["boundary_head.boundary_encoder.eos_state"].float()

    # left[b, 0] = bos, left[b, 1..W] = word_h[b, 0..W-1]
    left_in = torch.zeros((B, W + 1, 384), dtype=torch.float32, device=device)
    left_in[:, 0, :] = bos
    left_in[:, 1:, :] = word_h[:, :W, :]

    # right[b, 0..W-1] = word_h[b, 0..W-1], right[b, W] = eos, and right[b, num_words[b]] = eos
    right_in = torch.zeros((B, W + 1, 384), dtype=torch.float32, device=device)
    right_in[:, :W, :] = word_h[:, :W, :]
    right_in[:, W, :] = eos
    clamp_n = num_words.clamp(max=W)
    right_in[torch.arange(B, device=device), clamp_n, :] = eos

    # boundary_encoder projections
    bh = "boundary_head.boundary_encoder"
    l_proj = F.linear(left_in, st[f"{bh}.left_projection.weight"].float(), st[f"{bh}.left_projection.bias"].float())
    r_proj = F.linear(right_in, st[f"{bh}.right_projection.weight"].float(), st[f"{bh}.right_projection.bias"].float())
    b_state = F.linear(torch.cat([l_proj, r_proj], dim=-1), st[f"{bh}.output_projection.weight"].float(), st[f"{bh}.output_projection.bias"].float())
    b_state = F.layer_norm(b_state, (128,), st[f"{bh}.layer_norm.weight"].float(), st[f"{bh}.layer_norm.bias"].float(), eps=1e-5)

    # boundary mask: i <= num_words[b], shape [B, W+1]
    b_pos = torch.arange(W + 1, device=device).unsqueeze(0)
    b_valid = b_pos <= num_words.unsqueeze(1)  # [B, W+1]
    window_mask = (torch.abs(b_pos.unsqueeze(-1) - b_pos.unsqueeze(-2)) <= 128).unsqueeze(1)  # [1, 1, W+1, W+1]
    diag_mask = torch.eye(W + 1, dtype=torch.bool, device=device).unsqueeze(0).unsqueeze(0)
    attn_mask = (b_valid[:, None, None, :] & window_mask) | diag_mask  # matches view_4 & view_7 | view_8

    scale_q_k = 32.0 ** -0.25  # 0.4204482138...

    for blk in range(2):
        bp = f"{bh}.attention_blocks.{blk}"
        normed = F.layer_norm(b_state, (128,), st[f"{bp}.norm.weight"].float(), st[f"{bp}.norm.bias"].float(), eps=1e-5)
        qkv = F.linear(normed, st[f"{bp}.qkv_projection.weight"].float(), st[f"{bp}.qkv_projection.bias"].float())
        qkv = qkv.view(B, W + 1, 3, 4, 32).permute(2, 0, 3, 1, 4)
        qb, kb, vb = qkv[0] * scale_q_k, qkv[1] * scale_q_k, qkv[2]
        att = torch.matmul(qb, kb.transpose(-1, -2))
        att = att.masked_fill(~attn_mask, float("-inf"))
        probs = F.softmax(att, dim=-1)
        probs = torch.nan_to_num(probs, 0.0)
        ctx = torch.matmul(probs, vb).transpose(1, 2).contiguous().view(B, W + 1, 128)
        out = F.linear(ctx, st[f"{bp}.output_projection.weight"].float(), st[f"{bp}.output_projection.bias"].float())
        b_state = (b_state + out) * b_valid.float().unsqueeze(-1)

    # refinement_blocks.0 (SwiGLU)
    rp = f"{bh}.refinement_blocks.0"
    rnorm = F.layer_norm(b_state, (128,), st[f"{rp}.norm.weight"].float(), st[f"{rp}.norm.bias"].float(), eps=1e-5)
    r_in = F.linear(rnorm, st[f"{rp}.input_projection.weight"].float(), st[f"{rp}.input_projection.bias"].float())
    r0, r1 = r_in.chunk(2, dim=-1)
    r_out = F.linear(r0 * F.silu(r1), st[f"{rp}.output_projection.weight"].float(), st[f"{rp}.output_projection.bias"].float())
    b_state = (b_state + r_out) * b_valid.float().unsqueeze(-1)

    # boundary_query_head
    bqh = "boundary_head.boundary_query_head"
    sb = F.linear(b_state, st[f"{bqh}.start_boundary_projection.weight"].float(), st[f"{bqh}.start_boundary_projection.bias"].float())
    sq = F.linear(query_h, st[f"{bqh}.start_query_projection.weight"].float(), st[f"{bqh}.start_query_projection.bias"].float())
    start_scores = torch.einsum("bld,bqd->bql", sb, sq) * 0.0883883461356163

    eb = F.linear(b_state, st[f"{bqh}.end_boundary_projection.weight"].float(), st[f"{bqh}.end_boundary_projection.bias"].float())
    eq = F.linear(query_h, st[f"{bqh}.end_query_projection.weight"].float(), st[f"{bqh}.end_query_projection.bias"].float())
    end_scores = torch.einsum("bld,bqd->bql", eb, eq) * 0.0883883461356163

    it = F.linear(word_h[:, :W, :], st[f"{bqh}.inside_text_projection.weight"].float(), st[f"{bqh}.inside_text_projection.bias"].float())
    iq = F.linear(query_h, st[f"{bqh}.inside_query_projection.weight"].float(), st[f"{bqh}.inside_query_projection.bias"].float())
    inside_raw = torch.einsum("bld,bqd->bql", it, iq) * 0.0883883461356163

    Q = query_idx.shape[1]
    bq_valid = b_valid.unsqueeze(1) & query_mask.bool().unsqueeze(-1)  # [B, Q, W+1]
    wq_valid = word_mask[:, :W].bool().unsqueeze(1) & query_mask.bool().unsqueeze(-1)  # [B, Q, W]

    start_masked = start_scores.masked_fill(~bq_valid, -10000.0)
    end_masked = end_scores.masked_fill(~bq_valid, -10000.0)
    inside_masked = inside_raw.masked_fill(~wq_valid, 0.0)
    w_sum = wq_valid.sum(dim=-1, keepdim=True).clamp(min=1).float()
    inside_mean = inside_masked.sum(dim=-1, keepdim=True) / w_sum
    inside_centered = (inside_masked - inside_mean) * wq_valid.float()
    inside_prefix = torch.cat([torch.zeros((B, Q, 1), device=device), torch.cumsum(inside_centered, dim=-1)], dim=-1)  # [B, Q, W+1]

    # pool_boundary_top_k = 32 across max over Q queries
    amax_s = start_masked.max(dim=1).values  # [B, W+1]
    amax_e = end_masked.max(dim=1).values    # [B, W+1]
    any_q = query_mask.bool().any(dim=1, keepdim=True)  # [B, 1]
    cand_b_valid = b_valid & any_q  # [B, W+1]

    K_bnd = min(32, W + 1)
    _, top_s_idx = torch.topk(amax_s.masked_fill(~cand_b_valid, -10000.0), K_bnd, dim=-1, largest=True, sorted=True)
    valid_s = torch.gather(cand_b_valid, 1, top_s_idx)
    top_s = torch.where(valid_s, top_s_idx, torch.zeros_like(top_s_idx))

    _, top_e_idx = torch.topk(amax_e.masked_fill(~cand_b_valid, -10000.0), K_bnd, dim=-1, largest=True, sorted=True)
    valid_e = torch.gather(cand_b_valid, 1, top_e_idx)
    top_e = torch.where(valid_e, top_e_idx, torch.zeros_like(top_e_idx))

    # 32 x 32 Cartesian pairs: [B, 1024]
    s_grid = top_s.unsqueeze(-1).expand(-1, K_bnd, K_bnd).reshape(B, -1)
    e_grid = top_e.unsqueeze(1).expand(-1, K_bnd, K_bnd).reshape(B, -1)
    valid_pair = (valid_s.unsqueeze(-1) & valid_e.unsqueeze(1) & (e_grid.view(B, K_bnd, K_bnd) > s_grid.view(B, K_bnd, K_bnd))).reshape(B, -1)

    spb = "boundary_head.shared_pool_builder"
    pb_s = F.linear(b_state, st[f"{spb}.start_projection.weight"].float(), st[f"{spb}.start_projection.bias"].float())
    pb_e = F.linear(b_state, st[f"{spb}.end_projection.weight"].float(), st[f"{spb}.end_projection.bias"].float())

    inv_sqrt_128 = 1.0 / 11.313708305358887
    s_clamped = s_grid.clamp(0, W)
    e_clamped = e_grid.clamp(0, W)
    pair_dot = (torch.gather(pb_s, 1, s_clamped.unsqueeze(-1).expand(-1, -1, 128)) *
                torch.gather(pb_e, 1, e_clamped.unsqueeze(-1).expand(-1, -1, 128))).sum(dim=-1) * inv_sqrt_128
    # global prior (max over q, actually val_482 is sqrt(128))
    global_prior = pair_dot + torch.gather(amax_s, 1, s_clamped) + torch.gather(amax_e, 1, e_clamped)

    # per-query pair score: [B, Q, 1024]
    q_pair_score = (
        torch.gather(start_masked, 2, s_clamped.unsqueeze(1).expand(-1, Q, -1))
        + torch.gather(end_masked, 2, e_clamped.unsqueeze(1).expand(-1, Q, -1))
        + pair_dot.unsqueeze(1)
    )
    q_pair_valid = valid_pair.unsqueeze(1) & query_mask.bool().unsqueeze(-1)
    q_pair_score = q_pair_score.masked_fill(~q_pair_valid, -10000.0)

    # per-query top 8
    _, q_top8 = torch.topk(q_pair_score, 8, dim=-1, largest=True, sorted=True)  # [B, Q, 8]
    q8_s = torch.gather(s_clamped.unsqueeze(1).expand(-1, Q, -1), 2, q_top8)
    q8_e = torch.gather(e_clamped.unsqueeze(1).expand(-1, Q, -1), 2, q_top8)
    q8_valid = torch.gather(q_pair_valid, 2, q_top8)
    stride = W + 1
    q8_code = (q8_s * stride + q8_e).reshape(B, -1)
    q8_prio = (5000.0 + torch.arange(8, 0, -1, dtype=torch.float32, device=device).view(1, 1, 8).expand(B, Q, 8)).reshape(B, -1)
    q8_valid_flat = q8_valid.reshape(B, -1)

    grid_code = s_grid * stride + e_grid
    all_code = torch.cat([q8_code, grid_code], dim=-1)
    all_prio = torch.cat([q8_prio, global_prior], dim=-1)
    all_valid = torch.cat([q8_valid_flat, valid_pair], dim=-1)

    # Deduplicate keeping highest priority for each code!
    masked_code = torch.where(all_valid, all_code, torch.full_like(all_code, stride * stride))
    _, s_prio_idx = torch.topk(torch.where(all_valid, all_prio, -10000.0), all_code.shape[1], dim=-1, largest=True, sorted=True)
    # Wait: Graph nodes 321-355: TopK largest prio -> TopK smallest code -> Adjacent ne_9 -> TopK top 192 by prio!
    c_sorted = torch.gather(masked_code, 1, s_prio_idx)
    p_sorted = torch.gather(torch.where(all_valid, all_prio, -10000.0), 1, s_prio_idx)
    v_sorted = torch.gather(all_valid, 1, s_prio_idx)

    _, s_code_idx = torch.topk(c_sorted, c_sorted.shape[1], dim=-1, largest=False, sorted=True)
    c_by_code = torch.gather(c_sorted, 1, s_code_idx)
    p_by_code = torch.gather(p_sorted, 1, s_code_idx)
    v_by_code = torch.gather(v_sorted, 1, s_code_idx)

    is_first = torch.ones_like(v_by_code)
    is_first[:, 1:] = c_by_code[:, 1:] != c_by_code[:, :-1]
    keep = v_by_code & is_first

    final_prio = torch.where(keep, p_by_code, -10000.0)
    M_pool = 192
    _, pool_idx = torch.topk(final_prio, M_pool, dim=-1, largest=True, sorted=True)
    cand_valid = torch.gather(keep, 1, pool_idx)
    cand_code = torch.where(cand_valid, torch.gather(c_by_code, 1, pool_idx), torch.zeros_like(pool_idx))
    cand_s = cand_code // stride
    cand_e = cand_code % stride

    # Recompute exact pair_dot prior for the selected 192 candidates (nodes 374-387)
    cs_c = cand_s.clamp(0, W)
    ce_c = cand_e.clamp(0, W)
    cand_prior = (
        torch.gather(pb_s, 1, cs_c.unsqueeze(-1).expand(-1, -1, 128)) *
        torch.gather(pb_e, 1, ce_c.unsqueeze(-1).expand(-1, -1, 128))
    ).sum(dim=-1) * inv_sqrt_128
    cand_prior = torch.where(cand_valid, cand_prior, torch.zeros_like(cand_prior))

    # shared_pool_scorer (nodes 388-512)
    sps = "boundary_head.shared_pool_scorer"
    sc_s = F.linear(b_state, st[f"{sps}.start_projection.weight"].float(), st[f"{sps}.start_projection.bias"].float())
    sc_e = F.linear(b_state, st[f"{sps}.end_projection.weight"].float(), st[f"{sps}.end_projection.bias"].float())
    f_start = torch.gather(sc_s, 1, cs_c.unsqueeze(-1).expand(-1, -1, 128))
    f_end = torch.gather(sc_e, 1, ce_c.unsqueeze(-1).expand(-1, -1, 128))

    span_len = (cand_e - cand_s).clamp(min=1).float()
    norm_len = num_words.clamp(min=1).float().unsqueeze(-1)
    len_feats = torch.stack([torch.log1p(span_len), span_len / norm_len, torch.rsqrt(span_len)], dim=-1)
    f_len = F.linear(len_feats, st[f"{sps}.length_projection.weight"].float(), st[f"{sps}.length_projection.bias"].float())
    f_prior = F.linear(cand_prior.unsqueeze(-1), st[f"{sps}.prior_projection.weight"].float(), st[f"{sps}.prior_projection.bias"].float())

    val_c = F.linear(word_h[:, :W, :], st[f"{sps}.content_pooler.value_projection.weight"].float(), st[f"{sps}.content_pooler.value_projection.bias"].float())
    val_c = val_c * word_mask[:, :W].float().unsqueeze(-1)
    val_prefix = torch.cat([torch.zeros((B, 1, 64), device=device), torch.cumsum(val_c, dim=1)], dim=1)
    mean_c = (torch.gather(val_prefix, 1, ce_c.unsqueeze(-1).expand(-1, -1, 64)) -
              torch.gather(val_prefix, 1, cs_c.unsqueeze(-1).expand(-1, -1, 64))) / span_len.unsqueeze(-1)
    mean_c = F.layer_norm(mean_c, (64,), st[f"{sps}.content_pooler.layer_norm.weight"].float(), st[f"{sps}.content_pooler.layer_norm.bias"].float(), eps=1e-5)
    f_content = F.linear(mean_c, st[f"{sps}.content_projection.weight"].float(), st[f"{sps}.content_projection.bias"].float())

    cand_rep = F.layer_norm(
        f_start + f_end + f_len + f_prior + f_content,
        (128,),
        st[f"{sps}.candidate_norm.weight"].float(),
        st[f"{sps}.candidate_norm.bias"].float(),
        eps=1e-5,
    ) * cand_valid.float().unsqueeze(-1)

    q_rep = F.linear(query_h, st[f"{sps}.query_projection.weight"].float(), st[f"{sps}.query_projection.bias"].float())
    dot_cq = torch.einsum("bcd,bqd->bcq", cand_rep, q_rep) * inv_sqrt_128

    film_params = F.linear(q_rep, st[f"{sps}.film.weight"].float(), st[f"{sps}.film.bias"].float())
    gamma, beta = film_params.chunk(2, dim=-1)  # [B, Q, 128]
    modulated = cand_rep.unsqueeze(2) * (1.0 + gamma.unsqueeze(1)) + beta.unsqueeze(1)  # [B, C, Q, 128]
    mlp = F.gelu(F.linear(modulated, st[f"{sps}.film_output.0.weight"].float(), st[f"{sps}.film_output.0.bias"].float()), approximate="none")
    mlp = F.linear(mlp, st[f"{sps}.film_output.3.weight"].float(), st[f"{sps}.film_output.3.bias"].float()).squeeze(-1)  # [B, C, Q]

    score = dot_cq + mlp
    # Add boundary start, end, and inside integral terms ([B, Q, C] -> [B, C, Q])
    cs_q = cs_c.unsqueeze(1).expand(-1, Q, -1)
    ce_q = ce_c.unsqueeze(1).expand(-1, Q, -1)
    s_term = torch.gather(start_masked, 2, cs_q).transpose(1, 2)
    e_term = torch.gather(end_masked, 2, ce_q).transpose(1, 2)
    in_sum = torch.gather(inside_prefix, 2, ce_q) - torch.gather(inside_prefix, 2, cs_q) + inside_mean * (ce_q - cs_q).float()
    in_term = (in_sum / torch.sqrt((ce_q - cs_q).clamp(min=1).float())).transpose(1, 2)

    pair_logits_cq = score + s_term + e_term + in_term
    pair_mask_cq = cand_valid.unsqueeze(-1) & query_mask.bool().unsqueeze(1)
    pair_logits_cq = pair_logits_cq.masked_fill(~pair_mask_cq, -10000.0)
    pair_logits = pair_logits_cq.transpose(1, 2)  # [B, Q, C]

    null_logits = F.linear(query_h, st["boundary_head.null_projection.weight"].float(), st["boundary_head.null_projection.bias"].float()).squeeze(-1)  # [B, Q]
    cand_indices = torch.stack([cand_s, cand_e], dim=-1)  # [B, C, 2]
    return pair_logits, null_logits, cand_indices, cand_valid


def flat_overlap_filter(mentions):
    """Exact Weighted Interval Scheduling (Flat overlap policy from overlap.rs)."""
    if len(mentions) <= 1:
        return mentions
    # Sort by end, then start, then label
    ordered = sorted(mentions, key=lambda m: (m["end"], m["start"], m["label"]))
    n = len(ordered)
    p = [-1] * n
    for i in range(n):
        s_i = ordered[i]["start"]
        for j in range(i - 1, -1, -1):
            if ordered[j]["end"] <= s_i:
                p[i] = j
                break
    dp = [0.0] * n
    take = [False] * n
    for i in range(n):
        w = ordered[i]["score"]
        inc = w + (dp[p[i]] if p[i] >= 0 else 0.0)
        exc = dp[i - 1] if i > 0 else 0.0
        if inc > exc:
            dp[i] = inc
            take[i] = True
        else:
            dp[i] = exc
            take[i] = False
    chosen = []
    idx = n - 1
    while idx >= 0:
        if take[idx]:
            chosen.append(ordered[idx])
            idx = p[idx]
        else:
            idx -= 1
    chosen.reverse()
    # Sort final output matching runner: score desc or as returned? Oracle JSONL has sorted by score desc per label or global? Let's compare sets!
    return chosen


def main():
    device = "cuda" if torch.cuda.is_available() else "cpu"
    print(f"Using device: {device}")
    st_raw = load_file(MODEL_SOURCE)
    st = {k: v.to(device) for k, v in st_raw.items() if k.startswith("encoder.") or k.startswith("boundary_head.")}
    tokenizer = Tokenizer.from_file(TOKENIZER_PATH)

    passages = [json.loads(line) for line in open(PROBE_PASSAGES, "r", encoding="utf-8") if line.strip()]
    oracle_rows = {r["id"]: r for r in (json.loads(line) for line in open(PROBE_ORACLE, "r", encoding="utf-8") if line.strip())}

    tp = 0
    fp = 0
    fn = 0
    max_score_diff = 0.0
    mismatches = []
    fixture_saved = False

    with torch.no_grad():
        for row in passages:
            pid = row["id"]
            text = row["text"]
            packed = tokenize_and_pack(tokenizer, text, GOLD_LABELS)
            S = len(packed["input_ids"])
            W = len(packed["word_idx"])
            L_bucket = next((b for b in BUCKETS if b >= W), 512)

            input_ids = torch.tensor([packed["input_ids"]], dtype=torch.long, device=device)
            attention_mask = torch.ones((1, S), dtype=torch.bool, device=device)

            hidden = run_deberta_fp16(st, input_ids, attention_mask)

            word_idx = torch.zeros((1, L_bucket), dtype=torch.long, device=device)
            word_mask = torch.zeros((1, L_bucket), dtype=torch.long, device=device)
            w_use = min(W, L_bucket)
            word_idx[0, :w_use] = torch.tensor(packed["word_idx"][:w_use], dtype=torch.long, device=device)
            word_mask[0, :w_use] = 1

            Q = len(GOLD_LABELS)
            query_idx = torch.tensor([packed["query_idx"]], dtype=torch.long, device=device)
            query_mask = torch.ones((1, Q), dtype=torch.long, device=device)

            pair_logits, null_logits, cand_indices, cand_valid = run_boundary_head_fp32(
                st, hidden, word_idx, word_mask, query_idx, query_mask, L_bucket
            )

            if not fixture_saved:
                np.savez(
                    FIXTURE_OUT,
                    passage_id=pid,
                    input_ids=input_ids.cpu().numpy(),
                    word_idx=word_idx.cpu().numpy(),
                    word_mask=word_mask.cpu().numpy(),
                    query_idx=query_idx.cpu().numpy(),
                    query_mask=query_mask.cpu().numpy(),
                    L_bucket=np.array([L_bucket], dtype=np.int32),
                    hidden_state=hidden.cpu().numpy(),
                    pair_logits=pair_logits.cpu().numpy(),
                    null_logits=null_logits.cpu().numpy(),
                    cand_indices=cand_indices.cpu().numpy(),
                    cand_valid=cand_valid.cpu().numpy(),
                )
                fixture_saved = True

            # Decode per-query with abstention + threshold 0.5 + per-query flat overlap
            words_info = packed["words_info"]
            text_bytes = text.encode("utf-8")
            preds = []
            pl = pair_logits[0].cpu().numpy()
            nl = null_logits[0].cpu().numpy()
            ci = cand_indices[0].cpu().numpy()
            cv = cand_valid[0].cpu().numpy()

            for q_i, label in enumerate(GOLD_LABELS):
                best_q = max((float(pl[q_i, c_i]) for c_i in range(ci.shape[0]) if cv[c_i]), default=-1e9)
                if nl[q_i] > best_q:
                    continue
                q_mentions = []
                for c_i in range(ci.shape[0]):
                    if not cv[c_i]:
                        continue
                    s_w, e_w = int(ci[c_i, 0]), int(ci[c_i, 1])
                    if e_w <= s_w or e_w > len(words_info):
                        continue
                    logit = float(pl[q_i, c_i])
                    score = 1.0 / (1.0 + math.exp(-logit))
                    if score < 0.5:
                        continue
                    cs = words_info[s_w][1]
                    ce = words_info[e_w - 1][2]
                    q_mentions.append({
                        "start": cs,
                        "end": ce,
                        "label": label,
                        "score": score,
                        "text": text_bytes[cs:ce].decode("utf-8"),
                    })
                preds.extend(flat_overlap_filter(q_mentions))

            oracle = oracle_rows[pid]["entities"]

            p_map = {(m["start"], m["end"], m["label"]): m for m in preds}
            o_map = {(m["start"], m["end"], m["label"]): m for m in oracle}

            for k, om in o_map.items():
                if k in p_map:
                    tp += 1
                    diff = abs(p_map[k]["score"] - om["score"])
                    if diff > max_score_diff:
                        max_score_diff = diff
                else:
                    fn += 1
                    mismatches.append(("FN", pid, om))
            for k, pm in p_map.items():
                if k not in o_map:
                    fp += 1
                    mismatches.append(("FP", pid, pm))

    prec = tp / max(1, tp + fp)
    rec = tp / max(1, tp + fn)
    f1 = 2 * prec * rec / max(1e-9, prec + rec)
    print(f"Oracle Probe Match: TP={tp} FP={fp} FN={fn} P={prec:.6f} R={rec:.6f} F1={f1:.6f} max_score_diff={max_score_diff:.6e}")
    if mismatches:
        print(f"First 10 mismatches (out of {len(mismatches)}):")
        for kind, pid, m in mismatches[:10]:
            print(f"  {kind} {pid}: {m}")


if __name__ == "__main__":
    main()
