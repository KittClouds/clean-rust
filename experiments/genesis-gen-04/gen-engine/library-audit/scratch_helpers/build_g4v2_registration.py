"""Build metadata-only Library registration requests for Gate 4 V02 preparation (all attempts).
Writes reg_check.json (get_node probes) and reg_write.json (upserts and links). No file contents
are registered, only paths, sizes, SHA-256 (client-side) and status."""
import datetime
import hashlib
import json
from pathlib import Path

G = Path(r"C:\code land\clean-rust\experiments\genesis-gen-04\gen-engine\gate4-v02")
REPO = Path(r"C:\code land\clean-rust")
TS = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
NOW = datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds")
CAMP = "gate4-v02"
OUT = Path(__file__).resolve().parent

MEDIA = {".json": "application/json", ".md": "text/markdown", ".py": "text/x-python"}


def art(rel):
    p = G / rel
    b = p.read_bytes()
    return {"path": str(p.relative_to(REPO)).replace("\\", "/"), "sha256": hashlib.sha256(b).hexdigest(),
            "bytes": len(b), "media_type": MEDIA.get(p.suffix, "application/octet-stream")}


RUNS = [
    ("selection-attempt-01", "Gate 4 V02 selection attempt 1 (stopped, no seed in brief)", "failed",
     "Isolated selector stopped before reading candidates: the brief named the seed but did not contain it. Nothing inspected or written.",
     ["SELECTION_FAILURE_RECORD_R21.md", "STAGE0_FREEZE.json", "SELECT_GATE4_V02.py", "GATE4_V02_PROTOCOL_R21.md"]),
    ("selection-attempt-02", "Gate 4 V02 selection attempt 2 (FAIL: 3 of 8 revision families)", "failed",
     "Seed commitment verified; selector failed closed at the family quota (3 eligible families, 8 required). No corpus written; no seed retry.",
     ["SELECTION_FAILURE_RECORD_R21.md"]),
    ("selection-r22", "Gate 4 V02 selection under R2.2 (200 excerpts, 50 files)", "succeeded",
     "Feasibility amendment (family minimum 3); same seed; isolated selector produced corpus f8f5d5da... (200 excerpts, 50 files).",
     ["GATE4_V02_PROTOCOL_R22.md", "STAGE0_R22_FREEZE.json", "SELECT_GATE4_V02_R22.py", "SELECTION_R22_RECORD.md",
      "selection_v02/G4V2_CORPUS_V01.json", "selection_v02/G4V2_SELECTION_MANIFEST_V01.json",
      "selection_v02/G4V2_SELECTION_RECEIPT_V01.json", "FREEZE_RECEIPT_PRECURSOR_R22.json"]),
    ("question-freeze-v01", "Gate 4 V02 question freeze v01 and judging v01 (superseded)", "superseded",
     "60 questions frozen (ff62c81f...). Defect: annotator view exposed requested_operation ('absence_check' for corpus-absent questions; answer guidance for Q55-Q60). 14 questions re-annotated under v02.",
     ["questions_v02/superseded_v01/QUESTION_SET_R23_FROZEN.json", "questions_v02/superseded_v01/ANNOTATOR_QUESTION_VIEW_R23_V01.json",
      "questions_v02/superseded_v01/QUESTION_FREEZE_R23_RECEIPT.json",
      "judgments_v02/superseded_v01/adjudication/CORPUS_ABSENT_REVIEW.json"]),
    ("final-freeze-r23", "Gate 4 V02 final freeze R2.3 (preparation complete; scored execution not run)", "succeeded",
     "Corpus, 60 questions (v02), 11,999 resolved judgments, 1 unresolved, 12 component definitions, final classification (Q25/Q26/Q51/Q54 reclassified answerable, explicit_negative_knowledge), system identities and resource contract frozen. AI annotation and AI adjudication only.",
     ["GATE4_V02_PROTOCOL_R23.md", "ROLE_BRIEFS_R23.md", "GATE4_V02_FREEZE_RECEIPT_R23.json",
      "questions_v02/QUESTION_SET_R23_FROZEN.json", "questions_v02/ANNOTATOR_QUESTION_VIEW_R23_V02.json",
      "questions_v02/QUESTION_FREEZE_R23_RECEIPT.json", "selection_v02/G4V2_AUTHOR_VIEW_R23_V01.json",
      "judgments_v02/FINAL_QRELS_R23.json", "judgments_v02/FINAL_UNRESOLVED_R23.json",
      "judgments_v02/FINAL_COMPONENTS_R23.json", "judgments_v02/FINAL_CLASSIFICATION_R23.json",
      "judgments_v02/JUDGING_LOG_R23.md", "FINAL_FREEZE_R23.py", "FREEZE_QUESTIONS_R23.py", "BUILD_ADJUDICATION_PACK_R23.py"]),
]

