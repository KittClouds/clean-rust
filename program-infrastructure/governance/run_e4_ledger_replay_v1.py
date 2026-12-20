"""Input consumer for Chief's separately authorized, output-only E4 replay.

Authority, leases and process fencing belong to the existing Library executor.
This program cannot issue authority or retrieve original protected truth.
"""
import argparse
import hashlib
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
import torch

from e4_independent_replay_ledger_v1 import replay

PACKAGE = Path(__file__).parent / "e4_independent_replay_ledger_v1"
SOURCE_NAMES = {"__init__.py", "constants.py", "integrity.py", "replay.py"}


def require(condition, detail):
    if not condition:
        raise RuntimeError(detail)


def read_json(path):
    def unique(items):
        out = {}
        for key, value in items:
            require(key not in out, "duplicate JSON field")
            out[key] = value
        return out
    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique)


def identity(path):
    require(path.is_file() and not path.is_symlink(), "missing or linked replay input: " + str(path))
    with path.open("rb") as stream:
        return "sha256:" + hashlib.file_digest(stream, "sha256").hexdigest(), path.stat().st_size


def source_bundle(path):
    manifest = read_json(path)
    require(manifest["schema"] == "CHIEF_E4_LEDGER_REPLAY_SOURCE_FREEZE_V1", "replay bundle schema")
    require({p.name for p in PACKAGE.iterdir() if p.is_file()} == SOURCE_NAMES,
            "replay package membership differs from approved closure")
    actual_sources = {str((PACKAGE / name).resolve()) for name in SOURCE_NAMES} | {str(Path(__file__).resolve())}
    sources = manifest["sources"]
    require(len(sources) == len(actual_sources) and {s["path"] for s in sources} == actual_sources,
            "transitive replay source manifest membership differs")
    for source in sources:
        require(identity(Path(source["path"])) == (source["sha256"], source["bytes"]), "replay source hash differs")
    require([sys.version.split()[0], np.__version__, torch.__version__] == manifest["runtime_versions"],
            "replay runtime versions differ")
    require(not torch.cuda.is_initialized(), "CPU replay refuses initialized CUDA")
    return manifest


def verify_inputs(request):
    entries = request["inputs"]
    declared = {str(Path(e["path"]).resolve(strict=True)) for e in entries}
    require(len(declared) == len(entries), "duplicate replay input identity")
    for entry in entries:
        require(identity(Path(entry["path"])) == (entry["sha256"], entry["bytes"]), "replay input bytes changed")
    root = Path(request["run_root"]).resolve(strict=True)
    score_seal = Path(request["score_seal_path"]).resolve(strict=True)
    head_seal = Path(request["e3_seal_path"]).resolve(strict=True)
    score = read_json(score_seal)
    heads = read_json(head_seal)
    required = {str(p.resolve(strict=True)) for p in
                (score_seal, head_seal, Path(request["feature_cache_path"]), Path(request["population_manifest_path"]))}
    for entry in score["entries"]:
        member = (root / entry["path"]).resolve(strict=True)
        require(member.is_relative_to(root), "score entry escaped its output root")
        required.add(str(member))
    head_ids = {f"e3_v02_{task}_{kind}" for task in replay.TASKS for kind in ("mean", "scale", "weight", "bias")}
    head_entries = [e for e in heads["entries"] if e.get("artifact_id") in head_ids]
    require({e["artifact_id"] for e in head_entries} == head_ids and len(head_entries) == 20, "head membership differs")
    required.update(str(Path(e["path"]).resolve(strict=True)) for e in head_entries)
    require(declared == required, "complete replay input manifest membership differs")


def execute(request_path, bundle_path, output):
    require(not output.exists(), "replay output must be absent and create-only")
    bundle = source_bundle(bundle_path)
    request = read_json(request_path)
    fields = {"schema", "purpose", "run_root", "score_seal_path", "contract_sha256", "contract_root_sha256",
              "expected_predecessors", "feature_cache_path", "population_manifest_path", "e3_seal_path",
              "expected_e3_root", "expected_rows", "inputs", "authority"}
    require(set(request) == fields and request["schema"] == "CHIEF_E4_LEDGER_REPLAY_REQUEST_V1", "replay request schema")
    require(request["purpose"] in {"synthetic-certification", "independent-scoring-replay"}, "replay purpose")
    require(request["authority"].get("grant_verification") == "LEDGER_VERIFIED_BY_WORKER"
            and request["authority"].get("authorization_id"), "replay lacks external executor handoff")
    verify_inputs(request)
    result = replay.audit_scoring_stage(
        score_seal_path=Path(request["score_seal_path"]), run_root=Path(request["run_root"]),
        contract_sha256=request["contract_sha256"], contract_root_sha256=request["contract_root_sha256"],
        expected_predecessors=request["expected_predecessors"], feature_cache_path=Path(request["feature_cache_path"]),
        population_manifest_path=Path(request["population_manifest_path"]), e3_seal_path=Path(request["e3_seal_path"]),
        expected_e3_root=request["expected_e3_root"], expected_rows=request["expected_rows"])
    require(not torch.cuda.is_initialized(), "CUDA initialized during CPU replay")
    receipt = {"schema": "CHIEF_E4_LEDGER_REPLAY_RECEIPT_V1", "purpose": request["purpose"],
               "result": result, "authority": request["authority"],
               "request_sha256": identity(request_path)[0], "source_manifest_sha256": identity(bundle_path)[0],
               "amended_replay_sha256": next(s["sha256"] for s in bundle["sources"] if s["path"].endswith("replay.py")),
               "runtime_versions": bundle["runtime_versions"], "cuda_initialized": False,
               "created_utc": datetime.now(timezone.utc).isoformat()}
    output.parent.mkdir(parents=True, exist_ok=True)
    with output.open("x", encoding="utf-8") as stream:
        json.dump(receipt, stream, indent=2, allow_nan=False)
        stream.write("\n")
    return receipt


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--request", type=Path, required=True)
    parser.add_argument("--bundle", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    try:
        receipt = execute(args.request, args.bundle, args.output)
    except Exception as exc:
        if not args.output.exists():
            args.output.parent.mkdir(parents=True, exist_ok=True)
            with args.output.open("x", encoding="utf-8") as stream:
                json.dump({"status": "STOPPED", "error": type(exc).__name__ + ": " + str(exc)}, stream, indent=2)
        raise
    print(json.dumps({"status": receipt["result"]["status"], "output": str(args.output)}))


if __name__ == "__main__":
    main()
