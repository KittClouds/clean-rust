"""Verify 1:1 PyTorch (fastino/gliner2.5-small-v1) vs Rust FastBoundaryEngine parity."""
import argparse
import json
from pathlib import Path
import torch
from gliner2 import AutoExtractor


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--model-path", type=Path, required=True)
    p.add_argument("--passages", type=Path, required=True)
    p.add_argument("--rust-jsonl", type=Path, required=True)
    p.add_argument("--limit", type=int, default=8)
    p.add_argument("--out", type=Path, required=True)
    args = p.parse_args()

    labels = ["character", "faction", "location", "item", "concept"]
    passages = []
    with args.passages.open("r", encoding="utf-8") as f:
        for line in f:
            if line.strip():
                passages.append(json.loads(line))
    passages = passages[: args.limit]

    rust_by_id = {}
    with args.rust_jsonl.open("r", encoding="utf-8") as f:
        for line in f:
            if line.strip():
                row = json.loads(line)
                rust_by_id[row["id"]] = row["entities"]

    extractor = AutoExtractor.from_pretrained(str(args.model_path))
    extractor.eval()

    exact_matches = 0
    py_only = []
    rust_only = []
    max_score_delta = 0.0
    per_passage = []

    with torch.no_grad():
        for row in passages:
            pid = row["id"]
            text = row["text"]
            py_out = extractor.extract_entities(
                text,
                labels,
                threshold=0.5,
                include_confidence=True,
                include_spans=True,
            )
            py_ents = {}
            ent_dict = py_out.get("entities", py_out) if isinstance(py_out, dict) else {}
            for lbl, items in ent_dict.items():
                for it in items:
                    if isinstance(it, dict):
                        key = (it["start"], it["end"], lbl.lower(), it["text"])
                        py_ents[key] = float(it.get("confidence", it.get("score", 0.0)))

            rs_ents = {}
            for it in rust_by_id.get(pid, []):
                # convert byte offsets to char offsets if non-ASCII present
                b_s, b_e = it["start"], it["end"]
                c_s = len(text.encode("utf-8")[:b_s].decode("utf-8"))
                c_e = len(text.encode("utf-8")[:b_e].decode("utf-8"))
                key = (c_s, c_e, it["label"].lower(), it["text"])
                rs_ents[key] = float(it["score"])

            common = set(py_ents) & set(rs_ents)
            only_p = sorted(set(py_ents) - set(rs_ents))
            only_r = sorted(set(rs_ents) - set(py_ents))
            exact_matches += len(common)
            p_max = 0.0
            for k in common:
                d = abs(py_ents[k] - rs_ents[k])
                if d > p_max:
                    p_max = d
                if d > max_score_delta:
                    max_score_delta = d
            for k in only_p:
                py_only.append({"id": pid, "span": list(k), "py_score": py_ents[k]})
            for k in only_r:
                rust_only.append({"id": pid, "span": list(k), "rust_score": rs_ents[k]})
            per_passage.append({
                "id": pid,
                "py_count": len(py_ents),
                "rust_count": len(rs_ents),
                "exact": len(common),
                "py_only": len(only_p),
                "rust_only": len(only_r),
                "max_score_delta": p_max,
            })

    summary = {
        "passages_checked": len(passages),
        "exact_matches": exact_matches,
        "py_only_count": len(py_only),
        "rust_only_count": len(rust_only),
        "max_score_delta": max_score_delta,
        "py_only": py_only,
        "rust_only": rust_only,
        "per_passage": per_passage,
    }
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(
        f"PyTorch vs Rust Small parity ({len(passages)} passages): "
        f"exact={exact_matches}, py_only={len(py_only)}, rust_only={len(rust_only)}, "
        f"max_score_delta={max_score_delta:.6e}"
    )


if __name__ == "__main__":
    main()
