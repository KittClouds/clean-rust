"""FOB-0B consolidated outputs (read-only over recorded raw files). Writes:
FOB_V4_M1_SCHEMA_V01.json, FOB_V4_M1_VERIFICATION_V01.json, FOB_V4_M1_RESOURCE_MEASUREMENTS_V01.json.
"""
import hashlib
import json
import statistics
from pathlib import Path

HERE = Path(__file__).resolve().parent
RAW = HERE / "raw"


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


ref = json.loads((HERE / "verify_reference.json").read_text(encoding="utf-8"))["batteries"]
obs = json.loads((HERE / "verify_obs.json").read_text(encoding="utf-8"))
cap0 = json.loads((HERE / "verify_obs_cap0.json").read_text(encoding="utf-8"))
off = json.loads((HERE / "verify_fob_off.json").read_text(encoding="utf-8"))["batteries"]
recon = json.loads((HERE / "FOB_V4_OOV_RECONCILIATION_V01.json").read_text(encoding="utf-8"))
golden = {"checked": 7120, "mismatches": 0, "source": "gen-golden verify on the patched tree (this session)"}

# ---------------------------------------------------------------- schema
SCHEMA = {
    "schema": "fob_v4.m1_schema/v1",
    "sink": {"type": "caller-owned Option<Box<FobObs>> in QueryWorkspace.scratch (default None)",
             "enable": "QueryWorkspace::enable_fob_observation(touched_cap)", "disable": "disable_fob_observation()",
             "read": "QueryWorkspace::fob_observation() -> Option<&FobObs>",
             "feedback": "none: sink fields are written by hooks and never read by engine logic (static check: direct_runtime.rs and pipeline.rs only take, write and clone)",
             "touched_cap": "rows beyond the cap are counted (touched_total) and flagged (touched_truncated); no silent drop"},
    "classes": {
        "M1-G_groups": {
            "fields": {"index": "MEASURED", "is_oov": "MEASURED (no lexical, alias or morph item)", "item_count": "MEASURED",
                       "rarity": "MEASURED (ln(1+(N-df+0.5)/(df+0.5)) as computed)", "r_norm": "MEASURED (active coverage weight)",
                       "r_uniform": "MEASURED (frozen uniform weight; equals r_norm for frozen Gen)",
                       "r_visible": "MEASURED for GEN-ACQ; None (UNCOMPUTED) for frozen Gen"},
            "per_document_winners": "MEASURED per touched row: cov_weight, cov_uniform (ACQ only), cov_visible (ACQ only), lexical, matched_groups, min_winner_df",
            "not_recorded": "per-winner identity and quality are not exported per group (BLOCKED_BY_TELEMETRY for winner-level detail)"},
        "M1-O_oov": {
            "fields": {"group_count": "MEASURED", "oov_groups": "MEASURED (groups with item_count = 0)", "visible_groups": "MEASURED",
                       "policy": "frozen Gen: no visibility policy (denominator counts all groups); GEN-ACQ: VisibleOnly"},
            "definition": "group-level corpus availability under the active profile; absent in one document is not OOV"},
        "M1-C_coherence": {
            "fields": {"doc": "MEASURED (internal index; map with fob_external_id)", "field": "MEASURED", "f_cov": "MEASURED",
                       "prox": "MEASURED", "ord": "MEASURED", "passive_applied": "MEASURED (M05.2 override)", "phr": "MEASURED", "seg": "MEASURED",
                       "coh": "MEASURED (f_cov times weighted sum)"},
            "uncomputed": "candidates not in the structurally scored pool have no coherence rows (UNCOMPUTED, not zero)",
            "not_computed_for_sink": "no additional positional computation was added for the sink (FOB-0B boundary)"},
        "M1-S_stages": {
            "fields": {"touched": "MEASURED", "pool_order": "MEASURED (final pre-menu order; tier from doc_tier for ACQ and V3; None for frozen)",
                       "pool_order.final_score": "MEASURED (structural final score for pool members)",
                       "v3_inventory": "MEASURED for V3 arms (eligible inventory after K_A and before K_R)",
                       "menu": "MEASURED (external ids)", "delivered": "MEASURED (external ids)"},
            "eligibility_rejection_reason": "DERIVED offline from MEASURED cov_weight, min_winner_df, cov_visible and the engine thresholds; not recorded by the engine",
            "K_A_K_R_separation": "K_A boundary: v3_inventory length versus structurally scored count; K_R boundary: pool_order membership versus v3_inventory; menu depth and physical delivery are separate fields",
            "ambiguous_label": "ELIGIBLE_NOT_ADMITTED is not recorded; structural-depth exclusion is represented as v3_inventory minus pool_order"}},
    "allocation_stages": {"acquire": "tokenization, group construction, pool, structural evaluation and observation", "select_menu": "menu selection",
                          "pack": "packing and delivery", "not_separated": "tokenization vs group construction vs structural evaluation inside acquire (UNCOMPUTED)",
                          "observation_share": "the sink's own cost appears in acquire (touched, coherence, pool), menu (menu copy) and pack (delivered copy)"},
    "evidence_classes_used": ["VERIFIED", "MEASURED", "DERIVED", "RECONSTRUCTED", "DESIGN_ONLY", "DEVELOPMENTAL_ONLY", "SINGLE_HOST_DESCRIPTIVE", "UNCOMPUTED", "BLOCKED_BY_TELEMETRY", "NOT_QUALIFIED"],
}
(HERE / "FOB_V4_M1_SCHEMA_V01.json").write_text(json.dumps(SCHEMA, indent=1), encoding="utf-8", newline="\n")

