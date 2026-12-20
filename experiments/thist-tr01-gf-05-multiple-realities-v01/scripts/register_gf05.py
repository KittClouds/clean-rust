"""Register the GF05 attempts and the separate closeout record in ORRAENIX Workbench R02 (metadata only).

Procedure per record (AGENTS.md): check the local_id is free; publish the Notebook document (shared); read it back with
source_read and compare text and SHA-256 with the payload digest; register with orraenix_library_register; verify each
returned Library record against its revision and digest with record_current.

Writes receipts/REGISTRATION-GF05.json. Requires receipts/PRESERVATION-COMMIT.json.
usage: python -I -B scripts/register_gf05.py   (run from the campaign folder)
"""
import hashlib
import json
import sys
from pathlib import Path

sys.dont_write_bytecode = True
camp = Path.cwd()
sys.path.insert(0, str(camp / "scripts"))
from wb import call  # noqa: E402

CAMPAIGN = "thist-tr01-gf-05-multiple-realities-v01"
PRE = json.loads((camp / "receipts/PRESERVATION-COMMIT.json").read_text(encoding="utf-8"))
MAX_TEXT = 15000
PRODUCER = "Claude Sonnet 5.5 (Claude Code), under the owner's GO for Greenfield V R04"


def sha_bytes(b):
    return hashlib.sha256(b).hexdigest()


def load(p):
    return json.loads((camp / p).read_text(encoding="utf-8"))


def artifact_rows(paths):
    return "\n".join(f"- {p} | {(camp / p).stat().st_size} bytes | sha256 {sha_bytes((camp / p).read_bytes())} (client-computed)" for p in paths)


COMMON = f"""campaign: {CAMPAIGN}
authority: proposed (evidence, not verified, not promoted; no production use)
qualification: HOLD
retention: metadata only (paths, sizes, hashes, status, provenance, short summary); no source text, payloads or vectors
review: AI-only (single agent); exploratory evidence; not human-adjudicated; not independently verified
base commit: {PRE['base_commit']} (GF04 preservation tip)
scientific commit: {PRE['scientific_commit']} (tree {PRE['scientific_tree']}, branch {PRE['branch']}, local only)
preservation manifest sha256: {PRE['manifest_sha256']}
predecessor evidence: research-run-thist-tr01-gf-04-geometry-of-order-v01-closeout-a004 (GF04)
"""

first = load("receipts/RESOURCE-RECEIPTS-a001-comparator-defect.json")
second = load("receipts/RESOURCE-RECEIPTS.json")
differ = [c["file"] for c in first["comparison_with_stored_results"] if not c["equal"]]
claims = load("receipts/CLAIM-RECONCILIATION.json")["claims"]
second_ok = second["all_results_reproduced"] and second["all_exit_codes_zero"] and not second["locked_sources_changed_since_lock"]
held = sum(c["holds_in_data"] for c in claims)

