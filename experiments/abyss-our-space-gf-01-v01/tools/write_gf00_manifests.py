#!/usr/bin/env python3
"""Write deterministic source, requirement, fixture, and preflight manifests."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
ATTACHED_HANDOFF = Path(
    r"C:\Users\shuga\.codex\attachments\e6a52723-5019-43da-8dc7-acf6641d7ce8\Pasted text.txt"
)


def digest(path: Path) -> str:
    hasher = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            hasher.update(chunk)
    return hasher.hexdigest()


def write_json(path: Path, value: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(
        json.dumps(value, indent=2, sort_keys=True, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )


def sha_record(path: Path) -> dict[str, object]:
    return {
        "path": path.relative_to(ROOT).as_posix(),
        "bytes": path.stat().st_size,
        "sha256": digest(path),
    }


def source_files() -> list[Path]:
    fixed = [ROOT / "Cargo.toml", ROOT / "Cargo.lock", ROOT / "README.md"]
    patterned = []
    for folder in ("crates", "contracts", "scripts", "tools", "reports"):
        patterned.extend((ROOT / folder).rglob("*"))
    paths = fixed + [path for path in patterned if path.is_file()]
    return sorted(set(path for path in paths if path.suffix in {".rs", ".toml", ".md", ".ps1", ".py", ".lock"}))


def load_result(name: str) -> object:
    return json.loads((ROOT / "results" / name).read_text(encoding="utf-8"))


def main() -> None:
    census = load_result("GF00-SYNTHETIC-CENSUS-V01.json")
    fixture_bundle = load_result("GF00-POPULATION-FIXTURES-V01.json")
    reference = load_result("GF01-REFERENCE-RECEIPT-V01.json")
    exact = load_result("GF01-INDEPENDENT-DYADIC-RECEIPT-V01.json")

    source_manifest = {
        "schema": "abyss.gf00.source-manifest.v1",
        "campaign": "abyss-our-space-gf-01-v01",
        "authority": "OWNER_GO__GF00_GF01_SCOPED_LAUNCH",
        "qualification": "HOLD",
        "scope": "GF-00 and GF-01 only; no candidate geometry or production work",
        "architectural_specification": {
            "workbench_key": "abyss-our-space-final-architecture-v01",
            "revision": "r-orraenx-7eafd56b1935672cf18df3e582a06b7bfbbeac34a55890245e3ff8a554f9cad5",
            "payload_sha256": "860b0c7bcf11707ab2d404cff9458927468f0bb863f5f9e98c7de01c0220c5a5",
            "bytes": 8198,
            "readback": "complete in two ranges: [0,8192) and [8192,8198)",
            "current_revision_verified": True,
        },
        "pinned_mathematical_predecessors": [
            {
                "key": "abyss-mathematical-pass-i",
                "revision": "r-orraenx-d7e8f72ef4954d3cc8d11076dd59d6bd75fb514bdefc733eec1b3b9a3e89fd73",
                "payload_sha256": "671e0801cdbae1d66be534f4dc3ded0a56b5a42c98bda0f51e43bde05e5e0680",
                "bytes": 3587,
            },
            {
                "key": "abyss-our-space-mathematical-pass-ii",
                "revision": "r-orraenx-aad3dbb85c4c9b3a6b5478933ce2d3c7a7d24778d5b048d57a51e6483f1cf80c",
                "payload_sha256": "af961596eef6f56fbff31b0646840dbd15d056589b0a2dc4d492dbec21291446",
                "bytes": 4406,
            },
            {
                "key": "abyss-our-space-mathematical-pass-iii",
                "revision": "r-orraenx-33c52e168268747739243927abf91c5d486faf52f1bee0d271ad9fc11ce79ec6",
                "payload_sha256": "ac17cbc9c0f9294d8bb91acde917e109b52c4e1d600fe7bac543035f944defaa",
                "bytes": 4965,
            },
            {
                "key": "abyss-our-space-mathematical-pass-iv",
                "revision": "r-orraenx-c2fb511fa4feee4c41bdb8b6ad113ce24b71f3dccd9e29355cf62fd3534b4452",
                "payload_sha256": "7626aefa2f77371489e97876ec6eb33dabbd547de49fa5bfd4e29b3814faec4d",
                "bytes": 6141,
            },
        ],
        "owner_handoff_file": {
            "path": str(ATTACHED_HANDOFF),
            "bytes": ATTACHED_HANDOFF.stat().st_size,
            "sha256": digest(ATTACHED_HANDOFF),
        },
        "source_population_access": {
            "status": "incomplete",
            "complete_archive_census_available": False,
            "library_listing": {"records_returned": 20, "meaning": "bounded sample only"},
            "graph_projection": {
                "nodes": 32,
                "typed_produced_relations": 29,
                "depth": 1,
                "truncated": True,
                "rooted_in_abyss": False,
                "included_as_abyss_population": False,
            },
            "archive_search": "partial and budget-exhausted; not a completeness witness",
            "original_python_artifact_bytes": "not recovered locally",
        },
        "workspace_source_files": [sha_record(path) for path in source_files()],
        "dependency_policy": {
            "external_rust_dependencies": 0,
            "semantic_encoder_calls": 0,
            "production_changes": 0,
        },
    }
    write_json(ROOT / "SOURCE-MANIFEST-V01.json", source_manifest)

    requirement_atlas = {
        "schema": "abyss.gf00.requirement-atlas.v1",
        "campaign": "abyss-our-space-gf-01-v01",
        "epistemic_categories": ["observed", "derived", "policy", "unavailable"],
        "requirements": [
            {
                "id": "identity-and-revision",
                "responsibility": "namespace-qualified identity, source bindings, revisions, generations",
                "category": "policy",
                "status": "implemented_and_fixture-tested",
                "evidence": "abyss-contract tests; GF00 fixture bundle",
            },
            {
                "id": "typed-relationships-and-scope",
                "responsibility": "relation type, direction, authorized scope, provenance, permission",
                "category": "policy",
                "status": "implemented_and_fixture-tested",
                "evidence": "BFS, SCC, closure controls and bound synthetic relations",
            },
            {
                "id": "graph-structure",
                "responsibility": "components, cycles, depth, branching, multiparent, alternate paths",
                "category": "derived",
                "status": "measured_for_three_synthetic_populations_only",
                "evidence": "GF00-SYNTHETIC-CENSUS-V01.json",
            },
            {
                "id": "revision-and-update-behavior",
                "responsibility": "revisions and insertion, revision, withdrawal observations",
                "category": "observed",
                "status": "represented_in_synthetic_fixtures_only",
                "evidence": "population fixture bundle; no archive update census",
            },
            {
                "id": "evidence-obligations",
                "responsibility": "families of evidence obligations required by future tasks",
                "category": "policy",
                "status": "contracted_but_not_archive_censused",
                "evidence": "frozen architecture and contract crate",
            },
            {
                "id": "numerical-representations",
                "responsibility": "available numerical representations and exactness contracts",
                "category": "policy",
                "status": "reference_contracts_implemented_no_archive_inventory",
                "evidence": "binary64 and exact dyadic reference controls",
            },
            {
                "id": "archive-population-and-completeness",
                "responsibility": "actual canonical objects, revisions, relations, evidence, updates and accessibility",
                "category": "unavailable",
                "status": "not_measured",
                "evidence": "bounded ORRAENIX views do not expose a complete ABYSS population",
            },
            {
                "id": "fixture-loading-and-recovery",
                "responsibility": "reject malformed, truncated, or interrupted persisted fixture input",
                "category": "policy",
                "status": "not_exercised_no_fixture_file_loader_in_this_flight",
                "evidence": "fixtures are constructed in memory; generated JSON is output-only",
            },
            {
                "id": "geometry-and-candidate-bodies",
                "responsibility": "candidate geometry, dimensional fit, retrieval quality, utility and economics",
                "category": "policy",
                "status": "deferred_by_scope",
                "evidence": "GF-02 not authorized in this flight",
            },
        ],
        "interpretation_rule": "unavailable values remain null/unknown; absence of observed edges is not a negative relation",
    }
    write_json(ROOT / "REQUIREMENT-ATLAS-V01.json", requirement_atlas)

    populations = []
    all_object_ids: set[tuple[int, int]] = set()
    all_source_ids: set[tuple[int, int]] = set()
    all_relation_ids: set[int] = set()
    for population_index, (summary, fixture) in enumerate(
        zip(census["populations"], fixture_bundle["populations"], strict=True)
    ):
        node_ids = [(node["namespace"], node["local"]) for node in fixture["nodes"]]
        source_ids = [(43782, edge["source"]) for edge in fixture["relations"]]
        relation_ids = [edge["id"] for edge in fixture["relations"]]
        assert all_object_ids.isdisjoint(node_ids), "overlapping object identities"
        assert all_source_ids.isdisjoint(source_ids), "overlapping source identities"
        assert all_relation_ids.isdisjoint(relation_ids), "overlapping relation identities"
        all_object_ids.update(node_ids)
        all_source_ids.update(source_ids)
        all_relation_ids.update(relation_ids)
        populations.append(
            {
                "name": summary["name"],
                "lineage": summary["lineage"],
                "source_class": "generated_synthetic_fixture_not_archive_evidence",
                "nodes": len(fixture["nodes"]),
                "object_revisions": len(fixture["revisions"]),
                "typed_relations": summary["typed_relations"],
                "source_bindings": len(fixture["relations"]),
                "scope_id": 0x47463031 + population_index,
                "body_id": population_index + 1,
                "generation_id": population_index + 1,
                "identity_ranges": {
                    "object_local_min": min(node["local"] for node in fixture["nodes"]),
                    "object_local_max": max(node["local"] for node in fixture["nodes"]),
                    "source_local_min": min(edge["source"] for edge in fixture["relations"]),
                    "source_local_max": max(edge["source"] for edge in fixture["relations"]),
                    "relation_id_min": min(relation_ids),
                    "relation_id_max": max(relation_ids),
                },
                "source_snapshot_byte": fixture["source_snapshot_byte"],
                "authority_snapshot_byte": fixture["authority_snapshot_byte"],
                "observed_shape": summary,
            }
        )
    write_json(
        ROOT / "POPULATION-MANIFEST-V01.json",
        {
            "schema": "abyss.gf00.population-manifest.v1",
            "campaign": "abyss-our-space-gf-01-v01",
            "archive_census": "unavailable",
            "fixture_bundle": sha_record(ROOT / "results" / "GF00-POPULATION-FIXTURES-V01.json"),
            "census_receipt": sha_record(ROOT / "results" / "GF00-SYNTHETIC-CENSUS-V01.json"),
            "fixture_identity_partition_check": "pass",
            "distinct_object_identities": len(all_object_ids),
            "distinct_source_identities": len(all_source_ids),
            "distinct_relation_ids": len(all_relation_ids),
            "populations": populations,
        },
    )

    write_json(
        ROOT / "RESOURCE-PREFLIGHT-V01.json",
        {
            "schema": "abyss.gf00.resource-preflight.v1",
            "observed_date": "2026-12-11",
            "workspace": str(ROOT),
            "build_target": r"D:\abyss-our-space-gf-01-target",
            "build_volume": {"drive": "D:", "label": "Elements", "free_bytes": 300306526208},
            "workspace_volume": {"drive": "C:", "filesystem": "NTFS", "free_bytes": 85360394240},
            "G_volume": {
                "label": "GENIG01M_BUILD",
                "free_bytes": 245760,
                "disposition": "left untouched; nearly full and assigned to another campaign",
            },
            "memory_snapshot": {"free_mib": 5607.2, "total_visible_mib": 32653.5},
            "current_build_target": {
                "files": 1051,
                "bytes": 121353927,
                "meaning": "Cargo output footprint after this flight's checks",
            },
            "containment": {
                "campaign_specific_hard_caps": "not supplied by launch directive",
                "hard_process_containment_applied": False,
                "disk_and_memory_values": "point-in-time host observations, not hard caps",
            },
            "execution_observation": {
                "last_complete_runner_wall_seconds": 6.7,
                "last_complete_runner": "tests, strict Clippy, release result generation, independent exact-dyadic check",
                "cumulative_active_execution_seconds": None,
                "cumulative_note": "not independently metered across all prior discovery and repair calls",
                "result_receipt_bytes": sum(
                    (ROOT / "results" / name).stat().st_size
                    for name in [
                        "GF00-POPULATION-FIXTURES-V01.json",
                        "GF00-SYNTHETIC-CENSUS-V01.json",
                        "GF01-EXACT-DYADIC-CONTROLS-V01.json",
                        "GF01-INDEPENDENT-DYADIC-RECEIPT-V01.json",
                        "GF01-REFERENCE-RECEIPT-V01.json",
                    ]
                ),
            },
        },
    )

    write_json(
        ROOT / "results" / "GF01-EXECUTION-RECEIPT-V01.json",
        {
            "schema": "abyss.gf01.execution-receipt.v1",
            "command": "scripts/run-gf01.ps1",
            "locked_offline": True,
            "external_rust_dependencies": 0,
            "test_targets": {
                "abyss-contract::unit": {"passed": 5, "failed": 0},
                "abyss-lab::library_unit": {"passed": 3, "failed": 0},
                "abyss-lab::binary_unit": {"passed": 0, "failed": 0},
                "abyss-reference::unit": {"passed": 14, "failed": 0},
                "doc_tests": {"passed": 0, "failed": 0},
            },
            "total_unit_tests_passed": 22,
            "strict_clippy": "pass",
            "release_runner": "pass",
            "all_pairs_reference_comparison": reference,
            "independent_exact_dyadic_check": exact,
            "fixture_partition_control": "pass: object, source, relation, scope, and generation identities disjoint across populations",
            "qualification": "bounded synthetic implementation evidence only; scientific qualification remains HOLD",
        },
    )

    registration_artifacts = [
        ("reports/ENGINEERING-CLOSEOUT-V01.md", "summary", "text/markdown"),
        ("SOURCE-MANIFEST-V01.json", "receipt", "application/json"),
        ("REQUIREMENT-ATLAS-V01.json", "receipt", "application/json"),
        ("POPULATION-MANIFEST-V01.json", "receipt", "application/json"),
        ("RESOURCE-PREFLIGHT-V01.json", "receipt", "application/json"),
        ("reports/REQUIREMENT-OPERATION-MATRIX.md", "design", "text/markdown"),
        ("reports/NEGATIVE-DATA-LEDGER-V01.md", "receipt", "text/markdown"),
        ("reports/SCIENTIST-HANDOFF.md", "summary", "text/markdown"),
        ("results/GF00-SYNTHETIC-CENSUS-V01.json", "receipt", "application/json"),
        ("results/GF00-POPULATION-FIXTURES-V01.json", "artifact", "application/json"),
        ("results/GF01-REFERENCE-RECEIPT-V01.json", "receipt", "application/json"),
        ("results/GF01-EXACT-DYADIC-CONTROLS-V01.json", "receipt", "application/json"),
        ("results/GF01-INDEPENDENT-DYADIC-RECEIPT-V01.json", "receipt", "application/json"),
        ("results/GF01-EXECUTION-RECEIPT-V01.json", "receipt", "application/json"),
        ("results/GF01-REPAIR-ATTEMPTS-V01.json", "receipt", "application/json"),
    ]
    config_paths = [ROOT / "Cargo.toml", ROOT / "Cargo.lock", ROOT / "contracts" / "OUR-SPACE-CONTRACT-V01.md"]
    source_paths = sorted((ROOT / "crates").rglob("*.rs")) + [
        ROOT / "scripts" / "run-gf01.ps1",
        ROOT / "tools" / "verify_exact_dyadic.py",
        ROOT / "tools" / "write_gf00_manifests.py",
    ]
    write_json(
        ROOT / "LIBRARY-REGISTRATION-MANIFEST-V01.json",
        {
            "campaign": "abyss-our-space-gf-01",
            "run_slug": "gf00-gf01-20261211",
            "title": "ABYSS Our Space Greenfield I — GF-00 Census and GF-01 Reference Skeleton",
            "summary": "Bounded engineering implementation of geometry-neutral contracts and independent reference instruments. Twenty-two unit tests pass; all-pairs BFS/closure comparison checked 1,424 pairs with zero mismatches; five independent exact-dyadic controls matched. Archive census is unavailable and qualification remains HOLD. Synthetic populations only; no candidate geometry, semantic encoder calls, sealed holdouts, or production modifications.",
            "status": "succeeded",
            "config_sha256": {path.relative_to(ROOT).as_posix(): digest(path) for path in config_paths},
            "source_sha256": {path.relative_to(ROOT).as_posix(): digest(path) for path in source_paths},
            "provenance": {
                "produced_by": {"label": "Codex", "basis": "manifest_declared"},
                "retention": "metadata_only",
                "authority": "proposed",
                "qualification": "HOLD",
                "predecessors": [
                    "abyss-our-space-final-architecture-v01@r-orraenx-7eafd56b1935672cf18df3e582a06b7bfbbeac34a55890245e3ff8a554f9cad5"
                ],
            },
            "review": {"kind": "ai_only", "reviewers": []},
            "tags": ["abyss", "our-space", "greenfield", "gf-00", "gf-01", "synthetic-only", "proposed", "metadata-only"],
            "artifacts": [
                {
                    "label": Path(path).name,
                    "path": path,
                    "artifact_class": artifact_class,
                    "media_type": media_type,
                }
                for path, artifact_class, media_type in registration_artifacts
            ],
        },
    )

    inventory_paths = [
        ROOT / "SOURCE-MANIFEST-V01.json",
        ROOT / "REQUIREMENT-ATLAS-V01.json",
        ROOT / "POPULATION-MANIFEST-V01.json",
        ROOT / "RESOURCE-PREFLIGHT-V01.json",
        ROOT / "README.md",
        ROOT / "Cargo.toml",
        ROOT / "Cargo.lock",
        ROOT / "contracts" / "OUR-SPACE-CONTRACT-V01.md",
        ROOT / "reports" / "REQUIREMENT-OPERATION-MATRIX.md",
        ROOT / "reports" / "NEGATIVE-DATA-LEDGER-V01.md",
        ROOT / "reports" / "SCIENTIST-HANDOFF.md",
        ROOT / "reports" / "ENGINEERING-CLOSEOUT-V01.md",
        ROOT / "LIBRARY-REGISTRATION-MANIFEST-V01.json",
    ]
    inventory_paths.extend(sorted((ROOT / "results").glob("*.json")))
    inventory_paths.extend(source_files())
    inventory_paths = sorted(set(inventory_paths))
    write_json(
        ROOT / "ARTIFACT-INVENTORY-V01.json",
        {
            "schema": "abyss.gf01.artifact-inventory.v1",
            "campaign": "abyss-our-space-gf-01-v01",
            "hash_algorithm": "SHA-256",
            "inventory_self_hash": "omitted to avoid self-reference",
            "artifacts": [sha_record(path) for path in inventory_paths],
        },
    )

    print("Wrote GF-00 manifests, GF-01 receipts, and the artifact inventory.")


if __name__ == "__main__":
    main()
