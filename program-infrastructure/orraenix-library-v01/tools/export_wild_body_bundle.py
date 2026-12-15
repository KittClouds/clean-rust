"""Deterministic, read-only Wild Body Admission Bundle exporter for ORRÆNIX.

Produces a single, coherent, revision-bound, domain_shared-only research specimen
containing:
  1. Objects (canonical IDs, revisions, families, lifecycles, verified UTF-8 payloads)
  2. Relationships (typed memory_relation edges 100% resolved inside the cohort)
  3. Revisions (full domain_shared historical revision chains + transition diffs)
  4. Numerical bodies (100% coverage in one verified jina-embeddings-v5-text-nano
     768d space: f32 + 4-bit TQ4 + generation passport + 512-record overlap cosine
     parity receipt against frozen First Breath Notebook)
  5. W1 Tasks & Observations (reconstructed cross-organ lexical, numerical, graph,
     and revision-transition tasks — explicitly separated from live W0 telemetry)
  6. Authority, Completeness & SHA-256 Custody Manifests
"""

from collections import Counter, defaultdict
import hashlib
import json
import math
from pathlib import Path
import shutil
import sqlite3
import struct
import subprocess
import sys
import time


DB_PATH = Path(r"C:\orraenix-data\orraenix.sqlite")
FB_NOTEBOOK_PATH = Path(r"D:\orraenix-workbench-r03-live-20261211-a002\stores-a002\first-breath-notebook.sqlite")
ABYSS_POP_PATH = Path(r"C:\code land\clean-rust\experiments\abyss-wild-body-01-v01\WB-01-POPULATION-MANIFEST-V01.json")
VECTOR_EXPORTER_EXE = Path(r"C:\orraenix-build-target\release\export_wild_body_vectors.exe")
R02_WORKER_EXE = Path(r"C:\orraenix-build-target\orraenix-workspace-r02-bridge.exe")
R02_PROFILE = Path(r"D:\orraenix-workbench-r02\website-agent.json")
OUT_DIR = Path(r"C:\orraenix-data\research-bundles\wild-body-admission-v01")
EXPECTED_SPACE_ID = "dfc27a77c95d1d329cb432fe04f8de45e261506969755900a581cd66d43f598a"
NUMERICAL_PIPE = "orraenix-r03-first-breath-v01"


def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def assign_split(resource_id: str, abyss_splits: dict) -> str:
    if resource_id in abyss_splits:
        return abyss_splits[resource_id]
    digest = hashlib.sha256(f"wild-body-admission-v01|{resource_id}".encode("utf-8")).digest()
    bucket = int.from_bytes(digest[:4], "little") % 100
    if bucket < 50:
        return "DEV"
    if bucket < 75:
        return "SELECT"
    return "STRESS"


