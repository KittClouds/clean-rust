"""Run the public Trogue API cell matrix with the pinned offline runtime."""

from collections import Counter
from hashlib import file_digest, sha256
import argparse
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import time

from build_successors import ASSIGNMENT, BANK, COMMIT, FAMILY, PACKETS, SOURCE_MANIFEST


VERIFIER = BANK / "verification/main-source-copy-smoke/verify_qualified_copy_win32_v1.py"
RUNTIME = BANK / "package/receipts/construction-runtime-lock-v1.1.json"
REVIEW = BANK / "verification/repo1-pc-famapi"
VARIANTS = ["reference", *(f"candidate-ordinal-{i}" for i in range(4))]
TEST_PREFIX = ("multi_source::e012_pc_famapi_visible::",
               "multi_source::e012_pc_famapi_visible::",
               "game_library::e012_visible_checks::",
               "game_library::e012_pc_famapi_visible::")
TASK_PLANS = (
    ("af347c4981a9742b1f2d8860ea3e2089", "attempt-2", "00c5835dc970c39d33c329e3472c55af9ef562f5dd5e44617899b21da932c002", "multi_source.rs"),
    ("e6900fe7c46fc34a22492dc0c9bae9e9", "attempt-1", "8933e23190139e840b39c3cf9d6509d1c64f622996879a24b6ce90698020b74f", "multi_source.rs"),
    ("fb724b76bfb976ddaccdbd92ad9fd1d7", "attempt-1", "5bfa4d083550a5042a88dea2361713990e2f4e4576582d0ac52d9aa126761c22", "game_library.rs"),
    ("57ee93df182d7df17476e1a99d8c5eab", "attempt-2", "3568eac628e31de06e792d2a9197c77908c7f2cef1bc5958d1e364469517cfbf", "game_library.rs"),
)
LOCKS = {
    ASSIGNMENT: "e676a3e32544e3fc992e97f5e915ef87be2a62743f7bf77d4b9daf6ab644f39c",
    FAMILY: "13d3eec0bf194c0c3a71d5e2aa0b5ba7396502ba4de3e3e6f46e1c0246889148",
    SOURCE_MANIFEST: "c1abbfcf7877272b2a5551d0f58d4995e1cdcdae8c2ab06042a9f63e73ba3f3a",
    RUNTIME: "1f211cf7023aaeb1f88b43501535929bc0151f69fbfc47ca3f7fba1c784fca7d",
    VERIFIER: "501b59ea7defe6ebdadfee979d4ec23cce85fc578a09fec28bc954b36179c7d2",
}
TEST_ROW = re.compile(r"^test (\S+) \.\.\. (ok|FAILED)\s*$", re.MULTILINE)
SUMMARY = re.compile(r"^test result: (?:ok|FAILED)\. (\d+) passed; (\d+) failed;", re.MULTILINE)


def digest(path):
    with path.open("rb") as stream:
        return file_digest(stream, "sha256").hexdigest()


def verify(path, expected):
    if digest(path) != expected:
        raise ValueError(f"identity mismatch: {path}")


def write_json(path, data):
    with path.open("x", encoding="utf-8", newline="\n") as stream:
        stream.write(json.dumps(data, sort_keys=True, indent=2) + "\n")


def run(command, cwd, environment=None, timeout=120):
    start = time.monotonic()
    p = subprocess.run(command, cwd=cwd, env=environment,
                       capture_output=True, timeout=timeout, check=False)
    return p.returncode, p.stdout, p.stderr, round((time.monotonic() - start) * 1000)


def verify_copy(source, path):
    code, stdout, stderr, _ = run(
        [sys.executable, "-I", "-B", str(VERIFIER), str(SOURCE_MANIFEST), str(source)],
        source, timeout=600,
    )
    with path.open("xb") as stream:
        stream.write(stdout + stderr)
    if code or json.loads(stdout)["result"] != "PASS":
        raise ValueError(f"source copy verification failed: {source}")


