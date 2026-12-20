"""Registers each GR-04R attempt in the Workbench Notebook (metadata only), then in the Library.

    python -I -B register.py <source-commit>

Uses the agent identity, which writes the Notebook only. An existing record is never overwritten; an
attempt already recorded in manifests/library/REGISTRATIONS.json is skipped.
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
CAMPAIGN = "grimoire-gr04r-invocation-rescue-v01"
OUT = BASE / "manifests/library/REGISTRATIONS.json"

# attempt, status, what it is, receipt paths relative to the campaign
ATTEMPTS = [
    ("math-a001", "completed", "Independent check of Mathematical Pass I: no discrepancy in the restricted results.",
     ["math/verify_math_pass1.py", "math/MATH-VERIFICATION.md", "receipts/math-a001"]),
    ("census-a001", "aborted", "Portfolio census stopped: the no-library baseline was recomputed per portfolio.",
     ["receipts/census-a001"]),
    ("census-a002", "aborted", "Single-threaded census stopped; replaced by a parallel one with the same computation.",
     ["receipts/census-a002", "receipts/census-a002.stderr.log"]),
    ("census-a003", "completed", "All 16 definition subsets on 896 tasks; Promotion Debt identity holds on 14,336 rows.",
     ["receipts/census-a003", "receipts/census-a003.stderr.log"]),
    ("arms-a001", "completed", "First timed factorial arms on exposed workloads, before invocation was optimised.",
     ["receipts/arms-a001", "receipts/arms-a001.stderr.log"]),
    ("arms-a002", "completed", "Timed factorial arms on exposed workloads: goal search 4.4x over eager without any library.",
     ["receipts/arms-a002", "receipts/arms-a002.stderr.log"]),
    ("stress-a001", "failed", "Stress run failed: memory allocation while certifying the five-entity universe.",
     ["receipts/stress-a001", "receipts/stress-a001.stderr.log"]),
    ("stress-a002", "completed", "Sparse, five-entity, depth-6, eight-definition and arity-3 development workloads.",
     ["receipts/stress-a002"]),
    ("deep7-a001", "aborted", "Depth-7 probe with a generator defect: 16 of 80 targets cost 8.", ["receipts/deep7-a001"]),
    ("deep7-a002", "completed", "Two-arm depth-7 probe.", ["receipts/deep7-a002"]),
    ("deep7-a003", "completed", "All goal-directed arms at depth 7; the gated library reaches 0.86x.",
     ["receipts/deep7-a003"]),
    ("larger-a001", "completed", "All candidate definitions under the gate: 0.62x at depth 7, worse on shallow workloads.",
     ["receipts/larger-a001"]),
    ("adaptive-a001", "completed", "Primitive-first adaptive recruitment on development workloads.",
     ["receipts/adaptive-a001"]),
    ("held-a001", "completed", "Held-out confirmation 1: five of seven predictions met; unbounded fallback failed at 10x.",
     ["HELD-OUT-PREDICTIONS.md", "HELD-OUT-RESULTS.md", "receipts/held-a001"]),
    ("probe-a001", "completed", "Bounded library probe on development seeds.", ["receipts/probe-a001"]),
    ("fresh-a001", "completed", "Held-out confirmation 2: probe 0.72x at depth 7, 0.86x pooled; objective not met.",
     ["HELD-OUT-PREDICTIONS-2.md", "receipts/fresh-a001"]),
    ("memory-a001", "completed", "Peak working set per arm.", ["analysis/peak_memory.py", "receipts/memory-a001"]),
    ("report-a001", "completed",
     "Consolidated rescue report. Goal-directed search is the large gain and needs no library. A bounded library probe "
     "pays only on depth-7 targets (0.62x to 0.72x); pooled 0.86x, development objective not met. No terminal contract "
     "proposed.", ["GR04R-RESCUE-REPORT.md", "GR04R-CHARTER.md"]),
    ("checkpoint-a001", "completed",
     "Portable frozen checkpoint v1 (sha256 1bc26a63e52cc6b20018bcd39f3ecdfad61157939275501337e15314b81a0608). From a "
     "clean copy with an empty Cargo home, 54,304 receipt rows reproduced with no non-timing difference. Not yet run "
     "on another machine.", ["checkpoint/CHECKPOINT-v1.md", "checkpoint/out/GR04R-CHECKPOINT-v1.zip"]),
]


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
    for attempt, status, summary, paths in ATTEMPTS:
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
            "Related: research-run-grimoire-gr04-abstraction-forge-v01-terminal-q001-a001 (parent, unchanged).",
        ])
        assert len(text.encode("utf-8")) <= 16384, f"{attempt}: record too large"

        if not failed(run("orraenix_record_current", ref)):
            raise SystemExit(f"{local_id} already exists; not overwriting")
        payload(run("orraenix_document_publish", {
            **ref, "title": f"GRIMOIRE GR-04R invocation rescue · {attempt} (run record, proposed)",
            "operation_id": f"claude-code-gr04r-{attempt}-publish", "text": text, "shared": True}))
        cur = payload(run("orraenix_record_current", ref))
        back = payload(run("orraenix_source_read", {
            "domain": "notebook", "reference": {"key": cur["key"], "revision_id": cur["current_revision_id"]},
            "length": cur["payload_length"]}))["data"]
        data = back.encode("utf-8")
        if not (text in back and hashlib.sha256(data).hexdigest() == cur["payload_digest"]):
            raise SystemExit(f"{local_id}: notebook readback mismatch")

        receipt = payload(run("orraenix_library_register", {
            "operation_id": f"gr04r-lib-{attempt}", "campaign": CAMPAIGN, "attempt": attempt, "status": status,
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
        OUT.write_text(json.dumps(done, indent=2) + "\n", encoding="utf-8", newline="\n")
        print(attempt, status, "verified" if entry["verified"] else "PENDING", entry.get("records_checked"), flush=True)


if __name__ == "__main__":
    main(sys.argv[1])
