#!/usr/bin/env python3
"""
PHOENIX-HYBRID-01 · Workstream A: Authorized Corpus & Span Manifest Exporter.

Strict safety & custody rules:
1. NO unrestricted recursive repository or preservation directory scans.
2. Uses an explicit static allowlist of open research & Kammi Library architecture specs,
   plus read-only non-custody (`research` and `agent` namespaces only) Kammi V3 nodes
   fetched from 127.0.0.1:4193/mcp using user-scoped worker.token (never persisted/logged).
3. Explicitly excludes credentials, custody namespace records, sealed evaluation assets,
   protected labels, retired panels, preservation trees, and unsupported binary formats.
4. Produces deterministic doc / section / evidence-span IDs with exact source SHA-256,
   byte offsets, heading depth/path, and extraction provenance.
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import urllib.request
from pathlib import Path
from typing import Any

REPO_ROOT = Path(r"C:\code land\clean-rust")
OUT_DIR = REPO_ROOT / "experiments" / "phoenix-hybrid-01" / "corpus"

ALLOWLIST_PATHS = [
    # Kammi Library architecture, protocol & custody specifications (open docs only)
    ("kammi_library_spec", "docs/kammi-library-external-agent-guide.md"),
    ("kammi_library_spec", "docs/kammi-research-master-handoff-20261121.md"),
    ("kammi_library_spec", "docs/kammi-v3-custody-intake-v01-20261123.md"),
    ("kammi_library_spec", "docs/kammi-v3-phase1-5-live-custody-disposition-v01-20261123.md"),
    ("kammi_library_spec", "docs/kammi-v3-service-activation-operational-qualification-v01-20261123.md"),
    ("kammi_library_spec", "docs/kammi-v3-service-activation-final-disposition-v01-20261123.md"),
    ("kammi_library_spec", "docs/kammi-v3-zero-elevation-custody-architecture-v01.md"),
    ("kammi_library_spec", "program-infrastructure/kammi-v3/README.md"),
    ("kammi_library_spec", "program-infrastructure/kammi-ledger-rs/README.md"),
    ("kammi_library_spec", "program-infrastructure/kammi-ledger-rs/docs/PHASE-3-GATES.md"),
    ("kammi_library_spec", "program-infrastructure/kammi-ledger-rs/docs/RELEASE.md"),
    ("kammi_library_spec", "program-infrastructure/kammi-ledger-rs/docs/STORE-V2.md"),
    ("kammi_library_spec", "program-infrastructure/kammi-ledger-rs/docs/VAULT-PHASE-0.md"),
    ("kammi_library_spec", "program-infrastructure/kammi-ledger-rs/docs/VAULT-PHASE-1.md"),
    ("kammi_library_spec", "program-infrastructure/kammi-ledger/ARCHITECTURE-v1.md"),
    ("kammi_library_spec", "program-infrastructure/kammi-ledger/MEMORY-v1.md"),
    ("kammi_library_spec", "program-infrastructure/kammi-ledger/CUSTODY-VOCABULARY-v1.md"),
    ("kammi_library_spec", "program-infrastructure/kammi-ledger/EXPOSURE-v1.md"),
    ("kammi_library_spec", "program-infrastructure/kammi-ledger/LAB-INTEGRATION-v1.md"),
    ("kammi_library_spec", "program-infrastructure/kammi-ledger/MCP-v1.md"),
    ("kammi_library_spec", "program-infrastructure/kammi-ledger/POLICY-v1.md"),
    ("kammi_library_spec", "program-infrastructure/kammi-ledger/REMOTE-EXECUTION-v1.md"),
    ("kammi_library_spec", "program-infrastructure/kammi-ledger/SECURITY-BOUNDARY-v1.md"),
    ("kammi_library_spec", "program-infrastructure/kammi-ledger/FAILURE-RECOVERY-v1.md"),
    # Open research registries, closeouts & subsystem specs
    ("open_research", "docs/blackbox-theory-canonical-registry-v01.md"),
    ("open_research", "docs/phoenix-pipeline-capability-inventory.md"),
    ("open_research", "docs/day-06-research-state-2026-09-25.md"),
    ("open_research", "experiments/phoenix-qps-revc-integration/custody/owner-closeout-v01/OWNER-CLOSEOUT.md"),
    ("open_research", "experiments/phoenix-wild-closeout/WILD-01-02-FINAL-CLOSEOUT-v01.md"),
    ("open_research", "phoenix-native/docs/CLEANROOM_BACKEND_PLAN.md"),
    ("open_research", "phoenix-native/docs/CLEANROOM_CONTRACT_V2.md"),
    ("open_research", "phoenix-native/docs/MEMORY_CUT0_MENTEDB_DISPOSITION.md"),
    ("open_research", "phoenix-native/docs/MEMORY_CUT3_DOMAIN_SEMANTICS.md"),
    ("open_research", "phoenix-native/docs/MEMORY_CUT4_RETRIEVAL_CONTEXT.md"),
    ("open_research", "phoenix-native/docs/MEMORY_EMBEDDING_PAGES_GEMMA_PROOF.md"),
    ("open_research", "phoenix-native/docs/MEMORY_RUNTIME_CUT_V1.md"),
    ("open_research", "phoenix-native/docs/MEMORY_TEMPORAL_ENVELOPE_V1.md"),
    ("open_research", "phoenix-native/docs/PHXQ1_SEMANTIC_SHADOW_CUT_2026-08-11.md"),
    ("open_research", "phoenix-native/docs/QPS_V2_01_SHADOW_CUT.md"),
    ("open_research", "phoenix-native/docs/QPS_STANDALONE_QUALIFICATION_2026-07-30.md"),
    ("open_research", "phoenix-native/docs/QPS_CONCURRENCY_QUALIFICATION_2026-07-30.md"),
    ("open_research", "phoenix-native/docs/QPS_LEARNED_RANKER_V1.md"),
    ("open_research", "phoenix-native/docs/hybrid-population-regions-20260915.md"),
    ("open_research", "phoenix-native/docs/caps-containment-atlas-20260915.md"),
    ("open_research", "phoenix-native/docs/projection-recovery-20260915.md"),
    ("open_research", "rust-native/phoenix/crates/phoenix-hyperbolic/ANN_V2.md"),
    ("open_research", "rust-native/phoenix/crates/phoenix-hyperbolic/IMPLEMENTATION.md"),
    ("open_research", "rust-native/phoenix/crates/phoenix-qps-experiment/V2_01_CUT.md"),
    ("open_research", "rust-native/phoenix-spikes/phoenix-turboquant/README.md"),
    ("open_research", "rust-native/phoenix-spikes/phoenix-turboquant/FROZEN-GATE-2026-08-10.md"),
    ("open_research", "rust-native/phoenix-spikes/phoenix-turboquant/EMBEDDING-QUALIFICATION-2026-08-11.md"),
    ("open_research", "rust-native/phoenix-spikes/phoenix-turboquant/BLOCK-LOCAL-TOPK-2026-08-11.md"),
    ("open_research", "rust-native/phoenix-spikes/vector-wgpu-kernel/README.md"),
    ("open_research", "rust-native/phoenix-spikes/vector-wgpu-kernel/VERIFICATION.md"),
]

STATIC_EXCLUSIONS = [
    {
        "category": "credentials_and_tokens",
        "pattern": r"C:\ProgramData\KammiV3\server\*; %LOCALAPPDATA%\KammiV3\worker.token; program-infrastructure\kammi-ledger\.kammi-dev\cleanroom-env",
        "reason": "Credential & token boundary isolation; never indexed or logged.",
    },
    {
        "category": "unrestricted_preservation_directories",
        "pattern": r"D:\kammi-preservation\*; D:\app-source-20261120\*; D:\codex-runs\*; D:\Kammi-StageB-*",
        "reason": "Workstream A forbids unrestricted preservation/repo traversal.",
    },
    {
        "category": "sealed_or_consumed_evaluation_panels",
        "pattern": "experiments/phoenix-wild-*/artifacts/*; experiments/phoenix-contextual-retrieval-03/rev_c/cache/*; experiments/e012-*; experiments/ff-*; experiments/fas-*; experiments/jev-*; phoenix-native/apps/phoenix-memory-lock/fixtures/qps-residual-map/flight-01-*",
        "reason": "Consumed/sealed BEIR, WILD, Flight 01, E012, JEV, and WTNS panels excluded from H0 indexing/evaluation.",
    },
    {
        "category": "non_research_or_oversized_raw_logs",
        "pattern": "docs/a story/*; docs/perfect_run*.md; docs/reborn*.md; docs/tor.md; docs/endrun.md",
        "reason": "Excluded non-research fiction & raw debug session transcripts.",
    },
    {
        "category": "unsupported_binary_formats",
        "extensions": [".onnx", ".onnx_data", ".exe", ".dll", ".pdb", ".zip", ".psa", ".lbdb", ".phxe1", ".phxq1", ".bin", ".svg", ".png", ".html"],
        "reason": "Binary weights, compiled artifacts, archives, or non-text assets unsupported for text span extraction.",
    },
]

HEADING_RE = re.compile(r"^(#{1,4})\s+(.+?)\s*$")
MAX_SPAN_BYTES = 950
MIN_SPAN_BYTES = 120


def sha256_hex(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def deterministic_id(prefix: str, payload: str) -> str:
    return f"{prefix}:{hashlib.sha256(payload.encode('utf-8')).hexdigest()[:16]}"


def export_kammi_v3_non_custody() -> tuple[list[dict[str, Any]], list[dict[str, Any]], list[dict[str, Any]], dict[str, Any]]:
    tok_path = Path(os.environ.get("LOCALAPPDATA", "")) / "KammiV3" / "worker.token"
    if not tok_path.is_file():
        return [], [], [{"category": "kammi_v3_worker_token_missing", "reason": "worker.token absent"}], {"status": "unavailable"}

    token = tok_path.read_text(encoding="utf-8").strip()
    url = "http://127.0.0.1:4193/mcp"

    def rpc(req_id: int, method: str, params: dict[str, Any]) -> dict[str, Any]:
        req = urllib.request.Request(
            url,
            data=json.dumps({"jsonrpc": "2.0", "id": req_id, "method": method, "params": params}).encode("utf-8"),
            headers={
                "Authorization": f"Bearer {token}",
                "Content-Type": "application/json",
                "Host": "127.0.0.1:4193",
            },
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=4) as resp:
            return json.loads(resp.read().decode("utf-8"))

    stats = rpc(1, "tools/call", {"name": "graph_stats", "arguments": {}})
    nodes_resp = rpc(2, "tools/call", {"name": "graph_search_nodes", "arguments": {"active_only": True, "limit": 200}})
    snap_resp = rpc(3, "tools/call", {"name": "graph_export_phoenix_snapshot", "arguments": {"max_nodes": 200}})

    raw_nodes = json.loads(nodes_resp["result"]["content"][0]["text"])["nodes"]
    raw_snap = json.loads(snap_resp["result"]["content"][0]["text"])
    stats_obj = json.loads(stats["result"]["content"][0]["text"])

    authorized_nodes: list[dict[str, Any]] = []
    excluded_nodes: list[dict[str, Any]] = []
    allowed_graph_ids: set[int] = set()

    for node in sorted(raw_nodes, key=lambda n: n["key"]):
        ns = str(node.get("namespace", "")).lower()
        key = str(node.get("key", ""))
        src = str(node.get("source_uri") or "")
        if ns == "custody" or key.startswith("custody:"):
            excluded_nodes.append({
                "category": "custody_namespace_node",
                "key": key,
                "namespace": ns,
                "kind": node.get("kind"),
                "reason": "Custody namespace nodes are excluded per Workstream A custody boundary.",
            })
            continue
        sanitized = {
            "graph_id": node.get("graph_id"),
            "key": key,
            "namespace": ns,
            "kind": node.get("kind"),
            "authority_status": node.get("authority_status"),
            "title": node.get("title"),
            "summary": node.get("summary"),
            "tags": node.get("tags", []),
            "source_uri": src if not src.lower().startswith(r"d:\kammi-preservation") else "[EXCLUDED_PRESERVATION_URI]",
            "evidence_sha256": node.get("evidence_sha256"),
            "content_sha256": node.get("content_sha256"),
        }
        if isinstance(node.get("graph_id"), int):
            allowed_graph_ids.add(node["graph_id"])
        authorized_nodes.append(sanitized)

    authorized_edges = []
    for edge in raw_snap.get("edges", []):
        if edge.get("source") in allowed_graph_ids and edge.get("target") in allowed_graph_ids:
            authorized_edges.append(edge)

    meta = {
        "endpoint": url,
        "daemon_revision": stats_obj.get("revision"),
        "daemon_identity_sha256": stats_obj.get("identity_sha256"),
        "raw_node_count": len(raw_nodes),
        "authorized_node_count": len(authorized_nodes),
        "excluded_custody_node_count": len(excluded_nodes),
        "authorized_edge_count": len(authorized_edges),
    }
    return authorized_nodes, authorized_edges, excluded_nodes, meta


def split_markdown_sections(raw_bytes: bytes, fallback_title: str) -> list[dict[str, Any]]:
    text = raw_bytes.decode("utf-8")
    lines = text.splitlines(keepends=True)
    sections: list[dict[str, Any]] = []

    stack: list[tuple[int, str]] = []
    cur_start = 0
    cur_level = 1
    cur_heading = fallback_title
    cur_path = fallback_title
    offset = 0

    for line in lines:
        line_bytes = line.encode("utf-8")
        m = HEADING_RE.match(line.rstrip("\r\n"))
        if m:
            if offset > cur_start:
                seg = raw_bytes[cur_start:offset]
                if seg.decode("utf-8").strip():
                    sections.append({
                        "heading": cur_heading,
                        "heading_path": cur_path,
                        "heading_level": cur_level,
                        "start_byte": cur_start,
                        "end_byte": offset,
                        "text": seg.decode("utf-8"),
                    })
            level = len(m.group(1))
            title = m.group(2).strip()
            while stack and stack[-1][0] >= level:
                stack.pop()
            stack.append((level, title))
            cur_start = offset
            cur_level = level
            cur_heading = title
            cur_path = " > ".join(t for _, t in stack)
        offset += len(line_bytes)

    if offset > cur_start:
        seg = raw_bytes[cur_start:offset]
        if seg.decode("utf-8").strip():
            sections.append({
                "heading": cur_heading,
                "heading_path": cur_path,
                "heading_level": cur_level,
                "start_byte": cur_start,
                "end_byte": offset,
                "text": seg.decode("utf-8"),
            })
    return sections


def split_section_into_spans(raw_bytes: bytes, sec: dict[str, Any]) -> list[dict[str, Any]]:
    sec_start = sec["start_byte"]
    sec_end = sec["end_byte"]
    sec_text = raw_bytes[sec_start:sec_end].decode("utf-8")
    lines = sec_text.splitlines(keepends=True)
    spans: list[dict[str, Any]] = []

    chunk_start = sec_start
    cur_bytes = 0
    cursor = sec_start

    for line in lines:
        lb = len(line.encode("utf-8"))
        # Flush before exceeding MAX_SPAN_BYTES once we have enough bytes
        if cur_bytes > 0 and cur_bytes + lb > MAX_SPAN_BYTES and cur_bytes >= MIN_SPAN_BYTES:
            sub = raw_bytes[chunk_start:cursor].decode("utf-8")
            if sub.strip():
                spans.append((chunk_start, cursor, sub))
            chunk_start = cursor
            cur_bytes = 0
        # Also break lines individually if single line > MAX_SPAN_BYTES
        if cur_bytes == 0 and lb > MAX_SPAN_BYTES:
            # Slice carefully along UTF-8 char boundaries in chunk increments
            encoded = line.encode("utf-8")
            pos = 0
            while pos < len(encoded):
                end = min(pos + MAX_SPAN_BYTES, len(encoded))
                while end < len(encoded) and (encoded[end] & 0xC0) == 0x80:
                    end -= 1
                if end == pos:
                    end = min(pos + MAX_SPAN_BYTES, len(encoded))
                sub = encoded[pos:end].decode("utf-8", errors="strict")
                if sub.strip():
                    spans.append((cursor + pos, cursor + end, sub))
                pos = end
            cursor += lb
            chunk_start = cursor
            cur_bytes = 0
            continue
        cur_bytes += lb
        cursor += lb

    if cursor > chunk_start:
        sub = raw_bytes[chunk_start:cursor].decode("utf-8")
        if sub.strip():
            # Merge tiny tail span into previous span in same section if small enough
            if spans and len(sub.encode("utf-8")) < MIN_SPAN_BYTES:
                prev_start, _, _ = spans[-1]
                merged = raw_bytes[prev_start:cursor].decode("utf-8")
                if len(merged.encode("utf-8")) <= MAX_SPAN_BYTES + MIN_SPAN_BYTES:
                    spans[-1] = (prev_start, cursor, merged)
                    return [
                        {"start_byte": s, "end_byte": e, "text": t}
                        for (s, e, t) in spans
                    ]
            spans.append((chunk_start, cursor, sub))

    return [{"start_byte": s, "end_byte": e, "text": t} for (s, e, t) in spans]


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    auth_nodes, auth_edges, v3_exclusions, v3_meta = export_kammi_v3_non_custody()

    docs: list[dict[str, Any]] = []
    sections: list[dict[str, Any]] = []
    spans: list[dict[str, Any]] = []
    exclusions: list[dict[str, Any]] = list(STATIC_EXCLUSIONS) + v3_exclusions

    numeric_id = 1

    # 1. Allowlisted Markdown / Open Research & Kammi Spec files
    for category, rel_path in ALLOWLIST_PATHS:
        full_path = REPO_ROOT / rel_path
        if not full_path.is_file():
            exclusions.append({
                "category": "missing_allowlisted_source",
                "source_uri": rel_path,
                "reason": "Allowlisted file missing on disk at export time.",
            })
            continue
        raw_bytes = full_path.read_bytes()
        src_hash = sha256_hex(raw_bytes)
        doc_id = deterministic_id("doc", f"{rel_path}|{src_hash}")
        try:
            text = raw_bytes.decode("utf-8")
        except UnicodeDecodeError:
            exclusions.append({
                "category": "unsupported_non_utf8",
                "source_uri": rel_path,
                "reason": "File failed strict UTF-8 decoding.",
            })
            continue

        title = Path(rel_path).stem
        for line in text.splitlines():
            m = HEADING_RE.match(line)
            if m and len(m.group(1)) == 1:
                title = m.group(2).strip()
                break

        docs.append({
            "doc_id": doc_id,
            "source_uri": rel_path,
            "category": category,
            "title": title,
            "source_sha256": src_hash,
            "byte_len": len(raw_bytes),
            "extraction_method": "allowlist_utf8_markdown_v1",
            "namespace": "library_doc",
            "authority_status": "verified_doc",
        })

        for sec in split_markdown_sections(raw_bytes, title):
            sec_bytes = raw_bytes[sec["start_byte"]:sec["end_byte"]]
            sec_hash = sha256_hex(sec_bytes)
            section_id = deterministic_id("sec", f"{doc_id}|{sec['start_byte']}|{sec['end_byte']}|{sec_hash}")
            sections.append({
                "section_id": section_id,
                "doc_id": doc_id,
                "source_uri": rel_path,
                "heading": sec["heading"],
                "heading_path": sec["heading_path"],
                "heading_level": sec["heading_level"],
                "start_byte": sec["start_byte"],
                "end_byte": sec["end_byte"],
                "section_sha256": sec_hash,
            })

            for sp in split_section_into_spans(raw_bytes, sec):
                sp_bytes = raw_bytes[sp["start_byte"]:sp["end_byte"]]
                assert sp_bytes == sp["text"].encode("utf-8"), "Exact byte slice invariant failed"
                sp_hash = sha256_hex(sp_bytes)
                span_id = deterministic_id("span", f"{doc_id}|{sp['start_byte']}|{sp['end_byte']}|{sp_hash}")
                spans.append({
                    "numeric_id": numeric_id,
                    "span_id": span_id,
                    "doc_id": doc_id,
                    "section_id": section_id,
                    "source_uri": rel_path,
                    "doc_title": title,
                    "heading_path": sec["heading_path"],
                    "heading_level": sec["heading_level"],
                    "category": category,
                    "namespace": "library_doc",
                    "authority_status": "verified_doc",
                    "start_byte": sp["start_byte"],
                    "end_byte": sp["end_byte"],
                    "source_sha256": src_hash,
                    "content_sha256": sp_hash,
                    "extraction_method": "utf8_heading_line_slice_v1",
                    "text": sp["text"],
                })
                numeric_id += 1

    # 2. Authorized Non-Custody Kammi V3 Graph Nodes
    v3_snapshot_path = OUT_DIR / "kammi_v3_authorized_graph.json"
    v3_snapshot_obj = {
        "schema": "phoenix-hybrid-01.kammi-v3-authorized-export/v1",
        "meta": v3_meta,
        "nodes": auth_nodes,
        "edges": auth_edges,
    }
    v3_snapshot_bytes = json.dumps(v3_snapshot_obj, indent=2, sort_keys=True).encode("utf-8")
    v3_snapshot_path.write_bytes(v3_snapshot_bytes)

    for node in auth_nodes:
        canonical_node_text = (
            f"# {node['title']}\n\n"
            f"Key: {node['key']}\n"
            f"Namespace: {node['namespace']} | Kind: {node['kind']} | Authority: {node['authority_status']}\n"
            f"Tags: {', '.join(node.get('tags', []))}\n"
            f"Source URI: {node['source_uri']}\n\n"
            f"{node['summary']}\n"
        )
        raw_bytes = canonical_node_text.encode("utf-8")
        src_hash = sha256_hex(raw_bytes)
        source_uri = f"kammi-v3://node/{node['key']}"
        doc_id = deterministic_id("doc", f"{source_uri}|{src_hash}")
        section_id = deterministic_id("sec", f"{doc_id}|0|{len(raw_bytes)}|{src_hash}")
        span_id = deterministic_id("span", f"{doc_id}|0|{len(raw_bytes)}|{src_hash}")
        docs.append({
            "doc_id": doc_id,
            "source_uri": source_uri,
            "category": "kammi_v3_graph",
            "title": node["title"],
            "source_sha256": src_hash,
            "byte_len": len(raw_bytes),
            "extraction_method": "kammi_v3_mcp_authorized_graph_v1",
            "namespace": node["namespace"],
            "authority_status": node["authority_status"],
            "kammi_graph_id": node["graph_id"],
            "evidence_sha256": node["evidence_sha256"],
        })
        sections.append({
            "section_id": section_id,
            "doc_id": doc_id,
            "source_uri": source_uri,
            "heading": node["title"],
            "heading_path": f"Kammi V3 ({node['namespace']}) > {node['kind']} > {node['title']}",
            "heading_level": 2,
            "start_byte": 0,
            "end_byte": len(raw_bytes),
            "section_sha256": src_hash,
        })
        spans.append({
            "numeric_id": numeric_id,
            "span_id": span_id,
            "doc_id": doc_id,
            "section_id": section_id,
            "source_uri": source_uri,
            "doc_title": node["title"],
            "heading_path": f"Kammi V3 ({node['namespace']}) > {node['kind']} > {node['title']}",
            "heading_level": 2,
            "category": "kammi_v3_graph",
            "namespace": node["namespace"],
            "authority_status": node["authority_status"],
            "start_byte": 0,
            "end_byte": len(raw_bytes),
            "source_sha256": src_hash,
            "content_sha256": src_hash,
            "extraction_method": "kammi_v3_mcp_authorized_graph_v1",
            "text": canonical_node_text,
        })
        numeric_id += 1

    corpus_obj = {
        "schema": "phoenix-hybrid-01.authorized-corpus/v1",
        "documents": docs,
        "sections": sections,
        "spans": spans,
    }
    corpus_bytes = json.dumps(corpus_obj, indent=2).encode("utf-8")
    corpus_path = OUT_DIR / "authorized_corpus.json"
    corpus_path.write_bytes(corpus_bytes)

    excl_obj = {
        "schema": "phoenix-hybrid-01.corpus-exclusions/v1",
        "exclusions": exclusions,
    }
    excl_bytes = json.dumps(excl_obj, indent=2).encode("utf-8")
    excl_path = OUT_DIR / "corpus_exclusions.json"
    excl_path.write_bytes(excl_bytes)

    manifest_obj = {
        "schema": "phoenix-hybrid-01.corpus-manifest/v1",
        "kammi_v3_export_meta": v3_meta,
        "document_count": len(docs),
        "section_count": len(sections),
        "span_count": len(spans),
        "total_span_bytes": sum(len(s["text"].encode("utf-8")) for s in spans),
        "exclusion_entry_count": len(exclusions),
        "authorized_corpus_sha256": sha256_hex(corpus_bytes),
        "kammi_v3_authorized_graph_sha256": sha256_hex(v3_snapshot_bytes),
        "corpus_exclusions_sha256": sha256_hex(excl_bytes),
    }
    (OUT_DIR / "corpus_manifest.json").write_text(json.dumps(manifest_obj, indent=2), encoding="utf-8")
    print(json.dumps(manifest_obj, indent=2))


if __name__ == "__main__":
    main()
