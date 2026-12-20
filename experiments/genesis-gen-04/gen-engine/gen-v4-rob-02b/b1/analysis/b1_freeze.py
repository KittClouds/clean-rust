"""B1 instrument freeze: hash every instrument file, and write the Library manifest for files with no source text."""
import hashlib, json, os, datetime
NOW = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
ROOT = os.path.abspath(".")
def sha(p): return hashlib.sha256(open(p, "rb").read()).hexdigest()
def size(p): return os.path.getsize(p)

REGISTER = [
 ("ROB02B_B1_SOURCE_COLLECTION_CRITERIA_V01.md", "summary", "text/markdown"),
 ("ROB02B_B1_FINDINGS_V01.md", "summary", "text/markdown"),
 ("annotation/B1_TYPED_ANNOTATION_SCHEMA_V01.md", "design", "text/markdown"),
 ("annotation/ANNOTATOR_SCHEMA_V01.md", "design", "text/markdown"),
 ("receipts/B1_LEDGER_A_SOURCES_ROOTS_V01.json", "receipt", "application/json"),
 ("receipts/B1_LEDGER_B_NEEDS_QUERIES_V01.json", "receipt", "application/json"),
 ("receipts/B1_LEDGER_C_JUDGMENTS_V01.json", "receipt", "application/json"),
 ("receipts/B1_PARTITION_V01.json", "receipt", "application/json"),
 ("receipts/B1_PARTITION_V01_RUN1_SUPERSEDED.json", "receipt", "application/json"),
 ("receipts/B1_SEGMENTATION_ALL_V01.json", "receipt", "application/json"),
 ("receipts/B1_PILOT_SEGMENTATION_V01.json", "receipt", "application/json"),
 ("receipts/B1_PILOT_QUERIES_FROZEN_V01.json", "receipt", "application/json"),
 ("receipts/B1_AUDIT_NEEDS_QUERIES_FROZEN_V01.json", "receipt", "application/json"),
 ("receipts/B1_PILOT_GRADING_V01.json", "receipt", "application/json"),
 ("receipts/B1_AUDIT_GRADING_SUMMARY_V01.json", "receipt", "application/json"),
 ("receipts/B1_LINEAGE_REVIEW_41_V01.json", "receipt", "application/json"),
 ("receipts/b1_verbatim_runs.json", "receipt", "application/json"),
 ("receipts/b1_extract_lineage.json", "receipt", "application/json"),
 ("receipts/B1_HASH_RECONCILIATION_V01.json", "receipt", "application/json"),
 ("receipts/fetch_times_a2.txt", "log", "text/plain"),
 ("annotation/B1_PILOT_EVIDENCE_COVERAGE_V01.json", "receipt", "application/json"),
 ("grading/D1_grades.json", "receipt", "application/json"),
 ("grading/D2_grades.json", "receipt", "application/json"),
 ("grading/calibration/C1_scored.json", "receipt", "application/json"),
 ("grading/calibration/C2_scored.json", "receipt", "application/json"),
 ("analysis/b1_extract_and_lineage.py", "artifact", "text/x-python"),
 ("analysis/b1_pilot_build.py", "artifact", "text/x-python"),
 ("analysis/b1_calibration_build.py", "artifact", "text/x-python"),
 ("analysis/b1_verbatim_runs.py", "artifact", "text/x-python"),
 ("analysis/b1_partition.py", "artifact", "text/x-python"),
 ("analysis/b1_ledgers.py", "artifact", "text/x-python"),
]
audit_roots = sorted(json.load(open("receipts/B1_PARTITION_V01.json"))["root_table"])
audit_roots = [r for r in audit_roots if json.load(open("receipts/B1_PARTITION_V01.json"))["root_table"][r]["partition"] == "utility-audit"]
for r in audit_roots:
    REGISTER.append((f"grading/audit/{r}_grades.json", "receipt", "application/json"))
