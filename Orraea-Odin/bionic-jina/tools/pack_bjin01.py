import argparse
import ctypes
import json
import os
import struct
import time
import numpy as np
import torch

CRBIN_PATH = r"D:\crystallis-c01-artifacts\c6b_frozen_v1.crbin"
JINA_ROOT = r"D:\phoenix-models\jina-embeddings-v5-text-nano-retrieval"
DEFAULT_OUT_DIR = r"C:\bionic-jina-target"
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
SRC_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, "..", "src"))

TORCH_NVRTC_DLL = os.path.join(os.path.dirname(torch.__file__), "lib", "nvrtc64_120_0.dll")
FALLBACK_NVRTC_DLL = r"D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\ort130-gpu-python\nvidia\cu13\bin\x86_64\nvrtc64_130_0.dll"
NVRTC_DLL = TORCH_NVRTC_DLL if os.path.exists(TORCH_NVRTC_DLL) else FALLBACK_NVRTC_DLL

FROZEN_C6B_HEX = "77d070b80efa3039dcf07222675f1896b3eacc5eede77fa984376f598cb75da4"
DEFAULT_ROTATION_SEED = 0x4352_5953_5441_4C4C

FLAG_VOCAB_Q8 = 1 << 0
HIDDEN_SIZE = 768
INTERMEDIATE_SIZE = 3072
NUM_LAYERS = 12
NUM_HEADS = 12
MAX_POSITIONS = 8192
VOCAB_SIZE = 128256
EOS_TOKEN_ID = 128001
PAD_TOKEN_ID = 128004


def compile_nvrtc_ptx():
    cu_path = os.path.join(SRC_DIR, "kernels.cu")
    ptx_path = os.path.join(SRC_DIR, "bionic_jina.ptx")
    with open(cu_path, "rb") as f:
        src = f.read()

    if not os.path.exists(NVRTC_DLL):
        raise FileNotFoundError(f"NVRTC DLL not found: {NVRTC_DLL}")
    dll_dir = os.path.dirname(NVRTC_DLL)
    if hasattr(os, "add_dll_directory"):
        os.add_dll_directory(dll_dir)
    os.environ["PATH"] = dll_dir + ";" + os.environ.get("PATH", "")
    nvrtc = ctypes.CDLL(NVRTC_DLL)

    nvrtc.nvrtcCreateProgram.argtypes = [
        ctypes.POINTER(ctypes.c_void_p), ctypes.c_char_p, ctypes.c_char_p,
        ctypes.c_int, ctypes.POINTER(ctypes.c_char_p), ctypes.POINTER(ctypes.c_char_p),
    ]
    nvrtc.nvrtcCompileProgram.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.POINTER(ctypes.c_char_p)]
    nvrtc.nvrtcGetPTXSize.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_size_t)]
    nvrtc.nvrtcGetPTX.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    nvrtc.nvrtcGetProgramLogSize.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_size_t)]
    nvrtc.nvrtcGetProgramLog.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    nvrtc.nvrtcDestroyProgram.argtypes = [ctypes.POINTER(ctypes.c_void_p)]

    prog = ctypes.c_void_p()
    rc = nvrtc.nvrtcCreateProgram(ctypes.byref(prog), src, b"kernels.cu", 0, None, None)
    if rc != 0:
        raise RuntimeError(f"nvrtcCreateProgram failed: {rc}")

    opts = (ctypes.c_char_p * 3)(b"--gpu-architecture=compute_86", b"-lineinfo", b"--use_fast_math")
    t0 = time.perf_counter()
    rc = nvrtc.nvrtcCompileProgram(prog, 3, opts)
    if rc != 0:
        log_sz = ctypes.c_size_t()
        nvrtc.nvrtcGetProgramLogSize(prog, ctypes.byref(log_sz))
        log_buf = ctypes.create_string_buffer(max(1, log_sz.value))
        nvrtc.nvrtcGetProgramLog(prog, log_buf)
        nvrtc.nvrtcDestroyProgram(ctypes.byref(prog))
        raise RuntimeError(f"NVRTC compile failed ({rc}):\n{log_buf.value.decode('utf-8', 'replace')}")

    ptx_sz = ctypes.c_size_t()
    nvrtc.nvrtcGetPTXSize(prog, ctypes.byref(ptx_sz))
    ptx_buf = ctypes.create_string_buffer(ptx_sz.value)
    nvrtc.nvrtcGetPTX(prog, ptx_buf)
    nvrtc.nvrtcDestroyProgram(ctypes.byref(prog))

    ptx_bytes = ptx_buf.raw.rstrip(b"\x00")
    with open(ptx_path, "wb") as f:
        f.write(ptx_bytes)
    dt = time.perf_counter() - t0
    print(f"Compiled PTX {ptx_path} ({len(ptx_bytes):,} B) in {dt:.2f}s via {os.path.basename(NVRTC_DLL)}")


