#!/usr/bin/env python3
"""Shared GF(2) finite-field references, RNG stream contract, ABI, allocation ledger, and CPU monitor."""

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
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Sequence, Tuple

import numpy as np

CAMPAIGN = "sbp-15-ca01-anchored-acquisition-v01"
SRC_DIR = Path(__file__).resolve().parent
EXP_ROOT = SRC_DIR.parent

DEV_SEEDS: Tuple[int, ...] = (7111, 7222, 7333)
DEV_EPS_PER_SEED_FAM = 4  # 3 * 4 * 5 = 60 DEV harness episodes

EVAL_FAMILIES: Tuple[Tuple[str, int], ...] = (
    ("F1", 67101),
    ("F2", 68202),
    ("F3", 69303),
    ("F4", 70404),
    ("F5", 71505),
)
EVAL_EPISODES_PER_FAM = 24  # 5 * 24 = 120 EVAL episodes/cell

MAX_JSON_BYTES = 2 * 1024 * 1024
BELOW_NORMAL_PRIORITY_CLASS = 0x00004000

FORBIDDEN_ABI_FIELDS = (
    "hidden_target_matrices",
    "future_product_observations",
    "true_standalone_query_labels",
    "future_audits",
    "future_authority_changes",
    "correctness_classifications",
    "privileged_recovery_references",
)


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
    s_int = sha256_seed(split, family, seed, episode, world, stream)
    return np.random.Generator(np.random.PCG64(s_int))


def enforce_cpu_priority_and_limits() -> Dict[str, Any]:
    os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
    for var in ("OMP_NUM_THREADS", "MKL_NUM_THREADS", "OPENBLAS_NUM_THREADS", "NUMEXPR_NUM_THREADS"):
        os.environ[var] = "2"
    prio_set = False
    if os.name == "nt":
        try:
            k32 = ctypes.windll.kernel32
            h = k32.GetCurrentProcess()
            prio_set = bool(k32.SetPriorityClass(h, BELOW_NORMAL_PRIORITY_CLASS))
        except Exception:
            prio_set = False
    return {
        "cuda_visible_devices": os.environ["CUDA_VISIBLE_DEVICES"],
        "threads": 2,
        "below_normal_0x4000_set": prio_set,
    }


def _memory_snapshot() -> Dict[str, float]:
    rss_mib = 0.0
    avail_gib = 8.0
    if os.name == "nt":
        try:
            class PROCESS_MEMORY_COUNTERS(ctypes.Structure):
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
            class MEMORYSTATUSEX(ctypes.Structure):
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
            pmc = PROCESS_MEMORY_COUNTERS()
            pmc.cb = ctypes.sizeof(PROCESS_MEMORY_COUNTERS)
            if ctypes.windll.psapi.GetProcessMemoryInfo(ctypes.windll.kernel32.GetCurrentProcess(), ctypes.byref(pmc), pmc.cb):
                rss_mib = pmc.WorkingSetSize / (1024.0 * 1024.0)
            ms = MEMORYSTATUSEX()
            ms.dwLength = ctypes.sizeof(MEMORYSTATUSEX)
            if ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(ms)):
                avail_gib = ms.ullAvailPhys / (1024.0 ** 3)
        except Exception:
            pass
    return {"rss_mib": round(rss_mib, 2), "avail_gib": round(avail_gib, 3)}


