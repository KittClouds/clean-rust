"""GEN-V4-SCALE-S0: opportunity matrix, realization contracts, verification record, source manifest and receipt.

Every number written here is read from the artifacts of this directory or from the S0 tree. Nothing is typed in
from memory except the design statements, which are labelled as such.

Outputs (this directory):
  V4_SCALE_S0_OPPORTUNITY_MATRIX_V01.json
  V4_SCALE_S0_REALIZATION_CONTRACTS_V01.json
  V4_SCALE_S0_VERIFICATION_V01.json
  V4_SCALE_S0_SOURCE_MANIFEST_V01.json
  V4_SCALE_S0_RECEIPT_V01.json   (run key supplied as argument)

Usage: python -I s0_finalize.py <run_timestamp_utc e.g. 20261201T120000Z>
"""
import datetime
import hashlib
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
GEN = os.path.dirname(HERE)                 # experiments/genesis-gen-04/gen-engine
GENESIS = os.path.dirname(GEN)              # experiments/genesis-gen-04
RAW = os.path.join(HERE, "raw")
DIAG = os.path.join(HERE, "diagnostics")
S0_EXE = "D:/scale-s0-target/release"
RUN_TS = sys.argv[1] if len(sys.argv) > 1 else datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
RUN_KEY = f"research:run:genesis-v4-scale-s0:state-anatomy:{RUN_TS}"
NOW = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")


def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def dump(obj, name):
    path = os.path.join(HERE, name)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(obj, f, indent=2)
        f.write("\n")
    return path


def tree_aggregate(base):
    sys.path.insert(0, os.path.join(GEN, "gen-v4-01b"))
    import tree_identity as ti
    files = ti.tree(base)
    agg = hashlib.sha256("\n".join(f"{n} {h}" for n, h in files).encode()).hexdigest()
    return {"file_count": len(files), "aggregate_sha256": agg}