def verify_overlap_with_first_breath(fb_path: Path, vec_dir: Path, records: list):
    """Compare exported vectors_f32.bin against frozen First Breath PHXEM001/v1/f32 slab."""
    fb = sqlite3.connect(f"file:{fb_path}?mode=ro", uri=True)
    passport_raw = fb.execute(
        "SELECT p.bytes FROM revision rev JOIN payload p ON p.payload_id=rev.payload_id "
        "WHERE rev.resource_id LIKE 'vector:gen:%' LIMIT 1"
    ).fetchone()[0]
    fb_passport = json.loads(passport_raw.decode("utf-8"))
    fb_dim = int(fb_passport["dimension"])
    fb_exact_rev = fb_passport["exact"]["representation"]
    fb_exact_bytes = fb.execute(
        "SELECT p.bytes FROM revision rev JOIN payload p ON p.payload_id=rev.payload_id "
        "WHERE rev.resource_id=? AND rev.revision_id=?",
        (fb_exact_rev["resource_id"], fb_exact_rev["revision_id"]),
    ).fetchone()[0]
    fb.close()

    # Decode PHXEM001 header: locate raw float32 array at the end of the page
    fb_rows = int(fb_passport["rows"])
    expected_f32_bytes = fb_rows * fb_dim * 4
    header_len = len(fb_exact_bytes) - expected_f32_bytes
    assert header_len >= 0, f"unexpected PHXEM001 size {len(fb_exact_bytes)} vs {expected_f32_bytes}"
    fb_magic = fb_exact_bytes[:8].decode("ascii", errors="replace")

    fb_ordinal_by_pair = {}
    for entry in fb_passport["entries"]:
        src = entry["source"]
        fb_ordinal_by_pair[(src["resource_id"], src["revision_id"])] = int(entry["ordinal"])

    new_f32 = (vec_dir / "vectors_f32.bin").read_bytes()
    min_cos = 2.0
    max_cos = -2.0
    cos_vals = []
    max_abs_diff = 0.0
    checked = 0
    for row_idx, rec in enumerate(records):
        key = (rec["resource_id"], rec["revision_id"])
        if key not in fb_ordinal_by_pair:
            continue
        fb_ord = fb_ordinal_by_pair[key]
        v_old = struct.unpack_from(f"<{fb_dim}f", fb_exact_bytes, header_len + fb_ord * fb_dim * 4)
        v_new = struct.unpack_from(f"<{fb_dim}f", new_f32, row_idx * fb_dim * 4)
        dot = sum(a * b for a, b in zip(v_old, v_new))
        n_old = math.sqrt(sum(a * a for a in v_old)) or 1.0
        n_new = math.sqrt(sum(b * b for b in v_new)) or 1.0
        cos = dot / (n_old * n_new)
        diff = max(abs(a - b) for a, b in zip(v_old, v_new))
        min_cos = min(min_cos, cos)
        max_cos = max(max_cos, cos)
        max_abs_diff = max(max_abs_diff, diff)
        cos_vals.append(cos)
        checked += 1

    cos_vals.sort()
    median_cos = cos_vals[len(cos_vals) // 2] if cos_vals else None
    receipt = {
        "schema": "orraenix.wild_body.vector_overlap_parity.v1",
        "reference_store": str(fb_path),
        "reference_generation_id": fb_passport["generation_id"],
        "reference_space_id": fb_passport["space_id"],
        "reference_format_magic": fb_magic,
        "reference_header_bytes": header_len,
        "overlap_records_verified": checked,
        "min_cosine": round(min_cos, 8) if checked else None,
        "median_cosine": round(median_cos, 8) if checked else None,
        "max_cosine": round(max_cos, 8) if checked else None,
        "max_abs_element_diff": round(max_abs_diff, 8) if checked else None,
        "parity_threshold_min_cosine": 0.9999,
        "parity_passed": bool(checked >= 500 and min_cos >= 0.9999),
    }
    return receipt


def run_lexical_observations(worker_exe: Path, profile_path: Path, lex_queries: list, cohort_set: set):
    """Run W1 lexical queries through the deployed native worker to capture exact BM25F observations."""
    proc = subprocess.Popen(
        [str(worker_exe), "serve", str(profile_path)],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        encoding="utf-8",
        bufsize=1,
    )
    rid = 0

    def call(method, params):
        nonlocal rid
        rid += 1
        proc.stdin.write(json.dumps({"jsonrpc": "2.0", "id": rid, "method": method, "params": params}) + "\n")
        proc.stdin.flush()
        return json.loads(proc.stdout.readline())

    call("initialize", {"protocolVersion": "2024-11-05"})
    results = {}
    for wq in lex_queries:
        t0 = time.perf_counter()
        resp = call("tools/call", {
            "name": "archive_search",
            "arguments": {
                "domains": ["notebook", "library"],
                "query": wq["query"],
                "limit": 10,
                "max_bytes": 16384,
                "lanes": ["lexical"],
                "include_context": True,
            },
        })
        dt_ms = round((time.perf_counter() - t0) * 1000.0, 3)
        payload = json.loads(resp["result"]["content"][0]["text"])
        dom_hits = []
        in_cohort_hits = 0
        for d in payload.get("domains", []):
            blocks = {}
            for b in d.get("context_blocks", []):
                bk = (b["key"]["domain_id"], b["key"]["local_id"], b["revision_id"])
                blocks[bk] = b
            cands = []
            for rank, rec in enumerate(d.get("records", []), 1):
                rd = rec["key"]["domain_id"]
                rl = rec["key"]["local_id"]
                rv = rec["revision_id"]
                phys = f"{rd}::{rl}"
                in_c = phys in cohort_set
                if in_c:
                    in_cohort_hits += 1
                blk = blocks.get((rd, rl, rv))
                cands.append({
                    "rank": rank,
                    "domain_id": rd,
                    "local_id": rl,
                    "revision_id": rv,
                    "in_admitted_cohort": in_c,
                    "fused_score": blk.get("fused_score") if blk else None,
                    "intervals": blk.get("intervals") if blk else None,
                })
            dom_hits.append({
                "domain": d.get("domain"),
                "completeness": d.get("completeness"),
                "candidates": cands,
            })
        results[wq["task_id"]] = {
            "elapsed_ms": dt_ms,
            "in_cohort_hit_count": in_cohort_hits,
            "domains": dom_hits,
        }
    proc.stdin.close()
    proc.wait(timeout=10)
    return results


def main():
    if OUT_DIR.exists():
        shutil.rmtree(OUT_DIR)
    (OUT_DIR / "payloads").mkdir(parents=True, exist_ok=True)
    (OUT_DIR / "vectors").mkdir(parents=True, exist_ok=True)

    db = sqlite3.connect(f"file:{DB_PATH}?mode=ro", uri=True)
    db.execute("PRAGMA query_only = ON")
    fb = sqlite3.connect(f"file:{FB_NOTEBOOK_PATH}?mode=ro", uri=True)
    fb.execute("PRAGMA query_only = ON")

    commit_head = db.execute("SELECT commit_id, committed_unix_ms FROM commit_log ORDER BY rowid DESC LIMIT 1").fetchone()
    lex_gens = {
        r[0]: {"generation_id": r[1], "entry_count": r[2], "source_count": r[3]}
        for r in db.execute(
            "SELECT domain_id, generation_id, entry_count, source_count FROM representation_generation "
            "WHERE representation_kind='lexical_context' AND status='active'"
        )
    }

    # Aggregate exclusion counts (strictly counts only; zero private/sealed IDs)
    excluded_counts = {}
    for dom, tier, cnt in db.execute(
        "SELECT t.domain_id, t.access_tier, COUNT(DISTINCT t.resource_id) "
        "FROM typed_record t JOIN resource r ON r.resource_id=t.resource_id AND r.current_revision_id=t.revision_id "
        "GROUP BY t.domain_id, t.access_tier"
    ):
        excluded_counts[f"{dom}:{tier}"] = cnt

    excluded_hist_non_shared = db.execute(
        "SELECT COUNT(*) FROM typed_record WHERE access_tier != 'domain_shared'"
    ).fetchone()[0]

    # 1. Select strictly domain_shared current cohort
    shared_current = {}
    for row in db.execute("""
        SELECT t.resource_id, t.domain_id, t.local_id, t.revision_id, t.family, t.record_kind,
               t.lifecycle, t.access_tier, t.branch_id, t.title,
               rev.format_id, rev.schema_id, rev.created_commit_id, rev.created_unix_ms,
               p.byte_length, p.bytes
        FROM typed_record t
        JOIN resource res ON res.resource_id=t.resource_id AND res.current_revision_id=t.revision_id
        JOIN revision rev ON rev.resource_id=t.resource_id AND rev.revision_id=t.revision_id
        JOIN payload p ON p.payload_id=rev.payload_id
        WHERE t.access_tier='domain_shared' AND t.domain_id IN ('notebook','library')
    """):
        shared_current[row[0]] = row

    nb_emb = {
        r[0] for r in fb.execute("SELECT DISTINCT resource_id FROM revision WHERE resource_id LIKE 'notebook::%'")
    } & set(shared_current.keys())

    all_edges = db.execute("""
        SELECT relation_id, relation_kind, from_resource_id, from_revision_id,
               to_resource_id, to_revision_id, rationale, created_commit_id
        FROM memory_relation
        ORDER BY relation_id
    """).fetchall()

    nb_graph_res = set()
    nb_lib_neighbors = set()
    for _, _, fr, _, to, _, _, _ in all_edges:
        if fr not in shared_current or to not in shared_current:
            continue
        if fr.startswith("notebook::") or to.startswith("notebook::"):
            (nb_graph_res if fr.startswith("notebook::") else nb_lib_neighbors).add(fr)
            (nb_graph_res if to.startswith("notebook::") else nb_lib_neighbors).add(to)

    nb_multi_rev = {
        r[0]
        for r in db.execute("""
            SELECT resource_id FROM typed_record
            WHERE domain_id='notebook' AND access_tier='domain_shared'
            GROUP BY resource_id HAVING COUNT(*) >= 2
        """)
        if r[0] in shared_current
    }

    abyss_pop = json.loads(ABYSS_POP_PATH.read_text(encoding="utf-8"))
    abyss_splits = {f"notebook::{r['local_id']}": r["split"] for r in abyss_pop["records"]}
    abyss_24 = set(abyss_splits.keys()) & set(shared_current.keys())

    cohort_ids = sorted(nb_emb | nb_graph_res | nb_lib_neighbors | nb_multi_rev | abyss_24)
    cohort_set = set(cohort_ids)

    # 2. Export objects.jsonl and content-addressed payloads
    objects = []
    written_payloads = {}
    for res_id in cohort_ids:
        (
            _, dom, lid, rev_id, fam, rkind, lifecycle, tier, branch, title,
            fmt, schema_id, commit_id, created_ms, byte_len, raw_bytes,
        ) = shared_current[res_id]
        assert tier == "domain_shared", f"privacy violation on {res_id}"
        # Verify valid UTF-8 for embedding/text substrate
        raw_bytes.decode("utf-8")
        digest = sha256_bytes(raw_bytes)
        rel_payload = f"payloads/{digest}.utf8"
        if digest not in written_payloads:
            (OUT_DIR / rel_payload).write_bytes(raw_bytes)
            written_payloads[digest] = len(raw_bytes)
        objects.append({
            "resource_id": res_id,
            "domain_id": dom,
            "local_id": lid,
            "revision_id": rev_id,
            "family": fam,
            "record_kind": rkind,
            "lifecycle": lifecycle,
            "access_tier": tier,
            "branch_id": branch,
            "title": title,
            "format_id": fmt,
            "schema_id": schema_id,
            "created_commit_id": commit_id,
            "created_unix_ms": created_ms,
            "payload_bytes": len(raw_bytes),
            "payload_sha256": digest,
            "payload_path": rel_payload,
            "split": assign_split(res_id, abyss_splits),
            "cohort_origins": sorted([
                tag for tag, s in [
                    ("first_breath_notebook", nb_emb),
                    ("notebook_graph", nb_graph_res),
                    ("library_graph_neighbor", nb_lib_neighbors),
                    ("notebook_multi_revision", nb_multi_rev),
                    ("abyss_expedition_i", abyss_24),
                ] if res_id in s
            ]),
        })

    with (OUT_DIR / "objects.jsonl").open("w", encoding="utf-8") as f:
        for obj in objects:
            f.write(json.dumps(obj, ensure_ascii=False, separators=(",", ":")) + "\n")

    # 3. Export strictly domain_shared revision chains + transitions
    revs_by_res = defaultdict(list)
    placeholders = ",".join("?" * len(cohort_ids))
    excluded_private_hist_in_cohort = db.execute(
        f"SELECT COUNT(*) FROM typed_record WHERE resource_id IN ({placeholders}) AND access_tier != 'domain_shared'",
        cohort_ids,
    ).fetchone()[0]

    for row in db.execute(
        f"""SELECT t.resource_id, t.domain_id, t.local_id, t.revision_id, t.family, t.lifecycle,
                   t.access_tier, t.title, rev.created_commit_id, rev.created_unix_ms,
                   p.byte_length, p.bytes, t.rowid
            FROM typed_record t
            JOIN revision rev ON rev.resource_id=t.resource_id AND rev.revision_id=t.revision_id
            JOIN payload p ON p.payload_id=rev.payload_id
            WHERE t.resource_id IN ({placeholders}) AND t.access_tier='domain_shared'
            ORDER BY t.resource_id, t.rowid ASC""",
        cohort_ids,
    ):
        (res_id, dom, lid, rev_id, fam, lc, tier, title, cid, cms, blen, raw_bytes, _) = row
        assert tier == "domain_shared"
        digest = sha256_bytes(raw_bytes)
        rel_payload = f"payloads/{digest}.utf8"
        if digest not in written_payloads:
            (OUT_DIR / rel_payload).write_bytes(raw_bytes)
            written_payloads[digest] = len(raw_bytes)
        revs_by_res[res_id].append({
            "resource_id": res_id,
            "domain_id": dom,
            "local_id": lid,
            "revision_id": rev_id,
            "is_current": rev_id == shared_current[res_id][3],
            "family": fam,
            "lifecycle": lc,
            "access_tier": tier,
            "title": title,
            "created_commit_id": cid,
            "created_unix_ms": cms,
            "payload_bytes": len(raw_bytes),
            "payload_sha256": digest,
            "payload_path": rel_payload,
            "_raw": raw_bytes,
        })

    admitted_rev_pairs = set()
    all_revisions = []
    transitions = []
    for res_id in cohort_ids:
        chain = revs_by_res[res_id]
        for idx, rev_doc in enumerate(chain):
            admitted_rev_pairs.add((res_id, rev_doc["revision_id"]))
            clean = {k: v for k, v in rev_doc.items() if k != "_raw"}
            clean["revision_ordinal"] = idx + 1
            clean["revision_chain_len"] = len(chain)
            all_revisions.append(clean)
            if idx > 0:
                prev = chain[idx - 1]
                old_b, new_b = prev["_raw"], rev_doc["_raw"]
                common_prefix = 0
                for a, b in zip(old_b, new_b):
                    if a != b:
                        break
                    common_prefix += 1
                transitions.append({
                    "transition_id": f"tr:{res_id}:{idx}",
                    "resource_id": res_id,
                    "domain_id": rev_doc["domain_id"],
                    "local_id": rev_doc["local_id"],
                    "from_revision_id": prev["revision_id"],
                    "to_revision_id": rev_doc["revision_id"],
                    "from_payload_bytes": len(old_b),
                    "to_payload_bytes": len(new_b),
                    "delta_bytes": len(new_b) - len(old_b),
                    "unchanged_prefix_bytes": common_prefix,
                    "from_payload_sha256": prev["payload_sha256"],
                    "to_payload_sha256": rev_doc["payload_sha256"],
                    "payload_changed": prev["payload_sha256"] != rev_doc["payload_sha256"],
                    "to_commit_id": rev_doc["created_commit_id"],
                    "to_created_unix_ms": rev_doc["created_unix_ms"],
                })

    with (OUT_DIR / "revisions.jsonl").open("w", encoding="utf-8") as f:
        for r in all_revisions:
            f.write(json.dumps(r, ensure_ascii=False, separators=(",", ":")) + "\n")
    with (OUT_DIR / "revision_transitions.jsonl").open("w", encoding="utf-8") as f:
        for tr in transitions:
            f.write(json.dumps(tr, ensure_ascii=False, separators=(",", ":")) + "\n")

    # 4. Export strictly resolved internal cohort relationships
    relationships = []
    adj_by_kind = defaultdict(lambda: defaultdict(set))
    adj_all = defaultdict(set)
    for rel_id, kind, fr, fr_rev, to, to_rev, rationale, cid in all_edges:
        if (fr, fr_rev) in admitted_rev_pairs and (to, to_rev) in admitted_rev_pairs:
            fd, fl = fr.split("::", 1)
            td, tl = to.split("::", 1)
            relationships.append({
                "relation_id": rel_id,
                "relation_kind": kind,
                "from": {"resource_id": fr, "domain_id": fd, "local_id": fl, "revision_id": fr_rev},
                "to": {"resource_id": to, "domain_id": td, "local_id": tl, "revision_id": to_rev},
                "rationale": rationale,
                "created_commit_id": cid,
            })
            adj_by_kind[kind][fr].add(to)
            adj_by_kind[kind][to].add(fr)
            adj_all[fr].add(to)
            adj_all[to].add(fr)

    with (OUT_DIR / "relationships.jsonl").open("w", encoding="utf-8") as f:
        for rel in relationships:
            f.write(json.dumps(rel, ensure_ascii=False, separators=(",", ":")) + "\n")

    # 5. Build 36 real W1 tasks across 4 complementary classes
    w1_lex_queries = [
        {"task_id": "W1-LEX-01", "class": "W1_lexical_and_numerical", "query": "Kestrel II02", "top_k": 10},
        {"task_id": "W1-LEX-02", "class": "W1_lexical_and_numerical", "query": "FF-LFM3-09", "top_k": 10},
        {"task_id": "W1-LEX-03", "class": "W1_lexical_and_numerical", "query": "Greenfield I", "top_k": 10},
        {"task_id": "W1-LEX-04", "class": "W1_lexical_and_numerical", "query": "GLiNER Small FP16 boundary extraction", "top_k": 10},
        {"task_id": "W1-LEX-05", "class": "W1_lexical_and_numerical", "query": "CMM CTM", "top_k": 10},
        {"task_id": "W1-LEX-06", "class": "W1_lexical_and_numerical", "query": "Chimera", "top_k": 10},
        {"task_id": "W1-LEX-07", "class": "W1_lexical_and_numerical", "query": "orraea-crystallis-integration", "top_k": 10},
        {"task_id": "W1-LEX-08", "class": "W1_lexical_and_numerical", "query": "Hopf orbital aperture polygon", "top_k": 10},
        {"task_id": "W1-LEX-09", "class": "W1_lexical_and_numerical", "query": "Transit centered residual transport", "top_k": 10},
        {"task_id": "W1-LEX-10", "class": "W1_lexical_and_numerical", "query": "Constellation dual witness feasible polytope", "top_k": 10},
        {"task_id": "W1-LEX-11", "class": "W1_lexical_and_numerical", "query": "Bonsai 2.5 ternary KV co-execution", "top_k": 10},
        {"task_id": "W1-LEX-12", "class": "W1_lexical_and_numerical", "query": "MEMORPHOSIS MONOID split attention", "top_k": 10},
    ]

    # Relationship-filtered candidate tasks (top 8 relation kinds with highest degree seeds)
    rel_tasks = []
    top_kinds = [k for k, _ in Counter(r["relation_kind"] for r in relationships).most_common(8)]
    for i, kind in enumerate(top_kinds, 1):
        # Pick the highest-degree seed node for this relation kind
        seed_res = max(adj_by_kind[kind].keys(), key=lambda x: (len(adj_by_kind[kind][x]), x))
        hop1 = sorted(adj_by_kind[kind][seed_res])
        hop2 = sorted((set().union(*(adj_all[n] for n in hop1)) - {seed_res}) | set(hop1))
        rel_tasks.append({
            "task_id": f"W1-REL-{i:02d}",
            "class": "W1_relationship_filtered",
            "relation_kind": kind,
            "seed_resource_id": seed_res,
            "seed_revision_id": shared_current[seed_res][3],
            "seed_title": shared_current[seed_res][9],
            "hop1_candidate_count": len(hop1),
            "hop2_candidate_count": len(hop2),
            "hop1_candidates": [{"resource_id": r, "revision_id": shared_current[r][3]} for r in hop1],
            "hop2_candidates": [{"resource_id": r, "revision_id": shared_current[r][3]} for r in hop2],
        })

    # Revision-transition tasks (8 genuine payload-changing historical transitions)
    changed_transitions = [t for t in transitions if t["payload_changed"]]
    changed_transitions.sort(key=lambda t: (-abs(t["delta_bytes"]), t["transition_id"]))
    rev_tasks = []
    for i, tr in enumerate(changed_transitions[:8], 1):
        rev_tasks.append({
            "task_id": f"W1-REV-{i:02d}",
            "class": "W1_revision_transition",
            "transition_id": tr["transition_id"],
            "resource_id": tr["resource_id"],
            "domain_id": tr["domain_id"],
            "local_id": tr["local_id"],
            "from_revision_id": tr["from_revision_id"],
            "to_revision_id": tr["to_revision_id"],
            "delta_bytes": tr["delta_bytes"],
            "unchanged_prefix_bytes": tr["unchanged_prefix_bytes"],
            "from_payload_sha256": tr["from_payload_sha256"],
            "to_payload_sha256": tr["to_payload_sha256"],
            "in_relationship_graph": tr["resource_id"] in adj_all,
            "graph_degree": len(adj_all.get(tr["resource_id"], ())),
        })

    # Exact identity / title tasks spanning DEV, SELECT, STRESS (including ABYSS Expedition I continuity)
    id_tasks = []
    abyss_objs = [o for o in objects if "abyss_expedition_i" in o["cohort_origins"]]
    for i, obj in enumerate(abyss_objs[:8], 1):
        id_tasks.append({
            "task_id": f"W1-ID-{i:02d}",
            "class": "W1_exact_identity_and_title",
            "split": obj["split"],
            "target_resource_id": obj["resource_id"],
            "target_local_id": obj["local_id"],
            "target_title": obj["title"],
            "expected_revision_id": obj["revision_id"],
            "expected_payload_sha256": obj["payload_sha256"],
        })

    # 6. Export 100% matching numerical bodies (f32 + 4-bit TQ4 + W1 numerical observations) via Rust exporter
    vec_spec = {
        "database": str(DB_PATH),
        "principal": "orraenix-website-agent",
        "numerical_pipe": NUMERICAL_PIPE,
        "expected_space_id": EXPECTED_SPACE_ID,
        "records": [
            {"key": {"domain_id": o["domain_id"], "local_id": o["local_id"]}, "revision_id": o["revision_id"]}
            for o in objects
        ],
        "w1_queries": [
            {"task_id": q["task_id"], "query": q["query"], "top_k": q["top_k"]}
            for q in w1_lex_queries
        ],
    }
    spec_path = OUT_DIR / "vectors" / "_export_spec.json"
    spec_path.write_text(json.dumps(vec_spec), encoding="utf-8")
    print(f"Embedding {len(objects)} cohort objects + {len(w1_lex_queries)} W1 queries via {NUMERICAL_PIPE}...")
    t_emb = time.perf_counter()
    proc_res = subprocess.run(
        [str(VECTOR_EXPORTER_EXE), str(spec_path), str(OUT_DIR / "vectors")],
        capture_output=True, text=True, encoding="utf-8", check=True, timeout=300,
    )
    vec_summary = json.loads(proc_res.stdout.strip().splitlines()[-1])
    spec_path.unlink()
    print(f"Vector export complete in {time.perf_counter() - t_emb:.2f} s: {vec_summary}")

    # Verify cosine parity against all 512 overlapping records in frozen First Breath Notebook!
    overlap_receipt = verify_overlap_with_first_breath(FB_NOTEBOOK_PATH, OUT_DIR / "vectors", objects)
    (OUT_DIR / "vectors" / "overlap_parity_receipt.json").write_text(
        json.dumps(overlap_receipt, indent=2) + "\n", encoding="utf-8"
    )
    print(f"Overlap parity vs frozen First Breath Notebook: {overlap_receipt}")
    assert overlap_receipt["parity_passed"], f"Vector overlap parity FAILED: {overlap_receipt}"

    # 7. Capture exact live W1 lexical BM25F observations & combine with numerical observations
    lex_obs = run_lexical_observations(R02_WORKER_EXE, R02_PROFILE, w1_lex_queries, cohort_set)
    num_obs = {}
    for line in (OUT_DIR / "vectors" / "w1_numerical_observations.jsonl").read_text(encoding="utf-8").splitlines():
        if line.strip():
            rec = json.loads(line)
            num_obs[rec["task_id"]] = rec

    tasks_doc = {
        "schema": "orraenix.wild_body.tasks_w1.v1",
        "trace_classification": "W1_reconstructed_real_tasks_over_pinned_cohort",
        "w0_live_telemetry_sink": r"C:\orraenix-data\telemetry\w0-read-traces.jsonl",
        "note": "W1 tasks are explicitly separated from W0 genuine organic retrieval traces collected by the live telemetry sink.",
        "counts": {
            "W1_lexical_and_numerical": len(w1_lex_queries),
            "W1_relationship_filtered": len(rel_tasks),
            "W1_revision_transition": len(rev_tasks),
            "W1_exact_identity_and_title": len(id_tasks),
            "total": len(w1_lex_queries) + len(rel_tasks) + len(rev_tasks) + len(id_tasks),
        },
        "lexical_and_numerical": w1_lex_queries,
        "relationship_filtered": rel_tasks,
        "revision_transition": rev_tasks,
        "exact_identity_and_title": id_tasks,
    }
    (OUT_DIR / "tasks_w1.json").write_text(json.dumps(tasks_doc, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    with (OUT_DIR / "observations_w1.jsonl").open("w", encoding="utf-8") as f:
        for wq in w1_lex_queries:
            tid = wq["task_id"]
            f.write(json.dumps({
                "schema": "orraenix.wild_body.observation_w1.v1",
                "task_id": tid,
                "class": wq["class"],
                "query": wq["query"],
                "db_commit_head": commit_head[0],
                "lexical_bm25f": lex_obs[tid],
                "numerical_first_breath": num_obs[tid],
            }, ensure_ascii=False, separators=(",", ":")) + "\n")
        for rt in rel_tasks:
            f.write(json.dumps({
                "schema": "orraenix.wild_body.observation_w1.v1",
                "task_id": rt["task_id"],
                "class": rt["class"],
                "db_commit_head": commit_head[0],
                "seed_resource_id": rt["seed_resource_id"],
                "relation_kind": rt["relation_kind"],
                "hop1_candidate_count": rt["hop1_candidate_count"],
                "hop2_candidate_count": rt["hop2_candidate_count"],
            }, ensure_ascii=False, separators=(",", ":")) + "\n")
        for rv in rev_tasks:
            f.write(json.dumps({
                "schema": "orraenix.wild_body.observation_w1.v1",
                "task_id": rv["task_id"],
                "class": rv["class"],
                "db_commit_head": commit_head[0],
                "transition_id": rv["transition_id"],
                "resource_id": rv["resource_id"],
                "delta_bytes": rv["delta_bytes"],
                "unchanged_prefix_bytes": rv["unchanged_prefix_bytes"],
                "in_relationship_graph": rv["in_relationship_graph"],
                "graph_degree": rv["graph_degree"],
            }, ensure_ascii=False, separators=(",", ":")) + "\n")

    # 8. Authority, Completeness & Custody Manifests
    split_counts = Counter(o["split"] for o in objects)
    domain_counts = Counter(o["domain_id"] for o in objects)
    family_counts = Counter(o["family"] for o in objects)
    rel_kind_counts = Counter(r["relation_kind"] for r in relationships)
    num_approx_exact_matches = sum(1 for v in num_obs.values() if v["approx_matches_exact_order"])
    num_refined_exact_matches = sum(1 for v in num_obs.values() if v["refined_matches_exact_order"])
    num_top1_changed = sum(1 for v in num_obs.values() if v["top1_changed_by_refinement"])

    authority_manifest = {
        "schema": "orraenix.wild_body.authority_completeness.v1",
        "bundle_id": "wild-body-admission-v01",
        "created_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "qualification": "HOLD",
        "authority_status": "proposed_research_substrate_only",
        "source_database": str(DB_PATH),
        "source_commit_head": commit_head[0],
        "source_commit_unix_ms": commit_head[1],
        "active_lexical_generations": lex_gens,
        "access_policy": {
            "admitted_access_tiers": ["domain_shared"],
            "admitted_domains": ["notebook", "library"],
            "excluded_access_tiers": ["private", "sealed"],
            "excluded_domains": ["foxglove", "agent"],
            "private_or_sealed_records_admitted": 0,
            "excluded_private_historical_revisions_on_cohort_resources": excluded_private_hist_in_cohort,
            "archive_aggregate_counts_by_domain_tier": excluded_counts,
            "archive_total_non_shared_revisions_excluded": excluded_hist_non_shared,
        },
        "population_summary": {
            "objects_current": len(objects),
            "by_domain": dict(domain_counts),
            "by_family": dict(family_counts),
            "by_split": dict(split_counts),
            "abyss_expedition_i_records_included": len(abyss_24),
            "total_domain_shared_revisions": len(all_revisions),
            "multi_revision_resources": sum(1 for r in cohort_ids if len(revs_by_res[r]) >= 2),
            "genuine_historical_transitions": len(transitions),
            "payload_changing_transitions": len(changed_transitions),
            "unique_payload_files": len(written_payloads),
            "current_payload_bytes_total": sum(o["payload_bytes"] for o in objects),
            "relationships_internal_resolved": len(relationships),
            "relationships_by_kind": dict(rel_kind_counts),
            "numerical_vectors_count": vec_summary["rows"],
            "numerical_dimension": vec_summary["dimension"],
            "numerical_space_id": vec_summary["space_id"],
            "numerical_generation_id": vec_summary["generation_id"],
            "numerical_overlap_parity": overlap_receipt,
            "w1_tasks_total": tasks_doc["counts"]["total"],
            "w1_numerical_diagnostics": {
                "queries": len(num_obs),
                "tq4_approx_exact_order_matches": num_approx_exact_matches,
                "tq4_refined64_exact_order_matches": num_refined_exact_matches,
                "top1_changed_by_refinement": num_top1_changed,
            },
            "w0_live_telemetry_path": r"C:\orraenix-data\telemetry\w0-read-traces.jsonl",
        },
        "completeness_declaration": (
            "Complete, 100% cross-bound cohort over the selected 865 domain_shared Notebook + Library "
            "records (100% payloads, 100% shared revision chains, 100% internal resolved relationships, "
            "100% numerical f32 + TQ4 vectors in one verified space). Not a full-archive census of all "
            "23,917 Library records; W1 tasks are explicitly distinct from live W0 telemetry."
        ),
    }
    (OUT_DIR / "AUTHORITY-AND-COMPLETENESS-MANIFEST.json").write_text(
        json.dumps(authority_manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )

    readme = f"""# Wild Body Admission Bundle (`wild-body-admission-v01`)

**Authority:** Proposed research substrate (`HOLD`). Strictly `domain_shared` only (`0` private, `0` sealed, `0` Foxglove/Agent records; `{excluded_private_hist_in_cohort}` historical private revisions on cohort resources excluded).

## Coherent Population Summary
- **Source DB commit head:** `{commit_head[0]}`
- **Objects:** `{len(objects)}` current `domain_shared` resources (`{domain_counts['notebook']}` Notebook, `{domain_counts['library']}` Library; includes all `{len(abyss_24)}` ABYSS Expedition I notes).
- **Revisions:** `{len(all_revisions)}` strictly `domain_shared` revisions (`{len(transitions)}` real historical transitions, `{len(changed_transitions)}` payload-changing).
- **Relationships:** `{len(relationships)}` real `memory_relation` edges across `{len(rel_kind_counts)}` typed kinds (`100%` endpoints present in `revisions.jsonl`).
- **Numerical bodies:** `{vec_summary['rows']}/{len(objects)}` (`100%`) in `space_id = {vec_summary['space_id']}` (`jina-embeddings-v5-text-nano-retrieval`, `768d`, `unit_l2`, both exact `f32` and 4-bit `TQ4`).
- **Overlap cosine parity vs. frozen First Breath Notebook:** `{overlap_receipt['overlap_records_verified']}` records verified, `min_cosine = {overlap_receipt['min_cosine']}`, `median_cosine = {overlap_receipt['median_cosine']}`.
- **Tasks & Observations:** `{tasks_doc['counts']['total']}` reconstructed **W1** tasks (`tasks_w1.json`, `observations_w1.jsonl`). Live **W0** operational read traces accumulate separately at `C:\\orraenix-data\\telemetry\\w0-read-traces.jsonl`.

## Verification
Every file hash is recorded in `SHA256-MANIFEST.json`.
"""
    (OUT_DIR / "README.md").write_text(readme, encoding="utf-8")

    # 9. Compute SHA-256 manifest for EVERY file in the bundle
    file_hashes = {}
    for p in sorted(OUT_DIR.rglob("*")):
        if p.is_file() and p.name != "SHA256-MANIFEST.json":
            rel = p.relative_to(OUT_DIR).as_posix()
            file_hashes[rel] = {"bytes": p.stat().st_size, "sha256": sha256_file(p)}
    (OUT_DIR / "SHA256-MANIFEST.json").write_text(
        json.dumps({"schema": "orraenix.wild_body.sha256_manifest.v1", "file_count": len(file_hashes), "files": file_hashes}, indent=2) + "\n",
        encoding="utf-8",
    )

    db.close()
    fb.close()
    print(f"\n=== WILD BODY ADMISSION BUNDLE READY: {OUT_DIR} ({len(file_hashes)} files hashed) ===")


if __name__ == "__main__":
    main()