class ResourceMonitor:
    def __init__(self, label: str) -> None:
        self.label = label
        self._stop = threading.Event()
        self._t: Optional[threading.Thread] = None
        self.max_rss_mib = 0.0
        self.min_avail_gib = 999.0
        self.samples = 0
        self.breach: Optional[str] = None

    def _run(self) -> None:
        while not self._stop.is_set():
            snap = _memory_snapshot()
            self.samples += 1
            if snap["rss_mib"] > self.max_rss_mib:
                self.max_rss_mib = snap["rss_mib"]
            if snap["avail_gib"] < self.min_avail_gib:
                self.min_avail_gib = snap["avail_gib"]
            if snap["rss_mib"] > 2048.0:
                self.breach = f"RSS exceeded 2048 MiB: {snap['rss_mib']}"
            if snap["avail_gib"] < 2.0:
                self.breach = f"Host avail below 2 GiB: {snap['avail_gib']}"
            self._stop.wait(1.0)

    def start(self) -> "ResourceMonitor":
        snap = _memory_snapshot()
        self.max_rss_mib = snap["rss_mib"]
        self.min_avail_gib = snap["avail_gib"]
        self.samples = 1
        self._t = threading.Thread(target=self._run, daemon=True)
        self._t.start()
        return self

    def stop(self) -> Dict[str, Any]:
        self._stop.set()
        if self._t is not None:
            self._t.join(timeout=2.0)
        return {
            "label": self.label,
            "max_rss_mib": round(self.max_rss_mib, 2),
            "min_avail_gib": round(self.min_avail_gib, 3),
            "samples": self.samples,
            "breach": self.breach,
        }


class AllocationCapError(RuntimeError):
    pass


class AllocationLifetimeLedger:
    """Explicitly tracks persistent buffers + overhead + temporary scratch with peak caps."""

    def __init__(self, persist_cap: int = 4096, peak_cap: int = 8192, record_events: bool = False) -> None:
        self.persist_cap = int(persist_cap)
        self.peak_cap = int(peak_cap)
        self.record_events = record_events
        self.persist: Dict[str, Tuple[int, int]] = {}
        self.temp: Dict[str, Tuple[int, int]] = {}
        self.peak_persist_bytes = 0
        self.peak_total_bytes = 0
        self.events: List[Dict[str, Any]] = []
        self.violations = 0

    def cur_persist(self) -> int:
        return sum(p + o for p, o in self.persist.values())

    def cur_total(self) -> int:
        return self.cur_persist() + sum(p + o for p, o in self.temp.values())

    def set_persist(self, name: str, payload_bytes: int, overhead_bytes: int = 0) -> None:
        proj = dict(self.persist)
        if payload_bytes + overhead_bytes <= 0:
            proj.pop(name, None)
        else:
            proj[name] = (int(payload_bytes), int(overhead_bytes))
        pers = sum(p + o for p, o in proj.values())
        tot = pers + sum(p + o for p, o in self.temp.values())
        if pers > self.persist_cap or tot > self.peak_cap:
            self.violations += 1
            raise AllocationCapError(f"Persist/peak exceeded on {name}: {pers}/{tot} > {self.persist_cap}/{self.peak_cap}")
        self.persist = proj
        if pers > self.peak_persist_bytes:
            self.peak_persist_bytes = pers
        if tot > self.peak_total_bytes:
            self.peak_total_bytes = tot
        if self.record_events:
            self.events.append({"op": "SET_PERSIST", "name": name, "payload_b": payload_bytes, "ovh_b": overhead_bytes, "pers_b": pers, "tot_b": tot})

    def set_temp(self, name: str, payload_bytes: int, overhead_bytes: int = 0) -> None:
        proj = dict(self.temp)
        if payload_bytes + overhead_bytes <= 0:
            proj.pop(name, None)
        else:
            proj[name] = (int(payload_bytes), int(overhead_bytes))
        tot = self.cur_persist() + sum(p + o for p, o in proj.values())
        if tot > self.peak_cap:
            self.violations += 1
            raise AllocationCapError(f"Temp exceeded on {name}: {tot} > {self.peak_cap}")
        self.temp = proj
        if tot > self.peak_total_bytes:
            self.peak_total_bytes = tot
        if self.record_events:
            self.events.append({"op": "SET_TEMP", "name": name, "payload_b": payload_bytes, "ovh_b": overhead_bytes, "pers_b": self.cur_persist(), "tot_b": tot})

    def clear_temp(self) -> None:
        self.temp.clear()
        if self.record_events:
            self.events.append({"op": "CLEAR_TEMP", "pers_b": self.cur_persist(), "tot_b": self.cur_total()})


