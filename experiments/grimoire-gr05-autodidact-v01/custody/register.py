"""Registers each GR05 attempt in the Workbench Notebook (metadata only), then in the Library.

    python -I -B register.py <source-commit>

Uses the agent identity, which writes the Notebook only. An existing record is never overwritten; an
attempt already recorded in manifests/library/REGISTRATIONS.json is skipped. The attempts are listed
in custody/attempts.json.
"""
import datetime
import hashlib
import json
import pathlib
import subprocess
import sys

ROOT = "D:/orraenix-workbench-r02"
COMMAND = [sys.executable, "-I", "-B", f"{ROOT}/workbench.py", f"{ROOT}/orraenix-workspace.exe",
           f"{ROOT}/website-agent.json"]
BASE = pathlib.Path(__file__).resolve().parent.parent
CAMPAIGN = "grimoire-gr05-autodidact-v01"
OUT = BASE / "manifests/library/REGISTRATIONS.json"


def run(name, arguments):
    messages = [{"jsonrpc": "2.0", "id": 0, "method": "initialize", "params": {"protocolVersion": "2025-11-25"}},
                {"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": name, "arguments": arguments}}]
    ran = subprocess.run(COMMAND, input="".join(json.dumps(m) + "\n" for m in messages),
                         capture_output=True, encoding="utf-8", timeout=300)
    for line in ran.stdout.splitlines():
        if line.strip().startswith("{"):
            reply = json.loads(line)
            if reply.get("id") == 1:
                return reply
    raise SystemExit(f"no reply from the adapter for {name}")


def failed(reply):
    return "error" in reply or reply.get("result", {}).get("isError", False)


def payload(reply):
    if failed(reply):
        raise SystemExit(f"adapter error: {reply}")
    return json.loads(reply["result"]["content"][0]["text"])


def artifacts(paths):
    for path in paths:
        at = BASE / path
        files = sorted(p for p in at.rglob("*") if p.is_file()) if at.is_dir() else [at]
        for f in files:
            data = f.read_bytes()
            if f.suffix not in (".gz", ".zip"):
                data = data.replace(b"\r\n", b"\n")
            yield f"- {f.relative_to(BASE).as_posix()} | {len(data)} | {hashlib.sha256(data).hexdigest()}"


def main(commit):
    done = json.loads(OUT.read_text(encoding="utf-8")) if OUT.exists() else {}
    OUT.parent.mkdir(parents=True, exist_ok=True)
    listed = json.loads((BASE / "custody/attempts.json").read_text(encoding="utf-8"))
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
            f"Registered {now}. Source commit {commit}, local and not pushed. Development research only; no terminal seed. "
            "No file is ingested.",
            "",
            f"Summary: {summary}",
            "",
            f"Artifacts, relative to experiments/{CAMPAIGN} (path | bytes | sha256, client-computed; text over LF):",
            *artifacts(paths),
            "",
            "Related: packet GR05-AUTODIDACT-DEEP-FORGE-RUN-PLAN.md (sha256 2dcefde62cfb81ebeb9527b2eb429bceca004d0435c0d62fafdd5982ff576170); proposed, not dispatched.",
        ])
        assert len(text.encode("utf-8")) <= 16384, f"{attempt}: record too large"

        if not failed(run("orraenix_record_current", ref)):
            raise SystemExit(f"{local_id} already exists; not overwriting")
        payload(run("orraenix_document_publish", {
            **ref, "title": f"GRIMOIRE GR05 autodidact · {attempt} (run record, proposed)",
            "operation_id": f"claude-code-gr05-{attempt}-publish", "text": text, "shared": True}))
        cur = payload(run("orraenix_record_current", ref))
        back = payload(run("orraenix_source_read", {
            "domain": "notebook", "reference": {"key": cur["key"], "revision_id": cur["current_revision_id"]},
            "length": cur["payload_length"]}))["data"]
        data = back.encode("utf-8")
        if not (text in back and hashlib.sha256(data).hexdigest() == cur["payload_digest"]):
            raise SystemExit(f"{local_id}: notebook readback mismatch")

        receipt = payload(run("orraenix_library_register", {
            "operation_id": f"gr05-lib-{attempt}", "campaign": CAMPAIGN, "attempt": attempt, "status": status,
            "sources": [{"local_id": local_id, "revision_id": cur["current_revision_id"]}]}))
        entry = {"status": status, "local_id": local_id, "revision_id": cur["current_revision_id"],
                 "payload_digest": cur["payload_digest"], "verified": receipt.get("verified"),
                 "queued": bool(receipt.get("queued"))}
        if receipt.get("verified"):
            checks = []
            for record, digest in zip(receipt["records"], receipt["sha256"]):
                lib = payload(run("orraenix_record_current", {
                    "domain": record["key"]["domain_id"], "local_id": record["key"]["local_id"]}))
                checks.append(lib.get("current_revision_id") == record["revision_id"]
                              and lib.get("created_commit_id") == receipt["commit_id"]
                              and lib.get("payload_digest") == digest)
            entry |= {"run_key": receipt["reference"]["key"]["local_id"], "commit_id": receipt["commit_id"],
                      "sha256": receipt["sha256"], "records_checked": all(checks)}
        done[attempt] = entry
        # A new file swapped in: truncating this one fails while another program has it mapped.
        fresh = OUT.with_suffix(".new")
        fresh.write_text(json.dumps(done, indent=2) + "\n", encoding="utf-8", newline="\n")
        fresh.replace(OUT)
        print(attempt, status, "verified" if entry["verified"] else "PENDING", entry.get("records_checked"), flush=True)


if __name__ == "__main__":
    main(sys.argv[1])
