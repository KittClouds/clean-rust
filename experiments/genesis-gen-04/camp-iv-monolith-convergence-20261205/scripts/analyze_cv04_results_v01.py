"""Validate and summarize the frozen CV-04A factorial and observatory outputs."""
from __future__ import annotations

import argparse
import csv
import hashlib
import json
import math
from pathlib import Path
import statistics

ARMS = ("CV0", "CV1", "CV2", "CV3")
BLOCKS = range(1, 7)
WORKLOADS = ("scale", "longprose")
SOURCE_SHA256 = "5040e20630da6f49ec55dcba25497703703f5be71394ccf4ed522220484ccd8a"
MANIFEST_SHA256 = "ff9f54e11522fec083ec3c2844cc9292075fa58459a595a9aeffe8df73ac062c"
LOCK_SHA256 = "d5b9e16816c2a5949c0e669e78690d950b936d53a6badfc5a7897d00aabd75a0"


def read_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def percentile(values, percent: int):
    ordered = sorted(values)
    if not ordered:
        return None
    index = math.ceil((len(ordered) - 1) * percent / 100)
    return ordered[index]


def quantile_summary(values):
    return {f"p{p}": percentile(values, p) for p in (50, 95, 99)}


def summarize_values(values):
    if not values:
        return {"n": 0}
    return {
        "n": len(values), "min": min(values), "median": statistics.median(values),
        "mean": statistics.fmean(values), "max": max(values),
        "p05": percentile(values, 5), "p50": percentile(values, 50), "p95": percentile(values, 95),
        "p99": percentile(values, 99),
    }


def timing_path(root: Path, workload: str, block: int, arm: str) -> Path:
    stem = f"b{block:02d}-{arm.lower()}"
    if workload == "longprose":
        stem += "-r02"
    return root / "output" / "timing" / workload / f"{stem}.json"


def validate_binding(campaign: Path, root: Path):
    binding = read_json(campaign / "receipts" / "CV-EXECUTION-BINDING-V01.json")
    for arm in binding["arms"]:
        assert arm["golden"]["checked"] == 7120 and arm["golden"]["mismatches"] == 0
        assert (root / "output" / "executables" / f"{arm['arm'].lower()}-final-timing.exe").is_file()
        assert sha256(Path(arm["executable"])) == arm["executable_sha256"]
    return binding


