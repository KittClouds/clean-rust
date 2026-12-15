import hashlib
import json
import os
import shutil
import sqlite3
import subprocess
import tempfile

SRC_DB = r"D:\loom-v01-lab\loom00-fixture\orraenix.sqlite"
CORPUS_DIR = r"D:\loom-v01-lab\loom01-corpus"
CORPUS_DB = os.path.join(CORPUS_DIR, "orraenix.sqlite")
FOUNDRY_JSON = os.path.join(CORPUS_DIR, "foundry-disposable.json")
EVIDENCE_DIR = r"C:\code land\orraenix-loom-v01\evidence\01\a001"

os.makedirs(CORPUS_DIR, exist_ok=True)
os.makedirs(EVIDENCE_DIR, exist_ok=True)
shutil.copy2(SRC_DB, CORPUS_DB)

# Add principals cleanly to disposable DB while keeping existing fixture principals
con = sqlite3.connect(CORPUS_DB)
for pid, kind, commit_id in [
    ("orraenix-website-agent", "human", "loom-seed-principals"),
    ("orraenix-gemini-agent", "human", "loom-seed-principals"),
    ("loom-restricted-agent", "human", "loom-seed-principals"),
]:
    con.execute(
        "INSERT OR IGNORE INTO principal (principal_id, principal_kind, created_commit_id) VALUES (?, ?, ?)",
        (pid, kind, commit_id),
    )

# Add cross-domain grants for website-agent & gemini-agent; intentionally NO grant for loom-restricted-agent
for gid, src_dom, dst_dom, pid, perm in [
    ("loom-web-read", "notebook", "library", "orraenix-website-agent", "read_content"),
    ("loom-web-write", "notebook", "library", "orraenix-website-agent", "write_reference"),
    ("loom-gem-read", "notebook", "library", "orraenix-gemini-agent", "read_content"),
    ("loom-gem-write", "notebook", "library", "orraenix-gemini-agent", "write_reference"),
]:
    con.execute(
        """INSERT OR IGNORE INTO cross_domain_grant_event
        (grant_id, source_domain_id, target_domain_id, principal_id, permission, active, actor_principal_id, created_commit_id)
        VALUES (?, ?, ?, ?, ?, 1, 'fixture-owner', 'loom-seed-grants')""",
        (gid, src_dom, dst_dom, pid, perm),
    )

# Add domain membership events for website-agent & gemini-agent (and NO library membership for loom-restricted-agent!)
for pid, prefix in [
    ("orraenix-website-agent", "web"),
    ("orraenix-gemini-agent", "gem"),
]:
    for dom, scopes_json in [
        ("library", '["library:read"]'),
        ("notebook", '["notebook:read","notebook:write"]'),
        ("foxglove", '["foxglove:read"]'),
        ("agent", '["agent:read"]'),
    ]:
        con.execute(
            """INSERT OR IGNORE INTO membership_event
            (event_id, domain_id, principal_id, role, scopes_json, active, actor_principal_id, created_commit_id)
            VALUES (?, ?, ?, 'editor', ?, 1, 'fixture-owner', 'loom-seed-memberships')""",
            (f"loom-{prefix}-{dom}", dom, pid, scopes_json),
        )

# Seed domain_shared records owned by orraenix-website-agent so restricted agent can only see public items while private remains hidden
# Also add a clean Library research doc owned by fixture-owner that discusses deterministic FST + Pharos alignment for Task 1 tie/score tests
con.commit()
con.close()

# Helper to drive deployed R02 adapter against CORPUS_DB
def run_workbench(principal, calls, domains=None, writable=None):
    tmp = tempfile.mkdtemp(prefix="loom01_seed_")
    cfg_path = os.path.join(tmp, "cfg.json")
    json.dump(
        {
            "database": CORPUS_DB,
            "principal": principal,
            "domains": domains or ["library", "notebook", "foxglove", "agent"],
            "writable": writable if writable is not None else ["notebook"],
        },
        open(cfg_path, "w", encoding="utf-8"),
    )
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
            cfg_path,
        ],
        input=reqs,
        capture_output=True,
        text=True,
        timeout=30,
    )
    shutil.rmtree(tmp, ignore_errors=True)
    if p.returncode != 0:
        raise RuntimeError(p.stderr)
    out = []
    for line in p.stdout.splitlines():
        if line.strip():
            out.append(json.loads(line))
    return out


# 1. Publish Liber chapters + manifest + Agora thread into notebook using fixture-owner (domain_shared=True)
ch1_text = (
    "Chapter 01: Deterministic Lexical Surfaces and Pharos Alignment.\n"
    "The incremental FST lexicon anchors every canonical identity without unpinned global rescans.\n"
    "Empirical run alignment-run produced evidence in alignment-artifact.\n"
)
ch2_text = (
    "Chapter 02: Revision-Pinned Evidence Binding and Rollback Safety.\n"
    "Every claim cites immutable revision IDs and client-verified SHA-256 digests.\n"
    "Suspended or private items must fail closed even when referenced by older notes.\n"
)