check, write = [], []
run_keys = {}
for slug, title, status, summary, files in RUNS:
    rid = f"run:{CAMP}:{slug}:{TS}"
    key = f"research:{rid}"
    run_keys[slug] = key
    check.append({"name": "graph_get_node", "arguments": {"key": key}})
    arts = [art(f) for f in files]
    write.append({"name": "graph_upsert_node", "arguments": {
        "namespace": "research", "id": rid, "kind": "experiment", "title": title, "summary": summary,
        "authority_status": "proposed", "tags": ["gate4-v02", "genesis-gen-04", status, "metadata-only"],
        "metadata": {"status": status, "campaign": CAMP, "registered_utc": NOW, "retention": "metadata-only",
                     "review": "AI annotation and AI adjudication; not human-adjudicated; exploratory evidence",
                     "hash_source": "client", "artifact_count": len(arts),
                     "corpus_sha256": "f8f5d5da90b132d69b64f353c40d795274888c9ba8709c6b39e7eb095340adfd",
                     "registrant": "claude-code (Worker route via kammi-mcp-compat stdio)"}}})
    for i, a in enumerate(arts, 1):
        aid = f"artifact:{CAMP}:{slug}:{TS}:{i:02d}"
        akey = f"research:{aid}"
        check.append({"name": "graph_get_node", "arguments": {"key": akey}})
        write.append({"name": "graph_upsert_node", "arguments": {
            "namespace": "research", "id": aid, "kind": "artifact", "title": Path(a["path"]).name,
            "summary": f"Metadata-only registration of {a['path']} ({a['bytes']} bytes).",
            "authority_status": "proposed", "evidence_sha256": a["sha256"], "source_uri": "repo:" + a["path"],
            "tags": ["gate4-v02", "metadata-only"],
            "metadata": {**a, "hash_source": "client", "run": key, "registered_utc": NOW}}})
        write.append({"name": "graph_link", "arguments": {"source_key": key, "target_key": akey, "kind": "produced",
                                                          "rationale": "run produced or froze this artifact"}})
links = [("selection-attempt-02", "selection-attempt-01", "relates_to", "retry after brief defect"),
         ("selection-r22", "selection-attempt-02", "derived_from", "feasibility amendment after family-quota failure"),
         ("question-freeze-v01", "selection-r22", "derived_from", "questions authored on the R2.2 corpus"),
         ("final-freeze-r23", "question-freeze-v01", "supersedes", "annotator-view defect fixed; 14 questions re-annotated"),
         ("final-freeze-r23", "selection-r22", "derived_from", "frozen on the R2.2 corpus")]
for s, t, k, why in links:
    write.append({"name": "graph_link", "arguments": {"source_key": run_keys[s], "target_key": run_keys[t], "kind": k, "rationale": why}})
(OUT / "reg_check.json").write_text(json.dumps(check, indent=1), encoding="utf-8")
(OUT / "reg_write.json").write_text(json.dumps(write, indent=1), encoding="utf-8")
(OUT / "reg_read.json").write_text(json.dumps([{"name": "graph_get_node", "arguments": {"key": k}} for k in run_keys.values()], indent=1), encoding="utf-8")
print(json.dumps({"ts": TS, "runs": run_keys, "checks": len(check), "writes": len(write)}, indent=1))
