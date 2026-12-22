#!/usr/bin/env python3
"""
Offline UBRT01 crystal compiler & A/B fidelity audit for tasksource/UltraBERT-150M-nli.
Zero Python is used at Odin runtime.

Produces in --out-dir (default G:\\bionic-nli-a001-target):
  - ultrabert-nli-allq4.ubrt01       (Arm A: all 24 layers C6B_Q4_ACT_BLK)
  - ultrabert-nli-bookendq8.ubrt01   (Arm B: L0 & L23 Q8_0, L1..L22 C6B_Q4_ACT_BLK)
  - FIDELITY-AUDIT-A001.json         (>=200-pair eval + QS25-QS28 + L0 anisotropy)
  - golden_fp32_eval.bin             (24 golden eval + 4 QS25-QS28 fixtures for pure-Odin runtime)
"""
import argparse
import hashlib
import json
import math
import pathlib
import random
import struct
import sys
import time
from typing import Dict, List, Tuple

import numpy as np
import torch
import torch.nn.functional as F
from safetensors.torch import load_file
from tokenizers import Tokenizer

MODEL_DIR = pathlib.Path(r"D:\phoenix-models\UltraBERT-150M-nli")
H0_META_PATH = pathlib.Path(
    r"C:\code land\clean-rust\experiments\orbital-greenfield-01\data\h0_scale_jina_v5_nano_q4f16.meta.json"
)
H0_Q_PATH = pathlib.Path(
    r"C:\code land\clean-rust\experiments\orbital-greenfield-01\data\h0_scale_jina_v5_nano_q4f16.queries.f32.bin"
)
H0_S_PATH = pathlib.Path(
    r"C:\code land\clean-rust\experiments\orbital-greenfield-01\data\h0_scale_jina_v5_nano_q4f16.spans.f32.bin"
)
DEFAULT_OUT = pathlib.Path(r"G:\bionic-nli-a001-target")

DEFAULT_ROTATION_SEED = 0x4352_5953_5441_4C4C
ROT_BLK = 256
UBRT_HEADER_SIZE = 128
UBRT_TOC_ENTRY_SIZE = 32
FLAG_VOCAB_Q8 = 1 << 0
FLAG_BOOKEND_Q8 = 1 << 1

# -----------------------------------------------------------------------------
# Pure-Python BLAKE3-256 (verified against official "" and "abc" vectors)
# -----------------------------------------------------------------------------
_B3_IV = (
    0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
    0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19,
)
_B3_PERM = (2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8)
_M32 = 0xFFFFFFFF


def _rotr(x: int, n: int) -> int:
    return ((x >> n) | (x << (32 - n))) & _M32


def _b3_compress(cv, block_words, counter: int, block_len: int, flags: int):
    st = list(cv) + list(_B3_IV[:4]) + [counter & _M32, (counter >> 32) & _M32, block_len, flags]
    m = list(block_words)
    for r in range(7):
        for a, b, c, d, mx, my in (
            (0, 4, 8, 12, m[0], m[1]),
            (1, 5, 9, 13, m[2], m[3]),
            (2, 6, 10, 14, m[4], m[5]),
            (3, 7, 11, 15, m[6], m[7]),
            (0, 5, 10, 15, m[8], m[9]),
            (1, 6, 11, 12, m[10], m[11]),
            (2, 7, 8, 13, m[12], m[13]),
            (3, 4, 9, 14, m[14], m[15]),
        ):
            st[a] = (st[a] + st[b] + mx) & _M32
            st[d] = _rotr(st[d] ^ st[a], 16)
            st[c] = (st[c] + st[d]) & _M32
            st[b] = _rotr(st[b] ^ st[c], 12)
            st[a] = (st[a] + st[b] + my) & _M32
            st[d] = _rotr(st[d] ^ st[a], 8)
            st[c] = (st[c] + st[d]) & _M32
            st[b] = _rotr(st[b] ^ st[c], 7)
        if r < 6:
            m = [m[i] for i in _B3_PERM]
    return [(st[i] ^ st[i + 8]) & _M32 for i in range(8)]


def _b3_words(b: bytes):
    if len(b) < 64:
        b = b + b"\x00" * (64 - len(b))
    return struct.unpack("<16I", b)


