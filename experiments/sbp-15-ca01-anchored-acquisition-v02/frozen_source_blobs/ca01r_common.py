#!/usr/bin/env python3
"""CA-1R Shared GF(2) instruments, Win32 0x4000 priority & K32GetProcessMemoryInfo monitor, PCG64 streams."""

from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import ctypes
import gzip
import hashlib
import json
import os
import threading
import time
from ctypes import wintypes
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Sequence, Tuple

import numpy as np

CAMPAIGN = "sbp-15-ca01-anchored-acquisition-v02"
SRC_DIR = Path(__file__).resolve().parent
EXP_ROOT = SRC_DIR.parent
V01_ROOT = EXP_ROOT.parent / "sbp-15-ca01-anchored-acquisition-v01"

DEV_SEEDS: Tuple[int, ...] = (8111, 8222, 8333)
DEV_EPS_PER_SEED_FAM = 4  # 60 DEV episodes

EVAL_FAMILIES: Tuple[Tuple[str, int], ...] = (
    ("F1", 77101),
    ("F2", 78202),
    ("F3", 79303),
    ("F4", 80404),
    ("F5", 81505),
)
EVAL_EPISODES_PER_FAM = 24  # 120 EVAL episodes

MAX_JSON_BYTES = 2 * 1024 * 1024
BELOW_NORMAL_PRIORITY_CLASS = 0x00004000


def utc_now() -> str:
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def file_sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def json_sha256(obj: Any) -> str:
    s = json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=True).encode("utf-8")
    return hashlib.sha256(s).hexdigest()


def sha256_seed(split: str, family: str, seed: int, episode: int, world: str, stream: str) -> int:
    payload = json.dumps(
        [CAMPAIGN, str(split), str(family), int(seed), int(episode), str(world), str(stream)],
        separators=(",", ":"),
        ensure_ascii=True,
    ).encode("utf-8")
    return int.from_bytes(hashlib.sha256(payload).digest()[:8], "big")


def pcg64_rng(split: str, family: str, seed: int, episode: int, world: str, stream: str) -> np.random.Generator:
    return np.random.Generator(np.random.PCG64(sha256_seed(split, family, seed, episode, world, stream)))


# ---------------------------------------------------------------------------
# Certified Win32 Priority (0x4000) & Physical Memory Monitor
# ---------------------------------------------------------------------------

class _PROCESS_MEMORY_COUNTERS(ctypes.Structure):
    _fields_ = [
        ("cb", wintypes.DWORD),
        ("PageFaultCount", wintypes.DWORD),
        ("PeakWorkingSetSize", ctypes.c_size_t),
        ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
        ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t),
        ("PeakPagefileUsage", ctypes.c_size_t),
    ]


class _MEMORYSTATUSEX(ctypes.Structure):
    _fields_ = [
        ("dwLength", wintypes.DWORD),
        ("dwMemoryLoad", wintypes.DWORD),
        ("ullTotalPhys", ctypes.c_ulonglong),
        ("ullAvailPhys", ctypes.c_ulonglong),
        ("ullTotalPageFile", ctypes.c_ulonglong),
        ("ullAvailPageFile", ctypes.c_ulonglong),
        ("ullTotalVirtual", ctypes.c_ulonglong),
        ("ullAvailVirtual", ctypes.c_ulonglong),
        ("ullAvailExtendedVirtual", ctypes.c_ulonglong),
    ]


def _win32_k32() -> Any:
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.GetCurrentProcess.restype = wintypes.HANDLE
    k32.SetPriorityClass.argtypes = [wintypes.HANDLE, wintypes.DWORD]
    k32.SetPriorityClass.restype = wintypes.BOOL
    k32.GetPriorityClass.argtypes = [wintypes.HANDLE]
    k32.GetPriorityClass.restype = wintypes.DWORD
    k32.K32GetProcessMemoryInfo.argtypes = [wintypes.HANDLE, ctypes.POINTER(_PROCESS_MEMORY_COUNTERS), wintypes.DWORD]
    k32.K32GetProcessMemoryInfo.restype = wintypes.BOOL
    k32.GlobalMemoryStatusEx.argtypes = [ctypes.POINTER(_MEMORYSTATUSEX)]
    k32.GlobalMemoryStatusEx.restype = wintypes.BOOL
    return k32


