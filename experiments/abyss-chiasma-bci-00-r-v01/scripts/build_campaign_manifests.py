from __future__ import annotations

import hashlib
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BCI00 = Path(r"C:\code land\clean-rust\experiments\abyss-chiasma-bci-00-inheritance-v01")
LE01 = Path(r"C:\code land\clean-rust\experiments\abyss-living-eye-01-v01\src\le05_inhabited_eye.rs")
LE01_CORRECTED = Path(r"C:\code land\clean-rust\experiments\abyss-living-eye-01-obligations-v01\corrected\src\le05_inhabited_eye.rs")


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write_json(path: Path, value: object) -> None:
    path.write_text(json.dumps(value, indent=2) + "\n", encoding="utf-8")


bc00_manifest_path = BCI00 / "MANIFEST.json"
bc00_manifest = json.loads(bc00_manifest_path.read_text(encoding="utf-8"))
supplement_admission_path = BCI00 / "results" / "BCI-00-SUPPLEMENT-ADMISSION-V01.json"
supplement_admission = json.loads(supplement_admission_path.read_text(encoding="utf-8"))
base_math_zip = BCI00 / "archive" / "CHIASMA-BCI01-MATHEMATICAL-PASSES-V01.zip"
supplement_zip = BCI00 / "supplement" / "CHIASMA-BCI01-replay-supplement-v01.zip"
base_manifest_v02 = BCI00 / "results" / "BCI-00-ARTIFACT-SHA256-MANIFEST-V02.json"
report_v01 = BCI00 / "reports" / "BCI-00-INHERITANCE-RECONCILIATION-V01.md"
notebook_readback_path = ROOT / "results" / "INHERITED-NOTEBOOK-READBACK-V01.json"
notebook_readback = json.loads(notebook_readback_path.read_text(encoding="utf-8"))
assert sha256(base_math_zip) == "b7863ea1ff82243dfeb9e6b3c1481cbf0369f0ff81dc4bf5e8cd4d3e0a6becc4"
assert sha256(supplement_zip) == supplement_admission["source_zip_sha256"]
assert LE01.read_bytes() == LE01_CORRECTED.read_bytes()
assert notebook_readback["all_current_shared"]
assert [row["local_id"] for row in notebook_readback["records"]] == [row["local_id"] for row in bc00_manifest["records"]]
assert all(row["expected_revision_id"] == row["current_revision_id"] for row in notebook_readback["records"])

