"""Register the GF03 experimental attempts and the separate closeout record in ORRAENIX R02 (metadata only).

Attempts (each with its own run identity; a failed or superseded attempt is kept, never overwritten):
  a001  checkpoint execution (first partial run; its observer atlas carried a fixture defect later corrected)  -> superseded
  a002  continuation execution (complete reproduction: v2 exact reference, rapidity, interval, mutation, gauge) -> completed
  closeout a003  preservation, custody and scientific closeout record (not an experiment) -> completed

Procedure per record (AGENTS.md): check the local_id is free; publish the Notebook document (shared); read it back with
source_read and compare the text and SHA-256 with the payload digest; then register with orraenix_library_register and
verify each returned Library record against its revision and digest with record_current.

Writes receipts/REGISTRATION-GF03.json. Requires receipts/PRESERVATION-COMMIT.json (written before this runs).
usage: python -I -B scripts/register_gf03.py   (run from the campaign folder)
"""
import hashlib
import json
import sys
from pathlib import Path

sys.dont_write_bytecode = True
camp = Path.cwd()
sys.path.insert(0, str(camp / "scripts"))
from wb import call  # noqa: E402

CAMPAIGN = "thist-tr01-gf-03-moving-forest-v01"
PRE = json.loads((camp / "receipts/PRESERVATION-COMMIT.json").read_text(encoding="utf-8"))
MAX_TEXT = 15000


def sha_bytes(b):
    return hashlib.sha256(b).hexdigest()


def sha_file(p):
    return sha_bytes(Path(p).read_bytes())


def artifact_rows(paths):
    rows = []
    for p in paths:
        q = camp / p
        rows.append(f"- {p} | {q.stat().st_size} bytes | sha256 {sha_file(q)} (client-computed)")
    return "\n".join(rows)


COMMON = f"""campaign: {CAMPAIGN}
authority: proposed (evidence, not verified, not promoted; no production use)
qualification: HOLD
retention: metadata only (paths, sizes, hashes, status, provenance, short summary); no source text, payloads or vectors
review: AI-only; exploratory evidence; not human-adjudicated; independent scientific verification outstanding
scientific base: {PRE['base_commit']} (branch {PRE['branch']})
scientific commit: {PRE['scientific_commit']} (tree {PRE['scientific_tree']})
"""

A001 = {
    "local_id": f"research-run-{CAMPAIGN}-checkpoint-a001",
    "attempt": "a001",
    "status": "superseded",
    "title": "THIST GF03 checkpoint a001",
    "summary": ("First execution: frame anatomy, exhaustive aggregate distortion on the real GF02 H0-SCALE tree, observer atlas v1 "
                "(SP/CL/TC, 200-digit mpmath truth), lazy relocation sample. The first TC family used a non-orthogonal rotation; "
                "its results are superseded by a002 and the defect is in the append-only corrections. Interval, rational and "
                "mutation lifecycle work were not run in a001."),
    "artifacts": ["results/REAL-FOREST-H0SCALE-DIM8-TAU2.json", "results/REAL-FOREST-H0-DIM8-TAU2.json", "results/FRAME-ANATOMY.json",
                  "results/observer-atlas-summary.json", "results/LAZY-RELOCATION-STUDY.json"],
    "producer": "Claude Code sessions before this continuation (checkpoint)",
}
A002 = {
    "local_id": f"research-run-{CAMPAIGN}-continuation-a002",
    "attempt": "a002",
    "status": "completed",
    "title": "THIST GF03 continuation a002",
    "summary": ("Complete reproduction from committed sources: 52 Rust tests; v2 exact rational reference (Fraction, 42 fixtures) "
                "with cross-check to the v1 truth; rapidity-space compile versus the p-chart compile; outward-rounded FP64 "
                "intervals (two observers, zero containment failures); naive versus conditioning-aware adaptive precision "
                "(naive: three silent wrong results); mutation lifecycle on the real tree (500 accepted moves, 3000 refused "
                "attempts, exact rollback, dependency invalidation exact on targeted samples); SO+ gauge census. Negative "
                "results are retained in the deliverables."),
    "artifacts": ["results/fixtures-v2.json", "results/rapidity-atlas-v2.jsonl", "results/rapidity-atlas-v2-summary.json",
                  "results/interval-adaptive-v2.jsonl", "results/interval-adaptive-v2-summary.json", "results/MUTATION-LIFECYCLE.json",
                  "results/SO-PLUS-GAUGE.json", "receipts/RESOURCE-RECEIPTS.json"],
    "producer": "Claude Haiku 5.5 (Claude Code), this continuation under the owner's GO",
}
CLOSE = {
    "local_id": f"research-run-{CAMPAIGN}-closeout-a003",
    "attempt": "a003",
    "status": "completed",
    "title": "THIST GF03 closeout a003",
    "summary": ("Preservation, custody and scientific closeout of Greenfield III. Not an experiment. Links a001 and a002. "
                "Records the deliverables, reconciliation, manifests, the preservation branch and the registrations."),
    "artifacts": ["receipts/ISOLATION-AND-BASE-RECEIPT.md", "receipts/CORRECTIONS-APPEND-ONLY.md", "receipts/REGISTRATION-CROSSWALK.md",
                  "manifests/PRESERVATION-MANIFEST.json", "manifests/EXTERNAL-DATA-CUSTODY.json", "receipts/CLAIM-RECONCILIATION.json"],
    "producer": "Claude Haiku 5.5 (Claude Code), this continuation under the owner's GO",
}


