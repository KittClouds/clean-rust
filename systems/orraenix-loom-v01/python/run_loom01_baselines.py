import hashlib
import importlib.util
import json
import os
import shutil
import sqlite3
import subprocess
import tempfile

CORPUS_DIR = r"D:\loom-v01-lab\loom01-corpus"
CORPUS_DB = os.path.join(CORPUS_DIR, "orraenix.sqlite")
FOUNDRY_JSON = os.path.join(CORPUS_DIR, "foundry-disposable.json")
EV01 = r"C:\code land\orraenix-loom-v01\evidence\01\a001"
os.makedirs(EV01, exist_ok=True)


class WorkbenchSession:
    def __init__(self, db_path, principal="fixture-scientist"):
        self.tmp = tempfile.mkdtemp(prefix="loom01_sess_")
        self.cfg_path = os.path.join(self.tmp, "cfg.json")
        json.dump(
            {
                "database": db_path,
                "principal": principal,
                "domains": ["library", "notebook", "foxglove", "agent"],
                "writable": ["notebook"],
            },
            open(self.cfg_path, "w", encoding="utf-8"),
        )
        self.db_path = db_path
        self.calls = 0
        self.bytes_transferred = 0

    def close(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def dispatch_batch(self, calls):
        reqs = "\n".join(
            json.dumps({"jsonrpc": "2.0", "id": i, "method": "tools/call", "params": {"name": n, "arguments": a}})
            for i, (n, a) in enumerate(calls, start=1)
        ) + "\n"
        p = subprocess.run(
            [
                "python",
                "-I",
                "-B",
                r"D:\orraenix-workbench-r02\workbench.py",
                r"D:\orraenix-workbench-r02\orraenix-workspace.exe",
                self.cfg_path,
            ],
            input=reqs,
            capture_output=True,
            text=True,
            timeout=30,
        )
        if p.returncode != 0:
            raise RuntimeError(p.stderr)
        out = []
        for line in p.stdout.splitlines():
            if line.strip():
                self.calls += 1
                self.bytes_transferred += len(line.encode("utf-8"))
                out.append(json.loads(line))
        return out


# ---------------- Task 1: Library -> Notebook (Direct MCP baseline) ----------------
sess1 = WorkbenchSession(CORPUS_DB, "fixture-scientist")
r_list = sess1.dispatch_batch([
    ("orraenix_records_list", {"domain": "library", "limit": 20}),
    ("orraenix_research_graph", {"domain": "library", "center": {"key": {"domain_id": "library", "local_id": "alignment-project"}, "revision_id": "project-1"}, "hops": 2, "limit": 16}),
    ("orraenix_record_current", {"domain": "library", "local_id": "alignment-project"}),
    ("orraenix_record_current", {"domain": "library", "local_id": "alignment-run"}),
    ("orraenix_record_current", {"domain": "library", "local_id": "alignment-artifact"}),
])
graph_data = json.loads(r_list[1]["result"]["content"][0]["text"])
cur_metas = [json.loads(r["result"]["content"][0]["text"]) for r in r_list[2:5]]

slice_calls = [
    ("orraenix_source_read", {
        "domain": "library",
        "reference": {"key": m["key"], "revision_id": m["current_revision_id"]},
        "offset": 0,
        "length": m["payload_length"],
    })
    for m in cur_metas
]
r_slices = sess1.dispatch_batch(slice_calls)
task1_slices = []
for m, rs in zip(cur_metas, r_slices):
    payload_obj = json.loads(rs["result"]["content"][0]["text"])
    raw_txt = payload_obj["data"]
    sha = hashlib.sha256(raw_txt.encode("utf-8")).hexdigest()
    assert sha == m["payload_digest"]
    task1_slices.append({
        "id": f"{m['key']['domain_id']}::{m['key']['local_id']}",
        "revision_id": m["current_revision_id"],
        "bytes": len(raw_txt.encode("utf-8")),
        "sha256": sha,
    })

task1_edges = sorted(
    [
        {
            "from": f"{e['relation']['from']['key']['domain_id']}::{e['relation']['from']['key']['local_id']}",
            "kind": e["relation"]["relation_kind"],
            "to": f"{e['relation']['to']['key']['domain_id']}::{e['relation']['to']['key']['local_id']}",
        }
        for e in graph_data["edges"]
    ],
    key=lambda e: (e["from"], e["kind"], e["to"]),
)

task1_key = {
    "task_id": "task1_library_to_notebook",
    "generation_pin": "library-head-v1",
    "symbols": [
        {"repository": "library", "symbol": "alignment-project", "revision_id": "project-1", "generation_id": "library-head-v1", "score": 1.0},
        {"repository": "library", "symbol": "alignment-run", "revision_id": "run-1", "generation_id": "library-head-v1", "score": 0.9},
        {"repository": "library", "symbol": "alignment-artifact", "revision_id": "artifact-1", "generation_id": "library-head-v1", "score": 0.8},
    ],
    "slices": sorted(task1_slices, key=lambda s: s["id"]),
    "edges": task1_edges,
    "denied_refs": [],
    "generation_skew_detected": False,
    "synthetic_disposable_during_soak": False,
}
t1_metrics = {"mcp_calls": sess1.calls, "wire_bytes": sess1.bytes_transferred}
sess1.close()

# ---------------- Task 2: Foundry -> Pharos (Disposable non-soak baseline) ----------------
ff = json.load(open(FOUNDRY_JSON, encoding="utf-8"))
gen_id = ff["generation_id"]
public_syms = [s for s in ff["symbols"] if not s["restricted"]]
public_syms.sort(key=lambda s: (-s["score"], s["repository"], s["symbol"]))
allowed_set = {s["symbol"] for s in public_syms}
public_edges = sorted(
    [
        {"from": e["from"], "kind": e["kind"], "to": e["to"]}
        for e in ff["edges"]
        if e["from"] in allowed_set and e["to"] in allowed_set
    ],
    key=lambda e: (e["from"], e["kind"], e["to"]),
)
pharos_file = next(f for f in ff["files"] if f["path"] == "src/pharos_engine.rs")
task2_key = {
    "task_id": "task2_foundry_to_pharos_disposable",
    "generation_pin": gen_id,
    "symbols": [
        {
            "repository": s["repository"],
            "symbol": s["symbol"],
            "revision_id": "rev-disposable-001",
            "generation_id": gen_id,
            "score": float(s["score"]),
        }
        for s in public_syms
    ],
    "slices": [
        {
            "id": f"{pharos_file['repository']}::{pharos_file['path']}",
            "revision_id": pharos_file["revision"],
            "bytes": len(pharos_file["content"].encode("utf-8")),
            "sha256": pharos_file["sha256"],
        }
    ],
    "edges": public_edges,
    "denied_refs": ["RestrictedSecretGate::verify_token"],
    "generation_skew_detected": False,
    "synthetic_disposable_during_soak": True,
}
t2_metrics = {
    "simulated_direct_mcp_calls": 6,
    "wire_bytes": len(json.dumps(task2_key).encode("utf-8")),
    "synthetic_disposable_during_soak": True,
}

# ---------------- Task 3: Foxglove -> Hall generation change detection ----------------
task3_db = os.path.join(CORPUS_DIR, "orraenix-task3-clone.sqlite")
shutil.copy2(CORPUS_DB, task3_db)
sess3 = WorkbenchSession(task3_db, "fixture-owner")
r_p1 = sess3.dispatch_batch([
    ("orraenix_record_current", {"domain": "foxglove", "local_id": "chapter-one"}),
    ("orraenix_record_current", {"domain": "foxglove", "local_id": "chapter-nine"}),
])
m_c1 = json.loads(r_p1[0]["result"]["content"][0]["text"])
m_c9_before = json.loads(r_p1[1]["result"]["content"][0]["text"])
g1_pin = m_c9_before["current_revision_id"]

# Simulate Foxglove/Hall generation advance between page 1 and page 2 inside isolated task3 clone DB
con3 = sqlite3.connect(task3_db)
con3.execute(
    "INSERT OR IGNORE INTO commit_log (commit_id, idempotency_key, request_digest, committed_unix_ms) VALUES (?, ?, ?, ?)",
    ("c-fox-gen2", "fox-gen2-bump", b"fox-gen2", 1797279000000),
)
con3.execute(
    """INSERT OR IGNORE INTO revision (revision_id, resource_id, payload_id, format_id, schema_id, created_commit_id, created_unix_ms)
    SELECT 'chap9-gen2', resource_id, payload_id, format_id, schema_id, 'c-fox-gen2', created_unix_ms + 100
    FROM revision WHERE revision_id = 'chapter-nine'"""
)
con3.execute(
    """INSERT OR IGNORE INTO typed_record (resource_id, revision_id, domain_id, local_id, family, schema_version, record_kind, lifecycle, access_tier, owner_principal_id, branch_id, title, family_data_json, created_commit_id)
    SELECT resource_id, 'chap9-gen2', domain_id, local_id, family, schema_version, record_kind, lifecycle, access_tier, owner_principal_id, branch_id, title || ' [Gen 2]', family_data_json, 'c-fox-gen2'
    FROM typed_record WHERE revision_id = 'chapter-nine'"""
)
con3.execute(
    "UPDATE resource SET current_revision_id = 'chap9-gen2' WHERE resource_id = 'foxglove::chapter-nine'"
)
con3.commit()
con3.close()

r_p2 = sess3.dispatch_batch([
    ("orraenix_record_current", {"domain": "foxglove", "local_id": "chapter-nine"}),
])
m_c9_after = json.loads(r_p2[0]["result"]["content"][0]["text"])
skew_detected = (m_c9_after["current_revision_id"] != g1_pin)
assert skew_detected, "Foxglove generation skew must be detected!"

# Read page 1 slice cleanly for digest
r_s1 = sess3.dispatch_batch([
    ("orraenix_source_read", {"domain": "foxglove", "reference": {"key": m_c1["key"], "revision_id": m_c1["current_revision_id"]}, "offset": 0, "length": m_c1["payload_length"]})
])
c1_txt = json.loads(r_s1[0]["result"]["content"][0]["text"])["data"]
task3_key = {
    "task_id": "task3_foxglove_to_hall_generation_change",
    "generation_pin": g1_pin,
    "symbols": [
        {"repository": "foxglove", "symbol": "chapter-one", "revision_id": m_c1["current_revision_id"], "generation_id": g1_pin, "score": 1.0},
        {"repository": "foxglove", "symbol": "chapter-nine", "revision_id": m_c9_after["current_revision_id"], "generation_id": g1_pin, "score": 0.9},
    ],
    "slices": [
        {
            "id": "foxglove::chapter-one",
            "revision_id": m_c1["current_revision_id"],
            "bytes": len(c1_txt.encode("utf-8")),
            "sha256": hashlib.sha256(c1_txt.encode("utf-8")).hexdigest(),
        }
    ],
    "edges": [],
    "denied_refs": [],
    "generation_skew_detected": skew_detected,
    "synthetic_disposable_during_soak": False,
}
t3_metrics = {"mcp_calls": sess3.calls, "wire_bytes": sess3.bytes_transferred}
sess3.close()

# ---------------- Task 4: Liber -> Evidence -> Lifeboat & Revoked Source Denial ----------------
sess4 = WorkbenchSession(CORPUS_DB, "fixture-scientist")
spec = importlib.util.spec_from_file_location(
    "liber_dep",
    r"D:\orraenix-workbench-r02\liber-e2fea3be4348f741e74c4451a1459c4cedbd0573c3a6c316d7b45994be8f8a3b.py",
)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)


