"""Chief-side, pre-contact inventory for the SSA-02 qualification runner.

This hashes the complete executable roots and the historical evidence needed to
bind the selection. It never imports torch/transformers or opens fresh inputs.
"""
from __future__ import annotations

import ast
import concurrent.futures
import hashlib
import importlib.metadata
import json
import os
import platform
import stat
import sys
import time
from pathlib import Path


PREP = Path(r"C:\code land\clean-rust\experiments\ssa-02-qualification")
UPSTREAM = Path(r"C:\code land\clean-rust\experiments\ssa-02")
MODEL = Path(r"D:\codex-runs\encoder-contrast-01\models\LFM2.5-Encoder-230M")
HF_MODULES = Path(r"C:\Users\shuga\.cache\huggingface\modules")
PYTHON = Path(r"C:\Users\shuga\AppData\Local\Programs\Python\Python313\python.exe")
PACKAGE = Path(r"C:\phoenix-target-overgraph\ssa-02-20261011-v01")
CHIEF = Path(r"C:\phoenix-data\challenges\ssa-02-chief-20261011-v01")
PLAN = CHIEF / "custody/review-v01/QUALIFICATION-PLAN.md"
ABI_EVENT = CHIEF / "custody/ABI-APPROVAL-EVENT-v01.json"
FREEZE_ROOT = CHIEF / "custody/inference-freeze-v03"
EXPECTED_PLAN_SHA = "16188a211ab8121d136377ba9a329086c68469d50e9ef4fb52171417a6b57dae"
EXPECTED_BINDING_SHA = "165362cf2e740bc8a71c01d81571601371bb97c3c0705b8ca4f68c07628faecd"
EXPECTED_RUN_SHA = "1d69ce834eb4cbc90074b2354cd9423cb547410cf7d5055d5207002985a143bf"
EXPECTED_SEAL = "sha256:3aea3e7437abeeae40cc012dfce9f289c775e2f606a73550c92a41fbedbf5d4e"
EXPECTED_ABI_EVENT = "sha256:16ed2c46ccae8084a0bc80224c587d593fe94ceff42057d9ed924750f77113e6"
EXPECTED_ARMS = {
    "R1-seed-211": ("R1", "730422e4d58d5ab49914fb8005953a7ab4847b1983f8dc066f289e981fe1ecad"),
    "R2-seed-211": ("R2", "4b725733bb915079e9359d855f7c339d2bb42b067df6d53406700507b22dc749"),
}
LOCAL_MODULES = {
    "common", "graph", "graph_v02", "graph_v03", "graph_v04",
    "registry_v02", "readout", "dag_readout_v04",
}
IMPORT_ENTRYPOINTS = {
    "infer_dag_v03": PREP / "infer_dag_v03.py",
    "score_v04": UPSTREAM / "score_v04.py",
    "pairs_v04": UPSTREAM / "pairs_v04.py",
}


def canonical(value: object) -> bytes:
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode("utf-8")


def sha_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb", buffering=0) as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def is_reparse(path: Path) -> bool:
    attrs = getattr(path.stat(follow_symlinks=False), "st_file_attributes", 0)
    return path.is_symlink() or bool(attrs & 0x400)


def tree_paths(root: Path) -> tuple[list[Path], list[str]]:
    if not root.is_dir() or is_reparse(root):
        raise RuntimeError(f"INVALID_ROOT:{root}")
    found: list[Path] = []
    reparse: list[str] = []
    for directory, dirnames, filenames in os.walk(root, followlinks=False):
        base = Path(directory)
        kept: list[str] = []
        for name in dirnames:
            path = base / name
            if is_reparse(path):
                reparse.append(str(path))
            else:
                kept.append(name)
        dirnames[:] = kept
        for name in filenames:
            path = base / name
            if is_reparse(path):
                reparse.append(str(path))
            else:
                found.append(path)
    return found, reparse


def local_imports(path: Path) -> set[str]:
    tree = ast.parse(path.read_text(encoding="utf-8"), filename=str(path))
    names: set[str] = set()
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            names.update(alias.name.split(".", 1)[0] for alias in node.names)
        elif isinstance(node, ast.ImportFrom) and node.module:
            names.add(node.module.split(".", 1)[0])
    return names


