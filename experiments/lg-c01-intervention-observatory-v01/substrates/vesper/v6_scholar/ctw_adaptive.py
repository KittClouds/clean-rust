"""C14-01: Surgical Rust CTW Bridge (ctw_core_rs, <= 1e-12 parity) + Luz's Adaptive Mirror.

Adaptive Mirror (Challenge 4):
  L_adaptive(doc) = min(L_flat(doc), L_spine(doc) + L_fiber(doc) + L_overhead(doc)) + L_selector
Officially decouples compact Adaptive storage from CADENCE-00 semantic reasoning.
"""

from __future__ import annotations

import ctypes
import time
from pathlib import Path
from typing import Any, Dict, Optional, Sequence

import numpy as np

from substrates.vesper.v5_contact.anamnesis00 import binary_ctw_bits

_DLL_PATH = Path(__file__).resolve().parent / "ctw_core_rs" / "target" / "release" / "ctw_core_rs.dll"


def _load_rs_lib() -> Optional[ctypes.CDLL]:
    if not _DLL_PATH.exists():
        return None
    try:
        lib = ctypes.CDLL(str(_DLL_PATH))
        lib.ctw_bits_flat.argtypes = [ctypes.POINTER(ctypes.c_uint8), ctypes.c_size_t, ctypes.c_size_t]
        lib.ctw_bits_flat.restype = ctypes.c_double
        return lib
    except Exception:
        return None


_RS_LIB = _load_rs_lib()


def ctw_bits_fast(bits_u8: Sequence[int] | np.ndarray, depth: int = 8) -> float:
    """Compute exact CTW code length via ctw_core_rs if available, with clean pure-Python fallback."""
    arr = np.ascontiguousarray(bits_u8, dtype=np.uint8)
    if _RS_LIB is not None and arr.size > 0:
        ptr = arr.ctypes.data_as(ctypes.POINTER(ctypes.c_uint8))
        return float(_RS_LIB.ctw_bits_flat(ptr, int(arr.size), int(depth)))
    return float(binary_ctw_bits(arr.tolist(), depth=depth))


def rust_dll_available() -> bool:
    return _RS_LIB is not None


def evaluate_adaptive_mirror_chunk(docs: Sequence[str], max_bytes: int = 32768, depth: int = 8) -> Dict[str, Any]:
    """Compare Always-Flat vs Always-Bifocal vs Luz's Adaptive Mirror on held-out text bytes."""
    blob = "\n".join(docs).encode("utf-8", errors="ignore")[:max_bytes]
    if len(blob) < 512:
        return {"bytes": len(blob), "insufficient": True}
    arr_u8 = np.frombuffer(blob, dtype=np.uint8)
    bits_flat = np.unpackbits(arr_u8)
    l_flat = ctw_bits_fast(bits_flat, depth=depth)

    lower_blob = blob.lower()
    arr_low = np.frombuffer(lower_blob, dtype=np.uint8)
    bits_spine = np.unpackbits(arr_low)
    l_spine = ctw_bits_fast(bits_spine, depth=depth)

    case_mask = ((arr_u8 >= 65) & (arr_u8 <= 90)) | ((arr_u8 >= 97) & (arr_u8 <= 122))
    case_bits = ((arr_u8[case_mask] >= 65) & (arr_u8[case_mask] <= 90)).astype(np.uint8)
    l_fiber = ctw_bits_fast(case_bits, depth=depth) if case_bits.size > 0 else 0.0

    # Explicit side-info overhead (16 bits * 26 case pairs + 16 bits framing per 1024 B + non-ASCII escape bits)
    l_overhead = 26.0 * 16.0 + float(max(1, len(blob) // 1024)) * 16.0 + float(np.sum(arr_u8 >= 128)) * 2.0
    l_bifocal_total = l_spine + l_fiber + l_overhead

    # Adaptive Mirror: selector emits 1 bit + chooses min(flat, bifocal_total)
    l_selector = 1.0
    chose_bifocal = l_bifocal_total < l_flat
    l_adaptive = min(l_flat, l_bifocal_total) + l_selector

    return {
        "bytes_audited": int(len(blob)),
        "L_flat_bits": round(l_flat, 4),
        "L_bifocal_total_bits": round(l_bifocal_total, 4),
        "L_adaptive_bits": round(l_adaptive, 4),
        "chosen_arm": "BIFOCAL" if chose_bifocal else "FLAT",
        "adaptive_vs_always_bifocal_saved_bits": round(l_bifocal_total - l_adaptive, 4),
        "adaptive_vs_always_flat_delta_bits": round(l_adaptive - l_flat, 4),
    }
