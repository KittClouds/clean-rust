"""GEN-V4-SCALE-S1a: build the S1a artifacts from the raw outputs of the S1a shadow driver.

Inputs (raw/):
  s1a_rule_controls.json, s1a_engine_controls.json, s1a_r23.json, s1a_r23_fault_control.json,
  s1a_s01.json, s1a_longprose.json, s1a_scale_10k_{mixed,ubiquitous,rare,moderate}.json, s1a_allocation.json

Outputs (gen-v4-scale-s1/):
  V4_SCALE_S1A_ORDINAL_CONTRACT_V01.json
  V4_SCALE_S1A_SHADOW_PARITY_V01.json
  V4_SCALE_S1A_TRANSITION_CONTROLS_V01.json
  V4_SCALE_S1A_FALLBACK_VERIFICATION_V01.json
  V4_SCALE_S1A_ALLOCATION_RESULTS_V01.json

Usage: python -I s1a_build_artifacts.py
"""
import datetime
import hashlib
import json
import os

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = os.path.join(HERE, "raw")
NOW = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")


def load(name):
    with open(os.path.join(RAW, name), encoding="utf-8") as f:
        return json.load(f)


def dump(obj, name):
    with open(os.path.join(HERE, name), "w", encoding="utf-8", newline="\n") as f:
        json.dump(obj, f, indent=2)
        f.write("\n")


def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for c in iter(lambda: f.read(1 << 20), b""):
            h.update(c)
    return h.hexdigest()


def summarize_dataset(name, doc):
    arms = []
    for a in doc["arms"]:
        t = a["totals_shadow"]
        cs = a["cumulative_stats"]
        arms.append({
            "arm": a["arm"],
            "queries": a["queries"],
            "refused_queries": a["refused_queries"],
            "supported_queries": a["supported_queries"],
            "fallback_queries": a["fallback_queries"],
            "authoritative_outputs_equal_to_unobserved": a["authoritative_parity_queries_equal"],
            "authoritative_outputs_different": a["authoritative_parity_queries_different"],
            "queries_with_slot_mismatch": a["queries_with_slot_mismatch"],
            "slot_comparisons": t["slots_compared"],
            "slot_mismatches": cs["mismatches"],
            "mismatches_by_field_score_quality_kind_df": cs["mismatches_by_field"],
            "postings_visited_by_shadow": t["postings_visited"],
            "initial_assignments": t["initial_assignments"],
            "replacements": t["replacements"],
            "rejected_not_greater": t["rejected_not_greater"],
            "equal_impact_rejections": t["equal_impact_rejections"],
            "literal_first_rejections": t["literal_first_rejections"],
            "nonpositive_candidates": t["nonpositive_candidates"],
            "nonfinite_candidates": t["nonfinite_candidates"],
            "subnormal_candidates": t["subnormal_candidates"],
            "additive_groups_seen": cs["additive_groups_seen"],
            "stage_checks_by_code": t["stage_checks_by_code"],
            "group_checkpoints": t["group_checkpoints"],
            "first_mismatch": cs["first_mismatch"],
        })
    return {"dataset": name, "docs": doc["docs"], "queries": doc["queries"], "meta": doc["meta"], "arms": arms}


