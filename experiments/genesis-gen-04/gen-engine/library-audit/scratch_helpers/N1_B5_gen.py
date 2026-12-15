import json, sys, datetime, os

# usage: N1_B5_gen.py <query_id> <spec_file> <out_file>
# spec lines: doc_number|grade|relation_tag|notes   (unlisted docs = 0 / unrelated / "")
qid, spec, out_file = sys.argv[1], sys.argv[2], sys.argv[3]
recs = {}
with open(spec, encoding="utf-8") as f:
    for raw in f:
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split("|", 3)
        n = int(parts[0])
        g = parts[1].strip()
        tag = parts[2].strip()
        note = parts[3].strip() if len(parts) > 3 else ""
        if n in recs:
            raise SystemExit("duplicate spec line for doc %d" % n)
        grade = "unresolved" if g == "unresolved" else int(g)
        recs[n] = (grade, tag, note)

records = []
for n in range(1, 201):
    if n in recs:
        grade, tag, note = recs[n]
    else:
        grade, tag, note = 0, "unrelated", ""
    if grade == 0 and tag == "unrelated":
        assert note == "", "note must be empty for 0/unrelated doc %d" % n
    else:
        assert note, "note required for doc %d" % n
        assert len(note.split()) <= 25, "note too long for doc %d" % n
    records.append({"doc_id": "G4V2-DOC-%03d" % n, "grade": grade,
                    "relation_tag": tag, "notes": note})

doc = {
    "query_id": qid,
    "annotator": "N1",
    "records": records,
    "provenance": {
        "role": "annotator",
        "annotator_id": "N1",
        "session": "unknown",
        "model": "claude-haiku-5-5",
        "batch": "B5",
        "date_utc": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    },
}
os.makedirs(os.path.dirname(out_file), exist_ok=True)
with open(out_file, "w", encoding="utf-8") as f:
    json.dump(doc, f, ensure_ascii=False, indent=1)

# validate by re-parsing
with open(out_file, encoding="utf-8") as f:
    chk = json.load(f)
ids = [r["doc_id"] for r in chk["records"]]
assert len(ids) == 200 and len(set(ids)) == 200, "bad record count"
counts = {k: 0 for k in ["3", "2", "1", "0", "unresolved"]}
for r in chk["records"]:
    counts[str(r["grade"])] += 1
print(qid, "OK", "records=%d" % len(ids), "counts=" + json.dumps(counts))