# ---------------------------------------------------------------------------
# IO / JSON Helpers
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


def append_resource_ledger(stage: str, elapsed_s: float, mon: Dict[str, Any], details: Optional[Dict[str, Any]] = None) -> None:
    append_jsonl(EXP_ROOT / "COMPLETE-RESOURCE-LEDGER.jsonl", {"ts_utc": utc_now(), "stage": stage, "elapsed_s": round(elapsed_s, 4), **_memory_snapshot(), "monitor": mon, "details": details or {}})


def update_results_section(section: str, data: Any) -> None:
    p = EXP_ROOT / "RESULTS.json"
    cur = json.loads(p.read_text(encoding="utf-8")) if p.exists() else {"campaign": CAMPAIGN, "qualification": "HOLD"}
    cur[section] = data
    write_json_checked(p, cur)


# ---------------------------------------------------------------------------
# P0.1 / P0.2 Lexicographic Row-Major GF(2) + 3 Independent Verifiers
# ---------------------------------------------------------------------------
# Bit indexing: matrix M (d x d) stored as integer `m` where entry M[i, j] is at bit:
# pos = (d - 1 - i) * d + (d - 1 - j) -> lexicographic row-major integer ordering!
# Example d=2: M=[[m00, m01], [m10, m11]] -> bit 3=m00, bit 2=m01, bit 1=m10, bit 0=m11.
# Vectors x in GF(2)^d use bit (d - 1 - j) for coordinate x_j: e1=(1,0)->2, e2=(0,1)->1 for d=2.


def mat_to_rows(m: int, d: int) -> List[List[int]]:
    rows = []
    for i in range(d):
        row = []
        for j in range(d):
            bit = (d - 1 - i) * d + (d - 1 - j)
            row.append((m >> bit) & 1)
        rows.append(row)
    return rows


def rows_to_mat(rows: Sequence[Sequence[int]], d: int) -> int:
    m = 0
    for i in range(d):
        for j in range(d):
            if rows[i][j] & 1:
                bit = (d - 1 - i) * d + (d - 1 - j)
                m |= (1 << bit)
    return m


def vec_to_bits(vec: Sequence[int], d: int) -> int:
    v = 0
    for j in range(d):
        if vec[j] & 1:
            v |= (1 << (d - 1 - j))
    return v


def bits_to_vec(v: int, d: int) -> Tuple[int, ...]:
    return tuple((v >> (d - 1 - j)) & 1 for j in range(d))


def identity_mat(d: int) -> int:
    return rows_to_mat([[1 if i == j else 0 for j in range(d)] for i in range(d)], d)


# --- Reference B: Independent Scalar Matrix Multiplication, Action & Inversion ---

def ref_b_apply(m: int, x: int, d: int) -> int:
    """Compute y = M x over GF(2) independently bit-by-bit."""
    M = mat_to_rows(m, d)
    xv = bits_to_vec(x, d)
    yv = [sum(M[i][j] & xv[j] for j in range(d)) & 1 for i in range(d)]
    return vec_to_bits(yv, d)


def ref_b_matmul(a: int, b: int, d: int) -> int:
    """Compute C = A B over GF(2) using explicit nested loops."""
    A = mat_to_rows(a, d)
    B = mat_to_rows(b, d)
    C = [[sum(A[i][k] & B[k][j] for k in range(d)) & 1 for j in range(d)] for i in range(d)]
    return rows_to_mat(C, d)


def ref_b_rank_and_inv(m: int, d: int) -> Tuple[int, Optional[int]]:
    """Compute matrix rank and explicit inverse via Gauss-Jordan over explicit 2D lists."""
    aug = [mat_to_rows(m, d)[i][:] + [1 if i == j else 0 for j in range(d)] for i in range(d)]
    rank = 0
    col = 0
    while rank < d and col < d:
        piv = None
        for r in range(rank, d):
            if aug[r][col] == 1:
                piv = r
                break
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
    inv_rows = [aug[i][d:] for i in range(d)]
    return rank, rows_to_mat(inv_rows, d)


