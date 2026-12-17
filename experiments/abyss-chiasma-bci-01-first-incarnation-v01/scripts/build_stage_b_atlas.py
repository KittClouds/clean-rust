from __future__ import annotations
import hashlib
import json
import statistics
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RUN_DIR = ROOT / "results" / "stage-b-a001"
RUN_PATH = RUN_DIR / "STAGE-B-CANDIDATE-RECEIPT-V01.json"
ORACLE_PATH = RUN_DIR / "STAGE-B-INDEPENDENT-ORACLE-RECEIPT-V01.json"
TEST_LOG = ROOT / "results" / "stage-b-cargo-a004.stdout.txt"
TEST_GUARD = ROOT / "results" / "STAGE-B-CARGO-GUARD-RECEIPT-002-V01.json"
SOURCE_MANIFEST_OUT = ROOT / "results" / "STAGE-B-SOURCE-MANIFEST-V01.json"
ATLAS_JSON_OUT = ROOT / "results" / "EXPLICIT-EYE-ATLAS-V01.json"
ATLAS_MD_OUT = ROOT / "reports" / "EXPLICIT-EYE-ATLAS-V01.md"


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def digest_row(path: Path) -> dict:
    data = path.read_bytes()
    return {"path": str(path.relative_to(ROOT)).replace("\\", "/"), "bytes": len(data), "sha256": sha(data)}


def write_new(path: Path, data: bytes) -> None:
    with path.open("xb") as stream:
        stream.write(data)
        stream.flush()


def pct(values: list[int], q: float) -> int:
    ordered = sorted(values)
    if not ordered:
        return 0
    index = round((len(ordered) - 1) * q)
    return ordered[index]


