"""Score IA04 candidate logits only after all three prediction locks are committed."""
from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[4]
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
IA04 = PHASE / "IA04"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT = REL / "pilot"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
CONTRACT = IA04 / "IA04_BOUNDARY_VERIFIER_CONTRACT_V02.json"


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with Path(path).open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(row) for row in path.read_text(encoding="utf-8").splitlines() if row]


def ap_score(scores: np.ndarray, labels: np.ndarray) -> float | None:
    positives = int(labels.sum())
    if positives == 0:
        return None
    order = np.argsort(-scores, kind="stable")
    ranked = labels[order].astype(np.int64, copy=False)
    cumulative = np.cumsum(ranked)
    ranks = np.arange(1, len(ranked) + 1, dtype=np.float64)
    return float(np.sum((cumulative / ranks) * ranked) / positives)


def main() -> None:
    contract_hash = sha(CONTRACT)
    packs = []
    for seed in (101, 202, 303):
        folder = HEAVY / f"runs/IA04/inference/dev/IA04-V2/seed-{seed}"
        receipt_path = folder / "INFERENCE_RECEIPT.json"
        receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
        pred_path = folder / "dev-predictions.jsonl"
        if (receipt.get("contract_sha256") != contract_hash or receipt.get("gold_targets_read")
                or not receipt.get("predictions_committed_before_scoring")
                or sha(pred_path) != receipt.get("prediction_file_sha256")
                or receipt.get("source_script_sha256") != sha(IA04 / "src/run_ia04_inference_v02.py")):
            raise RuntimeError(f"IA04 seed {seed} prediction is not sealed before scoring")
        packs.append((seed, folder, receipt_path, receipt))

    data = PILOT / "dataset-r13-unique-train-full-dev/dev"
    inputs = read_jsonl(data / "input.jsonl")
    targets = read_jsonl(data / "targets.jsonl")
    sources = read_jsonl(data / "source_map.jsonl")
    indices = json.loads((PILOT / "features/pretrained/dev-index.json").read_text(encoding="utf-8"))
    if not (len(inputs) == len(targets) == len(sources) == len(indices) == 640):
        raise RuntimeError("IA04 candidate scoring census mismatch")
    if any(a["document_id"] != b["document_id"] or a["document_id"] != c["document_id"] or a["document_id"] != d["document_id"]
           for a,b,c,d in zip(inputs,targets,sources,indices,strict=True)):
        raise RuntimeError("IA04 scoring input/target/source/index identities differ")
    sys.path.insert(0, str(PILOT))
    from pilot_tasks import ENTITY_TYPES

    outputs = []
    for seed, folder, receipt_path, receipt in packs:
        manifests = read_jsonl(folder / "candidate_manifest.jsonl")
        arrays = np.load(folder / "candidate_scores.npz", allow_pickle=False)
        if len(manifests) != 640 or receipt.get("candidate_score_columns") != ["verifier_logit", "p2_existence_logit", *ENTITY_TYPES]:
            raise RuntimeError("IA04 candidate score layout or document census mismatch")
        rows_by_family: dict[str, list[tuple[np.ndarray, np.ndarray, np.ndarray]]] = {}
        all_scores: list[np.ndarray] = []; all_labels: list[np.ndarray] = []
        tp = fp = fn = 0; gold_total = enumerated = typed_at_boundary = typed_correct = 0
        top1 = top10 = local1 = 0
        for di, (x, target, source, index, manifest) in enumerate(zip(inputs,targets,sources,indices,manifests,strict=True)):
            if manifest["document_id"] != x["document_id"] or manifest["document_index"] != di:
                raise RuntimeError(f"candidate manifest identity mismatch at row {di}")
            key_name = f"doc_{di}"
            scores = arrays[key_name].astype(np.float32, copy=False)
            keys = [tuple(k) for k in manifest["candidate_token_keys"]]
            if scores.shape != (len(keys), 9):
                raise RuntimeError(f"candidate score shape mismatch for {key_name}: {scores.shape}")
            text = x["text"]; offsets = index["offsets_char"]
            char_to_byte = [0]
            for ch in text:
                char_to_byte.append(char_to_byte[-1] + len(ch.encode("utf-8")))
            gold = {(m["span"]["start_byte"], m["span"]["end_byte"], m["entity_type"]) for m in target["mentions"]}
            gold_bounds = {(a,b) for a,b,_ in gold}
            y_exist = np.zeros(len(keys), dtype=np.uint8)
            y_typed = np.zeros(len(keys), dtype=np.uint8)
            spans = []
            for i,(start,end) in enumerate(keys):
                ca, cb = offsets[start][0], offsets[end-1][1]
                while ca < cb and text[ca].isspace(): ca += 1
                while cb > ca and text[cb-1].isspace(): cb -= 1
                ba, bb = char_to_byte[ca], char_to_byte[cb]
                spans.append((ba,bb))
                if (ba,bb) in gold_bounds: y_exist[i] = 1
                type_i = int(np.argmax(scores[i,2:]))
                if (ba,bb,ENTITY_TYPES[type_i]) in gold: y_typed[i] = 1
            doc_gold_keys = []
            for gi,(ba,bb,typ) in enumerate(sorted(gold)):
                gold_total += 1
                matches = [i for i,sp in enumerate(spans) if sp == (ba,bb)]
                if not matches: continue
                chosen = matches[0]; enumerated += 1; doc_gold_keys.append(chosen)
                predicted_type = ENTITY_TYPES[int(np.argmax(scores[chosen,2:]))]
                typed_at_boundary += 1
                if predicted_type == typ: typed_correct += 1
            chosen_pred = (scores[:,0] >= 0)
            tp += int(y_typed[chosen_pred].sum())
            fp += int(chosen_pred.sum()) - int(y_typed[chosen_pred].sum())
            fn += int(y_typed.sum()) - int(y_typed[chosen_pred].sum())
            order = np.lexsort((np.asarray([b for a,b in keys]),np.asarray([a for a,b in keys]),-scores[:,0]))
            for gi in doc_gold_keys:
                if gi in order[:1]: top1 += 1
                if gi in order[:10]: top10 += 1
                a,b = keys[gi]
                local = [j for j,(u,v) in enumerate(keys) if j != gi and (u == a or v == b)]
                if not local or all((scores[gi,0],-a,-b) >= (scores[j,0],-keys[j][0],-keys[j][1]) for j in local):
                    local1 += 1
            all_scores.append(scores[:,0]); all_labels.append(y_exist)
            rows_by_family.setdefault(source["family_id"], []).append((scores[:,0], y_exist, y_typed))
        scores_all=np.concatenate(all_scores); labels_all=np.concatenate(all_labels)
        precision=tp/(tp+fp) if tp+fp else 0.0; recall=tp/(tp+fn) if tp+fn else 0.0
        result={"schema":"kestrel.ia04.candidate-score.v1","candidate":"IA04 V2 local boundary verifier",
          "seed":seed,"developmental_only":True,"contract_sha256":contract_hash,
          "inference_receipt_sha256":sha(receipt_path),"candidate_scores_sha256":receipt["candidate_scores_sha256"],
          "target_sha256":sha(data/"targets.jsonl"),"documents":640,"candidate_count":int(len(scores_all)),
          "gold_mentions":gold_total,"gold_boundary_enumeration_coverage":enumerated/gold_total if gold_total else None,
          "conditional_type_accuracy_at_enumerated_gold_boundary":typed_correct/typed_at_boundary if typed_at_boundary else None,
          "existence_average_precision":ap_score(scores_all,labels_all),
          "typed_candidate_at_threshold_zero":{"threshold":"verifier_logit >= 0","tp":tp,"fp":fp,"fn":fn,
             "precision":precision,"recall":recall,"f1":2*precision*recall/(precision+recall) if precision+recall else 0.0},
          "gold_candidate_top1_coverage":top1/gold_total if gold_total else None,
          "gold_candidate_top10_coverage":top10/gold_total if gold_total else None,
          "local_boundary_rank1":local1/gold_total if gold_total else None,
          "local_boundary_definition":"Gold candidate outranks every candidate sharing its start OR its end; ties broken by ascending start then end.",
          "family_results":{},"limitations":["DEV was already inspected in IA03; this is repeated developmental evidence, not an independent generalization sample.",
            "Local contrast features are deterministic functions of label-blind P2 scores and candidate offsets.",
            "Candidate-level metrics precede the native decoder and the 20-mention cap."]}
        for family, values in rows_by_family.items():
            fs=np.concatenate([v[0] for v in values]); fy=np.concatenate([v[1] for v in values]); ft=np.concatenate([v[2] for v in values])
            result["family_results"][family]={"candidate_count":int(len(fs)),"existence_ap":ap_score(fs,fy),
                "typed_candidate_predicted":int(ft.sum()),"gold_mentions":int(fy.sum())}
        out=IA04/f"results/IA04-V2/seed-{seed}-CANDIDATE-SCORED.json"
        if out.exists(): raise FileExistsError(f"refusing to overwrite IA04 candidate score: {out}")
        out.parent.mkdir(parents=True,exist_ok=True)
        out.write_text(json.dumps(result,indent=2,sort_keys=True)+"\n",encoding="utf-8")
        outputs.append({"seed":seed,"path":str(out),"ap":result["existence_average_precision"],
            "typed_f1":result["typed_candidate_at_threshold_zero"]["f1"],
            "top10":result["gold_candidate_top10_coverage"],"local1":result["local_boundary_rank1"],"sha256":sha(out)})
    print(json.dumps(outputs,sort_keys=True))


if __name__ == "__main__":
    main()
