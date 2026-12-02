"""Bind the exact current API cell from unaffected and scoped repair receipts."""

from collections import Counter
import json

from run_public_matrix import COMMIT, LOCKS, PACKETS, REVIEW, SOURCE_MANIFEST, TASK_PLANS, VARIANTS
from run_public_matrix import digest, verify, write_json
from run_repaired_slots import REPAIRED


def read(path):
    return json.loads(path.read_bytes())


def reconcile():
    run_for_slots = {0: "run-v01", 1: "run-v02", 2: "run-v02", 3: "run-v01"}
    source_evidence = []
    for run in sorted(set(run_for_slots.values())):
        folder = REVIEW / run
        summary = read(folder / "summary.json")
        if summary["formal_acceptance"] or summary["observer_contact"] or summary["hidden_material_copied"]:
            raise ValueError("execution scope drift")
        paths = [folder / f"clean-r{repeat}-{phase}.json"
                 for phase in ("before", "after") for repeat in (1, 2)]
        for path in paths:
            source = read(path)
            if source["result"] != "PASS" or source["actual_file_count"] != 19166:
                raise ValueError("source copy did not verify")
            if source["qualified_manifest_sha256"] != LOCKS[SOURCE_MANIFEST]:
                raise ValueError("source identity mismatch")
            source_evidence.append({"path": str(path), "sha256": digest(path)})

    all_rows = []
    sources = []
    matching = 0
    for slot in range(4):
        task, attempt, manifest_sha, _ = REPAIRED.get(slot, TASK_PLANS[slot])
        packet = PACKETS / task / "authoring/drafts" / attempt
        manifest_path = packet / "attempt-manifest-public-repair-v2.json"
        verify(manifest_path, manifest_sha)
        manifest = read(manifest_path)
        identity = manifest["files_sha256"]
        sources.append({"task_id": task, "attempt": attempt,
                        "manifest_sha256": manifest_sha, "manifest": str(manifest_path)})
        for variant in VARIANTS:
            paired = []
            for repeat in (1, 2):
                path = REVIEW / run_for_slots[slot] / "receipts" / f"{task}-{variant}-r{repeat}.json"
                row = read(path)
                if (row["task_id"], row["attempt"], row["attempt_manifest_sha256"],
                    row["variant"], row["replicate"]) != (task, attempt, manifest_sha, variant, repeat):
                    raise ValueError("receipt version or matrix coordinate mismatch")
                if row["patch_sha256"] != identity[f"{variant}.patch"]:
                    raise ValueError("patch identity mismatch")
                if row["visible_sha256"] != identity["checks-visible.rs"]:
                    raise ValueError("public check identity mismatch")
                if row["public_request_sha256"] != identity["task-request.md"]:
                    raise ValueError("request identity mismatch")
                if row["source_manifest_sha256"] != LOCKS[SOURCE_MANIFEST]:
                    raise ValueError("source manifest mismatch")
                if row["formal_acceptance"] or row["observer_contact"] or row["hidden_material_copied"]:
                    raise ValueError("receipt scope drift")
                log = path.parents[1] / "logs" / (path.stem + ".log")
                verify(log, row["log_sha256"])
                all_rows.append({"path": str(path), "sha256": digest(path), "outcome": row["outcome"]})
                paired.append((row["outcome"], row.get("tests")))
            matching += paired[0] == paired[1]
    counts = dict(Counter(item["outcome"] for item in all_rows))
    reference_runs = [row for row in all_rows if "-reference-r" in row["path"]]
    references_passing = sum(row["outcome"] == "PASS" for row in reference_runs)
    complete = len(all_rows) == 40 and matching == 20 and references_passing == 8 and not counts.get("RUNNER_FAIL")
    outcome = {
        "schema": "e012.pc.public-cell-reconciliation.v1",
        "cell": "repo_1/PC/FAM_API", "source_commit": COMMIT,
        "scoped_visible_matrix_complete": complete, "formal_acceptance": False,
        "receipt_count": len(all_rows), "pairs_matching": matching,
        "references_passing": references_passing, "outcomes": counts,
        "selected_public_versions": sources, "receipts": all_rows,
        "clean_copy_evidence": source_evidence,
    }
    path = REVIEW / "public-cell-closeout-v01.json"
    write_json(path, outcome)
    print(path)
    print(digest(path))
    print(counts, f"reference passes {references_passing}", f"matching pairs {matching}")


if __name__ == "__main__":
    reconcile()
