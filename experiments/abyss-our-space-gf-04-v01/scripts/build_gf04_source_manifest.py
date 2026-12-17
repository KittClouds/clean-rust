"""Reconcile locally pinned Notebook sources and direct Owner authority."""
from __future__ import annotations
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
gf03 = json.loads((ROOT / "sources/SOURCE-MANIFEST-GF03-V01.json").read_text(encoding="utf-8"))

def file_record(key: str, revision: str, title: str, path: str, size: int, sha: str) -> dict:
    local = ROOT / path
    payload = local.read_bytes()
    actual = hashlib.sha256(payload).hexdigest()
    if len(payload) != size or actual != sha:
        raise SystemExit(f"Pinned source mismatch: {key}: {len(payload)} {actual}")
    return {"key": key, "revision": revision, "title": title, "path": path,
            "bytes": len(payload), "sha256": actual, "reconciled_locally": True}

records = []
for row in gf03["pinned_notebook_sources"]:
    records.append(file_record(row["key"], row["revision"], row["title"], row["path"],
                               row["bytes"], row["sha256"]))
for row in gf03["inherited_mathematical_sources"]:
    if row["key"] in {"abyss-our-space-final-architecture-v01", "abyss-mathematical-pass-i",
                       "abyss-our-space-mathematical-pass-ii", "abyss-our-space-mathematical-pass-iii",
                       "abyss-our-space-mathematical-pass-iv"}:
        records.append(file_record(row["key"], row["revision"], row["key"], row["path"],
                                   row["bytes"], row["sha256"]))
records.extend([
    file_record("abyss-gf03-scientist-review-v01",
                "r-orraenix-62c0d82d575777143b0b02a6191676fb9add8ffe60f314460857d188abcd5ace",
                "ABYSS GF03 Scientist Review v01", "sources/notebook/GF03-SCIENTIST-REVIEW-V01.txt",
                3876, "e27f80d1cbf2999f918086d1cf6e1f523c681d274d73c70e4e5a764e9f82dc34"),
    file_record("abyss-dive-iv-progressive-body-mathematical-pass-v01",
                "r-orraenix-3dc72eca9787dc545231fc9af3ebee98a1a39bd1e3b7ae2d4191637bc007ff93",
                "ABYSS Dive IV Progressive Body Mathematical Pass v01",
                "sources/notebook/DIVE-IV-MATHEMATICAL-RESEARCH-PASS-V01.txt", 3755,
                "94244b6b65bcaada02b9bbf2b6653c7dc6cf6db9a81a48b176257aaf704388fe"),
])
source_manifest = {
    "schema": "abyss.gf04.source-manifest.v1",
    "campaign": "abyss-our-space-gf-04-v01",
    "execution_authority": {
        "basis": "Owner direct chat message dated 2026-12-12 America/New_York",
        "decision": "OWNER GO · ABYSS · DIVE IV · GF-04",
        "scope": "All six camps IV-00 through IV-05",
        "notebook_revision": None,
    },
    "scientific_qualification": "HOLD",
    "scope": "CPU-first standalone synthetic progressive computation; no GF-05, production, holdout or semantic encoder calls",
    "pinned_notebook_sources": records,
    "inherited_atlases": [
        {"prior_run_key": "research:run:abyss-our-space-gf-02:gf02-20261211:a001",
         "artifact": "reports/ABYSS-STRUCTURAL-ATLAS-GF02-V01.md",
         "sha256": hashlib.sha256((ROOT / "reports/ABYSS-STRUCTURAL-ATLAS-GF02-V01.md").read_bytes()).hexdigest(),
         "scope": "inherited structural atlas; original report remains distinct"},
        {"prior_run_key": "research:run:abyss-our-space-gf-03:geometric-atlas-20261211:a001",
         "artifact": "reports/ABYSS-GEOMETRIC-ATLAS-GF03-V01.md",
         "sha256": hashlib.sha256((ROOT / "reports/ABYSS-GEOMETRIC-ATLAS-GF03-V01.md").read_bytes()).hexdigest(),
         "scope": "inherited geometric atlas and reviewed HOLD boundaries"},
    ],
    "original_mathematical_scratch": {
        "script": {"path": "/mnt/data/abyss_dive_iv_math_checks.py",
                   "expected_sha256": "b59f1452d72e04fae1d184506e74af10daa31346f6ec240dacb5808216f749da"},
        "results": {"path": "/mnt/data/abyss_dive_iv_math_checks_results.json",
                    "expected_sha256": "41f05e59a428a2c629caaba901fec076707161e77f3c2df2fecfa650d7ae48c5"},
        "status": "not recovered from current filesystem or Library; see separate retrieval log; reconstructed controls have separate identities",
    },
    "resource_admission": {
        "target": "D:\\abyss-gf04-target-20261212",
        "target_drive_free_bytes_at_admission": 265090301952,
        "G_drive_free_bytes_at_admission": 245760,
        "G_drive": "not used; reserved by another campaign",
        "max_fixture_file_bytes": 33554432,
        "max_fixture_aggregate_bytes": 67108864,
        "max_objects": 16384,
        "max_dimensions": 128,
        "max_queries_per_population": 8,
        "process_memory_guard_bytes": 268435456,
        "guard": "preallocation and fixture-size admission; monitor process working set during execution; fail closed if observed above guard",
    },
}
out = ROOT / "SOURCE-MANIFEST-GF04-V01.json"
out.write_text(json.dumps(source_manifest, indent=2) + "\n", encoding="utf-8")
print(json.dumps({"pinned_sources": len(records), "output": str(out)}, indent=2))
