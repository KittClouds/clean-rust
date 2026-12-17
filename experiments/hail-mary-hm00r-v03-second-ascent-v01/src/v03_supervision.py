"""Read-only adapters importing Alpine Ettin ES-00 supervisor, ledger, constructive DP, and AE-04 cost tools.

Maintains strict donor custody: zero edits to any alpine-ettin-* directory.
"""

from __future__ import annotations

import json
from pathlib import Path
import sys
import time
from typing import Any

EXPS_ROOT = Path(r"c:\code land\clean-rust\experiments")
ES00_ROOT = EXPS_ROOT / "alpine-ettin-es-00-scale-observatory-v01"
AE04_ROOT = EXPS_ROOT / "alpine-ettin-ae-04-geometry-of-foresight-v01"
AE04R_ROOT = EXPS_ROOT / "alpine-ettin-ae-04r-geometry-of-transfer-v01"

for p in (ES00_ROOT, AE04_ROOT, AE04R_ROOT):
    if str(p) not in sys.path:
        sys.path.insert(0, str(p))

from es00.supervisor import machine_memory, proc_memory, self_report  # noqa: E402
from es00.ledger import HEADROOM_MARGIN_MIB  # noqa: E402
from ae04r import constructive as C  # noqa: E402


def check_host_headroom(mem_cap_mib: int = 2048) -> tuple[bool, dict[str, Any]]:
    mm = machine_memory()
    ok = mm["commit_avail_mib"] >= (mem_cap_mib + HEADROOM_MARGIN_MIB)
    return ok, mm


def compute_dev_constructive_oracle(
    reuse_savings_per_slot: tuple[int, ...] = (4, 4, 4, 4),
    acq_cost: int = 5,
    budget_slots: int = 2,
) -> dict[str, Any]:
    """Uses read-only ae04r.constructive DP to verify exact optimal vs greedy prerequisite credit on a W08/V03 chain."""
    from fractions import Fraction as F

    # Model acquisition slot as constructive prerequisite step yielding bridge/reuse value only if subsequent reuse reached
    c0 = C.Component(
        name="Motif0",
        init=0,
        actions={"acq": lambda s: ((F(1), min(s + 1, 2)),), "skip": lambda s: ((F(1), s),)},
        reward=lambda s: F(reuse_savings_per_slot[0] if s >= 1 else 0),
    )
    c1 = C.Component(
        name="Motif1",
        init=0,
        actions={"acq": lambda s: ((F(1), min(s + 1, 2)),), "skip": lambda s: ((F(1), s),)},
        reward=lambda s: F(reuse_savings_per_slot[1] if s >= 1 else 0),
    )
    cp = C.Composite([c0, c1])
    opt_val, memo = C.optimal(cp, budget_slots)
    greedy_val, _ = C.greedy_immediate(cp, budget_slots)
    fixed_val, alloc, _ = C.best_fixed_allocation(cp, budget_slots)
    return {
        "optimal": float(opt_val),
        "greedy": float(greedy_val),
        "fixed_alloc": float(fixed_val),
        "best_alloc": list(alloc),
        "memo_states": len(memo),
    }


def record_supervisor_cell(
    ledger_path: Path,
    label: str,
    status: str,
    cpu_s: float,
    wall_s: float,
    extra: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Logs host headroom, current process WS/Private Commit via ES-00 ctypes, and exact cell timings."""
    ledger_path.parent.mkdir(parents=True, exist_ok=True)
    mm = machine_memory()
    pm = self_report()
    rec = {
        "label": label,
        "status": status,
        "cpu_s": round(cpu_s, 4),
        "wall_s": round(wall_s, 4),
        "peak_ws_mib": round(pm["peak_ws_mib"], 2),
        "peak_commit_mib": round(pm["peak_commit_mib"], 2),
        "host_commit_avail_mib": round(mm["commit_avail_mib"], 1),
        "host_mem_load_pct": mm["memory_load_pct"],
        "ts_epoch": round(time.time(), 2),
        "extra": extra or {},
    }
    with ledger_path.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(rec) + "\n")
    return rec
