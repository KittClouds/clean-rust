"""Run the four Trogue error-handling packets in two qualified clean copies."""

import argparse
from collections import Counter
import json
import os
from pathlib import Path
import re
import stat

from build_successors import PACKETS, SOURCE_MANIFEST
from prepare_error_cell import ATTEMPT, GIT, PLANS, REVIEW
from repair_patch_context import PATCHES, PUBLIC_FILES
from run_public_matrix import LOCKS, RUNTIME, digest, interpret, run, verify, verify_copy, write_json


PREPARATION = REVIEW / "public-preparation-v01.json"
PREPARATION_SHA = "13163a46c141c13db339ca826c944201ff0b0325f637cd9e4f509f712bb63b95"
MOUNT = Path("tests/e012_visible.rs")


def toolchain():
    for path, expected in LOCKS.items():
        verify(path, expected)
    runtime = next(item for item in json.loads(RUNTIME.read_bytes())["repositories"]
                   if item["repository_id"] == "repo_1")
    for binding in runtime["toolchain_binaries"].values():
        verify(Path(binding["path"]), binding["sha256"])
    cargo = Path(runtime["cargo_home"]) / "bin/cargo.exe"
    verify(cargo, runtime["proxy_sha256"]["cargo"])
    target = Path(runtime["cargo_target_dir"])
    if target.drive.upper() != "D:" or not target.is_dir():
        raise ValueError("pinned compilation target is unavailable")
    env = os.environ.copy()
    for key in ("RUSTFLAGS", "CARGO_ENCODED_RUSTFLAGS", "RUSTC_WRAPPER"):
        env.pop(key, None)
    env.update(RUSTUP_HOME=runtime["rustup_home"], CARGO_HOME=runtime["cargo_home"],
               CARGO_TARGET_DIR=str(target), CARGO_NET_OFFLINE="true", CARGO_BUILD_JOBS="1")
    return cargo, env


def tasks():
    verify(PREPARATION, PREPARATION_SHA)
    prepared = json.loads(PREPARATION.read_bytes())
    for (task_id, source, selector), task in zip(PLANS, prepared["tasks"], strict=True):
        packet = PACKETS / task_id / "authoring" / "drafts" / ATTEMPT
        manifest = packet / "attempt-manifest.json"
        if task_id != task["task"] or Path(task["attempt_path"]) != packet:
            raise ValueError("prepared task does not match the frozen slot")
        verify(manifest, task["attempt_sha256"])
        binding = json.loads(manifest.read_bytes())
        for filename in PUBLIC_FILES:
            verify(packet / filename, binding["files_sha256"][filename])
        yield task_id, source, selector, packet, task["attempt_sha256"], binding


