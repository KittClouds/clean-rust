"""Register DV VII (DV-00A.3b-C) run, artifacts, pain signals, lineage, and readback in Kammi V3."""

import hashlib
import json
import os
import subprocess
import urllib.request
from pathlib import Path

WS_ROOT = Path(r"C:\code land\clean-rust\experiments\discovery-virus-dv-00a-03b-composition-v01")
REG_DIR = WS_ROOT / "registrations"
REG_DIR.mkdir(parents=True, exist_ok=True)
KAMMI_EXE = Path(r"C:\Program Files\KammiV3\local-agent-v03\kammi.exe")
TOKEN_PATH = Path(os.environ["LOCALAPPDATA"]) / "KammiV3" / "worker.token"
MCP_URL = "http://127.0.0.1:4193/mcp"
PARENT_RUN_KEY = "research:run:discovery-virus-dv-00a-03b-admission-geometry:dv-00a-03b-r-v01:a001"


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
    gd = json.loads((WS_ROOT / "GATE-DISPOSITION.json").read_text(encoding="utf-8"))
    fg = json.loads((WS_ROOT / "FROZEN-GENERATION-MANIFEST.json").read_text(encoding="utf-8"))
    manifest_path = REG_DIR / "dv-00a-03b-c-v01-r01-manifest.json"
    manifest = {
        "campaign": "discovery-virus-dv-00a-03b-composition-v01",
        "run_slug": "dv-00a-03b-c-v01-r01",
        "title": "DV VII (DV-00A.3b-C) · The Composition of Competence (RF0+RF3 Adm + RF0+RF1 Typ + U4 + BC1)",
        "summary": (
            "DV VII bounded composition of P6 + (RF0+RF3 admission) + (RF0+RF1 conditional typing) + U4 ontology + BC1 unary boundary. "
            "Qualification: HOLD, Authority: proposed. "
            "C0 reconciled all 7 DV VI discrepancies without retroactive gate edits. "
            "C1/C2 verified head-specific ABI (U_base=15,343, +RF3=10,465, +RF1=9,315, 0 overlap) and orthogonal matched composition (19,123 identical typed positives). "
            "C3 resolved small (10,822) vs full (216,018) x uniform vs GE6 (NG11 best: AP=0.4343, eF1=0.4596). "
            "C4 audited exact nested occurrence identities (BC1 209/794 vs BC0_MR 207/794). "
            "C5 separated U4(RF0+RF1) from non-credit ambiguity deferral. "
            "On untouched non-WM DV7_NATURAL_FRESH (1,284 docs), C11_BC1 reached eF1=0.4641 jF1=0.2662 NovR=44.44% "
            "(vs C00 0.4262/0.2424; REGRESSION_FRESH_R_1500 0.4581/0.2723 beating DV VI AT21 and RF5 simultaneously); "
            "DV7_FINAL reached P=0.5046 eF1=0.4692 CondType=62.32% jF1=0.2355. "
            "Single-threaded CPU-only Flat-Deferred cut Shortrun p50 69.14->60.72 ms (p95 71.89 ms <= 100 ms) with 0.0 parity diff; "
            "gates 10/13 PASS (DV7-G9/G10/G11 HOLD on 0.80/0.60, 0.9605 retention 0.7403, p50<=50ms); 30/30 NC pass."
        ),
        "status": "succeeded",
        "config_sha256": {
            "frozen_capsule_dv7cap": fg["capsule_sha256"],
            "frozen_generation_manifest": sha256_file(WS_ROOT / "FROZEN-GENERATION-MANIFEST.json"),
            "gate_disposition": sha256_file(WS_ROOT / "GATE-DISPOSITION.json"),
            "parent_reconciliation": sha256_file(WS_ROOT / "PARENT-EVIDENCE-RECONCILIATION.json"),
        },
        "source_sha256": {
            "dv00a3bc_run_rs": sha256_file(WS_ROOT / "src" / "bin" / "dv00a3bc_run.rs"),
            "head_abi_rs": sha256_file(WS_ROOT / "src" / "head_abi.rs"),
            "stage_c0_c5_rs": sha256_file(WS_ROOT / "src" / "stage_c0_c5.rs"),
            "stage_c6_c8_rs": sha256_file(WS_ROOT / "src" / "stage_c6_c8.rs"),
        },
        "provenance": {
            "produced_by": {"label": "Antigravity", "basis": "manifest_declared"},
            "retention": "metadata_only",
        },
        "review": {"kind": "ai_only", "reviewers": ["Antigravity"]},
        "tags": [
            "discovery-virus",
            "dv-vii",
            "dv-00a-03b-c",
            "composition-of-competence",
            "rf3-rf1-u4-bc1",
            "qualification-hold",
            "proposed",
        ],
        "artifacts": [
            {"path": "../SCIENTIST-HANDOFF.md", "artifact_class": "summary", "media_type": "text/markdown", "label": "DV VII Scientist Handoff"},
            {"path": "../DVVII-EXECUTION-CONTRACT.md", "artifact_class": "design", "media_type": "text/markdown", "label": "Frozen execution contract & resource bounds"},
            {"path": "../PARENT-EVIDENCE-RECONCILIATION.json", "artifact_class": "receipt", "media_type": "application/json", "label": "C0 append-only parent DV VI reconciliation"},
            {"path": "../HEAD-SPECIFIC-FEATURE-ABI.md", "artifact_class": "design", "media_type": "text/markdown", "label": "C1 Head-specific feature ABI specification"},
            {"path": "../COMPOSITION-FACTORIAL-ATLAS.md", "artifact_class": "summary", "media_type": "text/markdown", "label": "C2 matched 2x2 admission x typing factorial"},
            {"path": "../NEGATIVE-GEOMETRY-ATLAS.md", "artifact_class": "summary", "media_type": "text/markdown", "label": "C3 negative volume x weighting isolation"},
            {"path": "../BOUNDARY-PRESERVATION-RECEIPT.json", "artifact_class": "receipt", "media_type": "application/json", "label": "C4 occurrence-identity boundary preservation receipt"},
            {"path": "../ONTOLOGY-AND-DEFERRAL-ATLAS.md", "artifact_class": "summary", "media_type": "text/markdown", "label": "C5 U4 ontology support x ambiguity deferral"},
            {"path": "../RECOGNITION-FRONTIER.md", "artifact_class": "summary", "media_type": "text/markdown", "label": "C7 natural fresh, regression, retention & latency frontier"},
            {"path": "../FROZEN-GENERATION-MANIFEST.json", "artifact_class": "receipt", "media_type": "application/json", "label": "C6 prospective generation freeze manifest"},
            {"path": "../STATE-EXPENDITURE-LEDGER.json", "artifact_class": "receipt", "media_type": "application/json", "label": "C7 11-component physical state expenditure ledger"},
            {"path": "../NEGATIVE-CONTROL-RECEIPT.json", "artifact_class": "receipt", "media_type": "application/json", "label": "C8 structured 30/30 negative controls receipt"},
            {"path": "../INDEPENDENT-VERIFICATION-RECEIPT.json", "artifact_class": "receipt", "media_type": "application/json", "label": "C8 independent parity & deterministic replay receipt"},
            {"path": "../GATE-DISPOSITION.json", "artifact_class": "receipt", "media_type": "application/json", "label": "C8 gate disposition (10/13 PASS, HOLD)"},
            {"path": "../artifacts/receipts/STAGE-C2-COMPOSITION.json", "artifact_class": "artifact", "media_type": "application/json", "label": "Stage C2 raw factorial receipt"},
            {"path": "../artifacts/receipts/STAGE-C3-NEGATIVE-GEOMETRY.json", "artifact_class": "artifact", "media_type": "application/json", "label": "Stage C3 raw negative geometry receipt"},
            {"path": "../artifacts/receipts/STAGE-C5-ONTOLOGY-DEFERRAL.json", "artifact_class": "artifact", "media_type": "application/json", "label": "Stage C5 raw U4/deferral 4-regime receipt"},
            {"path": "../artifacts/receipts/STAGE-C7-FRONTIER.json", "artifact_class": "artifact", "media_type": "application/json", "label": "Stage C7 raw natural/regression/bootstrap receipt"},
            {"path": "../artifacts/receipts/STAGE-C7-BENCHMARKS.json", "artifact_class": "artifact", "media_type": "application/json", "label": "Stage C7 3x5x30 CPU-only latency benchmark receipt"},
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
        "target_key": PARENT_RUN_KEY,
        "kind": "derived_from",
        "rationale": "DV VII bounded composition generation derived from DV-00A.3b-R admission geometry & orthogonal lane findings.",
    }, rid)
    rid += 1

    # Record honest pain signals for the 3 failed gates (`DV7-G9`, `DV7-G10`, `DV7-G11`)
    pains = [
        (
            "dv7-g9-recognition-frontier-below-080-060",
            "DV VII linear composition ceiling remains below simultaneous P>=0.80 & NovelR>=0.60",
            "Composing RF0+RF3 admission with RF0+RF1 typing, U4, and BC1 lifts DV7_NATURAL_FRESH eF1 to 0.4641 (0.4692 with U4+Def) and jF1 to 0.2662, yet simultaneous P>=0.80 & NovR>=0.60 fails (Final P=0.5046, NovR=0.4336; max NovR at P>=0.80 = 0.0030). Richer contextual/structural disambiguation and lowercase proposer coverage remain limiting.",
            ["dv-vii", "dv7-g9", "recognition-frontier", "hold"],
        ),
        (
            "dv7-g10-dev-original-retention-below-09605",
            "Mixed DEV_S32 replay fails DEV_ORIGINAL retention floor (0.7403 < 0.9605)",
            "Mixed DEV_S32 natural+synthetic replay achieves DEV_ORIGINAL eF1=0.7403 (pure natural=0.5547), confirming linear global retraining still falls -0.2202 short of the 0.9605 retention floor pending Memory of Recognition.",
            ["dv-vii", "dv7-g10", "retention", "memory-of-recognition"],
        ),
        (
            "dv7-g11-shortrun-p50-6072ms-p6-proposer-floor",
            "Single-threaded Shortrun p50=60.72 ms remains above 50 ms despite 2x scoring speedup",
            "Replacing HashMap with OpenHashU64ToU32 + deferred Wt/U4 eliminated 0.0-drift scoring overhead cleanly (NL_HIGH_DENSITY 64.87->36.72 ms, Shortrun p95=71.89 ms <= 100 ms), yet W1_shortrun p50 is 60.72 ms (>50 ms at 32.03% CPU) because P6 proposal + tokenization consume ~31 ms before scoring.",
            ["dv-vii", "dv7-g11", "latency", "p6-floor", "exact-kernel"],
        ),
    ]
    for pid, title, lesson, tags in pains:
        mcp_call(token, "graph_record_pain", {
            "id": pid,
            "title": title,
            "lesson": lesson,
            "tags": tags,
            "targets": [run_key],
        }, rid)
        rid += 1

    ver = mcp_call(token, "graph_verify_consistency", {}, rid)
    rid += 1
    chk = mcp_call(token, "graph_checkpoint", {}, rid)

    payload = {
        "contract": "dv00a3bc.registration-readback/v1",
        "run_key": run_key,
        "parent_run_key": PARENT_RUN_KEY,
        "register": reg_out,
        "receipt": rcpt_out,
        "verify_consistency": ver,
        "checkpoint": chk,
    }
    txt = json.dumps(payload, indent=2) + "\n"
    (WS_ROOT / "REGISTRATION-READBACK.json").write_text(txt, encoding="utf-8")
    (REG_DIR / "DV7-V3-READBACK.json").write_text(txt, encoding="utf-8")
    print("Registered DV VII run_key:", run_key)
    print("Consistent:", ver.get("consistent"))


if __name__ == "__main__":
    main()
