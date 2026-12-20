"""Full-size synthetic scorer -> fresh-process amended replay certification.

Creates synthetic heads/features/labels from explicit algebra; never opens the
real feature cache, E3 head bytes, primary labels, or escrow. No fitting occurs.
Only synthetic identity constants are substituted in the fixture subprocess.
Production scoring code, numerical gates, row counts and bootstrap stay intact.
"""
import argparse
import ast
import hashlib
import json
import os
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
LAB = Path(r"C:\Users\shuga\.codex\worktrees\e4-0-contract-work\clean-rust\experiments\fas-frozen-observer-bundle-engineering-v01")
RUNNER_ROOT = LAB / "source/scripts/e4_fresh_scorer_ledger_v02"
ROOT = Path(r"C:\phoenix-data\chief-e4-synthetic-scorer-replay-20261019-v2")
FREEZE_ROOT = HERE / "inbox/20261019/e4-0-replay-compatibility-v2"
BUNDLE = FREEZE_ROOT / "SOURCE-FREEZE-v1.json"
TASKS = {"context_identity": ("context_term_id", 32, 0),
         "entity_identity": ("entity_term_id", 32, 32),
         "relation": ("relation_id", 2, 64),
         "observed_state": ("state_id", 3, 66),
         "exact_target": ("exact_target", 3, 69)}


def ident(path):
    with path.open("rb") as stream:
        return {"path": str(path.resolve()), "sha256": "sha256:" + hashlib.file_digest(stream, "sha256").hexdigest(),
                "bytes": path.stat().st_size}


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("x", encoding="utf-8") as stream:
        json.dump(value, stream, indent=2, allow_nan=False)
        stream.write("\n")


def verify_amendment():
    original = LAB / "source/scripts/e4_independent_audit_v04"
    amended = HERE / "e4_independent_replay_ledger_v1"
    proposal = json.loads((HERE / "inbox/20261019/e4-0-operational-handoff-v1/REPLAY-COMPATIBILITY-PROPOSAL-v1.json").read_bytes())
    assert ident(original / "replay.py")["sha256"] == proposal["original_sha256"]
    assert ident(amended / "replay.py")["sha256"] == proposal["proposed_source_sha256"]
    for name in ("__init__.py", "constants.py", "integrity.py"):
        assert (original / name).read_bytes() == (amended / name).read_bytes()
    old, new = ast.parse((original / "replay.py").read_bytes()), ast.parse((amended / "replay.py").read_bytes())
    unchanged = []
    for node in old.body:
        if isinstance(node, ast.FunctionDef) and node.name != "audit_scoring_stage":
            other = next(n for n in new.body if isinstance(n, ast.FunctionDef) and n.name == node.name)
            assert ast.dump(node, include_attributes=False) == ast.dump(other, include_attributes=False)
            unchanged.append(node.name)
    # Remove only the approved old/new receipt block and compare the complete AST.
    old_fn = next(n for n in old.body if isinstance(n, ast.FunctionDef) and n.name == "audit_scoring_stage")
    new_fn = next(n for n in new.body if isinstance(n, ast.FunctionDef) and n.name == "audit_scoring_stage")
    start = next(i for i, n in enumerate(old_fn.body) if isinstance(n, ast.If)
                 and "primary_label_file_open_count" in ast.unparse(n.test))
    old_fn.body[start:start + 1] = []
    new_start = next(i for i, n in enumerate(new_fn.body) if isinstance(n, ast.If)
                     and "unexpected Ledger scoring terminal schema" in ast.unparse(n))
    end = next(i for i, n in enumerate(new_fn.body) if isinstance(n, ast.If)
               and "terminal_disposition" in ast.unparse(n.test))
    new_fn.body[new_start:end] = []
    assert ast.dump(old, include_attributes=False) == ast.dump(new, include_attributes=False)
    old_runner = LAB / "source/scripts/e4_fresh_scorer_ledger_v01/run_scoring.py"
    new_runner = RUNNER_ROOT / "run_scoring.py"
    assert ident(old_runner)["sha256"] == "sha256:a5741b45e15df917105d94428d83925aa1ad6615c3b9cbad774da212223992e2"
    assert ident(new_runner)["sha256"] == "sha256:75ef5a55ead619beea41eab2f9bd9bde7660d922b709a3b3d51288b6bae6cc6a"
    before, after = ast.parse(old_runner.read_bytes()), ast.parse(new_runner.read_bytes())
    fn = next(n for n in after.body if isinstance(n, ast.FunctionDef) and n.name == "process_peak_memory")
    fn.body = [n for n in fn.body if not (isinstance(n, ast.Assign) and any(ast.unparse(t) in {"psapi.GetProcessMemoryInfo.argtypes", "psapi.GetProcessMemoryInfo.restype"} for t in n.targets))]
    assert ast.dump(before, include_attributes=False) == ast.dump(after, include_attributes=False)
    assert (RUNNER_ROOT / "ledger_adapter.py").read_bytes() == (old_runner.parent / "ledger_adapter.py").read_bytes()
    return unchanged


