from __future__ import annotations
import hashlib, json
from pathlib import Path

root = Path(__file__).resolve().parents[1]
cache = root / "data" / "source-cache-v05"
items = []
for p in sorted(cache.rglob("*")):
    if p.is_file():
        b = p.read_bytes()
        items.append({"path": p.relative_to(root).as_posix(), "bytes": len(b),
                      "sha256": hashlib.sha256(b).hexdigest()})
out = root / "results" / "15B-EXT-ACQUISITION-FAILURE-A005.json"
receipt = {"schema_version": "15B-EXT-ACQUISITION-FAILURE-v1", "attempt": "15B-ext-a005",
           "status": "failed_schema_mapping_check", "stage": "Git and Hugging Face byte hashes passed; WSC273 273-row schema was observed and the tentative option1/option2 field check rejected it before scoring",
           "script": "scripts/acquire_locked_sources_a005.py", "partial_file_count": len(items),
           "partial_files": items, "no_benchmark_scoring": True, "no_training": True,
           "data_cache_preserved": True}
out.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
print(json.dumps({"receipt": out.as_posix(), "files": len(items),
                  "sha256": hashlib.sha256(out.read_bytes()).hexdigest()}, indent=2))
