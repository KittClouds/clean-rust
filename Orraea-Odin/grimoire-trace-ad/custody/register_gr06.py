"""Registers GR06 Wave 1 attempts in the Workbench Notebook (metadata only), then in the Library.

    python -I -B custody/register_gr06.py <source-commit>

Route: stdio MCP adapter, agent identity (website-agent.json), Notebook write only. An existing record is
never overwritten; an attempt already in receipts/REGISTRATIONS-GR06.json is skipped. Authority is always
"proposed"; review is AI-only. No file content is ingested, only paths, byte lengths and SHA-256 (client-computed).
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
CAMPAIGN = "grimoire-gr06-dv-trace-autodidact-v01"
OUT = BASE / "receipts/REGISTRATIONS-GR06.json"

ATTEMPTS = [
    ("a001", "completed",
     "F0 custody preflight. 128/128 files of cbwa-v2, kitsune-trace and dragonfly-spanner re-hash identically at start and at close "
     "(tree manifest sha256 4779140c596b29e32d4801c3ea1b7e5c84fed9128310be3d99c62b9a4fe2ac1a); no tracked file under rust/, rust-native/, "
     "systems/ or the frozen packages is modified. Pinned contracts pulled from R02 and verified by revision, length and SHA-256.",
     ["custody/F0-TREE-MANIFEST.sha256"]),
    ("a002", "completed",
     "F1 gauntlet T1-T8 all pass (8/7/13/4/13/31/81/34 checks). T7 FAILED on its first full run (1 of 81 checks: a refuted general term could "
     "never be re-admitted, so the learner fragmented); the learner was fixed and the whole gauntlet rerun. The failing run's console output "
     "was not saved as a file. Oracle equivalence = answer-log hash only. Ettin flip 301/301 (near-tautological by construction). "
     "Envelope round trip is a struct byte copy, not learner-state serialisation. 11,028 read-path queries, 0 mutations, 0 allocations; 0 leaks.",
     ["receipts/f1-final.json", "receipts/f1-final.stdout.txt", "src/gr06_tests.odin", "src/gr06_tests2.odin"]),
    ("a003", "partial",
     "F2 opportunity atlas, 5,000 traces (1,000 ledger seeds x 5 replicates, regime A), all candidates counted. Multi-hop chasm prevalence "
     "4.81% of barriers, below the 5% target and above the 1% stop line. Chasm definition is the author's operationalisation.",
     ["receipts/f2-atlas.json"]),
    ("a004", "null",
     "F3-A effect-barred fork, 5 replicates x 5 arms. A > B, C, E NOT supported: A-B = -24,205 (se 26,334); C identical to A; A-D = -19,808 "
     "(retracting the REG law improves utility in 5/5); A-E +35,777 (t 1.57). No parent->descendant lineage exists in this domain. "
     "30% contradiction stress: system abstains instead of promoting; noise-free baseline already leaks wrong links.",
     ["receipts/f3a-effect-barred-fork.json"]),
    ("a005", "completed",
     "F3-B ANAMNESIS R0/R1/R2_FNF over N_bank 10..10000: 0 missed wakes, sibling_recomputed 0; R2 beats a stored-key exhaustive scan from "
     "about N=100. Wake predicate is structural, not an entity-resolution oracle.",
     ["receipts/f3b-anamnesis.json"]),
    ("a006", "null",
     "F3-C economics vs DR0, DR1, DR3, Equal-Budget Offline, Eager over four streams. Kill rule 2 fires: DV-Trace-AD loses to DR3 in all four "
     "(-355, -505, -586, -646 per doc). 0 unsound relaxations, but 14.9% of committed same-entity links wrong in the stationary stream. "
     "Dispatch microbench: indexed beats linear from |L| about 96, parity 0 violations.",
     ["receipts/f3c-economics-and-dispatch.json", "receipts/f3c.stdout.txt"]),
    ("a007", "partial",
     "F3-D Lacey plasticity fork A->B->C->A': ossification signal on C and returning A, none on B; H1 worse for the consolidated learner in "
     "every regime; reload-from-A beats the continuing learner on return. Tolerance not pre-registered. Reload is replay verified by digest.",
     ["receipts/f3d-plasticity-fork.json", "receipts/f3d.stdout.txt"]),
    ("a008", "superseded",
     "Development probes (world statistics and a 600-doc six-system run) from before the T7 learner fix and the final billing convention. "
     "Not evidence; kept so earlier numbers can be traced.",
     ["receipts/dev-sys-probe.stdout.txt", "receipts/dev-world-probe.stdout.txt"]),
    ("a009", "partial",
     "Wave 1 closeout. Negative/partial: DV-Trace-AD does not clear its kill rules on exposed seeds. Stops for Grim and Lacey review; no predictions "
     "freeze, no blind seeds, no push, no promotion, no Environment C.",
     ["GR06-NEGATIVE-RESULTS.md", "receipts/GR06-MANIFEST.sha256"]),
    ("a010", "completed",
     "Receipt correction. The JSON receipts listed in a002-a007 were not valid JSON: Odin fmt read literal braces as format "
     "directives. Emitters fixed; all six receipts regenerated with the same code and seeds; 931 non-timing (key, value) pairs "
     "identical to the registered files, console text identical, all parse. Supersedes the JSON artifacts of a002-a007 (their "
     "results stand). Also clears one missed -vet warning in the harness; adds F3-A/F3-B console output.",
     ["receipts/f1-final.json", "receipts/f2-atlas.json", "receipts/f3a-effect-barred-fork.json", "receipts/f3b-anamnesis.json",
      "receipts/f3c-economics-and-dispatch.json", "receipts/f3d-plasticity-fork.json", "receipts/harness-all.stdout.txt",
      "bench/gr06_harness.odin", "bench/f1_gauntlet.odin"]),
    ("a011", "completed",
     "Review audit of F3-C (cost_audit, same streams/seeds/budgets, reproduces counts exactly). Every probing system spends its "
     "probe budget by doc 150-204, so the shift_t250 and A_B_A results measure no post-shift observation, not adaptation. "
     "Stationary: DV makes fewer wrong answers than DR3 (359 vs 676) and loses on metered cost (631 vs 144 per doc); "
     "the verdict reverses below 277 per doc and the cost weights were not pre-registered. Discharge = 6 consecutive "
     "non-oracle merge-conflict checks; proven terms are never re-checked. F2 chasm is a positional proxy.",
     ["bench/cost_audit.odin", "receipts/cost-audit.stdout.txt", "GR06-NEGATIVE-RESULTS.md", "receipts/GR06-MANIFEST.sha256"]),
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
        f = BASE / path
        data = f.read_bytes().replace(b"\r\n", b"\n")
        yield f"- {f.relative_to(BASE).as_posix()} | {len(data)} | {hashlib.sha256(data).hexdigest()}"


def main(commit):
    done = json.loads(OUT.read_text(encoding="utf-8")) if OUT.exists() else {}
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
            f"Registered {now}. Source commit {commit}, local and not pushed. GR06 Wave 1, exposed seeds 40000..40999 only; no blind seed "
            "generated; no predictions frozen. No file is ingested.",
            "",
            f"Summary: {summary}",
            "",
            f"Artifacts, relative to Orraea-Odin/grimoire-trace-ad (path | bytes | sha256, client-computed; text over LF):",
            *artifacts(paths),
            "",
            "Related: plan grimoire-gr06-reframed-dv-trace-plan-20261219 (sha256 ef9e6e59efc9f001c9b1757cac08af034f8fcf3bb67a9a5983bdf1938b0630e0); "
            "charter grimoire-4seat-consolidation-charter-20261219 (sha256 355952edfe17f26a0a01a6b66aa8af25b1e8c77eb7da78f1554e3acaa66723a2).",
        ])
        assert len(text.encode("utf-8")) <= 16384, f"{attempt}: record too large"

        if not failed(run("orraenix_record_current", ref)):
            raise SystemExit(f"{local_id} already exists; not overwriting")
        payload(run("orraenix_document_publish", {
            **ref, "title": f"GRIMOIRE GR06 DV-Trace-AD · {attempt} (run record, proposed)",
            "operation_id": f"claude-code-gr06-{attempt}-publish", "text": text, "shared": True}))
        cur = payload(run("orraenix_record_current", ref))
        back = payload(run("orraenix_source_read", {
            "domain": "notebook", "reference": {"key": cur["key"], "revision_id": cur["current_revision_id"]},
            "length": cur["payload_length"]}))["data"]
        data = back.encode("utf-8")
        if not (text in back and hashlib.sha256(data).hexdigest() == cur["payload_digest"]):
            raise SystemExit(f"{local_id}: notebook readback mismatch")

        receipt = payload(run("orraenix_library_register", {
            "operation_id": f"gr06-lib-{attempt}", "campaign": CAMPAIGN, "attempt": attempt, "status": status,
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
        fresh = OUT.with_suffix(".new")
        fresh.write_text(json.dumps(done, indent=2) + "\n", encoding="utf-8", newline="\n")
        fresh.replace(OUT)
        print(attempt, status, "verified" if entry["verified"] else "PENDING", entry.get("records_checked"), flush=True)


if __name__ == "__main__":
    main(sys.argv[1])
