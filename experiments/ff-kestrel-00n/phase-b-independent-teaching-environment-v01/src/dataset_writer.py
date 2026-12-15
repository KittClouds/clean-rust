"""Write TRAIN or DEV JSONL artifacts from the isolated English generator."""

import argparse
import hashlib
import json
import random
from pathlib import Path
from typing import Any

from generate_phase_b import (
    FAMILIES,
    PAIR_COUNTS,
    RENDERERS,
    SPLIT_SEEDS,
    TEMPLATE_IDS,
)

DATA_ROOT = Path(__file__).resolve().parents[1] / "data"


def doc_id(split: str, family: str, pair: int, twin: int, variant: int) -> str:
    raw = f"FFK00N|{split}|{family}|{pair}|{twin}|{variant}".encode()
    return hashlib.sha256(raw).hexdigest()[:20]


def generate_split(split: str, out_root: Path, pairs_per_family: int | None = None) -> dict[str, Any]:
    if split not in ("train", "dev"):
        raise ValueError("Only TRAIN and DEV are generated here; QUAL requires independent custodian intake.")
    pair_count = pairs_per_family or PAIR_COUNTS[split]
    family_counts: dict[str, dict[str, int]] = {}
    rows_written: list[dict[str, Any]] = []
    for fi, family in enumerate(FAMILIES):
        inputs: list[str] = []
        golds: list[dict[str, Any]] = []
        controls: list[dict[str, Any]] = []
        for pair in range(pair_count):
            salt = int(hashlib.sha256(f"{SPLIT_SEEDS[split]}:{family}:{pair}".encode()).hexdigest()[:8], 16)
            global_pair = fi * 100 + pair
            for twin in (0, 1):
                for variant in (0, 1):
                    construction = TEMPLATE_IDS[family][split][variant]
                    builder = RENDERERS[family](
                        variant, split, global_pair, twin, salt % 6,
                        template_mode=split, condition_ix=(pair + fi) % 4,
                    )
                    this_id = doc_id(split, family, pair, twin, variant)
                    text, annotation = builder.finish(this_id)
                    inputs.append(json.dumps(text, ensure_ascii=False, separators=(",", ":")))
                    golds.append(annotation)
                    controls.append({
                        "split": split, "row": len(inputs) - 1, "document_id": this_id,
                        "family": family, "pair_id": f"{split}-{family}-{pair:04d}",
                        "sibling": twin, "variant": variant, "construction_id": construction,
                        "panel": "world_instance_and_taught_mechanism", "name_pool": split,
                    })
        order = list(range(len(inputs)))
        random.Random(SPLIT_SEEDS[split] + fi).shuffle(order)
        inputs = [inputs[i] for i in order]
        golds = [golds[i] for i in order]
        old_controls = controls
        controls = [dict(old_controls[i], row=row) for row, i in enumerate(order)]
        family_dir = out_root / split
        family_dir.mkdir(parents=True, exist_ok=True)
        paths = {
            "model_input": family_dir / f"{family}.inputs.txt",
            "gold_annotations": family_dir / f"{family}.gold.jsonl",
            "non_model_control_index": family_dir / f"{family}.control.jsonl",
        }
        paths["model_input"].write_text("\n".join(inputs) + "\n", encoding="utf-8", newline="\n")
        paths["gold_annotations"].write_text(
            "".join(json.dumps(x, ensure_ascii=False, sort_keys=True, separators=(",", ":")) + "\n" for x in golds),
            encoding="utf-8", newline="\n",
        )
        paths["non_model_control_index"].write_text(
            "".join(json.dumps(x, sort_keys=True, separators=(",", ":")) + "\n" for x in controls),
            encoding="utf-8", newline="\n",
        )
        family_counts[family] = {
            "world_states": pair_count * 2,
            "counterfactual_pairs": pair_count,
            "documents": len(inputs),
        }
        rows_written.extend(
            {"split": split, "family": family, "file": str(path), "role": role, "rows": len(inputs)}
            for role, path in paths.items()
        )
    return {
        "split": split, "seed": SPLIT_SEEDS[split],
        "counterfactual_pairs_per_family": pair_count, "family_counts": family_counts,
        "files": rows_written, "total_world_states": pair_count * 2 * len(FAMILIES),
        "total_documents": pair_count * 4 * len(FAMILIES),
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--split", choices=["train", "dev"], required=True)
    parser.add_argument("--out", type=Path, default=DATA_ROOT,
                        help="Dataset output root (default: this run's data folder)")
    parser.add_argument("--pairs-per-family", type=int)
    args = parser.parse_args()
    receipt = generate_split(args.split, args.out, args.pairs_per_family)
    print(json.dumps(receipt, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
