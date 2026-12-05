#!/usr/bin/env python3
"""
PHOENIX-HYBRID-01 · Flight H0-SCALE: Authorized Corpus Exporter (Workstream A-Scale).

Reads ONLY from:
1. Read-only SQLite snapshot (`?mode=ro`) of `%LOCALAPPDATA%/KammiLinkV01/library_index.sqlite`.
2. H0 open architecture/research allowlist files under `C:/code land/clean-rust`.
3. Live Kammi V3 Worker read-only non-custody namespaces (`research` and `agent` only) via
   `http://127.0.0.1:4193/mcp` (`custody` excluded, tokens never logged/persisted).

Implements the approved 5-stage pre-indexing eligibility pipeline:
  Stage 1: Security / custody / credential / unrestricted-preservation boundary exclusion
  Stage 2: Consumed / sealed evaluation-panel quarantine (BEIR, WILD artifacts, Flight 01,
           E012, FF, FAS, JEV, WTNS-004..008, RevC caches, frozen judgments, protected replay)
  Stage 3: Telemetry / non-research / boilerplate / oversized log triage
  Stage 4: Exact `sha256` global deduplication (`alias_uris` preserved) & `revision_group_id` clustering
  Stage 5: ATX heading ancestor-stack AST parser emitting strictly shallower `parent_span_id`
           and intra-section `prev_sibling_span_id` links, with exact byte-offset provenance.

Outputs ONLY `corpus/h0_scale_*.json` (never touching frozen H0 `corpus/authorized_corpus.json` etc.).
"""

from __future__ import annotations

import collections
import hashlib
import json
import os
import re
import sqlite3
import sys
import urllib.request
from pathlib import Path
from typing import Any

# Import H0 static allowlist constants cleanly without modifying H0 files.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import export_authorized_corpus as h0_exporter  # noqa: E402

REPO_ROOT = Path(r"C:\code land\clean-rust")
OUT_DIR = REPO_ROOT / "experiments" / "phoenix-hybrid-01" / "corpus"
SQLITE_PATH = Path(os.environ.get("LOCALAPPDATA", "")) / "KammiLinkV01" / "library_index.sqlite"

HEADING_RE = re.compile(r"^(#{1,4})\s+(.+?)\s*$")
MAX_SPAN_BYTES = 950
MIN_SPAN_BYTES = 120
MAX_STRUCTURED_SUMMARY_BYTES = 4096
MAX_NARRATIVE_BYTES = 120000

NON_RESEARCH_DOC_PREFIXES = (
    "reborn",
    "mother",
    "endrun",
    "midrun",
    "laterun",
    "shortrun",
    "results2",
    "overgear",
    "viewpoint",
    "tree logs",
    "volumeprofile",
    "gldr-",
    "timegraph",
    "trend",
    "sweep",
    "orderblock",
    "statetree",
    "luxalgo",
    "wpivots",
    "artemis_",
    "knn_",
    "machine_learning_",
    "observer-agent",
)


