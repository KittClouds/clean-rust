"""
FPI-SEAM-02 · Core Runtime, Persistent All-Attempt Watchdog (900 CPU-s Ceiling),
Frozen F16 + Matched F0 Model Loaders, Exact Public-Posterior Equality & Set Hashers,
Canonical H_4 Continuation & P0-P4 Equivalent-History Generators,
and Complete (e, d, frame, cursor, validator, pending) Custody Serialization Codec.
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
EXP_SEAM02_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_SEAM02_DIR.parent.parent
SEAM02_CACHE_DIR = Path(r"D:\codex-runs\fpi-seam-02-dev-pres-v01")
SEAM02_CACHE_DIR.mkdir(parents=True, exist_ok=True)
CUM02_LEDGER_PATH = SEAM02_CACHE_DIR / "cumulative_all_attempts_ledger.jsonl"

SEAM01G_DIR = REPO_ROOT / "experiments" / "fpi-seam-01g-geometry-v01"
SEAM01G_CACHE_DIR = Path(r"D:\codex-runs\fpi-seam-01g-geometry-v01")
SEAM01R_DIR = REPO_ROOT / "experiments" / "fpi-seam-01r-acq-v01"
SEAM01R_CACHE_DIR = Path(r"D:\codex-runs\fpi-seam-01r-acq-v01")

sys.path.insert(0, str(SEAM01G_DIR / "scripts"))
sys.path.insert(0, str(SEAM01R_DIR / "scripts"))

import seam01g_core  # noqa: E402
from seam01g_core import (  # noqa: E402
    ALL_INPUTS,
    ALL_RULES,
    AVAIL_RAM_FLOOR_MIB,
    BOUNDARIES_DENSE,
    CM_CACHE_DIR,
    INC_RSS_CAP_MIB,
    RULE_OUT_NP,
    WALL_PHASE_CAP_S,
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
    load_frozen_seam01r_specimens,
    pack_frame_36b,
    prepare_episode_arm,
    process_cpu_seconds,
    sample_process_tree_rss_mib,
    serialize_full_custody_packet,
    sha256_file,
    unpack_frame_36b,
)
from seam01r_core import forward_seam_objective_batch  # noqa: E402
from ternary_affine_witness import _INPUT_TO_IDX  # noqa: E402

SEAM02_CPU_CAP_S = 900.0


class Seam02ResourceAbort(RuntimeError):
    """Hard-stop abort on any SEAM-02 900 CPU-s / RAM violation (no retries)."""


def read_prior_cum02_cpu_s() -> float:
    if not CUM02_LEDGER_PATH.exists():
        return 0.0
    tot = 0.0
    for ln in CUM02_LEDGER_PATH.read_text(encoding="utf-8").splitlines():
        if ln.strip():
            tot += float(json.loads(ln).get("attempt_cpu_s", 0.0))
    return round(tot, 6)


class Seam02Watchdog:
    """Persistent all-attempt 0.25s watchdog enforcing 900.0 CPU-s ceiling."""

    def __init__(self, *, stage_name: str, base_rss_mib: float, poll_interval_s: float = 0.25) -> None:
        self.stage_name = stage_name
        self.base_rss_mib = float(base_rss_mib)
        self.prior_cpu_s = read_prior_cum02_cpu_s()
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
            if cum_cpu > SEAM02_CPU_CAP_S:
                reasons.append(f"cum_cpu_s={cum_cpu:.4f} > {SEAM02_CPU_CAP_S:.1f}")
            if phase_wall > WALL_PHASE_CAP_S:
                reasons.append(f"phase_wall_s={phase_wall:.2f} > {WALL_PHASE_CAP_S:.1f}")
            if reasons and self.abort_reason is None:
                self.abort_reason = f"[{label}] " + "; ".join(reasons)

        if self.abort_reason is not None:
            raise Seam02ResourceAbort(self.abort_reason)
        return {"phase": label, "avail_ram_mib": round(avail_mib, 4), "inc_rss_mib": inc_rss, "attempt_cpu_s": attempt_cpu, "cum_cpu_s": cum_cpu}

    def start(self) -> Dict[str, Any]:
        self._stop_evt.clear()
        s = self.sample(f"Start_{self.stage_name}")

        def _loop() -> None:
            while not self._stop_evt.wait(self.poll_interval_s):
                try:
                    self.sample(f"Periodic_{self.stage_name}")
                except Seam02ResourceAbort:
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
        except Seam02ResourceAbort:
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
                and (self.prior_cpu_s + attempt_cpu) <= SEAM02_CPU_CAP_S
                and self.threadpools["torch_num_threads"] <= 2
            ),
        }
        if not self._flushed:
            with CUM02_LEDGER_PATH.open("a", encoding="utf-8") as fh:
                fh.write(json.dumps(rec) + "\n")
            self._flushed = True
        return rec


# ===========================================================================
# Exact Compatible Hypothesis Set Omega(H) Verifier (Gate 02 & Gate 08)
# ===========================================================================
def compute_compatible_rule_mask(supp_xy: Sequence[Tuple[Tuple[int, int, int, int], int]]) -> np.ndarray:
    """Exact [243] bool mask of rules matching every public observation in supp_xy."""
    if len(supp_xy) == 0:
        return np.ones(243, dtype=bool)
    mask = np.ones(243, dtype=bool)
    for x, y in supp_xy:
        xi = _INPUT_TO_IDX[tuple(int(c) for c in x)]
        mask &= (RULE_OUT_NP[:, xi] == int(y))
    assert np.any(mask), "Inconsistent observation set: empty Omega(H)!"
    return mask


def histories_have_identical_posterior(hA: Sequence[Any], hB: Sequence[Any]) -> bool:
    """Verify exact Omega(H_A) == Omega(H_B) over all 243 affine operations."""
    mA = compute_compatible_rule_mask(hA)
    mB = compute_compatible_rule_mask(hB)
    return bool(np.array_equal(mA, mB))


# ===========================================================================
# Gate 22 Extended Runtime Custody Packet:
#   (e, d) + validator + 36B frame + schedule_cursor + pending_obs
# ===========================================================================
def serialize_seam02_complete_bundle(
    e_vec: np.ndarray,
    d_vec: np.ndarray,
    val: ExternalEventValidator,
    *,
    seed_int: int,
    op_sha256: str,
    frame_36b: bytes,
    schedule_cursor: int,
    pending_obs: Sequence[Tuple[Tuple[int, int, int, int], int]],
) -> bytes:
    """
    Serialize complete resumable runtime custody bundle:
      - core state + validator packet
      - 36B affine coordinate frame
      - uint16 schedule cursor + uint16 n_pending + pending (idx81:uint8, y:uint8)[]
    """
    assert len(frame_36b) == 36
    base_pkt = serialize_full_custody_packet(e_vec, d_vec, val, seed_int=seed_int, op_sha256=op_sha256)
    pend_parts = [struct.pack("<HH", int(schedule_cursor), len(pending_obs))]
    for pt, yv in pending_obs:
        pend_parts.append(struct.pack("<BB", _INPUT_TO_IDX[tuple(int(c) for c in pt)], int(yv)))
    pend_blob = b"".join(pend_parts)
    return struct.pack("<II", len(base_pkt), len(pend_blob)) + base_pkt + frame_36b + pend_blob


def deserialize_seam02_complete_bundle(
    bundle: bytes,
    *,
    expected_op_sha256: str,
) -> Dict[str, Any]:
    base_len, pend_len = struct.unpack("<II", bundle[:8])
    assert 8 + base_len + 36 + pend_len == len(bundle), "Corrupt SEAM-02 custody bundle length!"
    base_pkt = bundle[8 : 8 + base_len]
    frame_36b = bundle[8 + base_len : 8 + base_len + 36]
    pend_blob = bundle[8 + base_len + 36 :]

    e_vec, d_vec, val, meta = deserialize_full_custody_packet(base_pkt, expected_op_sha256=expected_op_sha256)
    t_fr, B_fr, Bi_fr = unpack_frame_36b(frame_36b)
    cursor, n_pend = struct.unpack("<HH", pend_blob[:4])
    pos = 4
    pending_obs: List[Tuple[Tuple[int, int, int, int], int]] = []
    for _ in range(n_pend):
        idx81, yv = struct.unpack("<BB", pend_blob[pos : pos + 2])
        pending_obs.append((ALL_INPUTS[int(idx81)], int(yv)))
        pos += 2
    assert pos == len(pend_blob)

    return {
        "e_vec": e_vec,
        "d_vec": d_vec,
        "validator": val,
        "meta": meta,
        "frame_36b": frame_36b,
        "anchor_t": tuple(int(v) for v in t_fr),
        "B": B_fr,
        "B_inv": Bi_fr,
        "schedule_cursor": int(cursor),
        "pending_obs": pending_obs,
        "sizes": {
            "total_bytes": len(bundle),
            "base_state_and_val_bytes": base_len,
            "tensor_bytes": meta["state_bytes"],
            "validator_blob_bytes": meta["validator_blob_bytes"],
            "frame_bytes": 36,
            "cursor_and_pending_bytes": pend_len,
        },
    }


def load_all_seam02_specimens(include_f0: bool = True) -> Dict[str, Any]:
    """Load the 4 frozen F16_u600 specimens + optional 4 newly trained F0_u600 specimens."""
    out = {k: v for k, v in load_frozen_seam01r_specimens().items() if k.startswith(("F-KP_", "F-P_"))}
    if include_f0:
        f0_led_p = EXP_SEAM02_DIR / "MATCHED-F0-TRAINING-AND-FIT-LEDGER.json"
        if f0_led_p.exists():
            f0_led = json.loads(f0_led_p.read_text(encoding="utf-8"))
            for rec in f0_led["fits"]:
                fid = rec["fit_id"]
                ck_p = Path(rec["checkpoints"]["u600"]["path"])
                sha = sha256_file(ck_p)
                assert sha == rec["checkpoints"]["u600"]["sha256"], f"SHA mismatch on {fid}"
                m0 = SeamSeparatedOrgan("F", 0, seed=int(rec["seed"]))
                m0.load_state_dict(torch.load(ck_p, map_location="cpu", weights_only=True))
                m0.eval()
                out[f"{fid}_u600"] = {"model": m0, "sha256": sha, "trainable_params": sum(p.numel() for p in m0.parameters() if p.requires_grad)}
    return out
