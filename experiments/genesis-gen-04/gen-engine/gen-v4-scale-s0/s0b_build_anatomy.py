"""GEN-V4-SCALE-S0-B: build the anatomy, state-liveness, dependency-graph and memory-accounting artifacts.

Inputs:
  raw/s0b_anatomy_probe.json              output of the S0 anatomy probe (layouts and allocation at 200/10K/100K docs)
  V4_SCALE_S0_STATE_SITES_V01.json        output of s0b_state_map.py (source sites per state field)
  raw/s0a_reconcile_r23.json              S0-A per-query output (group_count per query, for active width)
  ../gen-v4-01b/... (not required)

Outputs (this directory):
  V4_SCALE_S0_ANATOMY_V01.json
  V4_SCALE_S0_STATE_LIVENESS_V01.json
  V4_SCALE_S0_STATE_DEPENDENCY_GRAPH_V01.json
  V4_SCALE_S0_MEMORY_ACCOUNTING_V01.json

Stage boundaries inside `search_into_impl` are assigned by source line range (direct_runtime.rs, S0 tree).
Other functions are assigned by name. The assignment is a documented mapping, not an inference.

Usage: python -I s0b_build_anatomy.py
"""
import datetime
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
RAW = os.path.join(HERE, "raw")

PIPELINE = [
    "allocation",
    "query_parse_and_plan",
    "group_construction",
    "posting_traversal_and_winner_accumulation",
    "eligibility_and_candidate_inventory",
    "tier2_backfill",
    "structural_scoring_and_ordering",
    "menu_selection",
    "physical_packing",
    "diagnostic_collection",
    "telemetry",
    "tests_or_module_scope",
]

# search_into_impl sub-stages by line range (S0 tree, direct_runtime.rs)
SEARCH_RANGES = [
    (1623, 1672, "query_parse_and_plan"),
    (1673, 1731, "group_construction"),
    (1732, 1880, "posting_traversal_and_winner_accumulation"),
    (1881, 1943, "eligibility_and_candidate_inventory"),
    (1944, 1975, "tier2_backfill"),
    (1976, 2302, "structural_scoring_and_ordering"),
    (2303, 2309, "menu_selection"),
]

# Stages that are instrumentation or test scope; they are not retrieval consumers.
NON_RETRIEVAL = {"allocation", "telemetry", "tests_or_module_scope"}
DIAGNOSTIC = {"diagnostic_collection"}

FN_STAGE = {
    "with_capacity": "allocation", "new_scratch": "allocation", "new": "allocation",
    "capacity_snapshot": "allocation", "alloc_snapshot": "allocation", "s0_allocation_report": "allocation",
    "v3_capacity_snapshot": "allocation", "scratch_capacity_snapshot": "allocation", "buffer_capacity_snapshot": "allocation",
    "build_acq_groups": "group_construction", "entropy_prepare_query": "query_parse_and_plan",
    "v3_build_pool": "eligibility_and_candidate_inventory", "min_df_ratio": "eligibility_and_candidate_inventory",
    "entropy_pci_lexical": "eligibility_and_candidate_inventory", "entropy_pci_coverage": "eligibility_and_candidate_inventory",
    "tier2_backfill": "tier2_backfill",
    "v3_finish_scoring": "structural_scoring_and_ordering", "check_passive": "structural_scoring_and_ordering",
    "exact_phrase_slice": "structural_scoring_and_ordering", "ordered_frac_slice": "structural_scoring_and_ordering",
    "select_menu_from_scored": "menu_selection", "select_menu": "menu_selection", "select_menu_into": "menu_selection",
    "v3_deliver_into": "menu_selection", "v3_group_mask": "menu_selection", "v3_set_coverage": "menu_selection",
    "v3_steps": "menu_selection", "v3_selected_into": "menu_selection", "v3_inventory_into": "menu_selection",
    "v3_score_hat": "menu_selection", "v3_score_hat_for_external": "diagnostic_collection",
    "pack": "physical_packing", "pack_direct_into": "physical_packing", "greedy_reference_pack": "physical_packing",
    "extract_pool_evidence": "diagnostic_collection", "extract_menu_evidence": "diagnostic_collection",
    "doc_winners_scores": "diagnostic_collection", "v3_diagnostics": "diagnostic_collection", "v3_explain": "diagnostic_collection",
    "entropy_diagnostics": "diagnostic_collection", "entropy_group_rows": "diagnostic_collection",
    "pool_scored_slice": "diagnostic_collection", "pool_scored_ids_into": "diagnostic_collection",
    "selected_menu": "diagnostic_collection", "packed_ids": "diagnostic_collection", "ids": "diagnostic_collection",
    "pre_cap_candidate_count": "diagnostic_collection", "touched_coverage_into": "diagnostic_collection",
    "activity_evaluated": "telemetry", "activity_triggered": "telemetry", "activity_output_changed": "telemetry",
    "activity_excluded": "telemetry", "flush_activity": "telemetry", "acq_counters": "telemetry", "as_str": "telemetry",
    "<module>": "tests_or_module_scope", "telemetry_does_not_change_results_and_delivery_is_grounded": "tests_or_module_scope",
    "bounded_trace_observes_all_three_pipeline_stages_without_changing_output": "tests_or_module_scope",
}

