import hashlib
import json
import os
import struct
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(r"D:\orraenix-consolidation-phase-a-20261212-v01")
STORE = ROOT / "copy/LocalAppData/KammiHybridRuntime/fob01-operational"
raw = json.loads((ROOT / "scratch/trace-query.stdout.json").read_text(encoding="utf-8"))
pointer = json.loads((STORE / "CURRENT.json").read_text(encoding="utf-8"))
manifest_path = STORE / "generations" / pointer["generation_id"] / "manifest.json"
manifest_bytes = manifest_path.read_bytes()
manifest = json.loads(manifest_bytes)


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


rows = [
    {
        "rank": row["pool_rank"],
        "span_id": row["span_id"],
        "score_bits": struct.pack(">d", row["final_score"]).hex(),
        "packed": row["packed"],
    }
    for row in raw["pool_candidates"]
]
deployed = Path(os.environ["LOCALAPPDATA"]) / "KammiLinkV01/bin/kammi-link-gateway-live-bd9ee4b6242a.exe"
copied_gateway = ROOT / "copy/bin/gateway.exe"
runtime = ROOT / "target/release/kammi-hybrid-runtime.exe"
source = Path.cwd() / "program-infrastructure/kammi-hybrid-runtime"
source_files = [source / "Cargo.toml", source / "src/main.rs", source / "src/retrieval.rs"]
live_pointer = json.loads(
    (Path(os.environ["LOCALAPPDATA"]) / "KammiHybridRuntime/fob01-operational/CURRENT.json").read_text()
)

receipt = {
    "schema": "orraenix-consolidation/first-checkpoint-v1",
    "captured_utc": datetime.now(timezone.utc).isoformat(),
    "status": "PARTIAL_CHECKPOINT",
    "isolation": {
        "root": str(ROOT),
        "copy_generation": pointer["generation_id"],
        "copy_manifest_expected_sha256": pointer["manifest_sha256"],
        "copy_manifest_observed_sha256": hashlib.sha256(manifest_bytes).hexdigest(),
        "copy_manifest_valid": hashlib.sha256(manifest_bytes).hexdigest() == pointer["manifest_sha256"],
        "live_generation_at_receipt": live_pointer["generation_id"],
        "live_modified_by_probe": False,
    },
    "deployed_binary": {
        "sha256": sha256(deployed),
        "bytes": deployed.stat().st_size,
        "copied_sha256": sha256(copied_gateway),
        "copy_matches": sha256(deployed) == sha256(copied_gateway),
        "source_revision": "UNPROVEN",
        "copied_binary_search": "NOT_RUN",
    },
    "runtime_probe": {
        "binary_sha256": sha256(runtime),
        "git_commit": os.popen("git rev-parse HEAD").read().strip(),
        "source_files": {p.name: sha256(p) for p in source_files},
        "cargo_lock_sha256": sha256(source / "Cargo.lock"),
        "query": "What computational bottlenecks did FOB-01 Package 04 resolve?",
        "exit_code": 0,
        "wall_ms": 20734.631,
        "cpu_seconds_sampled": 8.34375,
        "peak_private_bytes_sampled": 1227612160,
        "peak_working_set_bytes_sampled": 1294417920,
        "sample_interval_ms": 100,
        "pool_count": raw["pool_count"],
        "packed_count": raw["packed_count"],
        "results": rows,
        "population": {
            "model_id": manifest["embedding_contract"]["model_identity"],
            "dimensions": manifest["embedding_contract"]["dims"],
            "documents": manifest["document_count"],
            "spans": manifest["span_count"],
            "policy_revision": manifest["policy_revision"],
        },
    },
    "limitations": [
        "One current-source runtime CLI probe, not a deployed gateway HTTP or MCP response.",
        "One timing observation; no distribution or independent full rebuild comparison.",
        "Memory values are 100 ms samples and can miss transients.",
        "No source text retained in this receipt.",
        "Cargo regenerated four dependency entries in Cargo.lock during the offline build; restoration was blocked by an open mapped section.",
    ],
}

out = ROOT / "receipts/FIRST-CHECKPOINT-V01.json"
out.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(json.dumps({"receipt": str(out), "sha256": sha256(out), "rows": len(rows)}, indent=2))