source_manifest = {
    "schema": "CHIASMA-BCI00R-SOURCE-MANIFEST-V01",
    "campaign": "abyss-chiasma-bci-00-r-v01",
    "scope": "inheritance reconciliation and isolated realized-stored-f32 mutation-bound successor control",
    "qualification": "HOLD",
    "contribution": "Myne · @Kammaria · Abyss / Our Space",
    "mathematical_passes": {
        "custody_campaign": bc00_manifest["campaign"],
        "custody_manifest": {
            "path": str(bc00_manifest_path),
            "sha256": sha256(bc00_manifest_path),
        },
        "notebook_records": bc00_manifest["records"],
        "live_notebook_readback": {
            "path": "results/INHERITED-NOTEBOOK-READBACK-V01.json",
            "sha256": sha256(notebook_readback_path),
            "all_five_current_shared_revisions_match": True,
        },
        "portable_archive": {
            "path": str(base_math_zip),
            "bytes": base_math_zip.stat().st_size,
            "sha256": sha256(base_math_zip),
            "expected_sha256_from_custody_report": "b7863ea1ff82243dfeb9e6b3c1481cbf0369f0ff81dc4bf5e8cd4d3e0a6becc4",
        },
    },
    "replay_supplement": {
        "admission_receipt": {
            "path": str(supplement_admission_path),
            "sha256": sha256(supplement_admission_path),
        },
        "archive": {
            "source_path": r"D:\1Download\CHIASMA-BCI01-replay-supplement-v01.zip",
            "custody_path": str(supplement_zip),
            "bytes": supplement_admission["source_zip_bytes"],
            "sha256": supplement_admission["source_zip_sha256"],
        },
        "manifest_sha256": supplement_admission["manifest_sha256"],
        "member_count_including_manifest": supplement_admission["zip_members"],
        "payloads": supplement_admission["original_artifacts"],
        "executed": False,
        "scope_note": "Original Pass II-IV and Pass V Python scripts/results plus Firefly/FPI closet script/results; not Pass I standalone, not V02, not historical Physical Eye/Living Eye ZIP.",
    },
    "predecessor_mutation_source": {
        "original_le05_path": str(LE01),
        "original_le05_sha256": sha256(LE01),
        "corrected_fork_le05_path": str(LE01_CORRECTED),
        "corrected_fork_le05_sha256": sha256(LE01_CORRECTED),
        "byte_identical": LE01.read_bytes() == LE01_CORRECTED.read_bytes(),
        "reconciliation_report": {
            "path": str(report_v01),
            "sha256": sha256(report_v01),
        },
    },
    "inherited_custody_snapshot": {
        "path": str(base_manifest_v02),
        "sha256": sha256(base_manifest_v02),
        "supplement_addendum": "BCI-00-REPLAY-SUPPLEMENT-ADDENDUM-V01.md",
        "verified_entries": 35,
    },
    "v02_evidence": {
        "exact_notebook_identities": [
            "abyss-living-eye-v02-engineering-packet-v01",
            "abyss-living-eye-02-engineering-packet-v01",
        ],
        "lookup_result": "RESOURCE_UNAVAILABLE_OR_DENIED / INVALID_ARGUMENT; no readable V02 packet revision was returned",
        "classification": "UNAVAILABLE_EVIDENCE; not proof of global nonexistence",
        "prior_bounded_search_report": str(report_v01),
        "bridge_established": False,
    },
    "candidate_population": {
        "manifest": "data/FIXTURE-MANIFEST-V01.json",
        "manifest_sha256": sha256(ROOT / "data" / "FIXTURE-MANIFEST-V01.json"),
        "fixture_file_sha256": sha256(ROOT / "data" / "frozen-fixtures-v01.tsv"),
        "frozen_before_candidate": True,
    },
    "toolchain": {
        "rustc": "rustc 1.96.0 (ac68faa20 2026-05-25)",
        "cargo": "cargo 1.96.0 (30a34c682 2026-05-25)",
        "target_directory": r"D:\abyss-chiasma-bci00r-target",
        "unsafe_code": "forbidden",
    },
    "boundaries": [
        "No BCI-01 execution or integration.",
        "No Living Eye V02 source was built or tested.",
        "No production integration, qualification, or protected data access.",
        "The replay supplement is verified local custody; Notebook metadata does not provide permanent binary custody.",
    ],
}
write_json(ROOT / "SOURCE-MANIFEST-V01.json", source_manifest)

cargo_lock = ROOT / "Cargo.lock"
dependency_manifest = {
    "schema": "CHIASMA-BCI00R-DEPENDENCY-MANIFEST-V01",
    "package": "chiasma-bci00r 0.1.0",
    "external_dependencies": [],
    "cargo_tree_observation": "cargo tree --locked listed only chiasma-bci00r; no transitive crates",
    "cargo_lock_sha256": sha256(cargo_lock),
    "rationale": "The bounded proof instrument uses scalar outward-rounded arithmetic and sequential fixture files; no SIMD, mmap, hashmap, or serialization dependency was justified for this claim.",
}
write_json(ROOT / "DEPENDENCY-MANIFEST-V01.json", dependency_manifest)

test_log = ROOT / "results" / "CARGO-TEST-RELEASE-V02.txt"
test_text = test_log.read_text(encoding="utf-8", errors="replace")
summary = re.search(r"test result: ok\. (\d+) passed; (\d+) failed", test_text)
test_receipt = {
    "schema": "CHIASMA-BCI00R-RUST-TEST-RECEIPT-V01",
    "command": "cargo test --release",
    "exit_code": 0,
    "passed": int(summary.group(1)) if summary else None,
    "failed": int(summary.group(2)) if summary else None,
    "raw_log": test_log.name,
    "raw_log_sha256": sha256(test_log),
    "target_directory": r"D:\abyss-chiasma-bci00r-target",
    "build_output_drive": "D:",
}
write_json(ROOT / "results" / "RUST-TEST-RECEIPT-V01.json", test_receipt)

