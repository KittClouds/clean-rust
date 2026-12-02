"""Verify and describe worker results after handle-pinned copying to trusted custody."""

from hashlib import sha256
from pathlib import Path
import stat

from stage5_relay import (
    CONFINEMENT_SHA256, RUNNER_SHA256, RelayDenied, VARIANTS, create_file, digest_file,
    encode_json, read_json,
)


def private_file(path, limit):
    info = path.lstat()
    if (not stat.S_ISREG(info.st_mode) or info.st_nlink != 1 or
            getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT or info.st_size > limit):
        raise RelayDenied("SEALED_FILE_SHAPE_MISMATCH")
    with path.open("rb") as stream:
        data = stream.read(limit + 1)
    if len(data) != info.st_size:
        raise RelayDenied("SEALED_FILE_SIZE_MISMATCH")
    return data


def worker_invocation(python, runtime, bundle, work, result, *, timeout_seconds):
    runner = runtime / "label_matrix.py"
    confinement = runtime / "run_confined_job.py"
    for path, expected in ((runner, RUNNER_SHA256), (confinement, CONFINEMENT_SHA256)):
        if sha256(private_file(path, 1024 * 1024)).hexdigest() != expected:
            raise RelayDenied("WORKER_SOURCE_DIGEST_MISMATCH")
    binding = bundle / "relay-binding.json"
    work_path, matrix_path = work / "matrix-work", result / "matrix-output"
    argv = [
        str(python), "-I", "-B", str(confinement), "--cwd", str(work),
        "--timeout-seconds", str(timeout_seconds), "--max-processes", "64",
        "--max-job-memory-mb", "4096", "--log", str(result / "matrix-runner.log"),
        "--receipt", str(result / "matrix-job-receipt.json"), "--",
        str(python), "-I", "-B", str(runner), str(binding), str(bundle), str(work_path), str(matrix_path),
    ]
    return argv


def _check_result(result):
    if set(result) != {"outcome", "tests", "exit_code", "elapsed_ms"}:
        raise RelayDenied("INVALID_MATRIX_CHECK_SCHEMA")
    if (
        type(result["elapsed_ms"]) is not int or result["elapsed_ms"] < 0 or
        type(result["exit_code"]) is not int or
        (result["outcome"], result["exit_code"]) not in (("PASS", 0), ("TEST_FAIL", 101)) or
        type(result["tests"]) is not list or not result["tests"]
    ):
        raise RelayDenied("INVALID_MATRIX_CHECK_VALUE")
    names = set()
    for item in result["tests"]:
        if (
            type(item) is not list or len(item) != 2 or type(item[0]) is not str or
            not item[0] or item[0] in names or item[1] not in ("ok", "FAILED")
        ):
            raise RelayDenied("INVALID_MATRIX_TEST_VALUE")
        names.add(item[0])
    if any(item[1] == "FAILED" for item in result["tests"]) != (result["outcome"] == "TEST_FAIL"):
        raise RelayDenied("INCONSISTENT_MATRIX_TEST_STATUS")
    return result["outcome"], result["exit_code"], result["tests"]


def verify_matrix(matrix, tasks):
    if set(matrix) != {"schema", "tasks", "derived_valid_sets"} or matrix["schema"] != "e012.pc.stage5-label-matrix.v1":
        raise RelayDenied("MATRIX_SCHEMA_MISMATCH")
    identifiers = {task["task_id"] for task in tasks}
    if not len(tasks) == len(identifiers) == 4 or set(matrix["tasks"]) != identifiers:
        raise RelayDenied("MATRIX_TASK_SET_MISMATCH")
    derived, total_checks = {}, 0
    for task in tasks:
        task_id = task["task_id"]
        variants = matrix["tasks"][task_id]
        if set(variants) != set(VARIANTS):
            raise RelayDenied("MATRIX_VARIANT_SET_MISMATCH")
        derived[task_id] = []
        for index, variant in enumerate(VARIANTS):
            repeats = variants[variant]
            if type(repeats) is not list or len(repeats) != 2:
                raise RelayDenied("MATRIX_REPEAT_COUNT_MISMATCH")
            if any(set(repeat) != {"visible", "hidden"} for repeat in repeats):
                raise RelayDenied("MATRIX_CHECK_SET_MISMATCH")
            outcomes = []
            for check in ("visible", "hidden"):
                left, right = (_check_result(repeat[check]) for repeat in repeats)
                if left != right:
                    raise RelayDenied("MATRIX_REPEAT_DISAGREEMENT")
                outcomes.append(left[0])
                total_checks += 2
            if index == 0 and outcomes != ["PASS", "PASS"]:
                raise RelayDenied("MATRIX_REFERENCE_FAILED")
            if outcomes == ["TEST_FAIL", "PASS"]:
                raise RelayDenied("MATRIX_VISIBLE_ONLY_FAILURE")
            if index and outcomes == ["PASS", "PASS"]:
                derived[task_id].append(task["action_ids_by_producer_ordinal"][index - 1])
    if any(type(item) is not int for items in matrix["derived_valid_sets"].values() for item in items):
        raise RelayDenied("MATRIX_DERIVED_SET_TYPE_MISMATCH")
    if derived != matrix["derived_valid_sets"]:
        raise RelayDenied("MATRIX_DERIVED_SET_MISMATCH")
    return total_checks, derived