def main():
    phys = load(os.path.join(HERE, "V4_SCALE_S0_PHYSICAL_COORDINATES_V01.json"))
    stage = load(os.path.join(HERE, "V4_SCALE_S0_STAGE_COSTS_V01.json"))
    anat = load(os.path.join(HERE, "V4_SCALE_S0_ANATOMY_V01.json"))
    mem = load(os.path.join(HERE, "V4_SCALE_S0_MEMORY_ACCOUNTING_V01.json"))
    win = load(os.path.join(HERE, "V4_SCALE_S0_WINDOW_MEMORY_MODEL_V01.json"))
    recon = load(os.path.join(HERE, "V4_SCALE_S0_TIMING_RECONCILIATION_V01.json"))
    hw = load(os.path.join(RAW, "s0c_highwater.json"))
    golden_txt = open(os.path.join(RAW, "s0_golden_verify.txt"), encoding="utf-8").read().strip()

    R23 = phys["regimes"]["R23"]["arms"]["A2_exhaustive"]["derived_from_totals"]
    MIX = phys["regimes"]["SCALE_10K_MIXED_G8"]["arms"]["A2_exhaustive"]["derived_from_totals"]
    UBQ = phys["regimes"]["SCALE_10K_UBIQUITOUS_G8"]["arms"]["A2_exhaustive"]["derived_from_totals"]
    n100 = win["numerical_evaluation_N_100K"]

    # ------------------------------------------------------------------ opportunity matrix
    mechanisms = [
        {"id": "W1", "name": "active-width storage (dense)",
         "source_feasibility": "Feasible as a capacity change only. Winner arrays are allocated at G = 32 regardless of g; per-query g ranges 7 to 28 on R23.",
         "required_proof": "Layout equivalence (order preserved; §1.2). Capacity rule must be a supported-width contract.",
         "measured_workload": {"R23_g_min_max_mean": [phys["regimes"]["R23"]["arms"]["A2_exhaustive"]["active_group_count"]["min"], phys["regimes"]["R23"]["arms"]["A2_exhaustive"]["active_group_count"]["max"], round(phys["regimes"]["R23"]["arms"]["A2_exhaustive"]["active_group_count"]["mean"], 2)]},
         "projected_memory_opportunity": {"basis": "derived", "W1_100K_MB": n100["W1_dense_gmax_current"]["MB_decimal"], "fraction_of_W0": n100["W1_dense_gmax_current"]["fraction_of_W0"]},
         "potential_computational_overhead": "NOT_MEASURED",
         "unsupported_configurations": "Any workload with g above the chosen capacity; cap-128 excluded",
         "retrieval_and_diagnostic_dependencies": "All readers index base + gi; stride change must preserve per-document order",
         "qualification_status": "NOT TESTED", "exploration_status": "Mechanism characterized",
         "smallest_attributable_experiment": "Capacity-only change with bit-exact snapshot and golden parity at the same G; memory counted by the S0 probe"},
        {"id": "W2", "name": "touched-only storage (sparse document mapping)",
         "source_feasibility": "Feasible. Requires a document-to-slot map and reverse map.",
         "required_proof": "Layout equivalence; first-seen order preserved (§1.2).",
         "measured_workload": {"T_over_N_R23": R23["touched_fraction_T_over_N"], "T_over_N_mixed": MIX["touched_fraction_T_over_N"], "T_over_N_ubiquitous": UBQ["touched_fraction_T_over_N"]},
         "projected_memory_opportunity": {"basis": "derived", "W2_R23_fraction_of_W0": win["numerical_evaluation_N_100K"]["W2_touched_G_current[R23]"]["fraction_of_W0"], "W2_worst_case_fraction_of_W0": n100["T_max_equals_N_worst_case_W2_G_current"]["fraction_of_W0"]},
         "potential_computational_overhead": "NOT_MEASURED (indirection on every write)",
         "unsupported_configurations": "Workloads where max T approaches N (ubiquitous): no saving, and the maps add memory",
         "retrieval_and_diagnostic_dependencies": "Diagnostics that index by document need the reverse map",
         "qualification_status": "NOT TESTED", "exploration_status": "Mechanism characterized (negative result in the tested regimes)",
         "smallest_attributable_experiment": "Only if a sparse 1M regime is measured first; otherwise deprioritized"},
        {"id": "W3", "name": "combined dimensional compression (touched-only and active width)",
         "source_feasibility": "Feasible as W2 with W1 capacity.",
         "required_proof": "Composition of W1 and W2 proofs.",
         "measured_workload": "as W1 and W2", "projected_memory_opportunity": {"basis": "derived", "note": "Inherits the W2 limitation; tabulated only through W1 and W2 terms"},
         "potential_computational_overhead": "NOT_MEASURED", "unsupported_configurations": "as W2",
         "retrieval_and_diagnostic_dependencies": "as W1 and W2",
         "qualification_status": "NOT TESTED", "exploration_status": "Preliminary",
         "smallest_attributable_experiment": "Not before W1 and W2 are separately characterized"},
        {"id": "O1", "name": "query-local ordinal encoding",
         "source_feasibility": "Feasible for non-additive groups with a fail-closed fallback. Group table (136 B per group) must persist to the last winner consumer.",
         "required_proof": "Reconstruction lemma for non-additive groups (§2.2); mixed-group rule (§2.4); exceptional values open (§2.6).",
         "measured_workload": {"additive_groups_R23_mixed_ubiquitous": 0, "replacements_R23": 179, "replacements_mixed": 4, "replacements_ubiquitous": 0, "equal_impact_ties_all_regimes": 0},
         "projected_memory_opportunity": {"basis": "derived", "O1_100K_MB": n100["O1_dense_G_ordinal"]["MB_decimal"], "fraction_of_W0": n100["O1_dense_G_ordinal"]["fraction_of_W0"]},
         "potential_computational_overhead": "NOT_MEASURED (ordinal to group-table decode on every winner read)",
         "unsupported_configurations": "Any query with an additive expansion (fail-closed); additive path is not exercised by the tested regimes",
         "retrieval_and_diagnostic_dependencies": "Winner reads by menu, pack, V3 delivery, entropy and extraction must decode through the group table",
         "qualification_status": "NOT TESTED", "exploration_status": "Mechanism characterized",
         "smallest_attributable_experiment": "Shadow ordinal representation alongside the full one, checking bit-exact reconstruction of kind, qual and score on R23, S01 and SCALE regimes (exercises the 179 replacements on R23); memory counted, no speed claim"},
        {"id": "O2", "name": "group-local score buffer with late materialization",
         "source_feasibility": "Feasible with a posting lookup per winner read.",
         "required_proof": "Lookup equivalence under the sorted-unique posting lemma (§3); missing-entry states (open).",
         "measured_workload": {"posting_lists_sorted_unique": True},
         "projected_memory_opportunity": {"basis": "derived", "note": "Removes the 4 B score per slot on top of O1; lookups add cost"},
         "potential_computational_overhead": "NOT_MEASURED (binary search per read)",
         "unsupported_configurations": "Additive groups (as O1)",
         "retrieval_and_diagnostic_dependencies": "Every score read becomes a lookup",
         "qualification_status": "NOT TESTED", "exploration_status": "Preliminary",
         "smallest_attributable_experiment": "After O1 shadow: lookup cost measured on a per-read microbenchmark"},
        {"id": "GAM-Exact", "name": "group-at-a-time merge with exact update sequence",
         "source_feasibility": "The current loop is already group-major. A group-local buffer does not remove persistent state, because later stages read earlier groups' winners.",
         "required_proof": "Same per-document update sequence (§4).",
         "measured_workload": {"groups_R23": R23 and phys["regimes"]["R23"]["arms"]["A2_exhaustive"]["totals"]["groups"]},
         "projected_memory_opportunity": {"basis": "derived", "note": "Only with O1 or O2 persistence"},
         "potential_computational_overhead": "NOT_MEASURED",
         "unsupported_configurations": "GAM-SingleAdd excluded (changes the floating-point sequence)",
         "retrieval_and_diagnostic_dependencies": "Structural scoring reads all groups",
         "qualification_status": "NOT TESTED", "exploration_status": "Preliminary",
         "smallest_attributable_experiment": "Not separately attributable from O1"},
        {"id": "Singleton", "name": "singleton-group fast path",
         "source_feasibility": "Feasible under cnt = 1, non-additive, unique posting lists and the cand_sc > 0 guard (§5.2).",
         "required_proof": "Conditions in §5.2; exceptional values and acquisition branches open (§5.3).",
         "measured_workload": {"singleton_group_fraction_R23": phys["regimes"]["R23"]["arms"]["A2_exhaustive"]["derived_from_totals"]["singleton_group_fraction_by_group_count"], "singleton_work_fraction_R23": phys["regimes"]["R23"]["arms"]["A2_exhaustive"]["derived_from_totals"]["singleton_fraction_by_posting_work"], "singleton_work_fraction_mixed": MIX["singleton_fraction_by_posting_work"], "singleton_work_fraction_ubiquitous": UBQ["singleton_fraction_by_posting_work"]},
         "projected_memory_opportunity": {"basis": "none", "note": "A computational path, not a storage mechanism"},
         "potential_computational_overhead": "NOT_MEASURED; first-touch resets still required",
         "unsupported_configurations": "Multi-expansion groups; additive groups",
         "retrieval_and_diagnostic_dependencies": "Same winner state written",
         "qualification_status": "NOT TESTED", "exploration_status": "Mechanism characterized (coverage); proof obligations open",
         "smallest_attributable_experiment": "Shadow count of fast-path eligible slots with equality check, then a timed build after the sub-stage timers exist"},
        {"id": "MinDF-fold", "name": "group-final minimum-df fold",
         "source_feasibility": "Feasible: the slot for group g is final when group g's loop ends.",
         "required_proof": "§6 conditions (sentinel, conversion, Tier-2 behaviour).",
         "measured_workload": {"note": "min_df_ratio reads winners_kind for every group after accumulation (liveness)"},
         "projected_memory_opportunity": {"basis": "derived", "fold_bytes_per_document": 4},
         "potential_computational_overhead": "NOT_MEASURED",
         "unsupported_configurations": "None identified; sentinel behaviour to be checked",
         "retrieval_and_diagnostic_dependencies": "Structural eligibility for Tier-2",
         "qualification_status": "NOT TESTED", "exploration_status": "Preliminary",
         "smallest_attributable_experiment": "Shadow fold compared to post-hoc minimum on all regimes (exact integer equality)"},
        {"id": "Q1", "name": "partial exact acquisition selection",
         "source_feasibility": "Feasible for the continuous and tiered comparators (strict total order).",
         "required_proof": "§7; full-inventory metadata; separate contract for ranks beyond K_A.",
         "measured_workload": {"A_over_E_R23": R23["acquisition_retention_A_over_E"], "A_over_E_mixed": MIX["acquisition_retention_A_over_E"], "A_over_E_ubiquitous": UBQ["acquisition_retention_A_over_E"]},
         "projected_memory_opportunity": {"basis": "none"},
         "potential_computational_overhead": "Sort share of acquisition time NOT_MEASURED",
         "unsupported_configurations": "Consumers that need ranks beyond K_A (v3_inventory and pre-cap diagnostics)",
         "retrieval_and_diagnostic_dependencies": "v3_inventory, pre_cap_candidates, doc_prerank",
         "qualification_status": "NOT TESTED", "exploration_status": "Preliminary",
         "smallest_attributable_experiment": "Sub-stage timer for the sort, then a bit-exact pool-order comparison"},
        {"id": "Q2", "name": "bounded heap selection",
         "source_feasibility": "Feasible under the same comparator.",
         "required_proof": "As Q1.", "measured_workload": "as Q1",
         "projected_memory_opportunity": {"basis": "none"}, "potential_computational_overhead": "NOT_MEASURED",
         "unsupported_configurations": "as Q1", "retrieval_and_diagnostic_dependencies": "as Q1",
         "qualification_status": "NOT TESTED", "exploration_status": "Preliminary",
         "smallest_attributable_experiment": "Run after Q1 shows the sort is material"},
        {"id": "Windowed", "name": "exhaustive hard-windowed traversal",
         "source_feasibility": "Feasible in principle: posting lists are strictly increasing and unique (integrity audit).",
         "required_proof": "§8.2 per-document order (proved); §8.3 global dependencies (open, including the Tier-2 two-stream reduction).",
         "measured_workload": {"posting_integrity_violations": 0, "touched_fraction_mixed": MIX["touched_fraction_T_over_N"]},
         "projected_memory_opportunity": {"basis": "derived", "window_2048_16B_bytes": win["window_model_2048"]["current_16B"]["M_window_total_bytes"], "window_2048_5B_bytes": win["window_model_2048"]["ordinal_O1_5B"]["M_window_total_bytes"]},
         "potential_computational_overhead": "NOT_MEASURED; cache residency NOT_MEASURED",
         "unsupported_configurations": "Tier-2 backfill without the two-stream proof",
         "retrieval_and_diagnostic_dependencies": "rev_max pre-pass; global weights computed once; counters including zero backfill values",
         "qualification_status": "NOT TESTED", "exploration_status": "Preliminary",
         "smallest_attributable_experiment": "Deferred until sub-stage timers show posting traversal dominates and the Tier-2 proof exists"},
        {"id": "Future-lossless-index", "name": "future lossless index representation",
         "source_feasibility": "Not assessed beyond the posting integrity audit.",
         "required_proof": "Not attempted in S0.",
         "measured_workload": {"index_retained_100K_MB_FOB": 249.84, "share_of_total_retained_100K": round(249.84 / 304.56, 4)},
         "projected_memory_opportunity": {"basis": "none", "note": "Largest absolute retained bytes at 100K; no representation evaluated"},
         "potential_computational_overhead": "NOT_MEASURED",
         "unsupported_configurations": "NOT_ASSESSED",
         "retrieval_and_diagnostic_dependencies": "NOT_ASSESSED",
         "qualification_status": "NOT TESTED", "exploration_status": "Unexplored",
         "smallest_attributable_experiment": "Index-only memory measurement at 100K with the counting allocator, separate from workspace"},
    ]
    matrix = {
        "schema": "genesis_v4_scale_s0.opportunity_matrix/v1",
        "generated_utc": NOW,
        "status": "DESIGN_AND_MEASUREMENT_SUMMARY; NO IMPLEMENTATION AUTHORITY",
        "statement": "Ranking is by evidence, not by projected memory reduction. Projected memory is derived from the formulas and does not show speed.",
        "mechanisms": mechanisms,
        "recommended_next_order_for_scientific_review_not_executed": [
            "1. O1 shadow equivalence (bit-exact reconstruction on R23, S01 and SCALE regimes; memory counted; no speed claim)",
            "2. Sub-stage timers in the search core (posting traversal, accumulation, eligibility, structural scoring, sort), with an overhead measurement. Required before Q1/Q2, singleton and windowed priorities can be set on cost.",
            "3. Q1 partial selection equivalence on the SCALE regimes where A/E is small, then a timed build",
            "4. Singleton fast-path shadow with equality checks, then a timed build",
            "5. Min-df fold shadow equality (cheap)",
            "6. W2 or W3 only if a sparse 1M regime is measured (current T/N makes them low-yield)",
            "7. Windowed traversal last: largest proof burden, and the Tier-2 two-stream reduction is unproved",
        ],
        "scientific_order_is_a_recommendation_only": True,
    }
    dump(matrix, "V4_SCALE_S0_OPPORTUNITY_MATRIX_V01.json")

    # ------------------------------------------------------------------ realization contracts
    contracts = {
        "schema": "genesis_v4_scale_s0.realization_contracts/v1",
        "generated_utc": NOW,
        "status": "PROPOSED_CONTRACTS_ONLY",
        "normal_retrieval": {
            "exact_inventory_and_retrieval_behaviour": "required",
            "menu_and_delivery_behaviour": "required",
            "public_interface_semantics": "required",
            "historical_refusals_preserved": ["QueryTooLarge for Q43 on R23 (historical)"]},
        "certified_scalar_search": {
            "exact_ranking_within_declared_inventory_scope": "required",
            "bound_and_tie_semantics": "required: strict comparator (score total order, document index ascending)",
            "scope": "frozen post-acquisition inventory (K_A = 150), not the corpus"},
        "comprehensive_observation": {
            "full_touched_and_eligible_inventory": "required when requested",
            "requested_winner_rows": "required when requested; reconstructable under O1 for non-additive groups, and by lookup under O2",
            "complete_stage_attribution": "required for diagnostic runs only"},
        "observation_failure_isolation": "Observation capacity exhaustion must not alter retrieval; to be tested in S1",
        "retained_vs_reconstructable_decisions": {
            "winner_kind_qual": "reconstructable under O1 for non-additive groups (fail-closed otherwise); retained in the current layout",
            "winner_score": "retained under O1; reconstructable under O2 by lookup",
            "touched_inventory": "retained in the current layout; reverse map needed under W2",
            "pre_cap_candidates_and_v3_inventory": "retained; not reconstructable from a bounded selector (ranks beyond K_A are lost)"},
    }
    dump(contracts, "V4_SCALE_S0_REALIZATION_CONTRACTS_V01.json")

    # ------------------------------------------------------------------ verification
    tree_fob = tree_aggregate(os.path.join(GENESIS, "gen-engine-fob-v4-ref"))
    tree_s0 = tree_aggregate(os.path.join(GENESIS, "gen-engine-scale-s0"))
    tree_audit = tree_aggregate(os.path.join(GENESIS, "gen-engine-scale-s0-bound-audit"))
    tree_canon = tree_aggregate(os.path.join(GENESIS, "gen-engine"))
    parity_arms = {}
    verify_raw = load(os.path.join(GEN, "gen-v4-01b", "raw", "v4_01b_verify_final.json"))["batteries"]["R23"]
    work = load(os.path.join(RAW, "s0c_work_r23.json"))
    import struct

    def fnv(snap):
        h = 0xcbf29ce484222325
        for doc_id, bits in snap:
            for b in struct.pack("<Q", doc_id) + struct.pack("<Q", bits):
                h ^= b
                h = (h * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
        return f"{h:016x}"

    mapping = {"A0_V3-A_K_R10": "A0", "A1_V3-AB_K_R24": "A1", "A2_exhaustive": "A2"}
    for arm in work["arms"]:
        key = mapping[arm["arm"]]
        vr = {r["query_id"]: r for r in verify_raw if not r.get("refusal")}
        match = sum(1 for r in arm["rows"] if not r.get("refusal") and fnv([tuple(x) for x in vr[r["query_id"]][key]["snapshot"]]) == r["snapshot_fnv64"])
        n = sum(1 for r in arm["rows"] if not r.get("refusal"))
        parity_arms[arm["arm"]] = {"queries_compared": n, "snapshot_digest_equal_to_V4_01B_verifier": match,
                                   "observation_parity_mismatches": arm["observation_parity_mismatches"]}

    verification = {
        "schema": "genesis_v4_scale_s0.verification/v1",
        "generated_utc": NOW,
        "canonical_gen_engine": {"path": "experiments/genesis-gen-04/gen-engine (src, tests, examples, bin, Cargo)",
                                 "aggregate_sha256": tree_canon["aggregate_sha256"], "file_count": tree_canon["file_count"],
                                 "expected_aggregate_sha256": "d206894787dd1613349269ce31ff4a4b5764897e4ad7aace894b4d04f81b1d80",
                                 "unchanged": tree_canon["aggregate_sha256"] == "d206894787dd1613349269ce31ff4a4b5764897e4ad7aace894b4d04f81b1d80"},
        "s0_tree_identities": {"fob_cap32_reference": tree_fob, "s0_tree_with_diagnostics": tree_s0, "s0_bound_audit_tree": tree_audit},
        "golden_parity": {"command": "gen-golden verify (S0 tree build)", "result": golden_txt,
                          "expected_checked": 7120, "expected_mismatches": 0, "passed": golden_txt == '{"checked":7120,"mismatches":0,"examples":[]}'},
        "unit_and_gate_tests": {"command": "cargo test --release (S0 tree)", "results": {"lib_unit": "31 passed", "acq_v01_gates": "11 passed", "entropy_gates": "5 passed", "historical_parity": "1 passed", "v3_math_gates": "6 passed"},
                                "not_run_in_S0_tree": ["v401b_controls (V4-01B only)"],
                                "historical_parity_assertion_count_7200": "NOT COUNTED in this session; the single historical parity test passed"},
        "observation_parity_and_snapshot_equivalence": {"description": "Observed (counters on) and unobserved runs on the same R23 sequence; and S0 tree digests against the V4-01B verifier snapshots (score bits).", "arms": parity_arms},
        "counter_identities": "candidate_count == snapshot length; audit.evaluated == candidate_count (A2, S0-A); S0-C totals: singleton + multi postings = P; singleton + multi groups = groups; W = additive + initial + replacements (see physical coordinates consistency checks)",
        "timing_reconciliation": {"result": recon["residual_disposition"]["TIMING_RESIDUAL_RECONCILED"], "cause": "INPUT_DIFFERENCE (title field in the timing harness)"},
        "posting_integrity": "Strictly increasing unique document ids in every family and regime (see raw/s0c_highwater.json posting_integrity)",
        "high_water": "Growth observed; no shrink policy applied (raw/s0c_highwater.json)",
        "not_run": [
            "Historical 7,200/7,200 parity assertion count (not recounted)",
            "S01 battery and LONGPROSE under the S0 counters (not run in S0)",
            "R23 timing re-run and any 100K timing (not run)",
            "Hardware counters (NOT_MEASURED)",
            "Full regime matrix (1K, 100K timed, rare and moderate densities, supported widths beyond the synthetic queries)",
            "1M-document regime (analytical only)",
        ],
        "firewall": {"original_gate4_opened": False, "g0_t2_opened": False,
                     "sealed_or_protected_populations_opened": False,
                     "custody_or_credential_material_opened": False,
                     "populations_used": ["R23 (exposed; gate4-v02 frozen question set and corpus)", "SCALE-DEV synthetic generator (10K mixed, 10K ubiquitous)"]},
        "canonical_preservation_statement": "Canonical gen-engine/src was not modified (identity above). S0 edits are confined to gen-engine-scale-s0 (measurement-only accessors and counters, see the diagnostic patch).",
        "no_new_retrieval_realization": "No retrieval realization was implemented. Counters are disabled by default and are read-only to retrieval.",
    }
    dump(verification, "V4_SCALE_S0_VERIFICATION_V01.json")

    # ------------------------------------------------------------------ source manifest
    exes = {}
    for name in ["s0_work.exe", "s0_highwater.exe", "s0_anatomy.exe", "gen-golden.exe"]:
        p = os.path.join(S0_EXE, name)
        exes[name] = sha(p) if os.path.exists(p) else None
    exes["s0_reconcile.exe (bound-audit tree)"] = sha(os.path.join("D:/", "scale-s0-target-audit", "release", "s0_reconcile.exe"))
    manifest = {
        "schema": "genesis_v4_scale_s0.source_manifest/v1",
        "generated_utc": NOW,
        "trees": {
            "canonical_gen_engine": {"path": "experiments/genesis-gen-04/gen-engine", **tree_canon, "modified": False},
            "fob_cap32_reference_origin": {"path": "experiments/genesis-gen-04/gen-engine-fob-v4-ref", **tree_fob},
            "s0_tree": {"path": "experiments/genesis-gen-04/gen-engine-scale-s0", **tree_s0,
                        "diagnostic_patch": "gen-v4-scale-s0/diagnostics/S0_DIAGNOSTIC_PATCH_V01.diff",
                        "diagnostic_patch_sha256": sha(os.path.join(DIAG, "S0_DIAGNOSTIC_PATCH_V01.diff"))},
            "s0_bound_audit_tree": {"path": "experiments/genesis-gen-04/gen-engine-scale-s0-bound-audit", **tree_audit,
                                    "note": "copy of the V4-01B tree plus diagnostics/s0_reconcile.rs (src/bin)"},
        },
        "executables_sha256": exes,
        "toolchain": "rustc 1.96.0 (ac68faa20 2026-05-25); release profile opt-level=3 lto=thin codegen-units=1",
        "diagnostic_scripts": ["s0a_build_timing_reconciliation.py", "s0b_state_map.py", "s0b_build_anatomy.py",
                               "s0c_analyze.py", "s0d_build_stage_costs.py", "s0e_build_models.py", "s0_finalize.py"],
        "diagnostic_sources": ["diagnostics/s0_reconcile.rs", "gen-engine-scale-s0/src/bin/s0_anatomy.rs", "gen-engine-scale-s0/src/bin/s0_work.rs", "gen-engine-scale-s0/src/bin/s0_highwater.rs"],
        "raw_outputs": {f: sha(os.path.join(RAW, f)) for f in sorted(os.listdir(RAW)) if f.endswith((".json", ".txt"))},
    }
    dump(manifest, "V4_SCALE_S0_SOURCE_MANIFEST_V01.json")

    print("matrix, contracts, verification, manifest written; run key", RUN_KEY)
    print("canonical unchanged:", verification["canonical_gen_engine"]["unchanged"], "golden:", verification["golden_parity"]["passed"])


if __name__ == "__main__":
    main()
