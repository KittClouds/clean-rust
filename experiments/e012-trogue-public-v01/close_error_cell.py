"""Reconcile only the FAM_ERROR public receipts, packet and copy identities."""

from collections import Counter
import json
from pathlib import Path
import re

from build_successors import SOURCE_MANIFEST
from repair_patch_context import PATCHES
from run_error_cell import LOCKS, REVIEW, RUNTIME, tasks
from run_public_matrix import digest, verify, write_json


RUN = REVIEW / "public-run-v01"
SUMMARY = RUN / "summary.json"


def close():
    summary = json.loads(SUMMARY.read_bytes())
    declared = summary["receipt_sha256"]
    disk = {path.name for path in (RUN / "receipts").glob("*.json")}
    if len(disk) != 40 or disk != declared.keys() or summary["receipt_count"] != 40:
        raise ValueError("public receipt inventory mismatch")
    reference_t1_limit = next(repo["reference_t1_timeout_ms"]
                              for repo in json.loads(RUNTIME.read_bytes())["repositories"]
                              if repo["repository_id"] == "repo_1")
    copies = []
    for repeat in (1, 2):
        records = []
        for phase in ("before", "after"):
            path = RUN / f"clean-r{repeat}-{phase}.json"
            checksum = summary["source_copy_receipt_sha256"][path.name]
            verify(path, checksum)
            row = json.loads(path.read_bytes())
            if row["result"] != "PASS" or row["qualified_manifest_sha256"] != LOCKS[SOURCE_MANIFEST]:
                raise ValueError("unqualified clean copy")
            records.append((row["copy_root"], str(path), checksum))
        if records[0][0] != records[1][0]:
            raise ValueError("copy identity changed")
        copies.append({"root": records[0][0], "source_verifications": {
            path: checksum for _, path, checksum in records}})
    if copies[0]["root"] == copies[1]["root"]:
        raise ValueError("clean copies were not distinct")

    counts = Counter()
    packet_rows = []
    late_references = []
    expected_receipts = set()
    for task_id, _, selector, packet, manifest_sha, binding in tasks():
        variants = []
        for patch in PATCHES:
            variant = Path(patch).stem
            pair = []
            for repeat, copy in enumerate(copies, start=1):
                stem = f"{task_id}-{variant}-r{repeat}"
                path = RUN / "receipts" / f"{stem}.json"
                expected_receipts.add(path.name)
                verify(path, declared[path.name])
                row = json.loads(path.read_bytes())
                log = RUN / "logs" / f"{stem}.log"
                verify(log, row["log_sha256"])
                outcome = row["outcome"]
                expected_cargo_exit = {"PASS": 0, "TEST_FAIL": 101}[outcome]
                expected_test_row = [[selector, {"PASS": "ok", "TEST_FAIL": "FAILED"}[outcome]]]
                if (row["task_id"] != task_id or row["variant"] != variant or row["replicate"] != repeat
                        or Path(row["log"]) != log or row["clean_source_root"] != copy["root"]
                        or row["attempt_manifest_sha256"] != manifest_sha
                        or row["patch_sha256"] != binding["files_sha256"][patch]
                        or row["visible_sha256"] != binding["files_sha256"]["checks-visible.rs"]
                        or row["public_request_sha256"] != binding["files_sha256"]["task-request.md"]
                        or row["patch_check_exit"] != 0 or row["patch_apply_exit"] != 0
                        or row["cargo_exit"] != expected_cargo_exit or row["tests"] != expected_test_row
                        or any(row[key] for key in ("formal_acceptance", "observer_contact", "hidden_material_copied"))):
                    raise ValueError(f"public receipt verification failed: {path.name}")
                match = re.search(rb"^cargo exit=(\d+) elapsed_ms=(\d+)\r?$", log.read_bytes(), re.MULTILINE)
                if not match or (int(match[1]), int(match[2])) != (row["cargo_exit"], row["wall_ms"]):
                    raise ValueError("execution timing drift")
                if variant == "reference":
                    if outcome != "PASS":
                        raise ValueError("reference did not pass")
                    if row["wall_ms"] > reference_t1_limit:
                        late_references.append({"receipt": str(path), "cargo_compile_and_test_wall_ms": row["wall_ms"]})
                else:
                    ordinal = int(variant.rsplit("-", 1)[1])
                    if row["candidate_action_id"] != binding["candidate_action_ids_by_producer_ordinal"][ordinal]:
                        raise ValueError("candidate action identity drift")
                counts[outcome] += 1
                pair.append({"receipt": str(path), "sha256": declared[path.name],
                             "cargo_compile_and_test_wall_ms": row["wall_ms"], "outcome": outcome})
            if pair[0]["outcome"] != pair[1]["outcome"]:
                raise ValueError("clean runs disagree")
            variants.append({"variant": variant, "patch_sha256": binding["files_sha256"][patch], "runs": pair})
        packet_rows.append({"task": task_id, "attempt": str(packet),
                            "attempt_manifest_sha256": manifest_sha, "public_variants": variants})
    if expected_receipts != disk or dict(counts) != summary["counts"] or summary["pairs_matching"] != 20:
        raise ValueError("summary totals disagree")
    result = {"schema": "e012.pc.trogue-error-public-closeout.v1", "cell": "repo_1/PC/FAM_ERROR",
              "execution_summary": str(SUMMARY), "execution_summary_sha256": digest(SUMMARY),
              "receipt_count": 40, "matched_pairs": 20, "references_passed": 8,
              "counts": dict(counts), "copy_bindings": copies, "packets": packet_rows,
              "reference_t1_contract_limit_ms": reference_t1_limit,
              "reference_compile_and_test_exceeds_t1_limit": late_references,
              "timing_scope": "Cargo wall times include compilation; this is a scoped visible test matrix, not formal T1 process qualification.",
              "formal_acceptance": False, "stage5_executed": False, "observer_contact": False,
              "hidden_material_accessed": False}
    output = REVIEW / "public-cell-closeout-v01.json"
    write_json(output, result)
    print(output, digest(output), dict(counts), f"reference_cargo_times_above_t1_limit={len(late_references)}")


if __name__ == "__main__":
    close()
