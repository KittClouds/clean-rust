"""Run immutable GF-06 native candidates on frozen inputs in an isolated tree."""
from __future__ import annotations

import hashlib
import json
import shutil
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]
GF06 = HERE.parent / "abyss-our-space-gf-06-v01"
RUN = HERE / "results" / "gf06-native-replay-v01"
STAGES = (
    "acquisition_ns", "construction_ns", "traversal_ns", "scoring_ns",
    "ranking_ns", "witness_ns", "evidence_ns",
)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def load(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: replay_gf06_native_v01.py <release-binary>")
    binary = Path(sys.argv[1]).resolve()
    if not binary.is_file():
        raise SystemExit(f"native runner not found: {binary}")
    if RUN.exists():
        raise SystemExit(f"refusing to overwrite existing replay directory: {RUN}")

    RUN.mkdir(parents=True)
    shutil.copytree(GF06 / "data" / "fixtures", RUN / "data" / "fixtures")
    (RUN / "scripts").mkdir()
    for name in ("verify_integrated.py", "summarize_frontier.py"):
        shutil.copy2(GF06 / "scripts" / name, RUN / "scripts" / name)
    (RUN / "results").mkdir()
    shutil.copy2(GF06 / "results" / "PROCESS-OBSERVATION-V08.json", RUN / "results" / "PROCESS-OBSERVATION-V08.json")

    manifest = load(GF06 / "data" / "fixtures" / "POPULATION-MANIFEST-GF06-V01.json")
    copied_inputs = []
    for path in sorted((RUN / "data" / "fixtures").iterdir()):
        if path.is_file():
            source = GF06 / "data" / "fixtures" / path.name
            copied_inputs.append({
                "file": path.name,
                "bytes": path.stat().st_size,
                "sha256": sha256(path),
                "source_sha256": sha256(source),
                "exact_copy": path.stat().st_size == source.stat().st_size and sha256(path) == sha256(source),
            })
    if not copied_inputs or not all(row["exact_copy"] for row in copied_inputs):
        raise SystemExit("frozen fixture copy verification failed")

    started = time.perf_counter()
    native = subprocess.run([str(binary)], cwd=RUN, capture_output=True, text=True, check=False)
    native_elapsed = time.perf_counter() - started
    (HERE / "results" / "GF07-GF06-NATIVE-REPLAY-STDOUT-V01.txt").write_text(native.stdout, encoding="utf-8")
    (HERE / "results" / "GF07-GF06-NATIVE-REPLAY-STDERR-V01.txt").write_text(native.stderr, encoding="utf-8")
    if native.returncode != 0:
        raise SystemExit(f"native replay exit={native.returncode}: {native.stderr[-4000:]}")

    verifier = subprocess.run(
        [sys.executable, str(RUN / "scripts" / "verify_integrated.py")],
        cwd=RUN, capture_output=True, text=True, check=False,
    )
    (HERE / "results" / "GF07-GF06-PYTHON-VERIFIER-STDOUT-V01.txt").write_text(verifier.stdout, encoding="utf-8")
    (HERE / "results" / "GF07-GF06-PYTHON-VERIFIER-STDERR-V01.txt").write_text(verifier.stderr, encoding="utf-8")
    if verifier.returncode != 0:
        raise SystemExit(f"independent Python verifier exit={verifier.returncode}: {verifier.stderr[-4000:]}")

    summarizer = subprocess.run(
        [sys.executable, str(RUN / "scripts" / "summarize_frontier.py")],
        cwd=RUN, capture_output=True, text=True, check=False,
    )
    (HERE / "results" / "GF07-GF06-COST-SUMMARIZER-STDOUT-V01.txt").write_text(summarizer.stdout, encoding="utf-8")
    (HERE / "results" / "GF07-GF06-COST-SUMMARIZER-STDERR-V01.txt").write_text(summarizer.stderr, encoding="utf-8")
    if summarizer.returncode != 0:
        raise SystemExit(f"cost summarizer exit={summarizer.returncode}: {summarizer.stderr[-4000:]}")

    old_runs = {p.name: load(p) for p in (GF06 / "results").glob("GF06-*-T??-V08.json")}
    new_runs = {p.name: load(p) for p in (RUN / "results").glob("GF06-*-T??-V08.json")}
    if len(old_runs) != 90 or len(new_runs) != 90:
        raise SystemExit(f"expected 90 receipts, historical={len(old_runs)} replay={len(new_runs)}")
    comparisons = []
    for name, old in sorted(old_runs.items()):
        new = new_runs.get(name)
        comparisons.append({
            "file": name,
            "exists": new is not None,
            "canonical_sha256_equal": bool(new) and old["canonical_sha256"] == new["canonical_sha256"],
            "identity_equal": bool(new) and old["identity"] == new["identity"],
            "strategy_equal": bool(new) and old["strategy"] == new["strategy"],
            "trial_equal": bool(new) and old["trial"] == new["trial"],
            "full_consumer_output_equal": bool(new) and old["consumers"] == new["consumers"],
        })
    deterministic_match = all(
        row["exists"] and row["canonical_sha256_equal"] and row["identity_equal"]
        and row["strategy_equal"] and row["trial_equal"] and row["full_consumer_output_equal"]
        for row in comparisons
    )
    parity = load(RUN / "results" / "GF06-INDEPENDENT-PYTHON-PARITY-V08.json")
    frontier = load(RUN / "results" / "GF06-COMPLETE-COST-FRONTIER-V04.json")
    new_comparison = load(RUN / "results" / "GF06-INTEGRATED-COMPARISON-V08.json")
    trial_rows = []
    for trial in range(1, 6):
        group = [row for row in new_runs.values() if row["trial"] == trial]
        by_strategy = {}
        for strategy in sorted({row["strategy"] for row in group}):
            selected = [row for row in group if row["strategy"] == strategy]
            by_strategy[strategy] = {
                "stage_sum_ns": sum(sum(row["costs"][stage] for stage in STAGES) for row in selected),
                "logical_acquisitions": sum(row["costs"]["logical_acquisitions"] for row in selected),
                "logical_source_bytes": sum(row["costs"]["logical_source_bytes"] for row in selected),
                "coordinate_products": sum(row["costs"]["coordinate_products"] for row in selected),
                "evidence_bytes": sum(row["costs"]["evidence_bytes"] for row in selected),
                "modeled_peak_bytes_max": max(row["costs"]["modeled_peak_bytes"] for row in selected),
            }
        trial_rows.append({"trial": trial, "by_strategy": by_strategy})

    receipt = {
        "schema": "gf07.gf06-native-replay.v1",
        "campaign": "abyss-our-space-gf-07-v01",
        "native_source_workspace": str(GF06),
        "release_binary": str(binary),
        "frozen_fixture_manifest_sha256": sha256(GF06 / "data" / "fixtures" / "POPULATION-MANIFEST-GF06-V01.json"),
        "copied_fixture_files": len(copied_inputs),
        "copied_fixture_bytes": sum(row["bytes"] for row in copied_inputs),
        "all_fixture_copies_exact": all(row["exact_copy"] for row in copied_inputs),
        "native_replay_exit_code": native.returncode,
        "native_runner_elapsed_seconds": native_elapsed,
        "native_receipts": len(new_runs),
        "deterministic_results_match_historical": deterministic_match,
        "all_90_receipts_compared": comparisons,
        "independent_python_verifier": parity,
        "cost_frontier": frontier,
        "integrated_comparison": new_comparison,
        "matched_trial_vectors": trial_rows,
        "timing_scope": "five same-process sequential repeats; strategy order fixed by the inherited runner; timing fields are observational, not CPU or physical I/O; this is a same-host replay, not a cross-campaign performance claim",
        "scope_limit": "Exact frozen synthetic GF-06 inputs only; does not certify production authorization, concurrency, durability, reclamation, or real archive suitability.",
    }
    output = HERE / "results" / "GF07-GF06-NATIVE-REPLAY-VERIFICATION-V01.json"
    output.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({
        "receipt": str(output),
        "native_replay_exit_code": native.returncode,
        "native_receipts": len(new_runs),
        "deterministic_results_match_historical": deterministic_match,
        "python_verified_receipts": parity.get("native_receipts_verified"),
        "population_generations": parity.get("population_generations_verified"),
        "python_mismatches": parity.get("mismatches"),
        "all_exact_fixture_copies": all(row["exact_copy"] for row in copied_inputs),
    }, indent=2))
    if (not deterministic_match or parity.get("native_receipts_verified") != 90
            or parity.get("mismatches") != 0):
        raise SystemExit("GF-06 native replay audit invariant failed")


if __name__ == "__main__":
    main()