def ref_b_inv(m: int, d: int) -> int:
    rk, inv = ref_b_rank_and_inv(m, d)
    if rk < d or inv is None:
        raise ValueError(f"Singular GF(2) matrix m={m} (rank={rk} < {d}) cannot be inverted.")
    return inv


# --- Reference A: GF(2) Row Reduction on Linear Constraints M X = Y ---

def ref_a_solve_constraints(pairs: Sequence[Tuple[int, int]], d: int) -> Dict[str, Any]:
    """Fit linear operator M: M x = y via bitwise RREF on transposed row equations x^T row_i = y_i.

    Also computes per-row linear spans without enumerating GL(d,2) directly!
    Returns consistent, input_rank, row_sols (particular solutions), null_basis (generators of ker(X^T)), unique_mat.
    """
    # Step 1: reduce augmented matrix over pairs: x_vec -> row bits [0..d-1], y_vec -> d targets (one per row i of M)
    # Pivot basis keyed by highest bit idx in x (col in 0..d-1, leftmost coordinate j=0 is bit d-1)
    basis: Dict[int, Tuple[int, int]] = {}  # bit_pos -> (x_mask, y_mask)
    ops = {"xor": 0, "pivot_cmp": 0}
    consistent = True
    for x, y in pairs:
        xc = int(x) & ((1 << d) - 1)
        yc = int(y) & ((1 << d) - 1)
        while xc:
            msb = xc.bit_length() - 1
            ops["pivot_cmp"] += 1
            if msb in basis:
                bx, by = basis[msb]
                xc ^= bx
                yc ^= by
                ops["xor"] += 2
            else:
                basis[msb] = (xc, yc)
                break
        else:
            if yc != 0:
                consistent = False

    if not consistent:
        return {"consistent": False, "input_rank": len(basis), "unique_mat": None, "basis": basis, "null_basis": [], "ops": ops}

    # Back-substitute basis into RREF on x columns!
    pivots = sorted(basis.keys(), reverse=True)
    for p_hi in pivots:
        bx_h, by_h = basis[p_hi]
        for p_lo in pivots:
            if p_lo < p_hi and ((bx_h >> p_lo) & 1):
                bx_l, by_l = basis[p_lo]
                bx_h ^= bx_l
                by_h ^= by_l
                ops["xor"] += 2
        basis[p_hi] = (bx_h, by_h)

    # Particular row vectors (for each row i of M: M[i, col j] corresponds to x_bit = d - 1 - j)
    row_sol = [[0] * d for _ in range(d)]
    for bit_pos, (_, by) in basis.items():
        j = d - 1 - bit_pos
        for i in range(d):
            row_sol[i][j] = (by >> (d - 1 - i)) & 1

    # Nullspace vectors v of X^T (satisfying <x, v> = 0 for all observed x):
    free_bits = [b for b in range(d - 1, -1, -1) if b not in basis]
    null_basis: List[int] = []
    for fb in free_bits:
        nv = 1 << fb
        for p_bit, (bx, _) in basis.items():
            if (bx >> fb) & 1:
                nv |= (1 << p_bit)
        null_basis.append(nv)

    unique_mat = rows_to_mat(row_sol, d) if len(basis) == d else None
    return {
        "consistent": True,
        "input_rank": len(basis),
        "basis": basis,
        "row_sol_mat": rows_to_mat(row_sol, d),
        "null_basis": null_basis,
        "unique_mat": unique_mat,
        "ops": ops,
    }


