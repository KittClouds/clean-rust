"""
FPI-00 Stage 0B.2B-III-C · Core Runtime, Persistent All-Attempt Watchdog (600 CPU-s Ceiling),
Win32 C-Library Threadpool Verification (<= 2 Aggregate Threads), and Re-Exported Primitives.
NOTE: Environment thread caps MUST remain BEFORE `import numpy` and `import torch`!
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

import ctypes
import ctypes.wintypes as wintypes
import json
import sys
import threading
import time
from pathlib import Path
from typing import Any, Dict, List, Optional

import numpy as np
import torch

torch.set_num_threads(2)
try:
    torch.set_num_interop_threads(1)
except RuntimeError:
    pass

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_C3_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_C3_DIR.parent.parent
C3_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-adaptive-continuity-0b2biiic-v01")
C3_CACHE_DIR.mkdir(parents=True, exist_ok=True)
CUM_LEDGER_PATH = C3_CACHE_DIR / "cumulative_all_attempts_ledger.jsonl"

DYN_DIR = REPO_ROOT / "experiments" / "fpi-00-adaptive-continuity-0b2biiidyn-v01"
DYN_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-adaptive-continuity-0b2biiidyn-v01")
H1_DIR = REPO_ROOT / "experiments" / "fpi-00-adaptive-continuity-0b2biiih1-v01"
H1_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-adaptive-continuity-0b2biiih1-v01")
CAMP3_DIR = REPO_ROOT / "experiments" / "fpi-00-portability-atlas-0b2biii-v02"
CAMP3_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-portability-atlas-0b2biii-v02")

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-plastic-interface-0b-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquired-functionality-0b2-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-pilot-0b2bip-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-compositional-pilot-0b2bicm-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-coordinate-bridge-0b2big-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-functional-separation-0b2biis-v01" / "scripts"))
sys.path.insert(0, str(CAMP3_DIR / "scripts"))
sys.path.insert(0, str(H1_DIR / "scripts"))

from fpi_0a3t_env import host_ram_status, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from comp_pilot_models import LOG_PROB_FLOOR, CompositionalPlasticCTM, compose_modular_probs  # noqa: E402
from camp3_core import (  # noqa: E402
    build_contrast_matrix_D,
    contrast_logits_to_probs,
    extract_reader_system,
    sha256_file,
    unvec_row,
    vec_row,
)
from h1_core import (  # noqa: E402
    eval_clean_p_only_query,
    exact_gf3_public_posterior,
    gf3_rref_rank,
    rowmajor_F_from_R,
    rowmajor_R_from_step,
    run_continuation_trajectory_batch,
    score_h1_boundary,
)

C3_CPU_CAP_S = 600.0
AVAIL_RAM_FLOOR_MIB = 2048.0
INC_RSS_CAP_MIB = 2048.0
WALL_PHASE_CAP_S = 1800.0
P_MAX_NORM = 4.0
C_LOW_NORM = 2.5
H0_PROB_TOL = 1e-6


def inspect_loaded_threadpools() -> Dict[str, Any]:
    """Query actual loaded C-runtime OpenBLAS/OpenMP/PyTorch threadpool limits via Win32 EnumProcessModules."""
    k32 = ctypes.WinDLL("kernel32")
    psapi = ctypes.WinDLL("psapi")
    k32.GetCurrentProcess.restype = wintypes.HANDLE
    psapi.EnumProcessModules.argtypes = [wintypes.HANDLE, ctypes.POINTER(wintypes.HMODULE), wintypes.DWORD, ctypes.POINTER(wintypes.DWORD)]
    psapi.GetModuleFileNameExW.argtypes = [wintypes.HANDLE, wintypes.HMODULE, wintypes.LPWSTR, wintypes.DWORD]
    h = k32.GetCurrentProcess()
    arr = (wintypes.HMODULE * 1024)()
    cb = wintypes.DWORD()
    psapi.EnumProcessModules(h, arr, ctypes.sizeof(arr), ctypes.byref(cb))
    n = cb.value // ctypes.sizeof(wintypes.HMODULE)
    buf = ctypes.create_unicode_buffer(512)
    dlls: Dict[str, Any] = {}
    for i in range(n):
        if psapi.GetModuleFileNameExW(h, arr[i], buf, 512):
            p = buf.value
            low = p.lower()
            if any(k in low for k in ("openblas", "mkl", "iomp", "omp", "blis")):
                bname = os.path.basename(p)
                lib = ctypes.CDLL(p)
                counts: Dict[str, int] = {}
                for fn in (
                    "scipy_openblas_get_num_threads64_",
                    "openblas_get_num_threads",
                    "omp_get_max_threads",
                    "MKL_Get_Max_Threads",
                ):
                    if hasattr(lib, fn):
                        try:
                            counts[fn] = int(getattr(lib, fn)())
                        except Exception:
                            pass
                dlls[bname] = counts
    return {
        "torch_num_threads": int(torch.get_num_threads()),
        "torch_num_interop_threads": int(torch.get_num_interop_threads()),
        "env": {k: os.environ.get(k) for k in ("CUDA_VISIBLE_DEVICES", "OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS", "BLIS_NUM_THREADS")},
        "native_dll_pools": dlls,
    }


def read_prior_cum_cpu_s() -> float:
    """Sum billed CPU across ALL recorded invocations (succeeded + failed) in cumulative_all_attempts_ledger.jsonl."""
    if not CUM_LEDGER_PATH.exists():
        return 0.0
    total = 0.0
    for line in CUM_LEDGER_PATH.read_text(encoding="utf-8").splitlines():
        if line.strip():
            total += float(json.loads(line).get("attempt_cpu_s", 0.0))
    return round(total, 6)


class C3ResourceAbort(RuntimeError):
    """Hard-stop abort on any Stage III-C resource violation (no automatic retries)."""


class C3Watchdog:
    """
    Thread-safe 0.25s periodic + boundary watchdog enforcing 600.0 CPU-s ceiling
    and logging EVERY attempt (succeeded or failed) into cumulative_all_attempts_ledger.jsonl.
    """

    def __init__(self, *, stage_name: str, base_rss_mib: float, poll_interval_s: float = 0.25) -> None:
        self.stage_name = stage_name
        self.base_rss_mib = float(base_rss_mib)
        self.prior_cpu_s = read_prior_cum_cpu_s()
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
        self._phase_wall_t0 = self.wall_t0
        self._phase_cpu_t0 = self.cpu_t0
        self._thread: Optional[threading.Thread] = None
        self._flushed = False
        self.threadpools = inspect_loaded_threadpools()

    def sample(self, label: str) -> Dict[str, Any]:
        avail_mib = float(host_ram_status()["avail_mib"])
        tot_rss = float(sample_process_tree_rss_mib()["total_rss_mib"])
        inc_rss = round(max(0.0, tot_rss - self.base_rss_mib), 4)
        now_cpu = process_cpu_seconds()
        attempt_cpu = round(max(0.0, now_cpu - self.cpu_t0), 4)
        cum_cpu = round(self.prior_cpu_s + attempt_cpu, 4)
        phase_wall = round(time.perf_counter() - self._phase_wall_t0, 4)
        phase_cpu = round(max(0.0, now_cpu - self._phase_cpu_t0), 4)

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
            if cum_cpu > C3_CPU_CAP_S:
                reasons.append(f"cum_cpu_s={cum_cpu:.4f} > {C3_CPU_CAP_S:.1f}")
            if phase_wall > WALL_PHASE_CAP_S:
                reasons.append(f"phase_wall_s={phase_wall:.2f} > {WALL_PHASE_CAP_S:.1f}")
            if reasons and self.abort_reason is None:
                self.abort_reason = f"[{label}] " + "; ".join(reasons)

        if self.abort_reason is not None:
            raise C3ResourceAbort(self.abort_reason)

        return {
            "phase": label,
            "avail_ram_mib": round(avail_mib, 4),
            "inc_rss_mib": inc_rss,
            "attempt_cpu_s": attempt_cpu,
            "cum_cpu_s": cum_cpu,
            "phase_cpu_s": phase_cpu,
            "phase_wall_s": phase_wall,
            "eff_threads_est": round(phase_cpu / max(phase_wall, 1e-4), 3),
        }

    def start(self) -> Dict[str, Any]:
        self._phase_wall_t0 = time.perf_counter()
        self._phase_cpu_t0 = process_cpu_seconds()
        self._stop_evt.clear()
        s = self.sample(f"Start_{self.stage_name}")

        def _loop() -> None:
            while not self._stop_evt.wait(self.poll_interval_s):
                try:
                    self.sample(f"Periodic_{self.stage_name}")
                except C3ResourceAbort:
                    break

        self._thread = threading.Thread(target=_loop, daemon=True)
        self._thread.start()
        return s

    def finish(self, *, status: str = "succeeded", error_msg: Optional[str] = None) -> Dict[str, Any]:
        self._stop_evt.set()
        if self._thread is not None:
            self._thread.join(timeout=2.0)
            self._thread = None
        end_s = None
        try:
            end_s = self.sample(f"End_{self.stage_name}")
        except C3ResourceAbort:
            end_s = {
                "phase": f"End_{self.stage_name}_ABORTED",
                "attempt_cpu_s": round(max(0.0, process_cpu_seconds() - self.cpu_t0), 4),
                "cum_cpu_s": round(self.max_cum_cpu_s, 4),
            }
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
                and (self.prior_cpu_s + attempt_cpu) <= C3_CPU_CAP_S
                and self.threadpools["torch_num_threads"] <= 2
            ),
        }
        if not self._flushed:
            with CUM_LEDGER_PATH.open("a", encoding="utf-8") as fh:
                fh.write(json.dumps(rec) + "\n")
            self._flushed = True
        return rec
