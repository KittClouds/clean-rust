import argparse
import ctypes
import json
import math
import os
import struct
import time
import numpy as np
import torch
from safetensors.torch import load_file


MODEL_SOURCE = r"D:\phoenix-models\gliner2.5-small-v1-source\model.safetensors"
TOKENIZER_JSON = r"D:\phoenix-models\gliner2.5-small-v1-onnx-fast\tokenizer.json"
TORCH_NVRTC_DLL = os.path.join(os.path.dirname(torch.__file__), "lib", "nvrtc64_120_0.dll")
FALLBACK_NVRTC_DLL = r"D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\ort130-gpu-python\nvidia\cu13\bin\x86_64\nvrtc64_130_0.dll"
NVRTC_DLL = TORCH_NVRTC_DLL if os.path.exists(TORCH_NVRTC_DLL) else FALLBACK_NVRTC_DLL

DEFAULT_OUT_DIR = r"C:\crystallis-ner-target"
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
SRC_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, "..", "src"))

FLAG_ENC_Q4 = 1 << 0
FLAG_VOCAB_Q8 = 1 << 1
FLAG_ENC_Q8 = 1 << 2


# ── Pure-Python BLAKE3 (matches official spec / pharos_substrate.blake3_hash) ───────────
_B3_IV = (
    0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
    0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19,
)
_B3_PERM = (2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8)
_B3_CHUNK_START = 1 << 0
_B3_CHUNK_END = 1 << 1
_B3_PARENT = 1 << 2
_B3_ROOT = 1 << 3


def _rotr32(x: int, n: int) -> int:
    return ((x >> n) | (x << (32 - n))) & 0xFFFFFFFF


def _b3_g(s: list[int], a: int, b: int, c: int, d: int, mx: int, my: int) -> None:
    s[a] = (s[a] + s[b] + mx) & 0xFFFFFFFF
    s[d] = _rotr32(s[d] ^ s[a], 16)
    s[c] = (s[c] + s[d]) & 0xFFFFFFFF
    s[b] = _rotr32(s[b] ^ s[c], 12)
    s[a] = (s[a] + s[b] + my) & 0xFFFFFFFF
    s[d] = _rotr32(s[d] ^ s[a], 8)
    s[c] = (s[c] + s[d]) & 0xFFFFFFFF
    s[b] = _rotr32(s[b] ^ s[c], 7)


def _b3_compress(cv: tuple[int, ...], block_words: list[int], counter: int, block_len: int, flags: int) -> list[int]:
    m = list(block_words)
    s = [
        cv[0], cv[1], cv[2], cv[3],
        cv[4], cv[5], cv[6], cv[7],
        _B3_IV[0], _B3_IV[1], _B3_IV[2], _B3_IV[3],
        counter & 0xFFFFFFFF, (counter >> 32) & 0xFFFFFFFF, block_len, flags,
    ]
    for r in range(7):
        _b3_g(s, 0, 4, 8, 12, m[0], m[1])
        _b3_g(s, 1, 5, 9, 13, m[2], m[3])
        _b3_g(s, 2, 6, 10, 14, m[4], m[5])
        _b3_g(s, 3, 7, 11, 15, m[6], m[7])
        _b3_g(s, 0, 5, 10, 15, m[8], m[9])
        _b3_g(s, 1, 6, 11, 12, m[10], m[11])
        _b3_g(s, 2, 7, 8, 13, m[12], m[13])
        _b3_g(s, 3, 4, 9, 14, m[14], m[15])
        if r < 6:
            m = [m[i] for i in _B3_PERM]
    for i in range(8):
        s[i] ^= s[i + 8]
        s[i + 8] ^= cv[i]
    return s


