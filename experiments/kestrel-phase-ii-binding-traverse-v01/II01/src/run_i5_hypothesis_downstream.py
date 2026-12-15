"""Run bounded frozen downstream inference for I5 alternatives on the locked continuity panel."""
from __future__ import annotations

import gzip
import hashlib
import importlib.util
import json
import sys
import time
from pathlib import Path

import numpy as np
import torch


ROOT = Path(__file__).resolve().parents[4]
II01 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II01"
SOURCE_DIR = II01 / "src"
sys.path.insert(0, str(SOURCE_DIR))
import extract_native_pair_scores as gen  # noqa: E402
import run_i4_downstream as i4run  # noqa: E402

HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01")
I5_DIR = HEAVY / "predictions/I5/attempt-001"
I4_DIR = HEAVY / "predictions/I4/attempt-001"
I5_DOWNSTREAM_DIR = HEAVY / "predictions/I5/downstream-64/attempt-003"
PHASE0_LOCK = (ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/"
               "revisions/release-13/phase0-capability-anatomy/diagnostics/K2_PRETRAINED_seed101_subset16/"
               "PHASE0_DIAGNOSTIC_LOCK.json")
CONTRACT = II01 / "II01-I5-DOWNSTREAM-CONTRACT-V07.json"
SEEDS = (101, 202, 303)


