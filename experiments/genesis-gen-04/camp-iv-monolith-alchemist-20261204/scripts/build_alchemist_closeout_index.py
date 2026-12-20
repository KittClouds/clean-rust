#!/usr/bin/env python3
"""Build a hash-only, metadata-safe index for the Alchemist closeout."""

from __future__ import annotations

import hashlib
import json
import statistics
from pathlib import Path


CAMPAIGN = Path(__file__).resolve().parents[1]
SOURCE = CAMPAIGN / "source-p2-reference"
OUT = Path(r"D:\genesis-monolith-alchemist-20261204\output")
LEDGER = Path(r"D:\genesis-monolith-alchemist-20261204\receipts\resource-ledger.jsonl")
PREDECESSOR = Path(r"D:\genesis-monolith-nav-scrooge-20261204\output")


def digest(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def record(path: Path, root: Path | None = None) -> dict[str, object]:
    item: dict[str, object] = {
        "path": str(path.resolve()),
        "bytes": path.stat().st_size,
        "sha256": digest(path),
    }
    if root is not None:
        item["relative_path"] = path.relative_to(root).as_posix()
    return item


source_files = sorted(p for p in SOURCE.rglob("*") if p.is_file())
tree = hashlib.sha256()
source_records = []
for path in source_files:
    item = record(path, SOURCE)
    source_records.append(item)
    tree.update(
        f"{item['relative_path']}|{item['bytes']}|{item['sha256']}\n".encode("utf-8")
    )

source_manifest = {
    "schema": "genesis.monolith.alchemist.source-manifest/v1",
    "source_root": str(SOURCE.resolve()),
    "tree_sha256": tree.hexdigest(),
    "file_count": len(source_records),
    "files": source_records,
}
source_manifest_path = CAMPAIGN / "ALCHEMIST-SOURCE-MANIFEST-V01.json"
source_manifest_path.write_text(
    json.dumps(source_manifest, indent=2) + "\n", encoding="utf-8"
)

atlas_path = OUT / "NUMERICAL-ATLAS-V01.json"
candidate_path = OUT / "ALCHEMIST-A3-P2-PALETTE-SCALE100K-V02.json"
baseline_path = OUT / "ALCHEMIST-BASELINE-SCALE100K-P2.json"
atlas = json.loads(atlas_path.read_text(encoding="utf-8"))
candidate = json.loads(candidate_path.read_text(encoding="utf-8"))
baseline = json.loads(baseline_path.read_text(encoding="utf-8"))
impact_bytes = sum(
    row["capacity_bytes"]
    for row in candidate["capacity_treatment"]["after_components"]
    if row["component"].startswith("impact_")
)

blocks = {
    arm: [
        json.loads((OUT / f"A5-{arm}-B{i:02d}.json").read_text(encoding="utf-8"))
        for i in range(1, 7)
    ]
    for arm in ("p2", "palette")
}
timing = {}
for key in ("p50_ns", "p95_ns", "p99_ns"):
    timing[key] = {
        arm: statistics.median(row[key] for row in rows)
        for arm, rows in blocks.items()
    }
    timing[f"paired_median_ratio_{key}"] = statistics.median(
        blocks["palette"][i][key] / blocks["p2"][i][key] for i in range(6)
    )

longprose_paths = {
    "p2": OUT / "LONGPROSE-P2-ALCHEMIST-TRACE-V01.jsonl",
    "palette": OUT / "LONGPROSE-PALETTE-ALCHEMIST-TRACE-V01.jsonl",
}


def observations(path: Path) -> list[dict[str, object]]:
    rows = [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]
    return [
        {
            "sequence": row["sequence"],
            "payload": {k: v for k, v in row["payload"].items() if k != "elapsed_ns"},
        }
        for row in rows
        if row.get("record_type") == "observation"
    ]


longprose_match = observations(longprose_paths["p2"]) == observations(
    longprose_paths["palette"]
)
output_files = sorted(p for p in OUT.iterdir() if p.is_file())
output_records = [record(path) for path in output_files]
ledger_rows = [
    json.loads(line) for line in LEDGER.read_text(encoding="utf-8").splitlines() if line
]
failed_rows = [
    {
        "ledger_index": i,
        "run_key": f"research:run:genesis-camp-iv:alchemist-failed-attempt-{i:03d}:a001",
        "exit_code": row.get("exit_code"),
        "wall_seconds": row.get("wall_seconds"),
        "cumulative_seconds_after": row.get("cumulative_seconds_after"),
        "command": row.get("command"),
        "stdout_stderr_artifact": None,
    }
    for i, row in enumerate(ledger_rows)
    if row.get("exit_code") not in (0, None)
]

index = {
    "schema": "genesis.monolith.alchemist.artifact-index/v1",
    "directive": "MONOLITH-IV-G3-ALCHEMIST-V01",
    "classification": "developmental_research",
    "authority": "owner_go",
    "predecessor_run": "research:run:genesis-camp-iv:navigator-scrooge-20261204:a001",
    "reference": {
        "p2_posting_sidecar": record(
            PREDECESSOR / "SCALE100K-P2-atlas-reference-r01.json.postings.ig01m.bin"
        ),
        "p2_occurrence_sidecar": record(
            PREDECESSOR / "SCALE100K-P2-atlas-reference-r01.json.occurrences.ig01m.bin"
        ),
        "population_source_sha256": atlas["input"]["source_sha256"],
        "lineage_source_sha256": atlas["input"]["lineage_source_sha256"],
        "source_hash_discrepancy": "Sidecar header and regenerated population agree; predecessor lineage text contains a transposed digest. No prior artifact was changed.",
    },
    "source": {
        "manifest": record(source_manifest_path),
        "tree_sha256": tree.hexdigest(),
        "source_inventory_file_count": len(source_records),
        "cargo_manifest_sha256": digest(SOURCE / "Cargo.toml"),
        "cargo_lock_sha256": digest(SOURCE / "Cargo.lock"),
        "files": source_records,
    },
    "scientific_documents": [
        record(CAMPAIGN / name)
        for name in (
            "ALCHEMIST-PREFLIGHT-V01.md",
            "A1-TREATMENT-SELECTION-V01.md",
            "A1-TREATMENT-SELECTION-ADDENDUM-01.md",
            "A3-IMPLEMENTATION-ITERATION-01.md",
            "A5-TIMING-PROTOCOL-V01.md",
            "ALCHEMIST-CLOSEOUT-V01.md",
            "ALCHEMIST-REPRESENTATION-CONTRACT-V01.md",
            "ALCHEMIST-SOURCE-MANIFEST-V01.json",
        )
    ],
    "population": {
        "documents": 100000,
        "seed": 102,
        "serialized_posting_records": 5978134,
        "term_descriptors": 83280,
        "logical_postings_and_impact_values": 5894854,
        "raw_impact_bytes": 5894854 * 4,
        "serialized_record_accounting": "term descriptors plus logical postings",
    },
    "atlas": {
        "artifact": record(atlas_path),
        "document_gap_summary": atlas["document_gap_summary"],
        "channels": [
            {
                "channel": row["channel"],
                "name": row["name"],
                "postings": row["postings"],
                "distinct_patterns": row["distinct_patterns"],
                "entropy_bits_per_posting": row["impact_entropy_bits_per_posting"],
                "conditional_term_entropy_bits_per_posting": row[
                    "conditional_term_entropy_bits_per_posting"
                ],
                "constant_terms": row["constant_terms"],
            }
            for row in atlas["channels"]
        ],
    },
    "selected_treatment": {
        "profile": "A1-P exact global dictionary plus per-term global-ID palettes and packed local posting codes",
        "selection_preceded_clean_timing": True,
        "candidate_impact_retained_bytes": impact_bytes,
        "raw_impact_bytes": candidate["exact_information_atlas"]["postings"]["posting_count"] * 4,
        "model_overhead_includes_16_byte_term_descriptor": True,
        "other_codecs_not_implemented": ["A1-G", "A1-T", "A1-B", "A1-X", "A1-F"],
    },
    "exactness": {
        "ordered_posting_stream_matches": candidate["exact_information_atlas"]["postings"]["ordered_stream"]["exact_match"],
        "ordered_occurrence_stream_matches": candidate["exact_information_atlas"]["occurrences"]["ordered_stream"]["exact_match"],
        "posting_record_count": candidate["exact_information_atlas"]["postings"]["ordered_stream"]["record_count"],
        "posting_record_sha256": candidate["exact_information_atlas"]["postings"]["ordered_stream"]["records_sha256"],
        "occurrence_record_sha256": candidate["exact_information_atlas"]["occurrences"]["ordered_stream"]["records_sha256"],
        "codec_controls": "Unit coverage includes arbitrary u32/f32 patterns, signed and negative zero, subnormal, infinity, NaN payload, empty and constant populations, partial blocks, malformed/truncated data, invalid identifiers, declared-count mismatch and packed-word boundaries.",
        "historical_7120_golden": "Inherited 7120/7120 result; harness/input bundle unavailable in this source tree, not rerun here.",
    },
    "memory": {
        "p2_after_capacity_bytes": baseline["engine_live_after_capacity_treatment_bytes"],
        "palette_after_capacity_bytes": candidate["engine_live_after_capacity_treatment_bytes"],
        "engine_savings_bytes": baseline["engine_live_after_capacity_treatment_bytes"]
        - candidate["engine_live_after_capacity_treatment_bytes"],
        "engine_savings_fraction": (
            baseline["engine_live_after_capacity_treatment_bytes"]
            - candidate["engine_live_after_capacity_treatment_bytes"]
        )
        / baseline["engine_live_after_capacity_treatment_bytes"],
        "construction_gross_requested_bytes": candidate["construction_gross_requested_bytes"],
        "construction_peak_extra_bytes": candidate["construction_peak_extra_bytes"],
        "p2_construction_peak_extra_bytes": baseline["construction_peak_extra_bytes"],
        "allocator_unattributed_vs_capacity_bytes": candidate["unattributed_vs_capacity_bytes"],
    },
    "timing": {
        "protocol": "Six paired clean release blocks, telemetry off; SCALE100K mixed seed 102, 160 queries, 32 warmups, candidate and P2 alternated.",
        "paired_block_median_percentiles_ns": timing,
        "frozen_general_purpose_margins": {"p50_ratio": 1.1, "p95_ratio": 1.1, "p99_ratio": 1.2},
        "margin_result": "not_met",
        "all_six_output_fingerprints_match": all(
            blocks["p2"][i]["output_sha256"] == blocks["palette"][i]["output_sha256"]
            for i in range(6)
        ),
        "all_six_top32_candidate_fingerprints_match": all(
            blocks["p2"][i]["ranked_candidates_first_32_sha256"]
            == blocks["palette"][i]["ranked_candidates_first_32_sha256"]
            for i in range(6)
        ),
    },
    "longprose": {
        "sections_sha256": "4532a494f87fef21a7825fae0bd2ee3534796f3d798325ff350d7dde0c8356cb",
        "queries_sha256": "cfcdd2491f33e6236080a90d9fe4b235b36be9fd82f2c980a03b9d20d708218c",
        "documents": 101,
        "queries": 36,
        "p2_trace": record(longprose_paths["p2"]),
        "palette_trace": record(longprose_paths["palette"]),
        "non_timing_projection_exact_match": longprose_match,
        "aggregate_native_counters": {
            "header_visits": 314562,
            "materialized_occurrences": 21288,
            "materialized_spans": 3923,
            "payload_bytes": 59560,
        },
        "elapsed_values_are_instrumented_and_not_clean_performance_evidence": True,
        "build_profile_binding_note": "The inherited trace summary omits idx_p2_alchemist from its feature label; the command ledger and executable SHA bind the actual candidate build.",
    },
    "resource": {
        "ledger": record(LEDGER),
        "ledger_snapshot_scope": "Snapshot read immediately before the index-generation process; the external append-only ledger records that process after it exits. Use the final mirrored ledger artifact for the terminal cumulative total.",
        "supervised_records": len(ledger_rows),
        "failed_attempts_preserved": failed_rows,
        "cumulative_supervised_seconds": ledger_rows[-1]["cumulative_seconds_after"],
        "memory_job_limit_bytes": 4294967296,
        "disk_early_stop_bytes": 8589934592,
        "output_early_stop_bytes": 1073741824,
        "disk_stop_is_sampled_safeguard_not_hard_quota": True,
        "maximum_sampled_disk_growth_bytes": max(
            row.get("disk_growth_peak_sampled_bytes", 0) for row in ledger_rows
        ),
        "maximum_sampled_output_growth_bytes": max(
            row.get("output_growth_peak_sampled_bytes", 0) for row in ledger_rows
        ),
    },
    "execution_binaries": [
        {
            "label": "A3 palette anatomy candidate V02",
            **record(OUT / "idx-anatomy-a3-palette-v02.exe"),
            "cargo_features": ["idx_p2_alchemist", "ig01m_instrument"],
            "compiled_source_tree_sha256": "dad05d0eeab48e9b3f22642006ee5f5edfa199ed5d8a73e6b8069e70002bda93",
            "compiled_source_file_count": 46,
        },
        {
            "label": "P2 query benchmark V02",
            **record(OUT / "alchemist-query-bench-p2-v02.exe"),
            "cargo_features": ["idx_p2"],
            "compiled_source_tree_sha256": "dad05d0eeab48e9b3f22642006ee5f5edfa199ed5d8a73e6b8069e70002bda93",
            "compiled_source_file_count": 46,
        },
        {
            "label": "A1-P query benchmark V02",
            **record(OUT / "alchemist-query-bench-candidate-v02.exe"),
            "cargo_features": ["idx_p2_alchemist"],
            "compiled_source_tree_sha256": "dad05d0eeab48e9b3f22642006ee5f5edfa199ed5d8a73e6b8069e70002bda93",
            "compiled_source_file_count": 46,
        },
        {
            "label": "LONGPROSE P2 trace executable",
            **record(OUT / "ig01m-longprose-p2-v01.exe"),
            "cargo_features": ["idx_p2", "ig01m_instrument"],
            "compiled_source_tree_sha256": "dad05d0eeab48e9b3f22642006ee5f5edfa199ed5d8a73e6b8069e70002bda93",
            "compiled_source_file_count": 46,
        },
        {
            "label": "LONGPROSE A1-P trace executable",
            **record(OUT / "ig01m-longprose-palette-v01.exe"),
            "cargo_features": ["idx_p2_alchemist", "ig01m_instrument"],
            "compiled_source_tree_sha256": "dad05d0eeab48e9b3f22642006ee5f5edfa199ed5d8a73e6b8069e70002bda93",
            "compiled_source_file_count": 46,
        },
    ],
    "output_files": output_records,
}

index_path = CAMPAIGN / "ALCHEMIST-ARTIFACT-INDEX-V01.json"
index_path.write_text(json.dumps(index, indent=2) + "\n", encoding="utf-8")
print(json.dumps({"index": record(index_path), "source_manifest": record(source_manifest_path)}))
