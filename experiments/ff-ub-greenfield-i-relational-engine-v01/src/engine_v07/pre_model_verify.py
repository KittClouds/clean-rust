"""Reproducible CPU-only pre-model checks for the Greenfield I implementation."""
from __future__ import annotations

import hashlib
import json
import os
import py_compile
import re
import subprocess
import sys
from pathlib import Path
from typing import Any


CAMPAIGN_DIR = Path(__file__).resolve().parents[2]
RUN_DIR = Path("D:/phoenix-target-overgraph/ff-greenfield-i-target/greenfield-i-v01")
POPULATION_DIR = Path("D:/phoenix-target-overgraph/ff-greenfield-i-target/population-v02")
RECEIPT_PATH = CAMPAIGN_DIR / "PREMODEL-VERIFICATION-RECEIPT-v07.json"
ENGINE_DIR = CAMPAIGN_DIR / "src" / "engine_v01"
V04_DIR = CAMPAIGN_DIR / "src" / "engine_v02"
V05_DIR = CAMPAIGN_DIR / "src" / "engine_v05"
V06_DIR = CAMPAIGN_DIR / "src" / "engine_v06"
V07_DIR = CAMPAIGN_DIR / "src" / "engine_v07"
V02_DIR = CAMPAIGN_DIR / "src" / "v02"


def sha_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def read_json(path: Path) -> dict[str, Any]:
    return json.loads(path.read_text(encoding="utf-8"))


def read_jsonl(path: Path) -> list[dict[str, Any]]:
    with path.open("r", encoding="utf-8") as stream:
        return [json.loads(line) for line in stream if line.strip()]


