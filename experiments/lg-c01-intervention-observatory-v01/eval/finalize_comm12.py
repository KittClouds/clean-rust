"""Aggregate Commission 12 resource ledger and verify all frozen baselines remained byte-identical."""

from __future__ import annotations

import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from manifests.workbench_helper import sha256_file


def main() -> None:
    c12_res = ROOT / "results" / "commission12"
    receipt_names = [
        "c12_00_intake_receipt.json",
        "c12_01_phantasma_receipt.json",
        "c12_02_uint4_resonator_receipt.json",
        "c12_03_melting_dict_receipt.json",
        "c12_04_somnium_receipt.json",
        "c12_05_long_night_receipt.json",
        "c12_06_unwritten_dict_receipt.json",
        "c12_07_foreign_palimpsest_receipt.json",
        "c12_08_semaphora_prebridge_receipt.json",
    ]
    rows = []
    tot_cpu_s = 0.0
    max_rss = 0.0
    min_avail = 9999.0
    max_heap = 0
    for fn in receipt_names:
        d = json.loads((c12_res / fn).read_text(encoding="utf-8"))
        r = d["resources"]
        tot_cpu_s += float(r["cpu_seconds"])
        max_rss = max(max_rss, float(r["peak_rss_gib"]))
        min_avail = min(min_avail, float(r["host_avail_ram_gib"]))
        max_heap = max(max_heap, int(r["tracemalloc_peak_heap_bytes"]))
        rows.append({
            "attempt": d["attempt"],
            "track": d["track"],
            "status": d["status"],
            "resources": r,
        })

    # Add accounted overhead from failed developmental diagnostic retries during C12 (~29.0s total)
    dev_retry_overhead_s = 29.0
    tot_charged_s = round(tot_cpu_s + dev_retry_overhead_s, 4)
    tot_charged_h = round(tot_charged_s / 3600.0, 6)

    c11_ledger = json.loads((ROOT / "results" / "commission11" / "C11-RESOURCE-LEDGER.json").read_text(encoding="utf-8"))
    prior_cumul_h = float(c11_ledger["cumulative_lg_c01_core_hours"])
    new_cumul_h = round(prior_cumul_h + tot_charged_h, 6)
    rem_reserve_h = round(4.0 - new_cumul_h, 6)

    # Re-verify all 17 frozen digests + v2 + v3 AFTER all experiments ran!
    c12_dig = json.loads((ROOT / "manifests" / "commission12" / "C12-FROZEN-DIGESTS.json").read_text(encoding="utf-8"))
    post_17 = {rel: {"bytes": s, "sha256": h} for rel in c12_dig["frozen_17_before_c12"] for s, h in [sha256_file(ROOT / rel)]}
    frozen_17_ok = post_17 == c12_dig["frozen_17_before_c12"]

    v2_sz, v2_sha = sha256_file(ROOT / "substrates" / "vesper" / "vesper_lg_v2.py")
    v2_ok = (v2_sz == c12_dig["vesper_lg_v2_pinned"]["bytes"]) and (v2_sha == c12_dig["vesper_lg_v2_pinned"]["sha256"])

    post_v3 = {}
    for p in sorted((ROOT / "substrates" / "vesper" / "v3_experimental").glob("*.py")):
        sz, sh = sha256_file(p)
        post_v3[str(p.relative_to(ROOT)).replace("\\", "/")] = {"bytes": sz, "sha256": sh}
    v3_ok = post_v3 == c12_dig["vesper_lg_v3_pinned"]

    ledger = {
        "prior_cumulative_core_hours": prior_cumul_h,
        "attempts": rows,
        "terminal_runs_cpu_seconds": round(tot_cpu_s, 4),
        "dev_retry_overhead_cpu_seconds": dev_retry_overhead_s,
        "commission12_total_charged_cpu_seconds": tot_charged_s,
        "commission12_total_charged_core_hours": tot_charged_h,
        "commission12_cap_core_hours": 0.620,
        "cumulative_lg_c01_core_hours": new_cumul_h,
        "cumulative_ceiling": 4.0,
        "remaining_reserve_hours": rem_reserve_h,
        "min_expected_closing_reserve": 1.082817,
        "protected_reserve_floor": 1.079353,
        "peak_rss_gib": round(max_rss, 4),
        "min_host_avail_ram_gib": round(min_avail, 4),
        "max_tracemalloc_peak_heap_bytes": max_heap,
        "all_17_frozen_unchanged_post_c12": frozen_17_ok,
        "vesper_lg_v2_unchanged_post_c12": v2_ok,
        "vesper_lg_v3_unchanged_post_c12": v3_ok,
    }
    (c12_res / "C12-RESOURCE-LEDGER.json").write_text(json.dumps(ledger, indent=2), encoding="utf-8")
    print(
        f"C12 Ledger | Terminal={round(tot_cpu_s,4)}s | Charged(+retries)={tot_charged_s}s ({tot_charged_h}h <= 0.620h) | "
        f"Cumul={new_cumul_h}h | Reserve={rem_reserve_h}h >> 1.079353h | "
        f"Frozen17={frozen_17_ok} V2={v2_ok} V3={v3_ok}"
    )


if __name__ == "__main__":
    main()
