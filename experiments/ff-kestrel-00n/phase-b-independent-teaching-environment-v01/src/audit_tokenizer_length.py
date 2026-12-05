"""CPU-only pinned-tokenizer length preflight; never loads or executes UltraBERT."""

import hashlib
import json
from collections import Counter
from pathlib import Path

from tokenizers import Tokenizer


ROOT = Path(__file__).resolve().parents[1]
REVISION = "f821af159246ab4ac84669d42533281366bc55ab"
EXPECTED_TOKENIZER_SHA256 = "38734bb17ef19f84c67b5eb5692bea19801ffd02cb5c5ffc11429e76b0242e08"
MAX_TOKENS = 2048


def main() -> None:
    snapshot = Path.home() / ".cache" / "huggingface" / "hub" / "models--dmis-lab--UltraBERT-150M" / "snapshots" / REVISION
    tokenizer_path = snapshot / "tokenizer.json"
    digest = hashlib.sha256(tokenizer_path.read_bytes()).hexdigest()
    if digest != EXPECTED_TOKENIZER_SHA256:
        raise RuntimeError("Pinned tokenizer hash differs from the Phase A manifest")
    tokenizer = Tokenizer.from_file(str(tokenizer_path))
    report: dict[str, object] = {
        "schema": "ff-kestrel-00n.tokenizer-preflight.v1",
        "tokenizer_sha256": digest,
        "tokenizer_runtime": "tokenizers",
        "model_execution": False,
        "feature_extraction": False,
        "truncation": False,
        "max_tokens": MAX_TOKENS,
        "splits": {},
    }
    for split in ("train", "dev"):
        split_rows: dict[str, object] = {}
        total_lengths: list[int] = []
        for family_ix in range(1, 9):
            family = f"B{family_ix}"
            path = ROOT / "data" / split / f"{family}.inputs.txt"
            rows = [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]
            counts = Counter(len(tokenizer.encode(text, add_special_tokens=True).ids) for text in rows)
            total_lengths.extend(length for length, count in counts.items() for _ in range(count))
            split_rows[family] = {
                "documents": len(rows),
                "min_tokens": min(counts),
                "max_tokens": max(counts),
                "length_histogram": {str(k): counts[k] for k in sorted(counts)},
            }
        if max(total_lengths) > MAX_TOKENS:
            raise RuntimeError(f"{split} contains input longer than {MAX_TOKENS} tokens")
        report["splits"][split] = {
            "documents": len(total_lengths),
            "min_tokens": min(total_lengths),
            "max_tokens": max(total_lengths),
            "families": split_rows,
        }
    output = ROOT / "validation" / "TOKENIZER_PREFLIGHT.json"
    output.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({split: report["splits"][split]["max_tokens"] for split in ("train", "dev")}, indent=2))


if __name__ == "__main__":
    main()
