"""Register the GF02 closeout as a separate Library record (attempt a002), linked to the original a001 evidence.

Metadata only. Does not modify the a001 records. Writes receipts/REGISTRATION-a002.json.
usage: python -I -B scripts/register_closeout.py   (run from the campaign folder)
"""
import hashlib
import json
import sys
from pathlib import Path

sys.dont_write_bytecode = True
camp = Path.cwd()
sys.path.insert(0, str(camp / "scripts"))
from wb import call  # noqa: E402

CAMPAIGN = "thist-tr01-gf-02-growing-trees-v01"
CLOSE_LID = f"research-run-{CAMPAIGN}-closeout-a002"
A001_LID = f"research-run-{CAMPAIGN}-r00-r01-a001"


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


receipts = ["receipts/ISOLATION-AND-BASE-RECEIPT.md", "receipts/SCIENTIFIC-CLOSEOUT-RECEIPT.md", "receipts/CORRECTIONS-APPEND-ONLY.md",
            "receipts/REGISTRATION-CROSSWALK.md", "receipts/POST-REGISTRATION-CHECKS-a001.json", "manifests/PRESERVATION-MANIFEST.json",
            "manifests/EXTERNAL-DATA-CUSTODY.json"]
rows = "\n".join(f"- {r} | {(camp / r).stat().st_size} | {sha(camp / r)}" for r in receipts)
text = f"""# {CLOSE_LID}

campaign: {CAMPAIGN}
classification: preservation, custody and scientific closeout; NOT a new experimental run
attempt: a002 (closeout of a001)
status: completed (closeout)
lifecycle: proposed
qualification: HOLD
authority: proposed; no promotion, no production use, no successor campaign
linked experimental evidence: {A001_LID} (Notebook revision r-orraenix-4eec03385e5dc9b6da1ebf92f0901c01406f89bcb31d8be6e674d3ab6f466ec9; Library research:run:{CAMPAIGN}:a001:eaacff5767cf9eb18c3a). a001 is not modified or superseded.
retention: metadata only (paths, sizes, hashes, status, provenance, short summary); no source text, parsed payloads or vectors
review: AI-only. Independent scientific verification remains outstanding.

## Execution and attribution
- Experiments (R00 and R01) and a001: executed and registered by Claude Sonnet 5.5 (Claude Code), 2026-12-13.
- Preservation commit and closeout receipts: written and committed by Claude Sonnet 5.5 (Claude Code), 2026-12-13. The commit trailer names Claude Haiku 5.5 as the session attribution instruction required; this is attribution text, not a change of author.
- This a002 registration: executed by Claude Haiku 5.5 (Claude Code), 2026-12-13, under the owner's GO. Classification: closeout, not an experiment.

## Preservation
- Local branch: thist-tr01-gf02-snapshot-2026-12-13 (local only; not pushed; not merged)
- Campaign base commit: f307b8d4e780568a1b9c48a97723da12ff8633cf (checkout HEAD at 03:42 -0500; campaign files written after)
- Closeout commit: 6b322297ad2d9d6f322026ebcdd547121180d34f; tree d0e514af9f4ac90ab1d399ad98f326549afd7ea3; 71 files added under experiments/{CAMPAIGN}/
- Isolation: temporary Git index; main index, HEAD and working tree not used for staging; six unrelated rust-native changes left as found.
- Preservation manifest: manifests/PRESERVATION-MANIFEST.json, 70 files, SHA-256 3864f41f63ce3c9d8dac32b7721e5c72e420216b0daf25c0040de98966919cc7
- External custody: D:/thist-tr01-gf-02-data, 48 files, 60 MB, manifests/EXTERNAL-DATA-CUSTODY.json; retained; not in git.

## Retained limitations
1. Historical reproduction used a transcribed harness (native/src/bin/r00_historical.rs), not the original executable.
2. The distortion measurement covered all 36,018,828 unordered node pairs of the H0-SCALE joined tree (dimension 8, tau 2; rho_min 0.581934, rho_max 1.0; synthetic root included). Its 1.72 is max/min rho.
3. Parent-relative precision was tested through depth 128 within the stated ranges (caterpillar, branching 3, dimensions 2 and 8, tau 0.5 to 4, 60 pairs per configuration).
4. The public API agreement check covered only 500 sampled pairs (max |delta| 4.37e-07).
5. Cross-frame distances were not evaluated; cross-frame use is refused and tested only as refusal.
6. Independent scientific verification remains outstanding.

## Corrections
Append-only, in the commit: receipts/CORRECTIONS-APPEND-ONLY.md (three items). The a001 deliverables are not edited.

## Dependencies outside git (mutable or local-only)
- D:/thist-tr01-gf-02-data (external run data; custody manifest above).
- experiments/phoenix-hybrid-01 corpora and .phxe1 pages (some untracked, over 10 MB).
- Cargo target directory outside the repository (regenerable).
- Path dependencies on rust-native/phoenix/crates/phoenix-hyperbolic, phoenix-native/crates/phoenix-memory-embeddings and rust/phoenix/crates/phoenix-hyperbolic (all clean at the base commit).
- Scripts contain absolute D: and C: paths.

## Closeout receipts (path | bytes | SHA-256, client-computed)
{rows}
"""
data = text.encode("utf-8")
print("closeout bytes", len(data))
assert len(data) <= 16384, "record too long"
(camp / "receipts/CLOSEOUT-RECORD-a002.md").write_bytes(data)

