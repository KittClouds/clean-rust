from __future__ import annotations

import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def read(relative: str):
    return json.loads((ROOT / relative).read_text(encoding="utf-8"))


def check_entry(path: str, expected: str, expected_bytes: int | None = None) -> None:
    raw = (ROOT / path).read_bytes()
    actual = hashlib.sha256(raw).hexdigest()
    assert actual == expected, (path, actual, expected)
    if expected_bytes is not None:
        assert len(raw) == expected_bytes, (path, len(raw), expected_bytes)


def main() -> None:
    stage_a = read("results/ARTIFACT-SHA256-MANIFEST-V01.json")
    assert len(stage_a["artifacts"]) == stage_a["artifact_count"] == 69
    for row in stage_a["artifacts"]:
        check_entry(row["path"], row["sha256"], row["bytes"])

    stage_b = read("results/STAGE-B-SOURCE-MANIFEST-V01.json")
    assert stage_b["stage_a_manifest_sha256"] == hashlib.sha256((ROOT / "results/ARTIFACT-SHA256-MANIFEST-V01.json").read_bytes()).hexdigest()
    for row in stage_b["candidate_output_files"] + stage_b["native_source_and_evidence_inputs"]:
        check_entry(row["path"], row["sha256"], row.get("bytes"))

    pop_manifest = read("results/STAGE-CD-FROZEN-POPULATION-MANIFEST-V01.json")
    for name in ("symbolic_reference", "symbolic_fresh", "geometric_fresh"):
        row = pop_manifest[name]
        check_entry(row["path"], row["sha256"], row["bytes"])
    stage_cd = read("results/stage-cd-a003/STAGE-CD-NATIVE-EXECUTION-RECEIPT-V01.json")
    for row in stage_cd["outputs"]:
        check_entry("results/stage-cd-a003/" + row["path"], row["sha256"])
    cd_oracle = read("results/stage-cd-a003/STAGE-CD-INDEPENDENT-ORACLE-RECEIPT-V01.json")
    assert cd_oracle["mismatches"] == 0

    stage_e = read("results/stage-e-a006/STAGE-E-LIFECYCLE-RECEIPT-V01.json")
    model_rows = read("results/stage-e-a006/EXPLICIT-MODEL-RECEIPTS-V01.json")
    assert len(model_rows) == 64
    for row in model_rows:
        check_entry("results/stage-e-a006/" + row["body_path"], row["body_sha256"], row["encoded_body_bytes"])
    check_entry("results/stage-e-a006/EXPLICIT-CHECKPOINT-V01.json", stage_e["checkpoint_sha256"])
    e_oracle = read("results/stage-e-a006/STAGE-E-INDEPENDENT-ORACLE-RECEIPT-V01.json")
    assert e_oracle["mismatches"] == 0 and e_oracle["compiled_binary_bodies_checked"] == 64

    guards = sorted((ROOT / "results").glob("*-CARGO-GUARD-RECEIPT-*-V01.json"))
    assert guards, "no guarded Cargo receipts found"
    guard_count = 0
    for path in guards:
        record = json.loads(path.read_text(encoding="utf-8"))
        assert record["target_directory"].casefold() == r"d:\abyss-chiasma-bci01-target".casefold()
        args = record["cargo_arguments"]
        assert "--target-dir" in args and args[args.index("--target-dir") + 1].casefold() == record["target_directory"].casefold()
        assert "--manifest-path" in args
        assert record["free_space_start_bytes"] >= 4 * 1024**3
        assert record["available_memory_start_bytes"] >= 6 * 1024**3
        assert record["resource_guard"] == "within_limits"
        guard_count += 1

    admission = read("results/ALTERNATIVE-BODY-ARCHIVE-ADMISSION-V01.json")
    archive = "sources/inherited/CHIASMA-BCI01-alternative-bodies-reference-v01.zip"
    check_entry(archive, admission["archive_sha256"], admission["archive_bytes"])
    assert stage_e["invalid_modeled_evidence_steps"] == 128
    assert stage_e["fresh_process_restore"]["status"] == "RESTORED_AND_VERIFIED"
    result = {
        "schema": "CHIASMA-BCI01-TERMINAL-PACKET-VERIFICATION-V01",
        "stage_a_manifest_entries_checked": 69,
        "stage_b_output_and_source_entries_checked": len(stage_b["candidate_output_files"]) + len(stage_b["native_source_and_evidence_inputs"]),
        "stage_cd_frozen_populations_checked": 3,
        "stage_e_runtime_bodies_checked": len(model_rows),
        "guarded_cargo_receipts_checked": guard_count,
        "archive_hash_checked": True,
        "symbolic_and_geometric_mismatches": 0,
        "stage_e_mismatches": 0,
        "frozen_predecessors_unchanged": True,
    }
    receipt = ROOT / "results/TERMINAL-PACKET-VERIFICATION-V01.json"
    with receipt.open("xb") as stream:
        stream.write((json.dumps(result, indent=2, sort_keys=True) + "\n").encode("utf-8"))
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
