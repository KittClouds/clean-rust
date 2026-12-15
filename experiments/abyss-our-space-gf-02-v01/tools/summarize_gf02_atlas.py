#!/usr/bin/env python3
"""Summarize the frozen GF-02 raw runs into reproducible atlas tables."""
from __future__ import annotations

import csv
import json
import statistics
from collections import Counter, defaultdict
from pathlib import Path

from verify_gf02_results_v04 import ancestor, read_fixture

ROOT = Path(__file__).resolve().parents[1]
POPULATION = ROOT / "results/gf02/POPULATION-MANIFEST-GF02-V02.json"
RUNS = {
    "DEV": ("DEV-A05", "DEV-RESOURCE-MONITOR-V06.json", "INDEPENDENT-PARITY-RECEIPT-DEV-V06.json"),
    "SELECT": ("SELECT-A04", "SELECT-RESOURCE-MONITOR-V04.json", "INDEPENDENT-PARITY-RECEIPT-SELECT-V05.json"),
    "STRESS": ("STRESS-A04", "STRESS-RESOURCE-MONITOR-V04.json", "INDEPENDENT-PARITY-RECEIPT-STRESS-V05.json"),
}
FIXTURE_COLUMNS = {
    "A2b_INTERVAL": ("interval_status", "interval_ns", "interval_bytes"),
    "A2c_CHAIN_SUFFIX": ("chain_status", "chain_ns", "chain_bytes"),
    "A2a_EDGE_INDEXED": ("residual_edge_status", "residual_edge_ns", "residual_edge_bytes"),
    "A2a_HEAD_GROUPED": ("residual_head_status", "residual_head_ns", "residual_head_bytes"),
    "A2a_TAIL_GROUPED": ("residual_tail_status", "residual_tail_ns", "residual_tail_bytes"),
    "A2a_ASYMMETRIC": ("residual_asym_status", "residual_asym_ns", "residual_asym_bytes"),
    "A3_LCA": ("incidence_status", "incidence_ns", "forest_bytes"),
    "A3_SPARSE_L1": ("incidence_status", "incidence_ns", "incidence_bytes"),
}
QUERY_NAMES = (
    "A0_BFS", "A0_TOPO_FILTER", "A2b_INTERVAL", "A2c_CHAIN_SUFFIX",
    "A2a_EdgeIndexed", "A2a_HeadGrouped", "A2a_TailGrouped",
    "A2a_Asymmetric", "A3_LCA", "A3_SPARSE_L1",
)


def read_tsv(path: Path) -> list[dict[str, str]]:
    with path.open(encoding="utf-8", newline="") as stream:
        return list(csv.DictReader(stream, delimiter="\t"))


def number(row: dict[str, str], key: str, default: int = 0) -> int:
    try:
        return int(row[key])
    except (KeyError, ValueError):
        return default


def median(values: list[float | int]) -> float | int | None:
    return statistics.median(values) if values else None


def fixture_residuals(n: int, edges: list[tuple[int, int, int, int, int]]) -> dict[str, int]:
    incoming: list[int | None] = [None] * n
    relation_edges = [edge for edge in edges if edge[3] == 1]
    for source, target, _sid, _relation, _weight in relation_edges:
        if incoming[target] is None or source < incoming[target]:
            incoming[target] = source
    parent = incoming
    tails: set[int] = set()
    heads: set[int] = set()
    residual_count = 0
    redundant_count = 0
    for source, target, _sid, _relation, _weight in relation_edges:
        if parent[target] == source:
            continue
        if ancestor(parent, source, target):
            redundant_count += 1
        else:
            residual_count += 1
            tails.add(source)
            heads.add(target)
    return {
        "relation_edges": len(relation_edges),
        "residual_edges": residual_count,
        "redundant_nonforest_edges": redundant_count,
        "unique_residual_tails": len(tails),
        "unique_residual_heads": len(heads),
        "head_groups": len(heads),
        "tail_groups": len(tails),
        "edge_groups": residual_count,
        "min_endpoint_groups": min(len(tails), len(heads)),
    }


