#!/usr/bin/env python3
"""Package JEV 5,598 DEV CTG edges, BBT v0.1 provenance, LFM3-00 edges manifest,
and Owner Admin Kammi V3 registration script.
"""
from __future__ import annotations

import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path

JEV_D2_EDGES = Path(r"D:\kammi-preservation\jev-l1-stage-b-v03\lane-2b-1-phase-d2-results-v01\ctg-dev-edges-v01.jsonl")
JEV_D3_EDGES = Path(r"D:\kammi-preservation\jev-l1-stage-b-v03\lane-2b-1-phase-d3-results-v01\ctg-dev-edges-d3-v01.jsonl")
BBT_REG_JSON = Path(r"C:\code land\clean-rust\docs\blackbox-theory-canonical-registry-v01.json")
BBT_REG_MD = Path(r"C:\code land\clean-rust\docs\blackbox-theory-canonical-registry-v01.md")

OUT_DIR = Path(r"D:\kammi-preservation\forge-lfm3-00-refinement-v01")
JEV_5598_OUT = OUT_DIR / "ctg-jev-5598-canonical-v01.jsonl"
JEV_5598_MANIFEST = OUT_DIR / "ctg-jev-5598-manifest-v01.json"
BBT_PROV_OUT = OUT_DIR / "bbt-v01-provenance-registration-v01.json"
LFM3_RESULTS = OUT_DIR / "forge-lfm3-00-results-v01.json"
LFM3_EDGES = OUT_DIR / "ctg-lfm3-00-edges-v01.jsonl"
LFM3_EDIT_PT = OUT_DIR / "frozen-intervention-surface1-v01.pt"
MASTER_MANIFEST = OUT_DIR / "forge-lfm3-00-manifest-v01.json"
V3_PS1 = OUT_DIR / "Register-ForgeLfm300AndCtg-v01.ps1"


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def package_jev_5598() -> dict:
    d2_lines = JEV_D2_EDGES.read_text(encoding="utf-8").splitlines()
    d3_lines = JEV_D3_EDGES.read_text(encoding="utf-8").splitlines()
    assert len(d2_lines) == 2696, f"Expected 2696 D2 edges, got {len(d2_lines)}"
    assert len(d3_lines) == 2902, f"Expected 2902 D3 edges, got {len(d3_lines)}"

    exp_d2 = {}
    exp_d3 = {}
    with JEV_5598_OUT.open("w", encoding="utf-8", newline="\n") as out:
        for ln in d2_lines:
            obj = json.loads(ln)
            st = str(obj.get("partition", "unknown"))
            exp_d2[st] = exp_d2.get(st, 0) + 1
            assert obj["dependency_boundary"]["held_out_checkpoints_opened_or_bound"] is False
            assert obj["dependency_boundary"]["r3_evaluation_panel_opened"] is False
            out.write(ln + "\n")
        for ln in d3_lines:
            obj = json.loads(ln)
            st = str(obj.get("partition", "unknown"))
            exp_d3[st] = exp_d3.get(st, 0) + 1
            assert obj["dependency_boundary"]["held_out_checkpoints_opened_or_bound"] is False
            assert obj["dependency_boundary"]["r3_evaluation_panel_opened"] is False
            out.write(ln + "\n")

    total_lines = JEV_5598_OUT.read_text(encoding="utf-8").splitlines()
    assert len(total_lines) == 5598, f"Expected 5598 combined edges, got {len(total_lines)}"

    manifest = {
        "schema": "forge.ctg.jev_dev_5598_manifest.v1",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "total_edges": 5598,
        "held_out_128_opened_or_bound": False,
        "r3_evaluation_panel_opened": False,
        "sources": {
            "phase_d2": {
                "path": str(JEV_D2_EDGES),
                "count": len(d2_lines),
                "sha256": sha256_file(JEV_D2_EDGES),
                "partitions": exp_d2,
            },
            "phase_d3": {
                "path": str(JEV_D3_EDGES),
                "count": len(d3_lines),
                "sha256": sha256_file(JEV_D3_EDGES),
                "partitions": exp_d3,
            },
        },
        "canonical_combined": {
            "path": str(JEV_5598_OUT),
            "count": 5598,
            "sha256": sha256_file(JEV_5598_OUT),
            "bytes": JEV_5598_OUT.stat().st_size,
        },
    }
    JEV_5598_MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return manifest


