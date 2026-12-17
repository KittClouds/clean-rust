"""Replay the frozen GF-04 independent verifier into the isolated GF-07 workspace."""
from __future__ import annotations

import hashlib
import importlib.util
import json
import shutil
import time
from pathlib import Path


HERE = Path(__file__).resolve().parents[1]
GF04 = HERE.parents[1] / "abyss-our-space-gf-04-v01"
SOURCE_RUN = GF04 / "results" / "gf04-v03"
AUDIT_RUN = HERE / "results" / "gf04-replay-v01"
VERIFIER = GF04 / "scripts" / "verify_gf04_outputs.py"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> None:
    if AUDIT_RUN.exists():
        raise SystemExit(f"refusing to overwrite existing audit output: {AUDIT_RUN}")
    AUDIT_RUN.mkdir(parents=True)
    for name in ("GF04-RUST-RAW-V01.tsv", "GF04-RUST-TOPK-V01.tsv"):
        shutil.copy2(SOURCE_RUN / name, AUDIT_RUN / name)
    shutil.copytree(SOURCE_RUN / "bitplanes", AUDIT_RUN / "bitplanes")

    spec = importlib.util.spec_from_file_location("gf04_independent_verifier", VERIFIER)
    if spec is None or spec.loader is None:
        raise SystemExit("could not load the pinned GF-04 verifier")
    verifier = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(verifier)
    verifier.ROOT = GF04
    verifier.POP = GF04 / "POPULATION-MANIFEST-GF04-V01.json"
    verifier.RUN = AUDIT_RUN
    verifier.RAW = AUDIT_RUN / "GF04-RUST-RAW-V01.tsv"
    verifier.TOPS = AUDIT_RUN / "GF04-RUST-TOPK-V01.tsv"

    started = time.perf_counter()
    verifier.main()
    elapsed = time.perf_counter() - started
    output = AUDIT_RUN / "GF04-INDEPENDENT-PARITY-RECEIPT-V01.json"
    expected = SOURCE_RUN / output.name
    actual_data = json.loads(output.read_text(encoding="utf-8"))
    expected_data = json.loads(expected.read_text(encoding="utf-8"))
    comparison = actual_data == expected_data
    receipt = {
        "schema": "gf07.replay-receipt.v1",
        "campaign": "abyss-our-space-gf-07-v01",
        "replay": "GF-04 frozen independent verifier; original verifier bytes imported unchanged; output redirected to isolated GF-07 directory",
        "verifier_path": str(VERIFIER),
        "verifier_sha256": sha256(VERIFIER),
        "population_manifest_sha256": sha256(verifier.POP),
        "rust_raw_sha256": sha256(verifier.RAW),
        "rust_topk_sha256": sha256(verifier.TOPS),
        "bitplane_file_count": len(list((AUDIT_RUN / "bitplanes").glob("*.bp13"))),
        "bitplane_total_bytes": sum(p.stat().st_size for p in (AUDIT_RUN / "bitplanes").glob("*.bp13")),
        "historical_receipt_sha256": sha256(expected),
        "replayed_receipt_sha256": sha256(output),
        "receipt_content_matches_historical": comparison,
        "replay_elapsed_seconds": elapsed,
        "replayed_summary": actual_data,
        "scope_limit": "Frozen synthetic evidence only; this does not extend the measured workload or qualify the organ.",
    }
    target = HERE / "results" / "GF07-REPLAY-AND-FRESH-CONTROL-RECEIPTS-V01.json"
    target.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    if not comparison:
        raise SystemExit("replayed verifier receipt differs from the historical receipt")
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    main()
