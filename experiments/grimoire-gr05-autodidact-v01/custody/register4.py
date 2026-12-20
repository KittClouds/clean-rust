"""Registers AD-DF-04 attempts (exposed engineering work) in the Workbench Notebook, then in the Library.

    python -I -B custody/register4.py <source-commit>

Same route and checks as custody/register.py (agent identity, Notebook only, read-back by digest, Library receipt
verified, Library records checked against their revision and SHA-256). Attempts are listed in
custody/attempts-ad4.json; results go to manifests/library/REGISTRATIONS-AD4.json. A registered attempt is skipped,
never overwritten. Authority is always "proposed"; review is AI-only.
"""
import datetime
import hashlib
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import register as base  # noqa: E402  (module-level code defines helpers only; its main() is not run)

CAMPAIGN = base.CAMPAIGN
BASE = base.BASE
OUT = BASE / "manifests/library/REGISTRATIONS-AD4.json"
ATTEMPTS = BASE / "custody/attempts-ad4.json"


def main(commit):
    done = json.loads(OUT.read_text(encoding="utf-8")) if OUT.exists() else {}
    OUT.parent.mkdir(parents=True, exist_ok=True)
    listed = json.loads(ATTEMPTS.read_text(encoding="utf-8"))
    for attempt, status, summary, paths in listed:
        if attempt in done:
            continue
        local_id = f"research-run-{CAMPAIGN}-{attempt}"
        ref = {"domain": "notebook", "local_id": local_id}
        now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        text = "\n".join([
            f"[record=research_run | campaign={CAMPAIGN} | attempt={attempt} | status={status} | authority=proposed | "
            "retention=metadata_only | review=ai_only, no reviewers | produced_by=claude_code (self-declared)]",
            "",
            f"Registered {now}. Source commit {commit}, local and not pushed. AD-DF-04 exposed engineering only; "
            "no fresh seed used; fresh AD-DF-04 stage not authorised. No file is ingested.",
            "",
            f"Summary: {summary}",
            "",
            f"Artifacts, relative to experiments/{CAMPAIGN} (path | bytes | sha256, client-computed; text over LF):",
            *base.artifacts(paths),
            "",
            "Related: AD-DF-03 closed (commit 8e43aa2f); AD-DF-04 brief grimoire-ad-df-04-chasm-anamnesis-design-20261216 "
            "(proposed design only, no execution GO).",
        ])
        assert len(text.encode("utf-8")) <= 16384, f"{attempt}: record too large"

        if not base.failed(base.run("orraenix_record_current", ref)):
            raise SystemExit(f"{local_id} already exists; not overwriting")
        base.payload(base.run("orraenix_document_publish", {
            **ref, "title": f"GRIMOIRE GR05 AD-DF-04 · {attempt} (run record, proposed)",
            "operation_id": f"claude-code-gr05-{attempt}-publish", "text": text, "shared": True}))
        cur = base.payload(base.run("orraenix_record_current", ref))
        back = base.payload(base.run("orraenix_source_read", {
            "domain": "notebook", "reference": {"key": cur["key"], "revision_id": cur["current_revision_id"]},
            "length": cur["payload_length"]}))["data"]
        data = back.encode("utf-8")
        if not (text in back and hashlib.sha256(data).hexdigest() == cur["payload_digest"]):
            raise SystemExit(f"{local_id}: notebook readback mismatch")

        receipt = base.payload(base.run("orraenix_library_register", {
            "operation_id": f"gr05-lib-{attempt}", "campaign": CAMPAIGN, "attempt": attempt, "status": status,
            "sources": [{"local_id": local_id, "revision_id": cur["current_revision_id"]}]}))
        entry = {"status": status, "local_id": local_id, "revision_id": cur["current_revision_id"],
                 "payload_digest": cur["payload_digest"], "verified": receipt.get("verified"),
                 "queued": bool(receipt.get("queued"))}
        if receipt.get("verified"):
            checks = []
            for record, digest in zip(receipt["records"], receipt["sha256"]):
                lib = base.payload(base.run("orraenix_record_current", {
                    "domain": record["key"]["domain_id"], "local_id": record["key"]["local_id"]}))
                checks.append(lib.get("current_revision_id") == record["revision_id"]
                              and lib.get("created_commit_id") == receipt["commit_id"]
                              and lib.get("payload_digest") == digest)
            entry |= {"run_key": receipt["reference"]["key"]["local_id"], "commit_id": receipt["commit_id"],
                      "sha256": receipt["sha256"], "records_checked": all(checks)}
        done[attempt] = entry
        fresh = OUT.with_suffix(".new")
        fresh.write_text(json.dumps(done, indent=2) + "\n", encoding="utf-8", newline="\n")
        fresh.replace(OUT)
        print(attempt, status, "verified" if entry["verified"] else "PENDING", entry.get("records_checked"), flush=True)


if __name__ == "__main__":
    main(sys.argv[1])