RECORDS = [
    {"slug": "development-a001", "attempt": "a001", "status": "succeeded", "lib_status": "completed", "title": "THIST GF05 development a001",
     "summary": ("R04-A to R04-E development studies and three recorded relations of this repository. One identity across realities "
                 "with separate occurrence, membership, coordinate, revision and transition objects; dimension-two recognition with "
                 "certificates; thresholds and tree-cover intervals below the closure; chain-tight maps exact but no storage gain; "
                 "exact alignment by reflections; single cycle faults localise to their series class; polarity-aware revision guard; "
                 "incremental chains stay exact but drift in width. Both crate dependency graphs have dimension at least 3. "
                 "Reference archives not found: reconstructions, not replay."),
     "artifacts": ["results/r04a.json", "results/r04b.json", "results/r04c.json", "results/r04d.json", "results/r04e.json",
                   "results/real.json", "results/reference-independent.json", "manifests/EVALUATION-LOCK.json", "ledger/ATTEMPT-LEDGER.md"]},
    {"slug": "fp64-reflections-a002", "attempt": "a002", "status": "failed", "lib_status": "failed",
     "title": "THIST GF05 floating-point reflections a002",
     "summary": ("The exact reflection construction applied directly to noisy floating-point data failed. A later diagnostic shows it "
                 "fails whenever the landmark count is odd against a proper true transform. Original result kept; the pivoted repair "
                 "in a001 works but stays behind centroid Procrustes."),
     "artifacts": ["results/r04d.before-pivoted-reflections.json", "results/diag-reflections.json"]},
    {"slug": "confirmation-a003", "attempt": "a003", "status": "succeeded", "lib_status": "completed", "title": "THIST GF05 confirmation a003",
     "summary": ("Run once after the source lock on families not used in development (products of chains, boolean lattices, "
                 "series-parallel orders, mutation histories, new frame dimensions and noise levels). Recogniser answers match theory, "
                 "certificates verify, indexes exact, alignment exact. Same author and session: not independent review."),
     "artifacts": ["results/fresh-lock.json", "manifests/EVALUATION-LOCK.json"]},
    {"slug": "reproduction-a004", "attempt": "a004", "status": "failed", "lib_status": "failed", "title": "THIST GF05 reproduction a004",
     "summary": (f"First rebuild-and-rerun. Every step exited 0; the comparison reported {', '.join(differ)} as different. Cause: the "
                 f"comparator did not treat two timing key names as timings. No non-timing value differed."),
     "artifacts": ["receipts/RESOURCE-RECEIPTS-a001-comparator-defect.json"]},
    {"slug": "reproduction-a005", "attempt": "a005", "status": "succeeded" if second_ok else "failed",
     "lib_status": "completed" if second_ok else "failed", "title": "THIST GF05 reproduction a005",
     "summary": (f"Repeat rebuild-and-rerun with the fixed comparator. {len(second['steps'])} steps, {second['total_seconds']} s; all "
                 f"exit codes zero: {second['all_exit_codes_zero']}; every non-timing result reproduced: "
                 f"{second['all_results_reproduced']}; locked sources changed: {len(second['locked_sources_changed_since_lock'])}. "
                 f"24 required controls pass."),
     "artifacts": ["receipts/RESOURCE-RECEIPTS.json", "receipts/CLAIM-RECONCILIATION.json"]},
    {"slug": "closeout-a006", "attempt": "a006", "status": "succeeded", "lib_status": "completed", "title": "THIST GF05 closeout a006",
     "summary": (f"Preservation and scientific closeout of Greenfield V R04. Not an experiment. Reports generated from the result "
                 f"files; {held}/{len(claims)} headline claims re-checked against the data. Links a001 to a005. R05 and R06 not started."),
     "artifacts": ["deliverables/TR01-GF05-SCIENTIFIC-HANDOFF-V01.md", "manifests/PRESERVATION-MANIFEST.json",
                   "manifests/EXTERNAL-DATA-CUSTODY.json", "receipts/ISOLATION-AND-BASE-RECEIPT.md", "receipts/REGISTRATION-CROSSWALK.md",
                   "receipts/CLAIM-RECONCILIATION.json"]},
]


def local_id(slug):
    return f"research-run-{CAMPAIGN}-{slug}"