CATEGORY = {
    "winners_score": ("winner state", "retrieval+diagnostic"),
    "winners_qual": ("winner state", "retrieval+diagnostic"),
    "winners_kind": ("winner state", "retrieval+diagnostic"),
    "lexical": ("document lexical state", "retrieval"),
    "cov_weight": ("coverage state", "retrieval"),
    "cov_uniform": ("coverage state", "retrieval"),
    "cov_visible": ("coverage state", "retrieval"),
    "doc_stamp": ("touched-document bookkeeping", "retrieval"),
    "epoch": ("touched-document bookkeeping", "retrieval"),
    "touched": ("touched-document bookkeeping", "retrieval"),
    "fpg": ("match masks and group counts", "retrieval"),
    "doc_tier": ("eligibility state", "retrieval"),
    "doc_prerank": ("pre-ranking state", "retrieval"),
    "pool_cands": ("candidate inventory", "retrieval"),
    "pre_cap_candidates": ("candidate inventory", "retrieval+diagnostic"),
    "pool_scored": ("candidate inventory", "retrieval+diagnostic"),
    "doc_final_scores": ("structural scoring scratch", "retrieval+diagnostic"),
    "v3_inventory": ("candidate inventory", "retrieval+diagnostic"),
    "v3_sel": ("scheduler scratch", "retrieval"),
    "v3_steps": ("scheduler scratch", "retrieval+diagnostic"),
    "v3_nsteps": ("scheduler scratch", "retrieval+diagnostic"),
    "v3_final_cur": ("scheduler scratch", "diagnostic"),
    "v3_final_masks": ("scheduler scratch", "diagnostic"),
    "v3_wg": ("scheduler scratch", "retrieval"),
    "v3_group_count": ("scheduler scratch", "retrieval"),
    "v3_smax": ("scheduler scratch", "retrieval"),
    "v3_diag": ("diagnostic storage", "diagnostic"),
    "v3_rem_bytes": ("menu and packing scratch", "retrieval"),
    "v3_rem_tokens": ("menu and packing scratch", "retrieval"),
    "v3_item_limit_hit": ("menu and packing scratch", "retrieval"),
    "v3_rel_denom": ("menu and packing scratch", "retrieval"),
    "v3_byte_budget": ("query descriptors", "retrieval"),
    "v3_token_budget": ("query descriptors", "retrieval"),
    "menu_cur_g": ("menu and packing scratch", "retrieval"),
    "menu_pool_max_g": ("menu and packing scratch", "retrieval"),
    "menu_remaining": ("menu and packing scratch", "retrieval"),
    "out_internal_docs": ("menu and packing scratch", "retrieval"),
    "pack_menu_max_g": ("menu and packing scratch", "retrieval"),
    "pack_cur_g": ("menu and packing scratch", "retrieval"),
    "pack_rem_docs": ("menu and packing scratch", "retrieval"),
    "pack_sel_docs": ("menu and packing scratch", "retrieval"),
    "pack_att_docs": ("menu and packing scratch", "retrieval"),
    "rev_max": ("query descriptors", "retrieval"),
    "mechanism_activity": ("diagnostic storage", "diagnostic"),
    "acq_counters": ("diagnostic storage", "diagnostic"),
    "by_field": ("structural scoring scratch", "retrieval"),
    "ent_rpci": ("diagnostic storage", "diagnostic"),
    "ent_e": ("diagnostic storage", "diagnostic"),
    "ent_rep": ("diagnostic storage", "diagnostic"),
    "ent_diag": ("diagnostic storage", "diagnostic"),
    "ent_lex": ("diagnostic storage", "diagnostic"),
    "ent_ratio_sum": ("diagnostic storage", "diagnostic"),
    "ent_ratio_n": ("diagnostic storage", "diagnostic"),
    "menu_ids": ("menu and packing scratch", "retrieval"),
    "packed_ids": ("menu and packing scratch", "retrieval"),
    "greedy_ids": ("menu and packing scratch", "diagnostic"),
}

