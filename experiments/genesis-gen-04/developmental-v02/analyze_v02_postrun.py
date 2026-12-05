#!/usr/bin/env python3
"""Post-run descriptive audit for the frozen GEN-04 Developmental V02 result.

This script reads the already-frozen input, manifest and execution receipt. It
does not execute contenders or alter the run. Its outputs are append-only
analysis artifacts and explicitly separate measured effects from attribution.
"""

from __future__ import annotations

import argparse
import collections
import hashlib
import json
import math
import statistics
from pathlib import Path


def sha(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def mean(values):
    values = list(values)
    return sum(values) / len(values) if values else None


def rate(rows, field):
    return mean(bool(row[field]) for row in rows)


def summarize(rows):
    return {
        "query_count": len(rows),
        "corpus_witness": sum(row["corpus_witness_available"] for row in rows),
        "pool_complete": sum(row["pool_complete_set_acquired"] for row in rows),
        "menu_complete": sum(row["menu_complete_set"] for row in rows),
        "budget_feasible": sum(row["budget_feasible"] for row in rows),
        "complete_delivery": sum(row["complete_delivery"] for row in rows),
        "status_counts": dict(collections.Counter(row["status"] for row in rows)),
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--report", required=True, type=Path)
    ap.add_argument("--manifest", required=True, type=Path)
    ap.add_argument("--bundle", required=True, type=Path)
    ap.add_argument("--freeze", required=True, type=Path)
    ap.add_argument("--json-out", required=True, type=Path)
    ap.add_argument("--markdown-out", required=True, type=Path)
    args = ap.parse_args()

    report = json.loads(args.report.read_text(encoding="utf-8"))
    manifest = json.loads(args.manifest.read_text(encoding="utf-8"))
    bundle = json.loads(args.bundle.read_text(encoding="utf-8"))
    freeze = json.loads(args.freeze.read_text(encoding="utf-8"))
    opportunity = {row["family_id"]: row for row in manifest["opportunity_rows"]}
    arm_names = sorted({row["arm_id"] for row in report["track1_cases"]})
    regimes = sorted({row["regime"] for row in report["track1_cases"]})

    worlds = bundle["worlds"]
    corpus_sizes = [len(world["packet"]["passages"]) for world in worlds]
    all_cases = [row for row in report["track1_cases"] if row["regime"] == "NominalPrimary"]
    cases_by_arm = {
        arm: [row for row in all_cases if row["arm_id"] == arm]
        for arm in arm_names
    }

    flow = []
    for arm in arm_names:
        rows = cases_by_arm[arm]
        witnessed = [row for row in rows if row["corpus_witness_available"]]
        flow.append({
            "arm_id": arm,
            "all_queries": summarize(rows),
            "witnessed_queries": summarize(witnessed),
            "witnessed_denominator": len(witnessed),
        })

    condition_results = []
    for arm in arm_names:
        for mechanism in sorted({row["mechanism"] for row in opportunity.values()}):
            for condition in ["opportunity", "negative_control", "adversarial", "composition", "unavailable_boundary"]:
                rows = [
                    case for case in cases_by_arm[arm]
                    if opportunity[case["family_id"]]["mechanism"] == mechanism
                    and opportunity[case["family_id"]]["condition"] == condition
                ]
                if rows:
                    set_ranks = []
                    margins = [row["witness_minus_foil_score"] for row in rows if row["witness_minus_foil_score"] is not None]
                    for case in rows:
                        menu_positions = {passage_id: index + 1 for index, passage_id in enumerate(case["returned_menu_ids"])}
                        alternative_ranks = []
                        for alternative in case["required_witness_alternatives"]:
                            positions = [menu_positions[passage_id] for passage_id in alternative if passage_id in menu_positions]
                            if len(positions) == len(alternative):
                                alternative_ranks.append(max(positions))
                        set_ranks.append(min(alternative_ranks) if alternative_ranks else None)
                    condition_results.append({
                        "arm_id": arm,
                        "mechanism": mechanism,
                        "condition": condition,
                        **summarize(rows),
                        "complete_set_rank_counts": dict(collections.Counter(str(rank) if rank is not None else "not_in_menu" for rank in set_ranks)),
                        "mean_complete_set_rank_when_present": mean(rank for rank in set_ranks if rank is not None),
                        "positive_witness_minus_foil_margin_queries": sum(value > 1e-6 for value in margins),
                        "scored_witness_foil_queries": len(margins),
                    })

    paired = []
    for left, right, name in [
        ("OPT-DEV-ORD+META", "OPT-DEV-ORD", "M06.1-only-ORD-metadata-vs-naked"),
        ("OPT-GEN", "OPT-DEV-POOLED", "GEN-bundle-vs-POOLED-confounded"),
        ("OPT-GEN+META", "OPT-GEN", "GEN-META-bundle-vs-GEN-confounded"),
    ]:
        left_map = {row["query_id"]: row for row in cases_by_arm[left]}
        right_map = {row["query_id"]: row for row in cases_by_arm[right]}
        for mechanism in sorted({row["mechanism"] for row in opportunity.values()}):
            for condition in ["opportunity", "negative_control", "adversarial", "composition", "unavailable_boundary"]:
                ids = [
                    query_id for query_id, row in right_map.items()
                    if opportunity[row["family_id"]]["mechanism"] == mechanism
                    and opportunity[row["family_id"]]["condition"] == condition
                ]
                if not ids:
                    continue
                a, b = [left_map[query_id] for query_id in ids], [right_map[query_id] for query_id in ids]
                paired.append({
                    "contrast": name,
                    "left_arm": left,
                    "right_arm": right,
                    "mechanism": mechanism,
                    "condition": condition,
                    "query_count": len(ids),
                    "left_pool_complete": sum(row["pool_complete_set_acquired"] for row in a),
                    "right_pool_complete": sum(row["pool_complete_set_acquired"] for row in b),
                    "left_menu_complete": sum(row["menu_complete_set"] for row in a),
                    "right_menu_complete": sum(row["menu_complete_set"] for row in b),
                    "left_delivery": sum(row["complete_delivery"] for row in a),
                    "right_delivery": sum(row["complete_delivery"] for row in b),
                    "queries_newly_lost_from_pool": sum(
                        brow["pool_complete_set_acquired"] and not arow["pool_complete_set_acquired"]
                        for arow, brow in zip(a, b)
                    ),
                    "queries_newly_delivered": sum(
                        not brow["complete_delivery"] and arow["complete_delivery"]
                        for arow, brow in zip(a, b)
                    ),
                    "queries_newly_lost_at_delivery": sum(
                        brow["complete_delivery"] and not arow["complete_delivery"]
                        for arow, brow in zip(a, b)
                    ),
                })

    g5 = []
    for arm in arm_names:
        for regime in regimes:
            rows = [row for row in report["track1_cases"] if row["arm_id"] == arm and row["regime"] == regime and row["group_axis"] == "G5"]
            witnessed = [row for row in rows if row["corpus_witness_available"]]
            token_values = [row["used_tokens"] for row in rows]
            byte_values = [row["used_bytes"] for row in rows]
            g5.append({
                "arm_id": arm,
                "regime": regime,
                "all_queries": summarize(rows),
                "witnessed_queries": summarize(witnessed),
                "max_used_tokens": max(token_values, default=0),
                "p95_used_tokens_nearest_rank": sorted(token_values)[max(0, math.ceil(.95 * len(token_values)) - 1)] if token_values else 0,
                "max_used_bytes": max(byte_values, default=0),
            })

    transfer = []
    for mechanism in sorted({row["mechanism"] for row in opportunity.values()}):
        for condition in ["opportunity", "negative_control", "adversarial", "composition", "unavailable_boundary"]:
            for axis in ["G1", "G2", "G3", "G4", "G5", "G6"]:
                for novelty in ["N1", "N2", "N3"]:
                    rows = [
                        row for row in all_cases
                        if opportunity[row["family_id"]]["mechanism"] == mechanism
                        and opportunity[row["family_id"]]["condition"] == condition
                        and row["group_axis"] == axis
                        and row["novelty_stratum"] == novelty
                    ]
                    if not rows:
                        continue
                    transfer.append({
                        "mechanism": mechanism,
                        "condition": condition,
                        "group_axis": axis,
                        "novelty_stratum": novelty,
                        "query_count": len(rows),
                        "by_arm": {
                            arm: {
                                "complete": sum(row["complete_delivery"] for row in rows if row["arm_id"] == arm),
                                "pool_complete": sum(row["pool_complete_set_acquired"] for row in rows if row["arm_id"] == arm),
                            }
                            for arm in arm_names
                        },
                    })

    expected = []
    for mechanism in sorted({row["mechanism"] for row in opportunity.values()}):
        rows = [row for row in opportunity.values() if row["mechanism"] == mechanism]
        arms = next(row["arms_that_contain_it"] for row in manifest["mechanisms"] if row["id"] == mechanism)
        expected.append({
            "mechanism": mechanism,
            "family_count": len(rows),
            "condition_counts": dict(collections.Counter(row["condition"] for row in rows)),
            "predeclared_activation_families": sum(row["expected_activation"] for row in rows),
            "predeclared_help_families": sum(row["expected_help"] for row in rows),
            "predeclared_harm_families": sum(row["expected_harm"] for row in rows),
            "arms_with_mechanism": arms,
            "predeclared_enabled_query_variant_opportunities": 2 * sum(row["expected_activation"] for row in rows) * len(arms),
            "runtime_branch_invocations_instrumented": False,
        })

    family_margin_rows = collections.defaultdict(list)
    for case in all_cases:
        opportunity_row = opportunity[case["family_id"]]
        key = (case["arm_id"], opportunity_row["mechanism"], opportunity_row["condition"], case["family_id"])
        family_margin_rows[key].append(case["witness_minus_foil_score"])
    margin_proxy = []
    for arm in arm_names:
        for mechanism in sorted({row["mechanism"] for row in opportunity.values()}):
            for condition in ["opportunity", "negative_control", "adversarial", "composition", "unavailable_boundary"]:
                families = [
                    (family_id, values)
                    for (row_arm, row_mechanism, row_condition, family_id), values in family_margin_rows.items()
                    if row_arm == arm and row_mechanism == mechanism and row_condition == condition
                ]
                if not families:
                    continue
                pair_counts = collections.Counter(
                    sum(value is not None and value > 1e-6 for value in values)
                    for _, values in families
                )
                margin_proxy.append({
                    "arm_id": arm,
                    "mechanism": mechanism,
                    "condition": condition,
                    "family_count": len(families),
                    "both_query_margins_positive": pair_counts.get(2, 0),
                    "one_query_margin_positive": pair_counts.get(1, 0),
                    "no_query_margin_positive": pair_counts.get(0, 0),
                    "definition": "Post-run family-pair proxy: count of the two query variants with witness score greater than foil score by >1e-6. This is not the frozen sensitivity endpoint.",
                })

    h2_families = report["track1_descriptive"]["per_family"]
    h2_changes = [row for row in h2_families if abs(row["h2_gen_minus_pooled"]) > 1e-12]
    h2_by_mech_condition = collections.Counter(
        (opportunity[row["family_id"]]["mechanism"], opportunity[row["family_id"]]["condition"])
        for row in h2_changes
    )

    resource = report["resource_gate_summaries"]
    resource_by_arm = []
    for arm in arm_names:
        rows = [row for row in resource if row["arm_id"] == arm]
        resource_by_arm.append({
            "arm_id": arm,
            "passing_arm_regimes": sum(row["passes_combined_resource_gates"] for row in rows),
            "arm_regime_count": len(rows),
            "median_of_world_p95_medians_us": statistics.median(row["median_world_p95_us"] for row in rows),
            "maximum_world_p95_us": max(row["max_world_p95_us"] for row in rows),
            "maximum_index_bytes": max(row["max_index_bytes"] for row in rows),
            "full_operation_alloc_calls": rows[0]["full_operation_allocations"] + rows[0]["full_operation_reallocations"],
            "full_operation_allocated_bytes": rows[0]["full_operation_allocated_bytes"],
            "direct_pack_checks": rows[0]["direct_pack_checks"],
            "direct_pack_allocations": rows[0]["direct_pack_alloc_calls"] + rows[0]["direct_pack_realloc_calls"],
        })

    output = {
        "schema": "genesis_gen.gen04_dev_v02_postrun_audit/v1",
        "run_id": report["run_id"],
        "analysis_is_postrun_only": True,
        "source_sha256": {
            "execution_report": sha(args.report),
            "input_bundle": sha(args.bundle),
            "opportunity_manifest": sha(args.manifest),
            "execution_freeze": sha(args.freeze),
            "analysis_script": sha(Path(__file__)),
        },
        "cohort": {
            "world_count": len(worlds),
            "family_count": len(opportunity),
            "query_count": sum(len(world["packet"]["queries"]) for world in worlds),
            "passage_count": sum(len(world["packet"]["passages"]) for world in worlds),
            "world_passage_count_min": min(corpus_sizes),
            "world_passage_count_mean": mean(corpus_sizes),
            "world_passage_count_max": max(corpus_sizes),
            "group_axis_counts": dict(collections.Counter(world["group_axis"] for world in worlds)),
            "novelty_stratum_counts": dict(collections.Counter(world["novelty_stratum"] for world in worlds)),
            "crossed_cell_world_counts": {f"{g}:{n}": sum(world["group_axis"] == g and world["novelty_stratum"] == n for world in worlds) for g in ["G1", "G2", "G3", "G4", "G5", "G6"] for n in ["N1", "N2", "N3"]},
            "candidate_pool_nominal_min_mean_max_by_arm": {
                arm: {
                    "min": min(row["candidate_pool_count"] for row in cases_by_arm[arm]),
                    "mean": mean(row["candidate_pool_count"] for row in cases_by_arm[arm]),
                    "max": max(row["candidate_pool_count"] for row in cases_by_arm[arm]),
                    "returned_menu_count_min": min(row["returned_menu_count"] for row in cases_by_arm[arm]),
                    "returned_menu_count_max": max(row["returned_menu_count"] for row in cases_by_arm[arm]),
                }
                for arm in arm_names
            },
        },
        "nominal_primary_evidence_flow": flow,
        "mechanism_predeclared_expectations": expected,
        "mechanism_condition_outcomes": condition_results,
        "paired_target_foil_margin_proxy": margin_proxy,
        "paired_mechanism_diagnostics": paired,
        "g5_resource_conditioned_outcomes": g5,
        "per_axis_and_novelty_transfer": transfer,
        "h2_family_utility_delta": {
            "positive_family_count": sum(row["h2_gen_minus_pooled"] > 1e-12 for row in h2_changes),
            "negative_family_count": sum(row["h2_gen_minus_pooled"] < -1e-12 for row in h2_changes),
            "delta_count_by_mechanism_condition": {f"{m}:{c}": count for (m, c), count in sorted(h2_by_mech_condition.items())},
            "fractional_lower_tail_cvar_delta": report["track1_descriptive"]["h2_gen_minus_pooled"],
            "interpretation": "Positive family utility changes are not a population-superiority claim; they do not alter the frozen fractional lower-tail CVaR point estimate in this cohort.",
        },
        "resource_gates_by_arm": resource_by_arm,
        "resource_gate_pass_count": sum(row["passes_combined_resource_gates"] for row in resource),
        "resource_gate_total": len(resource),
        "allocation_controls": report["allocation_instrumentation"],
        "semantic_guard_instrument_audit": {
            "non_agentive_by_checked_rows": sum(row["d4_non_agentive_by_checked"] for row in report["track1_cases"]),
            "non_agentive_by_false_inversions": sum(row["d4_non_agentive_by_false_inversion"] for row in report["track1_cases"]),
            "meta_guard_checked_rows": sum(row["d4_meta_policy_checked"] for row in report["track1_cases"]),
            "meta_guard_flagged_incomplete_rows": sum(row["d4_meta_policy_false_demotion"] for row in report["track1_cases"]),
            "limitation": "The frozen runner marks any incomplete query matched by the meta-policy detector as a false demotion, irrespective of which mechanism ran. It therefore conflates M06.1 temporal hard-filter failures with M06.2 text-stale demotions. The 48 flagged adversarial M06.1 rows per arm/regime are not a branch-specific M06.2 activation count. The non-agentive-by detector had zero checked cases; its semantic guard was not exercised.",
        },
        "arm_contrast_correction": {
            "supersedes_summary_note": "The original summary's statement that OPT-GEN adds M05.2 while holding M01 fixed was incorrect.",
            "verified_config_difference": "OPT-DEV-POOLED uses M01 Combined(0.25,0.25,0.25); OPT-GEN uses M01 Combined(0.25,0.10,0.25), and OPT-GEN additionally enables M05.2. The GEN-vs-POOLED result is therefore a bundled contrast, not an isolated M05.2 causal estimate.",
            "isolated_frozen_pair": "OPT-DEV-ORD+META vs OPT-DEV-ORD changes only M06.1 temporal hard filtering. The POOLED+META and GEN+META pairings also change M01 configuration parameters.",
        },
    }
    args.json_out.write_text(json.dumps(output, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    nom = [row for row in flow]
    h1 = report["track1_descriptive"]["h1_pooled_minus_ord"]
    h2 = report["track1_descriptive"]["h2_gen_minus_pooled"]
    g5primary = [row for row in g5 if row["regime"] == "NominalPrimary"]
    m061 = [row for row in paired if row["contrast"] == "M06.1-only-ORD-metadata-vs-naked" and row["mechanism"] == "M06.1" and row["condition"] == "adversarial"]
    m05 = [row for row in paired if row["contrast"] == "GEN-bundle-vs-POOLED-confounded" and row["mechanism"] == "M05.2" and row["condition"] == "adversarial"]
    arm_flow_lines = [
        "| Arm | Pool-complete | Menu-complete | Budget-feasible | Delivered |",
        "|---|---:|---:|---:|---:|",
    ]
    for row in flow:
        witnessed = row["witnessed_queries"]
        arm_flow_lines.append(
            f"| {row['arm_id']} | {witnessed['pool_complete']}/960 | {witnessed['menu_complete']}/960 | {witnessed['budget_feasible']}/960 | {witnessed['complete_delivery']}/960 |"
        )
    resource_table_lines = [
        "| Arm | Passing regimes | Median world-p95 (µs) | Max world-p95 (µs) | Max index (bytes) | Full-op alloc calls | Allocated bytes |",
        "|---|---:|---:|---:|---:|---:|---:|",
    ]
    for row in resource_by_arm:
        resource_table_lines.append(
            f"| {row['arm_id']} | {row['passing_arm_regimes']}/{row['arm_regime_count']} | {row['median_of_world_p95_medians_us']:.1f} | {row['maximum_world_p95_us']:.1f} | {row['maximum_index_bytes']:,} | {row['full_operation_alloc_calls']:,} | {row['full_operation_allocated_bytes']:,} |"
        )
    lines = [
        "# GEN-04 Developmental V02 — Mechanism Discrimination Report",
        "",
        f"Run `{report['run_id']}` is a synthetic, known-exposure developmental study. It is not an independent qualification or a natural-prose result. Track II remains deferred.",
        "",
        "## Frozen design and custody",
        "",
        f"- {len(worlds)} worlds, {len(opportunity)} paired families, {output['cohort']['query_count']} queries, {output['cohort']['passage_count']:,} passages; 20 worlds per G1–G6, 40 per N1–N3, all 18 crossed cells present.",
        f"- Per-world corpus size: {min(corpus_sizes)}–{max(corpus_sizes)} passages (mean {mean(corpus_sizes):.1f}); nominal candidate pools ranged 2–136 (mean about 50–55, arm-dependent), while returned menus were capped at 24.",
        "- Five predeclared mechanisms (M01, M04.1, M05.2, M06.1, M06.2), each with 24 families in each of five conditions: opportunity, negative control, adversarial, composition and unavailable boundary. Exact rationale and paired query/witness identities remain in the frozen bundle and manifest.",
        "- Six frozen contenders × six established resource regimes. No contender or scoring rule changed. V01 is untouched. The coordinator had seen V01, so no independent qualification claim is made.",
        f"- Frozen input `{sha(args.bundle)}`; opportunity manifest `{sha(args.manifest)}`; execution freeze `{sha(args.freeze)}`; run receipt `{sha(args.report)}`.",
        "",
        "## Main result and evidence-loss location",
        "",
        "NominalPrimary counts below condition on the 960 queries with a complete witness in the synthetic corpus; each arm also had the same 240 unavailable-boundary queries.",
        "",
        *arm_flow_lines,
        "",
        f"- At NominalPrimary, each naked arm found a complete witness set in the candidate pool for all {sum(row['witnessed_denominator'] for row in flow)//len(flow)} witnessed query cases; menu delivery was 900/960 for ORD and POOLED, and 904/960 for GEN. All witnessed sets were oracle-feasible under the 24-item/32-KiB/1,500-token budget.",
        "- Metadata arms retained a complete set in the pool for 912/960 witnessed queries. Their 48-query deficit is confined to the M06.1 adversarial validity-conflict condition; in the clean ORD+META vs ORD pair, all 48 intended witnesses were present in the naked pool and absent after metadata hard filtering.",
        "- On witnessed cases, downstream packing delivered every complete set already present in the returned menu: no separate post-menu packing failure was observed. The observed ordinary losses were menu/ranking losses; M06.1 adversarial losses were at candidate acquisition.",
        "- All 240 unavailable-boundary queries remained incomplete by construction. Overall query delivery rates therefore use 1,200 as denominator; witnessed-only rates use 960.",
        "",
        "## Mechanism findings",
        "",
        "Predeclared enabled query-variant opportunities (family flags × configured arms × two paired variants) were M01 768, M04.1 384, M05.2 288, M06.1 432 and M06.2 288. These are opportunity counts, not actual branch-call counts: the frozen runner did not emit per-candidate mechanism invocation telemetry. The report therefore gives functional output proxies where paired contrasts permit them and does not invent activation counts.",
        "",
        "| Mechanism | Opportunity / controls | Adversarial or composition finding | Disposition |",
        "|---|---|---|---|",
        "| M01 grouped complementarity | All 48 opportunity query-variants had complete sets in the menu and were delivered; negative controls stayed correct. | The long-fragment competition did not evict a witness in these constructed opportunities. No direct branch counter exists. | Available but no demonstrated delivery lift. |",
        "| M04.1 compound alias | The 48 alias opportunities delivered in all arms; baseline was already sufficient. | Both orientations of the `a_bc` vs `ab_c` collision were delivered with positive target-minus-foil margin in all arms. No false boundary inversion observed. | No incremental delivery lift; exact branch activation is not separately logged. |",
        "| M05.2 passive relation | Opportunity delivery was 44/48 in every arm; the frozen M05.2 addition did not rescue those four misses. | In the role-swap adversarial set, GEN bundle delivery was 44/48 versus POOLED 40/48; four individual queries/families improved, none regressed. All four were in G3/G4 × N2/N3. This is not an isolated M05.2 effect because M01 alpha also changes between those arms. | Suggestive bounded rescue, attribution confounded. |",
        "| M06.1 validity filtering | For the valid-time opportunity, metadata arms put the correct witness first (48/48); naked arms delivered all 48 but averaged target rank 1.5. Negative controls remained complete. | In the deliberate metadata-conflict adversary, the isolated ORD+META contrast removed all 48 intended witnesses from the candidate pool; naked ORD had all 48 in-pool. Delivery was already zero from menu ranking in naked ORD, so the harmful change appears at discovery, not final delivery. | Active, useful when metadata agrees; harmful when metadata conflicts with declared witness truth. |",
        "| M06.2 text-stale cue | Current/history and composition query pairs were delivered in all arms. | In the adversarial stale-label conflict, all queries still delivered, but the POOLED/GEN bundle ranked the stale-marked target at rank 2 in 24/48 cases versus rank 1 under ORD. This bundled comparison cannot isolate M06.2. The false-stale adversary therefore showed ranking harm without delivery loss. | Potentially active; no isolated effect estimate and no delivery harm observed. |",
        "",
        "### Paired orientation records",
        "",
        "| Family | Query orientation A → required witness | Counterfactual orientation B → required witness |",
        "|---|---|---|",
        "| M01 | Query term groups in original order → two complementary fragments | Same groups reversed → same complete two-fragment set |",
        "| M04.1 adversarial | `a_bc accepted` → the `a_bc` record; `ab_c rejected` is foil | `ab_c rejected` → the `ab_c` record; `a_bc accepted` is foil |",
        "| M05.2 adversarial | `operator opened valve` → `valve was opened by operator` | `valve opened operator` → `operator was opened by valve` |",
        "| M06.1 temporal | `as_of_1500000` → early 1–2M revision | `as_of_2500000` → later 2–3M revision |",
        "| M06.1 conflict | `as_of_1500000` → declared witness tagged valid 2–3M | `as_of_2500000` → declared witness tagged valid 1–2M |",
        "| M06.2 | Current `active` query → current record | Historical `retired` query → superseded historical record; M06.2 should stand down |",
        "",
        "## G5 physical packing and resource stress",
        "",
        f"At G5 NominalPrimary, the naked arms each delivered 144/160 witnessed queries; 16 witnesses were missing from the 24-item menu, while all 160 were pool-available and byte/token-feasible. No post-menu packing loss or budget-infeasible witnessed set occurred. The six regimes changed used-token maxima (e.g. ORD: 1426 nominal, 576 TokenStress, 1188 ByteStress, 2857 Loose) but did not change delivery counts. The resource-stress regimes were applied, but they did not bind an otherwise feasible witnessed set; this cohort produced no G5 physical packing failure. The observed G5 losses were ranking/menu eviction.",
        f"All {output['resource_gate_pass_count']}/{output['resource_gate_total']} frozen arm-regime combined resource gates passed. Allocation controls: positive={report['allocation_instrumentation']['positive_control_passed']} ({report['allocation_instrumentation']['allocation_positive_control']['alloc_calls']} allocation, {report['allocation_instrumentation']['allocation_positive_control']['allocated_bytes']} bytes); free={report['allocation_instrumentation']['free_control_passed']} (zero calls/bytes). Direct pack had 1,200 checks per arm-regime and zero allocation/reallocation calls. Maximum observed world p95 latency was {max(row['max_world_p95_us'] for row in resource):.1f} µs; maximum index footprint was {max(row['max_index_bytes'] for row in resource):,} bytes.",
        "",
        *resource_table_lines,
        "",
        "## Descriptive estimands, transfer, and interpretation",
        "",
        f"Target-cell weighted H1 (`POOLED − ORD`) was {h1['target_cell_weighted']:.6f}; H2 fractional lower-tail `CVaR_0.20(GEN − POOLED)` was {h2['target_cell_weighted']:.6f}. No inferential classifications were emitted. H2 is a composite family utility endpoint, not raw completion; 24 family utility deltas were positive and none negative, but those changes did not move its lowest 20% point estimate.",
        "- The only complete-delivery gain over POOLED was four query variants in the M05.2 adversarial family cell (G3/G4, N2/N3). There were no observed query-level regressions for this bundled comparison. Transfer is therefore narrow, not across all G/N cells.",
        "- The M06.1 isolated metadata-vs-naked effect reproduced across all six G axes and all three N strata in its adversarial condition. Cell-level counts, all mechanism/condition cells, per-family outcomes and all six resource regimes are preserved in the companion machine-readable audit and full execution report.",
        "- The main summary contained an attribution error: it said GEN adds M05.2 while holding M01 fixed. The frozen config actually changes M01 from `Combined(0.25,0.25,0.25)` in POOLED to `Combined(0.25,0.10,0.25)` in GEN. The M05.2 improvement above is consequently association, not isolated causal evidence.",
        "",
        "## Instrument and attribution limitations",
        "",
        "- Frozen runner did not emit per-candidate mechanism invocation flags. Arm membership, predeclared trigger eligibility, candidate/menu status and paired outcome contrasts are observable; exact runtime activation frequencies for M01, M04.1, M05.2 and M06.2 are not directly instrumented.",
        "- The D4 non-agentive-`by` semantic guard checked zero queries, so it was not tested. The D4 meta-policy `false_demotion` counter flags any incomplete matching query without identifying which mechanism executed; its 48 flags per arm/regime reproduce the M06.1 adversarial failures and must not be read as 48 M06.2 demotions.",
        "- The `stale_evidence_excluded` output measures structured `is_stale_revision`/foil annotations, not the text-prefix stale cue consumed by M06.2. It is not an M06.2 trigger counter.",
        "- The frozen family sensitivity endpoint was not populated: every constructed query pair is tagged `mechanism_counterfactual`, while the runner only accumulates sensitivity for `pair_contrast_type == true_bag_identical`. Thus no official family sensitivity denominator exists in this run; `witness_minus_foil_score` and paired positive-margin counts in the post-run audit are explicitly non-equivalent diagnostics. H2 utility consequently used the frozen runner's no-sensitivity renormalization.",
        "- M01, M04.1 and M06.2 are bundled with other configuration changes; their effects are not independently identified. M05.2 is also confounded as described. Only ORD+META vs ORD isolates M06.1.",
        "- The synthetic cohort was opportunity-enriched, generated from known mechanism templates, and coordinator-exposed through V01. No arbitrary-note, natural-prose, human-validated, or protected-holdout claim follows.",
        "",
        "## Conclusion",
        "",
        "Developmental V02 shows one bounded useful behavior: GEN's frozen bundle retrieves four additional role-confusable adversarial query variants, but the M05.2-specific contribution is not identified. M06.1 clearly improves valid-time ordering when metadata agrees and removes intended witnesses when metadata contradicts the frozen truth. M06.2 shifts adversarial ranking without losing final delivery. M01 and M04.1 opportunities were already solved by the incumbent. G5 exposed menu competition but no physical packing failure. The statistical aggregate H1/H2 remains null. These are mechanism-discrimination results with explicit attribution/instrument limits, not qualification or a promotion basis.",
        "",
        "## Artifact references",
        "",
        f"- Full query/family report: `{args.report}` (SHA-256 `{sha(args.report)}`).",
        f"- Machine-readable post-run audit: `{args.json_out}`.",
        f"- Frozen input: `{args.bundle}`; manifest: `{args.manifest}`; execution lock: `{args.freeze}`.",
        f"- Post-run analysis script SHA-256: `{sha(Path(__file__))}`.",
    ]
    args.markdown_out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(json.dumps({"json_sha256": sha(args.json_out), "markdown_sha256": sha(args.markdown_out), "json_path": str(args.json_out), "markdown_path": str(args.markdown_out)}, indent=2))


if __name__ == "__main__":
    main()