absent = call([("orraenix_record_current", {"domain": "notebook", "local_id": CLOSE_LID})])[0]
assert "current_revision_id" not in absent, ("closeout local_id taken", absent)
a1 = call([("orraenix_record_current", {"domain": "notebook", "local_id": A001_LID})])[0]
print("a001 current:", a1.get("current_revision_id"), a1.get("payload_digest"))
pub = call([("orraenix_document_publish", {"domain": "notebook", "local_id": CLOSE_LID, "title": "THIST GF02 closeout a002",
                                           "operation_id": "tr01gf02-closeout-doc-a002", "text": text, "shared": True})])[0]
print("publish:", json.dumps(pub)[:400])
cur = call([("orraenix_record_current", {"domain": "notebook", "local_id": CLOSE_LID})])[0]
rev, n = cur["current_revision_id"], cur["payload_length"]
src = call([("orraenix_source_read", {"domain": "notebook", "reference": {"key": {"domain_id": "notebook", "local_id": CLOSE_LID}, "revision_id": rev}, "offset": 0, "length": n})])[0]
back = src["data"]
nb = {"local_id": CLOSE_LID, "revision_id": rev, "payload_length": n, "payload_digest": cur.get("payload_digest"),
      "sent_sha256": hashlib.sha256(data).hexdigest(), "readback_equals_sent": back == text,
      "readback_sha256_equals_digest": hashlib.sha256(back.encode("utf-8")).hexdigest() == cur.get("payload_digest")}
print("notebook readback:", json.dumps(nb))
assert nb["readback_equals_sent"] and nb["readback_sha256_equals_digest"]

reg_args = {"operation_id": "tr01gf02-closeout-lib-a002", "campaign": CAMPAIGN, "attempt": "a002", "status": "completed",
            "sources": [{"local_id": CLOSE_LID, "revision_id": rev}, {"local_id": A001_LID, "revision_id": a1["current_revision_id"]}]}
reg = call([("orraenix_library_register", reg_args)])[0]
print("register:", json.dumps(reg)[:1500])
assert reg.get("verified") is True, reg
lib_checks = []
for r, s in zip(reg["records"], reg["sha256"]):
    c = call([("orraenix_record_current", {"domain": "library", "local_id": r["key"]["local_id"]})])[0]
    lib_checks.append({"local_id": r["key"]["local_id"], "revision_id": r["revision_id"], "current_revision_id": c.get("current_revision_id"),
                       "payload_digest": c.get("payload_digest"), "expected_digest": s, "revision_matches": c.get("current_revision_id") == r["revision_id"],
                       "digest_matches": c.get("payload_digest") == s, "lifecycle": c.get("lifecycle")})
print("library checks:", json.dumps(lib_checks))
assert all(x["revision_matches"] and x["digest_matches"] for x in lib_checks)
a1_after = call([("orraenix_record_current", {"domain": "notebook", "local_id": A001_LID})])[0]
(camp / "receipts/REGISTRATION-a002.json").write_text(json.dumps({"closeout_record": nb, "publish": pub, "register_args": reg_args,
    "register_receipt": reg, "library_record_checks": lib_checks,
    "a001_unchanged": a1_after.get("current_revision_id") == a1["current_revision_id"]}, indent=1), encoding="utf-8", newline="\n")
print("a001 unchanged:", a1_after.get("current_revision_id") == a1["current_revision_id"])