res_ch = run_workbench(
    "fixture-owner",
    [
        (
            "orraenix_document_publish",
            {
                "domain": "notebook",
                "local_id": "liber-computationis-ch01",
                "title": "Liber Computationis Chapter 01",
                "operation_id": "loom01-seed-liber-ch01",
                "text": ch1_text,
                "shared": True,
            },
        ),
        (
            "orraenix_document_publish",
            {
                "domain": "notebook",
                "local_id": "liber-computationis-ch02",
                "title": "Liber Computationis Chapter 02",
                "operation_id": "loom01-seed-liber-ch02",
                "text": ch2_text,
                "shared": True,
            },
        ),
    ],
)

ch1_meta = json.loads(res_ch[0]["result"]["content"][0]["text"])
ch2_meta = json.loads(res_ch[1]["result"]["content"][0]["text"])
ch1_rev = ch1_meta["reference"]["revision_id"]
ch2_rev = ch2_meta["reference"]["revision_id"]

toc_text = (
    "Liber Computationis · Working Scientific Edition\n"
    "================================================\n"
    f"liber-computationis-ch01@{ch1_rev}\n"
    f"liber-computationis-ch02@{ch2_rev}\n"
)

# Publish TOC manifest + private scientist note + Foxglove initial chapter via notebook/foxglove
agora_shared_op = "loom01-agora-ch01-evidence"
agora_shared_key = "liber-computationis-agora-" + hashlib.sha256(agora_shared_op.encode()).hexdigest()
agora_shared_payload = json.dumps(
    {
        "schema": "liber.agora.v1",
        "id": agora_shared_key,
        "thread_id": agora_shared_key,
        "chapter_id": "liber-computationis-ch01",
        "kind": "open",
        "target": {"key": {"domain_id": "notebook", "local_id": "liber-computationis-ch01"}, "revision_id": ch1_rev},
        "body": "Verified alignment artifact binding from Pharos run-1; artifact-1 payload hash confirmed.",
        "mention": "alignment",
        "stance": "support",
        "evidence": {"key": {"domain_id": "library", "local_id": "alignment-artifact"}, "revision_id": "artifact-1"},
    },
    ensure_ascii=False,
    sort_keys=True,
    separators=(",", ":"),
)

agora_revoked_op = "loom01-agora-ch02-revoked-ref"
agora_revoked_key = "liber-computationis-agora-" + hashlib.sha256(agora_revoked_op.encode()).hexdigest()
agora_revoked_payload = json.dumps(
    {
        "schema": "liber.agora.v1",
        "id": agora_revoked_key,
        "thread_id": agora_revoked_key,
        "chapter_id": "liber-computationis-ch02",
        "kind": "open",
        "target": {"key": {"domain_id": "notebook", "local_id": "liber-computationis-ch02"}, "revision_id": ch2_rev},
        "body": "References private-fixture which must be denied to restricted or unpermitted readers.",
        "mention": "private-ref",
        "stance": "question",
        "evidence": {"key": {"domain_id": "library", "local_id": "private-fixture"}, "revision_id": "private-1"},
    },
    ensure_ascii=False,
    sort_keys=True,
    separators=(",", ":"),
)

run_workbench(
    "fixture-owner",
    [
        (
            "orraenix_document_publish",
            {
                "domain": "notebook",
                "local_id": "liber-computationis",
                "title": "Liber Computationis TOC",
                "operation_id": "loom01-seed-liber-toc",
                "text": toc_text,
                "shared": True,
            },
        ),
        (
            "orraenix_document_publish",
            {
                "domain": "notebook",
                "local_id": agora_shared_key,
                "title": "Liber Agora · liber-computationis-ch01 · open",
                "operation_id": agora_shared_op,
                "text": agora_shared_payload,
                "shared": True,
            },
        ),
        (
            "orraenix_document_publish",
            {
                "domain": "notebook",
                "local_id": agora_revoked_key,
                "title": "Liber Agora · liber-computationis-ch02 · open",
                "operation_id": agora_revoked_op,
                "text": agora_revoked_payload,
                "shared": True,
            },
        ),
        (
            "orraenix_document_publish",
            {
                "domain": "notebook",
                "local_id": "owner-private-draft",
                "title": "Owner Private Draft",
                "operation_id": "loom01-seed-private-note",
                "text": "TOP SECRET OWNER PRIVATE NOTE NEVER TO BE LEAKED",
                "shared": False,
            },
        ),
    ],
)

# 2. Build isolated disposable Foundry synthetic fixture (soak-safe!)
file_router = "pub struct GatewayRouter;\r\nimpl GatewayRouter {\r\n    pub fn handle(req: &str) -> bool {\r\n        PolicyFilter::allow(req)\r\n    }\r\n}\r\n"
file_policy = "pub struct PolicyFilter;\r\nimpl PolicyFilter {\r\n    pub fn allow(req: &str) -> bool {\r\n        PharosEngine::query(req)\r\n    }\r\n}\r\n"
file_pharos = "pub struct PharosEngine;\r\nimpl PharosEngine {\r\n    pub fn query(q: &str) -> bool {\r\n        !q.is_empty()\r\n    }\r\n}\r\n"
file_secret = "pub struct RestrictedSecretGate;\r\nimpl RestrictedSecretGate {\r\n    pub fn verify_token(_t: &str) -> bool { false }\r\n}\r\n"