def package_bbt_provenance() -> dict:
    bbt_doc = json.loads(BBT_REG_JSON.read_text(encoding="utf-8"))
    rec = {
        "schema": "forge.bbt.v01_provenance_registration.v1",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "registry_id": bbt_doc["registry_id"],
        "archive_status": bbt_doc["status"],
        "registry_json_path": str(BBT_REG_JSON),
        "registry_json_sha256": sha256_file(BBT_REG_JSON),
        "registry_md_path": str(BBT_REG_MD),
        "registry_md_sha256": sha256_file(BBT_REG_MD),
        "bound_g9_registry_path": bbt_doc["source_audit"]["bound_g9_registry_path"],
        "bound_g9_registry_sha256": bbt_doc["source_audit"]["bound_g9_registry_sha256"],
        "bound_g9_closeout_manifest_sha256": bbt_doc["source_audit"]["bound_g9_closeout_manifest_sha256"],
        "committed_propositions": [p["proposition_id"] for p in bbt_doc["bbt_g9_01_to_05"]],
        "partial_chat_labels": [
            {"id": p["proposition_id"], "status": p["status"], "observed_label": p["observed_label"]}
            for p in bbt_doc["bbt_core_1_to_9"]
            if p["observed_label"] is not None
        ],
        "missing_author_population": [
            p["proposition_id"] for p in bbt_doc["bbt_core_1_to_9"] if p["observed_label"] is None
        ],
    }
    BBT_PROV_OUT.write_text(json.dumps(rec, indent=2) + "\n", encoding="utf-8")
    return rec


def validate_lfm3_outputs() -> dict:
    res = json.loads(LFM3_RESULTS.read_text(encoding="utf-8"))
    edge_lines = LFM3_EDGES.read_text(encoding="utf-8").splitlines()
    assert len(edge_lines) > 0
    for ln in edge_lines:
        e = json.loads(ln)
        assert e["exposure_status"] == "dev_lfm3_00_sanity"
        assert e["dependency_boundary"]["zero_neon_contact"] is True
        assert e["dependency_boundary"]["retired_ff_lfm3_terminal_opened"] is False
        assert e["dependency_boundary"]["jev_128_sealed_opened"] is False
        assert e["dependency_boundary"]["r3_eval_panel_opened"] is False
        assert float(e["resource_expenditure"]["peak_rss_mib"]) > 10.0

    assert float(res["memory_telemetry"]["end"]["peak_rss_mib"]) > 10.0
    return {
        "results_sha256": sha256_file(LFM3_RESULTS),
        "edges_sha256": sha256_file(LFM3_EDGES),
        "edges_count": len(edge_lines),
        "standalone_edit_sha256": sha256_file(LFM3_EDIT_PT),
        "outcome": res["scientist1_outcome_classification"],
    }