TYPE_OF = {
    "doc_stamp": "u32", "epoch": "u32", "touched": "u32 (Vec, cap min(n,512))", "lexical": "f32",
    "cov_weight": "f32", "winners_score": "f32 (n x 32)", "winners_qual": "f32 (n x 32)",
    "winners_kind": "WinnerKind (8 B, n x 32)", "pool_cands": "(f32, u32, f32)", "pool_scored": "(f64, u32)",
    "by_field": "[(u32,u16,u64); 2]", "fpg": "(u32,u16,u64)", "menu_cur_g": "f32 (32)", "menu_pool_max_g": "f32 (32)",
    "menu_remaining": "(f64, u32)", "rev_max": "i64", "out_internal_docs": "u32", "doc_final_scores": "f64 (n)",
    "pack_menu_max_g": "f32 (32)", "pack_cur_g": "f32 (32)", "pack_rem_docs": "u32", "pack_sel_docs": "u32",
    "pack_att_docs": "u32", "doc_tier": "u8 (n)", "cov_uniform": "f32 (n)", "cov_visible": "f32 (n)",
    "v3_inventory": "u32 (cap n)", "doc_prerank": "u16 (n)", "v3_sel": "u32 (cap 64)", "ent_lex": "f32 (Vec)",
    "v3_steps": "SelectionStep [64] (56 B)", "v3_final_masks": "u64 [64]", "v3_diag": "V3DiagnosticSummary (168 B)",
    "mechanism_activity": "MechanismActivity [13] (24 B)", "acq_counters": "AcqCounters (48 B)",
    "ent_diag": "EntropyDiagnosticSummary", "menu_ids": "u64 (Vec, cap 64 in QueryWorkspace)",
    "packed_ids": "u64 (Vec, cap 64 in QueryWorkspace)", "greedy_ids": "u64 (Vec, cap 64 in QueryWorkspace)",
}


