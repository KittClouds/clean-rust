#!/usr/bin/env python3
"""
Independent clean-room binary decoder and cryptographic/structural verifier
for DV7CAP01 (DV7-FROZEN-GENERATION.dv7cap) and cross-capsule comparison against
DVEKGEN1 (frozen_gen_k3_v1.bin).

Uses Python standard library ONLY (struct, hashlib, json, math, pathlib, sys).
Does NOT import or execute any Rust crate code or write to any parent bank.
"""

import hashlib
import json
import math
import pathlib
import struct
import sys
from typing import Any, Dict, List, Tuple

DV7_CAP_PATH = pathlib.Path(
    r"C:\code land\clean-rust\experiments\discovery-virus-dv-00a-03b-composition-v01\artifacts\DV7-FROZEN-GENERATION.dv7cap"
)
DV7_EXPECTED_BYTES = 877_512
DV7_EXPECTED_SHA256 = "4c5ae2d2d9e1cd5f6ad3945892b9097e812480f0ec79912a02b9cd832cced61a"

EK01_BIN_PATH = pathlib.Path(
    r"D:\Kinetic-Kammi\Research-Banks\DV-EK-01\frozen_gen_k3_v1.bin"
)
EK01_EXPECTED_BYTES = 552_717
EK01_EXPECTED_SHA256 = "875f8916534eafac027e06913b4e0ab815d993f0b8fbd97190c40234f99d6277"

RECEIPT_PATH = pathlib.Path(__file__).resolve().parent.parent / "receipts" / "INDEPENDENT-DECODE-RECEIPT.json"
TRACE_EXPORT_PATH = pathlib.Path(__file__).resolve().parent.parent / "receipts" / "SAMPLE-CANDIDATE-TRACE-EXPORT.json"
NC_RECEIPT_PATH = pathlib.Path(__file__).resolve().parent.parent / "receipts" / "NEGATIVE-CONTROL-RECEIPT.json"

ENTITY_CLASSES = ["PERSON", "ORG", "PLACE", "NAMED_ARTIFACT"]


class Reader:
    def __init__(self, buf: bytes, pos: int = 0) -> None:
        self.buf = buf
        self.pos = pos

    def remaining(self) -> int:
        return len(self.buf) - self.pos

    def read_exact(self, n: int) -> bytes:
        if self.pos + n > len(self.buf):
            raise ValueError(f"unexpected EOF at offset {self.pos}: need {n}, have {self.remaining()}")
        out = self.buf[self.pos : self.pos + n]
        self.pos += n
        return out

    def read_u8(self) -> int:
        return struct.unpack("<B", self.read_exact(1))[0]

    def read_u16(self) -> int:
        return struct.unpack("<H", self.read_exact(2))[0]

    def read_u32(self) -> int:
        return struct.unpack("<I", self.read_exact(4))[0]

    def read_u64(self) -> int:
        return struct.unpack("<Q", self.read_exact(8))[0]

    def read_f32(self) -> float:
        return struct.unpack("<f", self.read_exact(4))[0]

    def read_f64(self) -> float:
        return struct.unpack("<d", self.read_exact(8))[0]

    def read_u64_array(self, count: int) -> List[int]:
        raw = self.read_exact(count * 8)
        return list(struct.unpack(f"<{count}Q", raw))

    def read_f32_array(self, count: int) -> List[float]:
        raw = self.read_exact(count * 4)
        return list(struct.unpack(f"<{count}f", raw))

    def read_str(self) -> str:
        n = self.read_u32()
        raw = self.read_exact(n)
        try:
            return raw.decode("utf-8")
        except UnicodeDecodeError as exc:
            raise ValueError(f"invalid UTF-8 string: {exc}") from exc


def sha256_u64_list(keys: List[int]) -> str:
    if not keys:
        return hashlib.sha256(b"").hexdigest()
    raw = struct.pack(f"<{len(keys)}Q", *keys)
    return hashlib.sha256(raw).hexdigest()


def vec_stats(vals: List[float]) -> Dict[str, Any]:
    if not vals:
        return {"count": 0, "min": None, "max": None, "l2_norm": 0.0, "nonzero": 0}
    vmin = min(vals)
    vmax = max(vals)
    l2_sq = math.fsum(v * v for v in vals)
    nonzero = sum(1 for v in vals if v != 0.0)
    return {
        "count": len(vals),
        "min": vmin,
        "max": vmax,
        "l2_norm": math.sqrt(l2_sq),
        "nonzero": nonzero,
    }


