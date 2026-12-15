"""
FPI-SEAM-01G · Core Runtime, Frozen Specimen Loader, Label-Free Affine Geometry Adapters
(Lexicographic / Arrival / Fixed Scramble / Permuted Basis / Shuffled Schedule),
Complete Organ + Frame + Validator Custody Packet, and Persistent 600 CPU-s Watchdog.
"""
from __future__ import annotations

import os

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["OPENBLAS_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"
os.environ["BLIS_NUM_THREADS"] = "2"
os.environ["VECLIB_MAXIMUM_THREADS"] = "2"
os.environ["NUMEXPR_NUM_THREADS"] = "2"

import hashlib
import json
import struct
import sys
import threading
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np
import torch

torch.set_num_threads(2)
try:
    torch.set_num_interop_threads(1)
except RuntimeError:
    pass

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_SEAM01G_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_SEAM01G_DIR.parent.parent
SEAM01G_CACHE_DIR = Path(r"D:\codex-runs\fpi-seam-01g-geometry-v01")
SEAM01G_CACHE_DIR.mkdir(parents=True, exist_ok=True)
CUM01G_LEDGER_PATH = SEAM01G_CACHE_DIR / "cumulative_all_attempts_ledger.jsonl"

SEAM01R_DIR = REPO_ROOT / "experiments" / "fpi-seam-01r-acq-v01"
SEAM01R_CACHE_DIR = Path(r"D:\codex-runs\fpi-seam-01r-acq-v01")
BG_DIR = REPO_ROOT / "experiments" / "fpi-00-coordinate-bridge-0b2big-v01"

sys.path.insert(0, str(SEAM01R_DIR / "scripts"))
sys.path.insert(0, str(BG_DIR / "scripts"))

import seam01r_core  # noqa: E402
from seam01r_core import (  # noqa: E402
    ALL_INPUTS,
    ALL_RULES,
    AVAIL_RAM_FLOOR_MIB,
    BOUNDARIES_DENSE,
    CM_CACHE_DIR,
    INC_RSS_CAP_MIB,
    RULE_OUT_NP,
    WALL_PHASE_CAP_S,
    CompositionalPlasticCTM,
    ExperienceEvent,
    ExternalEventValidator,
    SeamSeparatedOrgan,
    compute_exact_public_targets_batch,
    deserialize_full_custody_packet,
    deterministic_additive_joint_update,
    eval_affine,
    gf3_rref_rank,
    host_ram_status,
    inspect_loaded_threadpools,
    process_cpu_seconds,
    sample_process_tree_rss_mib,
    serialize_full_custody_packet,
    sha256_file,
)
from coord_bridge_adapter import (  # noqa: E402
    SCRAMBLE_C,
    SCRAMBLE_M,
    gf3_inv_nxn,
    gf3_rank,
    select_frame_lex_canonical,
    select_frame_pres_order,
)
from ternary_affine_witness import _INPUT_TO_IDX, _RULE_TO_IDX  # noqa: E402

SEAM01G_CPU_CAP_S = 600.0

# Four prospectively fixed axis permutations for Gate 05 (G07)
G07_FIXED_PERMS: Tuple[Tuple[int, int, int, int], ...] = (
    (1, 0, 2, 3),
    (1, 2, 3, 0),
    (2, 3, 0, 1),
    (3, 2, 1, 0),
)
# Fixed deterministic G08 support shuffle (moves units out of canonical prefix cleanly)
G08_SHUFFLE_ORDER: Tuple[int, ...] = (5, 2, 7, 0, 4, 6, 1, 3)


class Seam01GResourceAbort(RuntimeError):
    """Hard-stop abort on any SEAM-01G 600 CPU-s / RAM violation (no retries)."""


def read_prior_cum01g_cpu_s() -> float:
    if not CUM01G_LEDGER_PATH.exists():
        return 0.0
    tot = 0.0
    for ln in CUM01G_LEDGER_PATH.read_text(encoding="utf-8").splitlines():
        if ln.strip():
            tot += float(json.loads(ln).get("attempt_cpu_s", 0.0))
    return round(tot, 6)


class Seam01GWatchdog:
    """Persistent all-attempt 0.25s watchdog enforcing 600.0 CPU-s ceiling."""

    def __init__(self, *, stage_name: str, base_rss_mib: float, poll_interval_s: float = 0.25) -> None:
        self.stage_name = stage_name
        self.base_rss_mib = float(base_rss_mib)
        self.prior_cpu_s = read_prior_cum01g_cpu_s()
        self.poll_interval_s = float(poll_interval_s)
        self.cpu_t0 = process_cpu_seconds()
        self.wall_t0 = time.perf_counter()
        self.min_avail_ram_mib = float("inf")
        self.max_inc_rss_mib = 0.0
        self.max_cum_cpu_s = self.prior_cpu_s
        self.sample_count = 0
        self.abort_reason: Optional[str] = None
        self._lock = threading.Lock()
        self._stop_evt = threading.Event()
        self._thread: Optional[threading.Thread] = None
        self._flushed = False
        self.threadpools = inspect_loaded_threadpools()

    def sample(self, label: str) -> Dict[str, Any]:
        avail_mib = float(host_ram_status()["avail_mib"])
        tot_rss = float(sample_process_tree_rss_mib()["total_rss_mib"])
        inc_rss = round(max(0.0, tot_rss - self.base_rss_mib), 4)
        attempt_cpu = round(max(0.0, process_cpu_seconds() - self.cpu_t0), 4)
        cum_cpu = round(self.prior_cpu_s + attempt_cpu, 4)
        phase_wall = round(time.perf_counter() - self.wall_t0, 4)

        with self._lock:
            self.sample_count += 1
            self.min_avail_ram_mib = min(self.min_avail_ram_mib, avail_mib)
            self.max_inc_rss_mib = max(self.max_inc_rss_mib, inc_rss)
            self.max_cum_cpu_s = max(self.max_cum_cpu_s, cum_cpu)
            reasons: List[str] = []
            if avail_mib < AVAIL_RAM_FLOOR_MIB:
                reasons.append(f"avail_ram_mib={avail_mib:.2f} < {AVAIL_RAM_FLOOR_MIB:.1f}")
            if inc_rss > INC_RSS_CAP_MIB:
                reasons.append(f"inc_rss_mib={inc_rss:.2f} > {INC_RSS_CAP_MIB:.1f}")
            if cum_cpu > SEAM01G_CPU_CAP_S:
                reasons.append(f"cum_cpu_s={cum_cpu:.4f} > {SEAM01G_CPU_CAP_S:.1f}")
            if phase_wall > WALL_PHASE_CAP_S:
                reasons.append(f"phase_wall_s={phase_wall:.2f} > {WALL_PHASE_CAP_S:.1f}")
            if reasons and self.abort_reason is None:
                self.abort_reason = f"[{label}] " + "; ".join(reasons)

        if self.abort_reason is not None:
            raise Seam01GResourceAbort(self.abort_reason)
        return {"phase": label, "avail_ram_mib": round(avail_mib, 4), "inc_rss_mib": inc_rss, "attempt_cpu_s": attempt_cpu, "cum_cpu_s": cum_cpu}

    def start(self) -> Dict[str, Any]:
        self._stop_evt.clear()
        s = self.sample(f"Start_{self.stage_name}")

        def _loop() -> None:
            while not self._stop_evt.wait(self.poll_interval_s):
                try:
                    self.sample(f"Periodic_{self.stage_name}")
                except Seam01GResourceAbort:
                    break

        self._thread = threading.Thread(target=_loop, daemon=True)
        self._thread.start()
        return s

    def finish(self, *, status: str = "succeeded", error_msg: Optional[str] = None) -> Dict[str, Any]:
        self._stop_evt.set()
        if self._thread is not None:
            self._thread.join(timeout=2.0)
            self._thread = None
        try:
            self.sample(f"End_{self.stage_name}")
        except Seam01GResourceAbort:
            pass
        attempt_cpu = round(max(0.0, process_cpu_seconds() - self.cpu_t0), 4)
        attempt_wall = round(time.perf_counter() - self.wall_t0, 4)
        rec = {
            "stage": self.stage_name,
            "status": status,
            "error": error_msg,
            "prior_cum_cpu_s": self.prior_cpu_s,
            "attempt_cpu_s": attempt_cpu,
            "cum_cpu_s": round(self.prior_cpu_s + attempt_cpu, 4),
            "attempt_wall_s": attempt_wall,
            "eff_threads_est": round(attempt_cpu / max(attempt_wall, 1e-4), 3),
            "max_inc_rss_mib": round(self.max_inc_rss_mib, 4),
            "min_avail_ram_mib": round(self.min_avail_ram_mib, 4),
            "samples": self.sample_count,
            "threadpools": self.threadpools,
            "compliant": (
                self.abort_reason is None
                and self.min_avail_ram_mib >= AVAIL_RAM_FLOOR_MIB
                and self.max_inc_rss_mib <= INC_RSS_CAP_MIB
                and (self.prior_cpu_s + attempt_cpu) <= SEAM01G_CPU_CAP_S
                and self.threadpools["torch_num_threads"] <= 2
            ),
        }
        if not self._flushed:
            with CUM01G_LEDGER_PATH.open("a", encoding="utf-8") as fh:
                fh.write(json.dumps(rec) + "\n")
            self._flushed = True
        return rec


# ===========================================================================
# Frame Descriptor Serialization (Exact 36 B) & Coordinate Transform Algebra
# ===========================================================================
def pack_frame_36b(anchor_t: Sequence[int], B: np.ndarray, B_inv: np.ndarray) -> bytes:
    """Serialize affine coordinate frame cleanly to exact 36 bytes (t:4B, B:16B, B_inv:16B)."""
    t_arr = np.asarray(anchor_t, dtype=np.int8).reshape(4) % 3
    B_arr = (np.asarray(B, dtype=np.int8).reshape(4, 4) % 3)
    Bi_arr = (np.asarray(B_inv, dtype=np.int8).reshape(4, 4) % 3)
    blob = t_arr.astype(np.int8).tobytes() + B_arr.astype(np.int8).tobytes() + Bi_arr.astype(np.int8).tobytes()
    assert len(blob) == 36
    return blob


def unpack_frame_36b(blob: bytes) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    assert len(blob) == 36
    t_arr = np.frombuffer(blob[:4], dtype=np.int8).astype(np.int64)
    B_arr = np.frombuffer(blob[4:20], dtype=np.int8).reshape(4, 4).astype(np.int64)
    Bi_arr = np.frombuffer(blob[20:36], dtype=np.int8).reshape(4, 4).astype(np.int64)
    assert np.array_equal((B_arr @ Bi_arr) % 3, np.eye(4, dtype=np.int64)), "Corrupt frame inverse!"
    return t_arr, B_arr, Bi_arr


def transform_coords_batch(pts: Sequence[Sequence[int]], anchor_t: Sequence[int], B_inv: np.ndarray) -> List[Tuple[int, int, int, int]]:
    arr = np.asarray(pts, dtype=np.int64)  # [M, 4]
    t_v = np.asarray(anchor_t, dtype=np.int64)
    u = ((arr - t_v[None, :]) @ B_inv.T) % 3
    return [tuple(int(c) for c in row) for row in u]


def transform_affine_rule_idx(rule_idx: int, anchor_t: Sequence[int], B: np.ndarray) -> int:
    """Evaluator-only: exact transformed affine rule r' = (B^T w mod 3, (b + w^T t) mod 3)."""
    w, b = ALL_RULES[int(rule_idx)]
    w_v = np.asarray(w, dtype=np.int64)
    t_v = np.asarray(anchor_t, dtype=np.int64)
    w_tr = tuple(int(v) for v in ((B.T @ w_v) % 3))
    b_tr = int((b + int(w_v @ t_v)) % 3)
    return int(_RULE_TO_IDX[(w_tr, b_tr)])


def _scramble_inv() -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    M = SCRAMBLE_M % 3
    M_inv = gf3_inv_nxn(M)
    c = SCRAMBLE_C % 3
    return M, M_inv, c


def prepare_episode_arm(
    ep: Dict[str, Any],
    arm: str,
    *,
    perm_idx: int = 0,
    alt_labels: Optional[Sequence[int]] = None,
) -> Dict[str, Any]:
    """
    Lawful Public Geometry + Schedule Adapter (ZERO label/rule access in frame/order selection!):
      G00: original coords, original order
      G01: original coords, lex-basis indices placed first
      G02: lex frame, original order
      G03: lex frame, canonical basis first [0, e0..e3, rem3]
      G04: arrival-order frame, original order
      G05: arrival-order frame, canonical basis first
      G06: fixed invertible scramble, original order
      G07: lex frame with fixed axis permutation G07_FIXED_PERMS[perm_idx], normalized basis first
      G08: lex frame, fixed shuffled presentation G08_SHUFFLE_ORDER
      G09: same mapped (u, y) canonical sequence (for identical-event equivalence & ref audit)
    """
    assert arm in ("G00", "G01", "G02", "G03", "G04", "G05", "G06", "G07", "G08", "G09")
    orig_supp_xs = [tuple(int(c) for c in x) for x, _ in ep["supp_xy"]]
    orig_supp_ys = [int(y) for _, y in ep["supp_xy"]] if alt_labels is None else [int(y) for y in alt_labels]
    orig_q_xs = [tuple(int(c) for c in q) for q in ep["qry_pts"]]
    orig_q_ys = [int(y) for y in ep["qry_tgts"]]

    # Identity frame defaults
    anchor_t = (0, 0, 0, 0)
    B = np.eye(4, dtype=np.int64)
    B_inv = np.eye(4, dtype=np.int64)
    order = list(range(8))

    if arm in ("G01", "G02", "G03", "G07", "G08", "G09"):
        fr = select_frame_lex_canonical(orig_supp_xs)
        basis_pts = list(fr["basis_support_pts"])
        if arm == "G07":
            p = G07_FIXED_PERMS[int(perm_idx)]
            B_sel = fr["B"][:, list(p)] % 3
            Bi_sel = gf3_inv_nxn(B_sel)
            # Reorder basis support pts symmetrically: [t, s_{p[0]+1}..s_{p[3]+1}]
            basis_pts = [basis_pts[0]] + [basis_pts[1 + k] for k in p]
        else:
            B_sel = fr["B"]
            Bi_sel = fr["B_inv"]

        # Map each basis_pt to its first occurrence index in orig_supp_xs
        basis_indices = [orig_supp_xs.index(bp) for bp in basis_pts]
        rem_indices = [i for i in range(8) if i not in basis_indices]

        if arm in ("G01", "G03", "G07", "G09"):
            order = basis_indices + rem_indices
        elif arm == "G08":
            order = list(G08_SHUFFLE_ORDER)

        if arm != "G01":
            anchor_t = fr["anchor_t"]
            B = B_sel
            B_inv = Bi_sel

    elif arm in ("G04", "G05"):
        fr = select_frame_pres_order(orig_supp_xs)
        anchor_t = fr["anchor_t"]
        B = fr["B"]
        B_inv = fr["B_inv"]
        basis_indices = [orig_supp_xs.index(bp) for bp in fr["basis_support_pts"]]
        rem_indices = [i for i in range(8) if i not in basis_indices]
        if arm == "G05":
            order = basis_indices + rem_indices

    elif arm == "G06":
        M, M_inv, c = _scramble_inv()
        # u = M * x + c  <=>  x = M_inv * (u - c)  => B = M_inv, B_inv = M, t = (-M_inv * c) mod 3
        B = M_inv
        B_inv = M
        anchor_t = tuple(int(v) for v in ((-M_inv @ c) % 3))

    mapped_supp_xs = transform_coords_batch(orig_supp_xs, anchor_t, B_inv)
    mapped_q_xs = transform_coords_batch(orig_q_xs, anchor_t, B_inv)

    emitted_supp_xy = [(mapped_supp_xs[idx], orig_supp_ys[idx]) for idx in order]
    emitted_orig_ids = list(order)

    # Verification for canonical-first arms: first 5 emitted coordinates MUST be exact (0, e0, e1, e2, e3)!
    if arm in ("G03", "G05", "G07", "G09"):
        expected_p5 = [(0, 0, 0, 0), (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1)]
        assert [x for x, _ in emitted_supp_xy[:5]] == expected_p5, f"Arm {arm} prefix mismatch!"

    # Evaluator-only transformed rule index (strictly for diagnostic audit, NEVER supplied to adapter/model!)
    orig_ri = int(ep["rule_idx"])
    trans_ri = transform_affine_rule_idx(orig_ri, anchor_t, B)

    # Frame & schedule deterministic receipt hash (used in Gate 06 label-invariance audit)
    frame_blob = pack_frame_36b(anchor_t, B, B_inv)
    sched_hash = hashlib.sha256(frame_blob + bytes(order)).hexdigest()

    return {
        "ep_id": ep["ep_id"],
        "arm": arm,
        "orig_rule_idx": orig_ri,
        "trans_rule_idx": trans_ri,
        "anchor_t": anchor_t,
        "B": B,
        "B_inv": B_inv,
        "frame_36b": frame_blob,
        "sched_hash": sched_hash,
        "order": emitted_orig_ids,
        "supp_xy": emitted_supp_xy,
        "qry_pts": mapped_q_xs,
        "qry_tgts": orig_q_ys,
        # Metadata aliases compatible with _episodes_to_arrays
        "rule_idx": orig_ri,
    }


def load_frozen_seam01r_specimens() -> Dict[str, Any]:
    """Load and SHA-verify all four frozen u600 specimens + optional Hist_K_M11 references."""
    ledger = json.loads((SEAM01R_DIR / "TRAINING-PREFLIGHT-AND-FIT-LEDGER.json").read_text(encoding="utf-8"))
    out: Dict[str, Any] = {}
    target_ids = ("F-KP_s20261204", "F-KP_s20261205", "F-P_s20261204", "F-P_s20261205")
    for rec in ledger["fits"]:
        fid = rec["fit_id"]
        if fid in target_ids:
            ck_p = Path(rec["checkpoints"]["u600"]["path"])
            sha = sha256_file(ck_p)
            assert sha == rec["checkpoints"]["u600"]["sha256"], f"SHA mismatch on {fid}_u600"
            m = SeamSeparatedOrgan("F", 16, seed=int(rec["seed"]))
            m.load_state_dict(torch.load(ck_p, map_location="cpu", weights_only=True))
            m.eval()
            out[f"{fid}_u600"] = {"model": m, "sha256": sha, "trainable_params": sum(p.numel() for p in m.parameters() if p.requires_grad)}
    for sd in (20261204, 20261205):
        ph = CM_CACHE_DIR / "checkpoints" / f"K_M11_s{sd}_u300.pt"
        mh = CompositionalPlasticCTM("M11", seed=sd)
        mh.load_state_dict(torch.load(ph, map_location="cpu", weights_only=False))
        mh.eval()
        out[f"Hist_K_M11_s{sd}_u300"] = {"model": mh, "sha256": sha256_file(ph), "trainable_params": sum(p.numel() for p in mh.parameters() if p.requires_grad)}
    return out