def splitmix64_signs(dim: int, block_size: int = 256, seed: int = DEFAULT_ROTATION_SEED) -> np.ndarray:
    state = (seed ^ ((dim & 0xFFFFFFFF_FFFFFFFF) << 16) ^ block_size) & 0xFFFFFFFF_FFFFFFFF
    out = np.empty(dim, dtype=np.float32)
    mask64 = 0xFFFFFFFF_FFFFFFFF
    for i in range(dim):
        state = (state + 0x9E37_79B9_7F4A_7C15) & mask64
        z = state
        z = ((z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9) & mask64
        z = ((z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB) & mask64
        z = z ^ (z >> 31)
        out[i] = 1.0 if (z & 1) == 0 else -1.0
    return out


def parse_onnx_initializers(onnx_path: str) -> dict:
    def rv(buf, i):
        s = v = 0
        while True:
            b = buf[i]; i += 1
            v |= (b & 0x7F) << s
            if not (b & 0x80):
                return v, i
            s += 7

    def nf(buf, i):
        if i >= len(buf):
            return None, i
        t, i = rv(buf, i)
        fn, wt = t >> 3, t & 7
        if wt == 0:
            val, i = rv(buf, i); return (fn, wt, b"", val), i
        if wt == 1:
            return (fn, wt, buf[i:i + 8], 0), i + 8
        if wt == 2:
            ln, i = rv(buf, i); return (fn, wt, buf[i:i + ln], 0), i + ln
        if wt == 5:
            return (fn, wt, buf[i:i + 4], 0), i + 4
        raise ValueError(f"bad wire type {wt}")

    data = open(onnx_path, "rb").read()
    out = {}
    i = 0
    while True:
        f, i = nf(data, i)
        if f is None:
            break
        if f[0] == 7 and f[1] == 2:
            gi, gb = 0, f[2]
            while True:
                gf, gi = nf(gb, gi)
                if gf is None:
                    break
                if gf[0] == 5 and gf[1] == 2:
                    ti, tb = 0, gf[2]
                    dims, dt, name, ext = [], 0, "", {}
                    while True:
                        tf, ti = nf(tb, ti)
                        if tf is None:
                            break
                        if tf[0] == 1 and tf[1] == 0:
                            dims.append(tf[3])
                        elif tf[0] == 2 and tf[1] == 0:
                            dt = tf[3]
                        elif tf[0] == 8 and tf[1] == 2:
                            name = tf[2].decode("utf-8")
                        elif tf[0] == 13 and tf[1] == 2:
                            si, sb, k, v = 0, tf[2], "", ""
                            while True:
                                sf, si = nf(sb, si)
                                if sf is None:
                                    break
                                if sf[0] == 1:
                                    k = sf[2].decode("utf-8")
                                elif sf[0] == 2:
                                    v = sf[2].decode("utf-8")
                            ext[k] = v
                    if name:
                        out[name] = {
                            "dims": dims,
                            "data_type": dt,
                            "offset": int(ext.get("offset", "0")),
                            "length": int(ext.get("length", "0")),
                            "location": ext.get("location", ""),
                        }
    return out


def pack_bpe_section(tok_json_path: str) -> bytes:
    tok = json.load(open(tok_json_path, "r", encoding="utf-8"))
    vocab_map = tok["model"]["vocab"]
    vocab_count = len(vocab_map)
    assert vocab_count == 128000, f"unexpected vocab_count={vocab_count}"

    # Base vocab IDs 0..127999
    id_to_str = [None] * vocab_count
    for s, idx in vocab_map.items():
        id_to_str[idx] = s

    vocab_offsets = np.empty(vocab_count, dtype=np.uint32)
    vocab_lens = np.empty(vocab_count, dtype=np.uint16)
    vocab_chunks = []
    v_off = 0
    for idx in range(vocab_count):
        b = id_to_str[idx].encode("utf-8")
        assert len(b) < 65535
        vocab_offsets[idx] = v_off
        vocab_lens[idx] = len(b)
        vocab_chunks.append(b)
        v_off += len(b)
    vocab_blob = b"".join(vocab_chunks)

    # Merges: each (left, right) resolves to exact u32 (left_id, right_id, merged_id)
    merges = tok["model"]["merges"]
    merge_arr = np.empty((len(merges), 3), dtype=np.uint32)
    for r_i, pair in enumerate(merges):
        a, b = pair[0], pair[1]
        merge_arr[r_i, 0] = vocab_map[a]
        merge_arr[r_i, 1] = vocab_map[b]
        merge_arr[r_i, 2] = vocab_map[a + b]

    # Added tokens (256 special tokens)
    added = tok.get("added_tokens", [])
    added_recs = []
    added_chunks = []
    a_off = 0
    for item in added:
        b = item["content"].encode("utf-8")
        flags = (1 if item.get("lstrip") else 0) | (2 if item.get("rstrip") else 0) | (4 if item.get("special") else 0)
        added_recs.append(struct.pack("<IIHBB", item["id"], a_off, len(b), flags, 0))
        added_chunks.append(b)
        a_off += len(b)
    added_blob = b"".join(added_chunks)

    hdr = struct.pack(
        "<IIIII12s",
        vocab_count,
        len(merges),
        len(added),
        len(vocab_blob),
        len(added_blob),
        b"\x00" * 12,
    )
    return (
        hdr
        + vocab_offsets.tobytes()
        + vocab_lens.tobytes()
        + vocab_blob
        + merge_arr.tobytes()
        + b"".join(added_recs)
        + added_blob
    )


def pack_fragment_native(codes_ng_src: np.ndarray, scales_src: np.ndarray):
    """
    codes_ng_src: uint8 [N, ng, 128]
    scales_src: uint16 [N, ng]
    Returns:
      frag: uint8 [ng, N//8, 32, 32] matching G5TensorCrystal LAYOUT=1
      scales_t: uint16 [ng, N]
    """
    out_dim, ng, bytes_per_grp = codes_ng_src.shape
    assert bytes_per_grp == 128 and out_dim % 8 == 0
    ntiles = out_dim // 8

    # Build permutation idx[q=4, j=32] -> byte offset in 0..127
    idx = np.empty((4, 32), dtype=np.int32)
    for q in range(4):
        for j in range(32):
            idx[q, j] = 8 * (j >> 1) + 4 * (j & 1) + q

    # [ntiles, 8, ng, 128] -> [ng, ntiles, 8, 128]
    c = np.transpose(codes_ng_src.reshape(ntiles, 8, ng, 128), (2, 0, 1, 3))
    # Index last axis with idx -> [ng, ntiles, 8, 4, 32] -> [ng, ntiles, 32, 32]
    frag = np.ascontiguousarray(c[:, :, :, idx].reshape(ng, ntiles, 32, 32), dtype=np.uint8)
    scales_t = np.ascontiguousarray(scales_src.T, dtype=np.uint16)
    return frag, scales_t


def load_c6b_frozen():
    data = open(CRBIN_PATH, "rb").read()
    assert data[:8] == b"CRBINC6B", "bad CRBINC6B magic"
    ver, = struct.unpack_from("<I", data, 8)
    assert ver == 1
    b3_hex = data[12:76].decode("ascii")
    assert b3_hex == FROZEN_C6B_HEX, f"custody mismatch: {b3_hex} != {FROZEN_C6B_HEX}"
    nlayers, = struct.unpack_from("<I", data, 76)
    assert nlayers == NUM_LAYERS

    pos = 80
    layer_mats = []
    centroids_f32 = None
    for l in range(NUM_LAYERS):
        mats = []
        for _ in range(7):
            jlen, = struct.unpack_from("<I", data, pos); pos += 4
            meta = json.loads(data[pos:pos + jlen].decode("utf-8")); pos += jlen
            assert meta["bits"] == 4 and meta["group_size"] == 256 and meta["rotated"] is True
            if centroids_f32 is None:
                centroids_f32 = np.array(meta["codebook"]["centroids"], dtype=np.float32)
            out_dim, in_dim = meta["out_dim"], meta["in_dim"]
            ng = in_dim // 256
            plen, slen = meta["packed_len"], meta["scales_len"]
            codes = np.frombuffer(data, dtype=np.uint8, count=plen, offset=pos).reshape(out_dim, ng, 128)
            pos += plen
            scales = np.frombuffer(data, dtype=np.uint16, count=slen, offset=pos).reshape(out_dim, ng)
            pos += slen * 2
            mats.append((codes, scales))
        layer_mats.append(mats)
    assert pos == len(data), "trailing bytes in CRBINC6B"

    # Pack each layer into 4 fused fragment-native slabs: QKV, O, GateUp, Down
    slabs_chunks = []
    for l in range(NUM_LAYERS):
        q, k, v, o, g, u, d = layer_mats[l]
        for codes_pair, scales_pair in [
            (np.concatenate([q[0], k[0], v[0]], axis=0), np.concatenate([q[1], k[1], v[1]], axis=0)),
            o,
            (np.concatenate([g[0], u[0]], axis=0), np.concatenate([g[1], u[1]], axis=0)),
            d,
        ]:
            frag, sc = pack_fragment_native(codes_pair, scales_pair)
            slabs_chunks.append(frag.tobytes())
            slabs_chunks.append(sc.tobytes())
    return centroids_f32, b"".join(slabs_chunks)


def pad64(b: bytes) -> bytes:
    rem = len(b) & 63
    return b if rem == 0 else b + (b"\x00" * (64 - rem))


def build_crystal(out_path: str, vocab_q8: bool, onnx_meta: dict, onnx_data: bytes, bpe_bytes: bytes, centroids_f32: np.ndarray, c6b_bytes: bytes, signs_bytes: bytes, rope_bytes: bytes, norms_bytes: bytes):
    t0 = time.perf_counter()
    em = onnx_meta["model.embed_tokens.weight"]
    emb_raw = onnx_data[em["offset"]:em["offset"] + em["length"]]
    if vocab_q8:
        w_f32 = np.frombuffer(emb_raw, dtype=np.float16).reshape(VOCAB_SIZE, HIDDEN_SIZE).astype(np.float32)
        row_max = np.abs(w_f32).max(axis=1)
        scales_f16 = np.where(row_max > 0.0, row_max / 127.0, 0.0).astype(np.float16)
        sc_f32 = scales_f16.astype(np.float32)[:, None]
        inv_sc = np.where(sc_f32 > 0.0, 1.0 / sc_f32, 0.0)
        q_i8 = np.clip(np.round(w_f32 * inv_sc), -127, 127).astype(np.int8)
        vocab_bytes = q_i8.tobytes() + scales_f16.view(np.uint16).tobytes()
        vocab_meta0, vocab_meta1 = 1, VOCAB_SIZE
    else:
        vocab_bytes = emb_raw
        vocab_meta0, vocab_meta1 = 0, VOCAB_SIZE

    cb_f16 = centroids_f32.astype(np.float16).view(np.uint16)
    codebk_bytes = centroids_f32.tobytes() + cb_f16.tobytes()

    sections = [
        (b"BPE_TOK\x00", bpe_bytes, 128000, 280147),
        (b"VOCAB\x00\x00\x00", vocab_bytes, vocab_meta0, vocab_meta1),
        (b"ROPE_CS\x00", rope_bytes, MAX_POSITIONS, 32),
        (b"NORMS\x00\x00\x00", norms_bytes, NUM_LAYERS, HIDDEN_SIZE),
        (b"CODEBK\x00\x00", codebk_bytes, 16, 0),
        (b"SIGNS\x00\x00\x00", signs_bytes, HIDDEN_SIZE, INTERMEDIATE_SIZE),
        (b"C6B_Q4\x00\x00", c6b_bytes, NUM_LAYERS, 4),
    ]

    header_size = 128
    toc_raw_size = len(sections) * 32
    data_start = header_size + ((toc_raw_size + 63) & ~63)
    cur = data_start
    toc_buf = bytearray()
    payload_buf = bytearray()
    for tag, raw, m0, m1 in sections:
        padded = pad64(raw)
        toc_buf.extend(struct.pack("<8sQQII", tag, cur, len(raw), m0, m1))
        payload_buf.extend(padded)
        cur += len(padded)
    while len(toc_buf) < data_start - header_size:
        toc_buf.append(0)

    flags = FLAG_VOCAB_Q8 if vocab_q8 else 0
    eps_bits = struct.unpack("<I", struct.pack("<f", 1e-5))[0]
    hdr = struct.pack(
        "<IIIIIIIIIIIIQII32s32s",
        0x4E494A42,  # BJIN
        0x00003130,  # 01\0\0
        1,
        flags,
        VOCAB_SIZE,
        HIDDEN_SIZE,
        INTERMEDIATE_SIZE,
        NUM_LAYERS,
        NUM_HEADS,
        MAX_POSITIONS,
        EOS_TOKEN_ID,
        PAD_TOKEN_ID,
        DEFAULT_ROTATION_SEED,
        len(sections),
        eps_bits,
        bytes.fromhex(FROZEN_C6B_HEX),
        b"\x00" * 32,
    )
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "wb") as f:
        f.write(hdr)
        f.write(toc_buf)
        f.write(payload_buf)
    print(f"Packed {out_path} ({cur / 1048576:.2f} MiB) in {time.perf_counter() - t0:.2f}s (vocab={'Q8_Row' if vocab_q8 else 'F16_Row'})")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--compile-ptx", action="store_true")
    ap.add_argument("--pack-all", action="store_true")
    ap.add_argument("--out-dir", default=DEFAULT_OUT_DIR)
    args = ap.parse_args()

    if args.compile_ptx or not args.pack_all:
        compile_nvrtc_ptx()

    if args.pack_all:
        t0 = time.perf_counter()
        onnx_meta = parse_onnx_initializers(os.path.join(JINA_ROOT, "onnx", "model_fp16.onnx"))
        onnx_data = open(os.path.join(JINA_ROOT, "onnx", "model_fp16.onnx_data"), "rb").read()
        bpe_bytes = pack_bpe_section(os.path.join(JINA_ROOT, "tokenizer.json"))
        centroids_f32, c6b_bytes = load_c6b_frozen()
        signs_bytes = splitmix64_signs(HIDDEN_SIZE).tobytes() + splitmix64_signs(INTERMEDIATE_SIZE).tobytes()

        cos_m = onnx_meta["cos_cache"]
        sin_m = onnx_meta["sin_cache"]
        rope_bytes = onnx_data[cos_m["offset"]:cos_m["offset"] + cos_m["length"]] + onnx_data[sin_m["offset"]:sin_m["offset"] + sin_m["length"]]

        norm_chunks = []
        for l in range(NUM_LAYERS):
            for suffix in ["input_layernorm.weight", "post_attention_layernorm.weight"]:
                nm = onnx_meta[f"model.layers.{l}.{suffix}"]
                norm_chunks.append(onnx_data[nm["offset"]:nm["offset"] + nm["length"]])
        fm = onnx_meta["model.layers.12.final_norm_layernorm.weight"]
        norm_chunks.append(onnx_data[fm["offset"]:fm["offset"] + fm["length"]])
        norms_bytes = b"".join(norm_chunks)

        build_crystal(os.path.join(args.out_dir, "jina-v5-c6b-f16v.bjin01"), False, onnx_meta, onnx_data, bpe_bytes, centroids_f32, c6b_bytes, signs_bytes, rope_bytes, norms_bytes)
        build_crystal(os.path.join(args.out_dir, "jina-v5-c6b-q8v.bjin01"), True, onnx_meta, onnx_data, bpe_bytes, centroids_f32, c6b_bytes, signs_bytes, rope_bytes, norms_bytes)
        print(f"All BJIN01 crystals packed in {time.perf_counter() - t0:.2f}s (run bench stamp next).")


if __name__ == "__main__":
    main()