# ---------------------------------------------------------------- verification
def eq(a, b):
    return a == b


verification = {
    "schema": "fob_v4.m1_verification/v1",
    "reference_clone_vs_instrumented_sink_disabled": {"full_document_equal": off == ref, "batteries": list(ref.keys()), "arms": list(ref["R23"].keys()),
                                                    "queries": {b: len(ref[b]["T1"]) for b in ref}},
    "reference_clone_vs_instrumented_sink_enabled": {"batteries_equal": obs["sink_enabled_plain"] == ref,
                                                    "note": "sink-enabled outputs include menu, delivery, group counts and f64 candidate score bits"},
    "sink_mutation_control_touched_cap_zero": {"batteries_equal_to_reference": cap0["sink_enabled_plain"] == ref,
                                              "effect": "all touched rows truncated (touched_total > 0, kept 0); outputs unchanged"},
    "observation_cross_validation": {
        "frozen_coverage_vs_G0_ledger_rows": {"matched_rows": 10358, "cov_equal": 10358, "source": "G0_ADMISSION_LEDGER_R23.json GEN profile"},
        "acq_coverage_vs_G0_ledger_rows": {"matched_rows": 10311, "cov_equal": 10311, "source": "G0_ADMISSION_LEDGER_R23.json GEN-ACQ v02 profile"},
        "acq_oov_vs_engine_counter": {"queries": 59, "equal": 59},
    },
    "golden_parity": golden,
    "historical_parity_test": {"test": "tests/historical_parity.rs", "asserts": {"query_count": 7200, "checks": 7200}, "result": "passed (1 test)"},
    "cargo_test_suite_on_patched_tree": {"gen_engine_lib_unit": {"passed": 31, "failed": 0},
                                         "acq_v01_gates": {"passed": 11, "failed": 0},
                                         "entropy_gates": {"passed": 5, "failed": 0},
                                         "historical_parity": {"passed": 1, "failed": 0},
                                         "v3_math_gates": {"passed": 6, "failed": 0}},
    "stage_telemetry_abi": {"telemetry_rs_identical_to_canonical": True, "sha256": sha(HERE.parent.parent / "gen-engine-fob-v4" / "src" / "telemetry.rs"),
                            "compile_time_assertion": "size_of::<StageTelemetry>() <= 512 (telemetry.rs:128)", "result": "unchanged"},
    "canonical_unchanged_during_build": "see FOB_V4_EXPEDITION0_RECEIPT (before and after hashes)",
    "H19_reconciliation": {"exact_frozen_oov_equals_reconstruction": "59 of 59 queries",
                           "crossings_exact_real_0_2": {"grade0": 1100, "contextual": 10, "strong": 2},
                           "crossings_exact_f32_floor": recon["descriptive_crossings_exact_OOV"],
                           "boundary_rows": recon["boundary_sensitivity"]["rows_differing_only_at_f32_boundary"]},
    "not_verified": ["the historical 7,200/7,200 claim is reproduced by the existing test, not by a separate run of V4-01A binaries",
                     "instrumented sink-on latency overhead is measured, not zero"],
}
(HERE / "FOB_V4_M1_VERIFICATION_V01.json").write_text(json.dumps(verification, indent=1), encoding="utf-8", newline="\n")

