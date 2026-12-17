"""Register the GF04 attempts and the separate closeout record in ORRAENIX Workbench R02 (metadata only).

Procedure per record (AGENTS.md): check the local_id is free; publish the Notebook document (shared); read it back with
source_read and compare text and SHA-256 with the payload digest; register with orraenix_library_register; verify each
returned Library record against its revision and digest with record_current.

Writes receipts/REGISTRATION-GF04.json. Requires receipts/PRESERVATION-COMMIT.json.
usage: python -I -B scripts/register_gf04.py   (run from the campaign folder)
"""
import hashlib
import json
import sys
from pathlib import Path

sys.dont_write_bytecode = True
camp = Path.cwd()
sys.path.insert(0, str(camp / "scripts"))
from wb import call  # noqa: E402

CAMPAIGN = "thist-tr01-gf-04-geometry-of-order-v01"
PRE = json.loads((camp / "receipts/PRESERVATION-COMMIT.json").read_text(encoding="utf-8"))
MAX_TEXT = 15000
PRODUCER = "Claude Sonnet 5.5 (Claude Code), under the owner's GO for Greenfield IV R03"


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
base commit: {PRE['base_commit']} (GF03 preservation tip)
scientific commit: {PRE['scientific_commit']} (tree {PRE['scientific_tree']}, branch {PRE['branch']}, local only)
preservation manifest sha256: {PRE['manifest_sha256']}
predecessor evidence: research:run:thist-tr01-gf-03-moving-forest-v01:a002:71594bbe577f2bf159d7
"""

first = load("receipts/RESOURCE-RECEIPTS-a002.json")
second = load("receipts/RESOURCE-RECEIPTS.json")
differ = [c["file"] for c in first["comparison_with_committed_results"] if not c["equal"]]
claims = load("receipts/CLAIM-RECONCILIATION.json")["claims"]
second_ok = second["all_results_reproduced"] and second["all_exit_codes_zero"]

RECORDS = [
    {"slug": "development-a001", "attempt": "a001", "status": "succeeded", "lib_status": "completed", "title": "THIST GF04 development a001",
     "summary": ("R03-A to R03-E development studies on generated populations and the GF02 H0 (951) and H0-SCALE (8,488) heading "
                 "trees. Distance-first placement keeps distance and loses ancestry; the single-origin cone relation reduces to "
                 "spherical cap inclusion (derived, unreviewed); cone-arc and laminar constructions are exact on the tested forests; "
                 "FP64 readings fail on boundaries and deep distance-first coordinates; fixed-origin isometries can reverse order. "
                 "Scientist archive not found: reconstructions, not replay. Negative results kept in the ledger."),
     "artifacts": ["results/cone-reference.json", "results/angular-reference.json", "results/construction-atlas.json",
                   "results/distance-first-reference.json", "results/transport-atlas.json", "results/relation-study.json",
                   "results/real-h0.json", "results/real-h0scale.json", "results/fresh-lock.json", "manifests/EVALUATION-LOCK.json",
                   "ledger/ATTEMPT-LEDGER.md"]},
    {"slug": "reproduction-a002", "attempt": "a002", "status": "failed", "lib_status": "failed", "title": "THIST GF04 reproduction a002",
     "summary": (f"First rebuild-and-rerun with locked sources into a separate directory. Every step exited 0; the comparison failed "
                 f"on {', '.join(differ)}. Cause: construction-atlas.json predated the closure_audited field, and the two real-tree "
                 f"files recorded the input path with a different slash. No numeric field differed."),
     "artifacts": ["receipts/RESOURCE-RECEIPTS-a002.json", "results/superseded/construction-atlas.pre-closure-audit-field.json"]},
    {"slug": "reproduction-a003", "attempt": "a003", "status": "succeeded" if second_ok else "failed",
     "lib_status": "completed" if second_ok else "failed", "title": "THIST GF04 reproduction a003",
     "summary": (f"Repeat rebuild-and-rerun after regenerating construction-atlas.json from the locked sources and normalising the "
                 f"input paths. {len(second['steps'])} steps, {second['total_seconds']} s; all exit codes zero: "
                 f"{second['all_exit_codes_zero']}; every non-timing result reproduced: {second['all_results_reproduced']}; locked "
                 f"sources changed: {len(second['locked_sources_changed_since_lock'])}. 22 required controls pass."),
     "artifacts": ["receipts/RESOURCE-RECEIPTS.json", "receipts/CLAIM-RECONCILIATION.json"]},
    {"slug": "closeout-a004", "attempt": "a004", "status": "succeeded", "lib_status": "completed", "title": "THIST GF04 closeout a004",
     "summary": (f"Preservation and scientific closeout of Greenfield IV R03. Not an experiment. 14 deliverables generated from the "
                 f"result files; {sum(c['holds_in_data'] for c in claims)}/{len(claims)} headline claims re-checked against the data. "
                 f"Links a001, a002 and a003."),
     "artifacts": ["deliverables/TR01-GF04-SCIENTIFIC-HANDOFF-V01.md", "manifests/PRESERVATION-MANIFEST.json",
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
                                               "operation_id": f"tr01gf04-{rec['attempt']}-doc", "text": text, "shared": True})])[0]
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
    args = {"operation_id": f"tr01gf04-lib-{rec['attempt']}", "campaign": CAMPAIGN, "attempt": rec["attempt"], "status": rec["lib_status"],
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
    path = camp / "receipts/REGISTRATION-GF04.json"
    save = lambda: path.write_text(json.dumps(out, indent=1, ensure_ascii=False), encoding="utf-8", newline="\n")
    done = {}
    links = {"a001": ("none", []), "a002": ("reruns a001", ["a001"]), "a003": ("retries a002", ["a002"]),
             "a004": ("closeout of a001, a002, a003", ["a003", "a002", "a001"])}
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
