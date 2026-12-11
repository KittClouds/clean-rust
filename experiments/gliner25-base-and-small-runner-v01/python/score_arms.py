"""
Scores GoldProbe JSONL predictions across Arms (Base, Small, Small+Rescue, Small+Selective)
against the frozen 36-passage probe/gold.json (single-annotator exploratory probe).
Uses the exact canonicalization rules of phoenix-gliner25-eval/probe/score.py, plus
breaks out novel-entity discovery (gold entities absent from the R05 entity registry)
and per-class recall/precision.
"""
from __future__ import annotations

import argparse
import json
import re
from collections import defaultdict
from pathlib import Path


def canon(surface: str, aliases: dict[str, str]) -> str:
    s = surface.strip().strip("\"'“”‘’.,;:!?()").strip()
    s = re.sub(r"\s+", " ", s)
    s = re.sub(r"(’s|'s)$", "", s)
    s = re.sub(r"^the ", "", s, flags=re.I)
    low = s.lower()
    return aliases.get(low, s).lower()


def load_registry_canon(reg_path: Path, aliases: dict[str, str]) -> set[str]:
    reg = json.loads(reg_path.read_text(encoding="utf-8"))
    known = set()
    for e in reg["entities"]:
        lbl = e["label"].strip()
        if len(lbl) >= 2 and lbl[0].isupper() and " and " not in lbl and lbl != "BLEEP":
            known.add(canon(lbl, aliases))
    return known


def score_arm(
    pred_path: Path,
    gold: dict,
    passages: list[dict],
    aliases: dict[str, str],
    ignore: set[str],
    registry_canon: set[str],
) -> dict:
    by_pid = {}
    neural_passages = 0
    total_rescued = 0
    for line in pred_path.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        row = json.loads(line)
        by_pid[row["id"]] = row
        if row.get("invoked_neural", True):
            neural_passages += 1
        total_rescued += int(row.get("rescued_count", 0))

    tp = fp = fn = typed_ok = 0
    novel_gold_total = novel_tp = 0
    reg_gold_total = reg_tp = 0
    by_class_tp = defaultdict(int)
    by_class_fn = defaultdict(int)
    by_class_fp = defaultdict(int)
    fp_examples = []
    fn_examples = []

    for p in passages:
        pid = p["id"]
        g = {name.lower(): kind for name, kind in gold["passages"][pid]["entities"].items()}
        row = by_pid.get(pid, {"entities": []})
        # Map canonical surface -> predicted label (keep highest-score prediction on collision)
        pred_best: dict[str, tuple[float, str]] = {}
        for e in row["entities"]:
            c = canon(e["text"], aliases)
            if c in ignore or not c:
                continue
            sc = float(e.get("score", 1.0))
            if c not in pred_best or sc > pred_best[c][0]:
                pred_best[c] = (sc, e["label"])
        predicted = {k: v[1] for k, v in pred_best.items()}

        for name, kind in predicted.items():
            if name in g:
                tp += 1
                if kind == g[name]:
                    typed_ok += 1
                by_class_tp[g[name]] += 1
            else:
                fp += 1
                by_class_fp[kind] += 1
                if len(fp_examples) < 20:
                    fp_examples.append({"pid": pid, "surface": name, "pred_kind": kind})

        for name, gkind in g.items():
            is_novel = name not in registry_canon
            if is_novel:
                novel_gold_total += 1
            else:
                reg_gold_total += 1
            if name in predicted:
                if is_novel:
                    novel_tp += 1
                else:
                    reg_tp += 1
            else:
                fn += 1
                by_class_fn[gkind] += 1
                if len(fn_examples) < 20:
                    fn_examples.append({"pid": pid, "entity": name, "gold_kind": gkind, "novel": is_novel})

    precision = tp / max(tp + fp, 1)
    recall = tp / max(tp + fn, 1)
    f1 = 2 * precision * recall / max(precision + recall, 1e-12)
    type_acc = typed_ok / max(tp, 1)

    per_class = {}
    for cls in sorted(set(by_class_tp) | set(by_class_fn) | set(by_class_fp)):
        ctp, cfp, cfn = by_class_tp[cls], by_class_fp[cls], by_class_fn[cls]
        cp = ctp / max(ctp + cfp, 1)
        cr = ctp / max(ctp + cfn, 1)
        per_class[cls] = {
            "tp": ctp,
            "fp": cfp,
            "fn": cfn,
            "precision": round(cp, 4),
            "recall": round(cr, 4),
        }

    return {
        "passages_total": len(passages),
        "passages_invoked_neural": neural_passages,
        "rescued_hits": total_rescued,
        "tp": tp,
        "fp": fp,
        "fn": fn,
        "precision": round(precision, 4),
        "recall": round(recall, 4),
        "f1": round(f1, 4),
        "type_accuracy": round(type_acc, 4),
        "novel_gold_total": novel_gold_total,
        "novel_tp": novel_tp,
        "novel_recall": round(novel_tp / max(novel_gold_total, 1), 4),
        "registered_gold_total": reg_gold_total,
        "registered_tp": reg_tp,
        "registered_recall": round(reg_tp / max(reg_gold_total, 1), 4),
        "per_class": per_class,
        "sample_fps": fp_examples[:10],
        "sample_fns": fn_examples[:10],
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--probe-dir", type=Path, required=True)
    ap.add_argument("--registry", type=Path, required=True)
    ap.add_argument("--arm", action="append", nargs=2, metavar=("NAME", "JSONL"), required=True)
    ap.add_argument("--output", type=Path, required=True)
    args = ap.parse_args()

    gold = json.loads((args.probe_dir / "gold.json").read_text(encoding="utf-8"))
    passages = [
        json.loads(l)
        for l in (args.probe_dir / "passages.jsonl").read_text(encoding="utf-8").splitlines()
        if l.strip()
    ]
    aliases = {k.lower(): v for k, v in gold["aliases"].items()}
    ignore = set(gold["ignore"])
    reg_canon = load_registry_canon(args.registry, aliases)

    out = {
        "note": "Single-annotator exploratory probe (probe/gold.json, 36 passages, 160 gold entities); NOT human-adjudicated ground truth.",
        "arms": {},
    }
    for name, path_str in args.arm:
        res = score_arm(Path(path_str), gold, passages, aliases, ignore, reg_canon)
        out["arms"][name] = res
        print(
            f"{name:28s} | P={res['precision']:.3f} R={res['recall']:.3f} F1={res['f1']:.3f} "
            f"Type={res['type_accuracy']:.3f} | NovelR={res['novel_recall']:.3f} ({res['novel_tp']}/{res['novel_gold_total']}) "
            f"| Neural={res['passages_invoked_neural']}/{res['passages_total']}"
        )

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(out, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
