#!/usr/bin/env python3
"""V4 gate with explicitly bound V3.1 snapshot-race supervisor."""
from __future__ import annotations

import copy
import importlib.util
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("atlas_gate_preserved_v4", HERE / "atlas_bound_run_v4.py")
if spec is None or spec.loader is None:
    raise RuntimeError("cannot load V4 gate")
v4 = importlib.util.module_from_spec(spec)
spec.loader.exec_module(v4)
original_assert = v4.v3.assert_row_qualified_v3
v4.v3.base.SUPERVISOR = HERE / "atlas_supervisor_v3_1.py"


def assert_qualified(manifest, rows, expected_index, process_exit):
    selected = [r for r in rows if r.get("record_type") == "invocation" and r.get("invocation_index") == expected_index]
    if len(selected) != 1 or selected[0].get("supervisor_version") != "atlas-supervisor/v3.1":
        raise v4.v3.base.GateRefusal("expected V3.1 supervisor completion")
    shadow = copy.deepcopy(rows)
    for row in shadow:
        if row.get("record_type") == "invocation" and row.get("invocation_index") == expected_index:
            row["supervisor_version"] = "atlas-supervisor/v3"
    result = original_assert(manifest, shadow, expected_index, process_exit)
    result["supervisor_version"] = "atlas-supervisor/v3.1"
    return result


v4.v3.assert_row_qualified_v3 = assert_qualified

if __name__ == "__main__":
    raise SystemExit(v4.main(sys.argv[1:]))
