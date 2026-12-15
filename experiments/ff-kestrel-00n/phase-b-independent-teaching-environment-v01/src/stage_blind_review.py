"""Stage a small English-only DEV sample for independent blind annotation."""

import hashlib
import json
import random
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
DEV = ROOT / "data" / "dev"
OUT = ROOT / "validation"
SAMPLE_PAIRS_PER_FAMILY = 2
ORDER_SEED = 20261128


def main() -> None:
    selected: list[tuple[str, str, str]] = []
    crosswalk: list[dict[str, str | int]] = []
    for family_ix in range(1, 9):
        family = f"B{family_ix}"
        inputs = [json.loads(x) for x in (DEV / f"{family}.inputs.txt").read_text(encoding="utf-8").splitlines()]
        controls = [json.loads(x) for x in (DEV / f"{family}.control.jsonl").read_text(encoding="utf-8").splitlines()]
        chosen_pairs = sorted({c["pair_id"] for c in controls})[:SAMPLE_PAIRS_PER_FAMILY]
        for row, control in enumerate(controls):
            if control["pair_id"] not in chosen_pairs:
                continue
            opaque_id = hashlib.sha256(f"FFK00N-BLIND:{control['document_id']}".encode()).hexdigest()[:24]
            selected.append((opaque_id, inputs[row], control["document_id"]))
            crosswalk.append({
                "blind_id": opaque_id,
                "document_id": control["document_id"],
                "family": family,
                "pair_id": control["pair_id"],
                "sibling": control["sibling"],
                "variant": control["variant"],
            })
    random.Random(ORDER_SEED).shuffle(selected)
    (OUT / "blind_packet.jsonl").write_text(
        "".join(json.dumps({"blind_id": opaque, "text": text}, ensure_ascii=False, sort_keys=True) + "\n"
                for opaque, text, _ in selected),
        encoding="utf-8", newline="\n",
    )
    (OUT / "BLIND_CROSSWALK.jsonl").write_text(
        "".join(json.dumps(row, sort_keys=True, separators=(",", ":")) + "\n" for row in crosswalk),
        encoding="utf-8", newline="\n",
    )
    print(json.dumps({"items": len(selected), "families_sampled": 8,
                      "counterfactual_pairs_per_family": SAMPLE_PAIRS_PER_FAMILY,
                      "annotation_fields": ["blind_id", "schema-shaped annotation"]}, indent=2))


if __name__ == "__main__":
    main()
