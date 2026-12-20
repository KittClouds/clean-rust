"""Execute a Chief-bound E012 Stage 5 matrix on gateway-delivered inputs."""

from collections import defaultdict
from hashlib import file_digest
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time


SUMMARY = re.compile(r"test result: (ok|FAILED)\. (\d+) passed; (\d+) failed; (\d+) ignored; (\d+) measured; (\d+) filtered out")
TEST = re.compile(r"^test (.+) \.\.\. (ok|FAILED)\s*$", re.MULTILINE)
VARIANTS = ("reference", *(f"candidate-ordinal-{i}" for i in range(4)))
INHERITED_ENV = ("SystemRoot", "WINDIR", "SYSTEMDRIVE", "ComSpec", "Path", "PATHEXT",
                 "LIB", "LIBPATH", "INCLUDE", "VSINSTALLDIR", "VCToolsInstallDir",
                 "WindowsSdkDir", "WindowsSDKVersion", "UniversalCRTSdkDir", "UCRTVersion")


def classify(returncode, log):
    summary = SUMMARY.findall(log)
    cases = sorted(TEST.findall(log))
    if len(summary) != 1:
        return "RUNNER_FAIL", cases
    state, passed, failed, ignored, measured, filtered = summary[0]
    passed, failed = int(passed), int(failed)
    if (any(map(int, (ignored, measured, filtered))) or passed + failed == 0
            or len({name for name, _ in cases}) != len(cases)
            or sum(status == "ok" for _, status in cases) != passed
            or sum(status == "FAILED" for _, status in cases) != failed):
        return "RUNNER_FAIL", cases
    if returncode == 0 and state == "ok" and failed == 0:
        return "PASS", cases
    if returncode == 101 and state == "FAILED" and failed:
        return "TEST_FAIL", cases
    return "RUNNER_FAIL", cases


def checked_file(record, root):
    path = Path(record["path"])
    if path.is_symlink() or not path.resolve(strict=True).is_relative_to(root):
        raise ValueError("input outside its delivered root")
    with path.open("rb") as stream:
        digest = file_digest(stream, "sha256").hexdigest()
    if digest != record["sha256"]:
        raise ValueError("delivered input identity mismatch")
    return path


def invoke(argv, cwd, env, timeout, log_path):
    start = time.monotonic()
    with log_path.open("xb") as stream:
        run = subprocess.run(argv, cwd=cwd, env=env, stdout=stream,
                             stderr=subprocess.STDOUT, timeout=timeout, check=False)
    return run.returncode, round(1000 * (time.monotonic() - start))