def audit_import_closure() -> dict:
    search_roots = (UPSTREAM, PREP)
    module_paths: dict[str, Path] = {}
    for root in search_roots:
        for path in root.glob("*.py"):
            module_paths.setdefault(path.stem, path)
    pending = [IMPORT_ENTRYPOINTS["infer_dag_v03"], IMPORT_ENTRYPOINTS["score_v04"], IMPORT_ENTRYPOINTS["pairs_v04"]]
    reached: dict[str, Path] = {}
    dynamic = []
    while pending:
        path = pending.pop()
        name = path.stem
        if name in reached:
            continue
        reached[name] = path
        source = path.read_text(encoding="utf-8")
        tree = ast.parse(source, filename=str(path))
        for node in ast.walk(tree):
            if isinstance(node, ast.Call) and isinstance(node.func, ast.Name) and node.func.id in {"__import__", "eval", "exec"}:
                dynamic.append(f"{path}:{node.lineno}:{node.func.id}")
            if isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute) and node.func.attr == "import_module":
                dynamic.append(f"{path}:{node.lineno}:import_module")
        for dep in local_imports(path):
            local = module_paths.get(dep)
            if local is not None and dep not in reached:
                pending.append(local)
    inference_reached = set()
    pending = [IMPORT_ENTRYPOINTS["infer_dag_v03"]]
    while pending:
        path = pending.pop()
        if path.stem in inference_reached:
            continue
        inference_reached.add(path.stem)
        for dep in local_imports(path):
            local = module_paths.get(dep)
            if local is not None and dep not in inference_reached:
                pending.append(local)
    if inference_reached != LOCAL_MODULES | {"infer_dag_v03"}:
        raise RuntimeError(f"INFERENCE_IMPORT_CLOSURE:{sorted(inference_reached)}")
    if "infer" in inference_reached or any("train" in name.lower() for name in inference_reached):
        raise RuntimeError(f"FORBIDDEN_LOCAL_IMPORT:{sorted(inference_reached)}")
    model_config = json.loads((MODEL / "config.json").read_text(encoding="utf-8"))
    tokenizer_config = json.loads((MODEL / "tokenizer_config.json").read_text(encoding="utf-8"))
    model_code = MODEL / "modeling_lfm2_bidirectional.py"
    dynamic_hash = hashlib.sha256(b"modeling_lfm2_bidirectional.py" + model_code.read_bytes()).hexdigest()[:16]
    cache_module = HF_MODULES / "transformers_modules/LFM2_dot_5_hyphen_Encoder_hyphen_230M" / dynamic_hash
    if dynamic_hash != "47bce27bb5504b9c":
        raise RuntimeError("TRANSFORMERS_DYNAMIC_MODULE_IDENTITY")
    if sha_file(cache_module / "modeling_lfm2_bidirectional.py") != sha_file(model_code):
        raise RuntimeError("TRANSFORMERS_DYNAMIC_SOURCE_MISMATCH")
    return {
        "inference_modules": [
            {"name": name, "path": str(path)}
            for name, path in sorted(((name, reached[name]) for name in inference_reached))
        ],
        "scorer_modules": sorted(set(reached) - inference_reached),
        "dynamic_import_sites": sorted(set(dynamic)),
        "remote_code": {
            "model_config_auto_map": model_config.get("auto_map"),
            "tokenizer_class": tokenizer_config.get("tokenizer_class"),
            "tokenizer_auto_map": tokenizer_config.get("auto_map"),
            "source_path": str(MODEL / "modeling_lfm2_bidirectional.py"),
            "cache_root": str(HF_MODULES),
            "cache_module_path": str(cache_module),
            "cache_module_id": dynamic_hash,
            "cache_source_byte_match_required": True,
            "cache_pycs_bound": True,
        },
        "excluded_chain_head": str(UPSTREAM / "infer.py"),
    }


