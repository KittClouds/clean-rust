r"""AGENTS.md compliant ORRÆNIX Library registration via D:\orraenix-workbench-r02\workbench.py + website-agent.json."""
import hashlib
import json
import os
import subprocess
import uuid

WORKBENCH = r"D:\orraenix-workbench-r02\workbench.py"
EXE = r"D:\orraenix-workbench-r02\orraenix-workspace.exe"
CFG = r"D:\orraenix-workbench-r02\website-agent.json"
ROOT = r"C:\code land\orraenix-loom-v01"
EV07 = os.path.join(ROOT, "evidence", "07", "a001")


def call_wb(calls):
    reqs = "\n".join(
        json.dumps({"jsonrpc": "2.0", "id": i, "method": "tools/call", "params": {"name": n, "arguments": a}})
        for i, (n, a) in enumerate(calls, start=1)
    ) + "\n"
    p = subprocess.run(
        ["python", "-I", "-B", WORKBENCH, EXE, CFG],
        input=reqs,
        capture_output=True,
        text=True,
        timeout=45,
    )
    if p.returncode != 0:
        raise RuntimeError(f"workbench failed ({p.returncode}): {p.stderr}")
    return [json.loads(line) for line in p.stdout.splitlines() if line.strip()]


# Step 1 & 2: Pick next free local_id research-run-orraenix-loom-v01-aNNN
chosen_attempt = None
chosen_local_id = None
for n in range(1, 20):
    att = f"a{n:03d}"
    lid = f"research-run-orraenix-loom-v01-{att}"
    res = call_wb([("orraenix_record_current", {"domain": "notebook", "local_id": lid})])[0]
    r = res.get("result", {})
    if r.get("isError") and "RESOURCE_UNAVAILABLE_OR_DENIED" in r.get("content", [{}])[0].get("text", ""):
        chosen_attempt = att
        chosen_local_id = lid
        break
assert chosen_local_id is not None, "no free attempt slot found"

# Compute exact artifact lengths and client SHA-256 hashes
artifact_rel_paths = [
    "DECISION.md",
    "evidence/LEDGER.json",
    "evidence/00/a001/receipt.json",
    "evidence/01/a001/receipt.json",
    "evidence/02/a003/receipt.json",
    "evidence/03/a003/receipt.json",
    "evidence/04/a003/receipt.json",
    "evidence/05/a003/receipt.json",
    "evidence/06/a002/receipt.json",
    "evidence/07/a003/receipt.json",
]
artifact_lines = []
for rel in artifact_rel_paths:
    full = os.path.join(ROOT, rel)
    data = open(full, "rb").read()
    sha = hashlib.sha256(data).hexdigest()
    artifact_lines.append(f"- `{rel}`: {len(data)} bytes, client-computed SHA-256 `{sha}`")

summary_text = "\n".join([
    f"# ORRÆNIX Loom Campaign Attempt (`{chosen_local_id}`)",
    "",
    "- **campaign:** `orraenix-loom-v01`",
    f"- **run:** `{chosen_local_id}`",
    f"- **attempt:** `{chosen_attempt}`",
    "- **status:** `succeeded` (mapped to `completed` in Library registration; isolated gates passed, soak-deferred gates held cleanly)",
    "- **authority:** `proposed`",
    "- **retention:** `metadata_only`",
    "- **review_kind:** `ai_only_exploratory` (no human adjudication)",
    "- **reviewers:** `antigravity-coding-agent`",
    "- **producer:** `website-agent` (`C:\\code land\\orraenix-loom-v01`, staged at `D:\\loom-v01-staging\\candidate`)",
    "- **recommendation:** `HOLD` on production cutover while active 24h Foundry soak (`PID 9888` / `54824` / `28040`) runs; live Foundry R2 GPU Jina path and unloaded `3x100` throughput benchmarks explicitly `DEFERRED`.",
    "",
    "## Summary",
    "Corrective verification pass (`a003`, preserving `a001` & `a002` immutable, using separate target `D:\\loom-v01-target-a003`, lab `D:\\loom-v01-lab-a003`, staging `D:\\loom-v01-staging-a003`): fixed cancellation ownership via per-execution `RunCancellation` (`owner_token`), distinct `CancelKey` (`Explicit`/`JsonRpcNum`/`JsonRpcStr`), duplicate ID rejection, bounded queue overload (`-32003`), and Win32 Job-bounded stalled native workers (`initialize` + `call_tool`); removed `chapter-nine` special case in favor of generic per-record/provider handle pins + pre-delivery ACL revalidation + complete serialized MCP reply byte budget; verified composed 42-tool (`38` direct + `4` Loom) staging, crash survival of direct tools, and junction rollback; verified authentic staged Gemini (`load_adapter` matching pin + OAuth scopes), real Hall `Runtime.dispatch` pending-head rejection, and 49-tool full Tunnel wrapper stack (`Workbench->Liber->Governed->Loom`); verified real `.outbox.sqlite` offline persistence, 2 competing concurrent `drain` processes, crash replay, and independent Library SHA-256 readback; recorded OS canary boundary evidence including explicit bare-Node loopback TCP AppContainer gap; qualified 4-task benchmark harness via `--self-test` (`3x100` & live Foundry R2 remain DEFERRED during 24h soak).",
    "",
    "## Artifacts (client-computed SHA-256)",
    *artifact_lines,
])
assert len(summary_text.encode("utf-8")) <= 16384