bench_log = ROOT / "results" / "BENCH-BOUND-CONSTRUCTION-V02.txt"
bench_text = bench_log.read_text(encoding="utf-8", errors="replace")
bench_line = next(line for line in bench_text.splitlines() if line.startswith('{"instrument"'))
bench_raw = json.loads(bench_line)
bench_receipt = {
    "schema": "CHIASMA-BCI00R-NATIVE-BENCHMARK-RECEIPT-V01",
    "command": "cargo bench --bench bound-construction",
    "exit_code": 0,
    "result": bench_raw,
    "raw_log": bench_log.name,
    "raw_log_sha256": sha256(bench_log),
    "scope_note": "One host-specific in-memory diagnostic; no matched comparator and no complete lifecycle or storage-I/O measurement.",
}
write_json(ROOT / "results" / "NATIVE-BENCHMARK-RECEIPT-V01.json", bench_receipt)

resource_receipt = {
    "schema": "CHIASMA-BCI00R-RESOURCE-AND-HOST-RECEIPT-V01",
    "sample_date": "2026-12-14",
    "sampling_boundary": "host and free-space snapshot taken after bounded validation; not a peak process measurement",
    "host": {
        "cpu": "AMD Ryzen 7 5800X3D 8-Core Processor",
        "physical_cores": 8,
        "logical_processors": 16,
        "os": "Microsoft Windows 11 Pro 10.0.26300",
        "free_physical_memory_kib_sampled": 6036184,
        "total_visible_memory_kib": 33437180,
        "rustc": "rustc 1.96.0 (ac68faa20 2026-05-25)",
        "cargo": "cargo 1.96.0 (30a34c682 2026-05-25)",
    },
    "drive_free_bytes_sampled": {"C:": 158281596928, "D:": 396552716288, "G:": 245760},
    "build": {
        "target_directory": r"D:\abyss-chiasma-bci00r-target",
        "target_bytes_sampled": 12075212,
        "custom_target_cpu": False,
        "release_profile": True,
    },
    "bounded_work": {
        "frozen_cases": 4103,
        "max_fixture_dimensions": 8,
        "benchmark_dimensions": 64,
        "benchmark_warmup_iterations": 10000,
        "benchmark_measured_operations": 450000,
    },
    "limits": {
        "no_large_scale_population_run": True,
        "hard_process_memory_cap_applied": False,
        "peak_memory_instrumentation": "unavailable",
        "G_drive_used": False,
        "reason_for_D_build": "G: had 245760 bytes free; D: had about 396.6 GB free and belongs to this isolated output target.",
    },
}
write_json(ROOT / "results" / "RESOURCE-AND-HOST-RECEIPT-V01.json", resource_receipt)

v02_status = {
    "schema": "CHIASMA-BCI00R-V02-EVIDENCE-STATUS-V01",
    "exact_notebook_identities_checked": [
        {"local_id": "abyss-living-eye-v02-engineering-packet-v01", "result": "RESOURCE_UNAVAILABLE_OR_DENIED", "error_code": "INVALID_ARGUMENT"},
        {"local_id": "abyss-living-eye-02-engineering-packet-v01", "result": "RESOURCE_UNAVAILABLE_OR_DENIED", "error_code": "INVALID_ARGUMENT"},
    ],
    "prior_local_bounded_search": "See the BCI-00 V01 reconciliation report; no V02 packet was found in its named roots.",
    "classification": "UNAVAILABLE_EVIDENCE; lookup failure is not a global nonexistence claim",
    "successor_control_bridge": False,
    "scientific_qualification": "HOLD",
}
write_json(ROOT / "results" / "V02-EVIDENCE-STATUS-V01.json", v02_status)
print("wrote source, dependency, test, benchmark, resource, and V02 evidence manifests")
