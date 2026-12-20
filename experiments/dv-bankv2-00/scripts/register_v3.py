"""Register DV-BANKV2-00 via local-agent-v03 kammi.exe and record pain signals in Live Kammi V3."""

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
    REG_DIR.mkdir(parents=True, exist_ok=True)
    manifest_path = REG_DIR / "dv-bankv2-00-manifest.json"
    manifest = {
        "campaign": "dv-bankv2-00",
        "run_slug": "dv-bankv2-00-v01",
        "title": "DV-BANKV2-00 · Discovery Virus Research Bank V2 (7-Lane Discourse & Relational Bank)",
        "summary": (
            "Constructed DV-BANKV2-00 on Drive D (150.73 MiB / 512 MiB ceiling, 155,595 B on Drive C) using a unified 5-responsibility schema "
            "(Recognition, Coreference, Relations, Discourse, Provenance) and 7 logical zero-duplication source-admission lanes (LA2-T, LA2-I, LA2-J, "
            "LA2-R, LA2-H, LA2-X, LA2-QX). Screened against 175,791 LA-00 documents: normalized 2,277 documents (2,276 active + 1 DA-REG-EXCLUDED), "
            "304,859 UTF-8 observations (0 errors), and 458,853 relationships (0 broken endpoints) across Re-DocRED (902), Re2-DocRED (7,056 LLM triples "
            "isolated in LA2-X), CRAFT v5 (67), FantasyCoref GFT_split1 (191 stories; 87,358 OWV edges tagged with causal_lexical_support), SciER (90 "
            "papers in LA2-X pending underlying paper clearance), UNER_English-EWT (700 docs; 0 English CorefUD 1.4 intersection verified), and GUM+LitBank "
            "DA-REG (326 docs in LA2-H). FRAME curated (Zenodo 21981061) is PENDING_MANUAL_DROP due to Zenodo Cloudflare fetch timeout; pure-stdlib "
            "UIMA XMI + UTF-16->UTF-8 surrogate-pair ingestor self-test PASS. Quarantined NovelCR, FLAN2021, generated NERs, DWIE, and uCDCR/MCECR "
            "without bulk download. All 9/9 negative controls PASS. Qualification: HOLD."
        ),
        "status": "succeeded",
        "config_sha256": {
            "dv_bankv2_schema": sha256_file(WS_ROOT / "schemas" / "DV-BANKV2-SCHEMA.json"),
            "source_roster_and_lanes": sha256_file(WS_ROOT / "registries" / "SOURCE-ROSTER-AND-LANES.json"),
        },
        "source_sha256": {
            "stage_01_acquire_py": sha256_file(WS_ROOT / "scripts" / "stage_01_acquire.py"),
            "frame_xmi_ingestor_py": sha256_file(WS_ROOT / "scripts" / "frame_xmi_ingestor.py"),
            "stage_02_normalize_and_firewall_py": sha256_file(WS_ROOT / "scripts" / "stage_02_normalize_and_firewall.py"),
            "stage_03_materialize_lanes_py": sha256_file(WS_ROOT / "scripts" / "stage_03_materialize_lanes.py"),
            "stage_04_verify_gates_py": sha256_file(WS_ROOT / "scripts" / "stage_04_verify_gates.py"),
        },
        "provenance": {
            "produced_by": {"label": "Antigravity", "basis": "manifest_declared"},
            "retention": "metadata_only",
        },
        "review": {"kind": "ai_only", "reviewers": ["Antigravity"]},
        "tags": ["discovery-virus", "dv-bankv2-00", "linguistic-atlas", "la-02", "discourse", "seven-lanes", "proposed"],
        "artifacts": [
            {"path": "../HANDOFF.md", "artifact_class": "summary", "media_type": "text/markdown", "label": "DV-BANKV2-00 Handoff Report"},
            {"path": "../README.md", "artifact_class": "summary", "media_type": "text/markdown", "label": "DV-BANKV2-00 Architecture & Contract"},
            {"path": "../schemas/DV-BANKV2-SCHEMA.json", "artifact_class": "summary", "media_type": "application/json", "label": "Unified 5-responsibility Parquet schema"},
            {"path": "../registries/SOURCE-ROSTER-AND-LANES.json", "artifact_class": "summary", "media_type": "application/json", "label": "Priority roster, 7-lane assignments, and quarantine registry"},
            {"path": "../receipts/NEGATIVE-CONTROL-RECEIPT.json", "artifact_class": "receipt", "media_type": "application/json", "label": "9/9 Fail-closed negative controls PASS receipt"},
            {"path": "../receipts/NORMALIZATION-AND-FIREWALL-SUMMARY.json", "artifact_class": "receipt", "media_type": "application/json", "label": "Cross-Atlas firewall, root closure & partition summary"},
            {"path": "../receipts/LANE-MATERIALIZATION-SUMMARY.json", "artifact_class": "receipt", "media_type": "application/json", "label": "Seven logical lane materialization summary"},
            {"path": "../receipts/UNER-COREFUD-INTERSECTION-AUDIT.json", "artifact_class": "receipt", "media_type": "application/json", "label": "UNER vs CorefUD 1.4 English intersection audit"},
            {"path": "../receipts/RAW-DOWNLOAD-MANIFEST.json", "artifact_class": "receipt", "media_type": "application/json", "label": "Pinned non-test source acquisition SHA-256 manifest"},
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
    mcp_call(token, "graph_record_pain", {
        "id": "dv-bankv2-00:zenodo-frame-fetch-timeout",
        "title": "Zenodo FRAME 21981061 automated CLI/HTTP fetch timed out behind Cloudflare",
        "lesson": "Automated urllib/curl calls to zenodo.org/records/21981061 timed out behind Cloudflare; keep manual_drop ingestor ready with UTF-16->UTF-8 surrogate verification and report FRAME as PENDING_MANUAL_DROP rather than bypassing anti-bot gates.",
        "tags": ["dv-bankv2-00", "frame", "zenodo", "environment-blocker"],
        "targets": [run_key],
    }, rid)
    rid += 1
    mcp_call(token, "graph_record_pain", {
        "id": "dv-bankv2-00:pyarrow-from-pylist-optional-keys",
        "title": "pyarrow.Table.from_pylist drops optional keys absent from row 0",
        "lesson": "pa.Table.from_pylist(rows) without a unified column list silently drops optional per-source fields (e.g. causal_lexical_support on FantasyCoref) if absent from row 0. Always normalize the union of keys across all rows before Parquet serialization and verify non-null counts in negative controls.",
        "tags": ["dv-bankv2-00", "pyarrow", "parquet", "data-integrity"],
        "targets": [run_key],
    }, rid)
    rid += 1
    ver = mcp_call(token, "graph_verify_consistency", {}, rid)
    rid += 1
    chk = mcp_call(token, "graph_checkpoint", {}, rid)

    (REG_DIR / "REGISTRATION-READBACK.json").write_text(
        json.dumps({"register": reg_out, "receipt": rcpt_out, "verify_consistency": ver, "checkpoint": chk}, indent=2) + "\n",
        encoding="utf-8",
    )
    print("Registered run_key:", run_key)
    print("Consistent:", ver.get("consistent"))


if __name__ == "__main__":
    main()