def task_inputs():
    assigned = json.loads(ASSIGNMENT.read_bytes())["task_assignments"]
    cell = {a["task_slot"]: a for a in assigned if
            (a["repository_id"], a["cohort"], a["family_index"]) == ("repo_1", "PC", 3)}
    for slot, (task_id, attempt, expected, source_file) in enumerate(TASK_PLANS):
        assignment = cell[slot]
        if assignment["task_id"] != task_id:
            raise ValueError("frozen task drift")
        packet = PACKETS / task_id / "authoring/drafts" / attempt
        manifest = packet / ("attempt-manifest.json" if attempt == "attempt-1"
                             else "attempt-manifest-public-repair-v2.json")
        verify(manifest, expected)
        m = json.loads(manifest.read_bytes())
        approved = m.get("files_sha256", m.get("artifact_sha256"))
        names = ["task-request.md", "checks-visible.rs", *(f"{v}.patch" for v in VARIANTS)]
        for name in names:
            verify(packet / name, approved[name])
        revision = m.get("base_commit", m.get("source_binding", {}).get("base_commit"))
        if revision != COMMIT:
            raise ValueError(f"packet source commit mismatch: {task_id}")
        yield slot, task_id, attempt, expected, source_file, packet, {
            name: approved[name] for name in names
        }, assignment["candidate_action_ids_by_ordinal"]


def interpret(code, stdout, filter_name):
    text = stdout.decode("utf-8", "replace")
    selected = [(name, status) for name, status in TEST_ROW.findall(text)
                if name.startswith(filter_name)]
    summaries = [(int(a), int(b)) for a, b in SUMMARY.findall(text) if int(a) + int(b)]
    passed = sum(status == "ok" for _, status in selected)
    failed = sum(status == "FAILED" for _, status in selected)
    counts_match = bool(selected) and summaries == [(passed, failed)]
    if counts_match and code == 0 and not failed:
        return "PASS", selected
    if counts_match and code == 101 and failed:
        return "TEST_FAIL", selected
    return "RUNNER_FAIL", selected


def execute(task, repeat, variant, source, run_root, env, cargo, original_files):
    slot, task_id, attempt, manifest, entry, packet, digests, ids = task
    stem = f"{task_id}-{variant}-r{repeat}"
    file_name = f"{variant}.patch"
    patch = packet / file_name
    receipt = {"task_id": task_id, "attempt": attempt, "attempt_manifest_sha256": manifest,
               "variant": variant, "replicate": repeat, "patch_sha256": digests[file_name],
               "visible_sha256": digests["checks-visible.rs"], "public_request_sha256": digests["task-request.md"],
               "source_manifest_sha256": LOCKS[SOURCE_MANIFEST], "clean_source_root": str(source),
               "visible_filter": TEST_PREFIX[slot], "hidden_material_copied": False,
               "observer_contact": False, "formal_acceptance": False}
    if variant != "reference":
        receipt["candidate_action_id"] = ids[int(variant.rsplit("-", 1)[1])]

    for filename, raw in original_files.items():
        if (source / filename).read_bytes() != raw:
            raise ValueError("working source did not return to its clean state")
    # Verify and restrict the exact checked patch before applying it. The test
    # fragment is added only after the source patch, in the known test module.
    verify(patch, digests[file_name])
    code, numstat, stderr, _ = run(["git", "apply", "--numstat", "--", str(patch)], source)
    allowed = {"src/game_library.rs", "src/multi_source.rs"}
    patch_files = {line.rsplit("\t", 1)[-1] for line in numstat.decode().splitlines()}
    if code or not patch_files or not patch_files <= allowed:
        raise ValueError("patch escapes the permitted Trogue source files")
    git_controls = ("git", "-c", "core.autocrlf=false", "apply")
    logs = []
    receipt["outcome"] = "RUNNER_FAIL"
    try:
        for name in patch_files | {f"src/{entry}"}:
            (source / name).chmod(stat.S_IREAD | stat.S_IWRITE)
        for action in ("check", "apply"):
            command = [*git_controls]
            if action == "check":
                command.append("--check")
            command.extend(("--", str(patch)))
            code, stdout, stderr, ms = run(command, source)
            logs.extend([f"{action} exit={code}\n".encode(), stdout, stderr])
            receipt[f"patch_{action}_exit"] = code
            if code:
                return receipt

        test = packet / "checks-visible.rs"
        verify(test, digests[test.name])
        fragment = test.read_bytes()
        if slot == 1:
            fragment = (b"#[cfg(test)]\nmod e012_pc_famapi_visible {\n" + fragment + b"\n}\n")
        receipt["mounted_test_sha256"] = sha256(fragment).hexdigest()
        with (source / "src" / entry).open("ab") as stream:
            stream.write(b"\n" + fragment + b"\n")
        command = [str(cargo), "+1.97.1", "test", "--offline", "--locked",
                   "--workspace", TEST_PREFIX[slot], "--", "--test-threads=1"]
        code, stdout, stderr, ms = run(command, source, env, timeout=600)
        logs.extend([f"cargo exit={code}\n".encode(), stdout, stderr])
        status, tests = interpret(code, stdout, TEST_PREFIX[slot])
        receipt.update(outcome=status, cargo_exit=code, tests=tests, wall_ms=ms, command=command)
        return receipt
    finally:
        for name in patch_files | {f"src/{entry}"}:
            path = source / name
            path.write_bytes(original_files[name])
            if path.read_bytes() != original_files[name]:
                raise ValueError(f"could not restore source: {name}")
        path = run_root / "logs" / f"{stem}.log"
        with path.open("xb") as stream:
            stream.write(b"".join(logs))
        receipt.update(log_sha256=digest(path), log=str(path))
        path = run_root / "receipts" / f"{stem}.json"
        write_json(path, receipt)
        print(stem, receipt["outcome"], flush=True)


