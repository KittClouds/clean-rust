from __future__ import annotations

import hashlib
import importlib.util
import json
from collections import Counter, defaultdict
from pathlib import Path

import numpy as np


ROOT = Path(__file__).resolve().parents[4]
II02 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II02"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PHASE1 = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
PACK = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\partitions\IA01-TRAIN-DATA-V02_COMPONENT_ALLOCATION")
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II02\rcao_pilot\attempt-002")
CONTRACT_PATH = II02 / "II02-RCAO-TRAIN-LABELING-CONTRACT-V01.json"
SCORER_PATH = REL / "phase0-capability-anatomy/score_r13_v04_phase0.py"


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def load_scorer():
    spec = importlib.util.spec_from_file_location("r13_accepted_scorer_rcao", SCORER_PATH)
    if spec is None or spec.loader is None:
        raise RuntimeError("cannot load pinned accepted scorer")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def root_component_map(split: str, selection: dict) -> dict[str, str]:
    out = {}
    for i, component in enumerate(selection["splits"][split]["components"]):
        cid = f"{split}:{component['family']}:{i:02d}"
        for root in component["source_roots"]:
            if root in out:
                raise RuntimeError("selected source root occurs in multiple components")
            out[root] = cid
    return out


def label_split(split: str, rows_contract: dict, selection: dict, scorer) -> dict:
    manifest_path = Path(rows_contract["manifest_path"])
    if sha(manifest_path) != rows_contract["manifest_sha256"]:
        raise RuntimeError(f"candidate manifest hash mismatch: {split}")
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if manifest["status"] != "CANDIDATES_COMMITTED_BEFORE_TARGET_LABEL_READ" or manifest["target_files_opened"]:
        raise RuntimeError("candidate output was not committed before target scoring")
    if manifest["contract_sha256"] not in ("b782c2567139d04dce66ab80bc6c560116cf050439e2421cd477316c7d995e93",
                                             "22248308c1d42b698ffd01b625839175cbfe2619d6ab294c050372092d8c0018"):
        raise RuntimeError("candidate output contract is not a preserved RCAO contract")
    folder = manifest_path.parent
    for name, key in (("candidate_features.f32.npy", "feature_sha256"),
                      ("candidate_meta.jsonl", "meta_sha256"),
                      ("predictions.jsonl", "prediction_sha256")):
        expected = rows_contract[key]
        if sha(folder / name) != expected:
            raise RuntimeError(f"candidate file hash mismatch: {split}/{name}")
    target_path = Path(rows_contract["target_path"])
    if sha(target_path) != rows_contract["target_sha256_expected"]:
        raise RuntimeError(f"pinned TRAIN target hash mismatch: {split}")

    features = np.load(folder / "candidate_features.f32.npy", mmap_mode="r")
    metadata = read_jsonl(folder / "candidate_meta.jsonl")
    predictions = {row["document_id"]: row["prediction"] for row in read_jsonl(folder / "predictions.jsonl")}
    targets = {row["document_id"]: row for row in read_jsonl(target_path)}
    if len(metadata) != len(features) or len(metadata) != manifest["candidate_rows"]:
        raise RuntimeError("feature/meta/prediction row count mismatch")
    if set(predictions) != {row["document_id"] for row in read_jsonl(folder / "predictions.jsonl")}:
        raise RuntimeError("duplicate candidate prediction document IDs")
    missing_targets = set(predictions) - set(targets)
    if missing_targets:
        raise RuntimeError(f"missing TRAIN target for {len(missing_targets)} committed documents")

    root_to_component = root_component_map(split, selection)
    by_doc: dict[str, list[tuple[int, dict]]] = defaultdict(list)
    for i, row in enumerate(metadata):
        if row["row"] != i:
            raise RuntimeError("candidate metadata row index is not contiguous")
        by_doc[row["document_id"]].append((i, row))

    labels = np.full((len(metadata),), -1, dtype=np.int8)
    component_ids: list[str | None] = [None] * len(metadata)
    eligible = np.zeros((len(metadata),), dtype=np.bool_)
    for doc_id, candidate_rows in by_doc.items():
        pred_doc = predictions[doc_id]
        gold_doc = targets[doc_id]
        gold_counts = Counter(scorer.record_base(gold_doc, rec) for rec in gold_doc["semantic_records"])
        pred_signatures: list[tuple[int, object]] = []
        for row_i, meta in candidate_rows:
            candidate = meta["record"]
            resolved = all(p.get("resolution_status") == "resolved" and p.get("entity_cluster_id") is not None
                           for p in candidate.get("participants", []))
            roots = meta["source_roots"]
            comps = {root_to_component[r] for r in roots if r in root_to_component}
            if len(comps) != 1:
                raise RuntimeError("candidate source roots do not map to one selected connected component")
            component_ids[row_i] = next(iter(comps))
            if not resolved:
                continue
            eligible[row_i] = True
            pred_signatures.append((row_i, scorer.record_base(pred_doc, candidate)))
        used: Counter = Counter()
        for row_i, sig in pred_signatures:
            if used[sig] < gold_counts[sig]:
                labels[row_i] = 1
                used[sig] += 1
            else:
                labels[row_i] = 0

    if np.any(labels[eligible] < 0) or np.any(labels[~eligible] != -1):
        raise RuntimeError("label state does not agree with eligibility")
    labeled_path = folder / "candidate_labels.npz"
    np.savez_compressed(labeled_path, labels=labels, eligible=eligible,
                        component_ids=np.asarray(component_ids, dtype="U64"), features=np.asarray(features, dtype=np.float32))
    class_component_counts = {}
    for value, name in ((1, "positive"), (0, "negative")):
        counts = Counter(component_ids[i] for i in np.where(labels == value)[0])
        class_component_counts[name] = {"candidates": int(sum(counts.values())), "components": len(counts),
                                        "per_component": dict(sorted(counts.items()))}
    receipt = {"schema": "kestrel.ii02.rcao-labeled-candidate-receipt.v1", "status": "TRAIN_LABELS_JOINED_AFTER_PREDICTION_COMMIT",
               "split": split, "candidate_manifest_sha256": sha(manifest_path),
               "target_sha256": sha(target_path), "candidate_count": len(metadata),
               "eligible_count": int(eligible.sum()), "excluded_unresolved_count": int((~eligible).sum()),
               "positive_count": int((labels == 1).sum()), "negative_count": int((labels == 0).sum()),
               "component_balance": class_component_counts, "labeled_arrays_sha256": sha(labeled_path),
               "accepted_scorer_sha256": sha(SCORER_PATH), "dev_target_opened": False}
    receipt_path = folder / "LABEL-RECEIPT.json"
    receipt_path.write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return receipt


def main() -> None:
    contract = json.loads(CONTRACT_PATH.read_text(encoding="utf-8"))
    if contract["schema"] != "kestrel.ii02.rcao-train-label-contract.v1":
        raise RuntimeError("unexpected TRAIN labeling contract")
    if sha(SCORER_PATH) != contract["accepted_scorer"]["sha256"]:
        raise RuntimeError("accepted scorer source hash mismatch")
    selection = json.loads((II02 / "II02-RCAO-PILOT-SELECTION-V01.json").read_text(encoding="utf-8"))
    scorer = load_scorer()
    reports = [label_split(split, contract["candidate_prediction_sets"][split], selection, scorer)
               for split in ("train_validation", "train_calibration")]
    out = {"schema": "kestrel.ii02.rcao-training-label-manifest.v1", "contract_sha256": sha(CONTRACT_PATH),
           "reports": reports, "dev_labels_opened": False}
    path = II02 / "II02-RCAO-TRAIN-LABEL-MANIFEST-V01.json"
    path.write_text(json.dumps(out, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(out, sort_keys=True))


if __name__ == "__main__":
    main()