def _b3_chunk_out(chunk: bytes, counter: int):
    n_blk = max(1, (len(chunk) + 63) // 64)
    cv = list(_B3_IV)
    for bi in range(n_blk - 1):
        fl = 1 if bi == 0 else 0
        cv = _b3_compress(cv, _b3_words(chunk[bi * 64:(bi + 1) * 64]), counter, 64, fl)
    last = chunk[(n_blk - 1) * 64:]
    fl = 2 | (1 if n_blk == 1 else 0)
    return cv, _b3_words(last), counter, len(last), fl


def blake3_sum_256(data: bytes) -> bytes:
    n = len(data)
    if n <= 1024:
        cv, bw, ctr, bl, fl = _b3_chunk_out(data, 0)
        return struct.pack("<8I", *_b3_compress(cv, bw, ctr, bl, fl | 8))
    stack = []
    total = (n + 1023) // 1024
    for ci in range(total):
        chunk = data[ci * 1024:min(n, (ci + 1) * 1024)]
        cv, bw, ctr, bl, fl = _b3_chunk_out(chunk, ci)
        if ci == total - 1:
            while stack:
                left = stack.pop()
                right = _b3_compress(cv, bw, ctr, bl, fl)
                cv, bw, ctr, bl, fl = _B3_IV, tuple(left + right), 0, 64, 4
            return struct.pack("<8I", *_b3_compress(cv, bw, ctr, bl, fl | 8))
        new_cv = _b3_compress(cv, bw, ctr, bl, fl)
        t = ci + 1
        while (t & 1) == 0:
            left = stack.pop()
            new_cv = _b3_compress(_B3_IV, tuple(left + new_cv), 0, 64, 4)
            t >>= 1
        stack.append(new_cv)
    raise RuntimeError("unreachable")


def self_test_blake3():
    assert blake3_sum_256(b"").hex() == "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262"
    assert blake3_sum_256(b"abc").hex() == "6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85"


# -----------------------------------------------------------------------------
# SignedBlockHadamard(256) & Gaussian Lloyd-Max 4-bit Codebook (exact C6B match)
# -----------------------------------------------------------------------------
def splitmix64_signs(dim: int, block_size: int = ROT_BLK, seed: int = DEFAULT_ROTATION_SEED) -> np.ndarray:
    mask64 = 0xFFFFFFFFFFFFFFFF
    state = (seed ^ ((dim & mask64) << 16) ^ block_size) & mask64
    out = np.empty(dim, dtype=np.float32)
    for i in range(dim):
        state = (state + 0x9E3779B97F4A7C15) & mask64
        z = state
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & mask64
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & mask64
        z = z ^ (z >> 31)
        out[i] = 1.0 if (z & 1) == 0 else -1.0
    return out


def hadamard_matrix_256(device="cpu", dtype=torch.float64) -> torch.Tensor:
    H = torch.ones((1, 1), dtype=dtype, device=device)
    while H.shape[0] < ROT_BLK:
        H = torch.cat([torch.cat([H, H], dim=1), torch.cat([H, -H], dim=1)], dim=0)
    return H / math.sqrt(ROT_BLK)


def fwht_block_256_torch(x: torch.Tensor, signs: torch.Tensor, H256: torch.Tensor) -> torch.Tensor:
    # x: [..., D] where D % 256 == 0. Forward: (1/sqrt(256)) * H_256 * (D * x)
    orig = x.shape
    xs = x * signs
    xb = xs.reshape(-1, orig[-1] // ROT_BLK, ROT_BLK)
    yb = xb @ H256.to(dtype=x.dtype, device=x.device)
    return yb.reshape(orig)


def gaussian_lloyd_max_4bit() -> Tuple[np.ndarray, np.ndarray]:
    def npdf(x: float) -> float:
        return 0.3989422804014327 * math.exp(-0.5 * x * x) if math.isfinite(x) else 0.0

    def ncdf(x: float) -> float:
        if x == float("-inf"):
            return 0.0
        if x == float("inf"):
            return 1.0
        return 0.5 * (1.0 + math.erf(x * 0.7071067811865476))

    levels = 16
    c = [-3.2 + 6.4 * i / (levels - 1) for i in range(levels)]
    for _ in range(512):
        b = [0.5 * (c[i] + c[i + 1]) for i in range(levels - 1)]
        nxt = [0.0] * levels
        for i in range(levels):
            lo = float("-inf") if i == 0 else b[i - 1]
            hi = float("inf") if i + 1 == levels else b[i]
            p = ncdf(hi) - ncdf(lo)
            nxt[i] = (npdf(lo) - npdf(hi)) / p if p > 1e-16 else 0.5 * (lo + hi)
        for i in range(levels // 2):
            sym = 0.5 * (nxt[levels - 1 - i] - nxt[i])
            nxt[i] = -sym
            nxt[levels - 1 - i] = sym
        if max(abs(a - b_) for a, b_ in zip(c, nxt)) < 1e-14:
            c = nxt
            break
        c = nxt
    bounds = [0.5 * (c[i] + c[i + 1]) for i in range(levels - 1)]
    return np.array(c, dtype=np.float64), np.array(bounds, dtype=np.float64)


# -----------------------------------------------------------------------------
# Vectorized 5% ridge-damped C6B_Q4_ACT_BLK (exact math match to quantize.rs)
# -----------------------------------------------------------------------------
def quantize_c6b_q4_act_blk(
    w_f32: torch.Tensor,  # [out_dim, in_dim]
    signs_np: np.ndarray,
    H256_f64: torch.Tensor,
    G_blocks_f64: List[torch.Tensor],  # len = ng, each [256, 256] rotated covariance
    cents_f64: np.ndarray,
    bounds_f64: np.ndarray,
    opt_iters: int = 8,
    device: str = "cuda",
) -> Tuple[np.ndarray, np.ndarray, torch.Tensor]:
    """
    Returns:
      packed_codes: uint8 [out_dim, ng, 128] (lo nibble = even idx, hi = odd idx)
      scales_f16:   uint16 [out_dim, ng]
      w_hat_rot:    float32 [out_dim, in_dim] reconstructed in rotated basis (f16 scale applied)
    """
    out_dim, in_dim = w_f32.shape
    ng = in_dim // ROT_BLK
    signs_t = torch.from_numpy(signs_np).to(device=device, dtype=torch.float64)
    w_rot = fwht_block_256_torch(w_f32.to(device=device, dtype=torch.float64), signs_t, H256_f64)

    cents = torch.from_numpy(cents_f64).to(device=device, dtype=torch.float64)   # [16]
    bounds = torch.from_numpy(bounds_f64).to(device=device, dtype=torch.float64) # [15]

    packed = np.empty((out_dim, ng, 128), dtype=np.uint8)
    scales_u16 = np.empty((out_dim, ng), dtype=np.uint16)
    w_hat_rot = torch.empty((out_dim, in_dim), dtype=torch.float32, device=device)

    for g in range(ng):
        z = w_rot[:, g * ROT_BLK:(g + 1) * ROT_BLK]  # [N, 256] f64
        cov = G_blocks_f64[g].to(device=device, dtype=torch.float64)
        # Symmetrize & apply 5% diagonal ridge shrinkage
        cov = 0.5 * (cov + cov.T)
        diag_mean = torch.clamp(torch.diagonal(cov), min=0.0).mean().clamp(min=1e-12)
        damp = 0.05 * diag_mean
        Gd = cov + damp * torch.eye(ROT_BLK, dtype=torch.float64, device=device)
        diag_gd = torch.diagonal(Gd).clamp(min=1e-12)  # [256]

        norm_sq = (z * z).sum(dim=1)  # [N]
        rms = torch.sqrt((norm_sq / ROT_BLK).clamp(min=1e-24))
        scale = rms.clone()
        idx = torch.searchsorted(bounds, (z / scale[:, None]).contiguous()).clamp(0, 15)  # [N, 256]

        init_scale = scale.clone()
        init_idx = idx.clone()

        def obj(sc, ci):
            e = sc[:, None] * cents[ci] - z
            return (e * (e @ Gd)).sum(dim=1)

        init_loss = obj(scale, idx)

        s_z = z @ Gd  # constant across opt_iters
        for _ in range(opt_iters):
            c_mat = cents[idx]  # [N, 256]
            s_c = c_mat @ Gd    # [N, 256]
            num = (c_mat * s_z).sum(dim=1)
            den = (c_mat * s_c).sum(dim=1).clamp(min=1e-24)
            next_sc = (num / den).clamp(min=1e-12)

            err = next_sc[:, None] * c_mat - z
            h_e = err @ Gd  # [N, 256]
            inv_sc = 1.0 / next_sc

            # Branchless exact sequential coordinate-descent sweep (zero GPU->CPU syncs!)
            prev_idx = idx.clone()
            for i in range(ROT_BLK):
                sig_ii = diag_gd[i]
                old_i = idx[:, i]
                old_q = next_sc * cents[old_i]
                rest_grad = h_e[:, i] - sig_ii * err[:, i]
                target = z[:, i] - rest_grad / sig_ii
                ni = torch.bucketize((target * inv_sc).contiguous(), bounds)
                new_q = next_sc * cents[ni]
                delta = new_q - old_q
                idx[:, i] = ni
                err[:, i] += delta
                h_e.add_(delta[:, None] * Gd[i][None, :])
            scale = next_sc
            if torch.equal(idx, prev_idx):
                break

        final_loss = obj(scale, idx)
        revert = final_loss > init_loss
        scale = torch.where(revert, init_scale, scale)
        idx = torch.where(revert[:, None], init_idx, idx)

        sc_f16_t = scale.to(torch.float16)
        sc_eff = sc_f16_t.to(torch.float32)
        zero_mask = norm_sq <= 1e-24
        sc_f16_t = torch.where(zero_mask, torch.zeros_like(sc_f16_t), sc_f16_t)
        sc_eff = torch.where(zero_mask, torch.zeros_like(sc_eff), sc_eff)
        idx = torch.where(zero_mask[:, None], torch.full_like(idx, 8), idx)

        q_np = idx.to(torch.uint8).cpu().numpy()
        packed[:, g, :] = (q_np[:, 0::2] & 0x0F) | ((q_np[:, 1::2] & 0x0F) << 4)
        scales_u16[:, g] = sc_f16_t.cpu().numpy().view(np.uint16)
        w_hat_rot[:, g * ROT_BLK:(g + 1) * ROT_BLK] = sc_eff[:, None] * cents[idx].to(torch.float32)

    return packed, scales_u16, w_hat_rot


def quantize_q8_0_rows(w_rot_f32: np.ndarray) -> Tuple[bytes, np.ndarray]:
    """GGML Q8_0: per-32-block (f16 d, 32 x i8 qs) = 34 B/block."""
    out_dim, in_dim = w_rot_f32.shape
    assert in_dim % 32 == 0
    nb = in_dim // 32
    wb = w_rot_f32.reshape(out_dim, nb, 32).astype(np.float32)
    amax = np.abs(wb).max(axis=2)
    d_f16 = (amax / 127.0).astype(np.float16)
    d_f32 = d_f16.astype(np.float32)[:, :, None]
    d_safe = np.where(d_f32 > 0.0, d_f32, 1.0)
    inv = np.where(d_f32 > 0.0, 1.0 / d_safe, 0.0)
    qs = np.clip(np.round(wb * inv), -127, 127).astype(np.int8)
    # Pack interleaved [f16 d (2B), i8 qs (32B)]
    out = np.empty((out_dim, nb, 34), dtype=np.uint8)
    out[:, :, 0:2] = d_f16.view(np.uint16).view(np.uint8).reshape(out_dim, nb, 2)
    out[:, :, 2:34] = qs.view(np.uint8)
    w_hat = (qs.astype(np.float32) * d_f32).reshape(out_dim, in_dim)
    return out.tobytes(), w_hat


def quantize_vocab_q8_row(emb_f32: np.ndarray) -> Tuple[bytes, np.ndarray]:
    """Per-row absmax Q8_Row: i8[V, D] + f16[V] scales."""
    row_max = np.abs(emb_f32).max(axis=1)
    scales_f16 = np.where(row_max > 0.0, row_max / 127.0, 0.0).astype(np.float16)
    sc_f32 = scales_f16.astype(np.float32)[:, None]
    sc_safe = np.where(sc_f32 > 0.0, sc_f32, 1.0)
    inv_sc = np.where(sc_f32 > 0.0, 1.0 / sc_safe, 0.0)
    q_i8 = np.clip(np.round(emb_f32 * inv_sc), -127, 127).astype(np.int8)
    emb_hat = (q_i8.astype(np.float32) * sc_f32).astype(np.float32)
    return q_i8.tobytes() + scales_f16.view(np.uint16).tobytes(), emb_hat


# -----------------------------------------------------------------------------
# Pure-PyTorch UltraBERT-150M-nli forward (exact match to modeling_ultrabert.py)
# -----------------------------------------------------------------------------
def build_rope_tables(max_len: int, head_dim: int, theta: float, device="cuda"):
    inv = 1.0 / (theta ** (torch.arange(0, head_dim, 2, dtype=torch.float32, device=device) / head_dim))
    pos = torch.arange(0, max_len, dtype=torch.float32, device=device)
    freqs = torch.outer(pos, inv)  # [max_len, head_dim/2]
    return freqs.cos(), freqs.sin()  # non-interleaved half-split


def apply_rope_half(x: torch.Tensor, cos: torch.Tensor, sin: torch.Tensor) -> torch.Tensor:
    # x: [T, H, HD], cos/sin: [T, HD/2]
    half = x.shape[-1] // 2
    x1 = x[..., :half]
    x2 = x[..., half:]
    c = cos[:, None, :]
    s = sin[:, None, :]
    return torch.cat([x1 * c - x2 * s, x1 * s + x2 * c], dim=-1)


def rms_norm(x: torch.Tensor, w: torch.Tensor, eps: float) -> torch.Tensor:
    var = x.float().pow(2).mean(dim=-1, keepdim=True)
    return (x.float() * torch.rsqrt(var + eps)).to(w.dtype) * w


def ultrabert_forward(
    ids: List[int],
    sd: Dict[str, torch.Tensor],
    cfg: dict,
    rope_local: Tuple[torch.Tensor, torch.Tensor],
    rope_global: Tuple[torch.Tensor, torch.Tensor],
    device: str = "cuda",
    emb_override: torch.Tensor = None,
    gram_accum: Dict[Tuple[int, str], torch.Tensor] = None,
    signs_768_t: torch.Tensor = None,
    signs_1024_t: torch.Tensor = None,
    H256_f64: torch.Tensor = None,
    layer_anis_out: list = None,
) -> torch.Tensor:
    t_len = len(ids)
    nh = cfg["num_attention_heads"]
    hd = cfg["head_dim"]
    eps = cfg["rms_norm_eps"]
    wins = cfg["attention_windows"]
    scale = hd ** -0.5

    if emb_override is not None:
        x = emb_override[ids].to(device=device, dtype=torch.float32)
    else:
        x = sd["ultrabert.embed_tokens.weight"][ids].to(device=device, dtype=torch.float32)

    pos_idx = torch.arange(t_len, device=device)
    cos_l, sin_l = rope_local[0][:t_len], rope_local[1][:t_len]
    cos_g, sin_g = rope_global[0][:t_len], rope_global[1][:t_len]
    # Exact local mask from modeling_ultrabert.py line 388: tril(W).triu(-W) -> |q-k| <= 128
    dist = (pos_idx[:, None] - pos_idx[None, :]).abs()
    local_bias = torch.where(dist <= 128, torch.zeros((t_len, t_len), device=device), torch.full((t_len, t_len), -1e30, device=device))

    def accum(li: int, key: str, mat: torch.Tensor, signs_t: torch.Tensor):
        if gram_accum is None:
            return
        m64 = mat.to(torch.float64)
        if li == 0 and key == "attn_in" and layer_anis_out is not None:
            # Measure L0 anisotropy before vs after SignedBlockHadamard(256)
            var_b = (m64 * m64).mean(dim=0)
            layer_anis_out.append(("before", float(var_b.max() / var_b.min().clamp(min=1e-18))))
        m_rot = fwht_block_256_torch(m64, signs_t, H256_f64)
        if li == 0 and key == "attn_in" and layer_anis_out is not None:
            var_a = (m_rot * m_rot).mean(dim=0)
            layer_anis_out.append(("after", float(var_a.max() / var_a.min().clamp(min=1e-18))))
        ng = m_rot.shape[1] // ROT_BLK
        for g in range(ng):
            mg = m_rot[:, g * ROT_BLK:(g + 1) * ROT_BLK]
            G = mg.T @ mg
            k = (li, key, g)
            if k not in gram_accum:
                gram_accum[k] = G
            else:
                gram_accum[k] += G

    for li in range(cfg["num_hidden_layers"]):
        p = f"ultrabert.layers.{li}"
        h = rms_norm(x, sd[f"{p}.input_layernorm.weight"], eps)
        accum(li, "attn_in", h, signs_768_t)

        q = F.linear(h, sd[f"{p}.self_attn.q_proj.weight"]).view(t_len, nh, hd)
        k = F.linear(h, sd[f"{p}.self_attn.k_proj.weight"]).view(t_len, nh, hd)
        v = F.linear(h, sd[f"{p}.self_attn.v_proj.weight"]).view(t_len, nh, hd)
        c, s = (cos_g, sin_g) if wins[li] is None else (cos_l, sin_l)
        q = apply_rope_half(q, c, s)
        k = apply_rope_half(k, c, s)

        # [H, T, HD]
        qt = q.transpose(0, 1)
        kt = k.transpose(0, 1)
        vt = v.transpose(0, 1)
        scores = torch.matmul(qt, kt.transpose(-2, -1)) * scale
        if wins[li] is not None:
            scores = scores + local_bias[None, :, :]
        probs = F.softmax(scores, dim=-1)
        ao = torch.matmul(probs, vt).transpose(0, 1).contiguous().view(t_len, nh * hd)
        accum(li, "attn_out", ao, signs_768_t)
        x = x + F.linear(ao, sd[f"{p}.self_attn.o_proj.weight"])

        h = rms_norm(x, sd[f"{p}.post_attention_layernorm.weight"], eps)
        accum(li, "mlp_in", h, signs_768_t)
        gate = F.linear(h, sd[f"{p}.mlp.gate_proj.weight"])
        up = F.linear(h, sd[f"{p}.mlp.up_proj.weight"])
        act = F.silu(gate) * up
        accum(li, "mlp_act", act, signs_1024_t)
        x = x + F.linear(act, sd[f"{p}.mlp.down_proj.weight"])

    x = rms_norm(x, sd["ultrabert.norm.weight"], eps)
    return F.linear(x[0], sd["classifier.weight"], sd["classifier.bias"])


# -----------------------------------------------------------------------------
# Strictly disjoint Calibration (288 pairs) & Held-Out Eval (200 pairs + QS25-28)
# -----------------------------------------------------------------------------
def build_calibration_pairs() -> List[Tuple[str, str]]:
    """288 diverse pairs strictly disjoint from the eval suite (incl. long 512-900 tok pairs)."""
    base = [
        ("A veterinarian examined the injured hawk and placed a splint on its left wing.", "A medical specialist treated a wounded bird."),
        ("A veterinarian examined the injured hawk and placed a splint on its left wing.", "The hawk was released into the forest immediately without treatment."),
        ("A veterinarian examined the injured hawk and placed a splint on its left wing.", "The clinic plans to adopt two golden retrievers next spring."),
        ("The municipal water authority reduced chlorine levels by twelve percent after filtration upgrades.", "Water treatment operations lowered chlorine concentrations following equipment improvements."),
        ("The municipal water authority reduced chlorine levels by twelve percent after filtration upgrades.", "Chlorine levels rose sharply after the new filters were installed."),
        ("The municipal water authority reduced chlorine levels by twelve percent after filtration upgrades.", "Property taxes in the eastern district increased last autumn."),
        ("No passenger was permitted to board the ferry until the coast guard cleared the fog advisory.", "Boarding waited for maritime weather clearance."),
        ("No passenger was permitted to board the ferry until the coast guard cleared the fog advisory.", "Passengers boarded the ferry while the fog advisory was still active."),
        ("Every database replica must acknowledge a quorum write before the coordinator marks it durable.", "A durable write requires confirmation from a replica quorum."),
        ("Every database replica must acknowledge a quorum write before the coordinator marks it durable.", "The coordinator marks writes durable before any replica replies."),
        ("The bakery closed two hours early because the main convection oven lost power.", "A power failure in the oven caused an early bakery closure."),
        ("The bakery closed two hours early because the main convection oven lost power.", "The bakery stayed open past midnight to bake wedding cakes."),
        ("Claire taught Mateo how to calibrate the spectrometers inside the basement laboratory.", "Mateo learned spectrometer calibration from Claire."),
        ("Claire taught Mateo how to calibrate the spectrometers inside the basement laboratory.", "Mateo instructed Claire on how to repair an acoustic guitar."),
        ("The botanist cataloged forty alpine fern species along the northern granite ridge.", "Forty varieties of ferns were recorded on the north slope."),
        ("The botanist cataloged forty alpine fern species along the northern granite ridge.", "No plants were discovered on the granite ridge."),
        ("The satellite entered safe mode after a solar particle event corrupted its star tracker.", "Radiation disrupted the spacecraft navigation sensor."),
        ("The satellite entered safe mode after a solar particle event corrupted its star tracker.", "The satellite completed its mission with zero anomalies."),
        ("Although the bridge passed static load checks, engineers deferred reopening until seismic sensors were replaced.", "Reopening was delayed pending seismic sensor replacement."),
        ("Although the bridge passed static load checks, engineers deferred reopening until seismic sensors were replaced.", "The bridge reopened immediately once static tests finished."),
        ("Dr. Patel prescribed rest and hydration rather than antibiotics for the viral sinus infection.", "Antibiotics were not prescribed for the viral illness."),
        ("Dr. Patel prescribed rest and hydration rather than antibiotics for the viral sinus infection.", "The patient received a double course of intravenous antibiotics."),
        ("The quarterly audit flagged three missing invoices from regional freight carriers.", "Auditors identified incomplete freight billing records."),
        ("The quarterly audit flagged three missing invoices from regional freight carriers.", "Every freight invoice was accounted for with zero discrepancies."),
    ]
    domains = [
        ("compiler", "AST pass", "constant folding", "runtime latency"),
        ("glacier", "ice core", "isotopic oxygen", "ancient rainfall"),
        ("symphony", "cellist", "tempo drift", "final movement"),
        ("orchard", "irrigation valve", "frost alert", "apple harvest"),
        ("harbor", "tugboat crew", "cargo barge", "low tide"),
        ("museum", "conservator", "pigment sample", "oil canvas"),
        ("subway", "signal relay", "express line", "morning rush"),
        ("solar farm", "inverter bank", "grid frequency", "cloud front"),
        ("hospital", "triage nurse", "oxygen flow", "emergency bay"),
        ("library", "archivist", "parchment folio", "humidity control"),
        ("foundry", "furnace operator", "slag sensor", "steel billet"),
        ("aviation", "flight dispatcher", "crosswind limit", "runway approach"),
    ]
    pairs = list(base)
    rng = random.Random(20261221)
    for idx, (dom, actor, obj, metric) in enumerate(domains):
        pairs.extend([
            (f"At the {dom}, the {actor} monitored {obj} closely because {metric} drifted outside expected bounds.",
             f"The {actor} tracked {obj} during a deviation in {metric}."),
            (f"At the {dom}, the {actor} never ignored {obj} when {metric} remained unstable overnight.",
             f"The {actor} paid zero attention to {obj} despite unstable {metric}."),
            (f"At the {dom}, the {actor} scheduled maintenance on {obj} for next Tuesday.",
             f"Staff in the {dom} will receive updated uniforms next winter."),
            (f"Because the regulator rejected the draft report, the {dom} team revised its {metric} methodology.",
             f"The draft report was approved without any methodology changes."),
            (f"The lead engineer handed the {obj} calibration log to the {actor} before departing.",
             f"The {actor} received the {obj} calibration log from the lead engineer."),
            (f"The lead engineer handed the {obj} calibration log to the {actor} before departing.",
             f"The lead engineer received the {obj} calibration log from the {actor}."),
        ])
    # Extra varied negation / conditional / numerical calibration pairs
    nums = [(14, 15), (42, 43), (120, 80), (500, 505), (9, 6), (2500, 1200)]
    for a, b in nums:
        pairs.extend([
            (f"The reservoir held exactly {a} million gallons prior to the autumn storm.", f"More than {b} million gallons were stored in the reservoir before the storm." if a < b else f"At least {b} million gallons were stored in the reservoir."),
            (f"Fewer than {a} attendees submitted feedback cards before the conference hall emptied.", f"Every attendee completed a feedback card at the door."),
            (f"Without an approved badge, contractors cannot unlock the server cages on floor {a}.", f"Badge approval is required to enter floor {a} server cages."),
            (f"Only units manufactured after batch {a} include the reinforced titanium bracket.", f"Units from batch {a - 2} lack the reinforced titanium bracket."),
        ])
    # Long 512-900 token calibration pairs (exercising global rope theta=2.56M!)
    filler_chunks = [
        "Regional field stations transmitted barometric readings every twenty minutes while automated calibration routines compared each barometer against a redundant reference chamber buried three meters beneath frost line. ",
        "Archival maintenance logs cataloged serial replacements, connector torque inspections, cable shielding upgrades, and periodic dielectric checks across every subterranean conduit linking the northern annex to the central telemetry vault. ",
        "Independent reviewers verified that timestamps followed monotonic UTC ordering, that checksums matched archived manifests, and that operators documented every temporary bypass valve opened during scheduled drainage windows. ",
        "Inventory ledgers recorded shipping weights, pallet dimensions, customs declarations, cold-chain temperature envelopes, and signed handoff confirmations from each depot supervisor along the overland corridor. ",
    ]
    for i in range(48):
        lead = f"Record {1000 + i}: The primary turbine shutdown threshold was set to {60 + i} degrees Celsius in annex {i % 7}. "
        body = "".join(filler_chunks[(i + j) % len(filler_chunks)] for j in range(14 + (i % 8)))
        if i % 3 == 0:
            hyp = f"In annex {i % 7}, the primary turbine shuts down at {60 + i} degrees Celsius."
        elif i % 3 == 1:
            hyp = f"The primary turbine shutdown threshold in annex {i % 7} was set to {200 + i} degrees Celsius."
        else:
            hyp = f"Engineers painted the exterior fence of annex {i % 7} forest green last summer."
        pairs.append((lead + body, hyp))
    # Ensure exact deterministic size >= 256 (here ~168 + 48 -> pad to 288 with extra unique factual/counterfactual pairs)
    verbs = [
        ("approved", "rejected", "reviewed"),
        ("accelerated", "halted", "measured"),
        ("encrypted", "exposed", "compressed"),
        ("doubled", "halved", "audited"),
        ("expanded", "shrank", "charted"),
    ]
    subjects = [
        "fiscal board", "biology consortium", "transit agency", "robotics unit",
        "forestry desk", "marine institute", "ceramic guild", "weather bureau",
        "power cooperative", "genetics wing", "signal lab", "optics team",
        "rail authority", "climate center", "battery plant", "radar crew",
        "vaccine trial", "mining survey", "canal office", "lunar relay",
    ]
    objects_ = ["budget", "protocol", "schedule", "pipeline", "blueprint", "charter"]
    for i in range(288 - len(pairs)):
        s = subjects[i % len(subjects)]
        o = objects_[(i // len(subjects)) % len(objects_)]
        vp, vn, vu = verbs[i % len(verbs)]
        mode = i % 3
        prem = f"On day {i + 10}, the {s} formally {vp} the revised {o} after committee hearings."
        if mode == 0:
            hyp = f"The {s} {vp} a revised {o} following hearings."
        elif mode == 1:
            hyp = f"The {s} {vn} the revised {o} and canceled the hearings."
        else:
            hyp = f"The {s} expects two new interns to join next quarter."
        pairs.append((prem, hyp))
    rng.shuffle(pairs)
    return pairs[:288]


def build_eval_pairs() -> List[Tuple[str, str, str]]:
    """
    200 strictly disjoint held-out pairs: (premise, hypothesis, bucket)
      - 120 'balanced'
      - 40  'adversarial_neg_swap'
      - 40  'long_512_1536'
    """
    items: List[Tuple[str, str, str]] = []

    # 120 balanced (40 entailment-style, 40 neutral-style, 40 contradiction-style)
    bal_facts = [
        ("The violinist paused during rehearsal to tune her lowest string before restarting the concerto.",
         "A musician adjusted her instrument during practice.",
         "She threw her violin away and canceled the entire season.",
         "The concert hall seats nine hundred guests on the upper balcony."),
        ("Heavy sleet forced the mountain highway patrol to install chain checkpoints near mile marker forty.",
         "Winter weather led police to enforce tire-chain requirements on the mountain road.",
         "Clear dry roads prompted the patrol to remove all winter advisories near mile marker forty.",
         "Three ski lodges near the summit offer discounted weekday passes."),
        ("An archaeological team uncovered intact bronze coins beneath the courtyard tiles of the Roman villa.",
         "Excavators found preserved metal currency under a villa floor.",
         "No artifacts of any kind were found anywhere beneath the villa courtyard.",
         "The excavation permit will expire at the end of November."),
        ("City council voted seven to two to convert the abandoned rail spur into a lit bicycle corridor.",
         "The council approved turning an unused railway into a bike path.",
         "City council unanimously voted to demolish the rail spur for a parking garage.",
         "Local schools scheduled a recycling drive for Saturday morning."),
        ("When the thermostat detected a coolant leak, the diagnostic screen locked out high-power charging.",
         "A coolant problem stopped the charger from delivering high power.",
         "High-power charging continued unimpeded while coolant leaked onto the garage floor.",
         "The owner intends to wash the vehicle after the weekend trip."),
        ("Both witnesses independently identified the blue delivery van parked beside the alley entrance.",
         "Two people reported seeing the same blue van near the alley.",
         "Witnesses disagreed completely about whether any vehicle was near the alley.",
         "The streetlamp above the bakery was installed ten years ago."),
        ("The software patch eliminated a memory leak that previously crashed background indexing workers after six hours.",
         "Patching the program fixed a crash-causing memory issue in background workers.",
         "The patch introduced severe memory leaks that crashed workers every five minutes.",
         "Marketing plans to publish a blog post describing the upcoming conference."),
        ("Because soil acidity exceeded safe citrus tolerances, growers applied crushed limestone across the southern acreage.",
         "Growers treated acidic southern plots with limestone to help citrus crops.",
         "The soil was highly alkaline, so growers dumped sulfur across the northern pasture.",
         "Tractor fuel prices fluctuated slightly during the spring planting window."),
        ("The cardiologist lowered the dosage after two consecutive weeks of normal ambulatory blood pressure readings.",
         "Stable blood pressure led the doctor to reduce the medication dose.",
         "Alarming blood pressure spikes forced the cardiologist to triple the patient's dose.",
         "The patient prefers walking around the lake early on Sundays."),
        ("During the eclipse, solar generation dropped sharply across the western basin while hydro reservoirs ramped output to compensate.",
         "Hydropower increased output to offset lower solar energy during the eclipse.",
         "Solar output surged to record highs during the total eclipse while hydro turbines shut down.",
         "Several tourists purchased tinted glasses from roadside vendors."),
        ("The publisher delayed the hardcover release because the cartographer requested updated coastline plates.",
         "Map plate revisions postponed the hardcover book launch.",
         "The hardcover edition shipped two weeks early with no map updates.",
         "An audiobook narrator is auditioning studios in Chicago."),
        ("Inspectors sealed the north grain silo after moisture meters exceeded sixteen percent along the concrete wall.",
         "Excess humidity inside the north silo prompted inspectors to close it.",
         "Inspectors declared the north silo bone-dry and cleared it for immediate export.",
         "The cooperative owns two flatbed trucks painted silver."),
        ("Maria finished grading the midterm essays before boarding the evening express train to Boston.",
         "Maria completed her grading prior to leaving on the train.",
         "Maria left all midterm essays ungraded until she returned from Boston.",
         "The train station cafe sells fresh peppermint tea."),
        ("After three failed launch scrubs due to helium pressure fluctuations, engineers replaced the main ullage regulator.",
         "Repeated helium pressure scrubs led to a regulator replacement.",
         "The rocket lifted off smoothly on the very first attempt with its original regulator.",
         "Spectators lined the causeway with folding chairs and binoculars."),
        ("The ceramicist fired the stoneware bowls slowly to prevent thermal cracking in the thick cobalt glaze.",
         "Slow kiln firing helped protect the glazed bowls from cracking.",
         "The ceramicist cooled the red-hot bowls in ice water to shatter the glaze deliberately.",
         "The gallery downtown opens at eleven on Thursdays."),
        ("All laboratory pipettes passed gravimetric verification within half a percent of nominal volume.",
         "Every tested pipette met tight volumetric accuracy tolerances.",
         "Most pipettes failed verification by more than twenty percent.",
         "The lab coat supplier changed its shipping courier last month."),
        ("A sudden drop in barometric pressure prompted harbor masters to double the mooring lines on every trawler.",
         "Falling air pressure caused crews to add extra mooring lines at the harbor.",
         "Harbor masters loosened all ropes and sent every trawler into open ocean swells.",
         "The fish market sells smoked mackerel on Friday afternoons."),
        ("Two separate clinical cohorts observed modest fatigue reductions when participants maintained consistent sleep schedules.",
         "Regular sleep timing correlated with less fatigue in two patient groups.",
         "Consistent sleep caused severe exhaustion across every clinical cohort tested.",
         "Enrollment brochures were translated into French and Portuguese."),
        ("The accountant reconciled the petty cash ledger with every receipt stored inside the cedar lockbox.",
         "Petty cash records matched the physical receipts kept in the lockbox.",
         "Half of the petty cash ledger entries lacked any supporting receipt.",
         "The office ordered ergonomic chairs for the conference annex."),
        ("By redirecting river runoff into restored wetlands, the county cut downstream flood crests nearly in half.",
         "Wetland restoration substantially reduced flood peaks downstream.",
         "Redirecting runoff into wetlands doubled downstream flood heights during storms.",
         "Birdwatchers spotted three migratory herons near the gravel trail."),
        ("The customs broker submitted revised tariff codes before the container vessel reached the outer anchorage.",
         "Updated customs paperwork arrived prior to the ship anchoring.",
         "The ship departed without the broker ever filing any tariff documentation.",
         "The shipping company paints its crane booms bright yellow."),
        ("A backup diesel generator carried the clinic pharmacy coolers throughout the four-hour substation outage.",
         "Emergency power kept vaccine and medicine coolers running during the blackout.",
         "Pharmacy coolers warmed to room temperature because no backup generator existed.",
         "The clinic remodeled its waiting room lobby last October."),
        ("The historian cross-referenced parish registers against shipping manifests to confirm the family emigrated in 1884.",
         "Two independent records placed the family's emigration in 1884.",
         "Parish registers proved the family never left their hometown during the nineteenth century.",
         "The university press plans a paperback reprint next autumn."),
        ("Thermal imaging exposed missing attic insulation directly above the north bedroom closet.",
         "Heat scans revealed an uninsulated gap above a bedroom closet.",
         "Thermal imaging confirmed thick uniform insulation over every square foot of the attic.",
         "The homeowner recently repainted the front porch steps."),
        ("The referee disallowed the late equalizer after video review showed an offside deflection near the penalty spot.",
         "Video review overturned the goal because of an offside touch.",
         "The late goal stood unchallenged and secured a draw for the visitors.",
         "Over forty thousand supporters attended the stadium match."),
        ("Adding trace boron improved the hardenability of the low-carbon alloy without raising brittleness.",
         "Small boron additions made the alloy easier to harden while keeping toughness.",
         "Trace boron ruined the alloy by making it shatter under minimal load.",
         "The metallurgy department hosts a seminar every Tuesday evening."),
        ("The translator preserved the proverb's dry humor by choosing an equivalent maritime idiom in English.",
         "An idiomatic English phrase conveyed the original proverb's tone.",
         "The translator deleted the proverb entirely and replaced it with a blank line.",
         "Her desk sits beside a tall window overlooking the courtyard."),
        ("Geologists dated the volcanic ash bed using argon decay measurements from trapped feldspar crystals.",
         "Radiometric dating of crystals established the age of the ash layer.",
         "Geologists refused to analyze the feldspar crystals and guessed the layer age blindly.",
         "Campers hiked six miles along the ridge before dusk."),
        ("The kennel separated the nervous puppy from larger dogs until its vaccinations took full effect.",
         "For safety and health reasons, the puppy was kept apart from bigger dogs temporarily.",
         "The puppy immediately wrestled inside the main yard with twelve adult shepherds.",
         "The shelter receives kibble donations from a local grocery store."),
        ("An automated linter caught the dangling pointer lifetime issue before the branch entered code review.",
         "Static analysis flagged the memory bug prior to human review.",
         "The dangling pointer slipped silently into production with zero tooling warnings.",
         "Developers scheduled their quarterly planning meeting for Monday."),
        ("The pianist memorized the entire sonata in six weeks despite practicing only ninety minutes each evening.",
         "She learned the sonata by heart on a modest daily practice schedule.",
         "She relied heavily on sheet music throughout the recital because she forgot the piece.",
         "The theater tuned its grand piano the morning of the concert."),
        ("Solar desalination membranes operated at lower pressure after engineers coated the channels to resist biofouling.",
         "Anti-fouling coatings enabled desalination at reduced operating pressure.",
         "The new coatings clogged the membranes immediately and doubled required pressure.",
         "Coastal towns rely heavily on tourism during July and August."),
        ("The jurors deliberated for fourteen hours before returning a unanimous verdict on the breach-of-contract claim.",
         "The jury reached full agreement after fourteen hours of discussion.",
         "The judge declared a mistrial because the jury stayed hopelessly deadlocked.",
         "Courthouse steps were swept clean before dawn."),
        ("Because the lighthouse lens cracked during the gale, technicians switched to a rotating LED beacon temporarily.",
         "A temporary LED light replaced the damaged glass lens.",
         "The cracked glass lens continued operating untouched with no LED backup.",
         "Ferry schedules shift to hourly departures in September."),
        ("The nutritionist replaced sugary breakfast pastries with oats, walnuts, and unsweetened yogurt.",
         "Breakfast now emphasized whole oats, nuts, and plain yogurt instead of sweets.",
         "The updated meal plan doubled refined sugar intake every morning.",
         "The cafeteria installed ceramic tile near the beverage station."),
        ("Automated drones mapped coastal dune erosion within two centimeters after the November king tide.",
         "Drone surveys measured post-tide dune changes with centimeter-scale accuracy.",
         "No coastal imagery was collected after the November tide.",
         "Lifeboat volunteers held a safety briefing on Thursday."),
        ("The potter centered five pounds of stoneware clay on the wheel before pulling a tall narrow vase.",
         "She shaped a tall vase from centered clay on a wheel.",
         "The potter carved a wooden bowl using hand chisels on a workbench.",
         "The studio kiln sits beneath a corrugated steel awning."),
        ("Emergency crews diverted traffic onto the frontage road while utility linemen replaced the toppled cedar pole.",
         "A downed pole prompted crews to reroute vehicles temporarily.",
         "All lanes stayed open at full speed while crews left the fallen pole across the asphalt.",
         "The convenience store on Elm Street opened in 1998."),
        ("Pharmacists double-checked the pediatric dosing chart because decimal shifts can cause severe harm.",
         "Careful chart verification guarded against dangerous dosing mistakes.",
         "Pharmacists dispensed children's medication randomly without checking any chart.",
         "The clinic prints appointment reminders on recycled paper."),
        ("The botanists grew identical mustard seedlings under blue and amber lamps to measure stem elongation rates.",
         "An experiment compared seedling growth under two different light colors.",
         "All seedlings were locked in complete darkness with no lamps present.",
         "Two graduate students presented posters at the spring symposium."),
    ]
    for p, ent, con, neu in bal_facts:
        items.append((p, ent, "balanced"))
        items.append((p, con, "balanced"))
        items.append((p, neu, "balanced"))
    assert len(items) == 120

    # 40 adversarial negation & active/passive entity-role-reversal pairs
    adv_pairs = [
        ("Alice mentored Bob throughout his first year in the cardiology fellowship.", "Bob mentored Alice during her cardiology fellowship."),
        ("Alice mentored Bob throughout his first year in the cardiology fellowship.", "Bob received mentorship from Alice in his first year."),
        ("The predator chased the gazelle across the dry riverbed at dusk.", "The gazelle chased the predator across the dry riverbed."),
        ("The predator chased the gazelle across the dry riverbed at dusk.", "The gazelle was pursued by the predator at dusk."),
        ("Neither the treasurer nor the secretary signed the amended lease.", "The treasurer signed the amended lease."),
        ("Neither the treasurer nor the secretary signed the amended lease.", "The amended lease remained unsigned by both officers."),
        ("It is not true that the compiler disables bounds checking in safe mode.", "The compiler leaves bounds checking enabled in safe mode."),
        ("It is not true that the compiler disables bounds checking in safe mode.", "Safe mode turns off bounds checking."),
        ("The tenant sued the landlord over unresolved winter heating failures.", "The landlord sued the tenant over heating failures."),
        ("The tenant sued the landlord over unresolved winter heating failures.", "The landlord was sued by the tenant regarding heating."),
        ("Hardly any samples survived the prolonged freezer outage on level four.", "Nearly all samples were destroyed during the freezer outage."),
        ("Hardly any samples survived the prolonged freezer outage on level four.", "Every sample remained frozen and intact during the outage."),
        ("The referee warned the goalkeeper after the striker fouled him.", "The goalkeeper fouled the striker."),
        ("The referee warned the goalkeeper after the striker fouled him.", "The striker committed a foul against the goalkeeper."),
        ("Only senior analysts, never interns, may approve wire transfers above fifty thousand.", "Interns are allowed to approve sixty-thousand-dollar wire transfers."),
        ("Only senior analysts, never interns, may approve wire transfers above fifty thousand.", "Interns cannot approve wire transfers over fifty thousand."),
        ("Before David bought the sailboat from Priya, he inspected the hull.", "Priya bought the sailboat from David."),
        ("Before David bought the sailboat from Priya, he inspected the hull.", "Priya sold the sailboat to David after a hull inspection."),
        ("The nurse gave the pharmacist the corrected prescription form.", "The pharmacist gave the nurse the corrected prescription form."),
        ("The nurse gave the pharmacist the corrected prescription form.", "The corrected prescription form was handed to the pharmacist by the nurse."),
        ("Unless the backup seal fails, no coolant escapes into the outer housing.", "Coolant escapes even while the backup seal remains intact."),
        ("Unless the backup seal fails, no coolant escapes into the outer housing.", "An intact backup seal prevents coolant from entering the outer housing."),
        ("The defendant did not deny visiting the warehouse on Tuesday night.", "The defendant admitted not denying a Tuesday night warehouse visit."),
        ("The defendant did not deny visiting the warehouse on Tuesday night.", "The defendant flatly denied ever visiting the warehouse."),
        ("Sam outperformed Elena in the marathon, though Elena beat Sam in the half marathon.", "Elena finished ahead of Sam in the full marathon."),
        ("Sam outperformed Elena in the marathon, though Elena beat Sam in the half marathon.", "Sam lost to Elena in the half marathon."),
        ("The fire department prevented the brushfire from reaching the timber barn.", "The timber barn burned down completely in the brushfire."),
        ("The fire department prevented the brushfire from reaching the timber barn.", "Firefighters kept the timber barn safe from the brushfire."),
        ("Not every battery pack passed the cold-soak discharge threshold.", "At least one battery pack failed the cold-soak test."),
        ("Not every battery pack passed the cold-soak discharge threshold.", "All battery packs passed the cold-soak discharge test."),
        ("Maya hired Julian to translate the ancient legal tablets.", "Julian hired Maya to translate the legal tablets."),
        ("Maya hired Julian to translate the legal tablets.", "Julian was hired by Maya for tablet translation."),
        ("The audit found no evidence of intentional tampering with the meters.", "Auditors proved workers intentionally tampered with every meter."),
        ("The audit found no evidence of intentional tampering with the meters.", "No proof of deliberate meter tampering appeared in the audit."),
        ("Contrary to early rumors, the museum declined to loan the fresco abroad.", "The museum agreed to ship the fresco overseas."),
        ("Contrary to early rumors, the museum declined to loan the fresco abroad.", "The fresco was not loaned abroad by the museum."),
        ("The watchdog killed the rogue worker process before it corrupted the WAL.", "The rogue worker process terminated the watchdog."),
        ("The watchdog killed the rogue worker process before it corrupted the WAL.", "The rogue worker process was stopped by the watchdog."),
        ("Rarely does the coastal fog linger past noon during August.", "The coastal fog usually clears by noon in August."),
        ("Rarely does the coastal fog linger past noon during August.", "Thick coastal fog almost always remains until midnight in August."),
    ]
    for p, h in adv_pairs:
        items.append((p, h, "adversarial_neg_swap"))
    assert len(items) == 160

    # 40 long-context (512-1536 token) pairs testing local W=128 AND global rope_theta=2.56M!
    long_paras = [
        "Quarterly hydrological inspections cataloged spillway gate vibration spectra, sediment buildup behind concrete baffles, seepage readings along piezometer wells, and telemetry latency across microwave repeaters spanning forty miles of canyon terrain. ",
        "Field archivists verified each parchment folio against microfilmed catalog cards, documenting ink gall fading, binding thread tension, ambient humidity drift inside climate cabinets, and chain-of-custody signatures logged by visiting scholars. ",
        "Subsea fiber crews recorded optical attenuation per repeater span, tension readings on armored cable drums, acoustic beacon positioning offsets, and seawater temperature profiles collected during slow-speed dynamic positioning sweeps. ",
        "Agricultural cooperatives tracked nitrogen mineralization curves, soil compaction profiles across wheel tracks, drip-emitter pressure uniformity, cover-crop biomass yields, and post-harvest grain moisture histograms logged across twelve counties. ",
        "Structural inspectors photographed gusset plate rivets, recorded ultrasonic weld thickness profiles, monitored thermal expansion joint clearances across sunrise-to-noon cycles, and archived strain-gauge baselines from heavy freight crossings. ",
    ]
    for i in range(40):
        n_rep = 16 + (i % 14)  # ~600 to ~1350 tokens!
        code = f"REF-{300 + i}"
        val = 17 + (i * 3) % 70
        # Place the key needle near the START (far beyond W=128!) so ONLY global layers see it at token 0!
        needle = f"Key Mandate {code}: Maximum permitted latency for sector {i % 9} is strictly {val} milliseconds without exception. "
        body = "".join(long_paras[(i + j) % len(long_paras)] for j in range(n_rep))
        tail = f" End of dossier {code}: All remaining administrative appendices confirm normal staffing schedules."
        prem = body[:350] + " " + needle + body[350:] + tail
        # Half test exact start-of-doc / mid-doc needle, half contradiction, some neutral
        if i % 4 == 0:
            hyp = f"Under {code}, sector {i % 9} has a strict latency limit of {val} milliseconds."
        elif i % 4 == 1:
            hyp = f"Under {code}, sector {i % 9} allows up to {val + 45} milliseconds of latency."
        elif i % 4 == 2:
            hyp = f"Mandate {code} forbids latency above {val} milliseconds in sector {i % 9}."
        else:
            hyp = f"Dossier {code} recommends painting all monitoring cabinets bright orange."
        items.append((prem, hyp, "long_512_1536"))
    assert len(items) == 200
    return items


def load_qs25_28_probes() -> List[Tuple[str, str, str, float]]:
    meta = json.loads(H0_META_PATH.read_text(encoding="utf-8"))
    dim = meta["dim"]
    qvec = np.fromfile(H0_Q_PATH, dtype=np.float32).reshape(-1, dim)
    svec = np.fromfile(H0_S_PATH, dtype=np.float32).reshape(-1, dim)
    qn = qvec / np.maximum(np.linalg.norm(qvec, axis=1, keepdims=True), 1e-12)
    sn = svec / np.maximum(np.linalg.norm(svec, axis=1, keepdims=True), 1e-12)
    probes = []
    for i, q in enumerate(meta["queries"]):
        qid = q["id"]
        if qid in ("QS25", "QS26", "QS27", "QS28"):
            sims = qn[i] @ sn.T
            top = int(np.argmax(sims))
            probes.append((qid, meta["spans"][top]["text"], q["text"], float(sims[top])))
    assert len(probes) == 4, f"expected 4 probes, got {len(probes)}"
    return probes


# -----------------------------------------------------------------------------
# UBRT01 Binary Packing
# -----------------------------------------------------------------------------
def pack_tok_section(tok_json_path: pathlib.Path) -> Tuple[bytes, int, int, int]:
    tok = json.loads(tok_json_path.read_text(encoding="utf-8"))
    vocab_map = tok["model"]["vocab"]
    vocab_count = len(vocab_map)
    id_to_str = [None] * vocab_count
    for s, idx in vocab_map.items():
        id_to_str[idx] = s
    assert all(x is not None for x in id_to_str)

    v_offs = np.empty(vocab_count, dtype=np.uint32)
    v_lens = np.empty(vocab_count, dtype=np.uint16)
    chunks = []
    off = 0
    for idx in range(vocab_count):
        b = id_to_str[idx].encode("utf-8")
        assert len(b) < 65535
        v_offs[idx] = off
        v_lens[idx] = len(b)
        chunks.append(b)
        off += len(b)
    vocab_blob = b"".join(chunks)

    merges = tok["model"]["merges"]
    merge_arr = np.empty((len(merges), 3), dtype=np.uint32)
    for r_i, pair in enumerate(merges):
        if isinstance(pair, str):
            a, b = pair.split(" ", 1)
        else:
            a, b = pair[0], pair[1]
        merge_arr[r_i, 0] = vocab_map[a]
        merge_arr[r_i, 1] = vocab_map[b]
        merge_arr[r_i, 2] = vocab_map[a + b]

    added = tok.get("added_tokens", [])
    a_recs = []
    a_chunks = []
    a_off = 0
    for item in added:
        b = item["content"].encode("utf-8")
        flags = (1 if item.get("lstrip") else 0) | (2 if item.get("rstrip") else 0) | (4 if item.get("special") else 0)
        a_recs.append(struct.pack("<IIHBB", item["id"], a_off, len(b), flags, 0))
        a_chunks.append(b)
        a_off += len(b)
    added_blob = b"".join(a_chunks)

    hdr = struct.pack("<IIIII12s", vocab_count, len(merges), len(added), len(vocab_blob), len(added_blob), b"\x00" * 12)
    sec = hdr + v_offs.tobytes() + v_lens.tobytes() + vocab_blob + merge_arr.tobytes() + b"".join(a_recs) + added_blob
    return sec, vocab_count, len(merges), len(added)


def pad64(b: bytes) -> bytes:
    rem = len(b) & 63
    return b if rem == 0 else b + b"\x00" * (64 - rem)


def pack_header(cfg: dict, flags: int, global_mask: int, bookend_mask: int, n_sec: int, digest: bytes) -> bytes:
    l2i = cfg["label2id"]
    label_packed = (l2i["entailment"] & 0xFF) | ((l2i["neutral"] & 0xFF) << 8) | ((l2i["contradiction"] & 0xFF) << 16)
    eps_bits = struct.unpack("<I", struct.pack("<f", cfg["rms_norm_eps"]))[0]
    lt_bits = struct.unpack("<I", struct.pack("<f", 10000.0))[0]
    gt_bits = struct.unpack("<I", struct.pack("<f", 2560000.0))[0]
    hdr = struct.pack(
        "<8sIIIIIIIIIIIIIIIQIIIII32s",
        b"UBRT01\x00\x00",               # 0..8
        1,                              # 8..12   version
        flags,                          # 12..16  flags
        cfg["vocab_size"],              # 16..20
        cfg["hidden_size"],             # 20..24
        cfg["intermediate_size"],       # 24..28
        cfg["num_hidden_layers"],       # 28..32
        cfg["num_attention_heads"],     # 32..36
        cfg["head_dim"],                # 36..40
        cfg["max_position_embeddings"], # 40..44
        128,                            # 44..48  sliding_window radius (|q-k| <= 128)
        0,                              # 48..52  cls_id (<|endoftext|>)
        15,                             # 52..56  sep_id (<|sep|>)
        0,                              # 56..60  pad_id (<|endoftext|>)
        label_packed,                   # 60..64  ent | (neu<<8) | (con<<16)
        global_mask,                    # 64..68
        DEFAULT_ROTATION_SEED,          # 68..76  u64
        bookend_mask,                   # 76..80
        eps_bits,                       # 80..84
        lt_bits,                        # 84..88
        gt_bits,                        # 88..92
        n_sec,                          # 92..96
        digest,                         # 96..128
    )
    assert len(hdr) == 128, f"header len={len(hdr)}"
    return hdr


def build_ubrt01_file(
    out_path: pathlib.Path,
    cfg: dict,
    sections: List[Tuple[bytes, bytes, int, int]],
    global_mask: int,
    bookend_mask: int,
    b3sum_bin: str = "",
) -> Tuple[int, str, int]:
    flags = FLAG_VOCAB_Q8 | (FLAG_BOOKEND_Q8 if bookend_mask != 0 else 0)
    toc_raw_sz = len(sections) * UBRT_TOC_ENTRY_SIZE
    data_start = UBRT_HEADER_SIZE + ((toc_raw_sz + 63) & ~63)
    cur = data_start
    toc_buf = bytearray()
    payload = bytearray()
    vram_bytes = 0
    for tag, raw, m0, m1 in sections:
        padded = pad64(raw)
        toc_buf.extend(struct.pack("<8sQQII", tag, cur, len(raw), m0, m1))
        payload.extend(padded)
        cur += len(padded)
        if tag not in (b"TOK\x00\x00\x00\x00\x00", b"VOCAB_Q8"):
            vram_bytes += len(raw)
    while len(toc_buf) < data_start - UBRT_HEADER_SIZE:
        toc_buf.append(0)

    hdr0 = pack_header(cfg, flags, global_mask, bookend_mask, len(sections), b"\x00" * 32)
    blob = bytearray(hdr0)
    blob.extend(toc_buf)
    blob.extend(payload)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    if b3sum_bin:
        import subprocess
        out_path.write_bytes(blob)
        res = subprocess.run([b3sum_bin, str(out_path)], capture_output=True, text=True, check=True)
        hex_d = res.stdout.strip()
        assert len(hex_d) == 64, f"bad b3sum output: {hex_d!r}"
        digest = bytes.fromhex(hex_d)
        with open(out_path, "r+b") as fh:
            fh.seek(96)
            fh.write(digest)
        return len(blob), hex_d, vram_bytes
    digest = blake3_sum_256(bytes(blob))
    blob[96:128] = digest
    out_path.write_bytes(blob)
    return len(blob), digest.hex(), vram_bytes


def eval_model_probs(
    pairs_ids: List[List[int]],
    sd: Dict[str, torch.Tensor],
    cfg: dict,
    rope_l, rope_g,
    device="cuda",
    emb_override=None,
) -> Tuple[np.ndarray, np.ndarray]:
    logits_list = []
    with torch.no_grad():
        for ids in pairs_ids:
            lg = ultrabert_forward(ids, sd, cfg, rope_l, rope_g, device=device, emb_override=emb_override)
            logits_list.append(lg.float().cpu().numpy())
    logits = np.stack(logits_list, axis=0)
    ex = np.exp(logits - logits.max(axis=1, keepdims=True))
    probs = ex / ex.sum(axis=1, keepdims=True)
    return logits, probs


def compare_vs_fp32(p_ref: np.ndarray, p_cand: np.ndarray, buckets: List[str]) -> dict:
    ref_lbl = p_ref.argmax(axis=1)
    cand_lbl = p_cand.argmax(axis=1)
    agree = (ref_lbl == cand_lbl)
    pr = np.clip(p_ref, 1e-12, 1.0)
    pc = np.clip(p_cand, 1e-12, 1.0)
    kl = (pr * (np.log(pr) - np.log(pc))).sum(axis=1)
    max_dp = np.abs(p_ref - p_cand).max(axis=1)
    by_bucket = {}
    for bname in sorted(set(buckets)):
        m = np.array([b == bname for b in buckets])
        by_bucket[bname] = {
            "count": int(m.sum()),
            "agreement_pct": round(float(agree[m].mean() * 100.0), 4),
            "mean_kl": round(float(kl[m].mean()), 6),
            "p99_kl": round(float(np.percentile(kl[m], 99)), 6),
            "max_prob_delta": round(float(max_dp[m].max()), 6),
        }
    return {
        "count": int(len(buckets)),
        "agreement_count": int(agree.sum()),
        "agreement_pct": round(float(agree.mean() * 100.0), 4),
        "mean_kl": round(float(kl.mean()), 6),
        "p99_kl": round(float(np.percentile(kl, 99)), 6),
        "max_prob_delta": round(float(max_dp.max()), 6),
        "by_bucket": by_bucket,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out-dir", default=str(DEFAULT_OUT))
    ap.add_argument("--b3sum", default="")
    args = ap.parse_args()
    out_dir = pathlib.Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    self_test_blake3()

    t0 = time.perf_counter()
    cfg = json.loads((MODEL_DIR / "config.json").read_text(encoding="utf-8"))
    tok = Tokenizer.from_file(str(MODEL_DIR / "tokenizer.json"))
    device = "cuda" if torch.cuda.is_available() else "cpu"
    print(f"Using device={device}, model={MODEL_DIR}")

    sd_cpu = load_file(str(MODEL_DIR / "model.safetensors"), device="cpu")
    sd = {k: v.to(device=device, dtype=torch.float32) for k, v in sd_cpu.items()}
    nh = cfg["num_attention_heads"]
    hd = cfg["head_dim"]
    H = cfg["hidden_size"]
    F_dim = cfg["intermediate_size"]
    L = cfg["num_hidden_layers"]
    max_pos = cfg["max_position_embeddings"]
    assert H == 768 and F_dim == 1024 and L == 24 and nh == 6 and hd == 128 and max_pos == 2048

    global_mask = 0
    for li, w in enumerate(cfg["attention_windows"]):
        if w is None:
            global_mask |= (1 << li)
    assert global_mask == 0x00924924, f"unexpected global_mask={hex(global_mask)}"

    rope_l = build_rope_tables(max_pos, hd, 10000.0, device=device)
    rope_g = build_rope_tables(max_pos, hd, 2560000.0, device=device)

    signs_768 = splitmix64_signs(H)
    signs_1024 = splitmix64_signs(F_dim)
    signs_768_t = torch.from_numpy(signs_768).to(device=device, dtype=torch.float64)
    signs_1024_t = torch.from_numpy(signs_1024).to(device=device, dtype=torch.float64)
    H256_f64 = hadamard_matrix_256(device=device, dtype=torch.float64)
    cents_f64, bounds_f64 = gaussian_lloyd_max_4bit()

    # 1. Calibration Gram collection (288 strictly disjoint pairs)
    cal_pairs = build_calibration_pairs()
    eval_items = build_eval_pairs()
    probes = load_qs25_28_probes()
    cal_ids = [tok.encode(p, h, add_special_tokens=True).ids[:max_pos] for p, h in cal_pairs]
    eval_ids = [tok.encode(p, h, add_special_tokens=True).ids[:max_pos] for p, h, _ in eval_items]
    eval_buckets = [b for _, _, b in eval_items]
    probe_ids = [tok.encode(p, h, add_special_tokens=True).ids[:max_pos] for _, p, h, _ in probes]

    # Assert strict disjointness between calibration & eval strings
    cal_set = set((p, h) for p, h in cal_pairs)
    eval_set = set((p, h) for p, h, _ in eval_items)
    assert len(cal_set & eval_set) == 0, "calibration/eval leakage!"

    print(f"Collecting rotated activation Gram matrices on {len(cal_ids)} cal pairs (max_len={max(len(x) for x in cal_ids)})...")
    t_cal = time.perf_counter()
    gram_accum = {}
    anis_samples = []
    with torch.no_grad():
        for idx, ids in enumerate(cal_ids):
            al = [] if idx < 16 else None
            _ = ultrabert_forward(
                ids, sd, cfg, rope_l, rope_g, device=device,
                gram_accum=gram_accum, signs_768_t=signs_768_t, signs_1024_t=signs_1024_t,
                H256_f64=H256_f64, layer_anis_out=al,
            )
            if al:
                anis_samples.append(dict(al))
    anis_before_mean = float(np.mean([x["before"] for x in anis_samples]))
    anis_after_mean = float(np.mean([x["after"] for x in anis_samples]))
    anis_before_max = float(np.max([x["before"] for x in anis_samples]))
    anis_after_max = float(np.max([x["after"] for x in anis_samples]))
    print(f"Calibration done in {time.perf_counter() - t_cal:.2f}s | L0 anisotropy mean {anis_before_mean:.2f} -> {anis_after_mean:.2f} (max {anis_before_max:.2f} -> {anis_after_max:.2f})")

    # 2. Quantize off-VRAM VOCAB_Q8
    vocab_f32 = sd_cpu["ultrabert.embed_tokens.weight"].numpy().astype(np.float32)
    vocab_q8_bytes, vocab_hat_np = quantize_vocab_q8_row(vocab_f32)
    vocab_hat_t = torch.from_numpy(vocab_hat_np).to(device=device, dtype=torch.float32)

    # 3. Quantize all 24 layers into BOTH C6B_Q4_ACT_BLK and (for L0, L23) Q8_0 rotated!
    print("Quantizing 24 layers with 5% ridge-damped C6B_Q4_ACT_BLK + L0/L23 Q8_0 bookends...")
    t_q = time.perf_counter()
    sd_arm_a = {k: v.clone() for k, v in sd.items()}
    sd_arm_b = {k: v.clone() for k, v in sd.items()}
    # Match exact FP16 norms & classifier head in fake-quant eval too!
    for li in range(L):
        for suf in ("input_layernorm.weight", "post_attention_layernorm.weight"):
            k = f"ultrabert.layers.{li}.{suf}"
            w16 = sd[k].to(torch.float16).to(torch.float32)
            sd_arm_a[k] = w16; sd_arm_b[k] = w16
    fn16 = sd["ultrabert.norm.weight"].to(torch.float16).to(torch.float32)
    cw16 = sd["classifier.weight"].to(torch.float16).to(torch.float32)
    cb16 = sd["classifier.bias"].to(torch.float16).to(torch.float32)
    for d_ in (sd_arm_a, sd_arm_b):
        d_["ultrabert.norm.weight"] = fn16
        d_["classifier.weight"] = cw16
        d_["classifier.bias"] = cb16

    q4_slabs = []
    q8_slabs = {}
    for li in range(L):
        p = f"ultrabert.layers.{li}"
        qkv = torch.cat([
            sd[f"{p}.self_attn.q_proj.weight"],
            sd[f"{p}.self_attn.k_proj.weight"],
            sd[f"{p}.self_attn.v_proj.weight"],
        ], dim=0)
        o_w = sd[f"{p}.self_attn.o_proj.weight"]
        gu = torch.cat([
            sd[f"{p}.mlp.gate_proj.weight"],
            sd[f"{p}.mlp.up_proj.weight"],
        ], dim=0)
        dn = sd[f"{p}.mlp.down_proj.weight"]

        layer_q4 = []
        layer_q8 = []
        for si, (sname, w_mat, gkey, sgn_np, sgn_t, split_dims) in enumerate([
            ("QKV", qkv, "attn_in", signs_768, signs_768_t, (H, H, H)),
            ("O", o_w, "attn_out", signs_768, signs_768_t, (H,)),
            ("Gate_Up", gu, "mlp_in", signs_768, signs_768_t, (F_dim, F_dim)),
            ("Down", dn, "mlp_act", signs_1024, signs_1024_t, (H,)),
        ]):
            ng = w_mat.shape[1] // ROT_BLK
            Gs = [gram_accum[(li, gkey, g)] for g in range(ng)]
            pk, sc, w_hat_rot = quantize_c6b_q4_act_blk(
                w_mat, sgn_np, H256_f64, Gs, cents_f64, bounds_f64, opt_iters=8, device=device
            )
            layer_q4.append(pk.tobytes() + sc.tobytes())
            # Inverse transform w_hat_rot -> original basis for exact fake-quant forward!
            # R^T y = D * (H_256 * y)
            wb = w_hat_rot.reshape(w_mat.shape[0], ng, ROT_BLK).to(torch.float64)
            w_unrot = ((wb @ H256_f64).reshape(w_mat.shape) * sgn_t).to(torch.float32)

            def assign(target_sd, mat):
                if si == 0:
                    target_sd[f"{p}.self_attn.q_proj.weight"] = mat[:H]
                    target_sd[f"{p}.self_attn.k_proj.weight"] = mat[H:2*H]
                    target_sd[f"{p}.self_attn.v_proj.weight"] = mat[2*H:3*H]
                elif si == 1:
                    target_sd[f"{p}.self_attn.o_proj.weight"] = mat
                elif si == 2:
                    target_sd[f"{p}.mlp.gate_proj.weight"] = mat[:F_dim]
                    target_sd[f"{p}.mlp.up_proj.weight"] = mat[F_dim:2*F_dim]
                else:
                    target_sd[f"{p}.mlp.down_proj.weight"] = mat

            assign(sd_arm_a, w_unrot)
            if li in (0, L - 1):
                w_rot_np = fwht_block_256_torch(w_mat.to(torch.float64), sgn_t, H256_f64).to(torch.float32).cpu().numpy()
                qb8, w_hat8_rot_np = quantize_q8_0_rows(w_rot_np)
                layer_q8.append(qb8)
                wb8 = torch.from_numpy(w_hat8_rot_np).to(device=device, dtype=torch.float64).reshape(w_mat.shape[0], ng, ROT_BLK)
                w_unrot8 = ((wb8 @ H256_f64).reshape(w_mat.shape) * sgn_t).to(torch.float32)
                assign(sd_arm_b, w_unrot8)
            else:
                assign(sd_arm_b, w_unrot)

        q4_slabs.append(b"".join(layer_q4))
        if li in (0, L - 1):
            q8_slabs[li] = b"".join(layer_q8)
        print(f"  [L{li:02d}/{L}] quantized in {time.perf_counter() - t_q:.1f}s elapsed")
    print(f"Quantization finished in {time.perf_counter() - t_q:.2f}s")

    # 4. Run FP32 vs Arm A vs Arm B fidelity audit (200 disjoint pairs + 4 QS25-QS28 probes)
    print("Evaluating FP32 vs Arm A (all-24 Q4) vs Arm B (L0/L23 Q8 bookends)...")
    lg_fp32, p_fp32 = eval_model_probs(eval_ids, sd, cfg, rope_l, rope_g, device=device)
    lg_a, p_a = eval_model_probs(eval_ids, sd_arm_a, cfg, rope_l, rope_g, device=device, emb_override=vocab_hat_t)
    lg_b, p_b = eval_model_probs(eval_ids, sd_arm_b, cfg, rope_l, rope_g, device=device, emb_override=vocab_hat_t)

    res_a = compare_vs_fp32(p_fp32, p_a, eval_buckets)
    res_b = compare_vs_fp32(p_fp32, p_b, eval_buckets)
    print("Arm A (All-24 Q4):", json.dumps({k: v for k, v in res_a.items() if k != "by_bucket"}))
    print("Arm B (L0/L23 Q8):", json.dumps({k: v for k, v in res_b.items() if k != "by_bucket"}))

    # QS25-QS28 probes
    pr_fp32_lg, pr_fp32 = eval_model_probs(probe_ids, sd, cfg, rope_l, rope_g, device=device)
    pr_a_lg, pr_a = eval_model_probs(probe_ids, sd_arm_a, cfg, rope_l, rope_g, device=device, emb_override=vocab_hat_t)
    pr_b_lg, pr_b = eval_model_probs(probe_ids, sd_arm_b, cfg, rope_l, rope_g, device=device, emb_override=vocab_hat_t)
    id2l = {int(k): v for k, v in cfg["id2label"].items()}
    qs_results = []
    for i, (qid, span_txt, q_txt, sim) in enumerate(probes):
        qs_results.append({
            "id": qid,
            "jina_top1_cosine": round(sim, 4),
            "query": q_txt,
            "top1_span_excerpt": span_txt[:220],
            "fp32_probs": {id2l[j]: round(float(pr_fp32[i, j]), 6) for j in range(3)},
            "fp32_label": id2l[int(pr_fp32[i].argmax())],
            "arm_a_probs": {id2l[j]: round(float(pr_a[i, j]), 6) for j in range(3)},
            "arm_a_label": id2l[int(pr_a[i].argmax())],
            "arm_b_probs": {id2l[j]: round(float(pr_b[i, j]), 6) for j in range(3)},
            "arm_b_label": id2l[int(pr_b[i].argmax())],
        })
        print(f"  {qid} (sim={sim:.4f}): fp32={qs_results[-1]['fp32_label']} {qs_results[-1]['fp32_probs']} | A={qs_results[-1]['arm_a_label']} | B={qs_results[-1]['arm_b_label']}")

    # Selection rule from spec: Arm A if agreement >= 98.5% && mean_kl <= 0.010; else Arm B
    selected = "arm_a" if (res_a["agreement_pct"] >= 98.5 and res_a["mean_kl"] <= 0.010) else "arm_b"
    print(f"SELECTED PRIMARY ARM: {selected}")

    # 5. Assemble & stamp BOTH UBRT01 crystals
    tok_bytes, vc, mc, ac = pack_tok_section(MODEL_DIR / "tokenizer.json")
    rope_bytes = (
        rope_l[0].cpu().numpy().astype(np.float16).view(np.uint16).tobytes()
        + rope_l[1].cpu().numpy().astype(np.float16).view(np.uint16).tobytes()
        + rope_g[0].cpu().numpy().astype(np.float16).view(np.uint16).tobytes()
        + rope_g[1].cpu().numpy().astype(np.float16).view(np.uint16).tobytes()
    )
    norm_chunks = []
    for li in range(L):
        for suf in ("input_layernorm.weight", "post_attention_layernorm.weight"):
            norm_chunks.append(sd_cpu[f"ultrabert.layers.{li}.{suf}"].numpy().astype(np.float16).view(np.uint16).tobytes())
    norm_chunks.append(sd_cpu["ultrabert.norm.weight"].numpy().astype(np.float16).view(np.uint16).tobytes())
    norms_bytes = b"".join(norm_chunks)

    cb_f32 = cents_f64.astype(np.float32)
    cb_f16 = cb_f32.astype(np.float16).view(np.uint16)
    codebk_bytes = cb_f32.tobytes() + cb_f16.tobytes()
    signs_bytes = signs_768.tobytes() + signs_1024.tobytes()
    head_bytes = (
        sd_cpu["classifier.weight"].numpy().astype(np.float16).view(np.uint16).tobytes()
        + sd_cpu["classifier.bias"].numpy().astype(np.float16).view(np.uint16).tobytes()
        + b"\x00\x00"  # pad to 4B align
    )

    common_secs = [
        (b"TOK\x00\x00\x00\x00\x00", tok_bytes, vc, mc),
        (b"VOCAB_Q8", vocab_q8_bytes, cfg["vocab_size"], H),
        (b"ROPE_CS\x00", rope_bytes, max_pos, hd // 2),
        (b"NORMS\x00\x00\x00", norms_bytes, L, H),
        (b"CODEBK\x00\x00", codebk_bytes, 16, 0),
        (b"SIGNS\x00\x00\x00", signs_bytes, H, F_dim),
    ]
    trunk_a = b"".join(q4_slabs)
    trunk_b = b"".join(q8_slabs[li] if li in q8_slabs else q4_slabs[li] for li in range(L))
    bookend_mask_b = (1 << 0) | (1 << (L - 1))

    path_a = out_dir / "ultrabert-nli-allq4.ubrt01"
    path_b = out_dir / "ultrabert-nli-bookendq8.ubrt01"
    sz_a, b3_a, vram_a = build_ubrt01_file(path_a, cfg, common_secs + [(b"TRUNK\x00\x00\x00", trunk_a, L, 0), (b"NLI_HEAD", head_bytes, 3, H)], global_mask, 0, b3sum_bin=args.b3sum)
    sz_b, b3_b, vram_b = build_ubrt01_file(path_b, cfg, common_secs + [(b"TRUNK\x00\x00\x00", trunk_b, L, bookend_mask_b), (b"NLI_HEAD", head_bytes, 3, H)], global_mask, bookend_mask_b, b3sum_bin=args.b3sum)
    print(f"Wrote Arm A: {sz_a / 1048576:.2f} MiB (VRAM weights {vram_a / 1048576:.2f} MiB) blake3={b3_a}")
    print(f"Wrote Arm B: {sz_b / 1048576:.2f} MiB (VRAM weights {vram_b / 1048576:.2f} MiB) blake3={b3_b}")

    # 6. Export 24 golden eval fixtures (8 balanced + 8 adv + 8 long) + 4 QS25-28 probes = 28 fixtures!
    pick_bal = [0, 1, 2, 6, 10, 14, 18, 22]          # mix of ent/con/neu
    pick_adv = [120 + k for k in [0, 1, 4, 6, 10, 14, 24, 34]]
    pick_lng = [160 + k for k in [0, 1, 4, 5, 12, 13, 24, 39]]
    picks = pick_bal + pick_adv + pick_lng
    assert len(picks) == 24

    gbuf = bytearray()
    gbuf.extend(struct.pack("<8sII", b"BNLIGLD1", 24, 4))
    for idx in picks:
        prem, hyp, _ = eval_items[idx]
        pb, hb = prem.encode("utf-8"), hyp.encode("utf-8")
        ids = eval_ids[idx]
        gbuf.extend(struct.pack("<III", len(pb), len(hb), len(ids)))
        gbuf.extend(pb); gbuf.extend(hb)
        gbuf.extend(np.array(ids, dtype=np.int32).tobytes())
        gbuf.extend(lg_fp32[idx].astype(np.float32).tobytes())
        gbuf.extend(lg_a[idx].astype(np.float32).tobytes())
        gbuf.extend(lg_b[idx].astype(np.float32).tobytes())
    for i, (qid, span_txt, q_txt, sim) in enumerate(probes):
        qb, pb, hb = qid.encode("utf-8"), span_txt.encode("utf-8"), q_txt.encode("utf-8")
        ids = probe_ids[i]
        gbuf.extend(struct.pack("<IIIIf", len(qb), len(pb), len(hb), len(ids), sim))
        gbuf.extend(qb); gbuf.extend(pb); gbuf.extend(hb)
        gbuf.extend(np.array(ids, dtype=np.int32).tobytes())
        gbuf.extend(pr_fp32_lg[i].astype(np.float32).tobytes())
        gbuf.extend(pr_a_lg[i].astype(np.float32).tobytes())
        gbuf.extend(pr_b_lg[i].astype(np.float32).tobytes())
    gold_path = out_dir / "golden_fp32_eval.bin"
    gold_path.write_bytes(gbuf)

    # Label distribution check on FP32
    dist = {id2l[j]: int((p_fp32.argmax(axis=1) == j).sum()) for j in range(3)}

    audit = {
        "schema": "bionic-nli.fidelity-audit.v1",
        "campaign": "ginger-kitsune-odin-lab-v01",
        "attempt": "bionic-nli-a001",
        "model_repo": "tasksource/UltraBERT-150M-nli",
        "architecture": {
            "vocab_size": cfg["vocab_size"],
            "hidden_size": H,
            "intermediate_size": F_dim,
            "num_layers": L,
            "num_heads": nh,
            "head_dim": hd,
            "max_position_embeddings": max_pos,
            "sliding_window_inclusive_radius": 128,
            "global_layer_mask": hex(global_mask),
            "global_layers": [i for i in range(L) if (global_mask >> i) & 1],
            "local_rope_theta": 10000.0,
            "global_rope_theta": 2560000.0,
            "rms_norm_eps": cfg["rms_norm_eps"],
            "label2id": cfg["label2id"],
            "pooling": "token_0_cls_linear",
            "classifier_shape": [3, 768],
            "tokenizer": {"type": "ByteLevel_BPE", "vocab": vc, "merges": mc, "added": ac, "ignore_merges": False, "cls_id": 0, "sep_id": 15, "pad_id": 0},
        },
        "calibration": {
            "pairs": len(cal_pairs),
            "max_seq_len": max(len(x) for x in cal_ids),
            "ridge_damping": 0.05,
            "opt_iters": 8,
            "l0_anisotropy_before_mean": round(anis_before_mean, 4),
            "l0_anisotropy_after_mean": round(anis_after_mean, 4),
            "l0_anisotropy_before_max": round(anis_before_max, 4),
            "l0_anisotropy_after_max": round(anis_after_max, 4),
        },
        "eval_fp32_label_distribution": dist,
        "eval_max_seq_len": max(len(x) for x in eval_ids),
        "arm_a_allq4": {
            "path": str(path_a),
            "bytes": sz_a,
            "mib": round(sz_a / 1048576.0, 3),
            "vram_weights_bytes": vram_a,
            "vram_weights_mib": round(vram_a / 1048576.0, 3),
            "blake3": b3_a,
            "sha256": hashlib.sha256(path_a.read_bytes()).hexdigest(),
            "fidelity": res_a,
        },
        "arm_b_bookendq8": {
            "path": str(path_b),
            "bytes": sz_b,
            "mib": round(sz_b / 1048576.0, 3),
            "vram_weights_bytes": vram_b,
            "vram_weights_mib": round(vram_b / 1048576.0, 3),
            "bookend_q8_mask": hex(bookend_mask_b),
            "blake3": b3_b,
            "sha256": hashlib.sha256(path_b.read_bytes()).hexdigest(),
            "fidelity": res_b,
        },
        "selected_primary_arm": selected,
        "selection_rule": "arm_a if agreement_pct >= 98.5 and mean_kl <= 0.010 else arm_b",
        "qs25_qs28_probes": qs_results,
        "golden_fixtures": {
            "path": str(gold_path),
            "bytes": gold_path.stat().st_size,
            "sha256": hashlib.sha256(gold_path.read_bytes()).hexdigest(),
            "eval_count": 24,
            "probe_count": 4,
        },
        "compile_wall_s": round(time.perf_counter() - t0, 2),
    }
    audit_path = out_dir / "FIDELITY-AUDIT-A001.json"
    audit_path.write_text(json.dumps(audit, indent=2) + "\n", encoding="utf-8")
    print(f"WROTE {audit_path} ({audit_path.stat().st_size} B) in {audit['compile_wall_s']}s")


if __name__ == "__main__":
    main()
