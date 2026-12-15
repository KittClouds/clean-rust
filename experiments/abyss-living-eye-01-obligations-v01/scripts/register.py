"""Register the Living Eye I obligation attempts in ORRAENIX Workbench R02 (metadata only, procedure in AGENTS.md).

Writes receipts/REGISTRATION.json. usage: python -I -B scripts/register.py   (run from the campaign folder)
"""
import hashlib
import json
import sys
from pathlib import Path

sys.dont_write_bytecode = True
camp = Path.cwd()
sys.path.insert(0, str(camp / "scripts"))
from wb import call  # noqa: E402

CAMPAIGN = "abyss-living-eye-01-obligations-v01"
MAX_TEXT = 15000
PRODUCER = "Claude (Claude Code, claude-sonnet-5-5), under the owner's GO to resolve the reviewer's seven obligations"


def sha_bytes(b):
    return hashlib.sha256(b).hexdigest()


def artifact_rows(paths):
    return "\n".join(f"- {p} | {(camp / p).stat().st_size} bytes | sha256 {sha_bytes((camp / p).read_bytes())} (client-computed)" for p in paths)


COMMON = f"""campaign: {CAMPAIGN}
authority: proposed (evidence, not verified, not promoted; no production use)
qualification: HOLD
retention: metadata only (paths, sizes, hashes, status, provenance, short summary); no source text, payloads or vectors
review: AI-only (single agent); exploratory evidence; not human-adjudicated; not independently verified
custody: local files, not committed to git
predecessor: research-run-abyss-living-eye-01-v01-a001 and research:run:abyss-living-eye-01-v01:living-eye-01-a001:10aa98d47c51418c89f8 (unmodified)
"""


def rec(slug, attempt, status, title, summary, artifacts):
    return {"slug": slug, "attempt": attempt, "status": status, "lib_status": "completed" if status == "succeeded" else status,
            "title": title, "summary": summary, "artifacts": artifacts}