def blake3_hash(data: bytes) -> bytes:
    mv = memoryview(data)
    total = len(data)
    if total == 0:
        out = _b3_compress(_B3_IV, [0] * 16, 0, 0, _B3_CHUNK_START | _B3_CHUNK_END | _B3_ROOT)
        return struct.pack("<8I", *out[:8])

    cv_stack: list[tuple[int, ...]] = []
    num_chunks = (total + 1023) // 1024
    for chunk_idx in range(num_chunks):
        c_start = chunk_idx * 1024
        c_end = min(total, c_start + 1024)
        chunk = mv[c_start:c_end]
        cv = _B3_IV
        pos = 0
        c_len = len(chunk)
        # chunks are <= 1024 bytes -> 1..16 blocks of 64 bytes
        n_blocks = max(1, (c_len + 63) // 64)
        for bi in range(n_blocks):
            b_start = bi * 64
            b_end = min(c_len, b_start + 64)
            blk = bytes(chunk[b_start:b_end])
            blen = len(blk)
            if blen < 64:
                blk = blk + b"\x00" * (64 - blen)
            words = list(struct.unpack("<16I", blk))
            flags = 0
            if bi == 0:
                flags |= _B3_CHUNK_START
            if bi == n_blocks - 1:
                flags |= _B3_CHUNK_END
            is_last_chunk = (chunk_idx == num_chunks - 1) and (num_chunks == 1)
            if is_last_chunk:
                flags |= _B3_ROOT
            out = _b3_compress(cv, words, chunk_idx, blen, flags)
            if bi == n_blocks - 1 and num_chunks == 1:
                return struct.pack("<8I", *out[:8])
            cv = tuple(out[:8])

        # Push cv and merge complete subtrees
        total_chunks = chunk_idx + 1
        while (total_chunks & 1) == 0 and len(cv_stack) > 0:
            left = cv_stack.pop()
            parent_words = list(left) + list(cv)
            is_final_root = (chunk_idx == num_chunks - 1) and (len(cv_stack) == 0)
            p_flags = _B3_PARENT | (_B3_ROOT if is_final_root else 0)
            out = _b3_compress(_B3_IV, parent_words, 0, 64, p_flags)
            if is_final_root:
                return struct.pack("<8I", *out[:8])
            cv = tuple(out[:8])
            total_chunks >>= 1
        cv_stack.append(cv)

    # Drain remaining stack at final chunk if not power-of-2
    cv = cv_stack.pop()
    while cv_stack:
        left = cv_stack.pop()
        parent_words = list(left) + list(cv)
        p_flags = _B3_PARENT | (_B3_ROOT if not cv_stack else 0)
        out = _b3_compress(_B3_IV, parent_words, 0, 64, p_flags)
        if not cv_stack:
            return struct.pack("<8I", *out[:8])
        cv = tuple(out[:8])
    return struct.pack("<8I", *cv[:8])


# ── Gaussian Lloyd-Max 4-bit Codebook & Fast Walsh-Hadamard ──────────────────────────────
def gaussian_lloyd_max_16() -> np.ndarray:
    """Compute exact 16-level Lloyd-Max centroids for N(0, 1)."""
    grid = np.linspace(-5.5, 5.5, 40001, dtype=np.float64)
    pdf = np.exp(-0.5 * grid * grid) / math.sqrt(2.0 * math.pi)
    c = np.linspace(-2.7, 2.7, 16, dtype=np.float64)
    for _ in range(120):
        mids = 0.5 * (c[:-1] + c[1:])
        bounds = np.concatenate(([-100.0], mids, [100.0]))
        new_c = np.zeros_like(c)
        for i in range(16):
            mask = (grid >= bounds[i]) & (grid < bounds[i + 1])
            w = pdf[mask]
            new_c[i] = float((grid[mask] * w).sum() / max(1e-18, w.sum()))
        c = new_c
    # Enforce exact symmetry around 0
    c = 0.5 * (c - c[::-1])
    return c.astype(np.float32)


def fwht_128_matrix() -> np.ndarray:
    """Orthonormal 128x128 Sylvester Hadamard matrix (H @ H^T = I)."""
    h = np.array([[1.0]], dtype=np.float64)
    for _ in range(7):
        h = np.block([[h, h], [h, -h]])
    return (h / math.sqrt(128.0)).astype(np.float32)


def quantize_linear_q4(w: np.ndarray, codebook: np.ndarray, h128: np.ndarray, seed: int):
    """Quantize [Out, In] fp32 weight with Signed Block Hadamard (128) + 4-bit Lloyd-Max.
    Returns (packed_u8[Out, In//2], scales_f32[Out, In//128], sign_bits_u32[In//32]).
    """
    out_dim, in_dim = w.shape
    assert in_dim % 128 == 0
    rng = np.random.default_rng(seed)
    signs_b = rng.integers(0, 2, size=in_dim, dtype=np.uint8)  # 0 => +1, 1 => -1
    signs_f = np.where(signs_b == 0, 1.0, -1.0).astype(np.float32)
    # Pack sign bits little-endian u32
    sign_u32 = np.zeros(in_dim // 32, dtype=np.uint32)
    for i in range(in_dim):
        if signs_b[i]:
            sign_u32[i // 32] |= np.uint32(1 << (i & 31))

    # Apply D on input axis, then H_128 per 128-wide block: W_rot = (W * signs_f) @ H_128^T
    ng = in_dim // 128
    w_d = (w.astype(np.float32) * signs_f[None, :]).reshape(out_dim, ng, 128)
    w_rot = np.einsum("ogi,ji->ogj", w_d, h128, optimize=True)  # [Out, ng, 128]

    # Per-group RMS scale
    rms = np.sqrt(np.mean(w_rot * w_rot, axis=-1, keepdims=True) + 1e-12).astype(np.float32)
    normed = w_rot / rms  # ~ N(0, 1)

    # Nearest centroid via midpoints (0..15)
    mids = 0.5 * (codebook[:-1] + codebook[1:])  # 15 thresholds
    idx = np.searchsorted(mids, normed).astype(np.uint8)  # [Out, ng, 128], values 0..15

    # 1 step MSE optimal scale refinement: scale* = dot(w_rot, c[idx]) / dot(c[idx], c[idx])
    q_unit = codebook[idx]
    num = np.sum(w_rot * q_unit, axis=-1, keepdims=True)
    den = np.sum(q_unit * q_unit, axis=-1, keepdims=True) + 1e-12
    scales = np.where(den > 1e-10, num / den, rms).squeeze(-1).astype(np.float32)  # [Out, ng]

    # Pack adjacent pairs: low nibble = even idx, high nibble = odd idx -> [Out, In // 2]
    idx_flat = idx.reshape(out_dim, in_dim)
    packed = (idx_flat[:, 0::2] | (idx_flat[:, 1::2] << 4)).astype(np.uint8)
    return packed, scales, sign_u32


# ── TOKBIN01 Builder ─────────────────────────────────────────────────────────────────────
def quantize_linear_q8_g128(w: np.ndarray):
    """Quantize [Out, In] fp32 weight symmetric per-128 group -> (q8[Out, In], scales_f32[Out, In//128])."""
    out_dim, in_dim = w.shape
    assert in_dim % 128 == 0
    wg = w.astype(np.float32).reshape(out_dim, in_dim // 128, 128)
    m = np.max(np.abs(wg), axis=-1, keepdims=True)
    scales = np.where(m > 1e-12, m / 127.0, 1.0).astype(np.float32)
    q8 = np.clip(np.rint(wg / scales), -127, 127).astype(np.int8)
    return q8.reshape(out_dim, in_dim), scales.squeeze(-1)


def build_tokbin01(tok_path: str) -> bytes:
    tk = json.load(open(tok_path, "r", encoding="utf-8"))
    vocab = tk["model"]["vocab"]
    added = tk["added_tokens"]
    vocab_size = len(vocab)
    scores = np.array([float(x[1]) for x in vocab], dtype=np.float32)
    unk_score = float(scores.min()) - 10.0

    # Build UTF-8 byte trie: node = [children: dict[byte -> node_idx], token_id: int]
    nodes_ch: list[dict[int, int]] = [{}]
    nodes_tid: list[int] = [-1]

    for tid, (piece, _) in enumerate(vocab):
        if tid in (0, 1, 2, 3):
            continue
        b = piece.encode("utf-8")
        cur = 0
        for bv in b:
            ch = nodes_ch[cur]
            nxt = ch.get(bv)
            if nxt is None:
                nxt = len(nodes_ch)
                ch[bv] = nxt
                nodes_ch.append({})
                nodes_tid.append(-1)
            cur = nxt
        if nodes_tid[cur] < 0:
            nodes_tid[cur] = tid

    node_count = len(nodes_ch)
    edge_bytes = bytearray()
    edge_targets: list[int] = []
    # Flatten trie nodes (12B each): edge_start:u32, edge_count:u16, pad:u16, token_id:i32
    flat_nodes = bytearray()
    for ni in range(node_count):
        items = sorted(nodes_ch[ni].items())
        estart = len(edge_targets)
        ecount = len(items)
        for bv, tgt in items:
            edge_bytes.append(bv)
            edge_targets.append(tgt)
        flat_nodes += struct.pack("<IHHi", estart, ecount, 0, nodes_tid[ni])

    edge_count = len(edge_targets)
    # Align edge_bytes to 4B
    while len(edge_bytes) % 4 != 0:
        edge_bytes.append(0)
    flat_edges_tgt = struct.pack(f"<{edge_count}I", *edge_targets)

    # Added tokens: [u32 id, u16 len, 34B utf8] = 40B each
    added_buf = bytearray()
    for a in added:
        tb = a["content"].encode("utf-8")
        assert len(tb) <= 34
        added_buf += struct.pack("<IH", int(a["id"]), len(tb))
        added_buf += tb + b"\x00" * (34 - len(tb))

    hdr = struct.pack("<8sIIIIfI", b"TOKBIN01", vocab_size, len(added), node_count, edge_count, unk_score, 3)
    return hdr + scores.tobytes() + bytes(flat_nodes) + bytes(edge_bytes) + flat_edges_tgt + bytes(added_buf)


def pad64(b: bytes) -> bytes:
    rem = len(b) & 63
    return b if rem == 0 else b + b"\x00" * (64 - rem)


# ── Main GRBIN01 Packer ──────────────────────────────────────────────────────────────────
def pack_grbin01(mode: str, out_path: str, compute_blake3: bool = True):
    t0 = time.time()
    st = load_file(MODEL_SOURCE)

    enc_q4 = mode in ("q4_f16vocab", "q4_q8vocab")
    enc_q8 = (mode == "q8_q8v")
    vocab_q8 = mode in ("q4_q8vocab", "q8_q8v")
    flags = (FLAG_ENC_Q4 if enc_q4 else 0) | (FLAG_VOCAB_Q8 if vocab_q8 else 0) | (FLAG_ENC_Q8 if enc_q8 else 0)

    tok_bytes = pad64(build_tokbin01(TOKENIZER_JSON))

    # 1. Vocab
    w_emb = st["encoder.embeddings.word_embeddings.weight"].float().numpy()  # [128011, 384]
    if vocab_q8:
        max_abs = np.max(np.abs(w_emb), axis=1).astype(np.float32)
        v_scales = np.where(max_abs > 1e-12, max_abs / 127.0, 1.0).astype(np.float32)
        v_q8 = np.clip(np.rint(w_emb / v_scales[:, None]), -127, 127).astype(np.int8)
        vocab_bytes = pad64(pad64(v_scales.tobytes()) + v_q8.tobytes())
    else:
        vocab_bytes = pad64(w_emb.astype(np.float16).tobytes())

    # 2. Norms + pre-normed rel_embeddings (all FP32)
    norms_buf = bytearray()
    norms_buf += st["encoder.embeddings.LayerNorm.weight"].float().numpy().tobytes()
    norms_buf += st["encoder.embeddings.LayerNorm.bias"].float().numpy().tobytes()
    rel_ln_w = st["encoder.encoder.LayerNorm.weight"].float()
    rel_ln_b = st["encoder.encoder.LayerNorm.bias"].float()
    rel_raw = st["encoder.encoder.rel_embeddings.weight"].float()
    rel_normed = torch.nn.functional.layer_norm(rel_raw, (384,), rel_ln_w, rel_ln_b, eps=1e-7).numpy().astype(np.float32)
    norms_buf += rel_normed.tobytes()
    for l in range(12):
        p = f"encoder.encoder.layer.{l}"
        for k in ("attention.output.LayerNorm.weight", "attention.output.LayerNorm.bias", "output.LayerNorm.weight", "output.LayerNorm.bias"):
            norms_buf += st[f"{p}.{k}"].float().numpy().tobytes()
    norms_bytes = pad64(bytes(norms_buf))

    # 3. Encoder Biases (FP32)
    biases_buf = bytearray()
    for l in range(12):
        p = f"encoder.encoder.layer.{l}"
        for k in (
            "attention.self.query_proj.bias",
            "attention.self.key_proj.bias",
            "attention.self.value_proj.bias",
            "attention.output.dense.bias",
            "intermediate.dense.bias",
            "output.dense.bias",
        ):
            biases_buf += st[f"{p}.{k}"].float().numpy().tobytes()
    biases_bytes = pad64(bytes(biases_buf))

    # 4. Encoder Weights
    weights_buf = bytearray()
    codebook = gaussian_lloyd_max_16()
    h128 = fwht_128_matrix()
    q4_signs_buf = bytearray()
    codebook_bytes = pad64(codebook.tobytes()) if enc_q4 else b""

    mat_keys = (
        "attention.self.query_proj.weight",
        "attention.self.key_proj.weight",
        "attention.self.value_proj.weight",
        "attention.output.dense.weight",
        "intermediate.dense.weight",
        "output.dense.weight",
    )
    for l in range(12):
        p = f"encoder.encoder.layer.{l}"
        for mi, k in enumerate(mat_keys):
            w_t = st[f"{p}.{k}"]
            if enc_q4:
                # NOTE: Quantize from the exact fp16->fp32 trunk weights so baseline loss aligns cleanly
                w_np = w_t.half().float().numpy()
                packed, scales, sign_u32 = quantize_linear_q4(w_np, codebook, h128, seed=0xC6B00000 + l * 16 + mi)
                weights_buf += scales.tobytes()
                weights_buf += packed.tobytes()
                q4_signs_buf += sign_u32.tobytes()
            elif enc_q8:
                w_np = w_t.half().float().numpy()
                q8_arr, scales = quantize_linear_q8_g128(w_np)
                weights_buf += scales.tobytes()
                weights_buf += q8_arr.tobytes()
            else:
                weights_buf += w_t.half().numpy().tobytes()

    weights_bytes = pad64(bytes(weights_buf))
    q4_signs_bytes = pad64(bytes(q4_signs_buf)) if enc_q4 else b""

    # 5. Boundary Head (FP32)
    head_keys = [
        "boundary_head.boundary_encoder.bos_state",
        "boundary_head.boundary_encoder.eos_state",
        "boundary_head.boundary_encoder.left_projection.weight",
        "boundary_head.boundary_encoder.left_projection.bias",
        "boundary_head.boundary_encoder.right_projection.weight",
        "boundary_head.boundary_encoder.right_projection.bias",
        "boundary_head.boundary_encoder.output_projection.weight",
        "boundary_head.boundary_encoder.output_projection.bias",
        "boundary_head.boundary_encoder.layer_norm.weight",
        "boundary_head.boundary_encoder.layer_norm.bias",
        "boundary_head.boundary_encoder.attention_blocks.0.norm.weight",
        "boundary_head.boundary_encoder.attention_blocks.0.norm.bias",
        "boundary_head.boundary_encoder.attention_blocks.0.qkv_projection.weight",
        "boundary_head.boundary_encoder.attention_blocks.0.qkv_projection.bias",
        "boundary_head.boundary_encoder.attention_blocks.0.output_projection.weight",
        "boundary_head.boundary_encoder.attention_blocks.0.output_projection.bias",
        "boundary_head.boundary_encoder.attention_blocks.1.norm.weight",
        "boundary_head.boundary_encoder.attention_blocks.1.norm.bias",
        "boundary_head.boundary_encoder.attention_blocks.1.qkv_projection.weight",
        "boundary_head.boundary_encoder.attention_blocks.1.qkv_projection.bias",
        "boundary_head.boundary_encoder.attention_blocks.1.output_projection.weight",
        "boundary_head.boundary_encoder.attention_blocks.1.output_projection.bias",
        "boundary_head.boundary_encoder.refinement_blocks.0.norm.weight",
        "boundary_head.boundary_encoder.refinement_blocks.0.norm.bias",
        "boundary_head.boundary_encoder.refinement_blocks.0.input_projection.weight",
        "boundary_head.boundary_encoder.refinement_blocks.0.input_projection.bias",
        "boundary_head.boundary_encoder.refinement_blocks.0.output_projection.weight",
        "boundary_head.boundary_encoder.refinement_blocks.0.output_projection.bias",
        "boundary_head.boundary_query_head.start_boundary_projection.weight",
        "boundary_head.boundary_query_head.start_boundary_projection.bias",
        "boundary_head.boundary_query_head.start_query_projection.weight",
        "boundary_head.boundary_query_head.start_query_projection.bias",
        "boundary_head.boundary_query_head.end_boundary_projection.weight",
        "boundary_head.boundary_query_head.end_boundary_projection.bias",
        "boundary_head.boundary_query_head.end_query_projection.weight",
        "boundary_head.boundary_query_head.end_query_projection.bias",
        "boundary_head.boundary_query_head.inside_text_projection.weight",
        "boundary_head.boundary_query_head.inside_text_projection.bias",
        "boundary_head.boundary_query_head.inside_query_projection.weight",
        "boundary_head.boundary_query_head.inside_query_projection.bias",
        "boundary_head.shared_pool_builder.start_projection.weight",
        "boundary_head.shared_pool_builder.start_projection.bias",
        "boundary_head.shared_pool_builder.end_projection.weight",
        "boundary_head.shared_pool_builder.end_projection.bias",
        "boundary_head.shared_pool_scorer.start_projection.weight",
        "boundary_head.shared_pool_scorer.start_projection.bias",
        "boundary_head.shared_pool_scorer.end_projection.weight",
        "boundary_head.shared_pool_scorer.end_projection.bias",
        "boundary_head.shared_pool_scorer.length_projection.weight",
        "boundary_head.shared_pool_scorer.length_projection.bias",
        "boundary_head.shared_pool_scorer.prior_projection.weight",
        "boundary_head.shared_pool_scorer.prior_projection.bias",
        "boundary_head.shared_pool_scorer.content_pooler.value_projection.weight",
        "boundary_head.shared_pool_scorer.content_pooler.value_projection.bias",
        "boundary_head.shared_pool_scorer.content_pooler.layer_norm.weight",
        "boundary_head.shared_pool_scorer.content_pooler.layer_norm.bias",
        "boundary_head.shared_pool_scorer.content_projection.weight",
        "boundary_head.shared_pool_scorer.content_projection.bias",
        "boundary_head.shared_pool_scorer.candidate_norm.weight",
        "boundary_head.shared_pool_scorer.candidate_norm.bias",
        "boundary_head.shared_pool_scorer.query_projection.weight",
        "boundary_head.shared_pool_scorer.query_projection.bias",
        "boundary_head.shared_pool_scorer.film.weight",
        "boundary_head.shared_pool_scorer.film.bias",
        "boundary_head.shared_pool_scorer.film_output.0.weight",
        "boundary_head.shared_pool_scorer.film_output.0.bias",
        "boundary_head.shared_pool_scorer.film_output.3.weight",
        "boundary_head.shared_pool_scorer.film_output.3.bias",
        "boundary_head.null_projection.weight",
        "boundary_head.null_projection.bias",
    ]
    head_buf = bytearray()
    for hk in head_keys:
        head_buf += st[hk].float().numpy().tobytes()
    head_bytes = pad64(bytes(head_buf))

    # Layout TOC (8 entries x 32 bytes = 256 bytes, starting at 128, ending at 384)
    sections = [
        (b"TOKBIN1\x00", tok_bytes, 0),
        (b"VOCAB\x00\x00\x00", vocab_bytes, 1 if vocab_q8 else 0),
        (b"NORMS\x00\x00\x00", norms_bytes, 0),
        (b"BIASES\x00\x00", biases_bytes, 0),
        (b"WEIGHTS\x00", weights_bytes, 2 if enc_q8 else (1 if enc_q4 else 0)),
        (b"HEAD\x00\x00\x00\x00", head_bytes, len(head_buf)),
        (b"CODEBK\x00\x00", codebook_bytes, 16 if enc_q4 else 0),
        (b"Q4SIGNS\x00", q4_signs_bytes, 72 if enc_q4 else 0),
    ]

    cur_off = 384  # 128 header + 256 TOC
    toc_bytes = bytearray()
    payload_parts = []
    for tag, data, extra in sections:
        if len(data) > 0:
            toc_bytes += struct.pack("<8sQQQ", tag, cur_off, len(data), extra)
            payload_parts.append(data)
            cur_off += len(data)
        else:
            toc_bytes += struct.pack("<8sQQQ", tag, 0, 0, 0)

    payload = bytes(toc_bytes) + b"".join(payload_parts)
    total_bytes = 128 + len(payload)
    digest = blake3_hash(payload) if compute_blake3 else (b"\x00" * 32)

    hdr = struct.pack(
        "<8sIIIIIIIIQ32s48s",
        b"GRBIN01\x00",
        1,
        flags,
        w_emb.shape[0],
        384,
        1536,
        12,
        6,
        128 if (enc_q4 or enc_q8) else 0,
        total_bytes,
        digest,
        b"\x00" * 48,
    )
    assert len(hdr) == 128

    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "wb") as f:
        f.write(hdr)
        f.write(payload)

    print(
        f"Packed {out_path} [{mode}]: total={total_bytes:,} B ({total_bytes / (1024*1024):.2f} MiB) "
        f"blake3={digest.hex()} in {time.time() - t0:.2f}s"
    )
    for tag, data, _ in sections:
        if len(data) > 0:
            print(f"  {tag.decode().rstrip(chr(0)):10s}: {len(data):10,d} B ({len(data)/(1024*1024):.2f} MiB)")


def compile_ptx(cu_path: str, ptx_out: str, arch: str = "compute_86"):
    t0 = time.time()
    nvrtc_dir = os.path.dirname(NVRTC_DLL)
    os.environ["PATH"] = nvrtc_dir + os.pathsep + os.environ.get("PATH", "")
    os.add_dll_directory(nvrtc_dir)
    nvrtc = ctypes.WinDLL(NVRTC_DLL)

    nvrtc.nvrtcCreateProgram.argtypes = [
        ctypes.POINTER(ctypes.c_void_p), ctypes.c_char_p, ctypes.c_char_p,
        ctypes.c_int, ctypes.POINTER(ctypes.c_char_p), ctypes.POINTER(ctypes.c_char_p),
    ]
    nvrtc.nvrtcCompileProgram.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.POINTER(ctypes.c_char_p)]
    nvrtc.nvrtcGetProgramLogSize.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_size_t)]
    nvrtc.nvrtcGetProgramLog.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    nvrtc.nvrtcGetPTXSize.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_size_t)]
    nvrtc.nvrtcGetPTX.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    nvrtc.nvrtcDestroyProgram.argtypes = [ctypes.POINTER(ctypes.c_void_p)]

    src = open(cu_path, "rb").read()
    prog = ctypes.c_void_p()
    rc = nvrtc.nvrtcCreateProgram(ctypes.byref(prog), src, b"kernels.cu", 0, None, None)
    if rc != 0:
        raise RuntimeError(f"nvrtcCreateProgram failed: {rc}")

    opts = [f"--gpu-architecture={arch}".encode("utf-8"), b"-lineinfo"]
    c_opts = (ctypes.c_char_p * len(opts))(*opts)
    rc = nvrtc.nvrtcCompileProgram(prog, len(opts), c_opts)

    log_sz = ctypes.c_size_t()
    nvrtc.nvrtcGetProgramLogSize(prog, ctypes.byref(log_sz))
    if log_sz.value > 1:
        buf = ctypes.create_string_buffer(log_sz.value)
        nvrtc.nvrtcGetProgramLog(prog, buf)
        log_txt = buf.value.decode("utf-8", "replace").strip()
        if log_txt:
            print("NVRTC log:\n" + log_txt)
    if rc != 0:
        nvrtc.nvrtcDestroyProgram(ctypes.byref(prog))
        raise RuntimeError(f"nvrtcCompileProgram failed: {rc}")

    ptx_sz = ctypes.c_size_t()
    nvrtc.nvrtcGetPTXSize(prog, ctypes.byref(ptx_sz))
    ptx_buf = ctypes.create_string_buffer(ptx_sz.value)
    nvrtc.nvrtcGetPTX(prog, ptx_buf)
    nvrtc.nvrtcDestroyProgram(ctypes.byref(prog))

    with open(ptx_out, "wb") as f:
        # Strip trailing NUL byte emitted by nvrtcGetPTX
        raw = ptx_buf.raw
        if raw.endswith(b"\x00"):
            raw = raw[:-1]
        f.write(raw)
    print(f"Compiled PTX {ptx_out} ({os.path.getsize(ptx_out):,} B, arch={arch}) in {time.time() - t0:.2f}s")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", choices=["fp16", "q4_f16vocab", "q4_q8vocab", "q8_q8v", "all"], default="fp16")
    ap.add_argument("--out-dir", default=DEFAULT_OUT_DIR)
    ap.add_argument("--compile-ptx", action="store_true")
    ap.add_argument("--cu", default=os.path.join(SRC_DIR, "kernels.cu"))
    ap.add_argument("--ptx-out", default=os.path.join(SRC_DIR, "crystallis_ner.ptx"))
    ap.add_argument("--arch", default="compute_86")
    ap.add_argument("--no-blake3", action="store_true")
    args = ap.parse_args()

    if args.compile_ptx:
        compile_ptx(args.cu, args.ptx_out, args.arch)
    else:
        modes = ["fp16", "q4_f16vocab", "q4_q8vocab", "q8_q8v"] if args.mode == "all" else [args.mode]
        names = {
            "fp16": "gliner25-small-fp16.grbin01",
            "q4_f16vocab": "gliner25-small-q4-f16v.grbin01",
            "q4_q8vocab": "gliner25-small-q4-q8v.grbin01",
            "q8_q8v": "gliner25-small-q8-q8v.grbin01",
        }
        for m in modes:
            pack_grbin01(m, os.path.join(args.out_dir, names[m]), compute_blake3=not args.no_blake3)


if __name__ == "__main__":
    main()