def emit_admin_v3_script(jev_m: dict, bbt_r: dict, lfm3_v: dict) -> None:
    ps1 = f'''#Requires -Version 5.1
#Requires -RunAsAdministrator
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or -not [Environment]::Is64BitProcess) {{
    throw 'Run Register-ForgeLfm300AndCtg-v01.ps1 from 64-bit Administrator Windows PowerShell 5.1.'
}}

$V3Endpoint = 'http://127.0.0.1:4193/mcp'
$V3Health = 'http://127.0.0.1:4193/health'
$V3TokenFile = 'C:\\ProgramData\\KammiV3\\server\\tokens.json'
$ReceiptPath = 'D:\\kammi-preservation\\forge-lfm3-00-refinement-v01\\v3-registration-receipt-v01.json'

function Invoke-V3McpRaw {{
    param([string]$Token, [int]$Id, [string]$Method, $Params)
    $payload = ([ordered]@{{ jsonrpc = '2.0'; id = $Id; method = $Method; params = $Params }} | ConvertTo-Json -Depth 16 -Compress)
    $resp = Invoke-WebRequest -UseBasicParsing -Uri $V3Endpoint -Method Post -ContentType 'application/json' `
        -Headers @{{ Accept = 'application/json, text/event-stream'; Authorization = "Bearer $Token" }} -Body $payload -TimeoutSec 20
    $json = [string]$resp.Content | ConvertFrom-Json -ErrorAction Stop
    if ($null -ne $json.PSObject.Properties['error'] -and $null -ne $json.error) {{
        throw "MCP error $($json.error.code): $($json.error.message)"
    }}
    if ($null -ne $json.result -and $null -ne $json.result.PSObject.Properties['isError'] -and $json.result.isError) {{
        throw "MCP tool error: $($resp.Content)"
    }}
    return $json.result
}}

$health = Invoke-RestMethod -Uri $V3Health -TimeoutSec 5
if ($health.status -cne 'ok') {{ throw 'Kammi V3 daemon on 127.0.0.1:4193 is not healthy.' }}
$tokens = Get-Content -Raw -LiteralPath $V3TokenFile | ConvertFrom-Json
$custodyToken = [string]$tokens.custody_token
$rpcId = 1

$null = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'initialize' -Params @{{
    protocolVersion = '2025-03-26'; capabilities = @{{}}; clientInfo = @{{ name = 'forge-lfm3-00-ctg-register'; version = '1.0' }}
}}

$nJev = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{{
    name = 'graph_upsert_node'
    arguments = @{{
        namespace = 'ctg'; id = 'jev-dev-5598-ledger-v01'; kind = 'ctg_edge_ledger'
        title = 'JEV Phase D2+D3 DEV Canonical CTG Ledger (5,598 Edges)'
        summary = 'Combined 2,696 Phase D2 + 2,902 Phase D3 DEV-only transformation edges with held_out_128=false and r3_panel=false.'
        tags = @('ctg', 'jev-2b-1', 'phase-d2', 'phase-d3', 'dev-only', '5598-edges')
        evidence_sha256 = '{jev_m["canonical_combined"]["sha256"]}'
        source_uri = 'D:\\kammi-preservation\\forge-lfm3-00-refinement-v01\\ctg-jev-5598-canonical-v01.jsonl'
        metadata = @{{
            d2_count = 2696; d3_count = 2902; total_edges = 5598
            d2_sha256 = '{jev_m["sources"]["phase_d2"]["sha256"]}'
            d3_sha256 = '{jev_m["sources"]["phase_d3"]["sha256"]}'
            held_out_128_opened = $false; r3_panel_opened = $false
        }}
    }}
}}

$nBbt = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{{
    name = 'graph_upsert_node'
    arguments = @{{
        namespace = 'theory'; id = 'bbt-v01-canonical-provenance'; kind = 'theory_registry'
        title = 'Blackbox Theory (BBT v0.1) Recovered Archive Provenance'
        summary = 'Archive status: {bbt_r["archive_status"]}; BBT-G9-01..05 committed, BBT-1/BBT-8 partial chat labels, BBT-2..7/9 author-population required.'
        tags = @('bbt', 'v0.1', 'provenance', 'bbt-g9')
        evidence_sha256 = '{bbt_r["registry_json_sha256"]}'
        source_uri = 'C:\\code land\\clean-rust\\docs\\blackbox-theory-canonical-registry-v01.json'
        metadata = @{{
            registry_md_sha256 = '{bbt_r["registry_md_sha256"]}'
            bound_g9_registry_sha256 = '{bbt_r["bound_g9_registry_sha256"]}'
        }}
    }}
}}

$nLfm = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{{
    name = 'graph_upsert_node'
    arguments = @{{
        namespace = 'experiment'; id = 'forge-lfm3-00-refinement-v01'; kind = 'refinement_flight'
        title = 'FORGE-LFM3-00 Refinement Flight (Neon S02-D3a DEV-Only Sanity Check)'
        summary = 'Dual-scientist LFM3-1.7B-Base geometry + bounded low-rank shared edit + 12-recipient inheritance; outcome={lfm3_v["outcome"]}.'
        tags = @('forge-lfm3-00', 'dev_lfm3_00_sanity', 'lfm3-1.7b-base', 'ctg')
        evidence_sha256 = '{lfm3_v["results_sha256"]}'
        source_uri = 'D:\\kammi-preservation\\forge-lfm3-00-refinement-v01\\forge-lfm3-00-results-v01.json'
        metadata = @{{
            exposure_status = 'dev_lfm3_00_sanity'
            edges_count = {lfm3_v["edges_count"]}
            edges_sha256 = '{lfm3_v["edges_sha256"]}'
            standalone_edit_sha256 = '{lfm3_v["standalone_edit_sha256"]}'
            outcome = '{lfm3_v["outcome"]}'
        }}
    }}
}}

$receipt = [ordered]@{{
    schema = 'forge.lfm3_00.v3_registration_receipt.v1'
    status = 'FORGE_LFM3_00_JEV5598_BBT01_REGISTERED_IN_KAMMI_V3'
    observed_utc = [DateTime]::UtcNow.ToString('o')
    nodes = @([string]$nJev.structuredContent.key, [string]$nBbt.structuredContent.key, [string]$nLfm.structuredContent.key)
}}
[IO.File]::WriteAllText($ReceiptPath, ($receipt | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
Write-Output ('REGISTERED_OK receipt=' + $ReceiptPath)
'''
    V3_PS1.write_text(ps1, encoding="utf-8")


def main() -> int:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    jev_m = package_jev_5598()
    bbt_r = package_bbt_provenance()
    lfm3_v = validate_lfm3_outputs()
    emit_admin_v3_script(jev_m, bbt_r, lfm3_v)

    master = {
        "schema": "forge.lfm3_00.master_manifest.v1",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "jev_5598": jev_m["canonical_combined"],
        "bbt_provenance": {"path": str(BBT_PROV_OUT), "sha256": sha256_file(BBT_PROV_OUT)},
        "lfm3_outputs": lfm3_v,
        "admin_v3_registration_script": {"path": str(V3_PS1), "sha256": sha256_file(V3_PS1)},
    }
    MASTER_MANIFEST.write_text(json.dumps(master, indent=2) + "\n", encoding="utf-8")
    print(f"[PKG] Packaged JEV 5598 ({jev_m['canonical_combined']['sha256'][:16]}...), BBT v0.1, LFM3-00 ({lfm3_v['edges_count']} edges), and {V3_PS1.name}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
