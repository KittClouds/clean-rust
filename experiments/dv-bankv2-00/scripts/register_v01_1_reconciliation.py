"""Register append-only DV-BANKV2-00 V01.1 reconciliation & independent replay in Kammi V3."""

import hashlib
import json
import os
import subprocess
import urllib.request
from pathlib import Path

WS_ROOT = Path(r"C:\code land\clean-rust\experiments\dv-bankv2-00")
REG_DIR = WS_ROOT / "registrations"
KAMMI_EXE = Path(r"C:\Program Files\KammiV3\local-agent-v03\kammi.exe")
TOKEN_PATH = Path(os.environ["LOCALAPPDATA"]) / "KammiV3" / "worker.token"
MCP_URL = "http://127.0.0.1:4193/mcp"


def sha256_file(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def mcp_call(token: str, tool_name: str, arguments: dict, req_id: int) -> dict:
    payload = json.dumps({
        "jsonrpc": "2.0",
        "id": req_id,
        "method": "tools/call",
        "params": {"name": tool_name, "arguments": arguments},
    }).encode("utf-8")
    req = urllib.request.Request(
        MCP_URL,
        data=payload,
        headers={
            "Authorization": f"Bearer {token}",
            "Host": "127.0.0.1:4193",
            "Content-Type": "application/json",
            "Accept": "application/json, text/event-stream",
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=20) as resp:
        raw = resp.read().decode("utf-8")
        if raw.lstrip().startswith("data:"):
            for line in raw.splitlines():
                if line.startswith("data:"):
                    raw = line[len("data:"):].strip()
                    break
        parsed = json.loads(raw)
        if "error" in parsed:
            raise RuntimeError(f"MCP error on {tool_name}: {parsed['error']}")
        res = parsed["result"]
        if res.get("isError"):
            raise RuntimeError(f"MCP tool error on {tool_name}: {res}")
        txt = res["content"][0]["text"]
        try:
            return json.loads(txt)
        except Exception:
            return {"raw_text": txt}


def main() -> None:
    manifest_path = REG_DIR / "dv-bankv2-00-v01-1-manifest.json"
    manifest = {
        "campaign": "dv-bankv2-00",
        "run_slug": "dv-bankv2-00-v01-1",
        "title": "DV-BANKV2-00 V01.1 · Append-Only Reconciliation, Stratified Consumer Manifests & Independent Adversarial Replay",
        "summary": (
            "Append-only V01.1 hardening over immutable DV-BANKV2-00 (a001 untouched). Emitted responsibility-stratified consumer manifests "
            "(DA-FRESH 441 = 431 cleared operational [133 joint Re-DocRED, 256 typed-only UNER, 20 identity-only literary FantasyCoref, 22 biomedical OOO+identity CRAFT] "
            "+ 10 SciER restricted in LA2-X), physical SHA-256 integrity manifest across all 39 Drive D Parquet/view files, and independent adversarial replay (5/5 PASS): "
            "verified 0 cross-partition root/component leaks, 304,859 UTF-8 slices, 458,853 endpoints, 10/10 bit-identical operational & stratified SHA-256 digests under "
            "adversarial perturbation of 70,299 obs / 97,475 rels, and exact arithmetic reconciliation of all Section 9 seams (GUM_court_mental 314/809 delta, Re-DocRED 902 "
            "sym_diff=0, FantasyCoref 171+20=191 on disk, Re2-DocRED 22,116 pre-firewall vs 7,056 post-firewall). FRAME remains PENDING_MANUAL_DROP for immutable successor DV-BANKV2-01. Qualification: HOLD."
        ),
        "status": "succeeded",
        "config_sha256": {
            "consumer_responsibility_manifest": sha256_file(WS_ROOT / "receipts" / "CONSUMER-RESPONSIBILITY-MANIFEST.json"),
            "physical_bank_integrity_manifest": sha256_file(WS_ROOT / "receipts" / "PHYSICAL-BANK-INTEGRITY-MANIFEST.json"),
        },
        "source_sha256": {
            "build_v01_1_reconciliation_py": sha256_file(WS_ROOT / "scripts" / "build_v01_1_reconciliation.py"),
            "independent_adversarial_replay_py": sha256_file(WS_ROOT / "scripts" / "independent_adversarial_replay.py"),
        },
        "provenance": {
            "produced_by": {"label": "Antigravity", "basis": "manifest_declared"},
            "retention": "metadata_only",
        },
        "review": {"kind": "ai_only", "reviewers": ["Antigravity"]},
        "tags": ["discovery-virus", "dv-bankv2-00", "v01-1", "reconciliation", "adversarial-replay", "stratified-consumer", "proposed"],
        "artifacts": [
            {"path": "../RECONCILIATION-ADDENDUM.md", "artifact_class": "summary", "media_type": "text/markdown", "label": "DV-BANKV2-00 V01.1 Append-Only Reconciliation & Hardening Addendum"},
            {"path": "../receipts/CONSUMER-RESPONSIBILITY-MANIFEST.json", "artifact_class": "receipt", "media_type": "application/json", "label": "Responsibility-stratified consumer manifest (population vs admission)"},
            {"path": "../receipts/PHYSICAL-BANK-INTEGRITY-MANIFEST.json", "artifact_class": "receipt", "media_type": "application/json", "label": "Physical Drive D SHA-256 & byte-count integrity manifest (39 files)"},
            {"path": "../receipts/ADVERSARIAL-REPLAY-RECEIPT.json", "artifact_class": "receipt", "media_type": "application/json", "label": "Independent adversarial replay & perturbation-invariance receipt (5/5 PASS)"},
        ],
    }
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    reg_proc = subprocess.run(
        [str(KAMMI_EXE), "library", "register", "--manifest", str(manifest_path)],
        capture_output=True, text=True, check=True,
    )
    reg_out = json.loads(reg_proc.stdout)
    run_key = reg_out.get("run_key") or reg_out.get("canonical_key")

    rcpt_proc = subprocess.run(
        [str(KAMMI_EXE), "library", "receipt", run_key],
        capture_output=True, text=True, check=True,
    )
    rcpt_out = json.loads(rcpt_proc.stdout)

    token = TOKEN_PATH.read_text(encoding="utf-8").strip()
    rid = 1
    mcp_call(token, "graph_link", {
        "source_key": run_key,
        "target_key": "research:run:dv-bankv2-00:dv-bankv2-00-v01:a001",
        "kind": "derived_from",
        "rationale": "Append-only V01.1 reconciliation, responsibility stratification, physical hashes, and independent adversarial replay over immutable V01 bank.",
    }, rid)
    rid += 1
    ver = mcp_call(token, "graph_verify_consistency", {}, rid)
    rid += 1
    chk = mcp_call(token, "graph_checkpoint", {}, rid)

    (REG_DIR / "V01-1-REGISTRATION-READBACK.json").write_text(
        json.dumps({"register": reg_out, "receipt": rcpt_out, "verify_consistency": ver, "checkpoint": chk}, indent=2) + "\n",
        encoding="utf-8",
    )
    print("Registered V01.1 run_key:", run_key)
    print("Consistent:", ver.get("consistent"))


if __name__ == "__main__":
    main()
