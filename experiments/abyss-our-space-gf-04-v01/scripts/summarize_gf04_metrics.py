"""Aggregate raw GF-04 measurements without changing the frozen inputs."""
from __future__ import annotations
import json
import statistics
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RUN = ROOT / "results" / "gf04-v03"


def aux(text: str) -> dict[str, str]:
    result = {}
    for field in text.split(";"):
        if "=" in field:
            key, value = field.split("=", 1)
            result[key] = value
    return result


def median(values: list[float]) -> float:
    return statistics.median(values) if values else 0.0


def main() -> None:
    manifest = json.loads((ROOT / "POPULATION-MANIFEST-GF04-V01.json").read_text(encoding="utf-8"))
    resource = json.loads((ROOT / "results/GF04-GUARDED-RUN-RESOURCE-V03.json").read_text(encoding="utf-8"))
    rows = [line.split("\t") for line in (RUN / "GF04-RUST-RAW-V01.tsv").read_text(encoding="utf-8").splitlines()[1:]]
    by_gen = {}
    for entry in manifest["entries"]:
        role_code = manifest["roles"].index(entry["role"])
        family_code = manifest["families"].index(entry["family"])
        gen = f"gf04-r{role_code}-f{family_code}-s{entry['seed']}"
        by_gen[gen] = entry
    blocks = [r for r in rows if r[0] == "block"]
    schedules = {}
    total_full = total_acquired = 0
    for r in blocks:
        generation, name = r[3], r[5].removesuffix("_coordinates")
        entry = by_gen[generation]
        full = entry["objects"] * entry["dimensions"]
        acquired = int(r[6]); elapsed = int(aux(r[7])["elapsed_ns"])
        ref = int(aux(r[7])["reference_exact_ns"])
        stats = schedules.setdefault(name, {"queries": 0, "full_coordinates": 0, "acquired_coordinates": 0,
            "elapsed_ns": [], "reference_exact_ns": [], "ratio_to_exact_scan": [], "rounds": []})
        stats["queries"] += 1; stats["full_coordinates"] += full; stats["acquired_coordinates"] += acquired
        stats["elapsed_ns"].append(elapsed); stats["reference_exact_ns"].append(ref)
        stats["ratio_to_exact_scan"].append(elapsed / max(1, ref))
        stats["rounds"].append(int(aux(r[7])["rounds"]))
        total_full += full; total_acquired += acquired
    for stats in schedules.values():
        full = stats.pop("full_coordinates")
        acquired = stats.pop("acquired_coordinates")
        for key in ("elapsed_ns", "reference_exact_ns", "ratio_to_exact_scan", "rounds"):
            vals = stats.pop(key)
            stats[f"median_{key}"] = median(vals)
            if key == "ratio_to_exact_scan": stats["max_ratio_to_exact_scan"] = max(vals)
        stats["coordinates_acquired"] = acquired
        stats["logical_coordinates_saved"] = full - acquired
        stats["logical_selectivity"] = (full - acquired) / full

    bitplane_rows = [r for r in rows if r[0] == "bitplane"]
    bitplanes = []
    for r in bitplane_rows:
        values = aux(r[7]); entry = by_gen[r[3]]
        bitplanes.append({"role": entry["role"], "family": entry["family"],
            "certified_planes": int(r[6]), "membership_plane": int(values["membership_plane"]),
            "ordering_plane": int(values["ordering_plane"]), "storage_bytes": int(values["storage_bytes"]),
            "candidate_source_bytes": int(values["source_bytes"]),
            "payload_to_source_ratio": int(values["storage_bytes"]) / int(values["source_bytes"]),
            "logical_bits_acquired": int(values["logical_bits"]),
            "progressive_certificate_ns": int(values["progressive_certificate_ns"]),
            "direct_compressed_ns": int(values["direct_compressed_ns"]),
            "median_direct_exact_ns": int(values["median_direct_exact_ns"]),
            "direct_compressed_to_exact_time_ratio": int(values["direct_compressed_ns"]) / max(1, int(values["median_direct_exact_ns"]))})
    bitplane_summary = {
        "certified_plane_distribution": {str(p): sum(1 for r in bitplanes if r["certified_planes"] == p)
                                         for p in sorted({r["certified_planes"] for r in bitplanes})},
        "early_certificates_before_all_13_planes": sum(1 for r in bitplanes if r["certified_planes"] < 13),
        "zero_query_control_plane": next((r["certified_planes"] for r in bitplanes if r["family"] == "zero_query" and r["role"] == "DEV"), None),
        "median_compressed_payload_to_source_ratio": median([r["payload_to_source_ratio"] for r in bitplanes]),
        "median_direct_compressed_time_ratio": median([r["direct_compressed_to_exact_time_ratio"] for r in bitplanes]),
        "median_progressive_certificate_ns": median([r["progressive_certificate_ns"] for r in bitplanes]),
        "median_direct_compressed_ns": median([r["direct_compressed_ns"] for r in bitplanes]),
        "median_direct_exact_ns": median([r["median_direct_exact_ns"] for r in bitplanes]),
        "total_packed_payload_bytes": sum(r["storage_bytes"] for r in bitplanes),
        "total_authoritative_candidate_bytes_retained": sum(r["candidate_source_bytes"] for r in bitplanes),
        "per_fixture": bitplanes,
    }

    coverage_rows = [r for r in rows if r[0] == "coverage"]
    cover_stats = []
    for r in coverage_rows:
        a = aux(r[7]); total = int(a["total_boxes"]); refined = int(r[6]); eliminated = int(a["eliminated_boxes"])
        cover_stats.append({"role": r[1], "family": r[2], "objects": int(a["covered_candidates"]),
            "boxes": total, "refined": refined, "eliminated": eliminated,
            "candidate_fraction_exactly_scored": min(1.0, refined * 256 / int(a["covered_candidates"]))})
    coverage_summary = {"runs": len(cover_stats), "boxes_total": sum(x["boxes"] for x in cover_stats),
        "boxes_eliminated": sum(x["eliminated"] for x in cover_stats),
        "boxes_refined": sum(x["refined"] for x in cover_stats), "per_fixture": cover_stats}
    exact_time = {r[3]: int(aux(r[7])["median_direct_exact_ns"]) for r in bitplane_rows}
    coverage_times = []
    for r in coverage_rows:
        elapsed = int(aux(r[7])["elapsed_ns"])
        coverage_times.append(elapsed / max(1, exact_time[r[3]]))
    coverage_summary["median_elapsed_to_exact_scan_ratio"] = median(coverage_times)
    coverage_summary["max_elapsed_to_exact_scan_ratio"] = max(coverage_times)

    diff_rows = [r for r in rows if r[0] == "differential"]
    differential = []
    for r in diff_rows:
        entry = by_gen[r[3]]; a = aux(r[7])
        differential.append({"role": r[1], "family": r[2], "group": int(r[5].split("_")[1]),
            "representation_bytes": int(r[6]), "raw_bytes": int(a["raw_bytes"]),
            "pairwise_metadata_bytes": int(a["pair_bytes"]),
            "overlapping_generation_peak_bytes": int(a["overlapping_generation_peak_bytes"]),
            "storage_ratio_to_raw": int(r[6]) / int(a["raw_bytes"]),
            "mean_abs_residual": float(a["mean_abs_residual"]), "max_abs_residual": int(a["max_abs_residual"]),
            "build_ns": int(a["build_ns"]), "query_ns": int(a["query_ns"])})
    differential_summary = {"arms": len(differential), "group_sizes": [4, 8, 16],
        "median_factored_to_dense_ratio": median([x["storage_ratio_to_raw"] for x in differential]),
        "by_family": {family: {"median_residual_mean_abs": median([x["mean_abs_residual"] for x in differential if x["family"] == family]),
                               "median_storage_ratio": median([x["storage_ratio_to_raw"] for x in differential if x["family"] == family])}
                      for family in sorted({x["family"] for x in differential})},
        "per_fixture": differential}
    for row in differential_summary["per_fixture"]:
        row["query_time_to_exact_scan_ratio"] = row["query_ns"] / max(1, exact_time[ next(
            gen for gen, ent in by_gen.items() if ent["role"] == row["role"] and ent["family"] == row["family"] ) ])

    block_by_family = {}
    for r in blocks:
        name = r[5].removesuffix("_coordinates")
        key = f"{r[2]}:{name}"
        slot = block_by_family.setdefault(key, {"n": 0, "coordinates_saved": 0, "full_coordinates": 0,
            "elapsed_ns": [], "reference_exact_ns": []})
        entry = by_gen[r[3]]
        full = entry["objects"] * entry["dimensions"]
        slot["n"] += 1; slot["coordinates_saved"] += full - int(r[6]); slot["full_coordinates"] += full
        slot["elapsed_ns"].append(int(aux(r[7])["elapsed_ns"]))
        slot["reference_exact_ns"].append(int(aux(r[7])["reference_exact_ns"]))
    for slot in block_by_family.values():
        slot["logical_selectivity"] = slot.pop("coordinates_saved") / slot.pop("full_coordinates")
        slot["median_elapsed_ns"] = median(slot.pop("elapsed_ns"))
        slot["median_reference_exact_ns"] = median(slot.pop("reference_exact_ns"))

    kernel = [r for r in rows if r[0] == "kernel"]
    kernel_ratios = [int(aux(r[7])["median_wide_simd_ns"]) / max(1, int(aux(r[7])["median_scalar_ns"])) for r in kernel]
    totals = {"population_fixtures": len(manifest["entries"]),
        "objects_counted_across_independent_role_fixtures": sum(x["objects"] for x in manifest["entries"]),
        "candidate_values_counted_across_role_fixtures": sum(x["objects"] * x["dimensions"] for x in manifest["entries"]),
        "frozen_population_bytes": sum(x["bytes"] for x in manifest["entries"]),
        "block_certificate_runs": len(blocks), "block_full_scan_coordinate_opportunities": total_full,
        "block_coordinates_acquired": total_acquired, "block_logical_coordinates_saved": total_full - total_acquired,
        "block_logical_selectivity": (total_full - total_acquired) / total_full,
        "norm_index_coordinates_scanned_once_per_population": sum(x["objects"] * x["dimensions"] for x in manifest["entries"]),
        "norm_index_source_bytes_scanned_once_per_population": sum(x["objects"] * x["dimensions"] * 4 for x in manifest["entries"]),
        "norm_index_storage_bytes": sum(int(r[6]) for r in rows if r[0] == "block_index"),
        "wide_simd_parity_arms": len(kernel), "median_simd_over_scalar_time_ratio": median(kernel_ratios),
        "run_wall_ms": resource["elapsed_wall_ms"], "run_cpu_ms": resource["process_cpu_ms"],
        "peak_working_set_bytes": resource["peak_working_set_bytes"], "working_set_guard_bytes": resource["memory_guard_bytes"],
        "output_evidence_bytes": int(resource["output_bytes"]),
        "peak_virtual_memory_bytes": resource["process_peak_virtual_memory_bytes"],
        "physical_page_fault_or_disk_bytes": "not measured"}
    result = {"schema": "abyss.gf04.metrics-summary.v1", "totals": totals,
              "coordinate_block_schedules": schedules, "bitplane_frontier": bitplane_summary,
              "population_coverage": coverage_summary, "differential_frontier": differential_summary,
              "block_schedule_by_family": block_by_family}
    out = ROOT / "results/GF04-METRICS-SUMMARY-V01.json"
    out.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"output": str(out), "totals": totals,
                      "block_schedule_selectivity": {k: v["logical_selectivity"] for k, v in schedules.items()},
                      "bitplane_distribution": bitplane_summary["certified_plane_distribution"],
                      "coverage": {k: v for k, v in coverage_summary.items() if k != "per_fixture"}}, indent=2))


if __name__ == "__main__":
    main()