def main():
    rules = load("s1a_rule_controls.json")
    engine = load("s1a_engine_controls.json")
    fault = load("s1a_r23_fault_control.json")
    alloc = load("s1a_allocation.json")
    datasets = [
        ("R23_titled", load("s1a_r23.json")),
        ("S01", load("s1a_s01.json")),
        ("LONGPROSE_DEV_V01", load("s1a_longprose.json")),
        ("SCALE_10K_RARE_G8", load("s1a_scale_10k_rare.json")),
        ("SCALE_10K_MODERATE_G8", load("s1a_scale_10k_moderate.json")),
        ("SCALE_10K_MIXED_G8", load("s1a_scale_10k_mixed.json")),
        ("SCALE_10K_UBIQUITOUS_G8", load("s1a_scale_10k_ubiquitous.json")),
    ]
    summaries = [summarize_dataset(n, d) for n, d in datasets]
    total_queries = sum(a["queries"] for s in summaries for a in s["arms"])
    total_slots = sum(a["slot_comparisons"] for s in summaries for a in s["arms"])
    total_mismatch = sum(a["slot_mismatches"] for s in summaries for a in s["arms"])
    total_diff = sum(a["authoritative_outputs_different"] for s in summaries for a in s["arms"])
    stage_coverage = {}
    for s in summaries:
        for a in s["arms"]:
            for k, v in a["stage_checks_by_code"].items():
                stage_coverage[k] = stage_coverage.get(k, 0) + v

    fault_arm = fault["arms"][2]
    fault_summary = {
        "description": "Sensitivity control: S1_FAULT=1 stores ordinal k instead of k+1 in the shadow. Authoritative state is untouched.",
        "arm": fault_arm["arm"],
        "queries_with_slot_mismatch": fault_arm["queries_with_slot_mismatch"],
        "slot_mismatches": fault_arm["cumulative_stats"]["mismatches"],
        "mismatches_by_field": fault_arm["cumulative_stats"]["mismatches_by_field"],
        "first_mismatch": fault_arm["cumulative_stats"]["first_mismatch"],
        "authoritative_outputs_different_from_unobserved": fault_arm["authoritative_parity_queries_different"],
        "detected": fault_arm["queries_with_slot_mismatch"] > 0,
    }

    parity = {
        "schema": "genesis_v4_scale_s1a.shadow_parity/v1",
        "generated_utc": NOW,
        "classification": "SHADOW_EQUIVALENCE_CONTRACT",
        "contract": "For supported non-additive queries, every touched document and active group slot decodes exactly: score bits, quality bits, kind, and document frequency equal the authoritative winner state at every checkpoint; the authoritative retrieval outputs are identical with the shadow enabled and disabled.",
        "totals": {
            "dataset_arm_pairs": len(summaries) * 3,
            "query_executions_shadow_enabled": total_queries,
            "slot_comparisons": total_slots,
            "slot_mismatches": total_mismatch,
            "authoritative_output_differences": total_diff,
        },
        "stage_checkpoint_executions_by_code": stage_coverage,
        "datasets": summaries,
        "sensitivity_control": fault_summary,
        "result": "ORDINAL_SHADOW_EQUIVALENCE_ESTABLISHED" if total_mismatch == 0 and total_diff == 0 else "ORDINAL_SHADOW_MISMATCH",
        "statement": "This is shadow-equivalence evidence only. It does not qualify an authoritative compact representation.",
    }
    dump(parity, "V4_SCALE_S1A_SHADOW_PARITY_V01.json")

    controls = {
        "schema": "genesis_v4_scale_s1a.transition_controls/v1",
        "generated_utc": NOW,
        "rule_level": rules,
        "engine_level": engine,
        "control_coverage": {
            "equal_impact_alternatives": "rule-level case equal_impact_first_seen; engine-level equal-impact rejections: %d on R23, %d on S01, %d on LONGPROSE, %d on SCALE mixed, %d on SCALE ubiquitous (no natural ties occurred in the corpora)" % (
                summaries[0]["arms"][2]["equal_impact_rejections"], summaries[1]["arms"][2]["equal_impact_rejections"],
                summaries[2]["arms"][2]["equal_impact_rejections"], summaries[5]["arms"][2]["equal_impact_rejections"],
                summaries[6]["arms"][2]["equal_impact_rejections"]),
            "same_kind_different_quality": "rule-level case same_kind_different_quality",
            "multiple_replacements": "rule-level multiple_replacements_increasing; engine R23 replacements = %d" % summaries[0]["arms"][2]["replacements"],
            "zero_impact": "rule-level zero_impact_guard",
            "signed_zero": "rule-level signed_zero_guard",
            "unmatched_group": "rule-level unmatched_group_no_events; engine unmatched slots compared on every query",
            "empty_expansion_group": "rule-level empty_group_beside_matched_group",
            "maximum_expansion_count": "rule-level maximum_ten_expansions_last_wins and multiple_replacements_increasing (ordinal 10)",
            "additive_group": "rule-level additive_group_fail_closed; engine-level additive_profile_gen_acq_v01 with compound identifiers triggers fallback",
            "mixed_additive_max_group": "rule-level mixed_additive_and_max_fail_closed",
            "subnormal_inputs": "rule-level subnormal_candidate_exact (supported, exact bits)",
            "non_finite_inputs": "rule-level infinite_then_nan_candidate (supported, exact bits; NaN never replaces)",
            "alternating_query_widths": "engine-level: R23/S01/LONGPROSE/SCALE sequences vary group counts on persistent workspaces; parity holds per query",
            "alternating_supported_fallback": "engine-level alternating_supported_fallback_lifecycle",
            "literal_first_rejection": "engine-level literal_first_stem_policy (rejections counted) and rule-level literal_first_guard_on/off",
            "observation_capacity_exhaustion": "not applicable as a bounded buffer: the shadow keeps counters and a single first-mismatch record. Isolation is tested by the sensitivity control (faulty shadow leaves authoritative outputs unchanged) and by the on/off parity on every dataset.",
        },
        "rule_controls_all_pass": rules["all_pass"],
    }
    dump(controls, "V4_SCALE_S1A_TRANSITION_CONTROLS_V01.json")

    add_engine = engine["controls"][0]
    fallback = {
        "schema": "genesis_v4_scale_s1a.fallback_verification/v1",
        "generated_utc": NOW,
        "policy": "Whole-query fallback whenever any active group contains an additive expansion. The compact comparison is skipped for that query; the authoritative path runs unchanged.",
        "rule_level_fail_closed": {c["case"]: {"observed_mode": c["observed_mode"], "observed_fallback_group_plus_one": c["observed_fallback_group"], "pass": c["pass"]}
                                    for c in rules["cases"] if c["case"].endswith("fail_closed")},
        "engine_level": {
            "additive_profile": {"queries": add_engine["queries"], "fallback_queries": add_engine["fallback_queries"],
                                 "supported_queries": add_engine["supported_queries"],
                                 "additive_groups_seen": add_engine["cumulative_stats"]["additive_groups_seen"],
                                 "authoritative_outputs_equal_to_unobserved": add_engine["authoritative_parity_queries_equal"],
                                 "authoritative_outputs_different": add_engine["authoritative_parity_queries_different"]},
            "alternating_lifecycle": {"queries": engine["controls"][2]["queries"], "supported_queries": engine["controls"][2]["supported_queries"],
                                      "fallback_queries": engine["controls"][2]["fallback_queries"],
                                      "authoritative_outputs_equal_to_unobserved": engine["controls"][2]["authoritative_parity_queries_equal"]},
        },
        "fallback_in_historical_corpora": {s["dataset"]: sum(a["fallback_queries"] for a in s["arms"]) for s in summaries},
        "additive_groups_in_historical_corpora": {s["dataset"]: sum(a["additive_groups_seen"] for a in s["arms"]) for s in summaries},
        "statement": ("Fallback was triggered only by the genuine additive configurations (compound identifiers under the fragment-credit profile). "
                      "None of the historical corpora (R23, S01, LONGPROSE, SCALE) triggers fallback. Fallback results are not reported as successful reconstructions."),
    }
    dump(fallback, "V4_SCALE_S1A_FALLBACK_VERIFICATION_V01.json")

    alloc_doc = {
        "schema": "genesis_v4_scale_s1a.allocation_results/v1",
        "generated_utc": NOW,
        "classification": "ALLOCATION_ONLY_NOT_PERFORMANCE",
        "raw": "raw/s1a_allocation.json",
        "raw_sha256": sha(os.path.join(RAW, "s1a_allocation.json")),
        "results": alloc,
        "reading": ("Requested bytes and peak under the counting allocator. The compact representation alone is 16,000,000 B at 100K; "
                    "historical scratch 54,721,256 B; projected compact scratch (historical minus winner payload plus compact) 19,521,256 B, matching the directive projection. "
                    "The authoritative-plus-shadow allocation is 70,721,256 B and must not be reported as the footprint of an authoritative compact engine."),
        "not_measured": ["allocator-resident bytes beyond requested", "process RSS", "runtime speed"],
    }
    dump(alloc_doc, "V4_SCALE_S1A_ALLOCATION_RESULTS_V01.json")

    contract = {
        "schema": "genesis_v4_scale_s1a.ordinal_contract/v1",
        "generated_utc": NOW,
        "hypothesis": "For a supported non-additive max-winner group, (score f32, quality f32, kind) is recoverable exactly from (score f32, ordinal u8) and the query-local ordered group descriptor.",
        "representation": {"ordinal_0": "unmatched", "ordinal_k_plus_1": "expansion index k of the group", "valid_range": "1 to 10", "score": "original f32 winner score"},
        "authority": "shadow only; the historical winner state remains authoritative throughout",
        "independence": "the shadow computes its own transitions from posting events and the descriptor; it never reads authoritative winner arrays to decide transitions and never reconstructs ordinals from final kinds",
        "transition_rule": "replace when cand > prev (strict); first-seen wins ties; literal-first guard blocks Stem over Lit when active; unmatched slots reset at first touch",
        "descriptor_lifetime": {"kept_in": "DenseScratch.s1_desc (copied at accumulation, valid until the next query)", "checked_through": ["accumulation", "group completion", "structural", "acquisition", "menu", "pack", "diagnostic"]},
        "fallback": "whole query, when any active group has an additive expansion",
        "shadow_storage": {"layout": "capacity width G = 32, addressing unchanged", "bytes_per_slot": 5},
        "checkpoints": {"1_initialization": "shadow reset at workspace enable and at first touch of each document", "2_first_touch_reset": "checked when slots are compared after group completion", "3_initial_assignment": "counted (initial_assignments)", "4_rejected_competitor": "counted (rejected_not_greater)", "5_successful_replacement": "counted (replacements)", "6_equal_impact": "counted (equal_impact_rejections)", "7_group_completion": "per-group checkpoint", "8_acquisition_completion": "checkpoint", "9_structural_evaluation": "checkpoint before structural ordering", "10_menu_selection": "checkpoint at the start of selection", "11_packing_and_v3_delivery": "checkpoint at the start of pack (V3 delivery runs inside pack)", "12_diagnostic_extraction": "checkpoint through the engine diagnostic hook; extraction accessors not separately instrumented", "13_workspace_reuse": "covered by repeated persistent-workspace runs with first-touch reset"},
        "exact_comparison_fields": ["score bits", "quality bits", "kind (variant and payload)", "document frequency derived from the decoded identity", "unmatched sentinel (ordinal 0 gives score 0.0 and kind None)"],
        "not_claimed": ["authoritative compact representation", "any speed or cache benefit", "any qualification"],
    }
    dump(contract, "V4_SCALE_S1A_ORDINAL_CONTRACT_V01.json")

    print("S1a artifacts written; slots", total_slots, "mismatches", total_mismatch, "output diffs", total_diff)


if __name__ == "__main__":
    main()