def main() -> dict[str, Any]:
    if RECEIPT_PATH.exists():
        raise FileExistsError("PREMODEL_VERIFICATION_RECEIPT_EXISTS; preserve and version forward")
    if "torch" in sys.modules or any(token in sys.modules for token in ("transformers", "tokenizers")):
        raise RuntimeError("MODEL_RUNTIME_IMPORTED_DURING_CPU_ONLY_PRECHECK")
    contract = read_json(CAMPAIGN_DIR / "CONTRACT-SEAL-v01.json")
    if contract.get("status") != "SEALED" or contract.get("contract_root") != \
            "22ddb16ab66e1a604d38797b216d515c16a1469a5a66a720ca1038d36cb99454":
        raise RuntimeError("CONTRACT_SEAL_IDENTITY")
    subprocess.run([sys.executable, str(CAMPAIGN_DIR / "verify_contract.py")], check=True,
                   capture_output=True, text=True, timeout=30)

    pop_manifest_path = POPULATION_DIR / "POPULATION-MANIFEST-v02.json"
    population_manifest = read_json(pop_manifest_path)
    if sha_file(pop_manifest_path) != "889312a3a3bafb1e0f445d645e4aaf4fb218abf253d8922532e4a826b92a4a3d":
        raise RuntimeError("POPULATION_MANIFEST_ROOT")
    public_rows = {}
    public_hashes = {}
    for root in ("DEV-A", "DEV-B"):
        name = "public/" + root + ".jsonl"
        item = population_manifest["files"][name]
        path = POPULATION_DIR / Path(name)
        if path.stat().st_size != item["bytes"] or sha_file(path) != item["sha256"]:
            raise RuntimeError("PUBLIC_POPULATION_ROOT:" + root)
        rows = read_jsonl(path)
        if len(rows) != 128:
            raise RuntimeError("PUBLIC_POPULATION_COUNT:" + root)
        public_rows[root] = rows
        public_hashes[root] = item["sha256"]

    plan_path = RUN_DIR / "RUN-PLAN-v02.json"
    plan = read_json(plan_path)
    if plan.get("contract_root") != contract["contract_root"] or \
            plan.get("population_manifest_sha256") != sha_file(pop_manifest_path) or \
            plan.get("truth_scoring_opened") is not False or plan.get("model_contact") is not False or \
            plan.get("tokenizer_contact") is not False or plan.get("cuda_initialized") is not False:
        raise RuntimeError("RUN_PLAN_SCOPE_OR_IDENTITY")

    sources = [path for root in (ENGINE_DIR, V04_DIR, V05_DIR, V06_DIR, V07_DIR, V02_DIR)
               for path in root.glob("*.py")]
    compile_records = []
    for path in sources:
        py_compile.compile(str(path), doraise=True)
        compile_records.append({"path": str(path.relative_to(CAMPAIGN_DIR)).replace("\\", "/"),
                                "status": "PASS"})

    environment = os.environ.copy()
    roots = [str(V07_DIR), str(V06_DIR), str(V05_DIR), str(V04_DIR), str(ENGINE_DIR), str(V02_DIR),
             environment.get("PYTHONPATH", "")]
    environment["PYTHONPATH"] = os.pathsep.join(value for value in roots if value)
    test_names = ["test_engine_v01", "test_surface_plan", "test_development_evaluation",
                  "test_resource_monitor", "test_feature_store", "test_v02"]
    test_result = subprocess.run([sys.executable, "-m", "unittest", *test_names], cwd=CAMPAIGN_DIR,
                                 env=environment, capture_output=True, text=True, timeout=120)
    if test_result.returncode != 0:
        raise RuntimeError("SYNTHETIC_UNIT_TEST_FAILURE:" + test_result.stdout + test_result.stderr)
    test_count_match = re.search(r"Ran ([0-9]+) tests?", test_result.stderr)
    if test_count_match is None:
        raise RuntimeError("UNIT_TEST_COUNT_UNAVAILABLE")
    test_count = int(test_count_match.group(1))

    alias_path = Path("C:/phoenix-target-overgraph/ff-ub-53-20261018-v02/ALIAS-SELECTION.json")
    alias_selection = read_json(alias_path)
    source_map = read_json(CAMPAIGN_DIR / "SOURCE-MAP-v01.json")
    sys.path[:0] = [str(V06_DIR), str(V05_DIR), str(V04_DIR), str(ENGINE_DIR), str(V02_DIR)]
    from surface_plan import build_state_views, feature_abi_hash
    import audit_commit
    abi_hash = feature_abi_hash(source_map)
    surface_menus = 0
    for root in ("DEV-A", "DEV-B"):
        for public in public_rows[root]:
            menus, _ = build_state_views(public, alias_selection, abi_hash)
            for menu in menus:
                record = {**menu, "candidate_order": [row["occurrence_id"] for row in menu["candidates"]],
                          "candidate_indices": [row["occurrence_index"] for row in menu["candidates"]],
                          "candidate_facts": [row["fact"] for row in menu["candidates"]],
                          "candidate_count": len(menu["candidates"])}
                audit_commit.verify_public_surface(record, public)
                surface_menus += 1
    if surface_menus != 2304:
        raise RuntimeError("PUBLIC_SURFACE_REPLAY_COUNT")
    predictor_text = (V07_DIR / "run_predict.py").read_text(encoding="utf-8")
    if any(path_name in predictor_text
           for path_name in ("LOCAL-DECISION-LEDGER.jsonl", "truth-evaluator-only", "P0-ESCROW")):
        raise RuntimeError("RUNTIME_TRUTH_PATH_REFERENCE")

    sys.path[:0] = [str(V07_DIR), str(V06_DIR), str(V05_DIR), str(V04_DIR), str(ENGINE_DIR), str(V02_DIR)]
    import native_adapter
    if Path(native_adapter.__file__).resolve() != (V07_DIR / "native_adapter.py").resolve():
        raise RuntimeError("V07_FEATURE_ADAPTER_IMPORT_IDENTITY")
    if "torch" in sys.modules or any(token in sys.modules for token in ("transformers", "tokenizers")):
        raise RuntimeError("MODEL_RUNTIME_IMPORTED_DURING_ADAPTER_IDENTITY_CHECK")

    receipt = {
        "schema": "ff-greenfield-i-premodel-verification-v1", "status": "PASS_CPU_ONLY_PREMODEL_CHECKS",
        "contract_root": contract["contract_root"], "population_manifest_sha256": sha_file(pop_manifest_path),
        "public_roots_sha256": public_hashes, "run_plan_sha256": sha_file(plan_path),
        "python": sys.version.split()[0], "compiled_python_sources": compile_records,
        "synthetic_unit_tests": {"tests_run": test_count, "status": "PASS", "stdout": test_result.stdout.strip()},
        "model_free_public_surface_replay": {"status": "PASS", "menus_checked": surface_menus},
        "feature_adapter_import_identity": str(Path(native_adapter.__file__).resolve()),
        "truth_paths_excluded_from_predictor": True,
        "model_contact": False, "tokenizer_loaded": False, "cuda_initialized": False,
        "truth_opened": False, "dev_c_opened": False,
    }
    with RECEIPT_PATH.open("x", encoding="utf-8", newline="\n") as stream:
        json.dump(receipt, stream, indent=2, sort_keys=True)
        stream.write("\n")
    return {"status": receipt["status"], "receipt_path": str(RECEIPT_PATH),
            "receipt_sha256": sha_file(RECEIPT_PATH), "tests_run": test_count,
            "surface_menus_replayed": surface_menus, "model_contact": False,
            "tokenizer_loaded": False, "cuda_initialized": False, "truth_opened": False}


if __name__ == "__main__":
    print(json.dumps(main(), indent=2, sort_keys=True))