def main(args):
    if Path(args.run_id).name != args.run_id or not re.fullmatch(r"run-v\d+", args.run_id):
        raise ValueError("unsafe run ID")
    run_root = REVIEW / args.run_id
    run_root.mkdir()
    (run_root / "logs").mkdir()
    (run_root / "receipts").mkdir()
    for path, expected in LOCKS.items():
        verify(path, expected)
    runtime = next(rep for rep in json.loads(RUNTIME.read_bytes())["repositories"] if rep["repository_id"] == "repo_1")
    for binding in runtime["toolchain_binaries"].values():
        verify(Path(binding["path"]), binding["sha256"])
    cargo = Path(runtime["cargo_home"]) / "bin/cargo.exe"
    verify(cargo, runtime["proxy_sha256"]["cargo"])
    target = Path(runtime["cargo_target_dir"])
    if target.drive.upper() != "D:" or not target.is_dir():
        raise ValueError("pinned D target unavailable")
    env = os.environ.copy()
    for key in ("RUSTFLAGS", "CARGO_ENCODED_RUSTFLAGS", "RUSTC_WRAPPER"):
        env.pop(key, None)
    env.update(RUSTUP_HOME=runtime["rustup_home"], CARGO_HOME=runtime["cargo_home"],
               CARGO_TARGET_DIR=str(target), CARGO_NET_OFFLINE="true", CARGO_BUILD_JOBS="1")
    roots = [Path(path).resolve(strict=True) for path in args.copies]
    if len(set(roots)) != 2 or any(not p.is_relative_to(Path("C:/pc-rust")) for p in roots):
        raise ValueError("independent short-path copies required")
    receipts = []
    tasks = list(task_inputs())
    for repeat, source in enumerate(roots, 1):
        verify_copy(source, run_root / f"clean-r{repeat}-before.json")
        original = {f"src/{name}": (source / "src" / name).read_bytes()
                    for name in ("game_library.rs", "multi_source.rs")}
        for task in tasks:
            for variant in VARIANTS:
                receipts.append(execute(task, repeat, variant, source, run_root, env, cargo, original))
        verify_copy(source, run_root / f"clean-r{repeat}-after.json")
    pairs = {}
    for receipt in receipts:
        k = receipt["task_id"], receipt["variant"]
        pairs.setdefault(k, []).append(receipt)
    agreements = [len(items) == 2 and (items[0]["outcome"], items[0].get("tests")) ==
                  (items[1]["outcome"], items[1].get("tests")) for items in pairs.values()]
    summary = {"schema": "e012.pc.trogue-api-public-matrix.v1",
               "cell": "repo_1/PC/FAM_API", "scope": "task-specific visible test modules",
               "counts": dict(Counter(receipt["outcome"] for receipt in receipts)),
               "receipt_count": len(receipts), "pairs_matching": sum(agreements),
               "paired_variants": len(pairs),
               "reference_outcomes": [r["outcome"] for r in receipts if r["variant"] == "reference"],
               "formal_acceptance": False, "observer_contact": False, "hidden_material_copied": False}
    write_json(run_root / "summary.json", summary)
    print(json.dumps(summary), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run_id")
    parser.add_argument("copies", nargs=2)
    main(parser.parse_args())