def enforce_cpu_priority_and_limits() -> Dict[str, Any]:
    os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
    for var in ("OMP_NUM_THREADS", "MKL_NUM_THREADS", "OPENBLAS_NUM_THREADS", "NUMEXPR_NUM_THREADS"):
        os.environ[var] = "2"
    prio_set = False
    observed_prio = "unknown"
    if os.name == "nt":
        try:
            k32 = _win32_k32()
            h = k32.GetCurrentProcess()
            prio_set = bool(k32.SetPriorityClass(h, BELOW_NORMAL_PRIORITY_CLASS))
            observed_prio = hex(int(k32.GetPriorityClass(h)))
        except Exception:
            prio_set = False
    return {
        "cuda_visible_devices": os.environ["CUDA_VISIBLE_DEVICES"],
        "threads": 2,
        "below_normal_0x4000_set": prio_set,
        "observed_priority_hex": observed_prio,
    }


def memory_snapshot() -> Dict[str, float]:
    rss_mib = 0.0
    peak_rss_mib = 0.0
    avail_gib = 0.0
    if os.name == "nt":
        k32 = _win32_k32()
        h = k32.GetCurrentProcess()
        pmc = _PROCESS_MEMORY_COUNTERS()
        pmc.cb = ctypes.sizeof(_PROCESS_MEMORY_COUNTERS)
        if k32.K32GetProcessMemoryInfo(h, ctypes.byref(pmc), pmc.cb):
            rss_mib = pmc.WorkingSetSize / (1024.0 * 1024.0)
            peak_rss_mib = pmc.PeakWorkingSetSize / (1024.0 * 1024.0)
        ms = _MEMORYSTATUSEX()
        ms.dwLength = ctypes.sizeof(_MEMORYSTATUSEX)
        if k32.GlobalMemoryStatusEx(ctypes.byref(ms)):
            avail_gib = ms.ullAvailPhys / (1024.0 ** 3)
    return {"rss_mib": round(rss_mib, 2), "peak_rss_mib": round(peak_rss_mib, 2), "avail_gib": round(avail_gib, 3)}


class ResourceMonitor:
    def __init__(self, label: str) -> None:
        self.label = label
        self._stop = threading.Event()
        self._t: Optional[threading.Thread] = None
        self.max_rss_mib = 0.0
        self.win32_peak_rss_mib = 0.0
        self.min_avail_gib = 999.0
        self.samples = 0
        self.breach: Optional[str] = None
        self.start_snap: Dict[str, float] = {}
        self.end_snap: Dict[str, float] = {}

    def _record_snap(self) -> Dict[str, float]:
        snap = memory_snapshot()
        self.samples += 1
        if snap["rss_mib"] > self.max_rss_mib:
            self.max_rss_mib = snap["rss_mib"]
        if snap["peak_rss_mib"] > self.win32_peak_rss_mib:
            self.win32_peak_rss_mib = snap["peak_rss_mib"]
        if snap["avail_gib"] < self.min_avail_gib:
            self.min_avail_gib = snap["avail_gib"]
        if snap["peak_rss_mib"] > 2048.0:
            self.breach = f"RSS peak exceeded 2048 MiB: {snap['peak_rss_mib']}"
        if snap["avail_gib"] < 2.0:
            self.breach = f"Host avail below 2 GiB: {snap['avail_gib']}"
        return snap

    def _run(self) -> None:
        while not self._stop.is_set():
            self._record_snap()
            self._stop.wait(0.5)

    def start(self) -> "ResourceMonitor":
        self.start_snap = self._record_snap()
        self._t = threading.Thread(target=self._run, daemon=True)
        self._t.start()
        return self

    def stop(self) -> Dict[str, Any]:
        self._stop.set()
        if self._t is not None:
            self._t.join(timeout=2.0)
        self.end_snap = self._record_snap()
        if self.breach is not None:
            raise RuntimeError(f"Resource threshold violated in {self.label}: {self.breach}")
        return {
            "label": self.label,
            "measurement_basis": "win32_K32GetProcessMemoryInfo_high_water_plus_0.5s_sampling",
            "startup": self.start_snap,
            "termination": self.end_snap,
            "max_sampled_rss_mib": round(self.max_rss_mib, 2),
            "os_peak_working_set_mib": round(self.win32_peak_rss_mib, 2),
            "min_avail_gib": round(self.min_avail_gib, 3),
            "samples": self.samples,
            "breach": self.breach,
        }


# ---------------------------------------------------------------------------
# IO / Ledger Helpers
# ---------------------------------------------------------------------------

