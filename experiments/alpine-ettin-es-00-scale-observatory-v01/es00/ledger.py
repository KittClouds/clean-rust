"""Stage journal, supervised cell ledger and headroom guard for ES-00."""
from __future__ import annotations

import json
import time
from datetime import datetime, timezone

from es00 import paths
from es00.supervisor import machine_memory, run_cell

JOURNAL = paths.MAN / "EXECUTION-STAGE-JOURNAL.json"
CELLS = paths.RAW / "cells.jsonl"
HEADROOM_MARGIN_MIB = 1536


def now():
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def journal(stage, status, note="", **extra):
    paths.MAN.mkdir(exist_ok=True)
    j = json.loads(JOURNAL.read_text(encoding="utf-8")) if JOURNAL.exists() else {
        "schema": "es00.stage_journal/1", "campaign_start_utc": now(), "events": []}
    j["events"].append({"utc": now(), "stage": stage, "status": status, "note": note, **extra})
    JOURNAL.write_text(json.dumps(j, indent=1), encoding="utf-8")


def cell(label, module, func, args, deadline_s=120.0, mem_cap_mib=4096):
    """Run one supervised cell with the headroom guard. Every record (including stops) is appended to raw/cells.jsonl."""
    paths.RAW.mkdir(exist_ok=True)
    mm = machine_memory()
    if mm["commit_avail_mib"] < mem_cap_mib + HEADROOM_MARGIN_MIB:
        rec = {"label": label, "module": module, "func": func, "args": args, "outcome": "RESOURCE_STOP_HEADROOM",
               "machine": mm, "result": None, "wall_s": 0.0}
    else:
        rec = run_cell(module, func, args, deadline_s, mem_cap_mib, label)
        rec["machine_before"] = mm
    rec["utc"] = now()
    with open(CELLS, "a", encoding="utf-8") as f:
        f.write(json.dumps(rec, default=str) + "\n")
    return rec


def timed(fn, *a, **k):
    t = time.perf_counter()
    out = fn(*a, **k)
    return out, time.perf_counter() - t