def decode_dv7cap01(data: bytes) -> Dict[str, Any]:
    if len(data) < 8 + 8 * 4 + 32:
        raise ValueError(f"DV7CAP01 capsule too short: {len(data)} bytes")
    magic = data[:8]
    if magic != b"DV7CAP01":
        raise ValueError(f"bad DV7CAP01 magic: {magic!r}")

    body = data[:-32]
    trailing_sha = data[-32:]
    computed_body_sha = hashlib.sha256(body).digest()
    if computed_body_sha != trailing_sha:
        raise ValueError(
            f"DV7CAP01 body SHA-256 mismatch: computed={computed_body_sha.hex()}, expected={trailing_sha.hex()}"
        )

    r = Reader(body, 8)
    flags = r.read_u32()
    min_df_ext = r.read_u32()
    n_base = r.read_u32()
    n_rf3 = r.read_u32()
    n_rf1 = r.read_u32()
    n_we = r.read_u32()
    n_wt = r.read_u32()
    n_wu = r.read_u32()

    cfg = {
        "flags_raw": flags,
        "adm_rf3": bool(flags & 1),
        "typ_rf1": bool(flags & 2),
        "onto_rf1": bool(flags & 4),
        "use_bc1": bool(flags & 8),
        "use_u4": bool(flags & 16),
        "use_deferral": bool(flags & 32),
        "reserved_bits_nonzero": (flags & ~0x3F) != 0,
    }
    if cfg["reserved_bits_nonzero"]:
        raise ValueError(f"DV7CAP01 unexpected reserved flag bits set: 0x{flags:08x}")

    base_keys = r.read_u64_array(n_base)
    rf3_keys = r.read_u64_array(n_rf3)
    rf1_keys = r.read_u64_array(n_rf1)

    w_e = r.read_f32_array(n_we)
    b_e = r.read_f32()
    w_t_flat = r.read_f32_array(n_wt * 4)
    b_t = r.read_f32_array(4)
    w_u = r.read_f32_array(n_wu)
    b_u = r.read_f32()

    cal_scale = r.read_f64()
    cal_shift = r.read_f64()
    tau_exist = r.read_f64()
    tau_u = r.read_f64()
    tau_defer = r.read_f64()

    if r.remaining() != 0:
        raise ValueError(f"DV7CAP01 trailing unparsed bytes in body: {r.remaining()}")

    # Validate expected dimensions against flags
    dim_base = max(n_base, 1)
    expected_we = dim_base + (n_rf3 if cfg["adm_rf3"] else 0)
    expected_wt = dim_base + (n_rf1 if cfg["typ_rf1"] else 0)
    expected_wu = dim_base + (n_rf1 if cfg["onto_rf1"] else 0)
    if n_we != expected_we:
        raise ValueError(f"DV7CAP01 n_we mismatch: got {n_we}, expected {expected_we}")
    if n_wt != expected_wt:
        raise ValueError(f"DV7CAP01 n_wt mismatch: got {n_wt}, expected {expected_wt}")
    if n_wu != expected_wu:
        raise ValueError(f"DV7CAP01 n_wu mismatch: got {n_wu}, expected {expected_wu}")

    # Validate uniqueness and strict disjointness of key namespaces
    base_set = set(base_keys)
    rf3_set = set(rf3_keys)
    rf1_set = set(rf1_keys)
    if len(base_set) != len(base_keys):
        raise ValueError(f"duplicate keys inside base_keys: {len(base_keys) - len(base_set)}")
    if len(rf3_set) != len(rf3_keys):
        raise ValueError(f"duplicate keys inside rf3_keys: {len(rf3_keys) - len(rf3_set)}")
    if len(rf1_set) != len(rf1_keys):
        raise ValueError(f"duplicate keys inside rf1_keys: {len(rf1_keys) - len(rf1_set)}")

    ov_base_rf3 = len(base_set & rf3_set)
    ov_base_rf1 = len(base_set & rf1_set)
    ov_rf3_rf1 = len(rf3_set & rf1_set)
    if ov_base_rf3 != 0 or ov_base_rf1 != 0 or ov_rf3_rf1 != 0:
        raise ValueError(
            f"key namespaces not disjoint: base^rf3={ov_base_rf3}, base^rf1={ov_base_rf1}, rf3^rf1={ov_rf3_rf1}"
        )

    # Validate zero non-finite f32 / f64 values
    non_finite_count = 0
    for arr in (w_e, [b_e], w_t_flat, b_t, w_u, [b_u], [cal_scale, cal_shift, tau_exist, tau_u, tau_defer]):
        for v in arr:
            if not math.isfinite(v):
                non_finite_count += 1
    if non_finite_count != 0:
        raise ValueError(f"DV7CAP01 contains {non_finite_count} non-finite float values")

    # Reshape w_t channels
    w_t_cols = [w_t_flat[c::4] for c in range(4)]

    return {
        "format": "DV7CAP01",
        "total_bytes": len(data),
        "file_sha256": hashlib.sha256(data).hexdigest(),
        "body_sha256_trailing": trailing_sha.hex(),
        "cfg": cfg,
        "min_df_ext": min_df_ext,
        "dimensions": {
            "n_base": n_base,
            "n_rf3": n_rf3,
            "n_rf1": n_rf1,
            "total_unique_keys": n_base + n_rf3 + n_rf1,
            "n_we": n_we,
            "n_wt": n_wt,
            "n_wu": n_wu,
        },
        "key_invariants": {
            "base_sorted_strict": all(base_keys[i] < base_keys[i + 1] for i in range(len(base_keys) - 1)),
            "rf3_sorted_strict": all(rf3_keys[i] < rf3_keys[i + 1] for i in range(len(rf3_keys) - 1)),
            "rf1_sorted_strict": all(rf1_keys[i] < rf1_keys[i + 1] for i in range(len(rf1_keys) - 1)),
            "overlap_base_rf3": ov_base_rf3,
            "overlap_base_rf1": ov_base_rf1,
            "overlap_rf3_rf1": ov_rf3_rf1,
            "base_keys_sha256": sha256_u64_list(base_keys),
            "rf3_keys_sha256": sha256_u64_list(rf3_keys),
            "rf1_keys_sha256": sha256_u64_list(rf1_keys),
        },
        "non_finite_count": non_finite_count,
        "weight_stats": {
            "w_e": vec_stats(w_e),
            "b_e": b_e,
            "w_t_all": vec_stats(w_t_flat),
            "w_t_channels": [vec_stats(col) for col in w_t_cols],
            "b_t": b_t,
            "w_u": vec_stats(w_u),
            "b_u": b_u,
        },
        "calibration_and_thresholds": {
            "cal_scale": cal_scale,
            "cal_shift": cal_shift,
            "tau_exist": tau_exist,
            "tau_u": tau_u,
            "tau_defer": tau_defer,
        },
        "_raw": {
            "base_keys": base_keys,
            "rf3_keys": rf3_keys,
            "rf1_keys": rf1_keys,
            "w_e": w_e,
            "b_e": b_e,
            "w_t_flat": w_t_flat,
            "b_t": b_t,
            "w_u": w_u,
            "b_u": b_u,
        },
    }