def write_json_checked(path: Path, payload: Any) -> int:
    txt = json.dumps(payload, indent=2, sort_keys=True, ensure_ascii=True) + "\n"
    raw = txt.encode("utf-8")
    if len(raw) > MAX_JSON_BYTES:
        raise ValueError(f"{path.name} exceeds 2 MiB JSON cap: {len(raw)} B")
    path.write_bytes(raw)
    return len(raw)


def write_jsonl(path: Path, rows: Iterable[Dict[str, Any]]) -> None:
    lines = [json.dumps(r, sort_keys=True, separators=(",", ":"), ensure_ascii=True) + "\n" for r in rows]
    path.write_text("".join(lines), encoding="utf-8")


def append_jsonl(path: Path, row: Dict[str, Any]) -> None:
    line = json.dumps(row, sort_keys=True, separators=(",", ":"), ensure_ascii=True) + "\n"
    with path.open("a", encoding="utf-8") as fh:
        fh.write(line)


def write_jsonl_gz(path: Path, rows: Iterable[Dict[str, Any]]) -> None:
    with gzip.open(path, "wt", encoding="utf-8") as gz:
        for r in rows:
            gz.write(json.dumps(r, sort_keys=True, separators=(",", ":"), ensure_ascii=True) + "\n")


def append_exposure_ledger(stage: str, world: str, split: str, seeds: Sequence[int], note: str) -> None:
    append_jsonl(EXP_ROOT / "EXPOSURE-LEDGER.jsonl", {"ts_utc": utc_now(), "stage": stage, "world": world, "split": split, "seeds": list(seeds), "note": note})


def append_resource_ledger(stage: str, elapsed_s: float, env: Dict[str, Any], mon: Dict[str, Any], details: Optional[Dict[str, Any]] = None) -> None:
    append_jsonl(EXP_ROOT / "COMPLETE-RESOURCE-LEDGER.jsonl", {"ts_utc": utc_now(), "stage": stage, "elapsed_s": round(elapsed_s, 4), "env": env, "monitor": mon, "details": details or {}})


def update_results_section(section: str, data: Any) -> None:
    p = EXP_ROOT / "RESULTS.json"
    cur = json.loads(p.read_text(encoding="utf-8")) if p.exists() else {"campaign": CAMPAIGN, "qualification": "HOLD"}
    cur[section] = data
    write_json_checked(p, cur)


# ---------------------------------------------------------------------------
# GF(2) Lexicographic Matrix & Vector Encodings + Independent References
# ---------------------------------------------------------------------------

def mat_to_rows(m: int, d: int) -> List[List[int]]:
    return [[(m >> ((d - 1 - i) * d + (d - 1 - j))) & 1 for j in range(d)] for i in range(d)]


def rows_to_mat(rows: Sequence[Sequence[int]], d: int) -> int:
    m = 0
    for i in range(d):
        for j in range(d):
            if rows[i][j] & 1:
                m |= (1 << ((d - 1 - i) * d + (d - 1 - j)))
    return m


def vec_to_bits(vec: Sequence[int], d: int) -> int:
    v = 0
    for j in range(d):
        if vec[j] & 1:
            v |= (1 << (d - 1 - j))
    return v


def identity_mat(d: int) -> int:
    return rows_to_mat([[1 if i == j else 0 for j in range(d)] for i in range(d)], d)


def ref_b_apply(m: int, x: int, d: int) -> int:
    M = mat_to_rows(m, d)
    xv = tuple((x >> (d - 1 - j)) & 1 for j in range(d))
    yv = [sum(M[i][j] & xv[j] for j in range(d)) & 1 for i in range(d)]
    return vec_to_bits(yv, d)


def ref_b_matmul(a: int, b: int, d: int) -> int:
    A = mat_to_rows(a, d)
    B = mat_to_rows(b, d)
    C = [[sum(A[i][k] & B[k][j] for k in range(d)) & 1 for j in range(d)] for i in range(d)]
    return rows_to_mat(C, d)


def ref_b_rank_and_inv(m: int, d: int) -> Tuple[int, Optional[int]]:
    aug = [mat_to_rows(m, d)[i][:] + [1 if i == j else 0 for j in range(d)] for i in range(d)]
    rank = 0; col = 0
    while rank < d and col < d:
        piv = next((r for r in range(rank, d) if aug[r][col] == 1), None)
        if piv is not None:
            aug[rank], aug[piv] = aug[piv], aug[rank]
            for r in range(d):
                if r != rank and aug[r][col] == 1:
                    for c in range(2 * d):
                        aug[r][c] ^= aug[rank][c]
            rank += 1
        col += 1
    if rank < d:
        return rank, None
    return rank, rows_to_mat([aug[i][d:] for i in range(d)], d)


