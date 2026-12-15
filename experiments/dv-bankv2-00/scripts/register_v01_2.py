"""Register append-only DV-BANKV2-00 V01.2 closure in Kammi V3."""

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
    manifest_path = REG_DIR / "dv-bankv2-00-v01-2-manifest.json"
    manifest = {
        "campaign": "dv-bankv2-00",
        "run_slug": "dv-bankv2-00-v01-2",
        "title": "DV-BANKV2-00 V01.2 · Cross-Bank Safe Overlay, CRAFT Concept Authority & DV VII/EK-01 Binding Lock",
        "summary": (
            "Append-only V01.2 closure over immutable DV-BANKV2-00 (V01 & V01.1 verified untouched). "
            "(1) Cross-bank partition reconciliation resolved via views/cross_bank_locked/ pinning 969 shared Re-DocRED+CRAFT and 327 DA-REG docs to LA-02 "
            "(quarantining 19 V2-fresh promoted CRAFT docs and 14 LA02-fresh docs; safe counts DA-ACQ=854, DA-CAL=307, DA-SELECT=273, DA-FRESH=426, DA-REG=326, 0 root overlaps). "
            "(2) CRAFT authority audit separated 110,923 obs into 15,485 grounded nominal concepts (SO=9442, CL=6043), 35,210 biomedical OOO concepts (PR=20168, CHEBI=7734, NCBITaxon=7308), and 60,228 coreference-only spans (0 DV K=4 named entities). "
            "(3) DV VII / DV-EK-01 generation binding frozen with bank SHA-256 anchors as BLOCKED_MISSING_PREREQUISITE_GENERATION (no silent waiver). "
            "(4) FRAME remains DEFERRED_NON_BLOCKING for immutable successor DV-BANKV2-01. Qualification: HOLD."
        ),
        "status": "succeeded",
        "config_sha256": {
            "cross_bank_partition_reconciliation": sha256_file(WS_ROOT / "receipts" / "CROSS-BANK-PARTITION-RECONCILIATION.json"),
            "craft_concept_authority_audit": sha256_file(WS_ROOT / "receipts" / "CRAFT-CONCEPT-AUTHORITY-AUDIT.json"),
            "dv_vii_ek01_generation_binding": sha256_file(WS_ROOT / "receipts" / "DV-VII-EK01-GENERATION-BINDING.json"),
        },
        "source_sha256": {
            "build_v01_2_crossbank_and_craft_py": sha256_file(WS_ROOT / "scripts" / "build_v01_2_crossbank_and_craft.py"),
        },
        "provenance": {
            "produced_by": {"label": "Antigravity", "basis": "manifest_declared"},
            "retention": "metadata_only",
        },
        "review": {"kind": "ai_only", "reviewers": ["Antigravity"]},
        "tags": ["discovery-virus", "dv-bankv2-00", "v01-2", "cross-bank", "craft-authority", "dv-vii-binding", "proposed"],
        "artifacts": [
            {"path": "../V01-2-CLOSURE-ADDENDUM.md", "artifact_class": "summary", "media_type": "text/markdown", "label": "DV-BANKV2-00 V01.2 Closure Addendum"},
            {"path": "../receipts/CROSS-BANK-PARTITION-RECONCILIATION.json", "artifact_class": "receipt", "media_type": "application/json", "label": "Cross-bank partition reconciliation & safe overlay summary"},
            {"path": "../receipts/CRAFT-CONCEPT-AUTHORITY-AUDIT.json", "artifact_class": "receipt", "media_type": "application/json", "label": "CRAFT nominal-concept vs biomedical-OOO vs coref authority audit"},
            {"path": "../receipts/DV-VII-EK01-GENERATION-BINDING.json", "artifact_class": "receipt", "media_type": "application/json", "label": "DV VII / DV-EK-01 generation binding contract (BLOCKED_MISSING_PREREQUISITE)"},
        ],
    }
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    reg_proc = subprocess.run([str(KAMMI_EXE), "library", "register", "--manifest", str(manifest_path)], capture_output=True, text=True, check=True)
    reg_out = json.loads(reg_proc.stdout)
    run_key = reg_out.get("run_key") or reg_out.get("canonical_key")

    rcpt_proc = subprocess.run([str(KAMMI_EXE), "library", "receipt", run_key], capture_output=True, text=True, check=True)
    rcpt_out = json.loads(rcpt_proc.stdout)

    token = TOKEN_PATH.read_text(encoding="utf-8").strip()
    rid = 1
    mcp_call(token, "graph_link", {
        "source_key": run_key,
        "target_key": "research:run:dv-bankv2-00:dv-bankv2-00-v01-1:a001",
        "kind": "derived_from",
        "rationale": "Append-only V01.2 cross-bank partition safe overlay, CRAFT concept-vs-NE authority, and DV VII/EK-01 binding contract.",
    }, rid)
    rid += 1
    ver = mcp_call(token, "graph_verify_consistency", {}, rid)
    rid += 1
    chk = mcp_call(token, "graph_checkpoint", {}, rid)

    (REG_DIR / "V01-2-REGISTRATION-READBACK.json").write_text(
        json.dumps({"register": reg_out, "receipt": rcpt_out, "verify_consistency": ver, "checkpoint": chk}, indent=2) + "\n",
        encoding="utf-8",
    )
    print("Registered V01.2 run_key:", run_key)
    print("Consistent:", ver.get("consistent"))


if __name__ == "__main__":
    main()