def analyze_timing(root: Path):
    results = {}
    query_rows = []
    valid_files = []
    parity = {}

    for workload in WORKLOADS:
        runs = {}
        for block in BLOCKS:
            runs[block] = {}
            for arm in ARMS:
                path = timing_path(root, workload, block, arm)
                result = read_json(path)
                assert result["schema"] == "genesis.convergence.native-timing/v1"
                assert result["arm"] == arm and result["block"] == block
                assert result["workload"] == workload
                identity = result["build_identity"]
                assert identity["source_tree_sha256"] == SOURCE_SHA256
                assert identity["manifest_sha256"] == MANIFEST_SHA256
                assert identity["lock_sha256"] == LOCK_SHA256
                flags = result["features"]
                assert not any(flags[key] for key in (
                    "idx_p2_quicksilver", "qs_access_counters", "ig01m_instrument",
                    "timer_or_counter_features",
                ))
                assert flags["ct1_ef"] == (arm in ("CV2", "CV3"))
                assert flags["idx_p2_alchemist"] == (arm in ("CV1", "CV3"))
                expected_rows = 160 if workload == "scale" else 180
                assert len(result["rows"]) == expected_rows
                assert result["execution"]["measured_query_rows"] == expected_rows
                runs[block][arm] = result
                valid_files.append({"path": str(path), "sha256": sha256(path),
                                    "workload": workload, "block": block, "arm": arm})

            reference = {
                (row["query_id"], row["pass"], row["query_sha256"]): row
                for row in runs[block]["CV0"]["rows"]
            }
            block_mismatches = 0
            for arm in ARMS[1:]:
                candidate = {
                    (row["query_id"], row["pass"], row["query_sha256"]): row
                    for row in runs[block][arm]["rows"]
                }
                if candidate.keys() != reference.keys():
                    block_mismatches += abs(len(candidate) - len(reference)) + len(candidate.keys() ^ reference.keys())
                for key in reference.keys() & candidate.keys():
                    left, right = reference[key], candidate[key]
                    same = (left["status"] == right["status"]
                            and left["result_fingerprint_sha256"] == right["result_fingerprint_sha256"]
                            and left["menu_ids"] == right["menu_ids"]
                            and left["packed_ids"] == right["packed_ids"])
                    block_mismatches += not same
                    query_rows.append({
                        "workload": workload, "block": block,
                        "query_id": key[0], "pass": key[1], "query_sha256": key[2],
                        "arm": arm, "cv0_elapsed_ns": left["elapsed_ns"],
                        "arm_elapsed_ns": right["elapsed_ns"],
                        "delta_ns": right["elapsed_ns"] - left["elapsed_ns"],
                        "ratio": right["elapsed_ns"] / left["elapsed_ns"],
                        "result_fingerprint_match": same,
                    })
            parity[f"{workload}-block-{block}"] = {
                "rows_per_arm": len(reference), "nonreference_output_mismatches": block_mismatches,
            }

        all_rows = {arm: [row for block in BLOCKS for row in runs[block][arm]["rows"]]
                    for arm in ARMS}
        absolute = {arm: {
            "rows": len(all_rows[arm]),
            "latency_ns": quantile_summary([row["elapsed_ns"] for row in all_rows[arm]]),
            "input_preparation_ns_median": statistics.median([
                int(runs[b][arm]["execution"]["input_preparation_ns"]) for b in BLOCKS]),
            "engine_build_compaction_ns_median": statistics.median([
                int(runs[b][arm]["execution"]["engine_build_and_compaction_ns"]) for b in BLOCKS]),
            "warmup_ns_median": statistics.median([
                int(runs[b][arm]["execution"]["warmup_ns"]) for b in BLOCKS]),
        } for arm in ARMS}

        block_ratios = {}
        block_quantiles = {}
        for arm in ARMS[1:]:
            block_ratios[arm] = {}
            for p in (50, 95, 99):
                ratios = []
                for block in BLOCKS:
                    base = quantile_summary([row["elapsed_ns"] for row in runs[block]["CV0"]["rows"]])[f"p{p}"]
                    candidate = quantile_summary([row["elapsed_ns"] for row in runs[block][arm]["rows"]])[f"p{p}"]
                    ratios.append(candidate / base)
                block_ratios[arm][f"p{p}"] = {
                    "by_block": ratios, "median": statistics.median(ratios),
                    "min": min(ratios), "max": max(ratios),
                }
            # Query-cluster ratios: six block observations and repeated long-prose passes are
            # reduced to one median per unique query digest before distribution summaries.
            grouped = {}
            for row in query_rows:
                if row["workload"] == workload and row["arm"] == arm:
                    grouped.setdefault(row["query_sha256"], []).append(row)
            cluster_ratios = [statistics.median(x["ratio"] for x in group) for group in grouped.values()]
            cluster_deltas = [statistics.median(x["delta_ns"] for x in group) for group in grouped.values()]
            block_ratios[arm]["query_cluster_ratio"] = summarize_values(cluster_ratios)
            block_ratios[arm]["query_cluster_delta_ns"] = summarize_values(cluster_deltas)

        # Treatment factorial interactions are calculated only from matched query/block rows.
        interaction_by_query = {}
        interaction_by_block = {}
        for block in BLOCKS:
            maps = {}
            for arm in ARMS:
                maps[arm] = {
                    (row["query_id"], row["pass"], row["query_sha256"]): row
                    for row in runs[block][arm]["rows"]
                }
            block_abs, block_log = [], []
            for key in maps["CV0"].keys() & maps["CV1"].keys() & maps["CV2"].keys() & maps["CV3"].keys():
                t0, t1, t2, t3 = (maps[arm][key]["elapsed_ns"] for arm in ARMS)
                absolute_interaction = t3 - t2 - t1 + t0
                log_interaction = math.log((t3 * t0) / (t2 * t1))
                row = {"absolute_ns": absolute_interaction, "log_ratio": log_interaction}
                interaction_by_query.setdefault(key[2], []).append(row)
                block_abs.append(absolute_interaction)
                block_log.append(log_interaction)
            interaction_by_block[str(block)] = {
                "matched_rows": len(block_abs),
                "absolute_ns_median": statistics.median(block_abs),
                "absolute_ns_mean": statistics.fmean(block_abs),
                "log_ratio_median": statistics.median(block_log),
                "log_ratio_mean": statistics.fmean(block_log),
            }
        cluster_abs = [statistics.median(row["absolute_ns"] for row in values)
                       for values in interaction_by_query.values()]
        cluster_log = [statistics.median(row["log_ratio"] for row in values)
                       for values in interaction_by_query.values()]
        results[workload] = {
            "valid_invocations": 24,
            "unique_query_digests": len(interaction_by_query),
            "pooled_absolute": absolute,
            "block_paired_quantile_ratios_vs_cv0": block_ratios,
            "interaction_cv3_minus_cv2_minus_cv1_plus_cv0": {
                "per_block": interaction_by_block,
                "query_cluster_absolute_ns": summarize_values(cluster_abs),
                "query_cluster_log_ratio": summarize_values(cluster_log),
            },
        }

    return results, query_rows, parity, valid_files


