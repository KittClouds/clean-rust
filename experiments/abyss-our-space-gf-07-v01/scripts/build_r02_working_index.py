#!/usr/bin/env python3
"""Create bounded R02 index pages for the verified GF-07 working set."""
import hashlib
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
receipt = json.loads((ROOT/"results/GF07-ORRAENIX-WORKING-REGISTRATION-READBACK-V01.json").read_bytes())
records = receipt["records"]
pages = []
for part, start in enumerate(range(0, len(records), 14), 1):
    group = records[start:start+14]
    lines = ["# ABYSS GF-07 · verified R02 working publication index", "",
             "Shared Notebook working records; exact revision and full payload readback verified. This index is not a permanent Library run.",
             f"Page {part}; records {start+1}-{start+len(group)} of {len(records)}.", ""]
    for item in group:
        lines.append(f"- `{item['local_id']}` · `{item['revision_id']}` · SHA-256 `{item['payload_digest']}` · {item['payload_length']} bytes")
    lines.extend(["", "Qualification HOLD. Kammi V3 was not used."])
    text = "\n".join(lines) + "\n"
    raw = text.encode("utf-8")
    if len(raw) > 3500:
        raise SystemExit(f"index page {part} exceeds bound: {len(raw)}")
    pages.append({"local_id":f"abyss-gf07-working-registration-index-p{part:02}-v01",
                  "title":f"ABYSS GF-07 verified R02 working index · part {part}",
                  "text":text,"bytes":len(raw),"sha256":hashlib.sha256(raw).hexdigest()})
out={"schema":"gf07.orraenix-working-index-package.v1","record_count":len(records),"pages":pages}
(ROOT/"results/GF07-R02-WORKING-INDEX-PACKAGE-V01.json").write_text(json.dumps(out,indent=2)+"\n",encoding="utf-8",newline="\n")
print(json.dumps({"records":len(records),"index_pages":len(pages),"bytes":[p["bytes"] for p in pages]},separators=(",",":")))
