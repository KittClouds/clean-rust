#!/usr/bin/env python3
"""CR-01A anatomy probe for the inherited Casting verifier path.

Runs each responsibility of the inherited decode-and-compare path as a separate,
timed phase, so the verifier's cost is attributed by measurement. It imports the
inherited verifier unmodified from scripts/casting-v01-reference and does not
change any inherited file. Progress is appended to a JSONL log, flushed after
every phase, so a failed run still shows the phase where it stopped.

Run with:  python -I scripts/assayer_anatomy_probe.py <v1> <v2> --label X --out Y --log Z
"""
from __future__ import annotations

import argparse
import ctypes
import gc
import hashlib
import json
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / "casting-v01-reference"))
import verify_casting_representation as V  # noqa: E402  inherited decoder, unmodified
import verify_refinery_snapshot as R  # noqa: E402  inherited v1 check, unmodified


class _ProcessMemoryCounters(ctypes.Structure):
    _fields_ = [
        ("cb", ctypes.c_uint32),
        ("PageFaultCount", ctypes.c_uint32),
        ("PeakWorkingSetSize", ctypes.c_size_t),
        ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
        ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t),
        ("PeakPagefileUsage", ctypes.c_size_t),
        ("PrivateUsage", ctypes.c_size_t),
    ]


_KERNEL32 = ctypes.WinDLL("kernel32", use_last_error=True)
_PSAPI = ctypes.WinDLL("psapi", use_last_error=True)
_KERNEL32.GetCurrentProcess.restype = ctypes.c_void_p
_KERNEL32.GetCurrentProcess.argtypes = []
_PSAPI.GetProcessMemoryInfo.restype = ctypes.c_int
_PSAPI.GetProcessMemoryInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(_ProcessMemoryCounters), ctypes.c_uint32]


def memory_mib() -> dict:
    counters = _ProcessMemoryCounters()
    counters.cb = ctypes.sizeof(counters)
    ok = _PSAPI.GetProcessMemoryInfo(_KERNEL32.GetCurrentProcess(), ctypes.byref(counters), counters.cb)
    if not ok:
        raise OSError(ctypes.get_last_error(), "GetProcessMemoryInfo failed")
    mib = 1024 * 1024
    return {
        "working_set_mib": round(counters.WorkingSetSize / mib, 1),
        "peak_working_set_mib": round(counters.PeakWorkingSetSize / mib, 1),
        "private_mib": round(counters.PrivateUsage / mib, 1),
    }


class Progress:
    def __init__(self, log: Path) -> None:
        log.parent.mkdir(parents=True, exist_ok=True)
        self.log = log.open("w", encoding="utf-8")
        self.rows: list[dict] = []
        self._wall = time.perf_counter()
        self._cpu = time.process_time()

    def phase(self, name: str, **fields) -> None:
        wall, cpu = time.perf_counter(), time.process_time()
        row = {"phase": name, "wall_s": round(wall - self._wall, 3),
               "cpu_s": round(cpu - self._cpu, 3), **memory_mib(), **fields}
        self.rows.append(row)
        self.log.write(json.dumps(row, sort_keys=True) + "\n")
        self.log.flush()
        self._wall, self._cpu = wall, cpu


def profile(v1_path: Path, v2_path: Path, progress: Progress) -> dict:
    v1_raw = v1_path.read_bytes()
    progress.phase("read_v1", bytes=len(v1_raw))
    v2_raw = v2_path.read_bytes()
    progress.phase("read_v2", bytes=len(v2_raw))
    v1_sha = hashlib.sha256(v1_raw).hexdigest()
    progress.phase("sha256_v1_whole", bytes=len(v1_raw))
    hashlib.sha256(v2_raw).digest()
    progress.phase("sha256_v2_whole", bytes=len(v2_raw))

    meta_len = int.from_bytes(v1_raw[12:20], "little")
    state_len = int.from_bytes(v1_raw[20:28], "little")
    meta_bytes = v1_raw[156:156 + meta_len]
    state_bytes = v1_raw[156 + meta_len:156 + meta_len + state_len]
    hashlib.sha256(meta_bytes).digest()
    hashlib.sha256(state_bytes).digest()
    progress.phase("sha256_v1_sections", meta_bytes=len(meta_bytes), state_bytes=len(state_bytes))

    R.blake3_32(meta_bytes)
    progress.phase("blake3_v1_metadata_pass", bytes=len(meta_bytes))
    R.blake3_32(state_bytes)
    progress.phase("blake3_v1_state_pass", bytes=len(state_bytes))

    meta1 = json.loads(meta_bytes)
    state1 = json.loads(state_bytes)
    progress.phase("json_loads_v1_state_and_meta", bytes=len(state_bytes))
    n1 = len(state1["external_ids"])
    R.validate_postings(state1, n1)
    progress.phase("v1_validate_postings")
    R.validate_positions(state1, n1)
    progress.phase("v1_validate_positions")
    v1_state_hash = V.canonical_sha256(state1)
    progress.phase("v1_canonical_hash_state")
    v1_meta_hash = V.canonical_sha256(meta1)
    progress.phase("v1_canonical_hash_meta")
    del state1
    gc.collect()
    progress.phase("v1_state_released")

    meta2, state2, _anatomy = V.decode_v2(v2_raw, deep_validate=False)
    progress.phase("v2_decode_structural", bytes=len(v2_raw))
    n2 = len(state2["external_ids"])
    R.validate_postings(state2, n2)
    progress.phase("v2_validate_postings")
    R.validate_positions(state2, n2)
    progress.phase("v2_validate_positions")
    v2_state_hash = V.canonical_sha256(state2)
    progress.phase("v2_canonical_hash_state")
    v2_meta_hash = V.canonical_sha256(meta2)
    progress.phase("v2_canonical_hash_meta")

    return {
        "v1_artifact_sha256": v1_sha,
        "documents": n2,
        "canonical_metadata_sha256_v1": v1_meta_hash,
        "canonical_metadata_sha256_v2": v2_meta_hash,
        "canonical_computational_state_sha256_v1": v1_state_hash,
        "canonical_computational_state_sha256_v2": v2_state_hash,
        "metadata_equal": v1_meta_hash == v2_meta_hash,
        "state_equal": v1_state_hash == v2_state_hash,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("v1", type=Path)
    parser.add_argument("v2", type=Path)
    parser.add_argument("--label", required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--log", type=Path, required=True)
    args = parser.parse_args()
    progress = Progress(args.log)
    result = profile(args.v1, args.v2, progress)
    summary = {"label": args.label, "phases": progress.rows, **result}
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(summary, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({k: summary[k] for k in ("label", "metadata_equal", "state_equal", "documents")}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
