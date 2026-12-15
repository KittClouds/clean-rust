"""Rebind hunk lines to the qualified checkout without changing patch text."""

from hashlib import sha256
import json
from pathlib import Path
import subprocess
import tempfile

from build_successors import PACKETS, SOURCE, SOURCE_MANIFEST, COMMIT


TASKS = (
    ("e6900fe7c46fc34a22492dc0c9bae9e9", "attempt-1", "attempt-2",
     "8933e23190139e840b39c3cf9d6509d1c64f622996879a24b6ce90698020b74f",
     "src/multi_source.rs", [4411, 44610, 7859, 45101]),
    ("fb724b76bfb976ddaccdbd92ad9fd1d7", "attempt-2", "attempt-3",
     "a6c4df83d0c853ad0a7455fc16356b60e5bb834bfd0f9f759ed4ca8eef500ed7",
     "src/game_library.rs", [39261, 44954, 25723, 25834]),
)
PATCHES = ["reference.patch", *(f"candidate-ordinal-{i}.patch" for i in range(4))]
PUBLIC_FILES = ["task-request.md", "checks-visible.rs", *PATCHES]


def digest(raw):
    return sha256(raw).hexdigest()


def contextualize(raw, path):
    source_header = f"--- a/{path}".encode()
    target_header = f"+++ b/{path}".encode()
    lines = raw.splitlines()
    git_header = f"diff --git a/{path} b/{path}".encode()
    if lines[:3] == [git_header, b"--- ", b"+++ "]:
        lines[1:3] = [source_header, target_header]
    if lines.count(source_header) != 1 or lines.count(target_header) != 1:
        raise ValueError("packet patch path mismatch")
    in_hunk = False
    result = []
    for line in lines:
        if line.startswith(b"@@ "):
            in_hunk = True
        result.append(line + (b"\r\n" if in_hunk and line[:1] in
                              (b" ", b"+", b"-") else b"\n"))
    output = b"".join(result)
    if output.splitlines() != lines or not in_hunk:
        raise ValueError("patch context adjustment changed line content")
    return output


def repair(task):
    task_id, previous, revision, manifest_sha, source_path, ids = task
    attempts = PACKETS / task_id / "authoring/drafts"
    manifest_path = attempts / previous / ("attempt-manifest.json" if previous == "attempt-1"
                                           else "attempt-manifest-public-repair-v2.json")
    raw = manifest_path.read_bytes()
    if digest(raw) != manifest_sha:
        raise ValueError("unexpected previous attempt")
    previous_manifest = json.loads(raw)
    before = previous_manifest.get("artifact_sha256", previous_manifest.get("files_sha256"))
    files = {name: (attempts / previous / name).read_bytes() for name in PUBLIC_FILES}
    if any(digest(value) != before[name] for name, value in files.items()):
        raise ValueError("previous attempt integrity mismatch")
    files.update({name: contextualize(files[name], source_path) for name in PATCHES})
    with tempfile.TemporaryDirectory(prefix="e012-trogue-verified-patch-") as temp:
        root = Path(temp)
        source = root / source_path
        source.parent.mkdir()
        source.write_bytes((SOURCE / source_path).read_bytes())
        for name in PATCHES:
            patch = root / name
            patch.write_bytes(files[name])
            subprocess.run(["git", "-c", "core.autocrlf=false", "apply", "--check", "--", str(patch)],
                           cwd=root, check=True, capture_output=True, timeout=15)
    manifest = {
        "schema": "e012.pc.author-packet-public-revision.v1",
        "task_id": task_id, "attempt": revision,
        "state": "AUTHORED_PUBLIC_CHECK_PENDING",
        "supersedes": {"attempt": previous, "manifest_sha256": manifest_sha},
        "reason": "Restore file headers from the declared Git path where needed and bind hunk encoding to the qualified CRLF source.",
        "base_commit": COMMIT,
        "source_manifest_sha256": digest(SOURCE_MANIFEST.read_bytes()),
        "source_file_sha256": {source_path: digest((SOURCE / source_path).read_bytes())},
        "candidate_action_ids_by_producer_ordinal": ids,
        "files_sha256": {name: digest(raw) for name, raw in files.items()},
        "selected_for_stage5": False, "observer_contact": False,
        "hidden_material_accessed": False, "visible_mount": source_path,
    }
    manifest_name = "attempt-manifest-public-repair-v2.json"
    files[manifest_name] = (json.dumps(manifest, sort_keys=True, indent=2) + "\n").encode()
    output = attempts / revision
    output.mkdir()
    for name, raw in files.items():
        with (output / name).open("xb") as stream:
            stream.write(raw)
    print(task_id, revision, digest(files[manifest_name]))


if __name__ == "__main__":
    for task in TASKS:
        repair(task)
