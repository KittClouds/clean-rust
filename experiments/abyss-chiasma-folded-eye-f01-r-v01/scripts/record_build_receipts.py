import hashlib
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TARGET = Path(r"D:\abyss-chiasma-folded-eye-f01-r-target")

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def latest_run(prefix):
    paths = sorted((ROOT / "resource" / "runs").glob(f"{prefix}*/"))
    if not paths:
        raise FileNotFoundError(prefix)
    run = paths[-1]
    rows = [json.loads(line) for line in (ROOT / "resource" / "USAGE-LEDGER-V01.jsonl").read_text(encoding="utf-8").splitlines()]
    debit = next(row for row in rows if row.get("run_id") == run.name)
    return run, debit

def write_json(path, value):
    path.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n", encoding="utf-8")

def main():
    source_files = [ROOT / "Cargo.toml", ROOT / "Cargo.lock", *sorted((ROOT / "src").rglob("*.rs"))]
    source_rows = [{"path": str(p.relative_to(ROOT)).replace("\\", "/"), "bytes": p.stat().st_size, "sha256": digest(p)} for p in source_files]
    canonical = "".join(f"{r['path']}\0{r['sha256']}\0" for r in source_rows).encode("utf-8")
    source_manifest = {
        "schema": "CHIASMA-F01R-SOURCE-BUILD-INPUT-MANIFEST-V01",
        "campaign": "abyss-chiasma-folded-eye-f01-r-v01",
        "source_files": source_rows,
        "canonical_source_set_sha256": hashlib.sha256(canonical).hexdigest(),
        "dependency_policy": "stdlib-only; Cargo.lock is present and all builds used --locked --offline",
        "safe_rust": "#![forbid(unsafe_code)]"
    }
    write_json(ROOT / "results" / "SOURCE-BUILD-INPUT-MANIFEST-V01.json", source_manifest)

    build_run, build_debit = latest_run("final-release-binaries-v01-")
    binary_rows = []
    for name in ("f01r-native.exe", "f01r-economics.exe"):
        path = TARGET / "release" / name
        binary_rows.append({"path": str(path), "bytes": path.stat().st_size, "sha256": digest(path)})
    build_stdout = build_run / "stdout.log"
    build_stderr = build_run / "stderr.log"
    release_receipt = {
        "schema": "CHIASMA-F01R-RELEASE-BINARY-RECEIPT-V01",
        "build_run_id": build_debit["run_id"], "exit_code": build_debit["exit_code"],
        "cargo_arguments": build_debit["arguments"], "target_directory": str(TARGET),
        "source_set_sha256": source_manifest["canonical_source_set_sha256"],
        "binaries": binary_rows,
        "build_stdout_sha256": digest(build_stdout), "build_stderr_sha256": digest(build_stderr),
        "resource": {"cpu_debit_seconds": build_debit["conservative_cpu_debit_seconds"], "wall_debit_seconds": build_debit["conservative_wall_debit_seconds"], "peak_rss_bytes": build_debit["peak_rss_bytes"]}
    }
    write_json(ROOT / "results" / "RELEASE-BINARY-RECEIPT-V01.json", release_receipt)

    test_run, test_debit = latest_run("native-arithmetic-boundary-controls-v01-")
    test_stdout = (test_run / "stdout.log").read_text(encoding="utf-8")
    results = re.findall(r"test result: ok\. (\d+) passed; (\d+) failed; (\d+) ignored", test_stdout)
    passed = sum(int(x[0]) for x in results)
    failed = sum(int(x[1]) for x in results)
    if failed or passed != 18:
        raise AssertionError(f"unexpected final test count: passed={passed} failed={failed}")
    verification_receipt = {
        "schema": "CHIASMA-F01R-NATIVE-VERIFICATION-RECEIPT-V01",
        "run_id": test_debit["run_id"], "exit_code": test_debit["exit_code"],
        "command": test_debit["arguments"], "tests_passed": passed, "tests_failed": failed,
        "stdout_sha256": digest(test_run / "stdout.log"), "stderr_sha256": digest(test_run / "stderr.log"),
        "resource": {"cpu_debit_seconds": test_debit["conservative_cpu_debit_seconds"], "wall_debit_seconds": test_debit["conservative_wall_debit_seconds"], "peak_rss_bytes": test_debit["peak_rss_bytes"]},
        "qualification": "HOLD"
    }
    write_json(ROOT / "results" / "NATIVE-VERIFICATION-RECEIPT-V01.json", verification_receipt)
    print(json.dumps({"source_set_sha256": source_manifest["canonical_source_set_sha256"], "test_count": passed, "binary_count": len(binary_rows)}, sort_keys=True))

if __name__ == "__main__":
    main()
