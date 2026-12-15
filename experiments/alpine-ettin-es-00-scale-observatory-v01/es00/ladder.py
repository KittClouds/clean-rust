"""Generic one-axis ladder: run supervised cells in order, stop at the first non-OK point (recorded with the last OK point)."""
from __future__ import annotations

import os

from es00.ledger import cell


def run_ladder(name, points, module, func, args_for, deadline_s=300.0, mem_cap_mib=None, log=print):
    mem_cap_mib = mem_cap_mib or int(os.environ.get("ES00_CAP_MIB", "4096"))
    recs, last_ok, first_stop = [], None, None
    for pt in points:
        rec = cell(f"{name}:{pt}", module, func, args_for(pt), deadline_s, mem_cap_mib)
        rec["point"] = pt
        recs.append(rec)
        log(f"{name} {pt} {rec['outcome']} wall {rec.get('wall_s', 0):.1f}s peak_commit {rec.get('observed_peak_commit_mib', 0):.0f}MiB")
        if rec["outcome"] == "OK":
            last_ok = pt
        else:
            first_stop = {"point": pt, "outcome": rec["outcome"], "stderr_tail": rec.get("stderr_tail", "")[-400:]}
            break
    unexecuted = [p for p in points if p not in [r["point"] for r in recs]]
    return {"ladder": name, "records": recs, "last_ok": last_ok, "first_stop": first_stop, "not_executed": unexecuted}
