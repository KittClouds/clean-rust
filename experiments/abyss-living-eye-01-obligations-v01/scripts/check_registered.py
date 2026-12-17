"""Read every registered record back from the Workbench and compare its artifact hashes with the files on disk. Read-only."""
import hashlib, json, re
from pathlib import Path
from wb import call

camp = Path(__file__).resolve().parents[1]
recs = json.loads((camp / "receipts/REGISTRATION.json").read_text(encoding="utf-8"))["records"]
got = call([("orraenix_source_read", {"domain": "notebook", "reference": {"key": {"domain_id": "notebook", "local_id": v["local_id"]},
                                       "revision_id": v["revision_id"]}, "offset": 0, "length": v["payload_length"]}) for v in recs.values()])
for k, g in zip(recs, got):
    text = g.get("data", "")
    assert hashlib.sha256(text.encode()).hexdigest() == recs[k]["payload_digest"], (k, str(g)[:300])
    for p, size, h in re.findall(r"^- (\S+) \| (\d+) bytes \| sha256 ([0-9a-f]{64})", text, re.M):
        now = hashlib.sha256((camp / p).read_bytes()).hexdigest() if (camp / p).exists() else "absent"
        if now != h:
            print(k, "CHANGED", p, "registered", h[:12], size, "now", now[:12])