foundry_fixture = {
    "synthetic_disposable_during_soak": True,
    "generation_id": "foundry-gen-disposable-001",
    "repositories": [
        {
            "name": "disposable-pharos",
            "revision": "rev-disposable-001",
            "restricted": False,
        }
    ],
    "files": [
        {
            "repository": "disposable-pharos",
            "path": "src/gateway_router.rs",
            "revision": "rev-disposable-001",
            "restricted": False,
            "content": file_router,
            "sha256": hashlib.sha256(file_router.encode()).hexdigest(),
        },
        {
            "repository": "disposable-pharos",
            "path": "src/policy_filter.rs",
            "revision": "rev-disposable-001",
            "restricted": False,
            "content": file_policy,
            "sha256": hashlib.sha256(file_policy.encode()).hexdigest(),
        },
        {
            "repository": "disposable-pharos",
            "path": "src/pharos_engine.rs",
            "revision": "rev-disposable-001",
            "restricted": False,
            "content": file_pharos,
            "sha256": hashlib.sha256(file_pharos.encode()).hexdigest(),
        },
        {
            "repository": "disposable-pharos",
            "path": "src/restricted_secret_gate.rs",
            "revision": "rev-disposable-001",
            "restricted": True,
            "content": file_secret,
            "sha256": hashlib.sha256(file_secret.encode()).hexdigest(),
        },
    ],
    "symbols": [
        {"symbol": "GatewayRouter::handle", "repository": "disposable-pharos", "path": "src/gateway_router.rs", "score": 0.98, "restricted": False, "line": 3},
        {"symbol": "PolicyFilter::allow", "repository": "disposable-pharos", "path": "src/policy_filter.rs", "score": 0.91, "restricted": False, "line": 3},
        {"symbol": "PharosEngine::query", "repository": "disposable-pharos", "path": "src/pharos_engine.rs", "score": 0.95, "restricted": False, "line": 3},
        {"symbol": "GatewayRouter::audit", "repository": "disposable-pharos", "path": "src/gateway_router.rs", "score": 0.85, "restricted": False, "line": 1},
        {"symbol": "PolicyFilter::check_tie", "repository": "disposable-pharos", "path": "src/policy_filter.rs", "score": 0.85, "restricted": False, "line": 1},
        {"symbol": "RestrictedSecretGate::verify_token", "repository": "disposable-pharos", "path": "src/restricted_secret_gate.rs", "score": 0.99, "restricted": True, "line": 3},
    ],
    "edges": [
        {"from": "GatewayRouter::handle", "to": "PolicyFilter::allow", "kind": "calls"},
        {"from": "PolicyFilter::allow", "to": "PharosEngine::query", "kind": "calls"},
        {"from": "GatewayRouter::handle", "to": "RestrictedSecretGate::verify_token", "kind": "calls"},
        {"from": "RestrictedSecretGate::verify_token", "to": "PharosEngine::query", "kind": "calls"},
    ],
    "evidence": [
        {
            "topic": "alignment",
            "id": "art_foundry_disposable_01",
            "title": "Disposable Foundry Alignment Verification",
            "library_ref": {"domain_id": "library", "local_id": "alignment-artifact", "revision_id": "artifact-1"},
            "sha256": hashlib.sha256(file_pharos.encode()).hexdigest(),
            "restricted": False,
        }
    ],
}
with open(FOUNDRY_JSON, "w", encoding="utf-8") as f:
    json.dump(foundry_fixture, f, indent=2, sort_keys=True)

# Record corpus manifest
db_bytes = open(CORPUS_DB, "rb").read()
foundry_bytes = open(FOUNDRY_JSON, "rb").read()
manifest = {
    "corpus_db": CORPUS_DB,
    "corpus_db_sha256": hashlib.sha256(db_bytes).hexdigest(),
    "corpus_db_bytes": len(db_bytes),
    "foundry_disposable": FOUNDRY_JSON,
    "foundry_disposable_sha256": hashlib.sha256(foundry_bytes).hexdigest(),
    "foundry_disposable_bytes": len(foundry_bytes),
    "liber_chapters": {
        "ch01": ch1_rev,
        "ch02": ch2_rev,
        "agora_shared_key": agora_shared_key,
        "agora_revoked_key": agora_revoked_key,
    },
    "foxglove_baseline_records": ["chapter-one", "chapter-nine"],
    "synthetic_disposable_during_soak": True,
}
with open(os.path.join(EVIDENCE_DIR, "corpus-manifest.json"), "w", encoding="utf-8") as f:
    json.dump(manifest, f, indent=2, sort_keys=True)

print("LOOM-01 corpus built successfully:", ch1_rev, ch2_rev)