def execute(cargo, env, root, repeat, task, filename, output):
    task_id, source_file, selector, packet, manifest_sha, binding = task
    patch = packet / filename
    visible = packet / "checks-visible.rs"
    mounted = root / MOUNT
    source = root / source_file
    variant = patch.stem
    stem = f"{task_id}-{variant}-r{repeat}"
    log = output / "logs" / f"{stem}.log"
    checksums = binding["files_sha256"]
    verify(patch, checksums[filename])
    verify(visible, checksums[visible.name])
    verify(source, binding["source_file_sha256"][source_file])
    if mounted.exists():
        raise FileExistsError(mounted)
    original = source.read_bytes()
    perms = source.stat().st_mode
    receipt = {"task_id": task_id, "attempt": ATTEMPT, "attempt_manifest_sha256": manifest_sha,
               "variant": variant, "replicate": repeat, "patch_sha256": checksums[filename],
               "visible_sha256": checksums[visible.name], "public_request_sha256": checksums["task-request.md"],
               "source_manifest_sha256": LOCKS[SOURCE_MANIFEST], "clean_source_root": str(root),
               "visible_filter": selector, "outcome": "RUNNER_FAIL", "hidden_material_copied": False,
               "observer_contact": False, "formal_acceptance": False}
    if variant != "reference":
        ordinal = int(variant.rsplit("-", 1)[1])
        receipt["candidate_action_id"] = binding["candidate_action_ids_by_producer_ordinal"][ordinal]
    mutation_started = False
    made_directory = False
    made_mount = False
    with log.open("xb") as stream:
        try:
            code, stats, errors, _ = run([*GIT, "--numstat", "--", str(patch)], root)
            if code or [line.rsplit(b"\t", 1)[-1].decode() for line in stats.splitlines()] != [source_file]:
                stream.write(errors)
                raise ValueError("patch escapes its bound source file")
            for action in ("check", "apply"):
                command = [*GIT, *(("--check",) if action == "check" else ()), "--", str(patch)]
                if action == "apply":
                    mutation_started = True
                    source.chmod(stat.S_IREAD | stat.S_IWRITE)
                code, stdout, stderr, elapsed = run(command, root)
                stream.write(f"{action} exit={code} elapsed_ms={elapsed}\n".encode() + stdout + stderr)
                receipt[f"patch_{action}_exit"] = code
                if code:
                    return receipt
            if not mounted.parent.exists():
                mounted.parent.mkdir()
                made_directory = True
            with mounted.open("xb") as mount:
                made_mount = True
                mount.write(visible.read_bytes())
            verify(mounted, checksums[visible.name])
            command = [str(cargo), "+1.97.1", "test", "--offline", "--locked", "--test", "e012_visible",
                       selector, "--", "--exact", "--test-threads=1"]
            code, stdout, stderr, elapsed = run(command, root, env, timeout=900)
            stream.write(f"cargo exit={code} elapsed_ms={elapsed}\n".encode() + stdout + stderr)
            outcome, selected = interpret(code, stdout, selector)
            receipt.update(outcome=outcome, cargo_exit=code, tests=selected, wall_ms=elapsed, command=command)
            return receipt
        finally:
            if made_mount:
                mounted.unlink()
            if made_directory:
                mounted.parent.rmdir()
            if mutation_started:
                source.write_bytes(original)
                source.chmod(perms)
                verify(source, binding["source_file_sha256"][source_file])
            stream.flush()
            receipt.update(log=str(log), log_sha256=digest(log))
            write_json(output / "receipts" / f"{stem}.json", receipt)
            print(stem, receipt["outcome"], flush=True)


def main(run_id, roots):
    if not re.fullmatch(r"public-run-v\d+", run_id):
        raise ValueError("invalid run identity")
    roots = [path.resolve(strict=True) for path in roots]
    if len(set(roots)) != 2 or any(not root.is_relative_to(Path("C:/pc-rust")) for root in roots):
        raise ValueError("two independent short-path clean copies required")
    cargo, env = toolchain()
    work = list(tasks())
    output = REVIEW / run_id
    output.mkdir()
    (output / "logs").mkdir()
    (output / "receipts").mkdir()
    receipts = []
    for repeat, root in enumerate(roots, start=1):
        verify_copy(root, output / f"clean-r{repeat}-before.json")
        for task in work:
            for patch in PATCHES:
                receipts.append(execute(cargo, env, root, repeat, task, patch, output))
        verify_copy(root, output / f"clean-r{repeat}-after.json")
    pairs = zip(receipts[:20], receipts[20:], strict=True)
    matches = sum((a["task_id"], a["variant"], a["outcome"], a.get("tests"))
                  == (b["task_id"], b["variant"], b["outcome"], b.get("tests")) for a, b in pairs)
    counts = dict(Counter(receipt["outcome"] for receipt in receipts))
    refs = [r["outcome"] for r in receipts if r["variant"] == "reference"]
    summary = {"schema": "e012.pc.trogue-error-public-matrix.v1", "cell": "repo_1/PC/FAM_ERROR",
               "preparation_sha256": PREPARATION_SHA, "runner_sha256": digest(Path(__file__)),
               "runtime_sha256": LOCKS[RUNTIME], "receipt_count": len(receipts),
               "counts": counts, "pairs_matching": matches, "reference_outcomes": refs,
               "receipt_sha256": {path.name: digest(path) for path in (output / "receipts").iterdir()},
               "source_copy_receipt_sha256": {path.name: digest(path) for path in output.glob("clean-r*.json")},
               "formal_acceptance": False, "observer_contact": False, "hidden_material_copied": False}
    path = output / "summary.json"
    write_json(path, summary)
    print(path, digest(path), counts, f"pairs={matches}", f"references={refs}", flush=True)
    return 0 if matches == 20 and refs == ["PASS"] * 8 and "RUNNER_FAIL" not in counts else 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run_id")
    parser.add_argument("copies", nargs=2, type=Path)
    args = parser.parse_args()
    raise SystemExit(main(args.run_id, args.copies))
