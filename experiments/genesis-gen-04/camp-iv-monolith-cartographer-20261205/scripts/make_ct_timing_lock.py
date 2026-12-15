#!/usr/bin/env python3
"""Create the one-shot pre-timing identity lock for Cartographer CT0/CT1."""

from __future__ import annotations

import hashlib
import json
import os
import platform
import subprocess
from datetime import datetime, timezone
from pathlib import Path

CAMPAIGN = Path(r"C:\code land\clean-rust\experiments\genesis-gen-04\camp-iv-monolith-cartographer-20261205")
REPO = Path(r"C:\code land\clean-rust")
Q0 = REPO / "experiments/genesis-gen-04/camp-iv-monolith-quicksilver-20261204"
CT0 = CAMPAIGN / "source-ct0-reference"
CT1 = CAMPAIGN / "source-ct1-candidate"
OUT = Path(r"D:\genesis-monolith-cartographer-20261205\output")
BIN = OUT / "bin"
LOCK = CAMPAIGN / "receipts/CT-05-TIMING-LOCK-V01.json"


def sha_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def row(path: Path, relative: str) -> dict[str, object]:
    return {"path": relative.replace("\\", "/"), "bytes": path.stat().st_size, "sha256": sha_file(path)}


def rows_hash(rows: list[dict[str, object]]) -> str:
    payload = "".join(f"{r['path']}\0{r['bytes']}\0{r['sha256']}\n" for r in sorted(rows, key=lambda item: str(item["path"]).casefold()))
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def ordered_rows_hash(rows: list[dict[str, object]]) -> str:
    payload = "".join(f"{r['path']}\0{r['bytes']}\0{r['sha256']}\n" for r in rows)
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def project_rows(root: Path) -> list[dict[str, object]]:
    files: list[Path] = []
    for directory in ("src", "tests", "scripts"):
        parent = root / directory
        if parent.exists():
            files.extend(path for path in parent.rglob("*") if path.is_file())
    files.extend(root / name for name in ("Cargo.toml", "Cargo.lock", "build.rs") if (root / name).is_file())
    files = sorted(set(files), key=lambda path: path.relative_to(root).as_posix().casefold())
    return [row(path, path.relative_to(root).as_posix()) for path in files]


def external_path(relative: str) -> Path:
    if relative.startswith("external/neon-standalone/package/"):
        return REPO / "experiments/neon-standalone/crates/neon_lexical_substrate" / relative.removeprefix("external/neon-standalone/package/")
    if relative == "external/neon-standalone/workspace/Cargo.toml":
        return REPO / "experiments/neon-standalone/Cargo.toml"
    if relative.startswith("external/phoenix-native/package/"):
        return REPO / "phoenix-native/crates/phoenix-lexical-qps" / relative.removeprefix("external/phoenix-native/package/")
    if relative == "external/phoenix-native/workspace/Cargo.toml":
        return REPO / "phoenix-native/Cargo.toml"
    raise ValueError(f"unrecognized external build input: {relative}")


def binary(name: str) -> dict[str, object]:
    path = BIN / name
    if not path.is_file():
        raise FileNotFoundError(path)
    return {"path": str(path), "bytes": path.stat().st_size, "sha256": sha_file(path)}


def command_version(*command: str) -> str:
    result = subprocess.run(command, check=True, capture_output=True, text=True)
    return result.stdout.strip()


def output_names() -> list[str]:
    names: list[str] = []
    orders = {1: ("ct0", "ct1"), 2: ("ct1", "ct0"), 3: ("ct0", "ct1"),
              4: ("ct1", "ct0"), 5: ("ct0", "ct1"), 6: ("ct1", "ct0")}
    for workload in ("scale100k", "longprose"):
        for block, order in orders.items():
            for arm in order:
                stem = f"b{block:02d}-{arm}"
                names.extend((f"timing/{workload}/{stem}.json", f"timing/logs/{workload}-{stem}.log"))
    return names