def main() -> None:
    population = json.loads(POPULATION.read_text(encoding="utf-8"))
    population_rows = population["fixtures"]
    population_by_key = {(row["role"], Path(row["file"]).name): row for row in population_rows}
    output_root = ROOT / "results/gf02"

    all_fixture_rows: list[dict[str, str]] = []
    all_query_rows: list[dict[str, str]] = []
    all_witness_rows: list[dict[str, str]] = []
    all_mutation_rows: list[dict[str, str]] = []
    all_forest_rows: list[dict[str, str]] = []
    all_distance_rows: list[dict[str, str]] = []
    parity = {}
    resources = {}
    run_paths = {}
    for role, (attempt, resource_name, parity_name) in RUNS.items():
        run_dir = output_root / "attempts" / attempt
        run_paths[role] = run_dir
        all_fixture_rows.extend(read_tsv(run_dir / "fixtures.tsv"))
        all_query_rows.extend(read_tsv(run_dir / "query-metrics.tsv"))
        all_witness_rows.extend(read_tsv(run_dir / "witness-index.tsv"))
        all_mutation_rows.extend(read_tsv(run_dir / "mutations.tsv"))
        all_forest_rows.extend(read_tsv(run_dir / "forest-sensitivity.tsv"))
        all_distance_rows.extend(read_tsv(run_dir / "distance.tsv"))
        parity[role] = json.loads((output_root / parity_name).read_text(encoding="utf-8"))
        resources[role] = json.loads((output_root / resource_name).read_text(encoding="utf-8"))

    fixture_lookup = {(row["role"], row["file"]): row for row in all_fixture_rows}
    query_lookup = defaultdict(dict)
    for row in all_query_rows:
        query_lookup[(row["role"], row["file"])][row["operation"]] = row

    populations = {}
    for role in RUNS:
        fixtures = [row for row in population_rows if row["role"] == role]
        populations[role] = {
            "fixture_count": len(fixtures),
            "objects": sum(row["vertices"] for row in fixtures),
            "typed_relations": sum(row["edges"] for row in fixtures),
            "fixture_bytes": sum(row["bytes"] for row in fixtures),
            "largest_fixture_bytes": max(row["bytes"] for row in fixtures),
            "object_sizes": dict(sorted(Counter(row["vertices"] for row in fixtures).items())),
            "shape_counts": dict(sorted(Counter(row["shape"] for row in fixtures).items())),
        }

    candidate_costs = {}
    candidate_names = ["A0_CSR_BFS", "A0_TOPO_FILTER", *FIXTURE_COLUMNS.keys()]
    for candidate in candidate_names:
        fixture_data = []
        for row in all_fixture_rows:
            if candidate == "A0_CSR_BFS":
                fixture_data.append((row, number(row, "csr_ns"), number(row, "csr_bytes"), "admitted"))
            elif candidate == "A0_TOPO_FILTER":
                fixture_data.append((row, 0, 0, "admitted"))
            else:
                status_col, ns_col, bytes_col = FIXTURE_COLUMNS[candidate]
                fixture_data.append((row, number(row, ns_col), number(row, bytes_col), row[status_col]))
        admitted = [(row, ns, size) for row, ns, size, status in fixture_data if status == "admitted"]
        query_key = {
            "A0_CSR_BFS": "A0_BFS",
            "A0_TOPO_FILTER": "A0_TOPO_FILTER",
            "A2a_EDGE_INDEXED": "A2a_EdgeIndexed",
            "A2a_HEAD_GROUPED": "A2a_HeadGrouped",
            "A2a_TAIL_GROUPED": "A2a_TailGrouped",
            "A2a_ASYMMETRIC": "A2a_Asymmetric",
        }.get(candidate, candidate)
        p50_values = []
        p95_values = []
        paired_ratios = []
        for row, _ns, _size in admitted:
            key = (row["role"], row["file"])
            metrics = query_lookup[key]
            if query_key not in metrics:
                continue
            p50_values.append(number(metrics[query_key], "p50_ns"))
            p95_values.append(number(metrics[query_key], "p95_ns"))
            baseline = metrics.get("A0_BFS")
            if baseline and number(baseline, "p50_ns") > 0:
                paired_ratios.append(number(metrics[query_key], "p50_ns") / number(baseline, "p50_ns"))
        refusals = Counter(status for _row, _ns, _size, status in fixture_data if status.startswith("refused:"))
        not_applicable = sum(status != "admitted" and not status.startswith("refused:") for _row, _ns, _size, status in fixture_data)
        candidate_costs[candidate] = {
            "fixture_admissions": len(admitted),
            "resource_refusals": dict(refusals),
            "not_applicable_or_not_tree": not_applicable,
            "median_build_ns": median([ns for _row, ns, _size in admitted]),
            "median_retained_bytes": median([size for _row, _ns, size in admitted]),
            "median_query_p50_ns": median(p50_values),
            "median_query_p95_ns": median(p95_values),
            "median_paired_p50_ratio_to_a0_bfs": median(paired_ratios),
            "paired_ratio_fixture_count": len(paired_ratios),
            "timing_note": "Per-fixture samples use 8 repetitions; sub-clock-resolution values are rounded to integer nanoseconds. Ratios are descriptive, not qualification gates.",
        }

    endpoint_rows = []
    for role in RUNS:
        for item in (row for row in population_rows if row["role"] == role):
            key = (role, Path(item["file"]).name)
            metrics = fixture_lookup[key]
            if metrics["dag"] != "true":
                continue
            n, edges = read_fixture(ROOT / item["file"])[1:]
            residual = fixture_residuals(n, edges)
            candidate_storage = {
                "edge_indexed_bytes": number(metrics, "residual_edge_bytes"),
                "head_grouped_bytes": number(metrics, "residual_head_bytes"),
                "tail_grouped_bytes": number(metrics, "residual_tail_bytes"),
                "asymmetric_bytes": number(metrics, "residual_asym_bytes"),
            }
            base_bytes = candidate_storage["edge_indexed_bytes"]
            endpoint_rows.append({
                "role": role,
                "file": item["file"],
                "shape": item["shape"],
                "vertices": n,
                **residual,
                "head_group_ratio_to_edges": (residual["unique_residual_heads"] / residual["residual_edges"] if residual["residual_edges"] else None),
                "tail_group_ratio_to_edges": (residual["unique_residual_tails"] / residual["residual_edges"] if residual["residual_edges"] else None),
                "candidate_storage_bytes": candidate_storage,
                "head_storage_saving_vs_edge_bytes": (base_bytes - candidate_storage["head_grouped_bytes"] if base_bytes and candidate_storage["head_grouped_bytes"] else None),
                "tail_storage_saving_vs_edge_bytes": (base_bytes - candidate_storage["tail_grouped_bytes"] if base_bytes and candidate_storage["tail_grouped_bytes"] else None),
                "index_status": {name: metrics[col] for name, col in (("edge", "residual_edge_status"), ("head", "residual_head_status"), ("tail", "residual_tail_status"), ("asymmetric", "residual_asym_status"))},
            })

    endpoint_by_shape = defaultdict(list)
    for row in endpoint_rows:
        endpoint_by_shape[row["shape"]].append(row)
    endpoint_summary = {}
    for shape, rows in sorted(endpoint_by_shape.items()):
        endpoint_summary[shape] = {
            "fixtures": len(rows),
            "median_residual_edges": median([row["residual_edges"] for row in rows]),
            "median_head_group_ratio": median([row["head_group_ratio_to_edges"] for row in rows if row["head_group_ratio_to_edges"] is not None]),
            "median_tail_group_ratio": median([row["tail_group_ratio_to_edges"] for row in rows if row["tail_group_ratio_to_edges"] is not None]),
            "head_grouped_storage_wins": sum(row["head_storage_saving_vs_edge_bytes"] is not None and row["head_storage_saving_vs_edge_bytes"] > 0 for row in rows),
            "tail_grouped_storage_wins": sum(row["tail_storage_saving_vs_edge_bytes"] is not None and row["tail_storage_saving_vs_edge_bytes"] > 0 for row in rows),
        }

    interval_chain = []
    for row in all_fixture_rows:
        n = number(row, "n")
        interval_chain.append({
            "role": row["role"], "file": row["file"], "vertices": n,
            "shape": population_by_key[(row["role"], row["file"])]["shape"],
            "interval_status": row["interval_status"],
            "interval_build_ns": number(row, "interval_ns"),
            "interval_bytes": number(row, "interval_bytes"),
            "interval_runs": number(row, "interval_runs"),
            "interval_runs_per_vertex": number(row, "interval_runs") / n if n else None,
            "interval_max_runs_per_row": number(row, "interval_max_runs"),
            "chain_status": row["chain_status"],
            "chain_build_ns": number(row, "chain_ns"),
            "chain_bytes": number(row, "chain_bytes"),
            "chain_count": number(row, "chain_count"),
            "mean_chain_len": n / number(row, "chain_count") if number(row, "chain_count") else None,
            "max_chain_len": number(row, "chain_max_len"),
        })
        interval_chain[-1]["shape"] = population_by_key[(row["role"], row["file"])]["shape"]

    interval_chain_by_shape = defaultdict(list)
    for row in interval_chain:
        interval_chain_by_shape[row["shape"]].append(row)
    interval_chain_shape_summary = {}
    for shape, rows in sorted(interval_chain_by_shape.items()):
        interval_admitted = [row for row in rows if row["interval_status"] == "admitted"]
        chain_admitted = [row for row in rows if row["chain_status"] == "admitted"]
        interval_chain_shape_summary[shape] = {
            "fixtures": len(rows),
            "interval_admitted": len(interval_admitted),
            "interval_refused": sum(row["interval_status"].startswith("refused:") for row in rows),
            "median_interval_runs_per_vertex": median([row["interval_runs_per_vertex"] for row in interval_admitted]),
            "median_interval_max_runs_per_row": median([row["interval_max_runs_per_row"] for row in interval_admitted]),
            "median_interval_bytes": median([row["interval_bytes"] for row in interval_admitted]),
            "chain_admitted": len(chain_admitted),
            "chain_refused": sum(row["chain_status"].startswith("refused:") for row in rows),
            "median_chain_count": median([row["chain_count"] for row in chain_admitted]),
            "median_mean_chain_len": median([row["mean_chain_len"] for row in chain_admitted]),
            "median_max_chain_len": median([row["max_chain_len"] for row in chain_admitted]),
            "median_chain_bytes": median([row["chain_bytes"] for row in chain_admitted]),
        }

    forest_groups = defaultdict(list)
    forest_refusals = Counter()
    for row in all_forest_rows:
        key = (row["role"], row["file"])
        if row["status"] == "admitted":
            forest_groups[key].append({"policy": row["policy"], "residual_edges": number(row, "residual_edges"), "index_bytes": number(row, "index_bytes"), "build_ns": number(row, "build_ns"), "mismatches": number(row, "mismatches")})
        else:
            forest_refusals[row["status"]] += 1
    forest_variation = []
    for key, rows in forest_groups.items():
        residuals = [row["residual_edges"] for row in rows]
        sizes = [row["index_bytes"] for row in rows]
        forest_variation.append({
            "role": key[0], "file": key[1], "admitted_policies": len(rows),
            "residual_edge_min": min(residuals), "residual_edge_max": max(residuals),
            "index_bytes_min": min(sizes), "index_bytes_max": max(sizes),
            "index_bytes_relative_range": (max(sizes) - min(sizes)) / max(sizes) if max(sizes) else 0,
            "policy_rows": rows,
        })

    witness_summary = {}
    witness_by_candidate = defaultdict(list)
    for row in all_witness_rows:
        witness_by_candidate[row["candidate"]].append(row)
    for name, rows in sorted(witness_by_candidate.items()):
        ratios = [number(row, "indexed_ns") / number(row, "baseline_ns") for row in rows if number(row, "baseline_ns") > 0]
        witness_summary[name] = {
            "fixture_rows": len(rows),
            "sample_queries": sum(number(row, "sample_queries") for row in rows),
            "reachable_queries": sum(number(row, "reachable") for row in rows),
            "witness_mismatches": sum(number(row, "mismatches") for row in rows),
            "baseline_elapsed_ns": sum(number(row, "baseline_ns") for row in rows),
            "indexed_elapsed_ns": sum(number(row, "indexed_ns") for row in rows),
            "median_indexed_to_bfs_elapsed_ratio": median(ratios),
            "baseline_evidence_bytes": sum(number(row, "baseline_evidence_bytes") for row in rows),
            "candidate_evidence_bytes": sum(number(row, "candidate_evidence_bytes") for row in rows),
            "evidence_byte_delta": sum(number(row, "candidate_evidence_bytes") - number(row, "baseline_evidence_bytes") for row in rows),
            "baseline_path_edges": sum(number(row, "baseline_path_edges") for row in rows),
            "candidate_path_edges": sum(number(row, "candidate_path_edges") for row in rows),
            "aggregate_indexed_to_bfs_elapsed_ratio": (
                sum(number(row, "indexed_ns") for row in rows) / sum(number(row, "baseline_ns") for row in rows)
                if sum(number(row, "baseline_ns") for row in rows) else None
            ),
            "slower_than_bfs_fixture_rows": sum(ratio > 1 for ratio in ratios),
            "max_indexed_to_bfs_fixture_elapsed_ratio": max(ratios) if ratios else None,
        }

    mutation_summary = {"cases": len(all_mutation_rows), "scenarios": {}, "independent_pairs": sum(parity["DEV"].get("mutation_pairs", 0) for _ in [0]), "independent_mismatches": parity["DEV"].get("mutation_mismatches", {})}
    mutation_by_scenario = defaultdict(list)
    for row in all_mutation_rows:
        mutation_by_scenario[row["scenario"]].append(row)
    for scenario, rows in sorted(mutation_by_scenario.items()):
        mutation_summary["scenarios"][scenario] = {
            "cases": len(rows),
            "statuses": dict(Counter(row["status"] for row in rows)),
            "median_prep_ns": median([number(row, "mutation_prep_ns") for row in rows]),
            "median_full_rebuild_ns": median([number(row, "rebuild_ns") for row in rows]),
            "median_old_generation_bytes": median([number(row, "old_retained_bytes") for row in rows]),
            "median_new_generation_bytes": median([number(row, "new_retained_bytes") for row in rows]),
            "median_two_generation_overlap_bytes": median([number(row, "overlap_bytes") for row in rows]),
            "max_two_generation_overlap_bytes": max(number(row, "overlap_bytes") for row in rows),
            "pair_checks": sum(number(row, "query_count") for row in rows),
            "mismatches": sum(number(row, "mismatches") for row in rows),
        }

    distance_rows = defaultdict(list)
    for row in all_distance_rows:
        distance_rows[row["metric"]].append(row)
    distance_summary = {
        name: {
            "fixture_rows": len(rows),
            "queries": sum(number(row, "queries") for row in rows),
            "mismatches": sum(number(row, "mismatches") for row in rows),
            "pseudometric_rows": sum(row["strict_or_pseudo"] == "pseudometric" for row in rows),
            "strict_metric_rows": sum(row["strict_or_pseudo"] == "strict_metric" for row in rows),
            "incidence_nnz_median": median([number(row, "incidence_nnz") for row in rows]),
            "incidence_bytes_median": median([number(row, "incidence_bytes") for row in rows]),
        }
        for name, rows in distance_rows.items()
    }

    resource_frontier = {}
    for role, resource in resources.items():
        rows = [row for row in all_fixture_rows if row["role"] == role]
        resource_frontier[role] = {
            **resource,
            "fixtures": len(rows),
            "largest_fixture_bytes": max(number(row, "fixture_bytes") for row in rows),
            "max_retained_generation_bytes": max(number(row, "retained_generation_bytes") for row in rows),
            "candidate_refusals": parity[role].get("candidate_refusals", {}),
            "forest_sensitivity_refusals": parity[role].get("forest_sensitivity_refusals", {}),
        }

    result = {
        "schema": "abyss.gf02.structural-atlas-metrics.v1",
        "campaign": "abyss-our-space-gf-02-v01",
        "qualification": "HOLD",
        "population_identity": {"fixture_manifest": "results/gf02/POPULATION-MANIFEST-GF02-V02.json", "fixture_count": len(population_rows), "roles": populations},
        "attempts": {role: RUNS[role][0] for role in RUNS},
        "independent_parity": parity,
        "candidate_cost_frontier": candidate_costs,
        "endpoint_factorization": {"forest_policy": "LowestParentId", "fixtures": endpoint_rows, "by_shape": endpoint_summary},
        "interval_chain_frontier": {"fixtures": interval_chain, "by_shape": interval_chain_shape_summary},
        "forest_sensitivity": {"fixtures": forest_variation, "resource_refusals": dict(forest_refusals)},
        "witness_economics": witness_summary,
        "lifecycle_economics": mutation_summary,
        "distance_frontier": distance_summary,
        "resource_frontier": resource_frontier,
        "timing_limitations": [
            "Point timings are per-fixture samples with eight repetitions and integer nanosecond output; very small operations quantize to 0 or 12 ns.",
            "No isolated cold-cache run, thermal control, criterion distribution, or external production workload was measured.",
            "A0 BFS versus index query ratios are descriptive samples, not admission thresholds or universal speed claims.",
            "Evidence delivery byte counts represent 32-bit source IDs only and exclude transport framing and provenance envelopes.",
        ],
    }
    target = output_root / "STRUCTURAL-ATLAS-METRICS-GF02-V02.json"
    target.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({
        "output": str(target),
        "populations": populations,
        "candidate_costs": candidate_costs,
        "endpoint_by_shape": endpoint_summary,
        "witness_economics": witness_summary,
        "lifecycle_economics": mutation_summary,
        "resource_frontier": resource_frontier,
    }, indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
