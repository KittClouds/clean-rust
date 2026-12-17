from __future__ import annotations
import hashlib, json
from pathlib import Path

root = Path(__file__).resolve().parents[1]
cache = root / "data" / "source-cache-v04"
items = []
for p in sorted(cache.rglob("*")):
    if p.is_file():
        b = p.read_bytes()
        items.append({"path": p.relative_to(root).as_posix(), "bytes": len(b),
                      "sha256": hashlib.sha256(b).hexdigest()})
out = root / "results" / "15B-EXT-ACQUISITION-FAILURE-A004.json"
receipt = {"schema_version": "15B-EXT-ACQUISITION-FAILURE-v1", "attempt": "15B-ext-a004",
           "status": "failed_schema_binding", "stage": "FraCaS file verified; WSC273 returned 273 rows but its schema uses pronoun/options fields rather than option1/option2; rejected before scoring",
           "script": "scripts/acquire_locked_sources_a004.py", "partial_file_count": len(items),
           "partial_files": items, "no_benchmark_scoring": True, "no_training": True,
           "data_cache_preserved": True}
out.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
print(json.dumps({"receipt": out.as_posix(), "files": len(items),
                  "sha256": hashlib.sha256(out.read_bytes()).hexdigest()}, indent=2))
