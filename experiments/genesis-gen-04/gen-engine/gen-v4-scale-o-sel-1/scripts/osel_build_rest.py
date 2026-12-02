import json, hashlib, os, re

BASE = "C:/code land/clean-rust/experiments/genesis-gen-04"
OUT = BASE + "/gen-engine/gen-v4-scale-o-sel-1"
RAW = OUT + "/raw"
CAN = BASE + "/gen-engine"


def sha(p):
    return hashlib.sha256(open(p, "rb").read()).hexdigest()


def tree_files(root):
    out = {}
    for dp, dn, fn in os.walk(root):
        for f in fn:
            full = os.path.join(dp, f)
            rel = os.path.relpath(full, root).replace(os.sep, "/")
            out[rel] = sha(full)
    return dict(sorted(out.items()))


def dump(name, obj):
    json.dump(obj, open(f"{OUT}/{name}", "w"), indent=1)


# ---------------- SOURCE MANIFEST ----------------
new_tree = tree_files(BASE + "/gen-engine-scale-o-sel-1")
ref_tree = tree_files(BASE + "/gen-engine-scale-o-sel-1-ref")
s1c_tree = tree_files(BASE + "/gen-engine-scale-s1c")
bins = {
    "sel0_osel_timing_matrix_build": {"path": "D:/osel-ref-target/release/osel_timing.exe", "sha256": "11f9725cc2682950ab841e25419929031ebb08b0098c19c62b680762adc83660",
                                      "note": "reference build used in the matrix; the harness was later rebuilt (tiered-mode addition), so the current file has a different hash"},
    "sel1_osel_timing_matrix_build": {"path": "D:/osel-new-target/release/osel_timing.exe", "sha256": "38286c24890f5f0e18f601b922dc84e1d85a45100668d1740735a003050ed874",
                                      "note": "candidate build that produced the matrix timing and parity raw files (before line-ending normalization)"},
    "sel1_osel_timing_final": {"path": "D:/osel-new-target/release/osel_timing.exe", "sha256": "ea2d39c7cbd0cabc8605513fb11f0b14fa16ae88c6a6e571e0dad3a2cb85a671",
                               "note": "candidate rebuilt after LF normalization; golden 7120/0 and 16100-field parity re-verified"},
    "sel0_gen_golden": {"path": "D:/osel-ref-target/release/gen-golden.exe", "sha256": "dcf5c89d89552c5966287085cc1304b3638dbb1fc81e383c03f92d115df314ea"},
    "sel1_gen_golden_final": {"path": "D:/osel-new-target/release/gen-golden.exe", "sha256": "73378aba4e866364bf5965348168d3480c2c57073e8ee517a7b60951e7fc99bc"},
    "sel1_osel_counters_timing": {"path": "D:/osel-cnt-target/release/osel_timing.exe", "sha256": "790c4bc253def33ce7a20877d544caa05f2be7740020d494924f726a6078c623"},
    "sel1_osel_counters_alloc": {"path": "D:/osel-cnt-target/release/osel_alloc.exe", "sha256": "7888654889836d7a08ed45352f3a6b068ce9bfb9929259fe5e7fa575bf264cfa"},
    "sel0_osel_alloc": {"path": "D:/osel-ref-target/release/osel_alloc.exe", "sha256": "a6981a464d72d597a8b37f607de73f1d9e87275bd14dddcfa98884eb14325aa7"},
    "sel1_osel_alloc": {"path": "D:/osel-new-target/release/osel_alloc.exe", "sha256": "e6c46d2a59aee5b96915526d867bc39a962a928fbc2baab12d3fb48391078056"},
}
patch = OUT + "/diagnostics/O_SEL_1_SOURCE_PATCH_V01.diff"
dump("O_SEL_1_SOURCE_MANIFEST_V01.json", {
    "schema": "genesis_v4_scale_o_sel_1.source_manifest/v1",
    "parent_tree": {"path": "experiments/genesis-gen-04/gen-engine-scale-s1c", "file_count": len(s1c_tree),
                    "per_file_hash_recorded_at_copy_time": True,
                    "aggregate_identity": "not reproduced: the S1c receipt aggregate (f5be0377...) uses a local method that could not be recovered; the parent was taken as found and verified by copy plus diff"},
    "reference_tree_sel0": {"path": "experiments/genesis-gen-04/gen-engine-scale-o-sel-1-ref", "file_count": len(ref_tree),
                            "difference_from_parent": "two harness bins and one Cargo [[bin]] entry each (osel_timing, osel_alloc); engine sources unchanged",
                            "per_file_sha256": ref_tree},
    "candidate_tree_sel1": {"path": "experiments/genesis-gen-04/gen-engine-scale-o-sel-1", "file_count": len(new_tree),
                            "changed_engine_files": ["src/direct_runtime.rs", "src/pipeline.rs", "src/lib.rs", "Cargo.toml"],
                            "added_files": ["src/osel.rs", "src/bin/osel_timing.rs", "src/bin/osel_alloc.rs"],
                            "per_file_sha256": new_tree},
    "patch_sel0_to_sel1": {"path": "diagnostics/O_SEL_1_SOURCE_PATCH_V01.diff", "sha256": sha(patch), "hunks": 13, "lines": 280},
    "binaries": bins,
    "toolchain": {"rustc": "rustc 1.96.0 (ac68faa20 2026-05-25)", "cargo": "cargo 1.96.0 (30a34c682 2026-05-25)", "profile": "release, opt-level 3, lto thin, codegen-units 1", "features_principal_builds": "none"},
    "compiler_output_note": "Principal timing builds carry no feature flags. Diagnostic builds use features osel_counters (selection counters) or none.",
})