def main() -> None:
    if LOCK.exists():
        raise SystemExit(f"refusing to overwrite existing timing lock: {LOCK}")

    source_manifest_path = Q0 / "QS-SOURCE-MANIFEST-V01.json"
    executable_manifest_path = Q0 / "evidence/bin/QS-EXECUTABLE-MANIFEST-V01.json"
    source_manifest = json.loads(source_manifest_path.read_text(encoding="utf-8"))
    executable_manifest = json.loads(executable_manifest_path.read_text(encoding="utf-8"))

    q0_rows = []
    for item in source_manifest["source_files"]:
        path = Q0 / Path(str(item["path"]))
        actual = row(path, str(item["path"]))
        if actual != item:
            raise SystemExit(f"Q0 frozen source mismatch: {item['path']}")
        q0_rows.append(actual)
    q0_tree_hash = rows_hash(q0_rows)
    if q0_tree_hash != source_manifest["source_tree_sha256"]:
        raise SystemExit("Q0 source tree does not match its frozen manifest")

    dependency_rows = []
    for item in source_manifest["external_build_dependencies"]:
        path = external_path(str(item["path"]))
        actual = row(path, str(item["path"]))
        if actual != item:
            raise SystemExit(f"external build input mismatch: {item['path']}")
        dependency_rows.append(actual)
    if ordered_rows_hash(dependency_rows) != source_manifest["dependency_tree_sha256"]:
        raise SystemExit("external build inputs do not match the frozen manifest")
    ct0_rows = project_rows(CT0)
    ct1_rows = project_rows(CT1)
    if not ct0_rows or not ct1_rows:
        raise SystemExit("selected source tree is empty")

    sections = REPO / "experiments/genesis-gen-04/gen-engine/fob-v4/bench-dev/LONGPROSE_DEV_V01_SECTIONS.json"
    queries = REPO / "experiments/genesis-gen-04/gen-engine/fob-v4/bench-dev/LONGPROSE_DEV_V01_SMOKE_QUERIES.json"
    if sha_file(sections) != "4532a494f87fef21a7825fae0bd2ee3534796f3d798325ff350d7dde0c8356cb":
        raise SystemExit("LONGPROSE section fixture identity mismatch")
    if sha_file(queries) != "cfcdd2491f33e6236080a90d9fe4b235b36be9fd82f2c980a03b9d20d708218c":
        raise SystemExit("LONGPROSE query fixture identity mismatch")

    reserved = output_names()
    existing = [name for name in reserved if (OUT / name).exists()]
    if existing:
        raise SystemExit(f"clean timing outputs already exist: {existing}")

    access_summary = OUT / "ct01-access-anatomy-summary.json"
    ct0_anatomy = OUT / "ct0-scale100k-anatomy.json"
    ct1_anatomy = OUT / "ct1-scale100k-anatomy.json"
    ct0_memory = json.loads(ct0_anatomy.read_text(encoding="utf-8"))
    ct1_memory = json.loads(ct1_anatomy.read_text(encoding="utf-8"))
    ledger_path = OUT / "supervisor-ledger.jsonl"
    ledger_rows = [json.loads(line) for line in ledger_path.read_text(encoding="utf-8").splitlines() if line.strip()]
    supervised_before_timing = float(ledger_rows[-1]["cumulative_seconds_after"])
    for report in (ct0_memory, ct1_memory):
        atlas = report["exact_information_atlas"]
        for stream in (atlas["postings"]["ordered_stream"], atlas["occurrences"]["ordered_stream"]):
            if not stream["exact_match"] or stream["mismatch_count"] != 0:
                raise SystemExit("ordered reference stream comparison is not exact")

    binaries = {
        "CT0_scale100k": binary("ct0-alchemist-query-bench.exe"),
        "CT0_longprose": binary("ct0-qs-longprose-bench.exe"),
        "CT0_golden_verifier": binary("ct0-gen-golden.exe"),
        "CT1_scale100k": binary("ct1-alchemist-query-bench.exe"),
        "CT1_longprose": binary("ct1-qs-longprose-bench.exe"),
        "CT1_golden_verifier": binary("ct1-gen-golden.exe"),
        "CT0_allocator_census": binary("ct0-idx-anatomy.exe"),
        "CT1_allocator_census": binary("ct1-idx-anatomy.exe"),
    }

    lock = {
        "schema": "genesis.monolith.cartographer-pre-timing-lock/v1",
        "classification": "developmental_identity_and_clean_output_freeze",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "directive": {"id": "MONOLITH-IV-G3B-CARTOGRAPHER-V01", "sha256": "138b4722a368a8a21cdc3c7880922fa9f700e05bdb67b55c707b2ea80a373bc1"},
        "protocol": {
            "foundation_preflight_path": str(CAMPAIGN / "CT-00-FOUNDATION-PREFLIGHT-V01.md"),
            "foundation_preflight_sha256": sha_file(CAMPAIGN / "CT-00-FOUNDATION-PREFLIGHT-V01.md"),
            "base_path": str(CAMPAIGN / "CT-05-TIMING-PROTOCOL-V01.md"),
            "base_sha256": sha_file(CAMPAIGN / "CT-05-TIMING-PROTOCOL-V01.md"),
            "addendum_path": str(CAMPAIGN / "CT-05-TIMING-PROTOCOL-ADDENDUM-V01.md"),
            "addendum_sha256": sha_file(CAMPAIGN / "CT-05-TIMING-PROTOCOL-ADDENDUM-V01.md"),
        },
        "lineage": {
            "Q0_source_manifest": {"path": str(source_manifest_path), "sha256": sha_file(source_manifest_path), "declared_tree_sha256": source_manifest["source_tree_sha256"], "verified_tree_sha256": q0_tree_hash},
            "Q0_executable_manifest": {"path": str(executable_manifest_path), "sha256": sha_file(executable_manifest_path)},
            "Q0_lock_sha256": sha_file(Q0 / "Cargo.lock"),
            "external_dependency_tree_sha256": source_manifest["dependency_tree_sha256"],
            "declared_combined_build_input_tree_sha256": source_manifest["build_input_tree_sha256"],
            "CT0_diagnostic_source_tree_sha256": rows_hash(ct0_rows),
            "CT1_candidate_source_tree_sha256": rows_hash(ct1_rows),
            "CT0_source_file_count": len(ct0_rows),
            "CT1_source_file_count": len(ct1_rows),
            "CT0_key_files": {name: sha_file(CT0 / name) for name in ("Cargo.toml", "Cargo.lock", "src/direct_runtime.rs", "src/bin/gen_golden.rs", "src/bin/alchemist_query_bench.rs", "src/bin/qs_longprose_bench.rs")},
            "CT1_key_files": {name: sha_file(CT1 / name) for name in ("Cargo.toml", "Cargo.lock", "src/direct_runtime.rs", "src/doc_id_ef.rs", "src/bin/gen_golden.rs", "src/bin/alchemist_query_bench.rs", "src/bin/qs_longprose_bench.rs")},
        },
        "build": {
            "rustc_vv": command_version("rustc", "-Vv"),
            "cargo_version": command_version("cargo", "-V"),
            "target": "x86_64-pc-windows-msvc",
            "profile": "release; opt-level=3; thin LTO; codegen-units=1",
            "flags": {"CT0": ["idx_p2"], "CT1": ["idx_p2", "ct1_ef"]},
            "mode": "locked offline; CARGO_BUILD_JOBS=1",
            "host": {"system": platform.platform(), "machine": platform.machine(), "processor": platform.processor(), "logical_cpus": os.cpu_count()},
        },
        "binaries": binaries,
        "workloads": {
            "SCALE100K": {"generator": "benchmark source embedded in Q0 and CT1 alchemist_query_bench", "regime": "scale100k_mixed", "seed": 102, "documents": 100000, "measured_queries": 160, "warmup_queries": 32, "query_groups": 5, "candidate_limit": 150, "menu_depth": 24, "delivery_budget": {"items": 24, "bytes": 32768, "tokens": 1500}, "source_sha256": "76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef"},
            "LONGPROSE": {"sections": row(sections, str(sections.relative_to(REPO))), "queries": row(queries, str(queries.relative_to(REPO))), "documents": 101, "unique_queries": 36, "warmup_passes": 1, "measured_passes": 5, "executions_per_arm_block": 180, "query_limit": 150, "menu_depth": 24, "delivery_budget": {"items": 24, "bytes": 32768, "tokens": 1500}},
        },
        "pre_timing_verification": {
            "CT0_and_CT1_golden_checks": 7120,
            "CT0_and_CT1_golden_mismatches": 0,
            "CT1_lib_tests": {"normal": 51, "ig01m_instrument": 63},
            "ordered_records": {"postings": {"count": 5978134, "sha256": "eb0da6ad3aa1aaeadf7e822d88e8b0079756517bbd03fba4d1bdf495da935abe", "CT0_exact": True, "CT1_exact": True}, "occurrences": {"count": 5894854, "sha256": "82fc377f6c6df792e5e1e6bbbce7ff01561a8d692ba2399404db94ec10d38552", "CT0_exact": True, "CT1_exact": True}},
            "allocator": {"CT0_retained_bytes": ct0_memory["engine_live_bytes"], "CT1_retained_bytes": ct1_memory["engine_live_bytes"], "CT0_construction_peak_extra_bytes": ct0_memory["construction_peak_extra_bytes"], "CT1_construction_peak_extra_bytes": ct1_memory["construction_peak_extra_bytes"], "CT1_retained_saving_bytes": ct0_memory["engine_live_bytes"] - ct1_memory["engine_live_bytes"], "CT1_retained_saving_fraction": (ct0_memory["engine_live_bytes"] - ct1_memory["engine_live_bytes"]) / ct0_memory["engine_live_bytes"], "CT0_report": {"path": str(ct0_anatomy), "sha256": sha_file(ct0_anatomy)}, "CT1_report": {"path": str(ct1_anatomy), "sha256": sha_file(ct1_anatomy)}},
            "CT01_access_summary": {"path": str(access_summary), "sha256": sha_file(access_summary)},
            "CT0_retained_golden_log": {"path": str(OUT / "ct0-golden-verify-retained.log"), "sha256": sha_file(OUT / "ct0-golden-verify-retained.log")},
            "CT1_golden_log": {"path": str(OUT / "ct1-golden-verify.log"), "sha256": sha_file(OUT / "ct1-golden-verify.log")},
            "CT1_test_logs": {"normal": sha_file(OUT / "ct1-lib-tests-r02.log"), "instrumented": sha_file(OUT / "ct1-lib-tests-ig01m.log")},
        },
        "paired_order": {"01": ["CT0", "CT1"], "02": ["CT1", "CT0"], "03": ["CT0", "CT1"], "04": ["CT1", "CT0"], "05": ["CT0", "CT1"], "06": ["CT1", "CT0"]},
        "latency_margins": {"p50": 1.10, "p95": 1.10, "p99": 1.20},
        "resource_envelope": {"job_commit_limit_bytes": 4294967296, "disk_growth_stop_bytes": 8589934592, "output_growth_stop_bytes": 1073741824, "cumulative_supervised_seconds": 5400, "supervised_seconds_before_timing": supervised_before_timing},
        "clean_output_check": {"reserved_paths_absent_at_lock": reserved, "all_absent": True},
    }

    LOCK.parent.mkdir(parents=True, exist_ok=True)
    content = (json.dumps(lock, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    with LOCK.open("xb") as handle:
        handle.write(content)
    print(json.dumps({"path": str(LOCK), "bytes": len(content), "sha256": hashlib.sha256(content).hexdigest(), "outputs_reserved": len(reserved)}))


if __name__ == "__main__":
    main()