def fixture():
    import numpy as np
    sys.path.insert(0, str(RUNNER_ROOT))
    import ledger_adapter as adapter
    from test_adapter import make_invocation, make_delivery
    ROOT.mkdir(parents=True, exist_ok=False)
    heads_root = ROOT / "heads"
    heads_root.mkdir()
    manifest_path, label_path = ROOT / "population-row-manifest.jsonl", ROOT / "synthetic-primary.jsonl"
    cache_path = ROOT / "features.f32le"
    quartets, total_rows = 18667, 149336
    cache = np.memmap(cache_path, dtype="<f4", mode="w+", shape=(total_rows, 2048))
    cache[:] = 0
    labels, manifest = [], []
    variants = ("A", "C", "E", "P")
    with manifest_path.open("xb") as stream:
        for q in range(quartets):
            context, entity = (q // 32) % 32, q % 32
            state, relation = q % 3, q % 2
            for surface_index, (surface, partition) in enumerate([
                    ("PRIMARY_SEEN", "PRIMARY_TERMINAL"), ("HELDOUT_TEMPLATE", "TEMPLATE_ESCROW")]):
                for v, variant in enumerate(variants):
                    context_id = context // 16 * 16 + (context % 16 + 7) % 16 if variant == "C" else context
                    entity_id = entity // 16 * 16 + (entity % 16 + 7) % 16 if variant == "E" else entity
                    index = q * 8 + surface_index * 4 + v
                    row = {"row_index": index, "row_id": f"synthetic-{q}:{surface}:{variant}",
                           "quartet_id": f"synthetic-{q}", "variant_id": variant,
                           "surface_id": surface, "truth_partition": partition}
                    manifest.append(row)
                    stream.write(json.dumps(row, separators=(",", ":")).encode() + b"\n")
                    stratum = {(False, False): "IN_DOMAIN", (True, False): "CONTEXT_NOVEL",
                               (False, True): "ENTITY_NOVEL", (True, True): "BOTH_NOVEL"}[(context_id >= 16, entity_id >= 16)]
                    label = {"row_id": row["row_id"], "quartet_id": row["quartet_id"], "variant_id": variant,
                             "context_term_id": context_id, "entity_term_id": entity_id, "relation_id": relation,
                             "state_id": state, "exact_target": state, "target_candidate_identity": state,
                             "candidate_identity_order": [0, 1, 2], "score_strata": stratum,
                             "both_terms_train_side": context_id < 16 and entity_id < 16}
                    if surface_index == 0:
                        labels.append(label)
                    for task_index, (task, (field, classes, offset)) in enumerate(TASKS.items()):
                        value = label[field]
                        # Nontrivial controlled errors exercise nonconstant bootstrap arrays.
                        if q % (101 + task_index * 2) == 0 and v == task_index % 4:
                            value = (value + 1) % classes
                        cache[index, offset + value] = 1
    cache.flush()
    del cache
    label_bytes = b"".join(json.dumps(row, separators=(",", ":")).encode() + b"\n" for row in labels)
    label_path.write_bytes(label_bytes)
    head_entries, head_ids = [], {}
    for task, (_field, classes, offset) in TASKS.items():
        weights = np.zeros((classes, 2048), dtype="<f4")
        weights[np.arange(classes), offset + np.arange(classes)] = 1
        for kind, array in [("mean", np.zeros(2048, dtype="<f4")), ("scale", np.ones(2048, dtype="<f4")),
                            ("weight", weights), ("bias", np.zeros(classes, dtype="<f4"))]:
            path = heads_root / f"{task}.{kind}.f32le"
            array.tofile(path)
            entry = ident(path)
            head_ids[path.name] = [entry["sha256"][7:], entry["bytes"]]
            head_entries.append({"artifact_id": f"e3_v02_{task}_{kind}", **entry, "sha256": entry["sha256"][7:]})
    h = hashlib.sha256()
    for e in sorted(head_entries, key=lambda x: x["artifact_id"]):
        h.update(f'{e["artifact_id"]}\t{e["bytes"]}\t{e["sha256"]}\n'.encode())
    head_seal = heads_root / "synthetic-e3-seal.json"
    write_json(head_seal, {"root_sha256": h.hexdigest(), "entries": head_entries})
    attempt_root = ROOT / "attempt"
    attempt_root.mkdir()
    invocation = make_invocation(attempt_root, "synthetic-exposure-only-no-library-contact")
    delivery = make_delivery(label_bytes, attempt_root, invocation["exposure_event_id"], len(labels))
    invocation_path = attempt_root / "ledger-inputs/scoring-invocation-v01.json"
    delivery_path = attempt_root / "ledger-inputs/panel-delivery-v01.json"
    write_json(invocation_path, invocation)
    write_json(delivery_path, delivery)
    bindings = {"FEATURE_CACHE_SHA256": ident(cache_path)["sha256"][7:], "FEATURE_CACHE_BYTES": cache_path.stat().st_size,
                "FEATURE_CACHE_ROWS": total_rows, "POPULATION_ROW_MANIFEST_SHA256": ident(manifest_path)["sha256"][7:],
                "POPULATION_ROW_MANIFEST_BYTES": manifest_path.stat().st_size,
                "PRIMARY_LABEL_SOURCE_SHA256": hashlib.sha256(label_bytes).hexdigest(),
                "PRIMARY_LABEL_SOURCE_BYTES": len(label_bytes), "PRIMARY_LABEL_ROWS": len(labels), "E3_HEAD_FILES": head_ids}
    write_json(ROOT / "FIXTURE-BINDINGS.json", bindings)
    return {"total_rows": total_rows, "primary_rows": len(labels), "quartets": quartets,
            "head_seal": str(head_seal), "head_root": h.hexdigest(), "feature_cache": str(cache_path),
            "manifest": str(manifest_path), "labels": str(label_path)}


def score_fixture():
    sys.path.insert(0, str(RUNNER_ROOT))
    import ledger_adapter as adapter
    import run_scoring as runner
    bindings = json.loads((ROOT / "FIXTURE-BINDINGS.json").read_bytes())
    bindings["E3_HEAD_FILES"] = {k: tuple(v) for k, v in bindings["E3_HEAD_FILES"].items()}
    with patch.multiple(adapter, **bindings):
        return runner.main(["--invocation", str(ROOT / "attempt/ledger-inputs/scoring-invocation-v01.json"),
                            "--delivery", str(ROOT / "attempt/ledger-inputs/panel-delivery-v01.json"),
                            "--panel-file", str(ROOT / "attempt/ledger-inputs/primary-panel-e4-v01.jsonl"),
                            "--feature-cache", str(ROOT / "features.f32le"), "--row-manifest", str(ROOT / "population-row-manifest.jsonl"),
                            "--e3-head-root", str(ROOT / "heads"), "--output-root", str(ROOT / "score-output")])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--score-fixture", action="store_true")
    args = parser.parse_args()
    if args.score_fixture:
        raise SystemExit(score_fixture())
    unchanged = verify_amendment()
    FREEZE_ROOT.mkdir(parents=True, exist_ok=False)
    import numpy as np
    import torch
    sources = [HERE / "run_e4_ledger_replay_v1.py", *sorted((HERE / "e4_independent_replay_ledger_v1").glob("*.py"))]
    freeze = {"schema": "CHIEF_E4_LEDGER_REPLAY_SOURCE_FREEZE_V1", "sources": [ident(p) for p in sources],
              "runtime_versions": [sys.version.split()[0], np.__version__, torch.__version__],
              "unchanged_numerical_and_validation_functions": unchanged,
              "owner_decision": ["Approve receipt-only amendment and synthetic rehearsal", "Approve telemetry-only version and fresh rehearsal"],
              "scoring_sources": [ident(RUNNER_ROOT / n) for n in ("run_scoring.py", "ledger_adapter.py")],
              "original_frozen_auditor_unchanged": True, "fixture_generator": ident(Path(__file__))}
    write_json(BUNDLE, freeze)
    print("Creating full-size synthetic fixture", flush=True)
    fixture_info = fixture()
    write_json(FREEZE_ROOT / "FIXTURE-MANIFEST-v1.json", fixture_info)
    env = {**os.environ, "PYTHONDONTWRITEBYTECODE": "1"}
    print("Starting frozen scorer production entry point on synthetic identities", flush=True)
    with (ROOT / "SCORER.stdout.log").open("xb") as stdout, (ROOT / "SCORER.stderr.log").open("xb") as stderr:
        scoring = subprocess.run([sys.executable, "-B", str(Path(__file__)), "--score-fixture"], stdout=stdout, stderr=stderr, env=env)
    if scoring.returncode:
        write_json(FREEZE_ROOT / "STOP-v1.json", {"stage": "synthetic-scorer", "exit_code": scoring.returncode})
        raise SystemExit(scoring.returncode)
    score_root = ROOT / "score-output"
    score_seal = score_root / "score/stage-seal-v01.json"
    score = json.loads(score_seal.read_bytes())
    inputs = [ident(score_seal), ident(Path(fixture_info["feature_cache"])), ident(Path(fixture_info["manifest"])), ident(Path(fixture_info["head_seal"]))]
    inputs += [ident(score_root / e["path"]) for e in score["entries"]]
    inputs += [ident(Path(e["path"])) for e in json.loads(Path(fixture_info["head_seal"]).read_bytes())["entries"]]
    request = {"schema": "CHIEF_E4_LEDGER_REPLAY_REQUEST_V1", "purpose": "synthetic-certification",
               "run_root": str(score_root), "score_seal_path": str(score_seal),
               "contract_sha256": score["contract_sha256"], "contract_root_sha256": score["contract_seal_root_sha256"],
               "expected_predecessors": score["exact_predecessor_roots"],
               "feature_cache_path": fixture_info["feature_cache"], "population_manifest_path": fixture_info["manifest"],
               "e3_seal_path": fixture_info["head_seal"], "expected_e3_root": fixture_info["head_root"],
               "expected_rows": fixture_info["total_rows"], "inputs": inputs,
               "authority": {"authorization_id": "synthetic-only-no-live-library-grant",
                             "grant_verification": "LEDGER_VERIFIED_BY_WORKER"}}
    request_path, output = ROOT / "REPLAY-REQUEST.json", ROOT / "REPLAY-RECEIPT.json"
    write_json(request_path, request)
    print("Starting complete amended replay in a fresh process", flush=True)
    with (ROOT / "REPLAY.stdout.log").open("xb") as stdout, (ROOT / "REPLAY.stderr.log").open("xb") as stderr:
        replayed = subprocess.run([sys.executable, "-B", str(HERE / "run_e4_ledger_replay_v1.py"),
                                   "--request", str(request_path), "--bundle", str(BUNDLE), "--output", str(output)],
                                  stdout=stdout, stderr=stderr, env=env)
    if replayed.returncode:
        write_json(FREEZE_ROOT / "STOP-v1.json", {"stage": "synthetic-replay", "exit_code": replayed.returncode})
        raise SystemExit(replayed.returncode)
    result = json.loads(output.read_bytes())
    arrays = np.load(score_root / "score/bootstrap-v01.npz", allow_pickle=False)
    nonconstant = {name: bool(np.ptp(arrays[name]) > 0) for name in arrays.files}
    assert all(nonconstant.values()) and result["result"]["all_checks_passed"]
    report = {"schema": "CHIEF_E4_LEDGER_REPLAY_SYNTHETIC_CERTIFICATION_V1", "status": "PASS",
              "recorded_utc": datetime.now(timezone.utc).isoformat(), "fixture": fixture_info,
              "scorer_exit": scoring.returncode, "replay_exit": replayed.returncode,
              "scorer_entrypoint": str(RUNNER_ROOT / "run_scoring.py"), "replay_entrypoint": str(HERE / "run_e4_ledger_replay_v1.py"),
              "source_manifest": ident(BUNDLE), "fixture_generator": ident(Path(__file__)),
              "replay_receipt": ident(output), "replay_result": result["result"],
              "all_eight_bootstrap_arrays_nonconstant": nonconstant,
              "real_features_or_heads_or_labels_read": False, "trained_model_execution": False,
              "synthetic_head_arithmetic": True, "production_numerical_gates_unchanged": True,
              "synthetic_identity_substitutions": ident(ROOT / "FIXTURE-BINDINGS.json"),
              "original_qualification_or_scientific_result": False}
    verify_amendment()
    write_json(FREEZE_ROOT / "SYNTHETIC-CERTIFICATION-v1.json", report)
    print(json.dumps({"status": "PASS", "report": str(FREEZE_ROOT / "SYNTHETIC-CERTIFICATION-v1.json")}), flush=True)


if __name__ == "__main__":
    main()