def validate_historical_evidence() -> tuple[list[tuple[str, Path]], dict]:
    evidence: list[tuple[str, Path]] = [
        ("prospective_plan", PLAN),
        ("abi_amendment", UPSTREAM / "GRAPH-v0.2-AMENDMENT-2.md"),
        ("abi_library_decision", ABI_EVENT),
        ("abi_amendment_receipt", PACKAGE / "amendment-2-v01/RECEIPT.json"),
        ("prefit_binding", PACKAGE / "prefit-v06/BINDING.json"),
        ("development_report", PACKAGE / "DEVELOPMENT-REPORT-v06.md"),
        ("development_protocol", PACKAGE / "matched-development-v03/PROSPECTIVE-PROTOCOL.json"),
        ("development_run_receipt", PACKAGE / "matched-development-v03/RECEIPT.json"),
        ("r1_seed211_receipt", PACKAGE / "matched-development-v03/R1-seed-211/RECEIPT.json"),
        ("r2_seed211_receipt", PACKAGE / "matched-development-v03/R2-seed-211/RECEIPT.json"),
        ("r1_seed101_receipt", PACKAGE / "matched-development-v03/R1-seed-101/RECEIPT.json"),
        ("r2_seed101_receipt", PACKAGE / "matched-development-v03/R2-seed-101/RECEIPT.json"),
        ("development_replay_script", CHIEF / "custody/development-replay-v01/replay_development_v03.py"),
        ("development_replay_results", CHIEF / "custody/development-replay-v01/REPLAY-RESULTS-v03.json"),
        ("development_replay_receipt", CHIEF / "custody/development-replay-v01/REPLAY-RECEIPT-v03.json"),
        ("comparison_ruling", PREP / "COMPARISON-RULING-v01.md"),
        ("precontact_refusal_v01", CHIEF / "custody/precontact-refusals/INPUT-REFUSAL-v01.json"),
        ("failed_inference_manifest_v01", CHIEF / "qualification-v02/custody/INFERENCE-MANIFEST-v01.json"),
        ("failed_input_grant_v01", Path(r"C:\phoenix-data\handoffs\ssa-02-chief-20261011-v01\qualification-input-grant-v01.json")),
        ("historical_training_engine", Path(r"C:\phoenix-target-overgraph\frizz-bank-v4-engine-20261009-v01\bin\frizz-bank-v4-engine.exe")),
    ]
    for label, path in evidence:
        if not path.is_file() or is_reparse(path):
            raise RuntimeError(f"MISSING_OR_LINKED_EVIDENCE:{label}:{path}")
    binding = json.loads((PACKAGE / "prefit-v06/BINDING.json").read_text(encoding="utf-8"))
    if sha_file(PACKAGE / "prefit-v06/BINDING.json") != EXPECTED_BINDING_SHA:
        raise RuntimeError("PREFIT_BINDING_IDENTITY")
    if sha_file(PLAN) != EXPECTED_PLAN_SHA:
        raise RuntimeError("PROSPECTIVE_PLAN_IDENTITY")
    if (binding.get("status") != "FROZEN_PREFIT_AWAITING_CHIEF"
        or binding.get("qualification_authorized") is not False
        or binding.get("execution_authorized") is not False
        or binding.get("model_contact_authorized") is not False
        or binding.get("semantic_graph_version") != "SSA_SEMANTIC_GRAPH_0_2_AMENDMENT_2"):
        raise RuntimeError("PREFIT_AUTHORITY_OR_ABI_STATE")
    development_protocol_path = PACKAGE / "matched-development-v03/PROSPECTIVE-PROTOCOL.json"
    development_protocol = json.loads(development_protocol_path.read_text(encoding="utf-8"))
    if (development_protocol.get("prefit_sha256") != EXPECTED_BINDING_SHA
        or development_protocol.get("arms") != ["R1", "R2"]
        or development_protocol.get("seeds") != [101, 211]
        or development_protocol.get("epochs") != 16
        or development_protocol.get("device") != "cpu"
        or development_protocol.get("threads") != 4
        or development_protocol.get("batch_size") != 1
        or development_protocol.get("adapter_used") is not False
        or development_protocol.get("backbone_frozen") is not True):
        raise RuntimeError("DEVELOPMENT_PROTOCOL_BINDING")
    replay_path = CHIEF / "custody/development-replay-v01/REPLAY-RECEIPT-v03.json"
    replay = json.loads(replay_path.read_text(encoding="utf-8"))
    if sha_file(PACKAGE / "matched-development-v03/RECEIPT.json") != EXPECTED_RUN_SHA:
        raise RuntimeError("DEVELOPMENT_RUN_IDENTITY")
    if replay.get("verdict") != "PASS" or replay.get("protected_evaluation_opened") is not False:
        raise RuntimeError("DEVELOPMENT_REPLAY_NOT_CLEAN_PASS")
    if replay.get("qualification_contact") is not False or replay.get("action_execution") is not False:
        raise RuntimeError("DEVELOPMENT_REPLAY_CONTACT")
    if not all(replay.get(key) is True for key in ("feature_replay_exact", "scorer_aggregates_matched", "pair_replay_matched")):
        raise RuntimeError("DEVELOPMENT_REPLAY_SUBGATE")
    replay_results_path = CHIEF / "custody/development-replay-v01/REPLAY-RESULTS-v03.json"
    replay_results = json.loads(replay_results_path.read_text(encoding="utf-8"))
    if sha_file(replay_results_path) != replay.get("results_sha256"):
        raise RuntimeError("DEVELOPMENT_REPLAY_RESULTS_HASH")
    if replay_results.get("fresh_feature_replay_exact") is not True or replay_results.get("qualification_contact") is not False:
        raise RuntimeError("DEVELOPMENT_REPLAY_RESULTS_SCOPE")
    for name, item in replay_results.get("historical_receipts", {}).items():
        path = Path(item["path"])
        if not path.is_file() or path.stat().st_size != item["bytes"] or sha_file(path) != item["sha256"]:
            raise RuntimeError(f"HISTORICAL_REPLAY_RECEIPT_MISMATCH:{name}")
        evidence.append((f"historical_{name}", path))
    refusal_path = CHIEF / "custody/precontact-refusals/INPUT-REFUSAL-v01.json"
    refusal = json.loads(refusal_path.read_text(encoding="utf-8"))
    old_manifest = CHIEF / "qualification-v02/custody/INFERENCE-MANIFEST-v01.json"
    old_grant = Path(r"C:\phoenix-data\handoffs\ssa-02-chief-20261011-v01\qualification-input-grant-v01.json")
    if (refusal.get("status") != "REFUSED_BEFORE_INPUT_CONTACT" or refusal.get("model_contact") is not False
        or refusal.get("manifest_sha256") != sha_file(old_manifest)
        or refusal.get("grant_sha256") != sha_file(old_grant) or refusal.get("output_root_created") is not False):
        raise RuntimeError("PRECONTACT_REFUSAL_HISTORY")
    if Path(r"C:\phoenix-target-overgraph\ssa-02-20261011-v01\qualification-run-v01").exists():
        raise RuntimeError("OLD_OUTPUT_ROOT_NOT_EMPTY")
    run = json.loads((PACKAGE / "matched-development-v03/RECEIPT.json").read_text(encoding="utf-8"))
    if (run.get("all_conditions_matched") is not True or run.get("qualification_contact") is not False
        or run.get("execution_authorized") is not False or run.get("GPU_used") is not False):
        raise RuntimeError("MATCHED_DEVELOPMENT_RECEIPT")
    arm_receipts = {(item.get("arm"), item.get("seed"), item.get("checkpoint_sha256")) for item in run.get("arms", [])}
    expected_receipts = {
        ("R1", 101, "11bcea0a4e742240c8297065e499222a43379e4f9a175d4fe996907b184e2015"),
        ("R1", 211, EXPECTED_ARMS["R1-seed-211"][1]),
        ("R2", 101, "73a457a73f341a83d49d1376fa09c084083bba1775152b6f49c99a338c62dbee"),
        ("R2", 211, EXPECTED_ARMS["R2-seed-211"][1]),
    }
    if arm_receipts != expected_receipts:
        raise RuntimeError("MATCHED_DEVELOPMENT_ARM_RECEIPTS")
    actual_arms = {}
    for name, (kind, expected_sha) in EXPECTED_ARMS.items():
        checkpoint = PACKAGE / f"matched-development-v03/{name}/HEAD.pt"
        receipt_path = PACKAGE / f"matched-development-v03/{name}/RECEIPT.json"
        receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
        got = sha_file(checkpoint)
        if got != expected_sha or receipt.get("checkpoint_sha256") != expected_sha:
            raise RuntimeError(f"CHECKPOINT_OR_RECEIPT_IDENTITY:{name}")
        actual_arms[name] = {"kind": kind, "checkpoint": str(checkpoint), "sha256": got, "bytes": checkpoint.stat().st_size}
        evidence.extend([(f"{name}_checkpoint", checkpoint), (f"{name}_receipt", receipt_path)])
    abi = json.loads(ABI_EVENT.read_text(encoding="utf-8"))
    event = abi.get("event", {})
    payload = event.get("payload", {})
    if event.get("event") != EXPECTED_ABI_EVENT or event.get("type") != "WorkspaceDecisionRecorded":
        raise RuntimeError("ABI_LIBRARY_EVENT_IDENTITY")
    if payload.get("refs") != [f"seal:{EXPECTED_SEAL}"] or "semantic target approved" not in payload.get("text", ""):
        raise RuntimeError("ABI_NOT_APPROVED_BY_LIBRARY")
    for item in binding.get("model", []):
        path = Path(item["path"])
        if not path.is_file() or path.stat().st_size != item["bytes"] or sha_file(path) != item["sha256"]:
            raise RuntimeError(f"HISTORICAL_MODEL_BINDING_MISMATCH:{path}")
    for section in ("source", "corpus", "runtime"):
        for item in binding.get(section, []):
            path = Path(item["path"])
            if not path.is_file() or path.stat().st_size != item["bytes"]:
                raise RuntimeError(f"HISTORICAL_{section.upper()}_MEMBER_MISSING:{path}")
    for index, item in enumerate(binding.get("corpus", []), start=1):
        evidence.append((f"development_corpus_{index:02d}", Path(item["path"])))
    for section in ("engine", "orders", "tests", "typed_regression"):
        item = binding.get(section, {})
        path = Path(item.get("path", ""))
        if not path.is_file() or path.stat().st_size != item.get("bytes"):
            raise RuntimeError(f"HISTORICAL_{section.upper()}_MEMBER_MISSING:{path}")
        evidence.append((f"historical_{section}", path))
    return evidence, {"arms": actual_arms, "replay": replay, "replay_results": replay_results,
                      "binding": binding, "run_receipt": run, "abi_event": event}


