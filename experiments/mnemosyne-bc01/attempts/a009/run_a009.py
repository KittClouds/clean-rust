"""Run MNEM-BC01-B a009 and emit deterministic result plus timing sidecar."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

from cold_h_a009 import run_cold_h
from model_a009 import run_model_probes


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def write_json(path: Path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    data = (json.dumps(value, sort_keys=True, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    path.write_bytes(data)
    return hashlib.sha256(data).hexdigest()


def run(output: Path):
    here = Path(__file__).resolve().parent
    source_inputs = {
        "model_a009.py": sha256_file(here / "model_a009.py"),
        "cold_h_a009.py": sha256_file(here / "cold_h_a009.py"),
        "run_a009.py": sha256_file(here / "run_a009.py"),
    }
    model = run_model_probes()
    cold, timings = run_cold_h(output / "cold-H")
    receipt = {
        "campaign": "mnemosyne-bc01-space-exploration-v01",
        "attempt": "mnemosyne-bc01-a009",
        "status": "completed_pending_independent_oracle",
        "authority": "proposed",
        "scientific_qualification": "HOLD",
        "method": "exact rational latent model; exhaustive finite quotient/cost probes; append-only chunked cold-H file replay",
        "source_sha256": source_inputs,
        "probe_results": model,
        "cold_h_results": cold,
        "predeclared_acceptance": {
            "coupled_factor": "same per-root counts with distinct exact continuation prediction; retraction equals full cold replay",
            "latent_quotient": "z-conditioned quotient exact; quotient forgetting z exhibits a counterexample",
            "quasimetric": "symmetric cost/window quotient exact; asymmetric viability quotient remains exact while cost quotient fails; refined partition restores exact distances",
            "cold_h": "4 chunk caps; 1,000 decisions and 50 durable retraction records per cap; exact replay parity; hash verification",
        },
        "scope_limitations": [
            "Latent coupling uses a two-state Markov stress variable and two binary observations, not a learned latent-factor model.",
            "The 243-state directed-cost graph is a toy weighted transition skeleton; it is not a physical action-cost measurement.",
            "The cost-aware component refinement is exhaustively checked over Bell(4) component partitions, not over arbitrary state-space bisimulations.",
            "Cold-H byte counts are unbuffered file API bytes returned; the Windows OS cache may satisfy reads, so these are not physical-device byte counters.",
            "Query/retraction operations replay a presealed append-only history by causal cursor; this validates immutable-log reconstitution, not concurrent writer crash recovery.",
            "Generation envelope fields are deterministic a009 fixtures that match the a007 160-byte wire contract; they do not claim an actual cbwa generation handoff.",
        ],
    }
    output.mkdir(parents=True, exist_ok=True)
    receipt_sha = write_json(output / "MNEM-BC01-B-A009-RECEIPT.json", receipt)
    (output / "MNEM-BC01-B-A009-RECEIPT.json.sha256").write_text(
        f"{receipt_sha}  MNEM-BC01-B-A009-RECEIPT.json\n", encoding="ascii"
    )
    write_json(output / "MNEM-BC01-B-A009-TIMING.json", {
        "campaign": receipt["campaign"],
        "attempt": receipt["attempt"],
        "timings": timings,
    })
    print(json.dumps({"receipt_sha256": receipt_sha, "layout_count": len(cold), "output": str(output)}, sort_keys=True))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", required=True, type=Path)
    run(parser.parse_args().output)