def analyze_memory(root: Path):
    arms = {}
    for i in range(4):
        name = f"CV{i}"
        path = root / "output" / f"CV{i}-SCALE100K-exact-capacity-final-source-r02.json"
        data = read_json(path)
        stream_p = data["exact_information_atlas"]["postings"]["ordered_stream"]
        stream_o = data["exact_information_atlas"]["occurrences"]["ordered_stream"]
        assert stream_p["exact_match"] is True and stream_o["exact_match"] is True
        assert stream_p["records_sha256"] == "eb0da6ad3aa1aaeadf7e822d88e8b0079756517bbd03fba4d1bdf495da935abe"
        assert stream_o["records_sha256"] == "82fc377f6c6df792e5e1e6bbbce7ff01561a8d692ba2399404db94ec10d38552"
        arms[name] = {
            "as_built_bytes": data["engine_live_bytes"],
            "compacted_bytes": data["engine_live_after_capacity_treatment_bytes"],
            "exact_capacity_reduction_bytes": data["engine_live_bytes"] - data["engine_live_after_capacity_treatment_bytes"],
            "construction_peak_extra_bytes": data["construction_peak_extra_bytes"],
            "compaction_elapsed_ns": data["capacity_treatment"]["elapsed_ns"],
            "component_lengths_and_capacities": data["components"],
            "receipt_path": str(path), "receipt_sha256": sha256(path),
        }
    def interaction(field):
        return arms["CV3"][field] - arms["CV2"][field] - arms["CV1"][field] + arms["CV0"][field]
    ref = arms["CV0"]["compacted_bytes"]
    isolated_impact = ref - arms["CV1"]["compacted_bytes"]
    isolated_identity = ref - arms["CV2"]["compacted_bytes"]
    combined = ref - arms["CV3"]["compacted_bytes"]
    return {
        "arms": arms,
        "factorial_interaction_bytes": {
            "as_built": interaction("as_built_bytes"),
            "compacted": interaction("compacted_bytes"),
            "construction_peak_extra": interaction("construction_peak_extra_bytes"),
        },
        "compacted_savings_vs_cv0": {
            "impact_only_cv1_bytes": isolated_impact,
            "identity_only_cv2_bytes": isolated_identity,
            "combined_cv3_bytes": combined,
            "combined_realization_ratio": combined / (isolated_impact + isolated_identity),
            "cv1_percent": isolated_impact / ref * 100,
            "cv2_percent": isolated_identity / ref * 100,
            "cv3_percent": combined / ref * 100,
        },
        "as_built_savings_vs_cv0": {
            arm: arms["CV0"]["as_built_bytes"] - arms[arm]["as_built_bytes"]
            for arm in ("CV1", "CV2", "CV3")
        },
    }


