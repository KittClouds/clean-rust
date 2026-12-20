"""Score committed IA03 pointwise candidates against TRAIN or DEV annotations."""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
from collections import defaultdict
from pathlib import Path

import numpy as np


ROOT = Path(__file__).resolve().parents[4]
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT = REL / "pilot"
PACK = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\partitions\IA01-TRAIN-DATA-V02_COMPONENT_ALLOCATION")
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
CONTRACT = PHASE / "IA03/IA03_EXECUTION_CONTRACT_V01.json"


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def softmax(x: np.ndarray) -> np.ndarray:
    y = x.astype(np.float64) - np.max(x, axis=-1, keepdims=True)
    ex = np.exp(y)
    return ex / np.sum(ex, axis=-1, keepdims=True)


def sigmoid(x: np.ndarray) -> np.ndarray:
    x = x.astype(np.float64)
    out = np.empty_like(x)
    positive = x >= 0
    out[positive] = 1 / (1 + np.exp(-x[positive]))
    ex = np.exp(x[~positive])
    out[~positive] = ex / (1 + ex)
    return out


def average_precision(scores: np.ndarray, labels: np.ndarray) -> float:
    positives = int(labels.sum())
    if positives == 0:
        return 0.0
    order = np.argsort(-scores, kind="stable")
    s, y = scores[order], labels[order].astype(np.int64)
    tp = fp = 0
    previous_recall = 0.0
    ap = 0.0
    i = 0
    while i < len(s):
        j = i + 1
        while j < len(s) and s[j] == s[i]:
            j += 1
        group = y[i:j]
        tp += int(group.sum())
        fp += len(group) - int(group.sum())
        recall = tp / positives
        precision = tp / (tp + fp)
        ap += (recall - previous_recall) * precision
        previous_recall = recall
        i = j
    return float(ap)


def calibration(prob: np.ndarray, labels: np.ndarray, bins: int = 15) -> dict:
    if not len(prob):
        return {"n": 0, "brier": None, "ece": None}
    pred = prob >= 0.5
    edges = np.linspace(0, 1, bins + 1)
    ece = 0.0
    groups = []
    for i in range(bins):
        mask = (prob >= edges[i]) & ((prob <= edges[i + 1]) if i == bins - 1 else (prob < edges[i + 1]))
        if not np.any(mask):
            continue
        conf = float(prob[mask].mean())
        acc = float(labels[mask].mean())
        ece += float(mask.mean()) * abs(conf - acc)
        groups.append({"count": int(mask.sum()), "mean_probability": conf, "observed_rate": acc})
    return {"n": int(len(prob)), "brier": float(np.mean((prob - labels) ** 2)), "ece_15_equal_width": ece, "bins": groups}


def f1_counts(tp: int, fp: int, fn: int) -> dict:
    precision = tp / (tp + fp) if tp + fp else 0.0
    recall = tp / (tp + fn) if tp + fn else 0.0
    return {"tp": tp, "fp": fp, "fn": fn, "precision": precision, "recall": recall,
            "f1": 2 * precision * recall / (precision + recall) if precision + recall else 0.0}


def get_split_files(split: str):
    if split == "dev":
        folder = PILOT / "dataset-r13-unique-train-full-dev/dev"
        return folder / "targets.jsonl", folder / "source_map.jsonl", folder / "input.jsonl"
    folder = PACK / split
    return folder / "target.jsonl", folder / "source_map.jsonl", folder / "input.jsonl"