def ref_a_predict_on_query(sol: Dict[str, Any], qx: int, d: int) -> Tuple[str, Optional[int]]:
    """Use RREF basis directly without touching GL enum: identifiable iff qx is in row span of observed X!"""
    if not sol["consistent"]:
        return "contradiction", None
    basis = sol["basis"]
    xc = int(qx) & ((1 << d) - 1)
    y_acc = 0
    while xc:
        msb = xc.bit_length() - 1
        if msb in basis:
            bx, by = basis[msb]
            xc ^= bx
            y_acc ^= by
        else:
            return "ambiguous", None
    return "identifiable", y_acc


# --- Reference C: Exhaustive Domain-Action & Group Enumeration ---

_GL_CACHE: Dict[int, Tuple[int, ...]] = {}
_ACTION_CACHE: Dict[int, Dict[int, Tuple[int, ...]]] = {}


def enumerate_gl(d: int) -> Tuple[int, ...]:
    """Enumerate invertible GF(2) matrices by checking exact finite domain bijection!"""
    if d in _GL_CACHE:
        return _GL_CACHE[d]
    total_mats = 1 << (d * d)
    dom = range(1, 1 << d)
    gl: List[int] = []
    actions: Dict[int, Tuple[int, ...]] = {}
    for m in range(total_mats):
        # Independent evaluation on all domain points 0..(2^d - 1)
        imgs = tuple(ref_b_apply(m, x, d) for x in range(1 << d))
        actions[m] = imgs
        # Invertible over GF(2)^d <=> linear map is bijection on nonzero vectors (0 stays 0)
        if imgs[0] == 0 and len(set(imgs[1:])) == (1 << d) - 1:
            gl.append(m)
    _GL_CACHE[d] = tuple(gl)
    _ACTION_CACHE[d] = actions
    return _GL_CACHE[d]


def ref_c_compatible_set(pairs: Sequence[Tuple[int, int]], d: int, invertible_only: bool = True) -> List[int]:
    """Exhaustively filter GL(d,2) (or all matrices) by action on pairs."""
    gl = enumerate_gl(d)
    cands = gl if invertible_only else tuple(range(1 << (d * d)))
    acts = _ACTION_CACHE[d]
    out = []
    for m in cands:
        im = acts[m]
        if all(im[x] == y for x, y in pairs):
            out.append(m)
    return out


def ref_c_query_decision(compat: Sequence[int], qx: int, d: int) -> Tuple[str, Optional[int], List[int]]:
    """P0.5 contract: commit iff nonempty H(D) AND every member produces identical output."""
    if not compat:
        return "contradiction", None, []
    enumerate_gl(d)
    acts = _ACTION_CACHE[d]
    outs = sorted({acts[m][qx] for m in compat})
    if len(outs) == 1:
        return "identifiable", outs[0], outs
    return "ambiguous", None, outs


# ---------------------------------------------------------------------------
# P0.3 Public Events & ABI Isolation Checks
# ---------------------------------------------------------------------------

@dataclass(frozen=True)
class Observation:
    event_id: str
    source_id: str
    recipient_id: str
    transformation_id: str
    generation: int
    authority_sequence: int
    input_vector: int
    output_vector: int


@dataclass(frozen=True)
class AcquiredBridge:
    message_id: str
    sender_id: str
    recipient_id: str
    transformation_id: str
    generation: int
    artifact_revision: int
    encoded_transformation: int
    supporting_evidence_ids: Tuple[str, ...]
    authority_sequence: int

    def serialized_bytes(self) -> int:
        payload = {
            "message_id": self.message_id,
            "sender_id": self.sender_id,
            "recipient_id": self.recipient_id,
            "transformation_id": self.transformation_id,
            "generation": self.generation,
            "artifact_revision": self.artifact_revision,
            "encoded_transformation": self.encoded_transformation,
            "supporting_evidence_ids": list(self.supporting_evidence_ids),
            "authority_sequence": self.authority_sequence,
        }
        return len(json.dumps(payload, separators=(",", ":"), ensure_ascii=True).encode("utf-8"))
