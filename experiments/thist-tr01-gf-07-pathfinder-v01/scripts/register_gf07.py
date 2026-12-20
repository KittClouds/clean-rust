"""Register the GF07 attempts and the separate closeout record in ORRAENIX Workbench R02 (metadata only).

Procedure per record (AGENTS.md): check the local_id is free; publish the Notebook document (shared); read it back with
source_read and compare text and SHA-256 with the payload digest; register with orraenix_library_register; verify each
returned Library record against its revision and digest with record_current.

Writes receipts/REGISTRATION-GF07.json. Requires receipts/PRESERVATION-COMMIT.json.
usage: python -I -B scripts/register_gf07.py   (run from the campaign folder)
"""
import hashlib
import json
import sys
from pathlib import Path

sys.dont_write_bytecode = True
camp = Path.cwd()
sys.path.insert(0, str(camp / "scripts"))
from wb import call  # noqa: E402

CAMPAIGN = "thist-tr01-gf-07-pathfinder-v01"
PRE = json.loads((camp / "receipts/PRESERVATION-COMMIT.json").read_text(encoding="utf-8"))
MAX_TEXT = 15000
PRODUCER = "Claude Opus 5.5 (Claude Code), under the owner's GO for Greenfield VII R06-P Pathfinder"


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
review: AI-only (single agent); exploratory evidence; not human-adjudicated; not independently verified; GPT-6.2 High (Sol) not consulted (packet prepared)
base commit: {PRE['base_commit']} (GF06 preservation tip)
scientific commit: {PRE['scientific_commit']} (tree {PRE['scientific_tree']}, branch {PRE['branch']}, local only)
preservation manifest sha256: {PRE['manifest_sha256']}
predecessor evidence: research-run-thist-tr01-gf-06-warped-world-v01-closeout-a007 (GF06)
inherited Notebook records: 11 recovered and digest-checked (inheritance/notebook/pins.json), including the three Search Study records at the revisions pinned by the GO
"""

claims = load("results/claims.json")
held = sum(c["evidence_matches"] for c in claims)
confirm = load("results/confirm/verdict.json")
repro = load("results/reproduction.json")
failed_k = [k for k, v in confirm["criteria"].items() if not v]


def rec(slug, attempt, status, title, summary, artifacts):
    return {"slug": slug, "attempt": attempt, "status": status, "lib_status": "completed" if status == "succeeded" else status,
            "title": title, "summary": summary, "artifacts": artifacts}


RECORDS = [
    rec("development-a001", "a001", "succeeded", "THIST GF07 development a001",
        "S0: GF06 timing denominators reconciled (9-50x is a per-edit serve ratio on n=100k central/mixed loads; lifecycle 5-8x; "
        "remote loads favour immunity alone); the 444 refused spans are depth-0 spans whose hybrid rows have radius 0, valid with "
        "canonical anchors; the 1.22e-4 vs 2.0e-10 discrepancy concerns GF03 f64 frame distances, not the route certificate. "
        "S2-1 census: competitive ball beats the relaxed scan below rho_ecc about 0.75 and loses above 1. S2-2: every arm exact "
        "(0 mismatches). S2-3: actual First Breath 4-bit kernel with a per-row angle interval (0 violations after a003 repair) "
        "and a frontier floor; pays only in the middle regime; FOX live payload scores bit-identical. S2-4: typed A* settles fewer "
        "states than Dijkstra; a similarity beam loses most bridge targets; recruited anchors add little on the 24 GF02 "
        "development queries (doc recall@10 0.938 to 0.958). S2-5: frontier repair exact; stale and skipped-reader controls caught.",
        ["docs/RECONCILIATION-GF06.md", "results/s0/gf06-timing.json", "results/s0/origin-spans.json", "results/s2/search-dev.json",
         "results/s2/census-dev.json", "results/s2/planner-dev.json", "results/s2/planner-selection.json", "results/s3/fb-quick.json",
         "results/s3/scope-dev.json", "results/s4/typed-dev.json", "results/s5/persist-dev.json", "docs/FB-BOUND.md"]),
    rec("fb-bound-a002", "a002", "failed", "THIST GF07 First Breath bound first audit a002",
        "First audit of the First Breath angle interval: 2 of 40,320 row checks fell outside (a query's own span, s = 1.00000004); "
        "FOX live-payload scores matched 46,613 of 63,728 rows because normalised vectors had been encoded. Repaired: 1e-3 r "
        "allowance and clamped audit quantity; raw vectors encoded.", ["results/attempts/s3-fb-quick-a001-bound-violation.json", "docs/ATTEMPTS.md"]),
    rec("motion-slack-a003", "a003", "failed", "THIST GF07 query-motion slack defect a003",
        "Query-motion reuse with a 4e-8 angle slack failed a floor check: computed angles of f32-normalised vectors are not a "
        "metric. Repaired with a norm-deviation slack. The motion section of the development persistence run is superseded.",
        ["results/attempts/motion-slack-a003.txt", "docs/ATTEMPTS.md"]),
    rec("planner-probe-a004", "a004", "superseded", "THIST GF07 first planner a004",
        "First planner with a map-based probe and an a-priori 25 % cap: median regret 1.14, max 3.23 on the quick set. Superseded "
        "by a vector probe and a cap chosen on development cells (selected 25 %).", ["results/s2/search-quick-planner.json"]),
    rec("companion-replay-a005", "a005", "succeeded", "THIST GF07 Search Study II companion replay a005",
        "Companion archive sha256 67a55243... verified and replayed in a separate folder with python -I: all 320 rows have identical "
        "work counters, controls identical, U within 7 ulp in 27 rows; timings differ. Search I, original Search II and Frolic "
        "camp00 archives not found; not replayed.", ["results/s0/companion-replay/replay-compare.txt", "results/s0/companion-replay/results.json",
                                                      "results/s0/companion-replay/controls.json", "results/s0/companion-replay/study.log"]),
    rec("confirmation-a006", "a006", "succeeded" if confirm["all_passed"] else "failed", "THIST GF07 confirmation a006",
        f"Criteria K1-K7 frozen before the run (contract sha256 in receipts/CONFIRMATION-FREEZE.json), fresh seeds. All passed = "
        f"{confirm['all_passed']}; failed criteria: {failed_k or 'none'}. Same author: not independent review.",
        ["docs/CONFIRMATION-CONTRACT.md", "receipts/CONFIRMATION-FREEZE.json", "results/confirm/verdict.json", "results/confirm/search.json",
         "results/confirm/fb.json", "results/confirm/scope.json", "results/confirm/persist.json", "results/confirm/typed.json", "results/confirm/tests.log"]),
    rec("reproduction-a007", "a007", "succeeded" if repro["all_identical"] and repro["all_steps_ok"] else "failed", "THIST GF07 reproduction a007",
        f"Clean rebuild and rerun of the quick sets: all steps exit zero: {repro['all_steps_ok']}; every non-timing field identical: "
        f"{repro['all_identical']}. Same machine and author.", ["results/reproduction.json"]),
    rec("motion-followup-a008", "a008", "succeeded", "THIST GF07 query-motion follow-up a008 (post hoc)",
        "After the confirmation: moves counted by kind and zero slack for a bit-identical query. No one-edge structural move (0/1,950) "
        "or combined move (0/1,967) kept the certificate; semantic 47/5,713; null moves 1,890/1,890. The confirmation's motion "
        "reuses were all null moves. Rule sound (0 wrong), economically useless at these densities: f - U is a median 2-13 % of "
        "an edge. Frozen copies of the changed files kept.", ["results/posthoc/motion-a008.json", "results/posthoc/motion-a008.log",
                                                             "native/frozen-confirmation/persist.rs", "native/frozen-confirmation/p_persist.rs"]),
    rec("closeout-a009", "a009", "succeeded", "THIST GF07 closeout a009",
        f"Preservation and closeout of Greenfield VII R06-P. Not an experiment. {held}/{len(claims)} claims match the raw results. "
        "Links a001 to a008. No successor campaign started.",
        ["docs/REPORT.md", "docs/CLAIMS.md", "results/claims.json", "docs/ESCALATION-PACKET-SOL.md", "manifests/PRESERVATION-MANIFEST.json",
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
                                               "operation_id": f"tr01gf07-{rec['attempt']}-doc", "text": text, "shared": True})])[0]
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
    args = {"operation_id": f"tr01gf07-lib-{rec['attempt']}", "campaign": CAMPAIGN, "attempt": rec["attempt"], "status": rec["lib_status"],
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
    path = camp / "receipts/REGISTRATION-GF07.json"
    save = lambda: path.write_text(json.dumps(out, indent=1, ensure_ascii=False), encoding="utf-8", newline="\n")
    done = {}
    links = {"a001": ("none", []), "a002": ("first audit for a001, repaired", ["a001"]), "a003": ("defect in a001 motion, repaired", ["a001"]),
             "a004": ("superseded by a001 planner", ["a001"]), "a005": ("companion replay for a001", ["a001"]), "a006": ("confirms a001", ["a001"]),
             "a007": ("reruns a001", ["a001"]), "a008": ("post-hoc follow-up to a006", ["a006", "a001"]),
             "a009": ("closeout of a001 to a008", ["a008", "a007", "a006", "a005", "a004", "a003", "a002", "a001"])}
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
