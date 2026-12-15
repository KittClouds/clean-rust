"""Post-run Kammi V3 + Live Library ingestion & readback verification for CLAUDIA-GF Stage 2.

Strictly adheres to post-run-library-ingest.md:
- Reads worker.token & antigravity.token programmatically at runtime (NEVER prints/logs tokens).
- Writes strictly to namespace='research' with authority_status='proposed'.
- Links Stage 2 experiment -> deliverables with kind='produced' and -> Stage 1 with kind='derived_from'.
- Records empirical pain signals for baseline failure modes localized on gf_curriculum_v01.
- Verifies graph_verify_consistency, graph_checkpoint, live_library health, and readback via library_search/get_record/read_artifact/trace_lineage.
"""
from __future__ import annotations

import hashlib
import json
import os
import sys
import time
import urllib.request
from pathlib import Path

sys.dont_write_bytecode = True

GF_ROOT = Path(r"C:\code land\clean-rust\experiments\claudia-gf-v01")
RUNS_DIR = Path(r"D:\codex-runs\claudia-gf-v01\runs\baselines")
V3_URL = "http://127.0.0.1:4193/mcp"
LINK_HEALTH_URL = "http://127.0.0.1:4196/health"
LINK_LIB_URL = "http://127.0.0.1:4196/mcp/library/v1"


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for blk in iter(lambda: f.read(8 << 20), b""):
            h.update(blk)
    return h.hexdigest()


def mcp_call(url: str, token: str, tool_name: str, arguments: dict, host_header: str | None = None) -> dict:
    payload = json.dumps({
        "jsonrpc": "2.0",
        "id": 1,
        "method": "tools/call",
        "params": {"name": tool_name, "arguments": arguments},
    }).encode("utf-8")
    headers = {
        "Authorization": f"Bearer {token}",
        "Content-Type": "application/json",
        "Accept": "application/json, text/event-stream",
    }
    if host_header:
        headers["Host"] = host_header
    req = urllib.request.Request(url, data=payload, headers=headers, method="POST")
    with urllib.request.urlopen(req, timeout=15) as resp:
        raw = resp.read().decode("utf-8")
    data = json.loads(raw)
    if "error" in data:
        raise RuntimeError(f"MCP error in {tool_name}: {data['error']}")
    res = data.get("result", {})
    if res.get("isError"):
        raise RuntimeError(f"Tool error in {tool_name}: {res}")
    if "structuredContent" in res and res["structuredContent"] is not None:
        return res["structuredContent"]
    txt = res.get("content", [{}])[0].get("text", "{}")
    return json.loads(txt)


