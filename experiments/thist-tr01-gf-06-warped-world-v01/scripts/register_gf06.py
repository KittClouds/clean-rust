"""Register the GF06 attempts and the separate closeout record in ORRAENIX Workbench R02 (metadata only).

Procedure per record (AGENTS.md): check the local_id is free; publish the Notebook document (shared); read it back with
source_read and compare text and SHA-256 with the payload digest; register with orraenix_library_register; verify each
returned Library record against its revision and digest with record_current.

Writes receipts/REGISTRATION-GF06.json. Requires receipts/PRESERVATION-COMMIT.json.
usage: python -I -B scripts/register_gf06.py   (run from the campaign folder)
"""
import hashlib
import json
import sys
from pathlib import Path

sys.dont_write_bytecode = True
camp = Path.cwd()
sys.path.insert(0, str(camp / "scripts"))
from wb import call  # noqa: E402

CAMPAIGN = "thist-tr01-gf-06-warped-world-v01"
PRE = json.loads((camp / "receipts/PRESERVATION-COMMIT.json").read_text(encoding="utf-8"))
MAX_TEXT = 15000
PRODUCER = "Claude Sonnet 5.5 (Claude Code), under the owner's GO for Greenfield VI R05"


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
base commit: {PRE['base_commit']} (GF05 preservation tip)
scientific commit: {PRE['scientific_commit']} (tree {PRE['scientific_tree']}, branch {PRE['branch']}, local only)
preservation manifest sha256: {PRE['manifest_sha256']}
predecessor evidence: research-run-thist-tr01-gf-05-multiple-realities-v01-closeout-a006 (GF05)
"""

claims = load("results/claims.json")
held = sum(c["evidence_matches"] for c in claims)
rejected = sum(c["verdict"] == "rejected" for c in claims)
confirm = load("results/confirm/verdict.json")
repro = load("results/reproduction.json")


def rec(slug, attempt, status, title, summary, artifacts):
    return {"slug": slug, "attempt": attempt, "status": status, "lib_status": "completed" if status == "succeeded" else status,
            "title": title, "summary": summary, "artifacts": artifacts}


RECORDS = [
    rec("development-a001", "a001", "succeeded", "THIST GF06 development a001",
        "R05-A to E on reconstructed mathematics (scientist archives not found). Outward-rounded certificate enclosed the exact "
        "rational one on all cases; additive log transport of Pass III is not a lower bound; witness-floor repair is exact but not "
        "faster than lower-bound transport; immunity is the largest saving; front-built caches remove build cost; TQ4 angle bound "
        "holds but is too loose to pay; no retrieval benefit on GF01 title queries (held-out never scored). Lifecycle timings "
        "under another laboratory's concurrent load.",
        ["results/r05a.json", "results/r05b.json", "results/r05c.json", "results/r05d.json", "results/r05d-load.txt",
         "results/r05e-real.json", "results/r05e-tq4.json", "results/r05e-quality.json", "results/reference-independent.json",
         "docs/DERIVATIONS.md"]),
    rec("lagging-immunity-a002", "a002", "failed", "THIST GF06 lagging-reader immunity defect a002",
        "Both validity engines tested immunity only for the newest edit, so a reader that skipped an observation could accept a "
        "stale ranking. Found by a control with lagging cursors; fixed afterwards. Failure output transcribed from the console.",
        ["results/attempts/lagging-immunity-failure.txt", "docs/ATTEMPTS.md"]),
    rec("zero-anchors-a003", "a003", "failed", "THIST GF06 zero-anchor run a003",
        "Real-tree run scored 444 spans stored as zero vectors; their angles were NaN and rankings compared unequal. Repaired by "
        "refusing spans without a direction and refusing NaN distances.",
        ["results/attempts/r05e-real-a001-zero-anchors.json", "docs/ATTEMPTS.md"]),
    rec("lifecycle-weak-baseline-a004", "a004", "superseded", "THIST GF06 lifecycle weak baseline a004",
        "Lifecycle run that built caches by per-pair scans and had no immunity-only control, overstating the value of caching.",
        ["results/attempts/r05d-a001-scan-build.json", "results/attempts/r05d-a001-scan-build.log"]),
    rec("confirmation-a005", "a005", "succeeded" if confirm["all_passed"] else "failed", "THIST GF06 confirmation a005",
        f"Six criteria written before the run, fresh seeds, sources hashed: all passed = {confirm['all_passed']}. Negative control "
        f"returned {confirm['observed']['C4']} wrong rankings as required. Same author: not independent review.",
        ["results/confirm/lock.json", "results/confirm/verdict.json", "results/confirm/r05c.json", "results/confirm/reference.json"]),
    rec("reproduction-a006", "a006", "succeeded" if repro["all_identical"] and repro["all_steps_ok"] else "failed",
        "THIST GF06 reproduction a006",
        f"Full rebuild and rerun: {len(repro['steps'])} steps; all exit zero: {repro['all_steps_ok']}; every non-timing field "
        f"identical: {repro['all_identical']}. Same machine and author.", ["results/reproduction.json"]),
    rec("closeout-a007", "a007", "succeeded", "THIST GF06 closeout a007",
        f"Preservation and closeout of Greenfield VI R05. Not an experiment. {held}/{len(claims)} claims match the raw results; "
        f"{rejected} claims are recorded as rejected. Links a001 to a006. R06 not started.",
        ["docs/REPORT.md", "docs/CLAIMS.md", "results/claims.json", "manifests/PRESERVATION-MANIFEST.json",
         "manifests/EXTERNAL-DATA-CUSTODY.json", "receipts/ISOLATION-AND-BASE-RECEIPT.md", "receipts/RESOURCE-RECEIPTS.json",
         "receipts/REGISTRATION-CROSSWALK.md"]),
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
                                               "operation_id": f"tr01gf06-{rec['attempt']}-doc", "text": text, "shared": True})])[0]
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
    args = {"operation_id": f"tr01gf06-lib-{rec['attempt']}", "campaign": CAMPAIGN, "attempt": rec["attempt"], "status": rec["lib_status"],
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
    path = camp / "receipts/REGISTRATION-GF06.json"
    save = lambda: path.write_text(json.dumps(out, indent=1, ensure_ascii=False), encoding="utf-8", newline="\n")
    done = {}
    links = {"a001": ("none", []), "a002": ("defect in an engine of a001, repaired", ["a001"]), "a003": ("repaired in a001", ["a001"]),
             "a004": ("superseded by a001", ["a001"]), "a005": ("confirms a001", ["a001"]), "a006": ("reruns a001", ["a001"]),
             "a007": ("closeout of a001 to a006", ["a006", "a005", "a004", "a003", "a002", "a001"])}
    for r in RECORDS:
        text, extra = links[r["attempt"]]
        done[r["attempt"]] = publish_and_verify(r, ", ".join([text] + [done[a]["local_id"] for a in extra]))
        out["records"][r["attempt"]] = done[r["attempt"]]
        save()
        out["library"][r["attempt"]] = library_register([done[r["attempt"]]] + [done[a] for a in extra], r)
        save()
    for k, v in out["records"].items():
        print(k, v["local_id"], v["revision_id"], v["payload_digest"])
    for k, v in out["library"].items():
        print(k, v["checks"][0]["local_id"], v["checks"][0]["revision_matches"], v["checks"][0]["digest_matches"], {x: v["receipt"][x] for x in v["receipt"] if x not in ("records", "sha256")})


if __name__ == "__main__":
    main()