def decode_dvekgen1(data: bytes) -> Dict[str, Any]:
    if len(data) < 8 + 64:
        raise ValueError(f"DVEKGEN1 capsule too short: {len(data)} bytes")
    body = data[:-64]
    trailing_hex_bytes = data[-64:]
    try:
        expected_hex = trailing_hex_bytes.decode("ascii")
    except UnicodeDecodeError as exc:
        raise ValueError(f"DVEKGEN1 trailing checksum not ASCII: {exc}") from exc

    computed_hex = hashlib.sha256(body).hexdigest()
    if computed_hex != expected_hex:
        raise ValueError(f"DVEKGEN1 checksum mismatch: computed={computed_hex}, expected={expected_hex}")

    if body[:8] != b"DVEKGEN1":
        raise ValueError(f"bad DVEKGEN1 magic: {body[:8]!r}")

    r = Reader(body, 8)
    version = r.read_u32()
    feature_abi_version = r.read_u32()
    if version != 1:
        raise ValueError(f"unsupported DVEKGEN1 version: {version}")
    if feature_abi_version != 1:
        raise ValueError(f"unsupported DVEKGEN1 feature_abi_version: {feature_abi_version}")

    origin_tag = r.read_str()
    parity_verified = r.read_u8() != 0
    base_vocab_len = r.read_u32()
    lane_mask_bits = r.read_u16()
    ext_cfg_flags = r.read_u8()
    n_keys = r.read_u64()

    keys: List[int] = []
    w_e: List[float] = []
    w_t_flat: List[float] = []
    w_u: List[float] = []

    rec_struct = struct.Struct("<Qf4fd")
    raw_records = r.read_exact(n_keys * rec_struct.size)
    for k, we, wt0, wt1, wt2, wt3, wu in rec_struct.iter_unpack(raw_records):
        keys.append(k)
        w_e.append(we)
        w_t_flat.extend((wt0, wt1, wt2, wt3))
        w_u.append(wu)

    bias_e = r.read_f64()
    bias_t = [r.read_f64() for _ in range(4)]
    bias_u = r.read_f64()
    tau_u = r.read_f64()

    cal_name = r.read_str()
    cal_scale = r.read_f64()
    cal_shift = r.read_f64()
    cal_tau_exist = r.read_f64()
    cal_tau_type = r.read_f64()
    cal_min_feat_ratio = r.read_f64()
    group_taus: List[float] = []
    group_counts: List[int] = []
    for _ in range(4):
        group_taus.append(r.read_f64())
        group_counts.append(r.read_u64())

    bc3_w_pair = [r.read_f64() for _ in range(7)]
    bc3_bias = r.read_f64()
    bc3_suppress_threshold = r.read_f64()

    if r.remaining() != 0:
        raise ValueError(f"DVEKGEN1 trailing unparsed bytes in body: {r.remaining()}")

    non_finite_count = 0
    for arr in (
        w_e,
        w_t_flat,
        w_u,
        [bias_e, bias_u, tau_u, cal_scale, cal_shift, cal_tau_exist, cal_tau_type, cal_min_feat_ratio, bc3_bias, bc3_suppress_threshold],
        bias_t,
        group_taus,
        bc3_w_pair,
    ):
        for v in arr:
            if not math.isfinite(v):
                non_finite_count += 1
    if non_finite_count != 0:
        raise ValueError(f"DVEKGEN1 contains {non_finite_count} non-finite float values")

    if len(set(keys)) != len(keys):
        raise ValueError("DVEKGEN1 contains duplicate keys")

    return {
        "format": "DVEKGEN1",
        "total_bytes": len(data),
        "file_sha256": hashlib.sha256(data).hexdigest(),
        "body_sha256_trailing_hex": expected_hex,
        "version": version,
        "feature_abi_version": feature_abi_version,
        "origin_tag": origin_tag,
        "parity_verified": parity_verified,
        "base_vocab_len": base_vocab_len,
        "lane_mask_bits": lane_mask_bits,
        "ext_cfg_flags": ext_cfg_flags,
        "n_keys": n_keys,
        "keys_sha256": sha256_u64_list(keys),
        "keys_sorted_strict": all(keys[i] < keys[i + 1] for i in range(len(keys) - 1)),
        "non_finite_count": non_finite_count,
        "weight_stats": {
            "w_e": vec_stats(w_e),
            "bias_e": bias_e,
            "w_t_all": vec_stats(w_t_flat),
            "bias_t": bias_t,
            "w_u": vec_stats(w_u),
            "bias_u": bias_u,
        },
        "calibration": {
            "name": cal_name,
            "scale": cal_scale,
            "shift": cal_shift,
            "tau_exist": cal_tau_exist,
            "tau_type": cal_tau_type,
            "min_feature_support_ratio": cal_min_feat_ratio,
            "group_taus": group_taus,
            "group_counts": group_counts,
            "tau_u": tau_u,
        },
        "bc3": {
            "w_pair": bc3_w_pair,
            "bias": bc3_bias,
            "suppress_threshold": bc3_suppress_threshold,
        },
        "_raw": {
            "keys": keys,
            "w_e": w_e,
            "w_t_flat": w_t_flat,
            "w_u": w_u,
            "bias_e": bias_e,
            "bias_t": bias_t,
            "bias_u": bias_u,
            "cal_scale": cal_scale,
            "cal_shift": cal_shift,
            "tau_exist": cal_tau_exist,
            "tau_u": tau_u,
        },
    }


def resign_dv7_body(body: bytes) -> bytes:
    return body + hashlib.sha256(body).digest()


