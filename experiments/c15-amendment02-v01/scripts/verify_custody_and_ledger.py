"""Verify all 2,674 immutable custody files against CUSTODY-BASELINE-V01.json and seal C15-AMENDMENT-02-FINAL-LEDGER-V01.json."""
import hashlib, json, os, sys, time
from pathlib import Path

T0 = time.process_time()
EXP = Path(r"c:\code land\clean-rust\experiments")
OUT = EXP / "c15-amendment02-v01"
RES = OUT / "results"

def sha_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()

baseline = json.loads((RES / "CUSTODY-BASELINE-V01.json").read_text(encoding="utf-8"))
files = baseline["files"]
mismatches = []
missing = []
for rel, meta in files.items():
    p = EXP / rel
    if not p.is_file():
        missing.append(rel)
    elif p.stat().st_size != meta["bytes"] or sha_file(p) != meta["sha256"]:
        mismatches.append(rel)

custody_ok = (len(missing) == 0 and len(mismatches) == 0)

# Load all Amendment 02 run CPU times
gate0 = json.loads((RES / "C15-RESOURCE-LEDGER-RECONCILED-V01.json").read_text(encoding="utf-8"))
v04_diag = json.loads((RES / "15A-V04-DIAG-V03-RUNS-V01.json").read_text(encoding="utf-8"))
v04_rcpt = json.loads((EXP / "omega-book-v04" / "run-15a-v04-a001" / "15A-V04-PRESEAL-RECEIPT-V01.json").read_text(encoding="utf-8"))
b_parity_fail = json.loads((RES / "15B-RS-PARITY-A001-COLLISION-PRONE-DRAFT-FAILED.json").read_text(encoding="utf-8"))
b_parity_pass = json.loads((RES / "15B-RS-PARITY-A001.json").read_text(encoding="utf-8"))
b_main = json.loads((RES / "15B-RS-RESULTS-A001.json").read_text(encoding="utf-8"))
b_morph = json.loads((RES / "15B-RS-MORPHOLOGY-A001.json").read_text(encoding="utf-8"))

verify_cpu = round(time.process_time() - T0, 4)

runs = [
    {"track": "Gate 0 (15-Ledger-Reconcile)", "cpu_seconds": float(gate0["gate0_cpu_seconds"]), "status": gate0["verdict"]},
    {"track": "15A-v04 Step 1 diag (read-only v03)", "cpu_seconds": float(v04_diag["cpu_seconds"]), "status": "PASS"},
    {"track": "15A-v04-a001 build & G16 seal", "cpu_seconds": float(v04_rcpt["resource"]["cpu_seconds"]), "status": v04_rcpt["status"]},
    {"track": "15B-rs parity draft (collision-prone failed)", "cpu_seconds": float(b_parity_fail["cpu_seconds"]), "status": "FAIL_PRESERVED"},
    {"track": "15B-rs parity (open-addressed)", "cpu_seconds": float(b_parity_pass["cpu_seconds"]), "status": "PASS"},
    {"track": "15B-rs-a001 main (10 epochs + evals)", "cpu_seconds": float(b_main["resource"]["process_cpu_seconds"]), "status": b_main["status"]},
    {"track": "15B-rs-a001 SuffixFST morphology", "cpu_seconds": float(b_morph["cpu_seconds"]), "status": "PASS"},
    {"track": "Final custody & ledger verification", "cpu_seconds": verify_cpu, "status": "PASS" if custody_ok else "FAIL"},
]

total_a02_s = round(sum(r["cpu_seconds"] for r in runs), 4)
total_a02_h = round(total_a02_s / 3600.0, 6)
cum_before_h = float(gate0["cumulative_before_amendment02_h"])
cum_after_h = round(cum_before_h + total_a02_h, 6)
reserve_after_h = round(4.0 - cum_after_h, 6)
floor_h = float(gate0["protected_floor_h"])

final_ledger = {
    "schema": "C15-AMENDMENT-02-FINAL-LEDGER-v1",
    "campaign": "LG-C01 / Commission 15 Amendment 02",
    "scientific_qualification": "HOLD",
    "custody_verification": {
        "baseline_files": len(files),
        "missing": missing,
        "mismatches": mismatches,
        "all_immutable_preserved": custody_ok,
    },
    "amendment02_runs": runs,
    "amendment02_total_cpu_seconds": total_a02_s,
    "amendment02_total_cpu_hours": total_a02_h,
    "amendment02_cap_cpu_hours": 0.110,
    "within_amendment02_cap": total_a02_h <= 0.110,
    "cumulative_before_amendment02_h": cum_before_h,
    "cumulative_after_amendment02_h": cum_after_h,
    "reserve_after_amendment02_h": reserve_after_h,
    "protected_floor_h": floor_h,
    "above_protected_floor": reserve_after_h >= floor_h,
    "peak_rss_bytes_observed": max(
        int(b_parity_fail["peak_working_set_bytes"]),
        int(b_parity_pass["peak_working_set_bytes"]),
        int(b_main["resource"]["peak_working_set_bytes"]),
    ),
}
(RES / "C15-AMENDMENT-02-FINAL-LEDGER-V01.json").write_text(json.dumps(final_ledger, indent=1), encoding="utf-8")
print(json.dumps({
    "all_immutable_preserved": custody_ok,
    "baseline_files": len(files),
    "amendment02_total_cpu_seconds": total_a02_s,
    "amendment02_total_cpu_hours": total_a02_h,
    "cumulative_after_amendment02_h": cum_after_h,
    "reserve_after_amendment02_h": reserve_after_h,
    "above_protected_floor": reserve_after_h >= floor_h,
}, indent=1))
sys.exit(0 if (custody_ok and total_a02_h <= 0.110 and reserve_after_h >= floor_h) else 2)
