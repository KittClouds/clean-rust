"""Build the three B1 reference ledgers and the freeze record.
A = source and root ledger (documents, fetch provenance, hashes, lineage, freshness, partition).
B = needs and queries ledger (pilot and audit information needs, queries, origin classes, freeze hashes).
C = judgment ledger (pilot grades, calibration, typed annotations, audit grades, with agreement counts).
Ledgers hold identifiers, paths, hashes and counts. They contain no source passage text.
"""
import json, hashlib, os, re, datetime
NOW = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
def sha(p): return hashlib.sha256(open(p, "rb").read()).hexdigest()
def J(p): return json.load(open(p, encoding="utf-8"))

part = J("receipts/B1_PARTITION_V01.json")
seg_all = J("receipts/B1_SEGMENTATION_ALL_V01.json")["documents"]
partial = J("receipts/ROB02B_SOURCE_QUERY_MANIFEST_V01_partial.json")
urls = {}
for s in partial["sources"]:
    urls[s["stem"]] = {"url": s["url"], "retrieved_utc": s["retrieved_utc_first_fetch"], "http": 200, "log": "receipts/ROB02B_SOURCE_QUERY_MANIFEST_V01_partial.json"}
for line in open("receipts/fetch_times_a2.txt", encoding="utf-8"):
    parts = [x.strip() for x in line.split("|")]
    if len(parts) < 4: continue
    name, url, t, code = parts[0], parts[1], parts[2], parts[3]
    stem = os.path.splitext(name)[0]
    if stem.endswith(".html") or stem.endswith(".md"): stem = os.path.splitext(stem)[0]
    urls[stem] = {"url": url, "retrieved_utc": t, "http": int(code.split()[-1]), "log": "receipts/fetch_times_a2.txt"}

# ---- Ledger A
A = []
for root, v in sorted(part["root_table"].items()):
    for d in v["members"]:
        f = [x for x in os.listdir("sources") if os.path.splitext(x)[0] == d or x.startswith(d + ".")]
        f = [x for x in f if not x.startswith("fetch_times")]
        fn = f[0] if f else None
        raw = sha(os.path.join("sources", fn)) if fn else None
        A.append({"document": d, "source_file": f"sources/{fn}" if fn else None, "raw_sha256": raw,
                  "text_file": f"text/{d}.txt", "text_sha256": seg_all[d]["text_sha256"],
                  "passage_count": seg_all[d]["passage_count"], "root": root,
                  "territory": v["territory"], "freshness": v["freshness"], "partition": v["partition"],
                  "provenance": urls.get(d)})
A_obj = {"schema": "rob02b.b1_ledger_A_sources_roots/v01", "recorded_utc": NOW,
         "documents": len(A), "roots": len(part["root_table"]), "rows": A}
json.dump(A_obj, open("receipts/B1_LEDGER_A_SOURCES_ROOTS_V01.json", "w", encoding="utf-8"), indent=1, ensure_ascii=False)

# ---- Ledger B
pilot_q = J("receipts/B1_PILOT_QUERIES_FROZEN_V01.json")
audit_q = J("receipts/B1_AUDIT_NEEDS_QUERIES_FROZEN_V01.json")
B_obj = {"schema": "rob02b.b1_ledger_B_needs_queries/v01", "recorded_utc": NOW,
         "origin_class_note": "Pilot needs were written by the author from the source's own opening text. Audit needs were written by curator subagents from the first 150 paragraphs of each root. Both are curator-derived, not natural user queries.",
         "pilot_frozen": {"path": "receipts/B1_PILOT_QUERIES_FROZEN_V01.json", "sha256": sha("receipts/B1_PILOT_QUERIES_FROZEN_V01.json"), "frozen_utc": pilot_q["frozen_utc"], "pilots": list(pilot_q["pilots"])},
         "audit_frozen": {"path": "receipts/B1_AUDIT_NEEDS_QUERIES_FROZEN_V01.json", "sha256": sha("receipts/B1_AUDIT_NEEDS_QUERIES_FROZEN_V01.json"), "frozen_utc": audit_q["frozen_utc"], "roots": len(audit_q["roots"]), "needs": sum(len(r["needs"]) for r in audit_q["roots"]), "queries": sum(len(n["queries"]) for r in audit_q["roots"] for n in r["needs"])},
         "pilot_needs": {k: v["information_needs"] for k, v in pilot_q["pilots"].items()},
         "pilot_queries": {k: v["queries"] for k, v in pilot_q["pilots"].items()}}
json.dump(B_obj, open("receipts/B1_LEDGER_B_NEEDS_QUERIES_V01.json", "w", encoding="utf-8"), indent=1, ensure_ascii=False)

# ---- Ledger C
C_obj = {"schema": "rob02b.b1_ledger_C_judgments/v01", "recorded_utc": NOW,
         "independence_note": "All judgments are single-reviewer AI labels from subagents in this session, blind to queries and to each other's outputs. None is human-adjudicated.",
         "pilot_grades": J("receipts/B1_PILOT_GRADING_V01.json")["pilots"],
         "calibration": {"C1_reassessment": {"n": 15, "agreement_with_first_pass": 14, "disagreement": {"item": "R13", "passage_id": "D1-P050", "first_pass": 1, "reassessment": 2}, "file": "grading/calibration/C1_scored.json", "sha256": sha("grading/calibration/C1_scored.json")},
                         "C2_contrast_pairs": {"n": 16, "pass": 14, "rank_correct": 16, "failures": [{"pair": "K10", "reason": "topical passage graded 2 by assessor; first pass 1"}, {"pair": "K15", "reason": "topical passage graded 2 by assessor; first pass 1"}], "file": "grading/calibration/C2_scored.json", "sha256": sha("grading/calibration/C2_scored.json")}},
         "typed_annotation": {p: {"file": f"annotation/{p}_typed.json", "sha256": sha(f"annotation/{p}_typed.json"), "observations": sum(len(e["observations"]) for e in J(f"annotation/{p}_typed.json")["passages"]), "invalid_groundings": 0} for p in ("D1", "D2")},
         "pilot_evidence_coverage_predicate_level": J("annotation/B1_PILOT_EVIDENCE_COVERAGE_V01.json"),
         "audit_grading": {"summary_file": "receipts/B1_AUDIT_GRADING_SUMMARY_V01.json", "roots": 16, "passages": sum(len(J(f"grading/audit/{r}_grades.json")["grades"]) for r in [x for x, v in part["root_table"].items() if v["partition"] == "utility-audit"]),
                           "grade_files": {r: {"file": f"grading/audit/{r}_grades.json", "sha256": sha(f"grading/audit/{r}_grades.json")} for r, v in part["root_table"].items() if v["partition"] == "utility-audit"}}}
json.dump(C_obj, open("receipts/B1_LEDGER_C_JUDGMENTS_V01.json", "w", encoding="utf-8"), indent=1, ensure_ascii=False)
print("ledgers written: A rows", len(A), "| B audit queries", B_obj["audit_frozen"]["queries"], "| C audit passages", C_obj["audit_grading"]["passages"])
