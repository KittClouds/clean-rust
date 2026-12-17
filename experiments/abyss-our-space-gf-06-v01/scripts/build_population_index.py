#!/usr/bin/env python3
"""Emit a deterministic JSONL index derived only from the frozen population manifest."""
import hashlib
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
manifest_path = ROOT / "data" / "fixtures" / "POPULATION-MANIFEST-GF06-V02.json"
manifest = json.loads(manifest_path.read_bytes())
rows = []
for entry in manifest["populations"]:
    rows.append(entry)
rows.append({"role":"CONTROL-PLAN","generation":"static",
             "source_snapshot_id":"gf06-control-plan-v01",
             "file":manifest["control_plan"]["file"],
             "sha256":manifest["control_plan"]["sha256"],
             "bytes":manifest["control_plan"]["bytes"],
             "objects":0,"typed_relations":0,"consumers":0,"dimension":0})
path = ROOT / "data" / "fixtures" / "POPULATION-INDEX-GF06-V01.jsonl"
payload = "".join(json.dumps(row, sort_keys=True, separators=(",",":")) + "\n" for row in rows).encode("utf-8")
path.write_bytes(payload)
print(json.dumps({"records":len(rows),"bytes":len(payload),
                  "sha256":hashlib.sha256(payload).hexdigest(),
                  "population_manifest_sha256":hashlib.sha256(manifest_path.read_bytes()).hexdigest()},
                 separators=(",",":")))
