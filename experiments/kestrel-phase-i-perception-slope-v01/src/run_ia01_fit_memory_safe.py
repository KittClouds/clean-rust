"""IA01 execution revision that materializes only fields consumed by the loss.

The sampler, objective, optimizer, minibatch order, model and 600-update budget
are inherited unchanged from run_ia01_fit.py. The only change streams target
construction and releases the two unused candidate-enumeration arrays per
document instead of retaining them for the full fit population.
"""
from __future__ import annotations

import sys
from pathlib import Path


SRC = Path(__file__).resolve().parent
sys.path.insert(0, str(SRC))
import run_ia01_fit as base  # noqa: E402


def discard_unused_candidate_enumerations(built: dict) -> dict:
    built.pop("all_mention_candidates")
    built.pop("all_evidence_candidates")
    return built


def load_fit_samples(core):
    folder = base.PACK / "train_fit"
    inputs = base.read_jsonl(folder / "input.jsonl")
    targets = base.read_jsonl(folder / "target.jsonl")
    sources = base.read_jsonl(folder / "source_map.jsonl")
    indices = base.read_jsonl(folder / "feature_index.jsonl")
    if not (len(inputs) == len(targets) == len(sources) == len(indices)):
        raise ValueError("IA01 fit pack row counts differ")
    samples = []
    for inp, target, source, feature in zip(inputs, targets, sources, indices, strict=True):
        doc_ids = {row["document_id"] for row in (inp, target, source, feature)}
        if len(doc_ids) != 1:
            raise ValueError("IA01 fit pack document identity mismatch")
        built = core.build_targets(
            inp["text"], target, feature["offsets_char"],
            max_mention_width=core.CFG["model"]["candidate_span_max_width_tokens"],
            max_evidence_width=core.CFG["model"]["evidence_candidate_span_max_width_tokens"],
        )
        # doc_losses reconstructs these sets from offsets and gold positives.
        # It consumes mentions/nodes/positive_records, but neither prebuilt list.
        built = discard_unused_candidate_enumerations(built)
        samples.append({"input": inp, "target": target, "cache": feature, "built": built})
    return samples, indices


base.load_fit_samples = load_fit_samples
base.__file__ = str(Path(__file__).resolve())  # training receipt identifies this wrapper


if __name__ == "__main__":
    base.main()