def publish_and_verify(rec, links):
    text = (f"{COMMON}\nlocal_id: {local_id(rec['slug'])}\nattempt: {rec['attempt']}\nstatus: {rec['status']}\nproduced by: {PRODUCER}\n"
            f"links: {links}\n\n## Summary\n{rec['summary']}\n\n## Artifacts (path | bytes | SHA-256)\n{artifact_rows(rec['artifacts'])}\n")
    data = text.encode("utf-8")
    assert len(data) <= MAX_TEXT, (rec["slug"], len(data))
    lid = local_id(rec["slug"])
    free = call([("orraenix_record_current", {"domain": "notebook", "local_id": lid})])[0]
    assert "current_revision_id" not in free, ("local_id already taken", lid, free)
    pub = call([("orraenix_document_publish", {"domain": "notebook", "local_id": lid, "title": rec["title"],
                                               "operation_id": f"tr01gf05-{rec['attempt']}-doc", "text": text, "shared": True})])[0]
    if "error" in pub:
        raise SystemExit(f"publish failed for {lid}: {pub}")
    cur = call([("orraenix_record_current", {"domain": "notebook", "local_id": lid})])[0]
    rev, n = cur["current_revision_id"], cur["payload_length"]
    src = call([("orraenix_source_read", {"domain": "notebook", "reference": {"key": {"domain_id": "notebook", "local_id": lid},
                                                                             "revision_id": rev}, "offset": 0, "length": n})])[0]
    back = src.get("data", "")
    check = {"local_id": lid, "revision_id": rev, "payload_length": n, "payload_digest": cur.get("payload_digest"),
             "sent_bytes": len(data), "sent_sha256": sha_bytes(data), "readback_equals_sent": back == text,
             "readback_sha256_equals_digest": sha_bytes(back.encode("utf-8")) == cur.get("payload_digest")}
    assert check["readback_equals_sent"] and check["readback_sha256_equals_digest"], check
    return check


def library_register(sources, rec):
    args = {"operation_id": f"tr01gf05-lib-{rec['attempt']}", "campaign": CAMPAIGN, "attempt": rec["attempt"], "status": rec["lib_status"],
            "sources": [{"local_id": c["local_id"], "revision_id": c["revision_id"]} for c in sources]}
    assert len(json.dumps(args, ensure_ascii=False).encode("utf-8")) < 4096
    reg = call([("orraenix_library_register", args)])[0]
    if "error" in reg or reg.get("verified") is not True:
        raise SystemExit(f"register not verified for {rec['attempt']}: {reg}")
    checks = []
    for r, s in zip(reg["records"], reg["sha256"]):
        c = call([("orraenix_record_current", {"domain": "library", "local_id": r["key"]["local_id"]})])[0]
        checks.append({"local_id": r["key"]["local_id"], "revision_id": r["revision_id"], "current_revision_id": c.get("current_revision_id"),
                       "payload_digest": c.get("payload_digest"), "expected_digest": s,
                       "revision_matches": c.get("current_revision_id") == r["revision_id"], "digest_matches": c.get("payload_digest") == s})
    assert all(x["revision_matches"] and x["digest_matches"] for x in checks), checks
    return {"args": args, "receipt": reg, "checks": checks}


def main():
    out = {"campaign": CAMPAIGN, "scientific_commit": PRE["scientific_commit"], "records": {}, "library": {}}
    path = camp / "receipts/REGISTRATION-GF05.json"
    save = lambda: path.write_text(json.dumps(out, indent=1, ensure_ascii=False), encoding="utf-8", newline="\n")
    done = {}
    links = {"a001": ("none", []), "a002": ("first attempt at a method repaired in a001", ["a001"]), "a003": ("confirms a001", ["a001"]),
             "a004": ("reruns a001 and a003", ["a003", "a001"]), "a005": ("retries a004", ["a004"]),
             "a006": ("closeout of a001 to a005", ["a005", "a004", "a003", "a002", "a001"])}
    for rec in RECORDS:
        text, extra = links[rec["attempt"]]
        done[rec["attempt"]] = publish_and_verify(rec, ", ".join([text] + [done[a]["local_id"] for a in extra]))
        out["records"][rec["attempt"]] = done[rec["attempt"]]
        save()
        out["library"][rec["attempt"]] = library_register([done[rec["attempt"]]] + [done[a] for a in extra], rec)
        save()
    for k, v in out["records"].items():
        print(k, v["local_id"], v["revision_id"], v["payload_digest"])
    for k, v in out["library"].items():
        print(k, [(c["local_id"], c["revision_matches"], c["digest_matches"]) for c in v["checks"]])


if __name__ == "__main__":
    main()
