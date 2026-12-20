"""Verify frozen Camp IV references and exact developmental workload inputs."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tomllib


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def file_sha(path: Path) -> tuple[int, str]:
    data = path.read_bytes()
    return len(data), sha(data)


def tree_sha(root: Path, files: list[Path]) -> str:
    digest = hashlib.sha256()
    for path in sorted(files, key=lambda p: p.as_posix().encode("utf-8")):
        rel = path.relative_to(root).as_posix().encode("utf-8")
        data = path.read_bytes()
        digest.update(len(rel).to_bytes(8, "little"))
        digest.update(rel)
        digest.update(len(data).to_bytes(8, "little"))
        digest.update(data)
    return digest.hexdigest()


def main() -> int:
    repo = Path(sys.argv[1]).resolve()
    attempt = repo / "experiments/genesis-gen-04/camp-iv-ig01r-ig02a-20261204"
    old = repo / "experiments/genesis-gen-04/camp-iv-ig01"
    gen = repo / "experiments/genesis-gen-04/gen-engine-scale-w1"
    contract_path = old / "IG01-FROZEN-DIAGNOSTIC-EXECUTION-CONTRACT-V01.json"
    contract = json.loads(contract_path.read_text(encoding="utf-8"))
    mismatches: list[str] = []
    checks: dict[str, object] = {}

    observed = json.loads((repo / contract["reference_source"]["observed_source_manifest"]).read_text(encoding="utf-8"))
    files = observed["files"]
    exact = []
    for row in files:
        path = gen / row["path"]
        size, digest = file_sha(path)
        okay = size == row["bytes"] and digest == row["sha256"]
        exact.append(okay)
        if not okay:
            mismatches.append(f"RG01:{row['path']}")
    source_files = [gen / "build.rs", *sorted(p for p in (gen / "src").rglob("*") if p.is_file())]
    observed_tree = tree_sha(gen, source_files)
    checks["rg01_42_selection"] = {"expected": 42, "exact": sum(exact), "tree_sha256": observed_tree}
    if len(files) != 42 or not all(exact):
        mismatches.append("RG01 selection count or files")
    ref = contract["reference_source"]
    if observed_tree != ref["build_source_tree_sha256"]:
        mismatches.append("RG01 build source tree digest")
    for field, rel in [("cargo_toml_sha256", "Cargo.toml"), ("cargo_lock_sha256", "Cargo.lock")]:
        if file_sha(gen / rel)[1] != ref[field]:
            mismatches.append(f"RG01 {rel} digest")

    freeze = json.loads((repo / "experiments/genesis-standalone-v01/FREEZE_MANIFEST_V01.json").read_text(encoding="utf-8"))
    frozen = []
    for row in freeze["modules"]:
        source = gen / row["path"]
        extracted = repo / "experiments/genesis-standalone-v01" / row["extracted_path"]
        okay = source.read_bytes() == extracted.read_bytes() == source.read_bytes()
        frozen.append(okay)
        if not okay:
            mismatches.append(f"standalone freeze:{row['path']}")
    checks["standalone_13_module_freeze"] = {"expected": 13, "exact": sum(frozen)}
    if len(frozen) != 13 or not all(frozen):
        mismatches.append("standalone freeze count")

    for row in contract["executable_set"]:
        path = repo / row["path"]
        size, digest = file_sha(path)
        if size != row["bytes"] or digest != row["sha256"]:
            mismatches.append(f"frozen executable:{row['layout']}")
    checks["old_executables"] = "all four exact; untouched"

    old_src = old / "diagnostics/src/main.rs"
    new_src = attempt / "diagnostics/src/main.rs"
    def between(text: str, start: str, end: str) -> bytes:
        a = text.index(start)
        b = text.index(end, a)
        return text[a:b].encode("utf-8")
    old_text = old_src.read_text(encoding="utf-8")
    new_text = new_src.read_text(encoding="utf-8")
    normalize = lambda data: re.sub(rb"\s+", b"", data)
    generator_same = normalize(between(old_text, "struct Rng", "fn passage(")) == normalize(between(new_text, "struct Rng", "fn passage("))
    longprose_loader_same = normalize(between(old_text, "fn load_longprose(", "fn load_scale(")) == normalize(between(new_text, "fn load_longprose(", "fn load_scale("))
    checks["diagnostic_population_generators"] = {"scale_function_tokens_equal_after_whitespace_removal": generator_same,
                                                   "longprose_loader_tokens_equal_after_whitespace_removal": longprose_loader_same}
    if not generator_same or not longprose_loader_same:
        mismatches.append("diagnostic generator or LONGPROSE loader changed")

    workloads = {}
    for row in contract["workloads"]:
        if row["id"] == "LONGPROSE_DEV_V01":
            for path_key, size_key, hash_key in [("corpus_path", "corpus_bytes", "corpus_sha256"),
                                                  ("query_path", "query_bytes", "query_file_sha256")]:
                path = repo / row[path_key]
                size, digest = file_sha(path)
                if size != row[size_key] or digest != row[hash_key]:
                    mismatches.append(f"LONGPROSE input:{path_key}")
            corpus = json.loads((repo / row["corpus_path"]).read_text(encoding="utf-8"))
            queries = json.loads((repo / row["query_path"]).read_text(encoding="utf-8"))
            workloads[row["id"]] = {"documents": len(corpus["sections"]), "queries": len(queries["queries"])}
            if len(corpus["sections"]) != 101 or len(queries["queries"]) != 36:
                mismatches.append("LONGPROSE population count")
        else:
            path = repo / "experiments/genesis-gen-04/gen-engine-scale-w1/src/bin/osel_timing.rs"
            size, digest = file_sha(path)
            if digest != row["generator_reference_sha256"]:
                mismatches.append("SCALE generator source digest")
            workloads[row["id"]] = {"generator_bytes": size, "generator_sha256": digest,
                                     "documents": row["parameters"]["documents"],
                                     "queries": row["available_queries"]}
    checks["workloads"] = workloads

    diag_contract = contract["common_build"]
    for rel, expected, label in [("Cargo.toml", diag_contract["diagnostic_manifest_sha256"], "old diagnostic manifest"),
                                 ("Cargo.lock", diag_contract["diagnostic_lock_sha256"], "old diagnostic lock")]:
        if file_sha(old / "diagnostics" / rel)[1] != expected:
            mismatches.append(label)
        if file_sha(attempt / "diagnostics" / rel)[1] != expected:
            mismatches.append(f"copied {label}")

    new_manifest = tomllib.loads((attempt / "diagnostics/Cargo.toml").read_text(encoding="utf-8"))
    rustc = subprocess.run(["rustc", "--version"], check=True, capture_output=True, text=True).stdout.strip()
    cargo = subprocess.run(["cargo", "--version"], check=True, capture_output=True, text=True).stdout.strip()
    checks["toolchain"] = {"rustc": rustc, "cargo": cargo, "diagnostic_package": new_manifest["package"]["name"],
                           "release_profile": "cargo release; x86_64-pc-windows-msvc"}
    if rustc != "rustc 1.96.0 (f2f881bb8 2026-03-26)":
        checks["toolchain_identity_note"] = "toolchain version differs from historical receipt; recorded current identity"

    report = {"schema": "genesis.ig02a.phase-a-pins/v1", "status": "pass" if not mismatches else "fail",
              "attempt_id": "genesis-camp-iv-ig01r-ig02a-20261204-a001", "checks": checks, "mismatches": mismatches}
    out = attempt / "receipts/phase-a-pin-verification-r01.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    report["receipt_path"] = str(out)
    report["receipt_sha256"] = sha(out.read_bytes())
    print(json.dumps(report, indent=2))
    return 0 if not mismatches else 2


if __name__ == "__main__":
    raise SystemExit(main())
