import argparse
import hashlib
import json
import shutil
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(r"D:\orraenix-consolidation-phase-a-20261212-v01")


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


parser = argparse.ArgumentParser()
parser.add_argument("--source-case", required=True)
parser.add_argument("--case", required=True)
args = parser.parse_args()
source = ROOT / "publication" / args.source_case
target = ROOT / "publication" / args.case
if target.exists():
    raise SystemExit(f"refusing to overwrite existing case: {target}")
source_db = source / "LocalAppData/KammiLinkV01/library_index.sqlite"
source_receipt = source / "PREPARATION-RECEIPT.json"
if not source_db.is_file() or not source_receipt.is_file():
    raise SystemExit("source case lacks the prepared SQLite catalog or receipt")
prep = json.loads(source_receipt.read_text(encoding="utf-8"))
target_local = target / "LocalAppData"
target_db = target_local / "KammiLinkV01/library_index.sqlite"
target_store = target_local / "KammiHybridRuntime/fob01-operational"
target_db.parent.mkdir(parents=True)
(target_store / "generations").mkdir(parents=True)
shutil.copy2(source_db, target_db)
if digest(source_db) != digest(target_db):
    raise SystemExit("copied input catalog digest mismatch")
receipt = {
    "schema": "orraenix-consolidation/clean-rebuild-preparation-v1",
    "captured_utc": datetime.now(timezone.utc).isoformat(),
    "source_case": args.source_case,
    "case": args.case,
    "source_generation": "none; empty derived store deliberately disables vector reuse",
    "fixture": prep["fixture"],
    "input_catalog_sha256": digest(target_db),
    "builder_store_state": {"current_pointer_present": False, "previous_pointer_present": False,
                             "prior_generations_present": False, "p4_bootstrap_store_present": False},
    "comparison_binding": "same fixture bytes, artifact identity, catalog bytes, model path, builder executable and policy as the matched reuse case",
    "production_accessed": False,
}
dest = target / "PREPARATION-RECEIPT.json"
dest.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(json.dumps({"case": args.case, "receipt": str(dest), "receipt_sha256": digest(dest),
                  "catalog_sha256": receipt["input_catalog_sha256"], "store_empty": True}, indent=2))