def sha(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def verify_contract(lock: dict) -> tuple[set[str], dict[str, str]]:
    if sha(Path(__file__)) != lock["runner_script_sha256"]:
        raise RuntimeError("I5 downstream runner differs from frozen contract")
    if sha(gen.CONTRACT) != lock["parent_execution_contract_sha256"]:
        raise RuntimeError("parent execution contract changed")
    parent = json.loads(gen.CONTRACT.read_text(encoding="utf-8"))
    gen.verify_contract(parent)
    if sha(PHASE0_LOCK) != lock["phase0_lock_sha256"]:
        raise RuntimeError("continuity panel lock hash mismatch")
    if sha(I5_DIR / "II01-I5-HYPOTHESIS-MANIFEST.json") != lock["hypothesis_manifest_sha256"]:
        raise RuntimeError("I5 hypothesis manifest mismatch")
    if sha(I5_DIR / "II01-I5-PREDICTION-AUDIT-CORRECTION-V01.json") != lock["top1_parity_correction_sha256"]:
        raise RuntimeError("I5 top-1 parity correction mismatch")
    i4_manifest_path = I4_DIR / "II01-I4-DOWNSTREAM-MANIFEST.json"
    if sha(i4_manifest_path) != lock["i4_downstream_manifest_sha256"]:
        raise RuntimeError("I4 downstream manifest mismatch")
    i4_manifest = json.loads(i4_manifest_path.read_text(encoding="utf-8"))
    pair_manifest_path = HEAVY / "predictions/IA04-V2/attempt-003/II01-NATIVE-PAIR-SCORE-MANIFEST.json"
    if sha(pair_manifest_path) != lock["pair_manifest_sha256"]:
        raise RuntimeError("native pair-score manifest mismatch")
    for seed in SEEDS:
        file_row = i4_manifest["per_seed"][str(seed)]
        i4_path = Path(file_row["i4_prediction_path"])
        if sha(i4_path) != file_row["i4_prediction_sha256"] or sha(i4_path) != lock["i4_downstream_files"][str(seed)]["sha256"]:
            raise RuntimeError(f"I4 prediction file mismatch for seed {seed}")
        pair_file = Path(lock["pair_files"][str(seed)]["path"])
        if sha(pair_file) != lock["pair_files"][str(seed)]["sha256"]:
            raise RuntimeError(f"pair-score file mismatch for seed {seed}")
        hyp_path = I5_DIR / f"seed-{seed}-hypotheses.jsonl"
        if sha(hyp_path) != lock["hypothesis_files"][str(seed)]["sha256"]:
            raise RuntimeError(f"I5 hypothesis file mismatch for seed {seed}")
    roots = set(lock["continuity_roots"])
    source_rows = read_jsonl(gen.DATA / "source_map.jsonl")
    selected = {row["document_id"] for row in source_rows if row["counterfactual_root_id"] in roots}
    if selected != set(lock["continuity_documents"]):
        raise RuntimeError("continuity document selection does not match locked roots")
    if len(selected) != 64 or len(roots) != 16:
        raise RuntimeError("continuity subset must be 16 roots / 64 documents")
    return selected, {row["document_id"]: row["counterfactual_root_id"]
                      for row in source_rows if row["document_id"] in selected}


@torch.inference_mode()
def main() -> None:
    lock = json.loads(CONTRACT.read_text(encoding="utf-8"))
    selected, root_by_doc = verify_contract(lock)
    if I5_DOWNSTREAM_DIR.exists() and any(I5_DOWNSTREAM_DIR.iterdir()):
        raise FileExistsError(f"refusing to overwrite {I5_DOWNSTREAM_DIR}")
    I5_DOWNSTREAM_DIR.mkdir(parents=True, exist_ok=True)
    torch.set_num_threads(4)
    torch.use_deterministic_algorithms(True)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.set_float32_matmul_precision("highest")
    pred, core, infer = gen.runtime_modules()
    inputs = gen.read_jsonl(gen.DATA / "input.jsonl")
    index = json.loads((gen.FEATURES / "dev-index.json").read_text(encoding="utf-8"))
    train_index = json.loads((gen.FEATURES / "train-index.json").read_text(encoding="utf-8"))
    cache = np.load(gen.FEATURES / "features.f32.npy", mmap_mode="r")
    if len(inputs) != len(index) or len(inputs) != 640:
        raise RuntimeError("input and feature index population mismatch")
    index_by_doc = {row["document_id"]: (pos, row) for pos, row in enumerate(index)}
    input_by_doc = {row["document_id"]: row for row in inputs}
    if not selected <= set(index_by_doc) or not selected <= set(input_by_doc):
        raise RuntimeError("continuity document missing from feature or input index")
    i4_manifest = json.loads((I4_DIR / "II01-I4-DOWNSTREAM-MANIFEST.json").read_text(encoding="utf-8"))
    pair_manifest = json.loads((HEAVY / "predictions/IA04-V2/attempt-003/II01-NATIVE-PAIR-SCORE-MANIFEST.json").read_text(encoding="utf-8"))
    started, cpu_started = time.perf_counter(), time.process_time()
    result = {"schema": "kestrel.ii01.i5-downstream-manifest.v1", "status": "running",
              "downstream_contract_sha256": sha(CONTRACT), "hypothesis_manifest_sha256": lock["hypothesis_manifest_sha256"],
              "i4_downstream_manifest_sha256": lock["i4_downstream_manifest_sha256"],
              "continuity_roots": sorted(lock["continuity_roots"]), "documents_per_seed": len(selected),
              "encoder_forward_passes": 0, "optimizer_updates": 0, "per_seed": {}}
    total_candidate_checks = total_pair_checks = total_alternatives = 0
    for seed in SEEDS:
        model = gen.load_model(seed, core, infer)
        saved_path = gen.PARENT_HEAVY / f"runs/IA04/inference/dev/IA04-V2/seed-{seed}/candidate_scores.npz"
        saved_scores = np.load(saved_path, allow_pickle=False)
        pair_path = HEAVY / f"predictions/IA04-V2/attempt-003/seed-{seed}-pairwise.jsonl.gz"
        with gzip.open(pair_path, "rt", encoding="utf-8") as stream:
            pair_rows = {row["document_id"]: row for row in (json.loads(line) for line in stream if line)}
        hyp_rows = {row["document_id"]: row for row in read_jsonl(I5_DIR / f"seed-{seed}-hypotheses.jsonl")}
        i4_rows = {row["document_id"]: row for row in read_jsonl(I4_DIR / f"seed-{seed}-i4-predictions.jsonl")}
        output_path = I5_DOWNSTREAM_DIR / f"seed-{seed}-continuity-alternatives.jsonl"
        candidate_exact = pair_exact = native_exact = alternative_count = 0
        with output_path.open("x", encoding="utf-8", newline="\n") as out:
            for doc in sorted(selected):
                if doc not in pair_rows or doc not in hyp_rows or doc not in i4_rows:
                    raise RuntimeError(f"missing committed prediction packet for {seed}/{doc}")
                input_pos, meta = index_by_doc[doc]
                source = input_by_doc[doc]
                pair_row = pair_rows[doc]
                hypotheses = hyp_rows[doc]["document_hypotheses"][:4]
                a, b = int(meta["start"]), int(meta["start"] + meta["length"])
                states = torch.from_numpy(np.array(cache[-1, a:b, :], copy=True)).to(gen.DEVICE)
                span_cache = {}
                decoded, scores, _keys, _capped = infer.score_candidates(core, pred, model, "IA04", states,
                                                                           source["text"], meta["offsets_char"], span_cache)
                if not np.array_equal(scores, saved_scores[f"doc_{input_pos}"]):
                    raise RuntimeError(f"cached candidate score parity failed for {seed}/{doc}")
                candidate_exact += 1
                captured: list[list[float]] = []
                original_pair = model.pair

                def pair_capture(left, right):
                    logits = original_pair(left, right)
                    captured.append(logits.detach().to(device="cpu", dtype=torch.float32).tolist())
                    return logits

                model.pair = pair_capture
                try:
                    _nodes, _order, _clusters, _pairs = pred.form_predicted_nodes(model, decoded)
                finally:
                    model.pair = original_pair
                if len(captured) != len(pair_row["pairs"]) or any(
                    not np.array_equal(np.asarray(got, dtype=np.float32), np.asarray(saved["logits"], dtype=np.float32))
                    for got, saved in zip(captured, pair_row["pairs"], strict=True)
                ):
                    raise RuntimeError(f"pair-logit parity failed for {seed}/{doc}")
                pair_exact += 1
                if not hypotheses:
                    raise RuntimeError(f"no I5 partition hypothesis for {seed}/{doc}")
                pair_results = {(p["i"], p["j"]): {"class": p["predicted_class"], "prob": p["probabilities"]}
                                for p in pair_row["pairs"]}
                indices = hyp_rows[doc]["resolved_mention_indices"]
                c2b = pred.c2b_map(source["text"])
                for hypothesis in hypotheses[1:]:
                    nodes, order, clusters = i4run.load_partition_nodes(
                        decoded, pair_results, indices, hypothesis["partition_labels"])
                    mentions, entities, unresolved = pred.node_output_mentions(decoded, nodes, clusters,
                                                                                  meta["offsets_char"], c2b)
                    records, cap_dropped, raw_records = pred.decode_records(
                        model, states, nodes, order, source["text"], meta["offsets_char"], c2b, span_cache)
                    prediction = {"schema_version": "ff-kestrel-00n.semantic-output.v6", "document_id": doc,
                        "document_utf8_bytes": len(source["text"].encode("utf-8")),
                        "annotation_completeness": "complete_within_ontology", "coverage_notes": [],
                        "mentions": mentions, "entity_clusters": entities,
                        "unresolved_references": unresolved, "semantic_records": records}
                    out.write(json.dumps({"document_id": doc, "seed": seed, "rank": hypothesis["rank"],
                        "partition_score": hypothesis["score"], "prediction": prediction,
                        "candidate_inventory_count": len(_keys), "candidate_cap_activated": bool(_capped),
                        "uncapped_positive_record_candidates": raw_records,
                        "candidate_record_cap_dropped": cap_dropped}, ensure_ascii=False,
                        separators=(",", ":")) + "\n")
                    alternative_count += 1
        saved_scores.close()
        result["per_seed"][str(seed)] = {"selected_documents": len(selected), "candidate_score_arrays_bit_identical": candidate_exact,
            "pair_logits_bit_identical": pair_exact, "alternate_hypotheses_executed": alternative_count,
            "alternative_prediction_path": str(output_path), "alternative_prediction_sha256": sha(output_path),
            "alternative_prediction_bytes": output_path.stat().st_size}
        total_candidate_checks += candidate_exact
        total_pair_checks += pair_exact
        total_alternatives += alternative_count
        model.cpu()
        del model
    result["per_seed"] = per_seed
    result["candidate_score_parity_documents"] = total_candidate_checks
    result["pair_logit_parity_documents"] = total_pair_checks
    result["alternate_hypotheses_executed"] = total_alternatives
    result["elapsed_seconds"] = round(time.perf_counter() - started, 3)
    result["process_cpu_seconds"] = round(time.process_time() - cpu_started, 3)
    result["status"] = "bounded_hypothesis_downstream_predictions_committed"
    manifest_path = I5_DOWNSTREAM_DIR / "II01-I5-DOWNSTREAM-MANIFEST.json"
    manifest_path.write_text(json.dumps(result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": result["status"], "manifest": str(manifest_path),
                      "manifest_sha256": sha(manifest_path), "elapsed_seconds": result["elapsed_seconds"],
                      "process_cpu_seconds": result["process_cpu_seconds"], "per_seed": per_seed}, sort_keys=True))


if __name__ == "__main__":
    main()
