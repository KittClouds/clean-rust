"""Verify and assemble the already committed I5 bounded downstream outputs.

This is a custody/manifest repair only. It does not load the model, features,
source labels, or evaluation targets and does not modify prediction files.
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
II01 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II01"
CONTRACT = II01 / "II01-I5-DOWNSTREAM-CONTRACT-V07.json"
RECEIPT = II01 / "II01-I5-DOWNSTREAM-ATTEMPT-R06-PARTIAL-MANIFEST.json"
RUNNER = II01 / "src/run_i5_hypothesis_downstream.py"
OUTPUT = Path(
    r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01\predictions\I5\downstream-64\attempt-003"
)
SEEDS = (101, 202, 303)
EXPECTED = {
    101: (67, 33, 492570, "82d91dc1a5e1991160b2da23cd5784bb74518a4433cbfb171c2524a1b7993e9b"),
    202: (55, 29, 407367, "d13041e984e3cd3403567b5ccb07fbbd4d5bba130461141c94545c8d12c8d91d"),
    303: (56, 26, 421584, "27445d0f28604d8a58a6242f79689960b34a312fa45280ebec99da4921c8aa1e"),
}


def sha(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def main() -> None:
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    receipt = json.loads(RECEIPT.read_text(encoding="utf-8"))
    if contract["schema"] != "kestrel.ii01.i5-downstream-contract.v7":
        raise RuntimeError("unexpected frozen contract schema")
    if sha(RUNNER) != contract["runner_script_sha256"]:
        raise RuntimeError("runner identity differs from frozen contract")
    if receipt["contract_sha256"] != sha(CONTRACT):
        raise RuntimeError("R06 receipt is not bound to V07")
    if receipt["status"] != "all_prediction_files_complete_manifest_assembly_failed":
        raise RuntimeError("R06 does not describe the expected post-loop failure")
    if receipt["target_accessed"] or receipt["optimizer_updates"] != 0:
        raise RuntimeError("R06 violates the no-target/no-training boundary")
    if Path(contract["output_directory"]) != OUTPUT:
        raise RuntimeError("frozen output directory mismatch")

    per_seed: dict[str, dict] = {}
    total_rows = total_docs = 0
    for seed in SEEDS:
        expected_count, expected_docs, expected_bytes, expected_hash = EXPECTED[seed]
        filename = f"seed-{seed}-continuity-alternatives.jsonl"
        path = OUTPUT / filename
        receipt_seed = receipt["per_seed"][str(seed)]
        if sha(path) != expected_hash or path.stat().st_size != expected_bytes:
            raise RuntimeError(f"committed prediction identity mismatch for seed {seed}")
        rows = [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]
        docs = {row["document_id"] for row in rows}
        ranks: dict[str, int] = {}
        for row in rows:
            if row["seed"] != seed or row["rank"] not in (2, 3, 4):
                raise RuntimeError(f"unexpected row identity/rank for seed {seed}")
            ranks[str(row["rank"])] = ranks.get(str(row["rank"]), 0) + 1
        if (len(rows), len(docs), path.stat().st_size, sha(path)) != (
            expected_count, expected_docs, expected_bytes, expected_hash
        ):
            raise RuntimeError(f"row-level summary mismatch for seed {seed}")
        if receipt_seed["selected_documents_scored"] != 64:
            raise RuntimeError(f"R06 selected-document count mismatch for seed {seed}")
        if receipt_seed["candidate_score_parity_documents"] != 64:
            raise RuntimeError(f"candidate-score parity receipt mismatch for seed {seed}")
        if receipt_seed["pair_logit_parity_documents"] != 64:
            raise RuntimeError(f"pair-logit parity receipt mismatch for seed {seed}")
        per_seed[str(seed)] = {
            "selected_documents": 64,
            "candidate_score_arrays_bit_identical_documents": 64,
            "pair_logits_bit_identical_documents": 64,
            "alternate_hypotheses_executed": len(rows),
            "documents_with_alternatives": len(docs),
            "rank_counts": ranks,
            "alternative_prediction_path": str(path),
            "alternative_prediction_sha256": expected_hash,
            "alternative_prediction_bytes": expected_bytes,
        }
        total_rows += len(rows)
        total_docs += len(docs)

    destination = OUTPUT / "II01-I5-DOWNSTREAM-MANIFEST.json"
    if destination.exists():
        raise FileExistsError(f"refusing to overwrite {destination}")
    manifest = {
        "schema": "kestrel.ii01.i5-downstream-manifest.v1",
        "status": "bounded_hypothesis_downstream_predictions_committed_manifest_reassembled",
        "assembly_type": "read_only_post_run_manifest_recovery",
        "downstream_contract_sha256": sha(CONTRACT),
        "runner_script_sha256": sha(RUNNER),
        "r06_partial_attempt_receipt_path": str(RECEIPT),
        "r06_partial_attempt_receipt_sha256": sha(RECEIPT),
        "assembly_script_path": str(Path(__file__)),
        "assembly_script_sha256": sha(Path(__file__)),
        "continuity_roots": sorted(contract["continuity_roots"]),
        "documents_per_seed": 64,
        "encoder_forward_passes": 0,
        "optimizer_updates": 0,
        "target_accessed": False,
        "per_seed": per_seed,
        "candidate_score_parity_documents": 192,
        "pair_logit_parity_documents": 192,
        "alternate_hypotheses_executed": total_rows,
        "seed_document_pairs_with_alternatives": total_docs,
        "timing": "not available; original post-loop exception interrupted timing manifest capture",
        "preserved_failure": "R06 recorded the post-loop NameError; prediction outputs were not modified.",
    }
    destination.write_text(json.dumps(manifest, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"manifest": str(destination), "sha256": sha(destination),
                      "alternate_hypotheses": total_rows, "seed_document_pairs": total_docs}, sort_keys=True))


if __name__ == "__main__":
    main()
