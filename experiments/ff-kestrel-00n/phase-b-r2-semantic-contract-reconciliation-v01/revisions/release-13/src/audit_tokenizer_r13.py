"""Tokenizer-only audit for release 07; loads tokenizer assets only."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
from statistics import median
import sys

# Import the exact Phase A Transformers version from the pinned local wheel.
ROOT = Path(__file__).resolve().parents[1]
SOURCE_ROOT = ROOT.parents[1]  # Reuse the already pinned Phase A tokenizer-only assets.
PINNED_WHEEL = SOURCE_ROOT / "vendor" / "transformers-5.16.1-py3-none-any.whl"
PINNED_TRANSFORMERS = SOURCE_ROOT / "vendor" / "transformers-5.16.1"
sys.path.insert(0, str(PINNED_TRANSFORMERS))
from transformers import GPT2TokenizerFast
import transformers
import tokenizers


SNAPSHOT = SOURCE_ROOT / "tokenizer" / "models--dmis-lab--UltraBERT-150M" / "snapshots" / "f821af159246ab4ac84669d42533281366bc55ab"
EXPECTED = {
    "tokenizer.json": "38734bb17ef19f84c67b5eb5692bea19801ffd02cb5c5ffc11429e76b0242e08",
    "tokenizer_config.json": "3a612a73deb56eb875a917534a2436ee1934e0c6b9458e28b326cb3bfb4661a9",
    "config.json": "fa964fef36aad5866bcbb9393a26644a9ab9403aeec8a76b8cf0803be93c59dc",
}


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def utf8_offset_probe(tokenizer: GPT2TokenizerFast, text: str) -> int:
    encoded = tokenizer(text, add_special_tokens=True, truncation=False, return_offsets_mapping=True)
    char_to_byte = [0]
    for ch in text:
        char_to_byte.append(char_to_byte[-1] + len(ch.encode("utf-8")))
    raw = text.encode("utf-8")
    for start, end in encoded["offset_mapping"]:
        if start == end == 0:  # BOS/special token
            continue
        if not (0 <= start <= end <= len(text)):
            raise ValueError(f"character offset out of range: {(start, end)}")
        raw[char_to_byte[start]:char_to_byte[end]].decode("utf-8")
    return len(encoded["input_ids"])


def main() -> None:
    hashes = {name: digest(SNAPSHOT / name) for name in EXPECTED}
    if hashes != EXPECTED:
        raise SystemExit(f"pinned tokenizer/config hash mismatch: {hashes}")
    if transformers.__version__ != "5.16.1":
        raise SystemExit(f"wrong Transformers version: {transformers.__version__}")
    tokenizer = GPT2TokenizerFast.from_pretrained(str(SNAPSHOT), local_files_only=True)
    texts: dict[str, list[str]] = {}
    for split in ("train", "dev"):
        p = ROOT / "data" / split / "model_input.txt"
        texts[split] = p.read_text(encoding="utf-8").splitlines()
        if any("\n" in s or "\r" in s for s in texts[split]):
            raise ValueError(f"embedded line break in {split}")
    all_counts: dict[str, list[int]] = {}
    for split, rows in texts.items():
        counts = [len(tokenizer(text, add_special_tokens=True, truncation=False)["input_ids"]) for text in rows]
        if not counts or max(counts) > 2048:
            raise ValueError(f"{split} sequence boundary failed: {max(counts, default=0)}")
        all_counts[split] = counts

    # Tokenizer padding and boundaries only; this performs no encoder computation.
    sample = texts["train"][:16]
    single = [tokenizer(s, add_special_tokens=True, truncation=False)["input_ids"] for s in sample]
    batch = tokenizer(sample, add_special_tokens=True, padding=True, truncation=False,
                      return_attention_mask=True)
    width = max(map(len, single))
    for i, ids in enumerate(single):
        if batch["input_ids"][i][:len(ids)] != ids:
            raise ValueError("batched/unbatched token IDs differ before padding")
        if batch["input_ids"][i][len(ids):] != [tokenizer.pad_token_id] * (width - len(ids)):
            raise ValueError("padding is not right-aligned")
        if batch["attention_mask"][i] != [1] * len(ids) + [0] * (width - len(ids)):
            raise ValueError("padding attention mask mismatch")

    unicode_probes = [
        "Mara wrote café in the note.",
        "The price was €8.",
        "A fox 🦊‍🦊 crossed the path.",
        "The sequence is e\u0301 and then é.",
    ]
    unicode_lengths = [utf8_offset_probe(tokenizer, s) for s in unicode_probes]
    receipt = {
        "schema": "ff-kestrel-00n.tokenizer-audit.v1",
        "model_revision": "f821af159246ab4ac84669d42533281366bc55ab",
        "tokenizer_files_sha256": hashes,
        "transformers_version": transformers.__version__,
        "transformers_wheel_sha256": digest(PINNED_WHEEL),
        "tokenizers_version": tokenizers.__version__,
        "tokenizer_class": type(tokenizer).__name__,
        "vocab_size": tokenizer.vocab_size,
        "pad_token_id": tokenizer.pad_token_id,
        "padding_side": tokenizer.padding_side,
        "add_special_tokens": True,
        "truncation": False,
        "train_document_count": len(texts["train"]),
        "dev_document_count": len(texts["dev"]),
        "token_counts_including_special_tokens": {
            split: {
                "min": min(counts), "median": median(counts), "max": max(counts),
                "over_2048": sum(n > 2048 for n in counts),
            } for split, counts in all_counts.items()
        },
        "batch_unbatch_token_id_identity": "pass for first 16 training inputs before padding",
        "right_padding_and_attention_mask": "pass",
        "utf8_unicode_offset_probes": {"count": len(unicode_lengths), "token_lengths": unicode_lengths, "result": "pass"},
        "model_forward_executed": False,
    }
    out = ROOT / "receipts" / "TOKENIZER_AUDIT_R13.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(receipt, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt, sort_keys=True))


if __name__ == "__main__":
    main()


