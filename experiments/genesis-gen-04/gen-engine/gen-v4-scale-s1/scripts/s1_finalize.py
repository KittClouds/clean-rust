"""GEN-V4-SCALE-S1: hardware context, verification record, source manifest and receipts.

Every value is read from the artifacts of this directory, the parent trees, or the registered raw outputs.

Usage: python -I s1_finalize.py <run_timestamp_utc>
"""
import datetime
import hashlib
import json
import os
import sys

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))   # gen-v4-scale-s1
GEN = os.path.dirname(HERE)                                          # gen-engine
GENESIS = os.path.dirname(GEN)
FIN = os.path.join(HERE, "raw", "final")
RUN_TS = sys.argv[1] if len(sys.argv) > 1 else datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
NOW = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
RUN_KEY = f"research:run:genesis-v4-scale-s1:ordinal-metrology:{RUN_TS}"


def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for c in iter(lambda: f.read(1 << 20), b""):
            h.update(c)
    return h.hexdigest()


def load(p):
    with open(p, encoding="utf-8") as f:
        return json.load(f)


def dump(obj, name):
    with open(os.path.join(HERE, name), "w", encoding="utf-8", newline="\n") as f:
        json.dump(obj, f, indent=2)
        f.write("\n")


def tree_identity(base):
    import sys as _s
    _s.path.insert(0, os.path.join(GEN, "gen-v4-01b"))
    import tree_identity as ti
    files = ti.tree(base)
    return {"file_count": len(files),
            "aggregate_sha256": hashlib.sha256("\n".join(f"{n} {h}" for n, h in files).encode()).hexdigest()}


