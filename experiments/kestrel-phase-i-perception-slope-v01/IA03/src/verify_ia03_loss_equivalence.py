"""Verify the exact lambda=1 CE factorization on saved Phase 0 logits only."""
from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

import numpy as np
import torch
import torch.nn.functional as F


ROOT = Path(__file__).resolve().parents[4]
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT = REL / "pilot"
DATA = PILOT / "dataset-r13-unique-train-full-dev/dev"
INDEX = PILOT / "features/pretrained/dev-index.json"
DIAG = REL / "phase0-capability-anatomy/diagnostics/K2_PRETRAINED_seed101_mention_audit"
OUT = ROOT / "experiments/kestrel-phase-i-perception-slope-v01/IA03/results/IA03-LOSS-EQUIVALENCE-RECEIPT.json"
CONTRACT = ROOT / "experiments/kestrel-phase-i-perception-slope-v01/IA03/IA03_EXECUTION_CONTRACT_V01.json"
MAX_WIDTH = 32


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def main() -> None:
    if not CONTRACT.exists() or json.loads(CONTRACT.read_text(encoding="utf-8"))["status"] != "FROZEN_BEFORE_IA03_FITTING":
        raise RuntimeError("IA03 execution contract must be frozen before the loss control")
    if OUT.exists():
        raise FileExistsError(f"refusing to overwrite {OUT}")
    sys.path.insert(0, str(PILOT))
    from pilot_tasks import ENTITY_TYPES, build_targets
    from predict_r13 import all_span_keys

    inputs = read_jsonl(DATA / "input.jsonl")
    targets = read_jsonl(DATA / "targets.jsonl")
    indices = json.loads(INDEX.read_text(encoding="utf-8"))
    if not (len(inputs) == len(targets) == len(indices)):
        raise RuntimeError("Phase 0 DEV input/target/index rows are not aligned")
    npz_path = DIAG / "candidate_span_logits.npz"
    logits_by_key = np.load(npz_path)
    rows = []
    max_loss_error = 0.0
    max_gradient_error = 0.0
    total_candidates = 0
    total_positive = 0
    for i, (inp, target, meta) in enumerate(zip(inputs, targets, indices, strict=True)):
        name = f"doc_{i}"
        if name not in logits_by_key:
            continue
        if not (inp["document_id"] == target["document_id"] == meta["document_id"]):
            raise RuntimeError(f"Phase 0 row identity mismatch at {i}")
        built = build_targets(inp["text"], target, meta["offsets_char"], max_mention_width=MAX_WIDTH, max_evidence_width=48)
        keys = all_span_keys(meta["offsets_char"], MAX_WIDTH)
        logits_np = np.asarray(logits_by_key[name], dtype=np.float32)
        if logits_np.shape != (len(keys), len(ENTITY_TYPES) + 1):
            raise RuntimeError(f"saved logit dimensions do not match declared candidates at {name}: {logits_np.shape} vs {len(keys)}")
        labels = [0 if key not in built["mentions"] else ENTITY_TYPES.index(built["mentions"][key]["mention"]["entity_type"]) + 1 for key in keys]
        y = torch.tensor(labels, dtype=torch.long)
        z1 = torch.tensor(logits_np.copy(), dtype=torch.float32, requires_grad=True)
        z2 = torch.tensor(logits_np.copy(), dtype=torch.float32, requires_grad=True)
        ce = F.cross_entropy(z1, y)
        exists_logit = torch.logsumexp(z2[:, 1:], dim=-1) - z2[:, 0]
        binary = F.binary_cross_entropy_with_logits(exists_logit, (y > 0).float())
        pos = y > 0
        p = int(pos.sum())
        n = int(y.numel())
        conditional = z2.new_zeros(())
        if p:
            cond_logits = z2[pos, 1:] - torch.logsumexp(z2[pos, 1:], dim=-1, keepdim=True)
            conditional = F.cross_entropy(cond_logits, y[pos] - 1)
        factored = binary + (p / n) * conditional
        ce.backward()
        factored.backward()
        loss_error = float(torch.abs(ce.detach() - factored.detach()))
        grad_error = float(torch.max(torch.abs(z1.grad - z2.grad)))
        max_loss_error = max(max_loss_error, loss_error)
        max_gradient_error = max(max_gradient_error, grad_error)
        total_candidates += n
        total_positive += p
        rows.append({"document_id": inp["document_id"], "candidate_count": n, "positive_count": p,
                     "original_ce": float(ce.detach()), "factorized_ce": float(factored.detach()),
                     "absolute_loss_error": loss_error, "maximum_logit_gradient_error": grad_error})
    if len(rows) != len(logits_by_key.files):
        raise RuntimeError("not all saved Phase 0 logit arrays were paired with input rows")
    receipt = {
        "schema": "kestrel.ia03.loss-equivalence-receipt.v1",
        "status": "verified_on_saved_logits_only",
        "scope": "No encoder forward, no model checkpoint load, no training, no DEV split beyond the previously saved 64-document Phase 0 diagnostic panel.",
        "contract_sha256": sha256(CONTRACT),
        "logits_sha256": sha256(npz_path),
        "phase0_documents": len(rows), "candidate_count": total_candidates, "positive_count": total_positive,
        "lambda_exist": 1.0,
        "aggregation": "Per-document mean multiclass CE compared with mean binary marginal-existence BCE plus (P/N) times mean positive conditional-type CE.",
        "max_absolute_loss_error": max_loss_error,
        "max_absolute_logit_gradient_error": max_gradient_error,
        "tolerance": 2e-5,
        "pass": max_loss_error <= 2e-5 and max_gradient_error <= 2e-5,
        "documents": rows,
        "source_sha256": {"dev_input": sha256(DATA / "input.jsonl"), "dev_targets": sha256(DATA / "targets.jsonl"),
                          "dev_index": sha256(INDEX), "script": sha256(Path(__file__))},
        "no_threshold_or_architecture_selection": True
    }
    if not receipt["pass"]:
        raise RuntimeError(f"loss identity exceeds frozen tolerance: {max_loss_error}, {max_gradient_error}")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({k: v for k, v in receipt.items() if k != "documents"}, sort_keys=True))


if __name__ == "__main__":
    main()