EXCLUDED = ["text/", "sources/", "grading/D1_grader_input.json", "grading/D2_grader_input.json", "grading/calibration/C1_input.json",
            "grading/calibration/C2_input.json", "grading/calibration/PRIVATE_KEY_calibration.json", "annotation/D1_annotator_input.json",
            "annotation/D2_annotator_input.json", "annotation/D1_typed.json", "annotation/D2_typed.json"]
entries = []
for rel, cls, mt in REGISTER:
    entries.append({"path": rel, "sha256": sha(rel), "bytes": size(rel), "artifact_class": cls, "media_type": mt, "registered": True})
freeze_only = []
for rel in ["annotation/D1_typed.json", "annotation/D2_typed.json", "grading/D1_grader_input.json", "grading/D2_grader_input.json",
            "grading/calibration/C1_input.json", "grading/calibration/C2_input.json", "grading/calibration/PRIVATE_KEY_calibration.json",
            "annotation/D1_annotator_input.json", "annotation/D2_annotator_input.json", "receipts/B1_PILOT_QUERIES_FROZEN_V01.json"]:
    freeze_only.append({"path": rel, "sha256": sha(rel), "bytes": size(rel), "registered": False,
                        "reason": "contains source text or grader inputs; hashed only" if rel not in ("receipts/B1_PILOT_QUERIES_FROZEN_V01.json",) else "already in register list"})
freeze = {"schema": "rob02b.b1_instrument_freeze/v01", "frozen_utc": NOW,
          "scope": "B1 instrument: 46 documents, 42 roots, pilots D1 and D2, 16 audit roots with needs and queries, blind judgments, calibration, typed annotation for pilots",
          "not_frozen": ["development roots beyond the pilots (16): no needs, queries or grades"],
          "registered_entries": entries, "hash_only_entries": freeze_only, "excluded_dirs": EXCLUDED}
json.dump(freeze, open("receipts/B1_INSTRUMENT_FREEZE_V01.json", "w", encoding="utf-8"), indent=1, ensure_ascii=False)
freeze_sha = sha("receipts/B1_INSTRUMENT_FREEZE_V01.json")
manifest = {"campaign": "genesis-gen-04-rob-02b",
  "run_slug": "20261203-rob02b-b1-instrument-v01-a002",
  "title": "ROB-02B B1 instrument v01: 46 documents, 42 roots, pilots, 16 audit roots, blind judgments and calibration",
  "summary": "B1 instrument stage, no native retrieval. Freezes the source ledger, partition, needs and queries for pilots and 16 audit roots, blind AI judgments for pilots (57 and 143 passages) and 16 audit roots (5504 passages), calibration (C1 14/15, C2 14/16), pilot typed annotation, and hash reconciliation. Development roots beyond the two pilots have no needs, queries or grades. Audit grades use the needs only. All labels are single-reviewer AI.",
  "status": "succeeded",
  "review": {"kind": "ai_only", "reviewers": []},
  "provenance": {"produced_by": {"label": "Claude Code agent (ROB-02B B1 instrument)", "basis": "manifest-declared"},
                 "program": "GENESIS Camp III ROB-02B", "classification": "exploratory_instrument_v01"},
  "tags": ["GENESIS", "ROB-02B", "B1", "instrument", "partition", "ai-only-review", "metadata-only"],
  "artifacts": [{"path": os.path.join(ROOT, e["path"].replace("/", os.sep)), "artifact_class": e["artifact_class"], "media_type": e["media_type"], "label": e["path"]} for e in entries]}
manifest["artifacts"].append({"path": os.path.join(ROOT, "receipts", "B1_INSTRUMENT_FREEZE_V01.json"), "artifact_class": "receipt", "media_type": "application/json", "label": "receipts/B1_INSTRUMENT_FREEZE_V01.json"})
json.dump(manifest, open("receipts/LIBRARY-REGISTRATION-MANIFEST-ROB02B-B1-INSTRUMENT-V01-A002.json", "w", encoding="utf-8"), indent=1, ensure_ascii=False)
print("registered entries", len(entries), "hash-only", len(freeze_only), "freeze sha", freeze_sha)