def record_text(rec, links):
    body = (f"{COMMON}\nlocal_id: {rec['local_id']}\nattempt: {rec['attempt']}\nstatus: {rec['status']}\n"
            f"produced by: {rec['producer']}\nlinks: {links}\n\n## Summary\n{rec['summary']}\n\n## Artifacts (path | bytes | SHA-256)\n"
            f"{artifact_rows(rec['artifacts'])}\n")
    return body


def publish_and_verify(rec, links, op):
    text = record_text(rec, links)
    data = text.encode("utf-8")
    assert len(data) <= MAX_TEXT, (rec["local_id"], len(data))
    free = call([("orraenix_record_current", {"domain": "notebook", "local_id": rec["local_id"]})])[0]
    assert "current_revision_id" not in free, ("local_id already taken", rec["local_id"], free)
    pub = call([("orraenix_document_publish", {"domain": "notebook", "local_id": rec["local_id"], "title": rec["title"],
                                               "operation_id": op, "text": text, "shared": True})])[0]
    if "error" in pub:
        raise SystemExit(f"publish failed for {rec['local_id']}: {pub}")
    cur = call([("orraenix_record_current", {"domain": "notebook", "local_id": rec["local_id"]})])[0]
    rev, n = cur["current_revision_id"], cur["payload_length"]
    src = call([("orraenix_source_read", {"domain": "notebook", "reference": {"key": {"domain_id": "notebook", "local_id": rec["local_id"]},
                                                                             "revision_id": rev}, "offset": 0, "length": n})])[0]
    back = src.get("data", "")
    check = {"local_id": rec["local_id"], "revision_id": rev, "payload_length": n, "payload_digest": cur.get("payload_digest"),
             "sent_bytes": len(data), "sent_sha256": sha_bytes(data), "readback_equals_sent": back == text,
             "readback_sha256_equals_digest": sha_bytes(back.encode("utf-8")) == cur.get("payload_digest")}
    assert check["readback_equals_sent"] and check["readback_sha256_equals_digest"], check
    return check


def library_register(rec_checks, op, status, attempt):
    sources = [{"local_id": c["local_id"], "revision_id": c["revision_id"]} for c in rec_checks]
    args = {"operation_id": op, "campaign": CAMPAIGN, "attempt": attempt, "status": status, "sources": sources}
    assert len(json.dumps(args, ensure_ascii=False).encode("utf-8")) < 4096
    reg = call([("orraenix_library_register", args)])[0]
    if "error" in reg:
        raise SystemExit(f"register failed: {reg}")
    assert reg.get("verified") is True, reg
    checks = []
    for r, s in zip(reg["records"], reg["sha256"]):
        c = call([("orraenix_record_current", {"domain": "library", "local_id": r["key"]["local_id"]})])[0]
        checks.append({"local_id": r["key"]["local_id"], "revision_id": r["revision_id"],
                       "current_revision_id": c.get("current_revision_id"), "payload_digest": c.get("payload_digest"),
                       "expected_digest": s, "revision_matches": c.get("current_revision_id") == r["revision_id"],
                       "digest_matches": c.get("payload_digest") == s})
    assert all(x["revision_matches"] and x["digest_matches"] for x in checks), checks
    return args, reg, checks


def main():
    out = {"campaign": CAMPAIGN, "scientific_commit": PRE["scientific_commit"], "records": {}, "library": {}}
    a1 = publish_and_verify(A001, "none (first execution)", "gf03-a001-doc")
    a2 = publish_and_verify(A002, f"supersedes checkpoint {A001['local_id']} for the corrected science", "gf03-a002-doc")
    out["records"]["a001"] = a1
    out["records"]["a002"] = a2
    args1, reg1, chk1 = library_register([a1], "tr01gf03-lib-a001", "superseded", "a001")
    args2, reg2, chk2 = library_register([a2, a1], "tr01gf03-lib-a002", "completed", "a002")
    out["library"]["a001"] = {"args": args1, "receipt": reg1, "checks": chk1}
    out["library"]["a002"] = {"args": args2, "receipt": reg2, "checks": chk2}
    cl = publish_and_verify(CLOSE, f"closeout of {A001['local_id']} and {A002['local_id']}", "gf03-closeout-doc-a003")
    out["records"]["closeout_a003"] = cl
    args3, reg3, chk3 = library_register([cl, a2], "tr01gf03-lib-a003", "completed", "a003")
    out["library"]["closeout_a003"] = {"args": args3, "receipt": reg3, "checks": chk3}
    (camp / "receipts/REGISTRATION-GF03.json").write_text(json.dumps(out, indent=1, ensure_ascii=False), encoding="utf-8", newline="\n")
    print(json.dumps({k: {"revision": v["revision_id"], "digest": v["payload_digest"], "bytes": v["payload_length"]}
                      for k, v in out["records"].items()}, indent=1))
    for k, v in out["library"].items():
        print(k, [(c["local_id"], c["revision_matches"], c["digest_matches"]) for c in v["checks"]])


if __name__ == "__main__":
    main()
