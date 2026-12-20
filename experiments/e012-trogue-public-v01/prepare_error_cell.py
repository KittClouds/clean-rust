"""Bind the frozen Trogue error-cell drafts to the qualified checkout."""

import argparse
from hashlib import sha256
import json
from pathlib import Path
import re
import tempfile

from build_successors import ASSIGNMENT, BANK, COMMIT, FAMILY, PACKETS, SOURCE_MANIFEST, bound_source
from repair_patch_context import PUBLIC_FILES, PATCHES, contextualize
from run_public_matrix import LOCKS, run, verify, write_json


REVIEW = BANK / "verification/repo1-pc-famerror"
PLANS = (
    ("ef44f0bdd3ea377fbd6379cb81fd2d50", "src/plugins/list_games.rs", "fetch_error_is_reported_without_list_header"),
    ("ba58610d10d3a84183a1df5869aebb12", "src/plugins/list_achievements.rs", "ambiguity_two_matches"),
    ("7dbbd2617ce288c0f24eeb52e645c1f5", "src/multi_source.rs", "successful_empty_response_is_still_success"),
    ("633cc8d95ec91293c0edde66264293fd", "src/plugins/dashboard.rs", "error_has_game_context"),
)
ATTEMPT = "attempt-1"
GIT = ("git", "-c", "core.autocrlf=false", "apply")


def digest(raw):
    return sha256(raw).hexdigest()


def repair_hunks(raw, path):
    lines = contextualize(raw, path).splitlines(keepends=True)
    hunk_index = [i for i, line in enumerate(lines) if line.startswith(b"@@ ")]
    for start, end in zip(hunk_index, [*hunk_index[1:], len(lines)]):
        header = re.fullmatch(rb"@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@([^\r\n]*)\n", lines[start])
        if not header:
            raise ValueError("unrecognized hunk header")
        body = lines[start + 1:end]
        if any(line[:1] not in (b" ", b"+", b"-") for line in body):
            raise ValueError("unrecognized hunk content")
        left = sum(line[:1] != b"+" for line in body)
        right = sum(line[:1] != b"-" for line in body)
        if (left, right) != tuple(int(header[index] or 1) for index in (2, 4)):
            lines[start] = (b"@@ -" + header[1] + f",{left} +".encode()
                            + header[3] + f",{right} @@".encode() + header[5] + b"\n")
    return b"".join(lines)


def prepare(qualified_copy):
    for path, expected in LOCKS.items():
        verify(path, expected)
    assignments = json.loads(ASSIGNMENT.read_bytes())["task_assignments"]
    slots = {row["task_slot"]: row for row in assignments
             if (row["repository_id"], row["cohort"], row["family_index"]) == ("repo_1", "PC", 1)}
    receipt = {"schema": "e012.pc.trogue-error-public-preparation.v1",
               "assignment_sha256": LOCKS[ASSIGNMENT], "family_sha256": LOCKS[FAMILY],
               "source_manifest_sha256": LOCKS[SOURCE_MANIFEST], "base_commit": COMMIT,
               "tasks": [], "formal_acceptance": False}
    suggestions = []
    for slot, (task_id, name, visible_filter) in enumerate(PLANS):
        source = bound_source(name)
        if slots[slot]["task_id"] != task_id or (qualified_copy / name).read_bytes() != source:
            raise ValueError("frozen slot or qualified source drift")
        authoring = PACKETS / task_id / "authoring"
        previous = {filename: (authoring / filename).read_bytes() for filename in PUBLIC_FILES}
        repaired = previous.copy()
        repaired.update({filename: repair_hunks(previous[filename], name) for filename in PATCHES})
        checks = {}
        with tempfile.TemporaryDirectory(prefix="e012-error-patches-") as directory:
            tmp = Path(directory)
            for filename in PATCHES:
                original = authoring / filename
                old_exit, stdout, stderr, _ = run([*GIT, "--check", "--", str(original)], qualified_copy)
                patch = tmp / filename
                patch.write_bytes(repaired[filename])
                exitcode, fixed_stdout, fixed_stderr, _ = run(
                    [*GIT, "--check", "--", str(patch)], qualified_copy)
                checks[filename] = {"predecessor_sha256": digest(previous[filename]),
                                    "predecessor_check_exit": old_exit,
                                    "predecessor_diagnostic": (stdout + stderr).decode("utf-8", "replace"),
                                    "successor_sha256": digest(repaired[filename]),
                                    "successor_check_exit": exitcode,
                                    "successor_diagnostic": (fixed_stdout + fixed_stderr).decode("utf-8", "replace")}
        manifest = {
            "schema": "e012.pc.author-packet-public-revision.v1",
            "task_id": task_id, "attempt": ATTEMPT, "task_slot": slot, "cell": "repo_1/PC/FAM_ERROR",
            "state": "AUTHORED_PUBLIC_CHECK_PENDING", "base_commit": COMMIT,
            "source_manifest_sha256": LOCKS[SOURCE_MANIFEST], "source_file_sha256": {name: digest(source)},
            "supersedes": {"attempt": "root-public-draft", "files_sha256": {
                filename: digest(raw) for filename, raw in previous.items()}},
            "reason": "Bind unchanged patch payloads to CRLF source and correct inconsistent hunk line counts.",
            "candidate_action_ids_by_producer_ordinal": slots[slot]["candidate_action_ids_by_ordinal"],
            "files_sha256": {filename: digest(raw) for filename, raw in repaired.items()},
            "selected_for_stage5": False, "observer_contact": False, "hidden_material_accessed": False,
            "visible_mount": "tests/e012_visible.rs", "visible_filter": visible_filter,
        }
        if len({digest(repaired[filename]) for filename in PATCHES[1:]}) != 4:
            raise ValueError("candidate patch identity collision")
        destination = authoring / "drafts" / ATTEMPT
        receipt["tasks"].append({"task": task_id, "attempt_path": str(destination), "checks": checks})
        suggestions.append((destination, repaired, manifest))
    return receipt, suggestions


def main(qualified_copy, receipt_version):
    receipt, suggestions = prepare(qualified_copy)
    accepted = all(check["successor_check_exit"] == 0
                   for task in receipt["tasks"] for check in task["checks"].values())
    receipt["all_successors_apply"] = accepted
    if accepted:
        if any(dest.exists() for dest, _, _ in suggestions):
            raise ValueError("immutable attempt already exists")
        for task, (dest, files, manifest) in zip(receipt["tasks"], suggestions):
            dest.parent.mkdir(exist_ok=True)
            dest.mkdir()
            for filename, raw in files.items():
                with (dest / filename).open("xb") as stream:
                    stream.write(raw)
            manifest_path = dest / "attempt-manifest.json"
            write_json(manifest_path, manifest)
            task["attempt_sha256"] = digest(manifest_path.read_bytes())
    receipt_path = REVIEW / f"public-preparation-{receipt_version}.json"
    write_json(receipt_path, receipt)
    print(f"{receipt_path} {digest(receipt_path.read_bytes())} all_successors_apply={accepted}")
    return 0 if accepted else 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("qualified_copy", type=Path)
    parser.add_argument("receipt_version", choices=("v01", "v02", "v03"))
    args = parser.parse_args()
    raise SystemExit(main(args.qualified_copy.resolve(strict=True), args.receipt_version))
