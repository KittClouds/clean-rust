"""Write V4_01B_RECEIPT_V01.json from files on disk (client-side SHA-256 for every listed output).

Usage: python -I make_receipt_v4_01b.py
"""
import datetime
import glob
import hashlib
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
ENG = os.path.dirname(HERE)
ROOT = os.path.dirname(ENG)


def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def rel(p):
    return os.path.relpath(p, ROOT).replace("\\", "/")


def entry(p, cls):
    return {"path": rel(p), "sha256": sha(p), "bytes": os.path.getsize(p), "class": cls}


def main():
    run_ts = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    outputs = []
    deliverables = [
        "V4_01B_SOURCE_MANIFEST_V01.json",
        "V4_01B_EXECUTABLE_BOUND_PROOF_V02.md",
        "V4_01B_EXPERIMENT_LOCK_V01.json",
        "V4_01B_COMPETITIVE_RESULTS_V01.json",
        "V4_01B_EXHAUSTIVE_BOUND_CHECKS_V01.json",
        "V4_01B_SCALAR_PARITY_V01.json",
        "V4_01B_RESOURCE_MEASUREMENTS_V01.json",
        "V4_01B_CERTIFICATE_SCHEMA_V01.json",
        "V4_01B_FINDINGS_V01.md",
    ]
    for d in deliverables:
        outputs.append(entry(os.path.join(HERE, d), "deliverable"))
    support = [
        "V4_01B_SOURCE_PATCH_V01.diff",
        "population_hashes.json",
        "canonical_post_identity.json",
        "patch_v4_01b.py",
        "patch2_v4_01b_controls.py",
        "patch3_v4_01b_guard.py",
        "make_timing_bin.py",
        "analyze_v4_01b.py",
        "build_deliverables.py",
        "tree_identity.py",
        "run_scale.sh",
        "run_timing.sh",
        "make_receipt_v4_01b.py",
    ]
    for s in support:
        outputs.append(entry(os.path.join(HERE, s), "script_or_support"))
    raw = [
        "raw/v4_01b_verify_final.json",
        "raw/verify_v401b_parity_final.json",
        "raw/dev_longprose.json",
        "raw/timing/timing_r23.json",
        "raw/timing/timing_scale_10k_mixed_g8.json",
        "raw/timing/timing_scale_10k_ubiquitous_g8.json",
    ]
    for r in raw:
        outputs.append(entry(os.path.join(HERE, r), "raw_run"))
    for f in sorted(glob.glob(os.path.join(HERE, "raw", "scale", "*.json"))):
        outputs.append(entry(f, "raw_run_scale_dev"))
    # source files of the isolated tree that define the experiment
    tree = os.path.join(ROOT, "gen-engine-v4-01b")
    for s in ["src/competitive.rs", "src/direct_runtime.rs", "src/pipeline.rs", "src/lib.rs",
              "src/bin/v4_01b_verify.rs", "src/bin/v4_01b_dev.rs", "src/bin/v4_01b_timing.rs",
              "tests/v401b_controls.rs"]:
        outputs.append(entry(os.path.join(tree, s), "source_isolated_tree"))

    receipt = {
        "schema": "fob_v4_01b.receipt/v1",
        "run_key": "research:run:genesis-v4-01b:bound-search:" + run_ts,
        "predecessor_run_key": "research:run:genesis-fob-v4:expedition0:20261201T061631Z",
        "authority_status": "proposed",
        "retention_class": "metadata_only",
        "hash_source": "client",
        "generated_utc": run_ts,
        "bound_contract": "V4-01B-BC-02",
        "scope": "inventory-relative exact scalar top-k; not corpus-wide; not delivery; not sufficiency",
        "canonical_gen_engine": {
            "modified": False,
            "per_file_identical_to_expedition0_pre_manifest": True,
            "post_manifest_sha256": sha(os.path.join(HERE, "canonical_post_identity.json")),
        },
        "isolated_tree": {
            "path": "experiments/genesis-gen-04/gen-engine-v4-01b",
            "origin_aggregate_sha256": "c5d05f360de7c18ebf088a845ce3f4965dd5c81c330d86ad0933032838fb08c2",
            "patch_scripts_applied": ["patch_v4_01b.py", "patch2_v4_01b_controls.py", "patch3_v4_01b_guard.py"],
            "timing_build_has_observation_hooks": False,
        },
        "verification": {
            "historical_verifier_byte_identical_to_reference": True,
            "golden_checked": 7120,
            "golden_mismatches": 0,
            "tests": {"lib_unit": 31, "acq_v01_gates": 11, "entropy_gates": 5, "historical_parity": 1,
                      "v3_math_gates": 6, "v401b_controls": 7},
            "stage_telemetry_size_bytes": 512,
            "stage_telemetry_align_bytes": 8,
        },
        "firewall": {
            "original_gate4_opened": False,
            "g0_t2_opened": False,
            "sealed_or_protected_populations_opened": False,
            "custody_or_credential_material_opened": False,
            "populations_used": ["R23 (exposed)", "S01 (exposed)", "CONTROLS", "SCALE-DEV-V01 (synthetic, generator reproduced)", "LONGPROSE-DEV-V01 (Python pydoc topics; owner go treated as acceptance for developmental use)"],
        },
        "scope_confirmations": {
            "canonical_source_modified": False,
            "h19_implemented": False,
            "m_e_index_field_implemented": False,
            "normalization_bounds_in_runtime": False,
            "block_skipping": False,
            "sparse_winner_storage": False,
            "v4_01a_integrated": False,
            "neural_computation": False,
            "promotion": False,
        },
        "dispositions": [
            "BOUND_PROOF_ESTABLISHED",
            "BOUND_VIOLATION_NOT_OBSERVED",
            "EXACT_SCALAR_TOPK_CERTIFIED (inventory-relative)",
            "SCALAR_PARITY_NOT_FAILED",
            "STRUCTURAL_WORK_REDUCTION_ESTABLISHED",
            "END_TO_END_RESOURCE_GAIN_PARTIAL (A3 on R23 and SCALE mixed 10K; not on ubiquitous; A4 none)",
            "WORK_REDUCTION_WITHOUT_LATENCY_GAIN (A4 all; A3 ubiquitous)",
            "EXHAUSTIVE_FALLBACK_DECLARED_NOT_TRIGGERED",
            "RESOURCE_LIMIT_IDENTIFIED (K_A=150 scope; 100K x 512 and 1M not run)",
        ],
        "blockers_and_gaps": [
            "Directive source references art_fbba9edeb5442f68, art_ea46610edad7f13c, art_375298964d84a8c6 not found in the Kammi Library",
            "Cardinality-tightened envelope not registered or used (no positional-free tightening)",
            "Delivery under matched budgets not evaluated (outside the certificate)",
            "GEN-V02 (1,200 items) and G-E (144 items) not executed (no corpus path verified)",
            "LONGPROSE acceptance treated as owner go for developmental use only; requires owner confirmation",
            "Three QueryTooLarge refusals on groups-32 SCALE configurations (all arms)",
            "Single-host timing, descriptive only",
        ],
        "outputs": outputs,
        "output_count": len(outputs),
    }
    out = os.path.join(HERE, "V4_01B_RECEIPT_V01.json")
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        json.dump(receipt, f, indent=2)
        f.write("\n")
    print("run_key", receipt["run_key"], "outputs", len(outputs), "receipt_sha256", sha(out))


if __name__ == "__main__":
    main()