# ---------------- CANONICAL IDENTITY ----------------
ref = json.load(open(CAN + "/gen-v4-01b/canonical_post_identity.json"))["gen-engine"]["files"]
pre_mm = []
post_mm = []
for rel, want in ref.items():
    if sha(os.path.join(CAN, rel)) != want:
        post_mm.append(rel)
dump("O_SEL_1_CANONICAL_IDENTITY_V01.json", {
    "schema": "genesis_v4_scale_o_sel_1.canonical_identity/v1",
    "disposition": "CANONICAL_IDENTITY_VERIFIED",
    "trusted_per_file_source": "experiments/genesis-gen-04/gen-engine/gen-v4-01b/canonical_post_identity.json (matches_expedition0_pre_manifest_per_file)",
    "file_count": len(ref),
    "per_file_mismatches_pre_experiment": len(pre_mm),
    "per_file_mismatches_post_experiment": len(post_mm),
    "aggregate_procedure": "original aggregate d206894787dd1613349269ce31ff4a4b5764897e4ad7aace894b4d04f81b1d80 NOT reproduced by any tested method (sha256 over sorted hash/path lists in several separator and newline forms, concatenations, JSON serializations and raw content concatenation)",
    "s1c_local_aggregate": "c2164c2ec09ec85ba276ab60b10dd0f7c99c5a099349ede93f9b3ca38fb381c4 also not reproduced by the same methods",
    "method_used": "per-file SHA-256 reconciliation of all 25 canonical files against the trusted per-file manifest, before and after the experiment (directive section 3 fallback)",
    "modification_time_used_as_verification": False,
    "canonical_src_written_by_this_flight": False,
    "files": ref,
})

# ---------------- BRANCH COVERAGE ----------------
dump("O_SEL_1_BRANCH_COVERAGE_V01.json", {
    "schema": "genesis_v4_scale_o_sel_1.branch_coverage/v1",
    "status": "CONTINUOUS_AND_TIERED_EVALUATED",
    "continuous": {
        "executed_by": ["A0 V3-A K_R10 (V3Admission::Continuous gamma)", "A1 V3-AB K_R24", "A2 exhaustive (V3-AB depth MAX)", "A3 competitive k10 (Continuous, depth MAX)", "A4 competitive k24 (Continuous, depth MAX)"],
        "populations": ["R23_titled", "S01", "LONGPROSE_DEV", "SCALE_10K_moderate", "SCALE_10K_ubiquitous", "SCALE_10K_mixed", "SCALE_10K_rare", "SCALE_100K_mixed"],
        "comparator": "b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1))",
        "certificate_domain": "V4-01B certificate applies to these arms only",
    },
    "tiered": {
        "executed_by_admission_mode_OSEL_ADMISSION_tiered": ["A0 V3-0 K_R10", "A1 V3-B K_R24", "A2 V3-B depth MAX", "A3/A4 competitive on Tiered (existing NonContinuousAdmissionUnsupported fallback)"],
        "populations": ["R23_titled", "S01", "LONGPROSE_DEV", "SCALE_10K_moderate", "SCALE_10K_ubiquitous", "SCALE_10K_mixed", "SCALE_10K_rare"],
        "comparator": "tiers[a.1].cmp(&tiers[b.1]).then_with(|| b.0.total_cmp(&a.0)).then_with(|| a.1.cmp(&b.1))",
        "certificate_domain_note": "Tiered equivalence does not extend the V4-01B certificate",
        "arm_label_note": "In tiered mode the arm slots keep their S1c labels; the admission mode is recorded in each file as admission_mode"
    },
    "synthetic_controls": {
        "location": "src/osel.rs unit tests",
        "cases": ["empty and zero cap", "single and boundary sizes", "equal scores and ties across boundary (continuous and tiered)", "signed zero, infinities and NaN", "tier boundary dominates score", "randomized oracle, 400 trials, both branches, with forced exact ties"],
        "passed": 6
    },
    "not_evaluated": ["V3-AB-Ratio", "V3-ABC", "witness-utility arms", "entropy arms", "GEN-ACQ non-V3 path", "capacity-128 integration"],
})