RECORDS = [
    rec("harness-a001", "a001", "failed", "Living Eye I obligations: constructed-tie harness a001",
        "First constructed-tie run panicked: generated f32 values exceeded the reference's |x| <= 1e6 domain. Exponent range "
        "narrowed and rerun in a002. No scientific result from this attempt.", ["verify/src/main.rs"]),
    rec("arithmetic-reload-parity-a002", "a002", "succeeded", "Living Eye I obligations: arithmetic, repair, reload, parity a002",
        "Shipped grow_expansion is not TwoSum: 7,640/10,380 real pairs outside the 2-ulp enclosure, 5,816/11,020 retained intervals "
        "do not contain the exact value, 3,451/20,000 constructed ties reported unequal; all 18 delivered step-arm rankings still "
        "correct. Shipped serde_json lacks float_roundtrip: cold restart identical in 7/18 records, 18/18 with the fix. Repairs "
        "209 = 80 changed + 53 stayed true + 76 stayed false. Independent exact parity over six steps and three arms: 18/18. Step 3 "
        "edit allowance covers this trace but is not guaranteed in general (open).",
        ["results/independent-check.json", "scripts/check.py", "corrected/src/le01_contract.rs", "corrected/src/le02_memory_of_distinction.rs",
         "corrected/Cargo.toml", "corrected/tests/obligations.rs", "results/corrected-expedition/LE02-MEMORY-OF-DISTINCTION-V01.json",
         "results/corrected-expedition/LE05-INHABITED-EYE-V01.json", "results/original-hashes-before.sha256"]),
    rec("creative-eye-a003", "a003", "succeeded", "Living Eye I obligations: Creative Eye population a003",
        "Original Pass I population recovered (all published statistics and check counts match, 0 mismatches). LE04 used another "
        "population: three-valued answers, a partial receipt that provably never adds a conflict, no probe or partition checks. "
        "Passes II and III not reconstructed; original archive not on this host.", ["scripts/creative_eye.py", "results/creative-eye.json"]),
    rec("tq4-bound-a004", "a004", "succeeded", "Living Eye I obligations: TQ4 correspondence a004",
        "GF07 native-kernel bound on the 865-row cohort: 0/10,380 violations, median width 0.34, median query excludes no row from "
        "top 10. AFE-01 E3d2/E3d8 enclosures of their own kernels rechecked exactly: 0 violations. AFE-01 derivation not re-proved.",
        ["results/tq4-native-bound.json", "results/independent-check.json", "verify-fb/src/main.rs", "scripts/check_fb.py"]),
    rec("closeout-a005", "a005", "succeeded", "Living Eye I obligations: report and review packet a005",
        "Report on the seven obligations, one-command reproduction (result files identical on rerun) and a review packet with both "
        "campaigns' files for the reviewer. Obligation 7 (archive transfer) stays open.",
        ["reports/OBLIGATIONS-V01.md", "scripts/reproduce.sh", "results/reproduce.log", "deliverables/LIVING-EYE-I-REVIEW-PACKET-V01.zip"]),
    rec("archive-replay-a006", "a006", "succeeded", "Living Eye I obligations: inheritance archive replay a006",
        "Archive (22,412 bytes, sha256 96d31540...4fa9f) transferred and verified; all four scripts replayed, outputs identical "
        "after CRLF-to-LF. Shipped Rust LE04 compiler matches the original Pass I population: 960/960 conflict sets, 9,623 witness "
        "words valid, 194,880 partition and 15,360 subset checks, 0 mismatches. Obligation 7 closed; supersedes the 'archive not on "
        "this host' statements in a003 and a005. Passes II and III replayed in Python only.",
        ["results/archive-replay.json", "results/native-pass-i.json", "scripts/replay_archive.py", "scripts/export_pass_i.py",
         "reports/OBLIGATIONS-V01.md", "deliverables/LIVING-EYE-I-REVIEW-PACKET-V01.zip"]),
    rec("native-pass-ii-iii-a007", "a007", "succeeded", "Living Eye I obligations: original Pass II and III natively a007",
        "Original Pass II and III populations run through the shipped Rust crate. Pass II numerics: anchored, directional and rolling "
        "(original update order) identical over 294,912 intervals each, 0 wrong answers; rolling in the shipped order is sound but looser "
        "(21,073 intervals differ, 6 extra refreshes). Structure: identical over 9,216 checks. Pass III primitives with the original policy: "
        "identical. Shipped CoupledIntObserver: 6,144/6,144 answers correct, 0 invalid witnesses, but a different acquisition policy. "
        "Also records that the a006 rebuild overwrote the V01 packet registered in a005 (b004139e...); that packet and the a005 run log "
        "are not recoverable; the a002 LE05 result was restored byte for byte. New packet is V02.",
        ["results/native-pass-ii-iii.json", "verify/src/fixtures.rs", "verify/src/main.rs", "scripts/export_pass_ii_iii.py",
         "scripts/restore_le05.py", "scripts/check_registered.py", "scripts/packet.py", "scripts/reproduce.sh",
         "reports/OBLIGATIONS-V01.md", "deliverables/LIVING-EYE-I-REVIEW-PACKET-V02.zip"]),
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
                                               "operation_id": f"leobl-{rec['attempt']}-doc", "text": text, "shared": True})])[0]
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
    args = {"operation_id": f"leobl-lib-{rec['attempt']}", "campaign": CAMPAIGN, "attempt": rec["attempt"], "status": rec["lib_status"],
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
    out = {"campaign": CAMPAIGN, "records": {}, "library": {}}
    path = camp / "receipts/REGISTRATION.json"
    save = lambda: path.write_text(json.dumps(out, indent=1, ensure_ascii=False), encoding="utf-8", newline="\n")
    done = {}
    if path.exists():
        out = json.loads(path.read_text(encoding="utf-8"))
        done = dict(out["records"])
    links = {"a001": ("none", []), "a002": ("rerun after a001", ["a001"]), "a003": ("companion to a002", ["a002"]),
             "a004": ("companion to a002", ["a002"]), "a005": ("closeout of a001 to a004", ["a004", "a003", "a002", "a001"]),
             "a006": ("addendum to a005; closes the archive obligation", ["a005", "a003"]),
             "a007": ("follows a006; runs the archive populations natively", ["a006", "a002"])}
    for r in RECORDS:
        if r["attempt"] in out["library"]:
            continue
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