def run_matrix(spec, inputs, work, output):
    if spec["schema"] != "e012.pc.stage5-execution-input.v1" or len(spec["tasks"]) != 4:
        raise ValueError("invalid first-cell execution input")
    tools = spec["tools"]
    source = Path(spec["source"])
    verifier = checked_file(spec["source_verifier"], inputs)
    tree_manifest = checked_file(spec["source_manifest"], inputs)
    if work.exists() or output.exists():
        raise FileExistsError("execution destination already exists")
    if work.is_relative_to(output) or output.is_relative_to(work):
        raise ValueError("overlapping work and output")

    bound = []
    task_ids = set()
    for task in spec["tasks"]:
        task_id = task["task_id"]
        ids = task["action_ids_by_producer_ordinal"]
        if (not re.fullmatch(r"[a-f0-9]{32}", task_id) or task_id in task_ids
                or len(ids) != 4 or len(set(ids)) != 4
                or set(task["patches"]) != set(VARIANTS)):
            raise ValueError("invalid task or candidate inventory")
        task_ids.add(task_id)
        bound.append((task_id, ids,
                      {key: checked_file(task["patches"][key], inputs) for key in VARIANTS},
                      {key: checked_file(task[key], inputs) for key in ("visible", "hidden")}))

    work.mkdir()
    output.mkdir()
    result = defaultdict(lambda: defaultdict(list))
    for task_id, ids, patches, checks in bound:
        for variant, patch in patches.items():
            for repeat in (1, 2):
                stem = f"{task_id}-{variant}-r{repeat}"
                logs = output / stem
                logs.mkdir()
                checkout = work / stem / "source"
                shutil.copytree(source, checkout)
                temp = work / stem / "temp"
                temp.mkdir()
                env = {key: os.environ[key] for key in INHERITED_ENV if key in os.environ}
                env.update(RUSTUP_HOME=spec["rustup_home"], CARGO_HOME=spec["cargo_home"],
                           CARGO_TARGET_DIR=str(work / f"target-r{repeat}"),
                           CARGO_BUILD_JOBS="1", TEMP=str(temp), TMP=str(temp))
                preflight = [
                    ("source", [tools["python"], "-I", "-B", str(verifier),
                                str(tree_manifest), str(checkout)]),
                    ("apply-check", [tools["git"], "apply", "--check", str(patch)]),
                    ("apply", [tools["git"], "apply", str(patch)]),
                ]
                for name, command in preflight:
                    status, _ = invoke(command, checkout, env, spec["command_timeout_seconds"],
                                       logs / f"{name}.log")
                    if status != 0:
                        raise RuntimeError(f"source or patch failure: {stem}/{name}")

                tests = checkout / "tests"
                tests.mkdir(exist_ok=True)
                outcomes = {}
                for check, check_source in checks.items():
                    target = tests / f"{check}.rs"
                    with target.open("xb") as stream, check_source.open("rb") as check_body:
                        shutil.copyfileobj(check_body, stream)
                    check_log = logs / f"{check}.log"
                    command = [tools["cargo"], "+1.98.1", "test", "--offline", "--locked",
                               "--test", check]
                    status, elapsed = invoke(command, checkout, env, spec["command_timeout_seconds"],
                                             check_log)
                    state, cases = classify(status, check_log.read_text(encoding="utf-8", errors="replace"))
                    outcomes[check] = {"outcome": state, "tests": cases,
                                       "exit_code": status, "elapsed_ms": elapsed}
                    if state == "RUNNER_FAIL":
                        raise RuntimeError(f"check runner failure: {stem}/{check}")
                result[task_id][variant].append(outcomes)

    accepted = {}
    for task_id, ids, _, _ in bound:
        outcomes = result[task_id]
        for runs in outcomes.values():
            for check in ("visible", "hidden"):
                if any(runs[0][check][key] != runs[1][check][key] for key in ("outcome", "tests", "exit_code")):
                    raise RuntimeError("two-copy outcome mismatch")
        for check in ("visible", "hidden"):
            if outcomes["reference"][0][check]["outcome"] != "PASS":
                raise RuntimeError("reference check failed")
        # A visible failure alone cannot satisfy the frozen distractor rule.
        invalid_visible_only = [
            i for i, variant in enumerate(VARIANTS[1:])
            if outcomes[variant][0]["visible"]["outcome"] != "PASS"
            and outcomes[variant][0]["hidden"]["outcome"] == "PASS"
        ]
        if invalid_visible_only:
            raise RuntimeError("candidate failed visible checks without a hidden failure")
        accepted[task_id] = [
            ids[i] for i, variant in enumerate(VARIANTS[1:])
            if all(outcomes[variant][0][check]["outcome"] == "PASS" for check in ("visible", "hidden"))
        ]
    with (output / "label-matrix.json").open("x", encoding="utf-8") as stream:
        json.dump({"schema": "e012.pc.stage5-label-matrix.v1", "tasks": result,
                   "derived_valid_sets": accepted}, stream, indent=2)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binding", type=Path)
    parser.add_argument("input_root", type=Path)
    parser.add_argument("work_root", type=Path)
    parser.add_argument("protected_output_root", type=Path)
    args = parser.parse_args()
    try:
        run_matrix(json.loads(args.binding.read_bytes()), args.input_root.resolve(strict=True),
                   args.work_root.resolve(), args.protected_output_root.resolve())
    except (RuntimeError, ValueError, OSError, subprocess.TimeoutExpired):
        print("Stage 5 stopped; see the protected logs.", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