def seal_worker_result(sealed, binding_path, expected_argv, exposures, *, synthetic, run_id):
    """Create a result receipt only in relay custody after strict validation."""
    job_path, matrix_path = sealed / "matrix-job-receipt.json", sealed / "label-matrix.json"
    binding_bytes = private_file(binding_path, 1024 * 1024)
    task_binding = read_json(binding_bytes)
    job_bytes = private_file(job_path, 1024 * 1024)
    job = read_json(job_bytes)
    verify_job(job, expected_argv)
    matrix_bytes = private_file(matrix_path, 4 * 1024 * 1024)
    count, derived = verify_matrix(read_json(matrix_bytes), task_binding["tasks"])
    artifacts = {
        "matrix-job-receipt.json": sha256(job_bytes).hexdigest(),
        "label-matrix.json": sha256(matrix_bytes).hexdigest(),
    }
    log_path = sealed / "matrix-runner.log"
    if log_path.exists():
        artifacts["matrix-runner.log"] = sha256(private_file(log_path, 4 * 1024 * 1024)).hexdigest()
    receipt = {
        "schema": "e012.pc.stage5-relay-receipt.v1", "run_id": run_id,
        "scope": "synthetic" if synthetic else "production",
        "status": "SYNTHETIC_EXECUTION_VERIFIED" if synthetic else "PROTECTED_EXECUTION_VERIFIED",
        "binding_sha256": sha256(binding_bytes).hexdigest(), "artifacts_sha256": artifacts,
        "exposures": exposures, "checks_verified": count, "tasks_verified": len(derived),
        "worker_cleaned_up": True,
    }
    create_file(sealed / "relay-receipt.json", encode_json(receipt))
    return receipt


def verify_job(job, expected_argv):
    limits, accounting = job["limits"], job["accounting"]
    for value in (
        job["elapsed_ms"], job["root_pid"], limits["max_processes"], limits["max_job_memory_mb"],
        *(accounting[key] for key in (
            "total_processes", "active_processes_before_cleanup", "active_processes_after_cleanup",
            "total_terminated_processes", "peak_process_memory_bytes", "peak_job_memory_bytes",
        )),
    ):
        if type(value) is not int or value < 0:
            raise RelayDenied("INVALID_CONFINEMENT_RECEIPT_COUNTER")
    if (
        job["schema"] != "e012.pc.stage5-job-receipt.v1" or job["command"] != expected_argv[17:] or
        job["cwd"] != str(Path(expected_argv[5]).resolve()) or type(job["exit_code"]) is not int or
        job["exit_code"] != 0 or job["timed_out"] is not False or
        job["root_pid"] < 1 or limits["kill_on_job_close"] is not True or
        type(limits["timeout_seconds"]) not in (int, float) or limits["timeout_seconds"] != int(expected_argv[7]) or
        limits["max_processes"] != 64 or limits["max_job_memory_mb"] != 4096 or
        limits["max_process_memory_mb"] is not None or
        accounting["active_processes_after_cleanup"] != 0 or accounting["total_processes"] < 1 or
        accounting["peak_job_memory_bytes"] > 4096 * 1024 * 1024 or
        accounting["peak_process_memory_bytes"] > accounting["peak_job_memory_bytes"]
    ):
        raise RelayDenied("INVALID_OR_FAILED_CONFINEMENT_RECEIPT")