def main():
    local_app = Path(os.environ["LOCALAPPDATA"])
    worker_tok = (local_app / "KammiV3" / "worker.token").read_text(encoding="utf-8").strip()
    anti_tok = (local_app / "KammiLinkV01" / "secrets" / "antigravity.token").read_text(encoding="utf-8").strip()

    summary = json.loads((RUNS_DIR / "stage2_baselines_summary.json").read_text(encoding="utf-8"))
    orc = summary["runs"]["oracle_ref"]
    mlp = summary["runs"]["typed_mlp"]
    rul = summary["runs"]["ruler_baseline"]

    exp_id = "claudia-gf-v01-stage2-20261201"
    exp_key = f"research:{exp_id}"
    report_path = GF_ROOT / "STAGE2-BASELINE-REPORT.md"
    report_sha = sha256_file(report_path)

    # 1. Upsert Stage 2 experiment container
    mcp_call(
        V3_URL,
        worker_tok,
        "graph_upsert_node",
        {
            "id": exp_id,
            "namespace": "research",
            "kind": "experiment",
            "title": "CLAUDIA-GF Stage 2: Repaired Teaching Environment (B1-B4) & Reference Controls",
            "summary": (
                f"Built gf_abi.py, gf_oracle.py, gf_curriculum.py (gf_curriculum_v01: 9,728 roots across TRAIN/DEV_IN/DEV_EXTRAP_DEPTH/DEV_EXTRAP_SIZE), "
                f"passed 4/4 test_curriculum.py checks (0 oracle mismatches, 0 canonical collisions, 0 target leakage), "
                f"and evaluated OracleRef (1.0000 all slices), TypedMLP ({mlp['params']} params, DEV_IN fq={mlp['headline']['DEV_IN']['fq_acc']:.4f}), "
                f"and RulerBaseline ({rul['params']} params, DEV_IN fq={rul['headline']['DEV_IN']['fq_acc']:.4f})."
            ),
            "authority_status": "proposed",
            "evidence_sha256": report_sha,
            "source_uri": str(report_path),
            "tags": ["claudia-gf", "claudia-gf-v01", "stage-2", "gf-curriculum-v01", "baselines"],
            "metadata": {
                "stage": "Stage_2",
                "curriculum": "gf_curriculum_v01",
                "roots_total": 9728,
                "tests_passed": 4,
                "tests_total": 4,
                "oracle_ref_dev_in_fq": orc["headline"]["DEV_IN"]["fq_acc"],
                "typed_mlp_dev_in_fq": mlp["headline"]["DEV_IN"]["fq_acc"],
                "ruler_baseline_dev_in_fq": rul["headline"]["DEV_IN"]["fq_acc"],
                "execution_authorized": True,
                "protected_eval_touched": False,
                "transfer_splits_touched": False,
                "non_promoted": True,
            },
        },
        host_header="127.0.0.1:4193",
    )

    # 2. Upsert deliverable artifacts under indexed C:\code land\clean-rust\experiments
    deliverables = [
        (
            "claudia-gf-v01-stage2-report-20261201",
            "artifact",
            "CLAUDIA-GF Stage 2 Baseline Report",
            "STAGE2-BASELINE-REPORT.md",
            "Disaggregated Stage 2 scorecard across B1 8 cells, B2 role-binding swaps, B3 depths 1..6, B4 flip/preserve/interference, and DEV_EXTRAP_*.",
        ),
        (
            "claudia-gf-v01-stage2-arch-reg-20261201",
            "artifact",
            "CLAUDIA-GF Architecture Registry (Stage 2 Updated)",
            "ARCHITECTURE-REGISTRY.json",
            "Architecture registry updated with greenfield Stage 2 reference controls (oracle_ref, typed_mlp, ruler_baseline).",
        ),
        (
            "claudia-gf-v01-stage2-cap-ledger-20261201",
            "artifact",
            "CLAUDIA-GF Capability Ledger (Stage 2 Updated)",
            "CAPABILITY-LEDGER.md",
            "Per-capability, non-scalarized capability ledger including Stage 2 gf_curriculum_v01 baselines.",
        ),
        (
            "claudia-gf-v01-stage2-ckpt-manifest-20261201",
            "artifact",
            "CLAUDIA-GF Checkpoint Manifest (Stage 2 Updated)",
            "CHECKPOINT-MANIFEST.json",
            "Checkpoint SHA-256 manifest updated with Stage 2 typed_mlp and ruler_baseline checkpoints on D: drive.",
        ),
        (
            "claudia-gf-v01-stage2-pareto-20261201",
            "artifact",
            "CLAUDIA-GF Pareto Candidates (Stage 2 Updated)",
            "PARETO-CANDIDATES.json",
            "Non-scalarized multi-axis Pareto frontier updated with Stage 2 baseline controls.",
        ),
    ]

    for nid, kind, title, rel_path, summ in deliverables:
        key = f"research:{nid}"
        p = GF_ROOT / rel_path
        fsha = sha256_file(p)
        mcp_call(
            V3_URL,
            worker_tok,
            "graph_upsert_node",
            {
                "id": nid,
                "namespace": "research",
                "kind": kind,
                "title": title,
                "summary": summ,
                "authority_status": "proposed",
                "evidence_sha256": fsha,
                "source_uri": str(p),
                "tags": ["claudia-gf", "claudia-gf-v01", "stage-2"],
                "metadata": {"rel_path": rel_path, "bytes": p.stat().st_size},
            },
            host_header="127.0.0.1:4193",
        )
        mcp_call(
            V3_URL,
            worker_tok,
            "graph_link",
            {"source_key": exp_key, "target_key": key, "kind": "produced"},
            host_header="127.0.0.1:4193",
        )

    # Link Stage 2 -> Stage 1
    mcp_call(
        V3_URL,
        worker_tok,
        "graph_link",
        {"source_key": exp_key, "target_key": "research:claudia-gf-v01-stage1-20261201", "kind": "derived_from"},
        host_header="127.0.0.1:4193",
    )

    # 3. Record empirical pain signals for localized Stage 2 baseline bottlenecks
    mcp_call(
        V3_URL,
        worker_tok,
        "graph_record_pain",
        {
            "id": "claudia-gf-v01-stage2-typed-mlp-pooling-collapse",
            "title": "TypedMLP global pooling collapses role-binding and causes B4 cross-binding interference",
            "lesson": (
                f"On gf_curriculum_v01 DEV_IN, TypedMLP stalls at fq_acc={mlp['headline']['DEV_IN']['fq_acc']:.4f}, "
                f"B2 undeclared_slot={mlp['headline']['DEV_IN']['b2_fq_swaps']['undeclared_slot']:.4f}, "
                f"and B4 fq_cross_binding_interference={mlp['headline']['DEV_IN']['b4']['fq_cross_binding_interference']:.4f}. "
                "Global mean/max pooling destroys role-entity correspondence under fresh random orthonormal entity IDs."
            ),
            "tags": ["claudia-gf", "stage-2", "role-binding", "typed-mlp"],
            "targets": [exp_key],
        },
        host_header="127.0.0.1:4193",
    )
    mcp_call(
        V3_URL,
        worker_tok,
        "graph_record_pain",
        {
            "id": "claudia-gf-v01-stage2-ruler-multihop-and-perm-ceiling",
            "title": "RulerBaseline 1-layer cross-attention hits B3 multi-hop and POLICY permission ceilings",
            "lesson": (
                f"On gf_curriculum_v01, 1-layer RulerBaseline achieves DEV_IN fq_acc={rul['headline']['DEV_IN']['fq_acc']:.4f} "
                f"and cand_exact={rul['headline']['DEV_IN']['cand_exact']:.4f}, with perm_acc={rul['headline']['DEV_IN']['perm_acc']:.4f} "
                f"and DEV_EXTRAP_DEPTH fq_acc={rul['headline']['DEV_EXTRAP_DEPTH']['fq_acc']:.4f}. "
                "Single-step cross-attention cannot propagate depth>=2 relational/gated chains or isolate policy permission tokens."
            ),
            "tags": ["claudia-gf", "stage-2", "multi-hop", "ruler-baseline"],
            "targets": [exp_key],
        },
        host_header="127.0.0.1:4193",
    )

    # 4. Consistency & checkpoint
    cons = mcp_call(V3_URL, worker_tok, "graph_verify_consistency", {}, host_header="127.0.0.1:4193")
    assert cons.get("consistent") is True, f"Graph inconsistent: {cons}"
    ckpt_res = mcp_call(V3_URL, worker_tok, "graph_checkpoint", {}, host_header="127.0.0.1:4193")

    # 5. Wait briefly for Kammi-Link live_library auto-indexer & verify readback
    with urllib.request.urlopen(LINK_HEALTH_URL, timeout=5) as hr:
        health = json.loads(hr.read().decode("utf-8"))
    assert health.get("live_library", {}).get("enabled") is True, f"live_library disabled: {health}"

    # Poll briefly up to 40s for linked_artifact_id on all Stage 2 deliverable nodes
    deliv_keys = [f"research:{nid}" for nid, *_ in deliverables]
    linked_map = {}
    for _ in range(16):
        linked_map = {}
        for dk in deliv_keys:
            lib_rec = mcp_call(LINK_LIB_URL, anti_tok, "library_get_record", {"key": dk})
            rec = lib_rec.get("node") or lib_rec.get("record") or {}
            linked_map[dk] = rec.get("linked_artifact_id")
        if all(linked_map.values()):
            break
        time.sleep(2.5)

    search_res = mcp_call(LINK_LIB_URL, anti_tok, "library_search", {"query": "STAGE2-BASELINE-REPORT", "limit": 5})
    lib_rec = mcp_call(LINK_LIB_URL, anti_tok, "library_get_record", {"key": "research:claudia-gf-v01-stage2-report-20261201"})
    lineage_res = mcp_call(LINK_LIB_URL, anti_tok, "library_trace_lineage", {"key": exp_key, "max_depth": 2})
    pain_res = mcp_call(LINK_LIB_URL, anti_tok, "library_find_pain_signals", {"query": "claudia-gf-v01-stage2", "limit": 5})
    art_id = (lib_rec.get("node") or lib_rec.get("record") or {}).get("linked_artifact_id")
    art_read = mcp_call(LINK_LIB_URL, anti_tok, "library_read_artifact", {"artifact_id": art_id, "offset": 0, "length": 512}) if art_id else None
    pain_hits = pain_res.get("hits") or pain_res.get("pain_signals") or pain_res.get("signals") or []

    out = {
        "consistent": cons.get("consistent"),
        "checkpoint": ckpt_res,
        "live_library_enabled": health["live_library"]["enabled"],
        "report_linked_artifact_id": art_id,
        "deliverable_linked_artifacts": linked_map,
        "search_v3_count": search_res.get("v3_research_count"),
        "search_artifact_count": search_res.get("artifact_count"),
        "lineage_count": lineage_res.get("count"),
        "pain_count": pain_res.get("count", len(pain_hits)),
        "artifact_read_ok": bool(art_read and art_read.get("sha256") == report_sha),
    }
    print(json.dumps(out, indent=2), flush=True)


if __name__ == "__main__":
    main()