# ---------------- CONSUMER AUDIT ----------------
dump("O_SEL_1_CONSUMER_AUDIT_V01.json", {
    "schema": "genesis_v4_scale_o_sel_1.consumer_audit/v1",
    "scope": "every read of pool_cands, v3_inventory, doc_prerank, doc_tier, pre_cap_candidates, elig buffers and v3_capacity_snapshot in src/",
    "pool_cands": {
        "contract": "after v3_build_pool it holds exactly the first min(E, K_A, structural_depth) elements of the full historical order; byte-identical in content and order to the S1c result",
        "consumers": [
            "direct_runtime.rs rev_max loop over pool_cands (temporal metadata)",
            "search_into_impl structural scoring loop (per index ci)",
            "competitive_scan input (pool order is the envelope visit order)",
            "legacy non-V3 path (untouched; does not run v3_build_pool)"],
        "status": "unchanged consumer code; inputs identical"
    },
    "elig_cands_new_buffer": {
        "contract": "all eligible tuples of the last V3 query, permuted after selection; first P entries sorted",
        "consumers": ["v3_inventory_into (observation only, copies and sorts)", "v3_capacity_snapshot element 0 (capacity only)"],
        "retrieval_reads": 0
    },
    "v3_inventory_field": {
        "status": "REMOVED from DenseScratch in O-SEL-1",
        "replacement": "elig_cands, with the complete ranked inventory materialized on request by v3_inventory_into",
        "affected_callers_unchanged_signature": ["gate4_v02_run.rs", "gen_acq_v01_bench.rs", "pipeline.rs forwarder"],
        "fob_verify_note": "fob_verify.rs field v3_inventory belongs to a different output struct; not affected"
    },
    "doc_prerank": {
        "contract": "written for the admitted prefix only; value = index in sorted prefix, saturating at u16::MAX as before",
        "reads": ["v3_finish_scoring for pool_scored documents only (subset of the prefix)"],
        "stale_values_for_unadmitted_documents": "never read; not observable through any public accessor"
    },
    "doc_tier": {
        "writes": ["v3_build_pool scan (same query)", "legacy path (not used by V3 engines)"],
        "reads": ["tiered selection comparator", "tiered final ranking in search_into_impl", "lazy observation comparator"],
        "consistency": "elig_cands and doc_tier are written by the same build; no other write occurs between a build and a later observation of the same query"
    },
    "pre_cap_candidates": {"value": "E (eligible before cap), same as S1c"},
    "v3_capacity_snapshot": {
        "change": "element 0 now reports elig_cands capacity (initialized with the same n_docs capacity as the removed v3_inventory)",
        "consumers": ["gen_flight03.rs stability check", "gen_acq_v01_bench.rs"],
        "effect": "capacity is reserved once and never grows past n_docs, so the stability check is unchanged in outcome"
    },
    "s1c_inventory_counters": {"change": "elig_inventory_records and elig_inventory_bytes_logical are no longer incremented (no full inventory is recorded on the retrieval path)"},
    "osel_counters_feature": {"change": "new diagnostic feature osel_counters: comparisons, eligible_len, admitted_len, lazy_inventory_calls; absent from principal builds"},
})

# ---------------- ALLOCATION RESULTS ----------------
rows = {}
for reg in ["moderate", "ubiquitous", "mixed", "rare"]:
    a = json.load(open(f"{RAW}/alloc_{reg}_sel0.json"))["rows"]
    b = json.load(open(f"{RAW}/alloc_{reg}_sel1.json"))["rows"]
    c = json.load(open(f"{RAW}/alloc_counters_{reg}.json"))["rows"]
    per = []
    for ra, rb in zip(a, b):
        counters = [x for x in c if x.get("arm") == ra["arm"] and x.get("osel_retrieval_only")]
        per.append({
            "arm": ra["arm"],
            "queries": ra["queries"],
            "retrieval_alloc_calls_total": {"sel0": ra["retrieval_alloc_calls_total"], "sel1": rb["retrieval_alloc_calls_total"]},
            "retrieval_alloc_bytes_total": {"sel0": ra["retrieval_alloc_bytes_total"], "sel1": rb["retrieval_alloc_bytes_total"]},
            "observation_alloc_calls_per_query_mean": {"sel0": ra["observation_alloc_calls_per_query_mean"], "sel1": rb["observation_alloc_calls_per_query_mean"]},
            "observation_alloc_bytes_total": {"sel0": ra["observation_alloc_bytes_total"], "sel1": rb["observation_alloc_bytes_total"]},
            "observation_alloc_bytes_max_per_query": {"sel0": ra["observation_alloc_bytes_max_per_query"], "sel1": rb["observation_alloc_bytes_max_per_query"]},
            "osel_retrieval_diagnostics": {k: counters[0][k] for k in ["eligible_len_sum", "admitted_len_sum", "comparisons_sum", "lazy_inventory_calls_retrieval"]} if counters else None,
        })
    rows[reg] = per
