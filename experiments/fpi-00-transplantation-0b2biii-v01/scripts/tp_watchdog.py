"""
FPI-00 Stage 0B.2B-III-T0 · Periodic (0.25s) + Boundary Hard-Stop Resource Watchdog.
CPU-only (CUDA=-1), max 2 threads, BelowNormal, 300.0 CPU-s cap, 2,048 MiB avail RAM floor,
2,048 MiB inc RSS cap, 1,800 s/phase wall cap.
"""
from __future__ import annotations

import os
import sys
import threading
import time
from pathlib import Path
from typing import Any, Dict, List, Optional

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_TP_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_TP_DIR.parent.parent

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
from fpi_0a3t_env import host_ram_status, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402

CPU_CAP_S = 300.0
AVAIL_RAM_FLOOR_MIB = 2048.0
INC_RSS_CAP_MIB = 2048.0
WALL_PHASE_CAP_S = 1800.0


class TransplantResourceAbort(RuntimeError):
    """Raised on any Gate 17 resource bound breach."""


class TransplantWatchdog:
    """Thread-safe 0.25s periodic + synchronous boundary resource supervisor."""

    def __init__(self, *, base_rss_mib: float, prior_cpu_s: float = 0.0, poll_interval_s: float = 0.25) -> None:
        self.base_rss_mib = float(base_rss_mib)
        self.prior_cpu_s = float(prior_cpu_s)
        self.poll_interval_s = float(poll_interval_s)
        self.cpu_t0 = process_cpu_seconds()
        self.min_avail_ram_mib = float("inf")
        self.max_inc_rss_mib = 0.0
        self.max_cum_cpu_s = prior_cpu_s
        self.sample_count = 0
        self.abort_reason: Optional[str] = None
        self._lock = threading.Lock()
        self._stop_evt = threading.Event()
        self._phase_wall_t0 = time.perf_counter()
        self._thread: Optional[threading.Thread] = None

    def sample(self, label: str) -> Dict[str, Any]:
        avail_mib = float(host_ram_status()["avail_mib"])
        tot_rss = float(sample_process_tree_rss_mib()["total_rss_mib"])
        inc_rss = round(max(0.0, tot_rss - self.base_rss_mib), 4)
        cum_cpu = round(self.prior_cpu_s + max(0.0, process_cpu_seconds() - self.cpu_t0), 4)
        phase_wall = round(time.perf_counter() - self._phase_wall_t0, 4)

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
            if cum_cpu > CPU_CAP_S:
                reasons.append(f"cum_cpu_s={cum_cpu:.4f} > {CPU_CAP_S:.1f}")
            if phase_wall > WALL_PHASE_CAP_S:
                reasons.append(f"phase_wall_s={phase_wall:.2f} > {WALL_PHASE_CAP_S:.1f}")
            if reasons and self.abort_reason is None:
                self.abort_reason = f"[{label}] " + "; ".join(reasons)

        if self.abort_reason is not None:
            raise TransplantResourceAbort(self.abort_reason)

        return {
            "phase": label,
            "avail_ram_mib": round(avail_mib, 4),
            "inc_rss_mib": inc_rss,
            "cum_cpu_s": cum_cpu,
            "phase_wall_s": phase_wall,
        }

    def start_phase(self, label: str) -> Dict[str, Any]:
        self._phase_wall_t0 = time.perf_counter()
        self._stop_evt.clear()
        s = self.sample(f"Start_{label}")

        def _loop() -> None:
            while not self._stop_evt.wait(self.poll_interval_s):
                try:
                    self.sample(f"Periodic_{label}")
                except TransplantResourceAbort:
                    break

        self._thread = threading.Thread(target=_loop, daemon=True)
        self._thread.start()
        return s

    def stop_phase(self, label: str) -> Dict[str, Any]:
        self._stop_evt.set()
        if self._thread is not None:
            self._thread.join(timeout=2.0)
            self._thread = None
        return self.sample(f"End_{label}")

    def summary(self) -> Dict[str, Any]:
        with self._lock:
            return {
                "poll_interval_s": self.poll_interval_s,
                "periodic_plus_boundary_samples": self.sample_count,
                "min_avail_ram_mib": round(self.min_avail_ram_mib, 4) if self.sample_count else None,
                "max_inc_rss_mib": round(self.max_inc_rss_mib, 4),
                "max_cum_cpu_s": round(self.max_cum_cpu_s, 4),
                "cpu_cap_s": CPU_CAP_S,
                "avail_ram_floor_mib": AVAIL_RAM_FLOOR_MIB,
                "inc_rss_cap_mib": INC_RSS_CAP_MIB,
                "phase_wall_cap_s": WALL_PHASE_CAP_S,
                "abort_reason": self.abort_reason,
                "compliant": (
                    self.abort_reason is None
                    and self.min_avail_ram_mib >= AVAIL_RAM_FLOOR_MIB
                    and self.max_inc_rss_mib <= INC_RSS_CAP_MIB
                    and self.max_cum_cpu_s <= CPU_CAP_S
                ),
            }
