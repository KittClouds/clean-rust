import hashlib
import json
import time
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "results" / "ARTIFACT-SHA256-MANIFEST-V01.json"

def main():
    started = time.perf_counter()
    files = []
    total_bytes = 0
    for path in sorted(ROOT.rglob("*")):
        if not path.is_file() or path == OUT or "__pycache__" in path.parts or path.suffix == ".pyc" or path.name.endswith(".tmp"):
            continue
        raw = path.read_bytes()
        rel = path.relative_to(ROOT).as_posix()
        files.append({"path": rel, "bytes": len(raw), "sha256": hashlib.sha256(raw).hexdigest()})
        total_bytes += len(raw)
    elapsed_ms = round((time.perf_counter() - started) * 1000, 3)
    ledger = json.loads((ROOT / "resource" / "RESOURCE-LEDGER-V01.json").read_text(encoding="utf-8"))
    usage = [json.loads(line) for line in (ROOT / "resource" / "USAGE-LEDGER-V01.jsonl").read_text(encoding="utf-8").splitlines() if line]
    result = {
        "schema": "CHIASMA-F01R-ARTIFACT-SHA256-MANIFEST-V01",
        "campaign": "abyss-chiasma-folded-eye-f01-r-v01",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "artifact_count": len(files),
        "total_bytes": total_bytes,
        "manifest_self_hash_excluded": True,
        "external_registration_readback_excluded": True,
        "external_build_outputs": "D target binaries are outside the campaign root and are hash-pinned in results/RELEASE-BINARY-RECEIPT-V01.json",
        "manifest_generation_elapsed_ms": elapsed_ms,
        "resource_snapshot": {
            "usage_rows_at_seal": len(usage),
            "cpu_upper_seconds": ledger["cumulative_cpu_upper_seconds"],
            "cpu_remaining_seconds": ledger["remaining_cpu_seconds"],
            "wall_upper_seconds": ledger["cumulative_wall_upper_seconds"],
            "wall_remaining_seconds": ledger["remaining_wall_seconds"],
            "target_directory": ledger["target_directory"],
            "g_disposition": ledger["g_drive_disposition"]
        },
        "files": files
    }
    OUT.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({"artifact_count": len(files), "total_bytes": total_bytes, "manifest_generation_elapsed_ms": elapsed_ms}, sort_keys=True))

if __name__ == "__main__":
    main()