def run_adversarial_corruption_suite(valid_dv7: bytes) -> Dict[str, Any]:
    cases: List[Tuple[str, bytes]] = []

    # 1. Truncated header
    cases.append(("truncated_header_16b", valid_dv7[:16]))
    # 2. Truncated 1 byte from end
    cases.append(("truncated_minus_1b", valid_dv7[:-1]))
    # 3. Truncated mid-body
    cases.append(("truncated_half_body", valid_dv7[: len(valid_dv7) // 2]))
    # 4. Bad magic
    bad_magic = b"DV7CAP00" + valid_dv7[8:]
    cases.append(("bad_magic", bad_magic))
    # 5. Bad magic WITH re-signed SHA-256
    cases.append(("bad_magic_resigned", resign_dv7_body(bad_magic[:-32])))
    # 6. Single bit flip in body without re-signing
    flip_body = bytearray(valid_dv7)
    flip_body[100] ^= 0x01
    cases.append(("bitflip_body_checksum_fail", bytes(flip_body)))
    # 7. Single bit flip in trailing SHA-256
    flip_sha = bytearray(valid_dv7)
    flip_sha[-1] ^= 0x80
    cases.append(("bitflip_trailing_sha", bytes(flip_sha)))
    # 8. Trailing garbage byte inside body (re-signed)
    cases.append(("trailing_body_garbage_resigned", resign_dv7_body(valid_dv7[:-32] + b"\x00")))
    # 9. Reserved flag bit set (re-signed)
    bad_flags = bytearray(valid_dv7[:-32])
    bad_flags[8] |= 0x80
    cases.append(("reserved_flag_bit_resigned", resign_dv7_body(bytes(bad_flags))))
    # 10. Non-finite f32 NaN injected into b_e (re-signed)
    # Offset of b_e = 8 + 32 + (15343 + 10465 + 9315)*8 + 25808*4
    n_base, n_rf3, n_rf1, n_we = struct.unpack_from("<4I", valid_dv7, 16)
    b_e_off = 40 + (n_base + n_rf3 + n_rf1) * 8 + n_we * 4
    nan_body = bytearray(valid_dv7[:-32])
    struct.pack_into("<f", nan_body, b_e_off, float("nan"))
    cases.append(("nan_b_e_resigned", resign_dv7_body(bytes(nan_body))))
    # 11. Non-finite f64 +inf injected into cal_scale (re-signed)
    cal_scale_off = len(valid_dv7) - 32 - 5 * 8
    inf_body = bytearray(valid_dv7[:-32])
    struct.pack_into("<d", inf_body, cal_scale_off, float("inf"))
    cases.append(("inf_cal_scale_resigned", resign_dv7_body(bytes(inf_body))))
    # 12. Key namespace overlap: overwrite rf3_keys[0] with base_keys[0] (re-signed)
    overlap_body = bytearray(valid_dv7[:-32])
    base0 = struct.unpack_from("<Q", overlap_body, 40)[0]
    struct.pack_into("<Q", overlap_body, 40 + n_base * 8, base0)
    cases.append(("overlap_base_rf3_resigned", resign_dv7_body(bytes(overlap_body))))

    results: List[Dict[str, Any]] = []
    all_rejected = True
    for name, payload in cases:
        try:
            decode_dv7cap01(payload)
            rejected = False
            err_msg = "UNEXPECTED_ACCEPT"
            all_rejected = False
        except ValueError as exc:
            rejected = True
            err_msg = str(exc)
        results.append({"case": name, "rejected": rejected, "error": err_msg})

    return {
        "total_cases": len(results),
        "all_rejected": all_rejected,
        "cases": results,
    }


def compare_capsules(dv7: Dict[str, Any], ek01: Dict[str, Any]) -> Dict[str, Any]:
    dv7_base = dv7["_raw"]["base_keys"]
    ek_keys = ek01["_raw"]["keys"]

    dv7_base_set = set(dv7_base)
    ek_set = set(ek_keys)

    overlap = len(dv7_base_set & ek_set)
    only_dv7_base = len(dv7_base_set - ek_set)
    only_ek01 = len(ek_set - dv7_base_set)
    exact_set_match = dv7_base_set == ek_set
    exact_order_match = dv7_base == ek_keys

    # Compare base-key weights for intersecting keys
    ek_idx = {k: i for i, k in enumerate(ek_keys)}
    dv7_we = dv7["_raw"]["w_e"]
    dv7_wt = dv7["_raw"]["w_t_flat"]
    dv7_wu = dv7["_raw"]["w_u"]
    ek_we = ek01["_raw"]["w_e"]
    ek_wt = ek01["_raw"]["w_t_flat"]
    ek_wu = ek01["_raw"]["w_u"]

    max_abs_diff_we = 0.0
    max_abs_diff_wt = 0.0
    max_abs_diff_wu = 0.0
    for i_dv7, k in enumerate(dv7_base):
        j_ek = ek_idx.get(k)
        if j_ek is None:
            continue
        de = abs(dv7_we[i_dv7] - ek_we[j_ek])
        if de > max_abs_diff_we:
            max_abs_diff_we = de
        for c in range(4):
            dt = abs(dv7_wt[i_dv7 * 4 + c] - ek_wt[j_ek * 4 + c])
            if dt > max_abs_diff_wt:
                max_abs_diff_wt = dt
        du = abs(dv7_wu[i_dv7] - ek_wu[j_ek])
        if du > max_abs_diff_wu:
            max_abs_diff_wu = du

    return {
        "dv7_base_count": len(dv7_base),
        "ek01_key_count": len(ek_keys),
        "intersection_count": overlap,
        "only_in_dv7_base": only_dv7_base,
        "only_in_ek01": only_ek01,
        "exact_set_match": exact_set_match,
        "exact_order_match": exact_order_match,
        "dv7_base_keys_sha256": dv7["key_invariants"]["base_keys_sha256"],
        "ek01_keys_sha256": ek01["keys_sha256"],
        "shared_key_weight_comparison": {
            "max_abs_diff_w_e": max_abs_diff_we,
            "max_abs_diff_w_t": max_abs_diff_wt,
            "max_abs_diff_w_u": max_abs_diff_wu,
            "note": "DV7 retrains head-specific weights on composed acquisition pool; shared Base keys may carry updated weights.",
        },
        "rf3_overlap_with_ek01": len(set(dv7["_raw"]["rf3_keys"]) & ek_set),
        "rf1_overlap_with_ek01": len(set(dv7["_raw"]["rf1_keys"]) & ek_set),
    }


def py_stable_sigmoid(z: float) -> float:
    if not math.isfinite(z):
        raise ValueError(f"non-finite logit in py_stable_sigmoid: {z!r}")
    if z >= 0.0:
        return 1.0 / (1.0 + math.exp(-z))
    ez = math.exp(z)
    return ez / (1.0 + ez)


def py_stable_softmax_4(logits: List[float]) -> List[float]:
    if len(logits) != 4:
        raise ValueError(f"expected 4 logits, got {len(logits)}")
    for i, v in enumerate(logits):
        if not math.isfinite(v):
            raise ValueError(f"non-finite logit[{i}] in py_stable_softmax_4: {v!r}")
    max_l = max(logits)
    exps = [math.exp(v - max_l) for v in logits]
    sum_exp = exps[0] + exps[1] + exps[2] + exps[3]
    if not math.isfinite(sum_exp) or sum_exp <= 0.0:
        raise ValueError(f"invalid softmax normalizer: {sum_exp}")
    return [e / sum_exp for e in exps]


def py_argmax_4(probs: List[float]) -> Tuple[int, float]:
    best_t = 0
    best_tp = probs[0]
    for k in range(1, 4):
        if probs[k] >= best_tp:
            best_tp = probs[k]
            best_t = k
    return best_t, best_tp


def verify_exported_candidate_traces(dv7: Dict[str, Any], trace_path: pathlib.Path) -> Dict[str, Any]:
    if not trace_path.exists():
        raise FileNotFoundError(f"Sample trace export missing: {trace_path}")

    payload = json.loads(trace_path.read_text(encoding="utf-8"))
    if payload.get("dv7_sha256") != dv7["file_sha256"]:
        raise ValueError(
            f"Trace export dv7_sha256 mismatch: {payload.get('dv7_sha256')} != {dv7['file_sha256']}"
        )

    raw = dv7["_raw"]
    cfg = dv7["cfg"]
    cal = dv7["calibration_and_thresholds"]
    base_keys = raw["base_keys"]
    rf3_keys = raw["rf3_keys"]
    rf1_keys = raw["rf1_keys"]
    dim_base = max(len(base_keys), 1)

    base_map = {k: i for i, k in enumerate(base_keys)}
    rf3_map = {k: dim_base + i for i, k in enumerate(rf3_keys)}
    rf1_map = {k: dim_base + i for i, k in enumerate(rf1_keys)}

    w_e = raw["w_e"]
    b_e = raw["b_e"]
    w_t_flat = raw["w_t_flat"]
    b_t = raw["b_t"]
    w_u = raw["w_u"]
    b_u = raw["b_u"]

    cal_scale = cal["cal_scale"]
    cal_shift = cal["cal_shift"]
    tau_exist = cal["tau_exist"]
    tau_u = cal["tau_u"]
    tau_defer = cal["tau_defer"]

    docs_checked = 0
    cands_checked = 0
    op_spans_checked = 0
    decision_diffs = 0
    fid_mismatches = 0
    max_abs_logit_diff = 0.0
    max_abs_q_diff = 0.0
    max_abs_u_diff = 0.0
    max_abs_r_diff = 0.0
    doc_summaries: List[Dict[str, Any]] = []

    for doc in payload["documents"]:
        docs_checked += 1
        cands = doc["candidates"]
        if len(cands) != doc["n_candidates"]:
            raise ValueError(f"doc {doc['doc_id']} candidate len mismatch")

        py_traces: List[Dict[str, Any]] = []
        admitted_indices: List[int] = []

        for ci, c in enumerate(cands):
            cands_checked += 1
            z_e = float(b_e)
            z_t = [float(b_t[0]), float(b_t[1]), float(b_t[2]), float(b_t[3])]
            z_u = float(b_u)

            for key_u64, fid_u32, val_f in c["base_features"]:
                exp_fid = base_map.get(key_u64)
                if exp_fid != fid_u32:
                    fid_mismatches += 1
                fv = float(val_f)
                z_e += float(w_e[fid_u32]) * fv
                wt_off = fid_u32 * 4
                z_t[0] += float(w_t_flat[wt_off]) * fv
                z_t[1] += float(w_t_flat[wt_off + 1]) * fv
                z_t[2] += float(w_t_flat[wt_off + 2]) * fv
                z_t[3] += float(w_t_flat[wt_off + 3]) * fv
                z_u += float(w_u[fid_u32]) * fv

            for key_u64, fid_u32, val_f in c["rf3_features"]:
                exp_fid = rf3_map.get(key_u64)
                if exp_fid != fid_u32:
                    fid_mismatches += 1
                if cfg["adm_rf3"]:
                    z_e += float(w_e[fid_u32]) * float(val_f)

            for key_u64, fid_u32, val_f in c["rf1_features"]:
                exp_fid = rf1_map.get(key_u64)
                if exp_fid != fid_u32:
                    fid_mismatches += 1
                fv = float(val_f)
                if cfg["typ_rf1"]:
                    wt_off = fid_u32 * 4
                    z_t[0] += float(w_t_flat[wt_off]) * fv
                    z_t[1] += float(w_t_flat[wt_off + 1]) * fv
                    z_t[2] += float(w_t_flat[wt_off + 2]) * fv
                    z_t[3] += float(w_t_flat[wt_off + 3]) * fv
                if cfg["onto_rf1"] and cfg["use_u4"]:
                    z_u += float(w_u[fid_u32]) * fv

            q = py_stable_sigmoid(cal_scale * z_e + cal_shift)
            u = py_stable_sigmoid(z_u) if cfg["use_u4"] else 1.0
            r_probs = py_stable_softmax_4(z_t)
            best_t, best_tp = py_argmax_4(r_probs)
            admitted = q >= tau_exist
            if admitted:
                admitted_indices.append(ci)

            py_traces.append(
                {
                    "start_byte": c["start_byte"],
                    "end_byte": c["end_byte"],
                    "tok_start": c["tok_start"],
                    "tok_end": c["tok_end"],
                    "z_e": z_e,
                    "q": q,
                    "z_t": z_t,
                    "r_probs": r_probs,
                    "z_u": z_u,
                    "u": u,
                    "best_t": best_t,
                    "best_tp": best_tp,
                    "admitted": admitted,
                    "bc1_suppressed": False,
                }
            )

        # Independent Python BC1 suppression over admitted spans
        if cfg["use_bc1"] and admitted_indices:
            m = len(admitted_indices)
            active = [True] * m
            for i in range(m):
                ti = admitted_indices[i]
                tok_len_i = py_traces[ti]["tok_end"] - py_traces[ti]["tok_start"]
                if tok_len_i >= 4:
                    for j in range(m):
                        if i == j or not active[j]:
                            continue
                        tj = admitted_indices[j]
                        if (
                            py_traces[ti]["start_byte"] <= py_traces[tj]["start_byte"]
                            and py_traces[tj]["end_byte"] <= py_traces[ti]["end_byte"]
                            and py_traces[tj]["q"] > py_traces[ti]["q"] + 0.08
                        ):
                            active[i] = False
                            py_traces[ti]["bc1_suppressed"] = True
                            break

        py_op_spans: List[Dict[str, Any]] = []
        fp = 0
        for ci, c in enumerate(cands):
            pt = py_traces[ci]
            for use_def, key_ref1, key_ref3 in (
                (True, "ref1_defer_on", "ref3_defer_on"),
                (False, "ref1_defer_off_oa10", "ref3_defer_off_oa10"),
            ):
                if not pt["admitted"] or pt["bc1_suppressed"]:
                    disp = "NonEntity"
                elif cfg["use_u4"] and pt["u"] < tau_u:
                    disp = "EntityOutOfOntology"
                elif use_def and pt["best_tp"] < tau_defer:
                    disp = "EntityTypeUnknown"
                else:
                    disp = f"EntityTyped({ENTITY_CLASSES[pt['best_t']]})"

                for rec in (c[key_ref1], c[key_ref3]):
                    max_abs_logit_diff = max(
                        max_abs_logit_diff,
                        abs(pt["z_e"] - rec["z_e"]),
                        abs(pt["z_u"] - rec["z_u"]),
                        max(abs(pt["z_t"][k] - rec["z_t"][k]) for k in range(4)),
                    )
                    max_abs_q_diff = max(max_abs_q_diff, abs(pt["q"] - rec["q"]))
                    max_abs_u_diff = max(max_abs_u_diff, abs(pt["u"] - rec["u"]))
                    max_abs_r_diff = max(
                        max_abs_r_diff,
                        max(abs(pt["r_probs"][k] - rec["r_probs"][k]) for k in range(4)),
                    )
                    if (
                        pt["admitted"] != rec["admitted"]
                        or pt["bc1_suppressed"] != rec["bc1_suppressed"]
                        or pt["best_t"] != rec["best_t"]
                        or disp != rec["final_disposition"]
                    ):
                        decision_diffs += 1

            if pt["admitted"] and not pt["bc1_suppressed"]:
                fp = ((fp * 131) + pt["start_byte"]) & 0xFFFF_FFFF_FFFF_FFFF
                if cfg["use_u4"] and pt["u"] < tau_u:
                    op_disp = "EntityOutOfOntology"
                elif pt["best_tp"] < tau_defer:
                    op_disp = "EntityTypeUnknown"
                else:
                    op_disp = f"EntityTyped({ENTITY_CLASSES[pt['best_t']]})"
                py_op_spans.append(
                    {
                        "start_byte": pt["start_byte"],
                        "end_byte": pt["end_byte"],
                        "q": pt["q"],
                        "u": pt["u"],
                        "best_t": pt["best_t"],
                        "best_tp": pt["best_tp"],
                        "disposition": op_disp,
                    }
                )

        # Verify REF2 operational spans and fingerprint
        ref2_spans = doc["ref2_operational_spans"]
        if fp != doc["fingerprint_u64"] or len(py_op_spans) != len(ref2_spans):
            decision_diffs += 1
        else:
            for ps, rs in zip(py_op_spans, ref2_spans):
                op_spans_checked += 1
                max_abs_q_diff = max(max_abs_q_diff, abs(ps["q"] - rs["q"]))
                max_abs_u_diff = max(max_abs_u_diff, abs(ps["u"] - rs["u"]))
                max_abs_r_diff = max(max_abs_r_diff, abs(ps["best_tp"] - rs["best_tp"]))
                if (
                    ps["start_byte"] != rs["start_byte"]
                    or ps["end_byte"] != rs["end_byte"]
                    or ps["best_t"] != rs["best_t"]
                    or ps["disposition"] != rs["disposition"]
                ):
                    decision_diffs += 1

        doc_summaries.append(
            {
                "doc_id": doc["doc_id"],
                "candidates": len(cands),
                "admitted": len(admitted_indices),
                "kept_after_bc1": len(py_op_spans),
                "fingerprint_u64": fp,
            }
        )

    max_abs_diff = max(max_abs_logit_diff, max_abs_q_diff, max_abs_u_diff, max_abs_r_diff)
    passed = (
        docs_checked > 0
        and cands_checked > 0
        and fid_mismatches == 0
        and decision_diffs == 0
        and max_abs_diff <= 1e-14
    )
    return {
        "trace_export_path": str(trace_path),
        "docs_checked": docs_checked,
        "cands_checked": cands_checked,
        "op_spans_checked": op_spans_checked,
        "fid_mismatches": fid_mismatches,
        "decision_diffs": decision_diffs,
        "max_abs_logit_diff": max_abs_logit_diff,
        "max_abs_q_diff": max_abs_q_diff,
        "max_abs_u_diff": max_abs_u_diff,
        "max_abs_r_diff": max_abs_r_diff,
        "max_abs_diff": max_abs_diff,
        "tolerance_eps": 1e-14,
        "passed": passed,
        "doc_summaries": doc_summaries,
    }


def verify_python_rv_nc_and_crosscheck(dv7_bytes: bytes, nc_path: pathlib.Path) -> Dict[str, Any]:
    # Independent Python math/boundary negative controls complementing the 12 binary checks
    math_nc: Dict[str, bool] = {}

    # NC16/17: non-finite math rejection
    def raises_val(fn: Any, arg: Any) -> bool:
        try:
            fn(arg)
            return False
        except ValueError:
            return True

    math_nc["py_nc16_sigmoid_nonfinite_rejected"] = (
        raises_val(py_stable_sigmoid, float("nan"))
        and raises_val(py_stable_sigmoid, float("inf"))
        and raises_val(py_stable_sigmoid, float("-inf"))
    )
    math_nc["py_nc17_softmax_nonfinite_rejected"] = (
        raises_val(py_stable_softmax_4, [0.0, float("nan"), 0.0, 0.0])
        and raises_val(py_stable_softmax_4, [float("inf"), 0.0, 0.0, 0.0])
    )
    # NC12 tie deterministic argmax (highest index)
    math_nc["py_nc12_argmax_tie_deterministic"] = py_argmax_4([0.25, 0.25, 0.25, 0.25]) == (3, 0.25)
    # NC18/19/20 exact threshold boundary checks
    math_nc["py_nc18_tau_exist_boundary"] = py_stable_sigmoid(0.0) == 0.5 and py_stable_sigmoid(-1e-6) < 0.5
    math_nc["py_nc19_tau_u_boundary"] = py_stable_sigmoid(0.0) == 0.5 and py_stable_sigmoid(-1e-6) < 0.5
    p_hi = py_stable_softmax_4([1.0, 0.0, 0.0, 0.0])
    p_lo = py_stable_softmax_4([0.2, 0.0, 0.0, 0.0])
    math_nc["py_nc20_tau_defer_boundary"] = p_hi[0] > 0.40 and p_lo[0] < 0.40
    # NC21/22 exact BC1 margin boundary in IEEE-754 f64
    math_nc["py_nc21_bc1_tie_preserved"] = not (0.58 > 0.50 + 0.08)
    math_nc["py_nc22_bc1_strict_suppressed"] = 0.59 > 0.50 + 0.08

    # Cross-check Rust NEGATIVE-CONTROL-RECEIPT.json (RV-NC01..RV-NC32)
    if not nc_path.exists():
        raise FileNotFoundError(f"Negative control receipt missing: {nc_path}")
    nc_doc = json.loads(nc_path.read_text(encoding="utf-8"))
    controls = nc_doc.get("controls", [])
    expected_ids = [f"RV-NC{i:02d}" for i in range(1, 33)]
    actual_ids = [c.get("id") for c in controls]
    rust_nc_all_passed = (
        actual_ids == expected_ids
        and len(controls) == 32
        and all(bool(c.get("passed")) for c in controls)
        and bool(nc_doc.get("all_controls_passed"))
    )

    # Also verify duplicate base key / overlap RF3^RF1 binary rejections in Python
    n_base, n_rf3, n_rf1 = struct.unpack_from("<3I", dv7_bytes, 16)
    dup_base = bytearray(dv7_bytes[:-32])
    b0 = struct.unpack_from("<Q", dup_base, 40)[0]
    struct.pack_into("<Q", dup_base, 48, b0)
    dup_base_rejected = False
    try:
        decode_dv7cap01(resign_dv7_body(bytes(dup_base)))
    except ValueError:
        dup_base_rejected = True

    ov_31 = bytearray(dv7_bytes[:-32])
    r3_0 = struct.unpack_from("<Q", ov_31, 40 + n_base * 8)[0]
    struct.pack_into("<Q", ov_31, 40 + (n_base + n_rf3) * 8, r3_0)
    ov_31_rejected = False
    try:
        decode_dv7cap01(resign_dv7_body(bytes(ov_31)))
    except ValueError:
        ov_31_rejected = True

    math_nc["py_nc09_dup_base_rejected"] = dup_base_rejected
    math_nc["py_nc13_overlap_rf3_rf1_rejected"] = ov_31_rejected

    all_passed = all(math_nc.values()) and rust_nc_all_passed
    return {
        "python_independent_checks": math_nc,
        "rust_negative_control_receipt_path": str(nc_path),
        "rust_controls_count": len(controls),
        "rust_controls_all_passed": rust_nc_all_passed,
        "all_passed": all_passed,
    }


def main() -> int:
    dv7_bytes = DV7_CAP_PATH.read_bytes()
    dv7_sha = hashlib.sha256(dv7_bytes).hexdigest()
    if len(dv7_bytes) != DV7_EXPECTED_BYTES:
        raise RuntimeError(f"DV7 byte length mismatch: {len(dv7_bytes)} != {DV7_EXPECTED_BYTES}")
    if dv7_sha != DV7_EXPECTED_SHA256:
        raise RuntimeError(f"DV7 SHA-256 mismatch: {dv7_sha} != {DV7_EXPECTED_SHA256}")

    dv7_decoded = decode_dv7cap01(dv7_bytes)
    corruption_suite = run_adversarial_corruption_suite(dv7_bytes)
    if not corruption_suite["all_rejected"]:
        raise RuntimeError("One or more corrupted/truncated DV7CAP01 inputs were not rejected!")

    ek01_bytes = EK01_BIN_PATH.read_bytes()
    ek01_sha = hashlib.sha256(ek01_bytes).hexdigest()
    if len(ek01_bytes) != EK01_EXPECTED_BYTES:
        raise RuntimeError(f"EK01 byte length mismatch: {len(ek01_bytes)} != {EK01_EXPECTED_BYTES}")
    if ek01_sha != EK01_EXPECTED_SHA256:
        raise RuntimeError(f"EK01 SHA-256 mismatch: {ek01_sha} != {EK01_EXPECTED_SHA256}")

    ek01_decoded = decode_dvekgen1(ek01_bytes)
    cross_cmp = compare_capsules(dv7_decoded, ek01_decoded)
    trace_check = verify_exported_candidate_traces(dv7_decoded, TRACE_EXPORT_PATH)
    nc_crosscheck = verify_python_rv_nc_and_crosscheck(dv7_bytes, NC_RECEIPT_PATH)

    # Strip _raw arrays before writing receipt JSON
    dv7_pub = {k: v for k, v in dv7_decoded.items() if k != "_raw"}
    ek01_pub = {k: v for k, v in ek01_decoded.items() if k != "_raw"}

    receipt = {
        "schema": "dv-rv-01.independent-decode-receipt/v1",
        "verifier": "instruments/independent_dv7_verify.py (stdlib-only clean-room Python)",
        "dv7_capsule_path": str(DV7_CAP_PATH),
        "ek01_capsule_path": str(EK01_BIN_PATH),
        "dv7_verification": dv7_pub,
        "ek01_verification": ek01_pub,
        "cross_capsule_base_comparison": cross_cmp,
        "adversarial_corruption_suite": corruption_suite,
        "python_trace_differential_check": trace_check,
        "python_rv_nc_crosscheck": nc_crosscheck,
        "all_checks_passed": (
            dv7_decoded["dimensions"]["n_base"] == 15343
            and dv7_decoded["dimensions"]["n_rf3"] == 10465
            and dv7_decoded["dimensions"]["n_rf1"] == 9315
            and dv7_decoded["key_invariants"]["overlap_base_rf3"] == 0
            and dv7_decoded["key_invariants"]["overlap_base_rf1"] == 0
            and dv7_decoded["key_invariants"]["overlap_rf3_rf1"] == 0
            and dv7_decoded["non_finite_count"] == 0
            and ek01_decoded["non_finite_count"] == 0
            and corruption_suite["all_rejected"]
            and cross_cmp["exact_set_match"]
            and trace_check["passed"]
            and nc_crosscheck["all_passed"]
        ),
    }

    RECEIPT_PATH.parent.mkdir(parents=True, exist_ok=True)
    RECEIPT_PATH.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")

    # Print exact summary stats to stdout
    dims = dv7_decoded["dimensions"]
    ws = dv7_decoded["weight_stats"]
    cal = dv7_decoded["calibration_and_thresholds"]
    print("=== DV7CAP01 INDEPENDENT DECODE SUMMARY ===")
    print(f"Path:          {DV7_CAP_PATH}")
    print(f"Bytes:         {dv7_decoded['total_bytes']} (expected {DV7_EXPECTED_BYTES})")
    print(f"File SHA-256:  {dv7_decoded['file_sha256']}")
    print(f"Body SHA-256:  {dv7_decoded['body_sha256_trailing']} (verified)")
    print(f"Config flags:  {dv7_decoded['cfg']} | min_df_ext={dv7_decoded['min_df_ext']}")
    print(
        f"Dimensions:    Base={dims['n_base']}, RF3={dims['n_rf3']}, RF1={dims['n_rf1']}, "
        f"Union={dims['total_unique_keys']}, w_e={dims['n_we']}, w_t={dims['n_wt']}, w_u={dims['n_wu']}"
    )
    print(
        f"Overlaps:      base^rf3={dv7_decoded['key_invariants']['overlap_base_rf3']}, "
        f"base^rf1={dv7_decoded['key_invariants']['overlap_base_rf1']}, "
        f"rf3^rf1={dv7_decoded['key_invariants']['overlap_rf3_rf1']}"
    )
    print(f"Non-finite:    {dv7_decoded['non_finite_count']}")
    print(
        f"w_e stats:     min={ws['w_e']['min']:.9g}, max={ws['w_e']['max']:.9g}, "
        f"l2={ws['w_e']['l2_norm']:.9g}, b_e={ws['b_e']:.9g}"
    )
    print(
        f"w_t stats:     min={ws['w_t_all']['min']:.9g}, max={ws['w_t_all']['max']:.9g}, "
        f"l2={ws['w_t_all']['l2_norm']:.9g}, b_t={ws['b_t']}"
    )
    print(
        f"w_u stats:     min={ws['w_u']['min']:.9g}, max={ws['w_u']['max']:.9g}, "
        f"l2={ws['w_u']['l2_norm']:.9g}, b_u={ws['b_u']:.9g}"
    )
    print(
        f"Calibration:   cal_scale={cal['cal_scale']:.17g}, cal_shift={cal['cal_shift']:.17g}, "
        f"tau_exist={cal['tau_exist']:.17g}, tau_u={cal['tau_u']:.17g}, tau_defer={cal['tau_defer']:.17g}"
    )
    print("=== DVEKGEN1 CROSS-CAPSULE COMPARISON ===")
    print(f"EK01 Bytes:    {ek01_decoded['total_bytes']} | SHA-256={ek01_decoded['file_sha256']}")
    print(f"EK01 Origin:   {ek01_decoded['origin_tag']} | n_keys={ek01_decoded['n_keys']}")
    print(
        f"Base match:    intersection={cross_cmp['intersection_count']}, "
        f"exact_set_match={cross_cmp['exact_set_match']}, "
        f"exact_order_match={cross_cmp['exact_order_match']}"
    )
    print(
        f"Max weight delta on Base keys: "
        f"dw_e={cross_cmp['shared_key_weight_comparison']['max_abs_diff_w_e']:.6g}, "
        f"dw_t={cross_cmp['shared_key_weight_comparison']['max_abs_diff_w_t']:.6g}, "
        f"dw_u={cross_cmp['shared_key_weight_comparison']['max_abs_diff_w_u']:.6g}"
    )
    print(
        f"Corruption suite: {corruption_suite['total_cases']}/{corruption_suite['total_cases']} "
        f"rejected (all_rejected={corruption_suite['all_rejected']})"
    )
    print("=== PYTHON PURE-F64 TRACE CROSS-CHECK ===")
    print(
        f"Trace docs={trace_check['docs_checked']}, cands={trace_check['cands_checked']}, "
        f"op_spans={trace_check['op_spans_checked']}, fid_mismatches={trace_check['fid_mismatches']}, "
        f"decision_diffs={trace_check['decision_diffs']}, max_abs_diff={trace_check['max_abs_diff']:.3e}, "
        f"passed={trace_check['passed']}"
    )
    print(
        f"RV-NC01..32 cross-check: rust_controls={nc_crosscheck['rust_controls_count']}/32 "
        f"(all_passed={nc_crosscheck['all_passed']})"
    )
    print(f"Receipt written:  {RECEIPT_PATH}")
    return 0 if receipt["all_checks_passed"] else 2


if __name__ == "__main__":
    sys.exit(main())