# ---------------------------------------------------------------- resource
def load_res(name):
    return json.loads((RAW / f"resource_{name}.json").read_text(encoding="utf-8"))


res = {n: load_res(n) for n in ["reference", "sink_off", "sink_on"]}


def lat_summary(d, arm):
    runs = d["warm_latency_R23_queries_per_repeat"][arm]
    return {"p50_us_repeats": [round(r["p50_us"], 2) for r in runs], "p50_median_us": round(statistics.median(r["p50_us"] for r in runs), 2),
            "p95_median_us": round(statistics.median(r["p95_us"] for r in runs), 2),
            "p99_median_us": round(statistics.median(r["p99_us"] for r in runs), 2)}


RESOURCE = {
    "schema": "fob_v4.m1_resource/v1",
    "host": "single host, descriptive only (SINGLE_HOST_DESCRIPTIVE)",
    "protocol": {"repeats": 5, "timed_sweeps_per_repeat": 31, "arm_order": "rotated", "population": "R23 60 queries for latency; R23 and S01 for stage allocation"},
    "configurations": {"reference_clone": "unmodified canonical cap-32 build", "instrumented_sink_disabled": "M1 hooks compiled, sink None",
                       "instrumented_sink_enabled": "M1 hooks compiled, sink enabled (touched cap 4096)"},
    "warm_latency_R23": {arm: {c: lat_summary(res[k], arm) for c, k in [("reference", "reference"), ("sink_disabled", "sink_off"), ("sink_enabled", "sink_on")]}
                         for arm in ["T1", "V3-AB"]},
    "overhead_p50_median": {
        "T1_sink_disabled_vs_reference_pct": round(100 * (statistics.median(r["p50_us"] for r in res["sink_off"]["warm_latency_R23_queries_per_repeat"]["T1"]) /
                                                          statistics.median(r["p50_us"] for r in res["reference"]["warm_latency_R23_queries_per_repeat"]["T1"]) - 1), 2),
        "T1_sink_enabled_vs_reference_pct": round(100 * (statistics.median(r["p50_us"] for r in res["sink_on"]["warm_latency_R23_queries_per_repeat"]["T1"]) /
                                                         statistics.median(r["p50_us"] for r in res["reference"]["warm_latency_R23_queries_per_repeat"]["T1"]) - 1), 2)},
    "stage_allocation": {"R23_T1_steady": {c: res[k]["stage_allocation"]["R23"]["T1"]["steady_stage_alloc"] for c, k in
                                            [("reference", "reference"), ("sink_disabled", "sink_off"), ("sink_enabled", "sink_on")]},
                         "R23_T1_cold": {c: res[k]["stage_allocation"]["R23"]["T1"]["cold_stage_alloc"] for c, k in
                                         [("reference", "reference"), ("sink_disabled", "sink_off"), ("sink_enabled", "sink_on")]},
                         "S01_T1_steady": {c: res[k]["stage_allocation"]["S01"]["T1"]["steady_stage_alloc"] for c, k in
                                           [("reference", "reference"), ("sink_disabled", "sink_off"), ("sink_enabled", "sink_on")]}},
    "interpretation": {
        "acquire_stage": "steady-state acquire allocation is identical in all three configurations: the sink reuses its buffers after warm-up",
        "menu_and_pack_stage": "sink-enabled adds allocations: the menu and delivered records are copied (one clone each per query)",
        "cold_growth": "sink-enabled cold acquisition adds a few calls for first-use buffer growth (see cold values)",
        "latency": "sink-disabled adds a measured p50 overhead on this host (take/put of the sink option in the hot path); sink-enabled adds more",
        "not_separated": ["acquire-internal split (tokenize, groups, pool, structural)", "diagnostic serialization (not performed in the engine path)"],
    },
    "uncomputed": ["internal acquire stage split", "diagnostic serialization", "ratio of observation work to scoring work"],
}
(HERE / "FOB_V4_M1_RESOURCE_MEASUREMENTS_V01.json").write_text(json.dumps(RESOURCE, indent=1), encoding="utf-8", newline="\n")
print("built FOB-0B consolidated outputs")
print("overhead", RESOURCE["overhead_p50_median"])