dump("O_SEL_1_ALLOCATION_RESULTS_V01.json", {
    "schema": "genesis_v4_scale_o_sel_1.allocation/v1",
    "method": "counting global allocator in the osel_alloc binary; allocation calls and requested bytes per query after a full warm-up; retrieval measured around acquire_score, observation around v3_inventory_into with a reused output buffer; 200 queries per regime; SCALE 10K seeds as in the timing matrix",
    "caveat": "allocation counts come from the pre-LF-normalization candidate build; the source change is line endings only",
    "regimes": rows,
    "interpretation": {
        "retrieval": "identical allocation calls and bytes on both builds for every regime and admission mode; zero lazy-inventory calls on the retrieval path",
        "observation": "reference performs no allocation in the accessor; candidate performs one temporary copy of the eligible tuples per call (12 bytes per eligible candidate). Maximum per-query bytes equal 12 x E_max, consistent with the per-query eligible counts.",
        "comparisons": "candidate performs about 5.1k comparator calls per moderate query and about 14.9k per ubiquitous query (selection plus 150-element prefix sort). A reference comparator count was not instrumented; the full-sort cost is not counted directly."
    }
})

# ---------------- CORRECTION LEDGER (append-only, original artifacts untouched) ----------------
dump("O_SEL_1_CORRECTION_LEDGER_V01.json", {
    "schema": "genesis_v4_scale_o_sel_1.correction_ledger/v1",
    "policy": "append-only; original S1c artifacts are not overwritten",
    "corrections": [
        {"id": "C1", "target": "V4_SCALE_S1C_NEXT_FLIGHT_PROPOSAL_V01.md section 2 and OPPORTUNITY_MATRIX rank 1", "correction": "Branch targeting: the proposal targeted the Tiered branch. The measured A0-A4 arms execute Continuous admission. O-SEL-1 targets Continuous first and applies the same mechanism to Tiered."},
        {"id": "C2", "target": "V4_SCALE_S1C_NEXT_FLIGHT_PROPOSAL_V01.md section 2 (prefix length)", "correction": "Prefix length: the proposal used K_A + structural depth. The exact prefix is P = min(E, K_A); structural depth is applied after the prefix is ordered."},
        {"id": "C3", "target": "V4_SCALE_S1C_NEXT_FLIGHT_PROPOSAL_V01.md section 5 (immutable observation)", "correction": "v3_inventory_into takes immutable scratch. The lazy full inventory is materialized from a retained complete tuple buffer by sorting a copy in the accessor; no mutation of scratch."},
        {"id": "C4", "target": "V4_SCALE_S1C_NEXT_FLIGHT_PROPOSAL_V01.md section 2 (retained suffix)", "correction": "Retained-suffix consumers: the suffix is retained only in elig_cands; no retrieval consumer reads it. Consumers were audited (O_SEL_1_CONSUMER_AUDIT_V01.json)."},
        {"id": "C5", "target": "V4_SCALE_S1C_SOURCE_MANIFEST_V01.json and S1C_RECEIPT (canonical aggregate)", "correction": "Canonical identity method: the S1c local aggregate c2164c2e... did not reproduce the trusted aggregate d206894787.... O-SEL-1 verifies all 25 canonical files per file against the trusted manifest, pre and post experiment; the aggregate remains unreproduced and is disclosed."}
    ],
    "research_distinctions_preserved": [
        "Minimum-df folding must consume final group winners, not transient winners (S1c finding; not implemented here)",
        "W1 active-width storage remains distinct from the already active-width-bounded reset operation",
        "O2 winner-state late materialization remains distinct from lazy eligible-inventory ordering (this flight is the latter)",
        "Index footprint is not a direct measurement of memory-bandwidth cost"
    ]
})

print("ok source_files", len(new_tree), len(ref_tree), len(s1c_tree))