def main() -> None:
    if FREEZE_ROOT.exists():
        raise SystemExit(f"REFUSE_EXISTING_FREEZE_ROOT:{FREEZE_ROOT}")
    closure = audit_import_closure()
    evidence, historical = validate_historical_evidence()
    roots = [
        ("qualification_preparation_tree", PREP),
        ("ssa02_source_tree", UPSTREAM),
        ("model_and_tokenizer_tree", MODEL),
        ("transformers_dynamic_module_cache", HF_MODULES),
        ("python_runtime_tree", PYTHON.parent),
    ]
    collected: dict[str, dict] = {}
    group_summaries = []
    for group, root in roots:
        paths, reparses = tree_paths(root)
        if reparses:
            raise RuntimeError(f"REPARSE_POINTS:{group}:{reparses[:10]}")
        print(f"INVENTORY {group}: {len(paths)} files", flush=True)
        started = time.monotonic()
        completed = 0
        total_bytes = 0
        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
            futures = {pool.submit(sha_file, path): path for path in paths}
            for future in concurrent.futures.as_completed(futures):
                path = futures[future]
                digest = future.result()
                rel = path.relative_to(root).as_posix()
                key = str(path.resolve()).casefold()
                row = {"path": str(path.resolve()), "relative": rel, "sha256": digest, "bytes": path.stat().st_size}
                if key in collected and collected[key]["sha256"] != digest:
                    raise RuntimeError(f"DUPLICATE_PATH_HASH_MISMATCH:{path}")
                collected.setdefault(key, row)
                completed += 1
                total_bytes += row["bytes"]
                if completed % 2000 == 0:
                    print(f"  hashed {completed}/{len(paths)}", flush=True)
        elapsed = time.monotonic() - started
        group_summaries.append({"group": group, "root": str(root.resolve()), "files": len(paths), "bytes": total_bytes,
                                "seconds": round(elapsed, 3)})
        print(f"  done {group}: {len(paths)} files, {total_bytes} bytes, {elapsed:.1f}s", flush=True)
    for label, path in evidence:
        digest = sha_file(path)
        key = str(path.resolve()).casefold()
        row = {"path": str(path.resolve()), "relative": path.name, "sha256": digest, "bytes": path.stat().st_size}
        collected.setdefault(key, row)
    members = sorted(collected.values(), key=lambda item: item["path"].casefold())
    by_path = {item["path"].casefold(): item for item in members}
    binding = historical["binding"]
    for section in ("source", "corpus", "runtime", "model"):
        for item in binding.get(section, []):
            actual = by_path.get(str(Path(item["path"]).resolve()).casefold())
            if actual is None or actual["sha256"] != item["sha256"] or actual["bytes"] != item["bytes"]:
                raise RuntimeError(f"BOUND_PREFIT_{section.upper()}_MISMATCH:{item['path']}")
    for section in ("engine", "orders", "tests", "typed_regression"):
        item = binding[section]
        actual = by_path.get(str(Path(item["path"]).resolve()).casefold())
        if actual is None or actual["sha256"] != item["sha256"] or actual["bytes"] != item["bytes"]:
            raise RuntimeError(f"BOUND_PREFIT_{section.upper()}_MISMATCH:{item['path']}")
    FREEZE_ROOT.mkdir(parents=True, exist_ok=False)
    inventory = FREEZE_ROOT / "CLOSURE-MEMBERS-v03.jsonl"
    with inventory.open("xb") as stream:
        for member in members:
            stream.write(canonical(member) + b"\n")
        stream.flush()
        os.fsync(stream.fileno())
    runtime_versions = {}
    for package in ("torch", "transformers", "tokenizers", "huggingface-hub", "safetensors", "numpy", "packaging", "filelock", "regex", "tqdm", "fsspec"):
        runtime_versions[package] = importlib.metadata.version(package)
    receipt = {
        "schema": "SSA02_INFERENCE_CLOSURE_AUDIT_V03",
        "status": "PASS_PRECONTACT_CLOSURE",
        "qualification_input_contact": False,
        "qualification_reference_contact": False,
        "training_or_development_replay_contacted_only_historical_development": True,
        "members_path": str(inventory),
        "members_sha256": sha_file(inventory),
        "member_count": len(members),
        "member_bytes": sum(item["bytes"] for item in members),
        "complete_roots": group_summaries,
        "imports": closure,
        "selected_arms": historical["arms"],
        "development_replay_verdict": historical["replay"]["verdict"],
        "development_replay_receipt_sha256": sha_file(CHIEF / "custody/development-replay-v01/REPLAY-RECEIPT-v03.json"),
        "comparison_ruling_sha256": sha_file(PREP / "COMPARISON-RULING-v01.md"),
        "semantic_abi": {
            "version": historical["binding"].get("semantic_graph_version"),
            "approval_event": historical["abi_event"]["event"],
            "approval_event_seq": historical["abi_event"]["seq"],
            "approved_seal": EXPECTED_SEAL,
            "decision_text": historical["abi_event"]["payload"]["text"],
        },
        "procedure": {"device": "cpu", "threads": 4, "dtype": "float32", "attention": "eager", "batch_size": 1,
                      "retries": 0, "deterministic_algorithms": True, "offline_model_loading": True},
        "expected_outputs": ["ATTEMPT.json", "SOURCE-FIDELITY.jsonl", "MODEL-CONTACT.json",
                             "R1-seed-211.PREDICTIONS.jsonl", "R2-seed-211.PREDICTIONS.jsonl",
                             "PREDICTION-COMMIT.json", "RECEIPT.json"],
        "runtime": {"python": sys.version, "executable": str(PYTHON), "platform": platform.platform(),
                    "machine": platform.machine(), "processor": platform.processor(),
                    "cwd": str(PREP.resolve()),
                    "sys_path": [str(UPSTREAM.resolve())] + [entry for entry in sys.path
                        if Path(entry or os.getcwd()).resolve() != PREP.resolve()],
                    "versions": runtime_versions,
                    "development_binding_versions": historical["binding"].get("runtime_versions"),
                    "pythonpath": os.environ.get("PYTHONPATH"),
                    "pythonhome": os.environ.get("PYTHONHOME"),
                    "pythonuserbase": os.environ.get("PYTHONUSERBASE"),
                    "path_sha256": sha_bytes((os.environ.get("PATH") or "").encode("utf-8")),
                    "hf_modules_cache": str(HF_MODULES)},
        "untouched": {"protected_evaluation": True, "fresh_inputs": True, "fresh_references": True,
                      "trained_weights_loaded": False, "tokenizer_called": False},
    }
    receipt_path = FREEZE_ROOT / "CLOSURE-RECEIPT-v03.json"
    receipt_bytes = canonical(receipt) + b"\n"
    with receipt_path.open("xb") as stream:
        stream.write(receipt_bytes)
        stream.flush()
        os.fsync(stream.fileno())
    print("CLOSURE_AUDIT_PASS", flush=True)
    print("members", len(members), "bytes", receipt["member_bytes"], flush=True)
    print("inventory", inventory, "sha256", receipt["members_sha256"], flush=True)
    print("receipt", receipt_path, "sha256", sha_bytes(receipt_bytes), flush=True)


if __name__ == "__main__":
    main()