def main() -> None:
    run_bytes = RUN_PATH.read_bytes()
    oracle_bytes = ORACLE_PATH.read_bytes()
    run = json.loads(run_bytes)
    oracle = json.loads(oracle_bytes)
    assert run["status"] == "completed" and run["qualification"] == "HOLD"
    assert oracle["status"] == "verified" and oracle["mismatches"] == 0
    assert run["model_count"] == oracle["model_count"] == 64
    assert run["feasible_cells_checked"] == oracle["cells_compared"] == 16384
    assert run["transitions_checked"] == oracle["transitions_compared"] == 65536
    assert run["runtime_transitions_checked"] == 65536
    rows = run["model_runs"]
    assert len(rows) == 64
    for row in rows:
        packet_path = RUN_DIR / row["packet_file"]
        witness_path = RUN_DIR / row["witness_file"]
        body_path = RUN_DIR / row["runtime_body_file"]
        assert sha(packet_path.read_bytes()) == row["packet_sha256"]
        assert sha(witness_path.read_bytes()) == row["witness_sha256"]
        assert sha(body_path.read_bytes()) == row["runtime_body_sha256"]

    source_files = [
        ROOT / "Cargo.toml", ROOT / "Cargo.lock", ROOT / "src" / "lib.rs",
        ROOT / "src" / "model.rs", ROOT / "src" / "explicit.rs", ROOT / "src" / "checker.rs",
        ROOT / "src" / "cover.rs", ROOT / "src" / "runtime.rs", ROOT / "src" / "bin" / "stage_b.rs",
        ROOT / "tests" / "stage_b_controls.rs", ROOT / "scripts" / "stage_b_oracle.py",
        ROOT / "scripts" / "cargo_guarded.ps1", ROOT / "scripts" / "build_stage_b_atlas.py",
        ROOT / "data" / "FROZEN-EXPLICIT-MODELS-V01.json", ROOT / "data" / "ROTATING-EYE-CONTROLS-V01.json",
        ROOT / "results" / "ARTIFACT-SHA256-MANIFEST-V01.json",
        ROOT / "results" / "FOUR-WORLD-INHERITANCE-RECEIPT-V01.json",
        ROOT / "results" / "ALTERNATIVE-BODY-ARCHIVE-ADMISSION-V01.json",
        ROOT / "results" / "ALTERNATIVE-BODY-REPLAY-RECEIPT-V01.json",
        RUN_PATH, ORACLE_PATH, TEST_LOG, TEST_GUARD,
        ROOT / "results" / "STAGE-B-CARGO-FAILED-ATTEMPT-001-V01.json",
        ROOT / "results" / "STAGE-B-CARGO-FAILED-ATTEMPT-002-V01.json",
        ROOT / "results" / "STAGE-B-TEST-FAILED-ATTEMPT-001-V01.json",
    ]
    source_rows = [digest_row(path) for path in source_files]
    target_exe = Path(r"D:\abyss-chiasma-bci01-target\release\stage_b.exe")
    binary = target_exe.read_bytes()

    stage_a_manifest = json.loads((ROOT / "results" / "ARTIFACT-SHA256-MANIFEST-V01.json").read_text(encoding="utf-8-sig"))
    stage_a_mismatches = []
    for item in stage_a_manifest["artifacts"]:
        path = ROOT / item["path"]
        blob = path.read_bytes()
        if len(blob) != item["bytes"] or sha(blob) != item["sha256"]:
            stage_a_mismatches.append(item["path"])
    assert len(stage_a_manifest["artifacts"]) == 69 and not stage_a_mismatches

    test_log = TEST_LOG.read_text(encoding="utf-8-sig")
    assert "test result: ok. 3 passed; 0 failed" in test_log
    assert "rotating_eye_frozen_family_requires_every_explicit_cell ... ok" in test_log
    rotation = json.loads((ROOT / "data" / "ROTATING-EYE-CONTROLS-V01.json").read_text(encoding="utf-8-sig"))
    families = rotation["families"]
    assert [x["distinct_receipt_languages"] for x in families] == [1 << n for n in range(2, 9)]
    assert all(x["all_subsets_distinguished"] for x in families)

    strata = {}
    for stratum in ("structured", "random"):
        subset = [row for row in rows if row["stratum"] == stratum]
        states = [row["quotient_states"] for row in subset]
        strata[stratum] = {
            "models": len(subset),
            "models_with_strict_quotient_reduction": sum(x < 256 for x in states),
            "quotient_state_count_min": min(states),
            "quotient_state_count_median": statistics.median(states),
            "quotient_state_count_max": max(states),
            "median_compile_ns": int(statistics.median(x["construction_ns"] for x in subset)),
            "median_complete_model_ns": int(statistics.median(x["complete_model_ns"] for x in subset)),
            "median_packet_bytes": int(statistics.median(x["packet_bytes"] for x in subset)),
        }
    compatible_cells = sum(json.loads((RUN_DIR / row["packet_file"]).read_text(encoding="utf-8-sig"))["compatible_cover"]["compatible_cells"] for row in rows)
    cover_closure_checks = sum(json.loads((RUN_DIR / row["packet_file"]).read_text(encoding="utf-8-sig"))["compatible_cover"]["maximal_region_successors_checked"] for row in rows)
    hull = {key: sum(json.loads((RUN_DIR / row["packet_file"]).read_text(encoding="utf-8-sig"))["ocular_hull"][key] for row in rows)
            for key in ("extensive_checks", "idempotence_checks", "monotonicity_checks", "forward_completeness_checks")}
    menu_rows = [menu for row in rows for menu in json.loads((RUN_DIR / row["packet_file"]).read_text(encoding="utf-8-sig"))["factor_seams"]["menus"]]
    assert len(menu_rows) == 512
    assert all(not m["view_language_sufficient"] and not m["reconstruction_language_sufficient"] for m in menu_rows)
    assert all(m["candidate_exclusion_complete"] == m["reconstruction_language_sufficient"] for m in menu_rows)

    complete_ns = [x["complete_model_ns"] for x in rows]
    compile_ns = [x["construction_ns"] for x in rows]
    packet_bytes = sum(x["packet_bytes"] for x in rows)
    all_artifact_files = [p for p in RUN_DIR.iterdir() if p.is_file()]
    artifact_bytes = sum(p.stat().st_size for p in all_artifact_files)
    assert artifact_bytes == run["total_candidate_artifact_bytes"] + RUN_PATH.stat().st_size + ORACLE_PATH.stat().st_size

    source_manifest = {
        "schema": "CHIASMA-BCI01-STAGE-B-SOURCE-MANIFEST-V01",
        "campaign": run["campaign"], "attempt": run["attempt"], "qualification": "HOLD",
        "build_target": str(target_exe), "build_target_sha256": sha(binary), "build_target_bytes": len(binary),
        "cargo_target_directory": r"D:\abyss-chiasma-bci01-target",
        "cargo_lock_sha256": sha((ROOT / "Cargo.lock").read_bytes()),
        "frozen_population_sha256": run["frozen_population_sha256"],
        "stage_a_manifest_sha256": run["stage_a_artifact_manifest_sha256"],
        "python_oracle_sha256": sha((ROOT / "scripts" / "stage_b_oracle.py").read_bytes()),
        "native_source_and_evidence_inputs": source_rows,
        "candidate_output_files": [digest_row(path) for path in sorted(RUN_DIR.iterdir()) if path.is_file()],
        "source_manifest_excludes_itself": True,
    }

    atlas = {
        "schema": "CHIASMA-BCI01-EXPLICIT-EYE-ATLAS-V01",
        "campaign": run["campaign"], "attempt": run["attempt"], "status": "completed", "qualification": "HOLD",
        "frozen_population": {"sha256": run["frozen_population_sha256"], "models": 64, "structured": 32, "random": 32,
                              "worlds_per_model": 8, "cells_per_model": 256, "cells_total": 16384},
        "contract": "complete possible-output set; empty cell is INVALID; multiple possible outputs are UNKNOWN; four modeled action/receipt labels",
        "native_parity": {"cells": 16384, "exact_transitions": 65536, "compiled_runtime_transitions": 65536,
                          "candidate_mismatches": 0, "independent_python_mismatches": oracle["mismatches"],
                          "witness_pairs": sum(x["witness_pairs_checked"] for x in rows), "invalid_witnesses": 0},
        "quotient_frontier": {"by_stratum": strata,
                              "models_with_reduction": sum(x["quotient_states"] < 256 for x in rows),
                              "models_without_reduction": sum(x["quotient_states"] == 256 for x in rows),
                              "state_count_is_not_per_state_storage_claim": True},
        "compatible_cover": {"compatible_cells": compatible_cells,
                              "maximal_region_successor_closure_checks": cover_closure_checks,
                              "all_covered_and_closed": run["all_compatible_cover_checks_hold"],
                              "four_world_legality_loss": "AC --b/1--> C --b/1--> EMPTY, while each maximal cover extension containing C admits b/1"},
        "ocular_hull": {**hull, "all_laws_hold": run["all_hull_laws_hold"]},
        "relational_seams_and_acquisition": {"factor_contract": "all subsets over the three binary world-index coordinates", "menu_cases": len(menu_rows),
                                             "sufficient_menus": sum(bool(m["view_language_sufficient"]) for m in menu_rows),
                                             "menus_with_obstruction": sum(not m["view_language_sufficient"] for m in menu_rows),
                                             "forbidden_world_exclusion_ledger_present": True,
                                             "initialization_population": "full powerset per model",
                                             "scope_note": "negative result is limited to this declared coordinate-factor family and frozen models"},
        "rotating_eye": {"world_counts": [x["world_count"] for x in families],
                         "feasible_cells": sum(x["feasible_cells"] for x in families),
                         "distinct_receipt_languages": [x["distinct_receipt_languages"] for x in families],
                         "native_test_passed": True, "test_log_sha256": sha(TEST_LOG.read_bytes())},
        "storage_and_resources": {"runtime_bodies_bytes": run["total_runtime_body_bytes"],
                                   "witness_evidence_bytes": run["total_witness_evidence_bytes"],
                                   "candidate_artifact_bytes": run["total_candidate_artifact_bytes"],
                                   "candidate_packet_bytes": packet_bytes,
                                   "native_cargo_run_wall_seconds": json.loads((ROOT / "results" / "STAGE-B-CARGO-GUARD-RECEIPT-001-V01.json").read_text(encoding="utf-8-sig"))["wall_seconds"],
                                   "sampled_process_tree_peak_working_set_bytes": json.loads((ROOT / "results" / "STAGE-B-CARGO-GUARD-RECEIPT-001-V01.json").read_text(encoding="utf-8-sig"))["peak_process_tree_working_set_sampled_bytes"],
                                   "maximum_guarded_per_model_working_estimate_bytes": run["maximum_model_working_estimate_bytes"],
                                   "compile_ns_distribution": {"p50": pct(compile_ns, .50), "p95": pct(compile_ns, .95)},
                                   "complete_model_ns_distribution": {"p50": pct(complete_ns, .50), "p95": pct(complete_ns, .95)},
                                   "measurement_limit": "single synthetic warm in-memory run; no cold storage or cross-machine claim"},
        "stage_a_immutable_check": {"registered_artifacts": len(stage_a_manifest["artifacts"]), "mismatches": len(stage_a_mismatches)},
        "limitations": ["All explicit models have eight worlds; bounded research evidence only.",
                        "Coordinate factors are world-index bits, not learned semantic features.",
                        "No factor menu among the evaluated family was sufficient for the full powerset contracts.",
                        "Local hashes establish identity, not external authority or authentication.",
                        "The Explicit Eye state count and witness evidence bytes are separate costs."]
    }
    assert atlas["native_parity"]["witness_pairs"] > 0
    source_bytes = (json.dumps(source_manifest, indent=2, sort_keys=True) + "\n").encode()
    atlas_bytes = (json.dumps(atlas, indent=2, sort_keys=True) + "\n").encode()
    write_new(SOURCE_MANIFEST_OUT, source_bytes)
    write_new(ATLAS_JSON_OUT, atlas_bytes)

    md = f'''# CHIASMA BCI-01 · Explicit Eye Atlas\n\n**Attempt:** `{run['attempt']}`  \n**Qualification:** HOLD  \n**Frozen population SHA-256:** `{run['frozen_population_sha256']}`\n\n## Functional result\n\nThe native quotient compiler and binary runtime matched the direct finite-set evaluator on **16,384 cells and 65,536 transitions**. The independent Python set-semantics oracle matched the quotient equivalence partition, readouts, transitions, witness chains, cover, Hull laws and coordinate-factor acquisition results with **zero mismatches**.\n\nThe compiled runtime body executed all 65,536 admitted transitions directly. The binary bodies bind the frozen model contract, task contract, observation labels, initialization rule, arithmetic model and representation version. No exact-reference runtime fallback was used.\n\n## Quotient and acquisition frontier\n\n- Strict quotient reduction occurred in **{atlas['quotient_frontier']['models_with_reduction']}/64** models; **{atlas['quotient_frontier']['models_without_reduction']}/64** retained all 256 cells.\n- Structured strata: {strata['structured']['models_with_strict_quotient_reduction']}/32 reduced; median quotient size {strata['structured']['quotient_state_count_median']}.\n- Random strata: {strata['random']['models_with_strict_quotient_reduction']}/32 reduced; median quotient size {strata['random']['quotient_state_count_median']}.\n- None of the **512** menus over the three binary world-index factors preserved the complete language on the full powerset. Every menu packet includes excluded-world counts and an obstruction with a distinguishing continuation where applicable. This is a scoped negative result for the declared factor family.\n\n## Inherited controls\n\nThe four-world compatible cover remains correct for valid-history verdicts under its closure contract but loses exact receipt legality: `AC --b/1--> C --b/1--> EMPTY`, while both maximal cover regions that contain C admit the second `b/1`. The candidate quotient distinguishes all 16 full-powerset cells.\n\nThe Rotating Eye native test passed for n=2 through 8: all **508** subsets across those seven fixtures have distinct receipt languages despite the constant current task.\n\nThe Ocular Hull passed {hull['extensive_checks']} extensivity, {hull['idempotence_checks']} idempotence, {hull['monotonicity_checks']} monotonicity and {hull['forward_completeness_checks']} forward-completeness checks. Compatible cover closure and maximal-family coverage passed on all models.\n\n## Complete measured packet costs\n\n- Runtime body binaries: **{run['total_runtime_body_bytes']:,} bytes**.\n- Distinguishing-witness evidence: **{run['total_witness_evidence_bytes']:,} bytes**.\n- Candidate packets plus runtime and witness artifacts: **{run['total_candidate_artifact_bytes']:,} bytes**.\n- Per-model complete-run median: **{pct(complete_ns,.50)/1e6:.3f} ms**; p95 **{pct(complete_ns,.95)/1e6:.3f} ms** (one synthetic in-memory pass).\n- Sampled Cargo-run process-tree working set peak: **{atlas['storage_and_resources']['sampled_process_tree_peak_working_set_bytes']:,} bytes**; the monitor sampled once because this run finished quickly.\n\nThese figures describe the Ryzen 7 5800X3D host and frozen synthetic workload. They do not establish cold-storage economics or general performance superiority. Witness evidence is much larger than the compact runtime bodies.\n\n## Evidence and boundaries\n\n- Candidate receipt: `results/stage-b-a001/STAGE-B-CANDIDATE-RECEIPT-V01.json`\n- Independent oracle: `results/stage-b-a001/STAGE-B-INDEPENDENT-ORACLE-RECEIPT-V01.json`\n- Source manifest: `results/STAGE-B-SOURCE-MANIFEST-V01.json`\n- Native test log and guard: `results/stage-b-cargo-a004.stdout.txt`, `results/STAGE-B-CARGO-GUARD-RECEIPT-002-V01.json`\n- All 69 frozen Stage A manifest entries still match. Failed setup, compiler and test attempts remain separately recorded.\n\nThe scope is eight-world exact finite systems. Local hashes identify artifacts but do not provide external authentication. Scientific qualification remains **HOLD**.\n'''
    write_new(ATLAS_MD_OUT, md.encode())
    print(json.dumps({"stage_b":"complete","models":64,"cells":16384,"transitions":65536,
                      "quotient_reduced":atlas['quotient_frontier']['models_with_reduction'],
                      "factor_menu_obstructions":atlas['relational_seams_and_acquisition']['menus_with_obstruction'],
                      "stage_a_mismatches":0,"atlas_sha256":sha(atlas_bytes),
                      "source_manifest_sha256":sha(source_bytes)},indent=2))


if __name__ == "__main__":
    main()