# Step 3: Write shared Notebook metadata record
op_pub = f"loom-v01-nb-{chosen_attempt}-01"
pub_resp = call_wb([(
    "orraenix_document_publish",
    {
        "domain": "notebook",
        "local_id": chosen_local_id,
        "title": f"ORRÆNIX Loom Campaign · {chosen_attempt}",
        "operation_id": op_pub,
        "text": summary_text,
        "shared": True,
    },
)])[0]
assert pub_resp.get("result", {}).get("isError") is False, f"publish failed: {pub_resp}"

# Step 4: Read back exact payload_length & verify SHA-256 == payload_digest
cur_resp = call_wb([("orraenix_record_current", {"domain": "notebook", "local_id": chosen_local_id})])[0]
cur_meta = json.loads(cur_resp["result"]["content"][0]["text"])
rev_id = cur_meta["current_revision_id"]
plen = cur_meta["payload_length"]
pdigest = cur_meta["payload_digest"]
assert plen <= 16384

read_resp = call_wb([(
    "orraenix_source_read",
    {
        "domain": "notebook",
        "reference": {"key": {"domain_id": "notebook", "local_id": chosen_local_id}, "revision_id": rev_id},
        "offset": 0,
        "length": plen,
    },
)])[0]
read_obj = json.loads(read_resp["result"]["content"][0]["text"])
read_text = read_obj["data"]
read_sha = hashlib.sha256(read_text.encode("utf-8")).hexdigest()
assert read_text == summary_text, "readback text mismatch"
assert read_sha == pdigest, f"digest mismatch: {read_sha} != {pdigest}"

# Step 5: Register terminal attempt via orraenix_library_register
op_reg = f"loom-v01-reg-{chosen_attempt}-01"
reg_args = {
    "operation_id": op_reg,
    "campaign": "orraenix-loom-v01",
    "attempt": chosen_attempt,
    "status": "completed",
    "sources": [{"local_id": chosen_local_id, "revision_id": rev_id}],
}
assert len(json.dumps(reg_args).encode("utf-8")) < 4096
reg_resp = call_wb([("orraenix_library_register", reg_args)])[0]

reg_result = reg_resp.get("result", {})
reg_text = reg_result.get("content", [{}])[0].get("text", "")
reg_parsed = json.loads(reg_text) if reg_text.startswith("{") else {"raw": reg_text}

# Step 6: Verify Library records if verified:true
verified_records = []
if reg_parsed.get("verified") is True:
    for rec in reg_parsed.get("records", []):
        lid_lib = rec.get("local_id") or rec.get("key", {}).get("local_id")
        if lid_lib:
            lib_cur = call_wb([("orraenix_record_current", {"domain": "library", "local_id": lid_lib})])[0]
            verified_records.append(json.loads(lib_cur["result"]["content"][0]["text"]))

out_receipt = {
    "notebook_local_id": chosen_local_id,
    "notebook_revision_id": rev_id,
    "notebook_payload_digest": pdigest,
    "notebook_payload_length": plen,
    "readback_sha256_verified": True,
    "library_register_operation_id": op_reg,
    "library_register_isError": reg_result.get("isError", "error" in reg_resp),
    "library_register_response": reg_parsed if "raw" not in reg_parsed else reg_resp,
    "verified_library_records": verified_records,
}
with open(os.path.join(EV07_DIR if 'EV07_DIR' in globals() else os.path.join(ROOT, "evidence", "07", chosen_attempt), "library-registration-receipt.json"), "w", encoding="utf-8") as f:
    os.makedirs(os.path.dirname(f.name), exist_ok=True)
    json.dump(out_receipt, f, indent=2, sort_keys=True)

print("AGENTS.md registration receipt written:", json.dumps(out_receipt, indent=2))