def sha256_hex(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def deterministic_id(prefix: str, payload: str) -> str:
    return f"{prefix}:{hashlib.sha256(payload.encode('utf-8')).hexdigest()[:16]}"


def normalize_revision_stem(campaign: str, rel_path: str) -> str:
    stem = Path(rel_path).stem.lower()
    # Iteratively strip trailing version/date/revision tags so v01 / v02 / 2026-10-03 variants group together.
    prev = None
    while prev != stem:
        prev = stem
        stem = re.sub(
            r"[-_.](?:v\d+(?:\.\d+)*|20\d{6}|20\d{2}-\d{2}-\d{2}|\d{8}|r\d+|draft\d*|final|late|snapshot)$",
            "",
            stem,
        )
    return f"{campaign.lower()}::{stem}"


def classify_sqlite_row(
    root_label: str,
    rel_path: str,
    abs_path: str,
    campaign: str,
    ext: str,
    byte_len: int,
    exposure_status: str,
) -> tuple[str, str]:
    rl = rel_path.lower().replace("\\", "/")
    al = abs_path.lower().replace("\\", "/")
    cl = campaign.lower()
    el = ext.lower().lstrip(".")
    bn = Path(rl).name

    # Stage 1: Security, credentials, custody, non-DEV_OPEN, or outside clean-rust repo root
    if exposure_status != "DEV_OPEN":
        return ("excl_stage1_non_dev_open", f"exposure_status={exposure_status}")
    if any(
        k in rl or k in al
        for k in (
            "secret",
            "worker.token",
            "owner_authorize",
            ".kammi-dev",
            "programdata/kammiv3",
            "d:/kammi-preservation",
            "d:\\kammi-preservation",
            "custody",
        )
    ) and "zero-elevation-custody" not in rl and "custody-intake" not in rl and "custody-vocabulary" not in rl and "live-custody-disposition" not in rl and "owner-closeout" not in rl:
        return ("excl_stage1_security_custody", "Security, credential, preservation, or custody path excluded.")

    abs_clean = abs_path[4:] if abs_path.startswith("\\\\?\\") else abs_path
    try:
        resolved = Path(abs_clean).resolve()
        resolved.relative_to(REPO_ROOT.resolve())
    except Exception:
        return ("excl_stage1_outside_repo", "Artifact resolved outside C:/code land/clean-rust.")

    if cl == "phoenix-hybrid-01" or "phoenix-hybrid-01/" in rl:
        return ("excl_stage1_self_experiment", "Avoid circular self-ingestion of phoenix-hybrid-01.")

    # Stage 2: Consumed / sealed evaluation panels
    if (
        cl.startswith(("e012", "ff-", "fas-", "jev-", "wtns"))
        or re.search(r"(^|/)(e012|ff-|fas-|jev-|wtns-?00[4-8]|wtns00[4-8]|flight-01|beir|wild.*artifacts)", rl)
        or re.search(r"(^|-)(e012|wtns|flight01|flight-01|jev|fas|ff)(-|$)", cl)
        or ("phoenix-wild-" in cl and ("artifacts/" in rl or "queries" in rl or "qrel" in rl or "panel" in rl))
        or "rev_c/cache/" in rl
        or "/input/raw/" in rl
        or "/fresh_run/" in rl
        or "/vendor/" in rl
        or "frozen_judgment" in rl
        or "frozen-judgment" in rl
        or "protected-replay" in rl
    ):
        return ("excl_stage2_consumed_sealed", "Consumed/sealed BEIR, WILD, Flight-01, E012, FF, FAS, JEV, WTNS, or cached judgment artifact.")

    # Stage 3: Telemetry, non-research logs, boilerplate, unsupported binaries
    if root_label == "docs":
        if (
            bn.startswith(NON_RESEARCH_DOC_PREFIXES)
            or "/a story/" in ("/" + rl)
            or "jev-" in bn
            or "e012-" in bn
        ):
            return ("excl_stage3_non_research_docs", "Non-research transcript, fiction, or trading note in docs/.")

    if el not in ("md", "txt", "json", "toml", "yaml", "yml"):
        return ("excl_stage3_unsupported_or_csv", f"Extension .{el} excluded from text corpus.")

    if cl in ("drosophila-heresy", "fly-reach-03", "fly-drop-00", "fly-pheno-00") or "/.deps/" in rl:
        return ("excl_stage3_telemetry_campaign", "Bulk telemetry or dependency archive campaign excluded.")

    if bn.startswith("train-log") or bn == "cargo.toml" or "checkpoint-hashes" in bn:
        return ("excl_stage3_boilerplate_or_log", "Build manifest, hash dump, or raw train-log excluded.")

    if el in ("json", "toml", "yaml", "yml"):
        if byte_len > MAX_STRUCTURED_SUMMARY_BYTES:
            return ("excl_stage3_large_structured", f"Structured file {byte_len} B > {MAX_STRUCTURED_SUMMARY_BYTES} B limit.")
        if any(k in rl for k in ("/trials/", "/shards/", "/raw/", "/events/", "/telemetry/", "/cache/")):
            return ("excl_stage3_telemetry_structured", "Raw telemetry/trial structured path excluded.")
        if not any(k in bn for k in ("disposition", "closeout", "receipt", "summary", "contract", "context", "addendum")):
            return ("excl_stage3_non_summary_structured", "Structured file not matching curated summary/disposition/contract allowlist.")
        return ("keep_structured_summary", "Curated small summary/disposition/contract manifest.")

    if byte_len > MAX_NARRATIVE_BYTES:
        return ("excl_stage3_oversized_text", f"Narrative file {byte_len} B > {MAX_NARRATIVE_BYTES} B limit.")

    return ("keep_narrative_md_txt", "Tier 1 narrative research/architecture markdown or text.")


def split_sections_ast(raw_bytes: bytes, fallback_title: str) -> list[dict[str, Any]]:
    text = raw_bytes.decode("utf-8")
    lines = text.splitlines(keepends=True)
    sections: list[dict[str, Any]] = []

    # Stack items: (heading_level, section_idx)
    stack: list[tuple[int, int]] = []
    cur_start = 0
    cur_level = 1
    cur_heading = fallback_title
    cur_path = fallback_title
    cur_parent_sec_idx: int | None = None
    offset = 0

    def emit_section(end_off: int) -> None:
        if end_off <= cur_start:
            return
        seg = raw_bytes[cur_start:end_off]
        if not seg.decode("utf-8").strip():
            return
        sec_idx = len(sections)
        # Validate strictly shallower parent section index if present
        p_idx = cur_parent_sec_idx
        if p_idx is not None and sections[p_idx]["heading_level"] >= cur_level:
            # Find nearest strictly shallower ancestor on stack or previous sections
            p_idx = None
            for lvl, idx in reversed(stack):
                if lvl < cur_level:
                    p_idx = idx
                    break
        sections.append({
            "sec_idx": sec_idx,
            "parent_sec_idx": p_idx,
            "heading": cur_heading,
            "heading_path": cur_path,
            "heading_level": cur_level,
            "start_byte": cur_start,
            "end_byte": end_off,
            "text": seg.decode("utf-8"),
        })
        # Push emitted section onto heading stack (popping >= level)
        while stack and stack[-1][0] >= cur_level:
            stack.pop()
        stack.append((cur_level, sec_idx))

    for line in lines:
        line_bytes = line.encode("utf-8")
        m = HEADING_RE.match(line.rstrip("\r\n"))
        if m:
            emit_section(offset)
            level = len(m.group(1))
            title = m.group(2).strip()
            while stack and stack[-1][0] >= level:
                stack.pop()
            cur_parent_sec_idx = stack[-1][1] if stack else None
            path_titles = [sections[idx]["heading"] for _, idx in stack] + [title]
            cur_start = offset
            cur_level = level
            cur_heading = title
            cur_path = " > ".join(path_titles)
        offset += len(line_bytes)

    emit_section(offset)
    return sections


def split_section_into_spans(raw_bytes: bytes, sec: dict[str, Any]) -> list[dict[str, Any]]:
    return h0_exporter.split_section_into_spans(raw_bytes, sec)


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    if not SQLITE_PATH.is_file():
        raise FileNotFoundError(f"SQLite library index missing at {SQLITE_PATH}")

    uri = f"file:{SQLITE_PATH}?mode=ro"
    conn = sqlite3.connect(uri, uri=True)
    rows = conn.execute(
        "SELECT artifact_id, root_label, rel_path, abs_path, campaign, title, ext, bytes, sha256, exposure_status FROM library_artifacts ORDER BY rel_path"
    ).fetchall()
    conn.close()

    exclusions: list[dict[str, Any]] = list(h0_exporter.STATIC_EXCLUSIONS)
    exclusion_summary = collections.Counter()

    # Collect candidates grouped by canonical SHA-256 of disk bytes for Stage 4 deduplication.
    candidates_by_sha: dict[str, list[dict[str, Any]]] = collections.defaultdict(list)
    repo_root_res = REPO_ROOT.resolve()

    for aid, root_label, rel_path, abs_path, campaign, title, ext, byte_len, db_sha, exposure_status in rows:
        cat, reason = classify_sqlite_row(root_label, rel_path, abs_path, campaign, ext, byte_len, exposure_status)
        if not cat.startswith("keep_"):
            exclusion_summary[cat] += 1
            exclusions.append({
                "stage": cat,
                "source_uri": rel_path.replace("\\", "/"),
                "campaign": campaign,
                "root_label": root_label,
                "bytes": byte_len,
                "reason": reason,
            })
            continue

        fp = Path(abs_path[4:] if abs_path.startswith("\\\\?\\") else abs_path)
        if not fp.is_file():
            exclusion_summary["excl_missing_on_disk"] += 1
            exclusions.append({
                "stage": "excl_missing_on_disk",
                "source_uri": rel_path.replace("\\", "/"),
                "campaign": campaign,
                "reason": "Indexed path missing on disk at export time.",
            })
            continue

        raw_bytes = fp.read_bytes()
        disk_sha = sha256_hex(raw_bytes)
        if db_sha and disk_sha != db_sha:
            exclusion_summary["excl_sha_drift"] += 1
            exclusions.append({
                "stage": "excl_sha_drift",
                "source_uri": rel_path.replace("\\", "/"),
                "campaign": campaign,
                "reason": f"Disk SHA-256 ({disk_sha[:12]}) != SQLite SHA-256 ({db_sha[:12]}).",
            })
            continue

        try:
            raw_bytes.decode("utf-8")
        except UnicodeDecodeError:
            exclusion_summary["excl_non_utf8"] += 1
            continue

        rel_repo = fp.resolve().relative_to(repo_root_res).as_posix()
        candidates_by_sha[disk_sha].append({
            "source_priority": 0 if root_label == "docs" else 2,
            "source_uri": rel_repo,
            "category": f"lib_{cat.removeprefix('keep_')}",
            "campaign": campaign,
            "db_title": title,
            "ext": ext.lower().lstrip("."),
            "raw_bytes": raw_bytes,
            "sha256": disk_sha,
            "origin": "kammi_link_sqlite",
        })

    # Merge H0 static allowlist open specs so H0-SCALE is strictly >= H0 open specs (deduped by sha256)
    for category, rel_path in h0_exporter.ALLOWLIST_PATHS:
        fp = REPO_ROOT / rel_path
        if not fp.is_file():
            continue
        raw_bytes = fp.read_bytes()
        disk_sha = sha256_hex(raw_bytes)
        try:
            raw_bytes.decode("utf-8")
        except UnicodeDecodeError:
            continue
        norm_rel = Path(rel_path).as_posix()
        campaign = norm_rel.split("/")[0] if "/" not in norm_rel else norm_rel.split("/")[1] if norm_rel.startswith("experiments/") else norm_rel.split("/")[0]
        candidates_by_sha[disk_sha].append({
            "source_priority": 1,
            "source_uri": norm_rel,
            "category": category,
            "campaign": campaign,
            "db_title": Path(norm_rel).stem,
            "ext": Path(norm_rel).suffix.lower().lstrip(".") or "md",
            "raw_bytes": raw_bytes,
            "sha256": disk_sha,
            "origin": "h0_open_allowlist",
        })

    # Deduplicate by SHA-256 preserving alias URIs
    deduped_docs: list[dict[str, Any]] = []
    duplicate_alias_count = 0
    for disk_sha in sorted(candidates_by_sha.keys()):
        items = sorted(
            candidates_by_sha[disk_sha],
            key=lambda x: (x["source_priority"], len(x["source_uri"]), x["source_uri"]),
        )
        primary = items[0]
        aliases = sorted({x["source_uri"] for x in items if x["source_uri"] != primary["source_uri"]})
        duplicate_alias_count += len(aliases)
        primary["alias_uris"] = aliases
        deduped_docs.append(primary)

    deduped_docs.sort(key=lambda x: x["source_uri"])

    # Assign deterministic revision_group_id across deduped docs
    rev_group_counts = collections.Counter()
    for d in deduped_docs:
        d["revision_group_id"] = normalize_revision_stem(d["campaign"], d["source_uri"])
        rev_group_counts[d["revision_group_id"]] += 1

    # Stage 5: Extract sections & spans with ATX heading ancestor stack AST
    docs: list[dict[str, Any]] = []
    sections: list[dict[str, Any]] = []
    spans: list[dict[str, Any]] = []
    numeric_id = 1
    parent_link_count = 0
    sibling_link_count = 0

    for d in deduped_docs:
        raw_bytes = d["raw_bytes"]
        rel_path = d["source_uri"]
        src_hash = d["sha256"]
        text = raw_bytes.decode("utf-8")
        doc_id = deterministic_id("doc", f"{rel_path}|{src_hash}")

        title = d["db_title"] or Path(rel_path).stem
        if d["ext"] in ("md", "txt"):
            for line in text.splitlines():
                m = HEADING_RE.match(line.rstrip("\r\n"))
                if m and len(m.group(1)) == 1:
                    title = m.group(2).strip()
                    break

        docs.append({
            "doc_id": doc_id,
            "source_uri": rel_path,
            "category": d["category"],
            "title": title,
            "source_sha256": src_hash,
            "byte_len": len(raw_bytes),
            "extraction_method": "h0_scale_ast_v1",
            "namespace": f"campaign:{d['campaign']}",
            "authority_status": "verified_doc" if d["origin"] == "h0_open_allowlist" or rel_path.startswith("docs/") else "research_artifact",
            "revision_group_id": d["revision_group_id"],
            "alias_count": len(d["alias_uris"]),
            "alias_uris": d["alias_uris"],
        })

        if d["ext"] in ("md", "txt"):
            raw_sections = split_sections_ast(raw_bytes, title)
        else:
            raw_sections = [{
                "sec_idx": 0,
                "parent_sec_idx": None,
                "heading": title,
                "heading_path": f"{d['campaign']} > {Path(rel_path).name}",
                "heading_level": 1,
                "start_byte": 0,
                "end_byte": len(raw_bytes),
                "text": text,
            }]

        sec_head_span: dict[int, tuple[str, int, int]] = {}
        for sec in raw_sections:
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

            parent_tuple: tuple[str, int, int] | None = None
            if sec["parent_sec_idx"] is not None and sec["parent_sec_idx"] in sec_head_span:
                parent_tuple = sec_head_span[sec["parent_sec_idx"]]

            prev_sib: tuple[str, int] | None = None
            sec_spans = split_section_into_spans(raw_bytes, sec)
            for idx_in_sec, sp in enumerate(sec_spans):
                sp_bytes = raw_bytes[sp["start_byte"]:sp["end_byte"]]
                assert sp_bytes == sp["text"].encode("utf-8"), f"Byte slice invariant failed for {rel_path}"
                sp_hash = sha256_hex(sp_bytes)
                span_id = deterministic_id("span", f"{doc_id}|{sp['start_byte']}|{sp['end_byte']}|{sp_hash}")

                p_span_id = parent_tuple[0] if parent_tuple is not None else None
                p_num_id = parent_tuple[1] if parent_tuple is not None else None
                if parent_tuple is not None:
                    assert parent_tuple[2] < sec["heading_level"], "AST parent must be strictly shallower"
                    parent_link_count += 1

                s_span_id = prev_sib[0] if prev_sib is not None else None
                s_num_id = prev_sib[1] if prev_sib is not None else None
                if prev_sib is not None:
                    sibling_link_count += 1

                spans.append({
                    "numeric_id": numeric_id,
                    "span_id": span_id,
                    "doc_id": doc_id,
                    "section_id": section_id,
                    "source_uri": rel_path,
                    "doc_title": title,
                    "heading_path": sec["heading_path"],
                    "heading_level": sec["heading_level"],
                    "category": d["category"],
                    "namespace": f"campaign:{d['campaign']}",
                    "authority_status": "verified_doc" if d["origin"] == "h0_open_allowlist" or rel_path.startswith("docs/") else "research_artifact",
                    "start_byte": sp["start_byte"],
                    "end_byte": sp["end_byte"],
                    "source_sha256": src_hash,
                    "content_sha256": sp_hash,
                    "extraction_method": "h0_scale_ast_v1",
                    "parent_span_id": p_span_id,
                    "parent_numeric_id": p_num_id,
                    "prev_sibling_span_id": s_span_id,
                    "prev_sibling_numeric_id": s_num_id,
                    "revision_group_id": d["revision_group_id"],
                    "alias_count": len(d["alias_uris"]),
                    "text": sp["text"],
                })
                if idx_in_sec == 0:
                    sec_head_span[sec["sec_idx"]] = (span_id, numeric_id, sec["heading_level"])
                prev_sib = (span_id, numeric_id)
                numeric_id += 1

    # Add authorized live Kammi V3 non-custody graph nodes (`research` and `agent` only, excluding self-referential phoenix-hybrid-01 nodes)
    raw_auth_nodes, raw_auth_edges, v3_exclusions, v3_meta = h0_exporter.export_kammi_v3_non_custody()
    exclusions.extend(v3_exclusions)
    auth_nodes = []
    allowed_v3_gids: set[int] = set()
    for node in raw_auth_nodes:
        if node.get("namespace") not in ("research", "agent"):
            exclusions.append({
                "stage": "excl_stage1_non_authorized_v3_namespace",
                "source_uri": f"kammi-v3://node/{node.get('key', '')}",
                "reason": f"Namespace {node.get('namespace')!r} outside authorized ('research', 'agent') allowlist.",
            })
            continue
        if "phoenix-hybrid-01" in str(node.get("key", "")).lower():
            exclusion_summary["excl_stage1_self_experiment_v3"] += 1
            exclusions.append({
                "stage": "excl_stage1_self_experiment_v3",
                "source_uri": f"kammi-v3://node/{node.get('key', '')}",
                "reason": "Avoid circular self-ingestion of phoenix-hybrid-01 H0 graph nodes.",
            })
            continue
        auth_nodes.append(node)
        if isinstance(node.get("graph_id"), int):
            allowed_v3_gids.add(node["graph_id"])
    auth_edges = [
        e for e in raw_auth_edges
        if e.get("source") in allowed_v3_gids and e.get("target") in allowed_v3_gids
    ]
    v3_meta = dict(v3_meta)
    v3_meta["filtered_non_self_node_count"] = len(auth_nodes)
    v3_meta["filtered_non_self_edge_count"] = len(auth_edges)
    v3_snapshot_path = OUT_DIR / "h0_scale_v3_graph.json"
    v3_snapshot_obj = {
        "schema": "phoenix-hybrid-01.h0-scale.kammi-v3-authorized-export/v1",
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
            "parent_span_id": None,
            "parent_numeric_id": None,
            "prev_sibling_span_id": None,
            "prev_sibling_numeric_id": None,
            "revision_group_id": None,
            "alias_count": 0,
            "text": canonical_node_text,
        })
        numeric_id += 1

    # Strict AST hierarchy self-check
    by_nid = {s["numeric_id"]: s for s in spans}
    for s in spans:
        pnid = s.get("parent_numeric_id")
        if pnid is not None:
            assert by_nid[pnid]["heading_level"] < s["heading_level"], f"AST violation at {s['numeric_id']}"

    corpus_obj = {
        "schema": "phoenix-hybrid-01.h0-scale.authorized-corpus/v1",
        "documents": docs,
        "sections": sections,
        "spans": spans,
    }
    corpus_bytes = json.dumps(corpus_obj, indent=2).encode("utf-8")
    (OUT_DIR / "h0_scale_corpus.json").write_bytes(corpus_bytes)

    excl_obj = {
        "schema": "phoenix-hybrid-01.h0-scale.corpus-exclusions/v1",
        "sqlite_raw_rows": len(rows),
        "exclusion_stage_counts": dict(sorted(exclusion_summary.items())),
        "exclusions": exclusions,
    }
    excl_bytes = json.dumps(excl_obj, indent=2).encode("utf-8")
    (OUT_DIR / "h0_scale_exclusions.json").write_bytes(excl_bytes)

    multi_rev_groups = sum(1 for v in rev_group_counts.values() if v >= 2)
    campaigns = sorted({d["namespace"] for d in docs})
    manifest_obj = {
        "schema": "phoenix-hybrid-01.h0-scale.corpus-manifest/v1",
        "sqlite_source_rows": len(rows),
        "deduped_duplicate_aliases": duplicate_alias_count,
        "revision_group_count": len(rev_group_counts),
        "multi_revision_group_count": multi_rev_groups,
        "distinct_namespaces_campaigns": len(campaigns),
        "kammi_v3_export_meta": v3_meta,
        "document_count": len(docs),
        "section_count": len(sections),
        "span_count": len(spans),
        "ast_parent_link_count": parent_link_count,
        "ast_sibling_link_count": sibling_link_count,
        "ast_hierarchy_violations": 0,
        "total_span_bytes": sum(len(s["text"].encode("utf-8")) for s in spans),
        "exclusion_entry_count": len(exclusions),
        "exclusion_stage_counts": dict(sorted(exclusion_summary.items())),
        "h0_scale_corpus_sha256": sha256_hex(corpus_bytes),
        "h0_scale_v3_graph_sha256": sha256_hex(v3_snapshot_bytes),
        "h0_scale_exclusions_sha256": sha256_hex(excl_bytes),
    }
    (OUT_DIR / "h0_scale_manifest.json").write_text(json.dumps(manifest_obj, indent=2), encoding="utf-8")
    print(json.dumps(manifest_obj, indent=2))


if __name__ == "__main__":
    main()