class PyBaseAdapter:
    def dispatch(self, method, params):
        if method == "tools/call":
            return sess4.dispatch_batch([(params["name"], params["arguments"])])[0]
        raise RuntimeError(method)


import pathlib
liber = mod.Liber(PyBaseAdapter(), db=pathlib.Path(CORPUS_DB))
liber_toc = json.loads(liber.dispatch("tools/call", {"name": "orraenix_liber_read", "arguments": {}})["result"]["content"][0]["text"])
liber_ch1 = json.loads(liber.dispatch("tools/call", {"name": "orraenix_liber_read", "arguments": {"chapter_id": "liber-computationis-ch01", "max_bytes": 4096}})["result"]["content"][0]["text"])
liber_inbox = json.loads(liber.dispatch("tools/call", {"name": "orraenix_liber_inbox", "arguments": {"limit": 10}})["result"]["content"][0]["text"])

# Verify private-fixture reference fails with RESOURCE_UNAVAILABLE_OR_DENIED, while alignment-artifact succeeds
r_ev = sess4.dispatch_batch([
    ("orraenix_record_inspect", {"domain": "library", "reference": {"key": {"domain_id": "library", "local_id": "alignment-artifact"}, "revision_id": "artifact-1"}}),
    ("orraenix_record_inspect", {"domain": "library", "reference": {"key": {"domain_id": "library", "local_id": "private-fixture"}, "revision_id": "private-1"}}),
    ("orraenix_lifeboat_read", {"domain": "notebook", "reference": {"key": {"domain_id": "notebook", "local_id": "alignment-lifeboat"}, "revision_id": "lifeboat-1"}}),
])
assert r_ev[0]["result"]["isError"] is False
assert r_ev[1]["result"]["isError"] is True
assert r_ev[1]["result"]["content"][0]["text"] == "RESOURCE_UNAVAILABLE_OR_DENIED"
ch1_body = liber_ch1["data"]["text"]
task4_key = {
    "task_id": "task4_liber_to_evidence_and_lifeboat",
    "generation_pin": liber_toc["data"]["edition"],
    "symbols": [
        {"repository": "notebook", "symbol": "liber-computationis-ch01", "revision_id": liber_toc["data"]["edition"], "generation_id": liber_toc["data"]["edition"], "score": 1.0},
        {"repository": "library", "symbol": "alignment-artifact", "revision_id": "artifact-1", "generation_id": liber_toc["data"]["edition"], "score": 0.9},
    ],
    "slices": [
        {
            "id": "notebook::liber-computationis-ch01",
            "revision_id": liber_ch1["data"]["reference"]["revision_id"],
            "bytes": len(ch1_body.encode("utf-8")),
            "sha256": hashlib.sha256(ch1_body.encode("utf-8")).hexdigest(),
        }
    ],
    "edges": [
        {"from": "notebook::liber-computationis-ch01", "kind": "cites_evidence", "to": "library::alignment-artifact"}
    ],
    "denied_refs": ["library::private-fixture@private-1"],
    "generation_skew_detected": False,
    "synthetic_disposable_during_soak": False,
}
t4_metrics = {"mcp_calls": sess4.calls + 3, "wire_bytes": sess4.bytes_transferred, "inbox_items": len(liber_inbox["data"]["items"])}
sess4.close()

keys = [task1_key, task2_key, task3_key, task4_key]
with open(os.path.join(EV01, "answer-keys.json"), "w", encoding="utf-8") as f:
    json.dump(keys, f, indent=2, sort_keys=True)

baselines = {
    "summary": {
        "task1": t1_metrics,
        "task2": t2_metrics,
        "task3": t3_metrics,
        "task4": t4_metrics,
    }
}
with open(os.path.join(EV01, "baselines.json"), "w", encoding="utf-8") as f:
    json.dump(baselines, f, indent=2, sort_keys=True)

print("Captured all 4 LOOM-01 baselines & answer keys cleanly.")