def stage_of(site):
    fn = site["function"]
    top = site["top_function"]
    if top == "search_into_impl":
        ln = site["line"]
        for lo, hi, st in SEARCH_RANGES:
            if lo <= ln <= hi:
                return st
        return "query_parse_and_plan"
    if fn in FN_STAGE:
        return FN_STAGE[fn]
    if top in FN_STAGE:
        return FN_STAGE[top]
    return "diagnostic_collection" if "diagnostic" in fn or "explain" in fn else "tests_or_module_scope"


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def main():
    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    probe = load(os.path.join(RAW, "s0b_anatomy_probe.json"))
    sites_doc = load(os.path.join(HERE, "V4_SCALE_S0_STATE_SITES_V01.json"))
    sites = sites_doc["sites"]
    recon = load(os.path.join(RAW, "s0a_reconcile_r23.json"))

    # active query-group count g on R23 (from the S0-A reconciliation, persistent full-depth arm A2)
    gc = [r["group_count"] for r in recon["variants"]["verify_titled"]["per_query"]["A2_exhaustive"] if not r["refusal"]]
    active = {"queries": len(gc), "min_g": min(gc), "max_g": max(gc), "mean_g": round(sum(gc) / len(gc), 3),
              "allocated_G": 32}

    # ---- per-variable liveness ----
    variables = {}
    for fld, lst in sites.items():
        births = [s for s in lst if s["top_function"] == "with_capacity" or s["function"] == "with_capacity"]
        writes = [s for s in lst if s["access"] == "write" and s not in births]
        reads = [s for s in lst if s["access"] == "read" and s not in births]
        w_stages = sorted({stage_of(s) for s in writes}, key=lambda x: PIPELINE.index(x))
        all_r = {stage_of(s) for s in reads}
        instr_reads = sorted(all_r & NON_RETRIEVAL, key=lambda x: PIPELINE.index(x))
        r_stages = sorted(all_r - NON_RETRIEVAL, key=lambda x: PIPELINE.index(x))
        runtime_stages = [x for x in w_stages + r_stages if x not in NON_RETRIEVAL]
        last_retr = max(runtime_stages, key=lambda x: PIPELINE.index(x)) if runtime_stages else None
        last_diag = "diagnostic_collection" if (set(r_stages) & DIAGNOSTIC) else None
        last = last_retr
        cat, contract = CATEGORY.get(fld, ("unclassified", "retrieval"))
        variables[fld] = {
            "category": cat,
            "contract": contract,
            "representation": TYPE_OF.get(fld, "see layout"),
            "birth": {"function": "with_capacity", "lines": [s["line"] for s in births]} if births else None,
            "writer_sites": [{"line": s["line"], "function": s["function"], "stage": stage_of(s)} for s in writes],
            "writer_stages": w_stages,
            "reader_stages": r_stages,
            "instrumentation_reader_stages": instr_reads,
            "reader_sites_count": len(reads),
            "last_retrieval_use_stage": last,
            "diagnostic_reader": last_diag,
            "reset_sites": [s["line"] for s in writes if s["function"] in ("search_into_impl",) and "fill" in s["text"]],
            "retention_reason": ("allocated once per index (with_capacity) and reused across queries; "
                                 "no shrink policy; capacity equals logical length"),
        }

    # ---- liveness table ----
    liveness = {
        "schema": "genesis_v4_scale_s0.state_liveness/v1",
        "generated_utc": now,
        "source": "V4_SCALE_S0_STATE_SITES_V01.json (lexical scan of S0 tree with brace-depth scoping)",
        "stage_order": PIPELINE,
        "active_group_count_R23": active,
        "variables": {k: {kk: vv for kk, vv in v.items() if kk != "writer_sites"} | {"writer_sites_count": len(v["writer_sites"])}
                      for k, v in sorted(variables.items())},
        "notes": [
            "winners_score, winners_qual and winners_kind are written only inside the posting-traversal loop of search_into_impl (write sites at lines 1814-1816, 1832-1835 and 1876-1878; group-local reset by fill at 1741-1743). They are read after acquisition by menu selection, packing, V3 delivery, entropy diagnostics and extraction helpers, so they are not dead after structural scoring.",
            "Unmatched-group reset is a fill over the document's group slice (search_into_impl, fill lines near 1741-1743).",
            "Heuristic scope: access classes come from a lexical scan; method-call writes are caught by the mutator list. Each site is in the JSON for audit.",
        ],
    }
    with open(os.path.join(HERE, "V4_SCALE_S0_STATE_LIVENESS_V01.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(liveness, f, indent=2)
        f.write("\n")

    # ---- dependency graph ----
    edges = {}
    for fld, v in variables.items():
        for ws in v["writer_stages"]:
            for rs in v["reader_stages"]:
                if ws != rs and ws not in NON_RETRIEVAL:
                    edges.setdefault((ws, rs), []).append(fld)
    nodes = sorted({x for e in edges for x in e}, key=lambda x: PIPELINE.index(x))
    graph = {
        "schema": "genesis_v4_scale_s0.state_dependency_graph/v1",
        "generated_utc": now,
        "nodes": nodes,
        "edges": [{"from_stage": a, "to_stage": b, "state_fields": sorted(fs)} for (a, b), fs in sorted(edges.items(), key=lambda kv: (PIPELINE.index(kv[0][0]), PIPELINE.index(kv[0][1])))],
    }
    with open(os.path.join(HERE, "V4_SCALE_S0_STATE_DEPENDENCY_GRAPH_V01.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(graph, f, indent=2)
        f.write("\n")

    # ---- anatomy ----
    regimes = {r["n_docs"]: r for r in probe["dense_scratch_regimes"]}
    by_category = {}
    for fld, v in variables.items():
        by_category.setdefault(v["category"], []).append(fld)
    anatomy = {
        "schema": "genesis_v4_scale_s0.anatomy/v1",
        "generated_utc": now,
        "tree": "experiments/genesis-gen-04/gen-engine-scale-s0 (FOB cap-32 reference + S0 measurement accessors)",
        "measurement_method": "std::mem::size_of / align_of in-process (s0_type_layouts); capacity from Vec::capacity via accessor s0_allocation_report; requested live bytes by counting GlobalAlloc around DenseScratch::with_capacity",
        "layouts": probe["layouts"],
        "allocation_regimes": {str(n): {"requested_live_bytes": r["requested_live_bytes_counting_allocator"],
                                        "sum_capacity_bytes": r["sum_capacity_times_element_bytes"],
                                        "difference": r["difference_requested_minus_capacity_sum"],
                                        "per_doc_bytes": round(r["per_doc_bytes_all_arrays"], 3)}
                               for n, r in regimes.items()},
        "per_array_100K": regimes[100000]["arrays"],
        "categories": by_category,
        "allocated_group_capacity": 32,
        "active_group_count": active,
        "statement": "Winner arrays are sized n_docs x MAX_GROUPS (32). The active query-group count g (R23 range shown) is not used to size them.",
    }
    with open(os.path.join(HERE, "V4_SCALE_S0_ANATOMY_V01.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(anatomy, f, indent=2)
        f.write("\n")

    # ---- memory accounting ----
    r100 = regimes[100000]
    winners_bytes = next(a["capacity_bytes"] for a in r100["arrays"] if a["name"] == "winners_score") + \
        next(a["capacity_bytes"] for a in r100["arrays"] if a["name"] == "winners_qual") + \
        next(a["capacity_bytes"] for a in r100["arrays"] if a["name"] == "winners_kind")
    total = r100["requested_live_bytes_counting_allocator"]
    accounting = {
        "schema": "genesis_v4_scale_s0.memory_accounting/v1",
        "generated_utc": now,
        "units": "decimal megabytes (10^6 bytes), as used by the FOB record",
        "dense_scratch_100K": {
            "total_bytes_measured": total,
            "winner_payload_bytes_formula": "n x 32 x (4 + 4 + 8)",
            "winner_payload_bytes": winners_bytes,
            "winner_payload_fraction_of_scratch": round(winners_bytes / total, 6),
            "non_winner_per_doc_bytes": total / 100000 - winners_bytes / 100000,
            "per_doc_total_bytes": total / 100000,
        },
        "fob_expedition0_reconciliation": {
            "source": "fob-v4/bench-dev/SCALE_DEV_V01_BASELINE_RESULTS.json, row S2_docs100k_len64_mixed_g8",
            "fob_workspace_retained_mb": 54.72,
            "s0_measured_scratch_mb": round(total / 1e6, 6),
            "fob_index_retained_mb": 249.84,
            "fob_winner_payload_derived_mb": 51.20,
            "s0_winner_payload_mb": round(winners_bytes / 1e6, 6),
            "fob_winner_fraction_derived": 0.936,
            "s0_winner_fraction": round(winners_bytes / total, 6),
            "status": "workspace retained reproduced by direct allocation of DenseScratch::with_capacity(100000); the index figure is not re-measured here",
        },
        "measured_vs_derived": {
            "measured": ["layout sizes and alignments", "capacities and requested live bytes of DenseScratch at 200/10K/100K documents"],
            "derived": ["winner payload (formula n x 32 x 16)", "fractions", "per-document bytes"],
            "not_measured": ["index heap (FOB value only)", "allocator-resident bytes beyond requested bytes", "process RSS", "cache residency"],
        },
        "active_width_note": "Arrays are allocated for G=32. The R23 active count g ranges over the values in active_group_count; bytes touched per query scale with g only for the per-group slices that are read.",
        "dense_footprint_model_note": "DenseFootprint (direct_runtime.rs:135) is a formula-based accounting model, separate from allocation measurement.",
    }
    with open(os.path.join(HERE, "V4_SCALE_S0_MEMORY_ACCOUNTING_V01.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(accounting, f, indent=2)
        f.write("\n")
    print("wrote S0-B artifacts; winners fraction", round(winners_bytes / total, 4), "active g", active)


if __name__ == "__main__":
    main()
