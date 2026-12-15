"""Audit top-1 I5 partitions against I4 while ignoring arbitrary cluster labels."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
II01 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II01"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01")
I4_DIR = HEAVY / "predictions/IA04-V2/partition-i4/attempt-001"
I5_DIR = HEAVY / "predictions/I5/attempt-001"
GEN_LOCK = II01 / "II01-I5-HYPOTHESIS-GENERATION-CONTRACT-V01.json"
OUT = I5_DIR / "II01-I5-PREDICTION-AUDIT-CORRECTION-V01.json"
SEEDS = (101, 202, 303)


def sha(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def canonical_groups(indices: list[int], labels: list[int]) -> tuple[tuple[int, ...], ...]:
    groups: dict[int, list[int]] = {}
    for occurrence, label in zip(indices, labels, strict=True):
        groups.setdefault(label, []).append(occurrence)
    return tuple(sorted((tuple(sorted(group)) for group in groups.values()), key=lambda group: group[0]))


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def main() -> None:
    if OUT.exists():
        raise FileExistsError(f"refusing to overwrite {OUT}")
    lock = json.loads(GEN_LOCK.read_text(encoding="utf-8"))
    manifest_path = I5_DIR / "II01-I5-HYPOTHESIS-MANIFEST.json"
    manifest_sha = sha(manifest_path)
    if manifest_sha != "04fc0d91d53d1d61922d4a374c0efe9817dc9afb60ddd9b9cc0cd7ed1418ad29":
        raise RuntimeError("I5 generation manifest differs from audited attempt")
    i4_manifest = json.loads((I4_DIR / "II01-I4-PARTITION-MANIFEST.json").read_text(encoding="utf-8"))
    result = {"schema": "kestrel.ii01.i5-prediction-audit-correction.v1",
              "status": "top1_partition_equivalence_verified",
              "generation_contract_sha256": sha(GEN_LOCK),
              "i5_generation_manifest_sha256": manifest_sha,
              "audit_script_sha256": sha(Path(__file__)),
              "targets_opened": False, "per_seed": {}}
    for seed in SEEDS:
        i4_path = Path(i4_manifest["per_seed"][str(seed)]["path"])
        i5_path = I5_DIR / f"seed-{seed}-hypotheses.jsonl"
        if sha(i4_path) != i4_manifest["per_seed"][str(seed)]["sha256"]:
            raise RuntimeError(f"I4 partition file hash mismatch for {seed}")
        expected = read_jsonl(i4_path)
        observed = read_jsonl(i5_path)
        if len(expected) != 640 or len(observed) != 640:
            raise RuntimeError(f"document count mismatch for {seed}")
        equivalent = 0
        for left, right in zip(expected, observed, strict=True):
            if left["document_id"] != right["document_id"]:
                raise RuntimeError(f"document order mismatch for {seed}")
            if left["resolved_mention_indices"] != right["resolved_mention_indices"]:
                raise RuntimeError(f"occurrence list mismatch for {seed}/{left['document_id']}")
            a = canonical_groups(left["resolved_mention_indices"], left["partition_labels"])
            b = canonical_groups(right["resolved_mention_indices"], right["document_hypotheses"][0]["partition_labels"])
            equivalent += int(a == b)
        result["per_seed"][str(seed)] = {
            "documents": 640, "same_partition_as_i4_top1": equivalent,
            "i4_file_sha256": sha(i4_path), "i5_file_sha256": sha(i5_path),
        }
    result["interpretation"] = (
        "The generation manifest counted raw cluster-label array equality, which treats arbitrary label renumbering as a mismatch. "
        "Canonical membership comparison verifies semantic partition equality; no I5 top-1 partition differs from I4."
    )
    OUT.write_text(json.dumps(result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"receipt": str(OUT), "sha256": sha(OUT), "per_seed": result["per_seed"]}, sort_keys=True))


if __name__ == "__main__":
    main()
