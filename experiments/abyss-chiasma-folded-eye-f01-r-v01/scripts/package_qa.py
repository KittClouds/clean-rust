import hashlib
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def main():
    parity = json.loads((ROOT / "results" / "INDEPENDENT-PARITY-V02.json").read_text(encoding="utf-8"))
    population = json.loads((ROOT / "POPULATION-MANIFEST-V01.json").read_text(encoding="utf-8"))
    build = json.loads((ROOT / "results" / "RELEASE-BINARY-RECEIPT-V01.json").read_text(encoding="utf-8"))
    native_test = json.loads((ROOT / "results" / "NATIVE-VERIFICATION-RECEIPT-V01.json").read_text(encoding="utf-8"))
    ledger = json.loads((ROOT / "resource" / "RESOURCE-LEDGER-V01.json").read_text(encoding="utf-8"))
    usage = [json.loads(x) for x in (ROOT / "resource" / "USAGE-LEDGER-V01.jsonl").read_text(encoding="utf-8").splitlines() if x]
    if parity["population_parity"]["rows"] != 144 or any(parity["population_parity"][k] for k in ("exact_576_mismatches", "exact_640_mismatches", "delivered_rn32_mismatches", "identity_mismatches")):
        raise AssertionError("population parity receipt not clean")
    if native_test["tests_passed"] != 18 or native_test["tests_failed"] != 0:
        raise AssertionError("final native verification receipt not clean")
    for row in build["binaries"]:
        path = Path(row["path"])
        if path.stat().st_size != row["bytes"] or sha(path) != row["sha256"]:
            raise AssertionError(f"release binary mismatch: {path}")
    for row in population["populations"]:
        path = ROOT / row["native_fixture"]
        if path.stat().st_size != row["native_fixture_bytes"] or sha(path) != row["native_fixture_sha256"]:
            raise AssertionError(f"frozen population mismatch: {row['population']}")
    for row in parity["population_parity"]["output_files"]:
        path = ROOT / row["path"]
        if sha(path) != row["sha256"]:
            raise AssertionError(f"parity output mismatch: {row['path']}")
    usage_cpu = sum(r.get("conservative_cpu_debit_seconds", r.get("cpu_seconds", 0)) for r in usage)
    usage_wall = sum(r.get("conservative_wall_debit_seconds", r.get("wall_seconds", 0)) for r in usage)
    if round(usage_cpu, 3) != ledger["cumulative_cpu_upper_seconds"] or round(usage_wall, 3) != ledger["cumulative_wall_upper_seconds"]:
        raise AssertionError("resource ledger and append-only journal do not reconcile")
    if ledger["target_directory"] != r"D:\abyss-chiasma-folded-eye-f01-r-target" or ledger["g_drive_disposition"] != "UNAVAILABLE__NO_G_WRITES":
        raise AssertionError("target or G-drive disposition mismatch")
    if not (ROOT / "results" / "PHASE-EXIT-RECEIPTS-V01.json").exists() or not (ROOT / "reports" / "SCIENTIST-HANDOFF-V01.md").exists():
        raise AssertionError("terminal review package is incomplete")
    result = {
        "schema": "CHIASMA-F01R-PACKAGE-QA-V01",
        "campaign": "abyss-chiasma-folded-eye-f01-r-v01",
        "status": "PASS__PARTIAL_EVIDENCE_PACKAGE_INTEGRITY",
        "frozen_population_rows": 144,
        "native_tests_passed": 18,
        "release_binaries_verified": len(build["binaries"]),
        "resource_journal_reconciled": True,
        "scientific_disposition": "PARTIAL__A003_INTEGRATED_OBSERVATORY_NOT_COMPLETE",
        "qualification": "HOLD"
    }
    (ROOT / "results" / "CAMPAIGN-PACKAGE-QA-V01.json").write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(result, sort_keys=True))

if __name__ == "__main__":
    main()
