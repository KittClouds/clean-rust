import json, hashlib, os
r = json.load(open("receipts/LIBRARY-READBACK-ROB02B-B1-INSTRUMENT-V01-A001.json", encoding="utf-8"))
bad = []
for a in r["artifacts"]:
    p = a["canonical_path"]
    if p.startswith("\\?\\"):
        p = p[4:]
    if not os.path.exists(p):
        bad.append(("missing", a["label"])); continue
    h = hashlib.sha256(open(p, "rb").read()).hexdigest()
    if h != a["sha256"]:
        bad.append(("hash", a["label"]))
print("artifacts", len(r["artifacts"]), "mismatches", bad)
print("run active", r["run"]["active"], "authority", r["run"]["authority_status"])
