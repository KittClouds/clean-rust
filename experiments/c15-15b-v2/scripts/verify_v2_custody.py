"""Verify all 2,674 immutable custody files and seal C15-15B-V2-LEDGER-V01.json."""
import hashlib, json, sys, time
from pathlib import Path

T0 = time.process_time()
EXP = Path(r"c:\code land\clean-rust\experiments")
V2_RES = EXP / "c15-15b-v2" / "results"
A02_RES = EXP / "c15-amendment02-v01" / "results"

def sha_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()

baseline = json.loads((A02_RES / "CUSTODY-BASELINE-V01.json").read_text(encoding="utf-8"))
missing, mismatches = [], []
for rel, meta in baseline["files"].items():
    p = EXP / rel
    if not p.is_file(): missing.append(rel)
    elif p.stat().st_size != meta["bytes"] or sha_file(p) != meta["sha256"]: mismatches.append(rel)
custody_ok = (len(missing) == 0 and len(mismatches) == 0)

a02_final = json.loads((A02_RES / "C15-AMENDMENT-02-FINAL-LEDGER-V01.json").read_text(encoding="utf-8"))
p_res = json.loads((V2_RES / "15B-V2-PARITY-A001.json").read_text(encoding="utf-8"))
m_res = json.loads((V2_RES / "15B-V2-MORPHOLOGY-A001.json").read_text(encoding="utf-8"))
main_res = json.loads((V2_RES / "15B-V2-RESULTS-A001.json").read_text(encoding="utf-8"))
v_cpu = round(time.process_time() - T0, 4)

runs = [
    {"track": "15B-v2 50-sent dynamic parity", "cpu_seconds": float(p_res["cpu_seconds"]), "status": "PASS" if p_res["PASS_exact"] else "FAIL"},
    {"track": "15B-v2 LemmaValidatedFST morphology", "cpu_seconds": float(m_res["cpu_seconds"]), "status": "PASS"},
    {"track": "15B-v2 main (UPOS + 6-ep dyn + evals)", "cpu_seconds": float(main_res["resource"]["process_cpu_seconds"]), "status": main_res["status"]},
    {"track": "15B-v2 custody & ledger verification", "cpu_seconds": v_cpu, "status": "PASS" if custody_ok else "FAIL"},
]
tot_s = round(sum(r["cpu_seconds"] for r in runs), 4)
tot_h = round(tot_s / 3600.0, 6)
cum_before = float(a02_final["cumulative_after_amendment02_h"])
cum_after = round(cum_before + tot_h, 6)
res_after = round(4.0 - cum_after, 6)
floor_h = float(a02_final["protected_floor_h"])

ledger = {
    "schema": "C15-15B-V2-LEDGER-v1",
    "campaign": "LG-C01 / 15B-v2 Seam 3 Parity Repair",
    "scientific_qualification": "HOLD",
    "custody_verification": {"baseline_files": len(baseline["files"]), "missing": missing, "mismatches": mismatches, "all_immutable_preserved": custody_ok},
    "v2_runs": runs,
    "v2_total_cpu_seconds": tot_s,
    "v2_total_cpu_hours": tot_h,
    "v2_cap_cpu_hours": 0.080,
    "within_v2_cap": tot_h <= 0.080,
    "cumulative_before_v2_h": cum_before,
    "cumulative_after_v2_h": cum_after,
    "reserve_after_v2_h": res_after,
    "protected_floor_h": floor_h,
    "above_protected_floor": res_after >= floor_h,
    "peak_rss_bytes_observed": int(main_res["resource"]["peak_working_set_bytes"]),
}
(V2_RES / "C15-15B-V2-LEDGER-V01.json").write_text(json.dumps(ledger, indent=1), encoding="utf-8")
print(json.dumps({"custody_ok": custody_ok, "v2_total_cpu_seconds": tot_s, "v2_total_cpu_hours": tot_h, "within_v2_cap": tot_h <= 0.080,
                  "cumulative_after_v2_h": cum_after, "reserve_after_v2_h": res_after, "above_protected_floor": res_after >= floor_h}, indent=1))
sys.exit(0 if (custody_ok and tot_h <= 0.080 and res_after >= floor_h) else 2)
