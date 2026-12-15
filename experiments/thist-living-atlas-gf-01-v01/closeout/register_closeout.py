"""Registers the GF-01 closeout (attempt a005) with its corrections. New records only; nothing is overwritten.

Usage: python -I -B closeout/register_closeout.py <commit-sha>
Receipts: closeout/library/. Uses the least-privileged Workbench agent identity through scripts/wb.py.
"""
import hashlib
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

C = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(C / "scripts"))
import t99_register as R  # noqa: E402

OUT = C / "closeout" / "library"
LID = f"research-run-{R.CAMPAIGN}-closeout-a005"


def save(name, obj):
    (OUT / name).write_text(json.dumps(obj, ensure_ascii=False, indent=1), encoding="utf-8", newline="\n")


def main():
    commit = sys.argv[1]
    OUT.mkdir(parents=True, exist_ok=True)
    assert not (OUT / "REGISTER-RECEIPT.json").exists(), "a005 already registered"
    free = R.wb([{"name": "orraenix_record_current", "arguments": {"domain": "notebook", "local_id": LID}}])[0]
    assert "current_revision_id" not in free, ("local_id already in use", free)

    when = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    arts = [("errata (append-only corrections E-01..E-15)", "closeout/THIST-GF01-ERRATA-V01.md"),
            ("closeout and custody obligations", "closeout/THIST-GF01-CLOSEOUT-V01.md"),
            ("digest crosswalk", "closeout/THIST-GF01-CROSSWALK-V01.json"),
            ("final closeout manifest", "closeout/THIST-GF01-CLOSEOUT-MANIFEST-V01.json")]
    lines = [
        f"[record=research_run | campaign={R.CAMPAIGN} | run=gf01-closeout | attempt=a005 | status=succeeded | authority=proposed | "
        "retention=metadata_only | review=ai_only, no reviewers | produced_by=claude_code (self-declared)]", "",
        f"Registered {when}. Git branch thist-lab-snapshot-2026-12-13, commit {commit}, parent 2f843f44; local only, not pushed.", "",
        "OWNER GO GF01 Preservation and Closeout: Greenfield I accepted as completed within its reported scope, pending independent "
        "scientific review. Qualification HOLD. No promotion, no production change, no successor campaign. No held-out rescoring.", "",
        "CORRECTION to the a004 record (research-run-thist-living-atlas-gf-01-v01-observatory-a004), which stays unchanged:",
        "- Ratio direction was reversed. The true reduced-rank score error is LARGER than the rank-10 margin (p50 0.00195): FOX global PCA "
        "5.5x (median) to 8.8x (RMS) at rank 96, and 3.3x to 5.4x at rank 192. The certificate bound is 174x the margin at rank 96, 105x at 192.",
        "- First Breath refined32 does not dominate every arm: several approximate arms are faster (0.54-1.84 ms vs 2.02 ms) but lose 32-58% of "
        "the exact top-10. It dominates the certified arms and the slower approximate arms.",
        "- Certified arms refine 95-100% of rows on FOX TQ; about 90% on held-out LIB DQ.",
        "- Refined32 agreement (membership and order, 1.000 on nine held-out cells) is empirical, not certified, and was measured as the owned "
        "kernel plus a harness f64 rerank, not through the organ.",
        "- The ~8x storage figure covers scanned codes only. Refined resident is ~3,468 B/row and retained payloads 3,565 B/row, both above raw f32.",
        "- The shared-atlas result is single-habitat transfer; a pooled basis was not tested.",
        "Further figure corrections (rows 16,956 evaluated + 4 censused-only; held-out resource-probe re-execution; unsaved script; others) "
        "are in the errata artifact.", "",
        "Terminal disposition: Observatory retain; reference Residual Atlas retain as correctness and negative-economics instrument; certified "
        "acquisition economically unfavorable; query-aware representation promising but unresolved; tested regional and cross-population "
        "representations rejected within measured scope; First Breath supported incumbent within measured scope.", "", "Artifacts:"]
    lines += [R.art(label, rel) for label, rel in arts]
    lines += ["", "Related attempts: " + ", ".join(R.local_id(a) for a in R.ATTEMPTS)]
    text = "\n".join(lines)
    raw = text.encode()
    assert len(raw) <= 16000
    want = hashlib.sha256(raw).hexdigest()

    pub_args = {"domain": "notebook", "local_id": LID, "title": "THIST GF-01 closeout a005", "operation_id": "thist-gf01-closeout-a005-publish-1",
                "text": text, "shared": True}
    save("PUBLISH-ARGUMENTS.json", pub_args)
    save("PUBLISH-RECEIPT.json", R.wb([{"name": "orraenix_document_publish", "arguments": pub_args}])[0])
    cur = R.wb([{"name": "orraenix_record_current", "arguments": {"domain": "notebook", "local_id": LID}}])[0]
    rev = cur["current_revision_id"]
    read = R.wb([{"name": "orraenix_source_read", "arguments": {"domain": "notebook", "reference": {
        "key": {"domain_id": "notebook", "local_id": LID}, "revision_id": rev}, "offset": 0, "length": cur["payload_length"]}}])[0]
    ok = read.get("data") == text and cur.get("payload_digest") == want
    save("READBACK.json", {"local_id": LID, "revision_id": rev, "commit_id": cur.get("created_commit_id"), "payload_digest": cur.get("payload_digest"),
                           "payload_length": cur.get("payload_length"), "readback_verified": ok})
    assert ok, "readback failed"

    args = {"operation_id": "thist-gf01-a005-register-1", "campaign": R.CAMPAIGN, "attempt": "a005", "status": "completed",
            "sources": [{"local_id": LID, "revision_id": rev}]}
    save("REGISTER-ARGUMENTS.json", args)
    rec = R.wb([{"name": "orraenix_library_register", "arguments": args}])[0]
    save("REGISTER-RECEIPT.json", rec)
    assert rec.get("verified") is True, rec

    cur = R.wb([{"name": "orraenix_record_current", "arguments": {"domain": "library", "local_id": r["key"]["local_id"]}} for r in rec["records"]])
    check = [{"local_id": r["key"]["local_id"], "revision_id": r["revision_id"], "commit_id": rec["commit_id"], "sha256": h,
              "current_ok": c.get("current_revision_id") == r["revision_id"] and c.get("payload_digest") == h
              and c.get("created_commit_id") == rec["commit_id"]} for r, h, c in zip(rec["records"], rec["sha256"], cur)]
    save("LIBRARY-CURRENT-CHECK.json", check)
    print(json.dumps({"notebook_revision": rev, "notebook_sha256": want, "library_commit": rec["commit_id"], "records": check}, indent=1))
    assert all(c["current_ok"] for c in check)


if __name__ == "__main__":
    main()