def analyze_observatory(root: Path):
    output = {}
    for workload in ("scale", "longprose"):
        arms = {}
        for i in range(4):
            arm = f"CV{i}"
            path = root / "output" / "observatory" / f"cv{i}-{workload}-r02.json"
            data = read_json(path)
            assert data["schema"] == "genesis.convergence.cost-observatory/v2"
            assert len(data["access_regimes"]) == 8
            levels = {}
            for level in data["levels"]:
                assert len(set(level["output_checksums"])) == 1
                ns_per_op = [elapsed / level["operations_per_sample"] for elapsed in level["elapsed_ns"]]
                levels[level["name"]] = {
                    "operations_per_sample": level["operations_per_sample"],
                    "ns_per_operation_median": statistics.median(ns_per_op),
                    "ns_per_operation_min": min(ns_per_op),
                    "ns_per_operation_max": max(ns_per_op),
                    "operations_per_second_median": 1e9 / statistics.median(ns_per_op),
                    "checksum": level["output_checksums"][0],
                }
            regimes = {}
            for regime in data["access_regimes"]:
                if regime["name"] == "rotating_disjoint_list_buckets":
                    assert len(set(regime["output_checksums"])) == 6
                else:
                    assert len(set(regime["output_checksums"])) == 1
                counts = regime["selected_postings_per_sample"]
                ns_op = [elapsed / count for elapsed, count in zip(regime["elapsed_ns"], counts)
                         if count > 0]
                regimes[regime["name"]] = {
                    "selected_lists_by_repetition": regime["selected_lists_per_sample"],
                    "selected_postings_by_repetition": counts,
                    "ns_per_posting_median": statistics.median(ns_op) if ns_op else None,
                    "checksums_by_repetition": regime["output_checksums"],
                }
            arms[arm] = {"levels": levels, "access_regimes": regimes,
                         "diagnostic_scratch_bytes": data["execution"]["scratch_bytes"],
                         "source_tree_sha256": data["build_identity"]["source_tree_sha256"],
                         "receipt_sha256": sha256(path)}
        for name in arms["CV0"]["levels"]:
            checks = {arms[arm]["levels"][name]["checksum"] for arm in ARMS}
            if len(checks) != 1:
                raise AssertionError(f"observatory checksum mismatch: {workload}/level/{name}")
        for name in arms["CV0"]["access_regimes"]:
            repetitions = len(arms["CV0"]["access_regimes"][name]["checksums_by_repetition"])
            for repetition in range(repetitions):
                checks = {arms[arm]["access_regimes"][name]["checksums_by_repetition"][repetition]
                          for arm in ARMS}
                if len(checks) != 1:
                    raise AssertionError(f"observatory checksum mismatch: {workload}/regime/{name}/{repetition}")
        output[workload] = arms
    return output


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--campaign", required=True, type=Path)
    parser.add_argument("--root", required=True, type=Path)
    args = parser.parse_args()
    campaign, root = args.campaign.resolve(), args.root.resolve()
    binding = validate_binding(campaign, root)
    timing, pairs, parity, valid_files = analyze_timing(root)
    memory = analyze_memory(root)
    observatory = analyze_observatory(root)

    failures_dir = root / "output" / "timing" / "longprose"
    failed_logs = sorted(failures_dir.glob("b[0-9][0-9]-cv[0-3].log"))
    assert len(failed_logs) == 24
    assert all("LONGPROSE_DEV_V01_SECTIONS.json" in p.read_text(encoding="utf-8", errors="replace")
               and "EXIT_CODE: 1" in p.read_text(encoding="utf-8", errors="replace") for p in failed_logs)
    ledger = [json.loads(line) for line in (campaign / "receipts" / "CV-RESOURCE-LEDGER-V01.jsonl").read_text(encoding="utf-8").splitlines()]
    resource = {
        "supervised_attempts": len(ledger),
        "cumulative_active_seconds": ledger[-1]["cumulative_seconds_after"],
        "ceiling_seconds": 5400,
        "peak_sampled_disk_growth_bytes": max(row["disk_growth_peak_sampled_bytes"] for row in ledger),
        "disk_growth_ceiling_bytes": 8 * 1024**3,
        "maximum_observed_job_commit_bytes": max(row["job_peak_commit_bytes"] for row in ledger),
        "job_commit_ceiling_bytes": 4 * 1024**3,
        "failed_pre_measurement_longprose_attempts": len(failed_logs),
    }
    document = {
        "schema": "genesis.convergence.analysis/v1",
        "campaign": "MONOLITH-IV-G3C-CONVERGENCE",
        "execution_binding": str(campaign / "receipts" / "CV-EXECUTION-BINDING-V01.json"),
        "execution_binding_sha256": sha256(campaign / "receipts" / "CV-EXECUTION-BINDING-V01.json"),
        "protocol_sha256": binding["protocol"]["sha256"],
        "source_tree_sha256": SOURCE_SHA256,
        "valid_native_invocations": 48,
        "valid_timing_files": valid_files,
        "output_parity": parity,
        "longprose_recovery_addendum": {
            "path": str(campaign / "receipts" / "CV-04A-LONGPROSE-INVOCATION-REPAIR-V01.json"),
            "sha256": sha256(campaign / "receipts" / "CV-04A-LONGPROSE-INVOCATION-REPAIR-V01.json"),
        },
        "query_paired_differences_csv": "CV-04A-QUERY-PAIRED-DELTA-V02.csv",
        "timing": timing,
        "memory": memory,
        "observatory": observatory,
        "resource_accounting": resource,
        "interpretation_limits": [
            "All latency results are descriptive; no inferential claim or universal latency penalty is made.",
            "Repeated blocks and long-prose passes are paired repeated observations, not independent samples.",
            "Pooled percentiles describe the frozen workloads and are supplemented by block-paired and query-clustered summaries.",
            "The observatory Level 4 consumer is a deterministic max-pool kernel using exact impact*q and strict greater-than updates; it is not a complete native grouped retrieval invocation.",
            "The observatory reports software elapsed time and deterministic output checksums, not hardware performance counters or measured memory traffic.",
        ],
    }

    analysis_path = root / "output" / "CV-04A-ANALYSIS-V02.json"
    csv_path = root / "output" / "CV-04A-QUERY-PAIRED-DELTA-V02.csv"
    for path in (analysis_path, csv_path):
        if path.exists():
            raise FileExistsError(f"refusing to overwrite analysis artifact: {path}")
    with analysis_path.open("x", encoding="utf-8", newline="") as handle:
        json.dump(document, handle, indent=2, sort_keys=True)
        handle.write("\n")
    fieldnames = ["workload", "block", "query_id", "pass", "query_sha256", "arm",
                  "cv0_elapsed_ns", "arm_elapsed_ns", "delta_ns", "ratio", "result_fingerprint_match"]
    with csv_path.open("x", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(pairs)
    print(json.dumps({"analysis": str(analysis_path), "analysis_sha256": sha256(analysis_path),
                      "query_pairs": len(pairs), "csv": str(csv_path),
                      "csv_sha256": sha256(csv_path), "parity_mismatches": sum(
                          item["nonreference_output_mismatches"] for item in parity.values()),
                      "valid_invocations": 48, "failed_startup_attempts_preserved": len(failed_logs)},
                     indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