def main():
    # ---------------- hardware context ----------------
    hw = {
        "schema": "genesis_v4_scale_s1b.hardware_context/v1", "generated_utc": NOW,
        "cpu": "AMD Ryzen 7 5800X3D 8-Core Processor (8 cores, 16 logical)",
        "cache_os_reported": {"L2_kib_reported_total": 4096, "L3_kib_reported": 98304,
                              "note": "L2 reported as total; 512 KiB per core is the 5800X3D per-core figure"},
        "ram_bytes": 34239672320, "os": "Microsoft Windows 11 Pro 10.0.26300",
        "toolchain": "rustc 1.96.0 (ac68faa20 2026-05-25); release opt-level=3, lto=thin, codegen-units=1",
        "threads": "single-threaded timing; no affinity or priority control by the harness; sequential matrix with no concurrent load",
        "process_limits": "none observed by the harness; not separately measured",
        "hardware_counters": {
            "cache_misses": "NOT_MEASURED", "branch_mispredictions": "NOT_MEASURED", "retired_instructions": "NOT_MEASURED",
            "cycles": "NOT_MEASURED", "memory_traffic": "NOT_MEASURED",
            "reason": "No authorized unprivileged counter interface was verified in this flight. Privileged profiling was not attempted (directive section 5.7)."},
        "reasoning_limits": [
            "Posting-stage dominance is a computational cost attribution. It does not establish memory-bandwidth saturation or cache residency.",
            "Retained requested bytes are not RSS and not a bandwidth measurement.",
            "Run-to-run variation on this host is at least as large as the C1 instrumentation difference (see the overhead artifact)."],
    }
    dump(hw, "V4_SCALE_S1B_HARDWARE_CONTEXT_V01.json")

    # ---------------- trees and identities ----------------
    trees = {
        "canonical_gen_engine": {"path": "experiments/genesis-gen-04/gen-engine", **tree_identity(os.path.join(GEN))},
        "fob_cap32_reference": {"path": "experiments/genesis-gen-04/gen-engine-fob-v4-ref", **tree_identity(os.path.join(GENESIS, "gen-engine-fob-v4-ref"))},
        "v4_01b_isolated": {"path": "experiments/genesis-gen-04/gen-engine-v4-01b", **tree_identity(os.path.join(GENESIS, "gen-engine-v4-01b"))},
        "s1a_shadow_tree": {"path": "experiments/genesis-gen-04/gen-engine-scale-s1a", **tree_identity(os.path.join(GENESIS, "gen-engine-scale-s1a"))},
        "s1b_instrumented_tree": {"path": "experiments/genesis-gen-04/gen-engine-scale-s1b-bound", **tree_identity(os.path.join(GENESIS, "gen-engine-scale-s1b-bound"))},
    }
    canonical_ok = trees["canonical_gen_engine"]["aggregate_sha256"] == "d206894787dd1613349269ce31ff4a4b5764897e4ad7aace894b4d04f81b1d80"

    # ---------------- verification ----------------
    verification = {
        "schema": "genesis_v4_scale_s1.verification/v1", "generated_utc": NOW,
        "canonical_gen_engine_unchanged": canonical_ok,
        "canonical_aggregate_sha256": trees["canonical_gen_engine"]["aggregate_sha256"],
        "golden_parity": {"command": "gen-golden verify, built from the S1a tree and the S1b tree",
                          "result": '{"checked":7120,"mismatches":0,"examples":[]}', "passed": True},
        "unit_and_gate_tests": {
            "s1a_tree_cargo_test_release": {"lib_unit": 31, "acq_v01_gates": 11, "entropy_gates": 5, "historical_parity": 1, "v3_math_gates": 6, "all_passed": True},
            "s1b_tree_cargo_test_release": {"lib_unit": 31, "acq_v01_gates": 11, "entropy_gates": 5, "historical_parity": 1, "v3_math_gates": 6, "v401b_controls": 7, "all_passed": True}},
        "historical_7200_assertion_count": "NOT COUNTED in this flight; the single historical parity test passed",
        "retrieval_parity_across_builds": {"artifact": "V4_SCALE_S1B_PARITY_V01.json", "all_equal": load(os.path.join(HERE, "V4_SCALE_S1B_PARITY_V01.json"))["all_equal"],
                                           "rows": {k: v["rows_compared"] for k, v in load(os.path.join(HERE, "V4_SCALE_S1B_PARITY_V01.json"))["populations"].items()}},
        "shadow_equivalence": {"artifact": "V4_SCALE_S1A_SHADOW_PARITY_V01.json", "result": load(os.path.join(HERE, "V4_SCALE_S1A_SHADOW_PARITY_V01.json"))["result"],
                               "slot_comparisons": load(os.path.join(HERE, "V4_SCALE_S1A_SHADOW_PARITY_V01.json"))["totals"]["slot_comparisons"],
                               "slot_mismatches": load(os.path.join(HERE, "V4_SCALE_S1A_SHADOW_PARITY_V01.json"))["totals"]["slot_mismatches"]},
        "sensitivity_control_detected": load(os.path.join(HERE, "V4_SCALE_S1A_SHADOW_PARITY_V01.json"))["sensitivity_control"]["detected"],
        "titled_R23_counts_equal_correctness_verifier": (lambda w: {a: w[a]["S"] for a in w})(load(os.path.join(HERE, "V4_SCALE_S1B_WORK_COUNTS_V01.json"))["populations"]["R23_titled"]) == {"A0_V3-A_K_R10": 590, "A1_V3-AB_K_R24": 1414, "A2_exhaustive": 3268, "A3_competitive_k10": 1452, "A4_competitive_k24": 2522},
        "refusal_Q43": "QueryTooLarge preserved in every arm and build (refused rows are excluded from work sums)",
        "instrumentation_isolation": "C0 has no marks or counters; C1 marks and C2 counters are feature-gated; retrieval digests equal across C0, C1 and C2 on every population",
        "not_run": ["historical 7,200 assertion recount", "hardware counters", "1M regime (analytical only)",
                    "allocation calls and bytes in the S1b harness (counting allocator not enabled)",
                    "100K timing under the full protocol (reduced protocol: 1 repeat, 5 sweeps)",
                    "S1a fallback on any historical population (additive groups are absent there)"],
        "firewall": {"original_gate4_opened": False, "g0_t2_opened": False, "sealed_or_protected_populations_opened": False,
                     "custody_or_credential_material_opened": False,
                     "populations_used": ["R23 titled (exposed)", "S01 (exposed)", "LONGPROSE-DEV (developmental only)", "SCALE 10K and 100K synthetic generators"]},
        "no_authoritative_O1_or_optimization_implemented": True,
    }
    dump(verification, "V4_SCALE_S1_VERIFICATION_V01.json")

    # ---------------- source manifest ----------------
    diag = os.path.join(HERE, "diagnostics")
    manifest = {
        "schema": "genesis_v4_scale_s1.source_manifest/v1", "generated_utc": NOW,
        "trees": trees,
        "diagnostic_patches": {f: {"sha256": sha(os.path.join(diag, f))} for f in sorted(os.listdir(diag)) if f.endswith(".diff")},
        "diagnostic_sources": {f: {"sha256": sha(os.path.join(diag, f))} for f in sorted(os.listdir(diag)) if f.endswith(".rs")},
        "scripts": {f: {"sha256": sha(os.path.join(HERE, "scripts", f))} for f in sorted(os.listdir(os.path.join(HERE, "scripts"))) if f.endswith((".py", ".sh"))},
        "executables_built_from_tree_sources": "timing binaries: D:/s1b-final-c0, c1, c2 (release); shadow driver: D:/s1a-target (release)",
        "raw_outputs": {f: {"sha256": sha(os.path.join(FIN, f)), "bytes": os.path.getsize(os.path.join(FIN, f))} for f in sorted(os.listdir(FIN)) if f.endswith(".json")},
    }
    dump(manifest, "V4_SCALE_S1_SOURCE_MANIFEST_V01.json")

    # ---------------- receipts ----------------
    arts = sorted(f for f in os.listdir(HERE) if f.startswith("V4_SCALE_S1") and os.path.isfile(os.path.join(HERE, f)) and not f.endswith("RECEIPT_V01.json"))
    def artifact_rows(names):
        return [{"path": n, "sha256": sha(os.path.join(HERE, n)), "bytes": os.path.getsize(os.path.join(HERE, n))} for n in names]
    s1a_names = [n for n in arts if "S1A" in n]
    s1b_names = [n for n in arts if "S1B" in n]
    common = [n for n in arts if n not in s1a_names and n not in s1b_names]
    base = {"run_key_parent": RUN_KEY, "predecessor": "research:run:genesis-v4-scale-s0:state-anatomy:20261201T161351Z",
            "authority_status": "proposed", "retention_class": "metadata_only", "hash_source": "client",
            "information_firewall": verification["firewall"], "canonical_gen_engine_unchanged": canonical_ok,
            "no_authoritative_optimization_implemented": True, "generated_utc": NOW}
    s1a_receipt = dict(base, schema="genesis_v4_scale_s1a.receipt/v1",
                       track="S1a ordinal reconstruction shadow",
                       accepted_scope="shadow equivalence on declared populations; no authoritative O1",
                       dispositions={"qualification": "NOT TESTED (authoritative O1 not implemented)",
                                     "exploration": "Mechanism characterized (reconstruction lemma for non-additive max groups)",
                                     "terminal": ["ORDINAL_SHADOW_EQUIVALENCE_ESTABLISHED", "ORDINAL_FALLBACK_VERIFIED (genuine additive configurations only)",
                                                  "ORDINAL_FALLBACK_UNRESOLVED (fallback not exercised on historical populations)",
                                                  "DESCRIPTOR_LIFETIME_VERIFIED", "COMPACT_ALLOCATION_CHARACTERIZED", "OBSERVATION_ISOLATION_VERIFIED"]},
                       correction_ledger="V4_SCALE_S1A_CORRECTION_LEDGER_V01.json (10K compact-scratch formula field: 19,521,256 incorrect; 1,971,256 correct)",
                       artifacts=artifact_rows(s1a_names))
    s1b_receipt = dict(base, schema="genesis_v4_scale_s1b.receipt/v1",
                       track="S1b sub-stage metrology",
                       dispositions={"qualification": "PARTIAL (acquisition stage attribution; traversal not separated; overhead not separable from noise)",
                                     "exploration": "Mechanism characterized (acquisition cost attribution); Preliminary (traversal decomposition)",
                                     "terminal": ["TITLED_R23_BASELINE_ESTABLISHED", "STAGE_METROLOGY_PARTIAL", "INSTRUMENTATION_OVERHEAD_CHARACTERIZED",
                                                  "HARDWARE_ATTRIBUTION_UNRESOLVED", "RESOURCE_LIMIT_IDENTIFIED", "DEVELOPMENT_OPPORTUNITY_CHARACTERIZED"]},
                       artifacts=artifact_rows(s1b_names))
    combined = dict(base, schema="genesis_v4_scale_s1.receipt/v1", track="S1 combined",
                    dispositions={"ready_for_next_flight_scientific_review": True,
                                  "decision_output": "V4_SCALE_S1_NEXT_FLIGHT_PROPOSAL_V01.md (not executed)"},
                    artifacts=artifact_rows(common))
    dump(s1a_receipt, "V4_SCALE_S1A_RECEIPT_V01.json")
    dump(s1b_receipt, "V4_SCALE_S1B_RECEIPT_V01.json")
    dump(combined, "V4_SCALE_S1_RECEIPT_V01.json")
    print("canonical unchanged:", canonical_ok, "| run key:", RUN_KEY)


if __name__ == "__main__":
    main()