def metric_counts(predicted: set[tuple[int, int, str]], gold: set[tuple[int, int, str]]) -> dict:
    return f1_counts(len(predicted & gold), len(predicted - gold), len(gold - predicted))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", choices=("P0", "P1", "P2"))
    ap.add_argument("--seed", type=int, choices=(101, 202, 303), required=True)
    ap.add_argument("--split", choices=("train_validation", "train_calibration", "dev"), required=True)
    ap.add_argument("--lambda-exist", type=float, choices=(1.5, 2.0, 3.0))
    args = ap.parse_args()
    if args.mode == "P1" and args.lambda_exist is None:
        ap.error("P1 requires --lambda-exist")
    if args.mode != "P1" and args.lambda_exist is not None:
        ap.error("--lambda-exist applies only to P1")
    label = f"P1-lambda-{args.lambda_exist:g}" if args.mode == "P1" else args.mode
    source_dir = HEAVY / f"runs/IA03/inference/{args.split}/{label}/seed-{args.seed}"
    receipt_path = source_dir / "INFERENCE_RECEIPT.json"
    receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
    if receipt.get("status") != "predictions_committed_before_label_scoring" or receipt.get("gold_targets_read"):
        raise RuntimeError("inference artifact is not an eligible blind prediction commit")
    if receipt.get("contract_sha256") != sha256(CONTRACT) or receipt.get("source_script_sha256") != sha256(PHASE / "IA03/src/run_ia03_inference.py"):
        raise RuntimeError("inference code or contract identity differs from IA03 scoring contract")
    scores_path = source_dir / "candidate_scores.npz"
    manifest_path = source_dir / "candidate_manifest.jsonl"
    if sha256(scores_path) != receipt["candidate_scores_sha256"] or sha256(manifest_path) != receipt["candidate_manifest_sha256"]:
        raise RuntimeError("committed candidate score or manifest hash mismatch")
    target_path, source_path, input_path = get_split_files(args.split)
    targets, source_rows, inputs = read_jsonl(target_path), read_jsonl(source_path), read_jsonl(input_path)
    manifest = read_jsonl(manifest_path)
    if not (len(targets) == len(source_rows) == len(inputs) == len(manifest) == receipt["documents"]):
        raise RuntimeError("scoring population row counts mismatch")
    if any(r["document_id"] != m["document_id"] or r["document_id"] != x["document_id"] or r["document_id"] != y["document_id"]
           for r, m, x, y in zip(targets, manifest, inputs, source_rows, strict=True)):
        raise RuntimeError("scoring population identities mismatch")
    sys.path.insert(0, str(PILOT))
    from pilot_tasks import ENTITY_TYPES, build_targets
    from predict_r13 import all_span_keys, output_span, c2b_map
    indices = json.loads((PILOT / "features/pretrained/dev-index.json").read_text(encoding="utf-8")) if args.split == "dev" else read_jsonl(PACK / args.split / "feature_index.jsonl")
    if len(indices) != len(manifest):
        raise RuntimeError("score index rows mismatch")
    arrays = np.load(scores_path)
    if len(arrays.files) != len(manifest):
        raise RuntimeError("score file does not contain every document")

    all_primary, all_secondary, all_exist_prob, all_exist_labels = [], [], [], []
    all_multiclass_brier, all_type_conf, all_type_correct = [], [], []
    tp = fp = fn = wrong_type = 0
    boundary_tp = boundary_fp = boundary_fn = 0
    exact_docs = 0
    nested_total = nested_recovered = 0
    rank_hits = {k: 0 for k in (1, 3, 5, 10)}
    rank_total = local_rank1 = 0
    local_margins = []
    family_counts: dict[str, list[int]] = defaultdict(lambda: [0, 0, 0])
    root_counts: dict[str, list[int]] = defaultdict(lambda: [0, 0, 0])
    doc_rows = []

    for i, (target, source, inp, meta) in enumerate(zip(targets, source_rows, inputs, indices, strict=True)):
        key = f"doc_{i}"
        raw = np.asarray(arrays[key], dtype=np.float32)
        candidate_keys = [tuple(x) for x in manifest[i]["candidate_token_keys"]]
        expected_keys = all_span_keys(meta["offsets_char"], 32)
        if candidate_keys != expected_keys or raw.shape != (len(candidate_keys), 8):
            raise RuntimeError(f"candidate identity or score shape mismatch for document {i}")
        text = inp["text"]
        built = build_targets(text, target, meta["offsets_char"], max_mention_width=32, max_evidence_width=48)
        labels = np.asarray([0 if k not in built["mentions"] else ENTITY_TYPES.index(built["mentions"][k]["mention"]["entity_type"]) + 1 for k in candidate_keys], dtype=np.int64)
        if args.mode == "P2":
            existence = raw[:, 0].astype(np.float64)
            cond_logits = raw[:, 1:].astype(np.float64)
            cond_prob = softmax(cond_logits)
            pexist = sigmoid(existence)
            full_prob = np.column_stack((1 - pexist, pexist[:, None] * cond_prob))
            primary = existence
            secondary = None
            accepted = existence >= 0
            pred_type = cond_logits.argmax(-1) + 1
            margin = existence
            type_cond_prob = cond_prob
        else:
            full_prob = softmax(raw)
            primary = (np.logaddexp.reduce(raw[:, 1:].astype(np.float64), axis=-1) - raw[:, 0]) if args.mode == "P1" else (raw[:, 1:].max(-1) - raw[:, 0])
            secondary = (raw[:, 1:].max(-1) - raw[:, 0]) if args.mode == "P1" else (np.logaddexp.reduce(raw[:, 1:].astype(np.float64), axis=-1) - raw[:, 0])
            accepted = raw.argmax(-1) > 0
            pred_type = raw[:, 1:].argmax(-1) + 1
            margin = raw[np.arange(len(raw)), raw.argmax(-1)] - raw[:, 0]
            type_cond_prob = softmax(raw[:, 1:])
            pexist = 1 - full_prob[:, 0]
        all_primary.extend(primary.tolist())
        if secondary is not None:
            all_secondary.extend(secondary.tolist())
        all_exist_prob.extend(pexist.tolist())
        all_exist_labels.extend((labels > 0).astype(np.int8).tolist())
        one_hot = np.eye(8, dtype=np.float64)[labels]
        all_multiclass_brier.extend(np.sum((full_prob - one_hot) ** 2, axis=-1).tolist())
        pos = labels > 0
        if np.any(pos):
            conf = type_cond_prob[pos].max(-1)
            correct = type_cond_prob[pos].argmax(-1) == (labels[pos] - 1)
            all_type_conf.extend(conf.tolist())
            all_type_correct.extend(correct.astype(np.int8).tolist())

        # Candidate rank and local boundary diagnostics are based on committed scores.
        ordered = sorted(range(len(candidate_keys)), key=lambda j: (-float(primary[j]), candidate_keys[j][0], candidate_keys[j][1]))
        rank_by_index = {candidate_i: rank + 1 for rank, candidate_i in enumerate(ordered)}
        gold_idx = [j for j, y in enumerate(labels) if y > 0]
        rank_total += len(gold_idx)
        for j in gold_idx:
            rank = rank_by_index[j]
            for k in rank_hits:
                if rank <= k:
                    rank_hits[k] += 1
            a, b = candidate_keys[j]
            local = [q for q, (c, d) in enumerate(candidate_keys) if (c, d) != (a, b) and abs(c-a) <= 1 and abs(d-b) <= 1]
            local_scores = [float(primary[q]) for q in local]
            local_order = sorted([j, *local], key=lambda q: (-float(primary[q]), candidate_keys[q][0], candidate_keys[q][1]))
            local_rank = local_order.index(j) + 1
            local_rank1 += int(local_rank == 1)
            if local_scores:
                local_margins.append(float(primary[j]) - max(local_scores))

        c2b = c2b_map(text)
        candidate_rows = []
        for j, key in enumerate(candidate_keys):
            if not accepted[j]:
                continue
            span = output_span(text, meta["offsets_char"], c2b, key, mention=True)
            if span["start_byte"] >= span["end_byte"]:
                continue
            typ = ENTITY_TYPES[int(pred_type[j]) - 1]
            candidate_rows.append((float(margin[j]), span["start_byte"], span["end_byte"], typ))
        dedup = {}
        for row in candidate_rows:
            k = (row[1], row[2])
            if k not in dedup or row[0] > dedup[k][0]:
                dedup[k] = row
        cap = 20
        ranked = sorted(dedup.values(), key=lambda r: (-r[0], r[1], r[2]))[:cap]
        predicted = {(r[1], r[2], r[3]) for r in ranked}
        gold = {(m["span"]["start_byte"], m["span"]["end_byte"], m["entity_type"]) for m in target["mentions"]}
        doc_tp = len(predicted & gold)
        doc_fp = len(predicted - gold)
        doc_fn = len(gold - predicted)
        tp += doc_tp; fp += doc_fp; fn += doc_fn
        exact = int(predicted == gold)
        exact_docs += exact
        predicted_boundaries = {(a, b) for a, b, _ in predicted}
        gold_boundaries = {(a, b) for a, b, _ in gold}
        correct_boundary = predicted_boundaries & gold_boundaries
        doc_wrong_type = sum(1 for a, b in correct_boundary
                             if not any((ga, gb, gt) == (a, b, pt) for ga, gb, gt in gold for pa, pb, pt in predicted if (pa, pb) == (a, b)))
        wrong_type += doc_wrong_type
        boundary_tp += len(correct_boundary)
        boundary_fp += len(predicted_boundaries - gold_boundaries)
        boundary_fn += len(gold_boundaries - predicted_boundaries)
        gold_bytes = [(m["span"]["start_byte"], m["span"]["end_byte"], m["entity_type"]) for m in target["mentions"]]
        for a, b, typ in gold_bytes:
            nested = any((a, b) != (c, d) and a <= c and d <= b for c, d, _ in gold_bytes) or any((a, b) != (c, d) and c <= a and b <= d for c, d, _ in gold_bytes)
            if nested:
                nested_total += 1
                nested_recovered += int((a, b, typ) in predicted)
        families = source.get("source_families", [source.get("family_id", "unknown")])
        roots = source.get("source_roots", [source.get("counterfactual_root_id", "unknown")])
        for family in families:
            counts = family_counts[family]
            counts[0] += doc_tp; counts[1] += doc_fp; counts[2] += doc_fn
        for root in roots:
            counts = root_counts[root]
            counts[0] += doc_tp; counts[1] += doc_fp; counts[2] += doc_fn
        doc_rows.append({"document_id": inp["document_id"], "family": families, "roots": roots,
                         "gold_mentions": len(gold), "predicted_mentions": len(predicted), "tp": doc_tp, "fp": doc_fp,
                         "fn": doc_fn, "complete_exact": bool(exact), "candidate_gold_count": len(gold_idx)})

    ap_primary = average_precision(np.asarray(all_primary), np.asarray(all_exist_labels, dtype=np.int8))
    result = {
        "schema": "kestrel.ia03.candidate-score-result.v1", "mode": args.mode, "lambda_exist": args.lambda_exist,
        "seed": args.seed, "split": args.split, "inference_receipt_sha256": sha256(receipt_path),
        "contract_sha256": sha256(CONTRACT), "scorer_sha256": sha256(Path(__file__)),
        "target_sha256": sha256(target_path), "source_map_sha256": sha256(source_path),
        "prediction_committed_before_scoring": True,
        "candidate_population": {"documents": len(doc_rows), "candidate_spans": len(all_primary), "gold_spans": int(sum(all_exist_labels)),
                                 "non_gold_spans": len(all_exist_labels) - int(sum(all_exist_labels))},
        "primary_existence_ap": ap_primary,
        "secondary_existence_ap": average_precision(np.asarray(all_secondary), np.asarray(all_exist_labels, dtype=np.int8)) if all_secondary else None,
        "existence_calibration": calibration(np.asarray(all_exist_prob), np.asarray(all_exist_labels, dtype=np.float64)),
        "multiclass_brier_mean_sum_squared_error": float(np.mean(all_multiclass_brier)) if all_multiclass_brier else None,
        "conditional_type_calibration": calibration(np.asarray(all_type_conf), np.asarray(all_type_correct, dtype=np.float64)),
        "conditional_type_accuracy_at_gold_boundary": float(np.mean(all_type_correct)) if all_type_correct else None,
        "exact_span": f1_counts(boundary_tp, boundary_fp, boundary_fn),
        "exact_typed_span": f1_counts(tp, fp, fn),
        "wrong_type_at_exact_boundary": wrong_type,
        "mention_set_document_exact": {"correct": exact_docs, "total": len(doc_rows), "accuracy": exact_docs / len(doc_rows) if doc_rows else 0.0},
        "nested_mentions": {"gold_nested": nested_total, "recovered_exact_typed": nested_recovered,
                            "recall": nested_recovered / nested_total if nested_total else None},
        "candidate_top_k_gold_coverage": {str(k): {"recovered": v, "gold": rank_total, "recall": v / rank_total if rank_total else None} for k, v in rank_hits.items()},
        "candidate_local_boundary_rank1": {"correct": local_rank1, "gold": rank_total, "rate": local_rank1 / rank_total if rank_total else None,
                                           "margin_comparisons": len(local_margins),
                                           "gold_margin_min": min(local_margins) if local_margins else None,
                                           "gold_margin_median": float(np.median(local_margins)) if local_margins else None},
        "family_exact_typed_span": {family: f1_counts(*counts) for family, counts in sorted(family_counts.items())},
        "root_exact_typed_span": {root: f1_counts(*counts) for root, counts in sorted(root_counts.items())},
        "document_results": doc_rows,
        "limitations": ["All results are developmental. TRAIN validation/calibration and DEV panels are repeated measures of construction roots, not independent qualification populations.",
                        "Calibration metrics are descriptive only; no temperature or threshold is fit.",
                        "Candidate top-k coverage is a diagnostic rank statistic, not a budgeted production shortlist."]
    }
    out = PHASE / f"IA03/results/{args.split}/{label}/seed-{args.seed}-SCORED.json"
    if out.exists():
        raise FileExistsError(f"refusing to overwrite scoring receipt: {out}")
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({k: v for k, v in result.items() if k not in ("document_results", "root_exact_typed_span", "family_exact_typed_span")}, sort_keys=True))


if __name__ == "__main__":
    main()
