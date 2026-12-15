#!/usr/bin/env python3
"""Deterministic descriptive summary for a GEN-04 Developmental V02 receipt."""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import statistics
from collections import Counter, defaultdict
from pathlib import Path

ARM_PAIRS = {
    "frozen_h1_naked": ("OPT-DEV-POOLED", "OPT-DEV-ORD"),
    "m05_increment_naked": ("OPT-GEN", "OPT-DEV-POOLED"),
    "m061_only_vs_ord": ("OPT-DEV-ORD+META", "OPT-DEV-ORD"),
    "m061_increment_pooled": ("OPT-DEV-POOLED+META", "OPT-DEV-POOLED"),
    "m061_increment_gen": ("OPT-GEN+META", "OPT-GEN"),
}


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def mean(values):
    values = list(values)
    return sum(values) / len(values) if values else None


def rate(rows, key):
    return mean(bool(row.get(key)) for row in rows)


def quantile(values, p):
    xs = sorted(values)
    if not xs:
        return None
    index = max(0, min(len(xs) - 1, math.ceil(p * len(xs)) - 1))
    return xs[index]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--report", required=True, type=Path)
    ap.add_argument("--manifest", required=True, type=Path)
    ap.add_argument("--bundle", required=True, type=Path)
    ap.add_argument("--json-out", required=True, type=Path)
    ap.add_argument("--markdown-out", required=True, type=Path)
    args = ap.parse_args()

    report = json.loads(args.report.read_text(encoding="utf-8"))
    manifest = json.loads(args.manifest.read_text(encoding="utf-8"))
    bundle = json.loads(args.bundle.read_text(encoding="utf-8"))
    opp = {row["family_id"]: row for row in manifest["opportunity_rows"]}
    query_truth = {}
    for world in bundle["worlds"]:
        for q in world["packet"]["queries"]:
            query_truth[q["query_id"]] = q

    cases = report["track1_cases"]
    by_arm_regime = defaultdict(list)
    by_opportunity = defaultdict(list)
    by_pair = defaultdict(dict)
    for case in cases:
        key = (case["arm_id"], case["regime"])
        by_arm_regime[key].append(case)
        family = opp.get(case["family_id"], {})
        opp_key = (case["arm_id"], case["regime"], family.get("mechanism"), family.get("condition"), case["group_axis"], case["novelty_stratum"])
        by_opportunity[opp_key].append(case)
        by_pair[(case["arm_id"], case["regime"], case["family_id"])][case["query_id"]] = case

    mechanism_regime = []
    for key, rows in sorted(by_opportunity.items()):
        arm, regime, mechanism, condition, axis, novelty = key
        mechanism_regime.append({
            "arm_id": arm, "regime": regime, "mechanism": mechanism, "condition": condition,
            "group_axis": axis, "novelty_stratum": novelty, "query_count": len(rows),
            "complete_delivery_rate": rate(rows, "complete_delivery"),
            "corpus_witness_rate": rate(rows, "corpus_witness_available"),
            "pool_complete_rate": rate(rows, "pool_complete_set_acquired"),
            "menu_complete_rate": rate(rows, "menu_complete_set"),
            "budget_feasible_rate": rate(rows, "budget_feasible"),
            "mean_pool_count": mean(row["candidate_pool_count"] for row in rows),
            "mean_menu_count": mean(row["returned_menu_count"] for row in rows),
            "mean_ndcg10": mean(row["ndcg_at_10"] for row in rows),
            "median_latency_ns": quantile([row["query_latency_ns"] for row in rows], .5),
            "p95_latency_ns": quantile([row["query_latency_ns"] for row in rows], .95),
            "semantic_guard_checked": sum(row["d4_non_agentive_by_checked"] or row["d4_meta_policy_checked"] for row in rows),
            "semantic_guard_false_inversions": sum(row["d4_non_agentive_by_false_inversion"] for row in rows),
            "semantic_guard_false_demotions": sum(row["d4_meta_policy_false_demotion"] for row in rows),
            "target_foil_positive_margin": sum((row["witness_minus_foil_score"] or 0) > 1e-6 for row in rows),
            "target_foil_nonpositive_margin": sum(row["witness_minus_foil_score"] is not None and row["witness_minus_foil_score"] <= 1e-6 for row in rows),
        })

    pair_rows = []
    for (arm, regime, family), qmap in sorted(by_pair.items()):
        f = opp.get(family, {})
        ordered = sorted(qmap.values(), key=lambda c: c["query_id"])
        positive = [row for row in ordered if row["witness_minus_foil_score"] is not None]
        pair_rows.append({
            "arm_id": arm, "regime": regime, "family_id": family,
            "mechanism": f.get("mechanism"), "condition": f.get("condition"),
            "group_axis": f.get("group_axis"), "novelty_stratum": f.get("novelty_stratum"),
            "query_count": len(ordered),
            "family_completeness": mean(row["complete_delivery"] for row in ordered),
            "family_pool_complete": all(row["pool_complete_set_acquired"] for row in ordered),
            "family_menu_complete": all(row["menu_complete_set"] for row in ordered),
            "pair_separation_both_positive": bool(len(positive) == 2 and all((row["witness_minus_foil_score"] or 0) > 1e-6 for row in positive)),
            "pair_separation_observed_queries": len(positive),
            "pair_separation_positive_queries": sum((row["witness_minus_foil_score"] or 0) > 1e-6 for row in positive),
            "query_statuses": [row["status"] for row in ordered],
        })

    arm_regime = []
    for (arm, regime), rows in sorted(by_arm_regime.items()):
        lat = [row["query_latency_ns"] for row in rows]
        arm_regime.append({
            "arm_id": arm, "regime": regime, "query_count": len(rows),
            "family_count": len({row["family_id"] for row in rows}),
            "complete_delivery_rate": rate(rows, "complete_delivery"),
            "candidate_pool_witness_rate": rate(rows, "pool_complete_set_acquired"),
            "returned_menu_witness_rate": rate(rows, "menu_complete_set"),
            "budget_feasible_rate": rate(rows, "budget_feasible"),
            "status_counts": dict(Counter(row["status"] for row in rows)),
            "mean_pool_count": mean(row["candidate_pool_count"] for row in rows),
            "p50_menu_count": quantile([row["returned_menu_count"] for row in rows], .5),
            "p95_latency_ns": quantile(lat, .95),
            "p99_latency_ns": quantile(lat, .99),
            "semantic_non_agentive_checked": sum(row["d4_non_agentive_by_checked"] for row in rows),
            "semantic_non_agentive_false_inversion": sum(row["d4_non_agentive_by_false_inversion"] for row in rows),
            "semantic_meta_checked": sum(row["d4_meta_policy_checked"] for row in rows),
            "semantic_meta_false_demotion": sum(row["d4_meta_policy_false_demotion"] for row in rows),
        })

    pair_lookup = {(r["arm_id"], r["regime"], r["family_id"]): r for r in pair_rows}
    contrasts = []
    for contrast, (left, right) in ARM_PAIRS.items():
        for regime in sorted({case["regime"] for case in cases}):
            common = [fam for arm, rg, fam in by_pair if rg == regime and arm == left and (right, rg, fam) in by_pair]
            if not common:
                continue
            deltas = []
            for family in common:
                a = pair_lookup[(left, regime, family)]
                b = pair_lookup[(right, regime, family)]
                deltas.append(a["family_completeness"] - b["family_completeness"])
            contrasts.append({
                "contrast": contrast, "left_arm": left, "right_arm": right,
                "regime": regime, "paired_family_count": len(deltas),
                "mean_family_completeness_delta": mean(deltas),
                "families_improved": sum(x > 0 for x in deltas),
                "families_tied": sum(x == 0 for x in deltas),
                "families_regressed": sum(x < 0 for x in deltas),
            })

    telemetry = report["resource_telemetry"]
    telemetry_summary = []
    for row in telemetry:
        if row["track"] != "TRACK_I":
            continue
        alloc = row["full_operation_allocations"]
        telemetry_summary.append({
            "world_id": row["world_id"], "arm_id": row["arm_id"], "regime": row["regime"],
            "p95_query_latency_us": row["p95_query_latency_us"], "index_bytes": row["index_bytes"],
            "alloc_calls": alloc["alloc_calls"], "realloc_calls": alloc["realloc_calls"],
            "allocated_bytes": alloc["allocated_bytes"], "direct_pack_checks": row["direct_pack_checks"],
            "direct_pack_alloc_calls": row["direct_pack_alloc_calls"],
            "direct_pack_realloc_calls": row["direct_pack_realloc_calls"],
            "warm_scratch_growth_queries": row["warm_scratch_growth_queries"],
        })

    output = {
        "schema": "genesis_gen.gen04_dev_v02_summary/v1",
        "disposition": report["disposition"],
        "run_id": report["run_id"],
        "input_sha256": sha(args.bundle),
        "manifest_sha256": sha(args.manifest),
        "execution_report_sha256": sha(args.report),
        "counts": {"worlds": len(bundle["worlds"]), "queries": len(query_truth), "families": len(opp), "case_rows": len(cases)},
        "allocation_controls": report["allocation_instrumentation"],
        "descriptive_h1_h2": report["track1_descriptive"],
        "arm_regime": arm_regime,
        "mechanism_condition_cell_results": mechanism_regime,
        "paired_family_results": pair_rows,
        "frozen_arm_contrasts": contrasts,
        "resource_telemetry": telemetry_summary,
        "resource_gate_summaries": report["resource_gate_summaries"],
        "semantic_guard_summaries": report["semantic_guard_summaries"],
        "mechanism_identifiability_note": "Frozen arms are bundled, not factorial. OPT-GEN versus OPT-DEV-POOLED adds M05.2 while sharing M01/M04.1/M06.2. OPT-DEV-ORD+META versus OPT-DEV-ORD isolates M06.1 from the naked incumbent. Pooled-vs-ORD contrasts jointly change M01/M04.1/M06.2; they do not separately identify those three effects.",
        "known_exposure_note": manifest["known_exposure"],
        "track2_disposition": "DEFERRED_AND_EXCLUDED",
        "inferential_classifications_emitted": report["inferential_classifications_emitted"],
    }
    args.json_out.write_text(json.dumps(output, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    h1 = output["descriptive_h1_h2"].get("h1") or output["descriptive_h1_h2"].get("h1_pooled_minus_ord")
    h2 = output["descriptive_h1_h2"].get("h2") or output["descriptive_h1_h2"].get("h2_gen_minus_pooled")
    lines = [
        "# GEN-04 Developmental V02 — Run Summary",
        "",
        f"- Disposition: `{output['disposition']}`",
        f"- Run: `{output['run_id']}`",
        f"- Worlds / families / queries: {len(bundle['worlds'])} / {len(opp)} / {len(query_truth)}",
        f"- Case rows: {len(cases):,}; expected 43,200 (120 × 10 × 6 × 6).",
        f"- Input SHA-256: `{output['input_sha256']}`",
        f"- Manifest SHA-256: `{output['manifest_sha256']}`",
        f"- Execution report SHA-256: `{output['execution_report_sha256']}`",
        f"- Allocator controls: positive={report['allocation_instrumentation']['positive_control_passed']}, free={report['allocation_instrumentation']['free_control_passed']}",
        f"- Inferential classifications emitted: `{report['inferential_classifications_emitted']}`",
        "",
        "## NominalPrimary arm summary",
        "",
        "| Arm | Complete delivery | Pool complete | Menu complete | Feasible | p95 latency (ns) | Status counts |",
        "|---|---:|---:|---:|---:|---:|---|",
    ]
    for row in arm_regime:
        if row["regime"] == "NominalPrimary":
            lines.append(f"| {row['arm_id']} | {row['complete_delivery_rate']:.3f} | {row['candidate_pool_witness_rate']:.3f} | {row['returned_menu_witness_rate']:.3f} | {row['budget_feasible_rate']:.3f} | {row['p95_latency_ns']} | {row['status_counts']} |")
    lines += ["", "## Main interpretation limits", "", output["mechanism_identifiability_note"], "", output["known_exposure_note"], "", "Detailed mechanism-condition, family, resource and guard rows are in the companion JSON."]
    args.markdown_out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(json.dumps({"summary_sha256": sha(args.json_out), "markdown_sha256": sha(args.markdown_out), "case_rows": len(cases), "outputs": [str(args.json_out), str(args.markdown_out)]}, indent=2))


if __name__ == "__main__":
    main()