def ref_b_inv(m: int, d: int) -> int:
    rk, inv = ref_b_rank_and_inv(m, d)
    if rk < d or inv is None:
        raise ValueError(f"Singular matrix {m}")
    return inv


def ref_a_solve_constraints(pairs: Sequence[Tuple[int, int]], d: int) -> Dict[str, Any]:
    basis: Dict[int, Tuple[int, int]] = {}
    consistent = True
    for x, y in pairs:
        xc = int(x) & ((1 << d) - 1)
        yc = int(y) & ((1 << d) - 1)
        while xc:
            msb = xc.bit_length() - 1
            if msb in basis:
                bx, by = basis[msb]; xc ^= bx; yc ^= by
            else:
                basis[msb] = (xc, yc); break
        else:
            if yc != 0:
                consistent = False
    if not consistent:
        return {"consistent": False, "input_rank": len(basis), "unique_mat": None, "basis": basis}
    pivs = sorted(basis.keys(), reverse=True)
    for ph in pivs:
        bxh, byh = basis[ph]
        for pl in pivs:
            if pl < ph and ((bxh >> pl) & 1):
                bxl, byl = basis[pl]; bxh ^= bxl; byh ^= byl
        basis[ph] = (bxh, byh)
    row_sol = [[0] * d for _ in range(d)]
    for bp, (_, by) in basis.items():
        j = d - 1 - bp
        for i in range(d):
            row_sol[i][j] = (by >> (d - 1 - i)) & 1
    return {
        "consistent": True,
        "input_rank": len(basis),
        "basis": basis,
        "unique_mat": rows_to_mat(row_sol, d) if len(basis) == d else None,
    }


_GL_CACHE: Dict[int, Tuple[int, ...]] = {}
_ACTION_CACHE: Dict[int, Dict[int, Tuple[int, ...]]] = {}


def enumerate_gl(d: int) -> Tuple[int, ...]:
    if d in _GL_CACHE:
        return _GL_CACHE[d]
    gl: List[int] = []
    actions: Dict[int, Tuple[int, ...]] = {}
    for m in range(1 << (d * d)):
        imgs = tuple(ref_b_apply(m, x, d) for x in range(1 << d))
        actions[m] = imgs
        if imgs[0] == 0 and len(set(imgs[1:])) == (1 << d) - 1:
            gl.append(m)
    _GL_CACHE[d] = tuple(gl)
    _ACTION_CACHE[d] = actions
    return _GL_CACHE[d]


def ref_c_compatible_set(pairs: Sequence[Tuple[int, int]], d: int, invertible_only: bool = True) -> List[int]:
    gl = enumerate_gl(d)
    acts = _ACTION_CACHE[d]
    cands = gl if invertible_only else tuple(range(1 << (d * d)))
    return [m for m in cands if all(acts[m][x] == y for x, y in pairs)]


def ref_c_query_decision(compat: Sequence[int], qx: int, d: int) -> Tuple[str, Optional[int], List[int]]:
    if not compat:
        return "contradiction", None, []
    enumerate_gl(d)
    acts = _ACTION_CACHE[d]
    outs = sorted({acts[m][qx] for m in compat})
    if len(outs) == 1:
        return "identifiable", outs[0], outs
    return "ambiguous", None, outs


def schedule_basis(family: str, d: int, rng: Any) -> List[int]:
    if family == "F1":
        return [1 << (d - 1 - i) for i in range(d)]
    if family == "F2":
        return [1 << i for i in range(d)]
    all_nz = list(range(1, 1 << d))
    if family == "F3":
        gl = enumerate_gl(d)
        m = int(gl[int(rng.integers(0, len(gl)))])
        rows = mat_to_rows(m, d)
        return [vec_to_bits([rows[i][j] for i in range(d)], d) for j in range(d)]
    perm = rng.permutation(len(all_nz))
    shuffled = [all_nz[int(idx)] for idx in perm]
    ordered = sorted(shuffled, key=lambda v: v.bit_count()) if family == "F4" else sorted(shuffled, key=lambda v: -v.bit_count())
    chosen: List[int] = []; br: Dict[int, int] = {}
    for v in ordered:
        xc = v
        while xc:
            msb = xc.bit_length() - 1
            if msb in br:
                xc ^= br[msb]
            else:
                br[msb] = xc; chosen.append(v); break
        if len(chosen) == d:
            break
    return chosen
