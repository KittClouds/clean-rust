"""Create compact, hash-bearing manifests for the open TRAIN and DEV splits."""

import hashlib
import json
import platform
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SEEDS = {"train": 2026112801, "dev": 2026112802}
PAIR_COUNTS = {"train": 100, "dev": 20}


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    audit = json.loads((ROOT / "validation" / "INTEGRITY_AUDIT.json").read_text(encoding="utf-8"))
    tokenizer = json.loads((ROOT / "validation" / "TOKENIZER_PREFLIGHT.json").read_text(encoding="utf-8"))
    for split in ("train", "dev"):
        rows = [row for row in audit["files"] if f"data\\{split}\\" in row["path"]]
        manifest = {
            "schema": "ff-kestrel-00n.phase-b-split-manifest.v1",
            "phase_b_run_id": "FF-KESTREL-00N-PB-TEACHING-20261128-01",
            "split": split.upper(),
            "split_seed": SEEDS[split],
            "counterfactual_pairs_per_family": PAIR_COUNTS[split],
            "families": [f"B{i}" for i in range(1, 9)],
            "world_states": PAIR_COUNTS[split] * 2 * 8,
            "documents": PAIR_COUNTS[split] * 4 * 8,
            "model_input_contract": "one JSON-encoded raw English string per input row; labels and generator metadata are separate files",
            "tokenizer_preflight": {
                "model_revision": "f821af159246ab4ac84669d42533281366bc55ab",
                "tokenizer_sha256": tokenizer["tokenizer_sha256"],
                "maximum_document_tokens": tokenizer["splits"][split]["max_tokens"],
                "limit": tokenizer["max_tokens"],
                "tokenization_only_no_model_forward": True,
            },
            "generation_runtime": {"python": platform.python_version(), "model_execution": False},
            "files": [
                {"path": row["path"], "role": row["path"].rsplit(".", 2)[-2],
                 "bytes": row["bytes"], "sha256": row["sha256"], "rows": row["rows"]}
                for row in rows
            ],
            "integrity_audit_sha256": digest(ROOT / "validation" / "INTEGRITY_AUDIT.json"),
            "generator_source_sha256": digest(ROOT / "src" / "generate_phase_b.py"),
            "writer_source_sha256": digest(ROOT / "src" / "dataset_writer.py"),
            "qualification_data_generated": False,
        }
        path = ROOT / f"DATASET_MANIFEST_{split.upper()}.json"
        path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print(f"{path.name}: {len(rows)} files, {manifest['documents']} documents")


if __name__ == "__main__":
    main()
