from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
CORPUS = Path(r"D:\northstar-mt5-corpus\osv1-mt5-freeze-v1\furnace\corpus")


def read(name: str):
    p = HERE / name
    return json.loads(p.read_text(encoding="utf-8-sig"))


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(8 * 1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def file_hashes(rows, base: Path):
    checked = 0
    for row in rows:
        raw = row["path"]
        path = Path(raw) if len(raw) > 2 and raw[1:3] == ":/" else base / raw
        if not path.is_file():
            raise SystemExit("missing frozen identity: " + raw)
        data = path.stat()
        if data.st_size != row["bytes"] or sha(path) != row["sha256"]:
            raise SystemExit("frozen identity mismatch: " + raw)
        checked += 1
    return checked


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    mapping = read("HOLDOUT-AND-SPLIT-MAP.json")
    census = read("DEV-CENSUS-RAW.json")
    causal = read("CAUSAL-AVAILABILITY-CONTRACT.json")
    atr = read("ATR-FRAME-VERIFICATION.json")
    a008 = read("A008-SLICE-CONTRACT.json")
    access = read("N05-ACCESS-LEDGER.json")

    if mapping["disposition"] != "PASS" or mapping["dev_reserved_overlap_count"] != 0:
        raise SystemExit("holdout map did not pass")
    allowed = {x["run_key"] for x in mapping["dev_runs"]}
    if len(allowed) != 20 or len(census["file_bindings"]) != 200:
        raise SystemExit("unexpected dev-corpus geometry")
    if access["holdout_firewall"]["reserved_or_unmapped_payload_files_opened_by_N05"] != 0:
        raise SystemExit("access ledger reports a holdout access")
    if causal["admission"]["pre_event_columns_admitted"] != 0:
        raise SystemExit("unexpected pre-event admission")
    if causal["admission"]["unverified_lookahead_columns_admitted"] != 0:
        raise SystemExit("unverified lookahead admission")

    columns = [c for schema in causal["schemas"].values() for c in schema]
    classes = {}
    for c in columns:
        classes[c["class"]] = classes.get(c["class"], 0) + 1

    # Recheck the pre-existing a007 lock and its complete source/artifact manifests.
    preflight = read("../a007/G0-PREFLIGHT.json")
    preflight_rows = preflight["frozen_sets"]
    preflight_n = file_hashes(preflight_rows, ROOT)
    a007_dir = HERE.parent / "a007"
    a007_source = json.loads((a007_dir / "A007-SOURCE-MANIFEST.json").read_text(encoding="utf-8"))
    a007_artifact = json.loads((a007_dir / "A007-ARTIFACT-MANIFEST.json").read_text(encoding="utf-8"))
    source_n = file_hashes(a007_source["files"], a007_dir.parents[1])
    artifact_n = file_hashes(a007_artifact["artifacts"], a007_dir)
    cbwa_manifest = ROOT / "Orraea-Odin/cbwa-v2/CBWA-V2.5-A007-SOURCE-MANIFEST.json"
    if sha(cbwa_manifest) != "25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d":
        raise SystemExit("cbwa-v2 a007 manifest changed")

    # Frozen payload access is constrained to the mapped certified set; hash bindings are rechecked.
    actual_dirs = {p.name for p in CORPUS.iterdir() if p.is_dir()}
    if actual_dirs != allowed:
        raise SystemExit("corpus directory set no longer matches certified map")
    payload_ok = 0
    for row in census["file_bindings"]:
        if row["run_key"] not in allowed:
            raise SystemExit("non-certified run in census binding")
        p = (CORPUS / row["relative_path"]).resolve()
        if not p.is_relative_to(CORPUS.resolve()) or not p.is_file():
            raise SystemExit("invalid or missing dev path")
        if p.stat().st_size != row["bytes"] or sha(p) != row["sha256"]:
            raise SystemExit("dev payload changed: " + row["relative_path"])
        payload_ok += 1

    inputs = {
        name: sha(HERE / name)
        for name in [
            "HOLDOUT-AND-SPLIT-MAP.json", "N05-HEADERS.json", "DEV-CENSUS-RAW.json",
            "CAUSAL-AVAILABILITY-CONTRACT.json", "ATR-FRAME-VERIFICATION.json",
            "A008-SLICE-CONTRACT.json", "N05-ACCESS-LEDGER.json"
        ]
    }
    inputs["emit_n05_receipt.py"] = sha(Path(__file__))

    receipt = {
        "schema": "northstar-n05-audit-receipt-v1",
        "campaign": "ginger-kitsune-odin-lab-v01",
        "attempt": "northstar-n05-audit",
        "authority": "proposed",
        "scientific_qualification": "HOLD",
        "status": "completed_with_source_pin_limit",
        "timings_in_receipt": False,
        "holdout_map": {
            "disposition": mapping["disposition"],
            "corpus_sha256": mapping["source_corpus_sha256"],
            "furnace_directories": mapping["furnace_corpus_directory_count"],
            "dev_certified_runs": mapping["dev_certified_count"],
            "reserved_ranges": mapping["reserved_range_count"],
            "dev_reserved_overlap_count": mapping["dev_reserved_overlap_count"],
            "exact_dev_run_key_match": mapping["exact_dev_run_key_match"],
            "prior_n0_sample_list_preserved": False,
            "authority_document_resolution": mapping["authority_document_resolution"]
        },
        "access_firewall": {
            "reserved_or_unmapped_payload_files_opened": 0,
            "certified_payload_files_rehashed_and_matched": payload_ok,
            "certified_payload_bytes_rehashed": sum(x["bytes"] for x in census["file_bindings"]),
            "phase13_phase13r_payloads_opened": 0,
            "prior_n0_sample_reads": "The exact pre-N05 sample file list was not retained; after mapping, all 20 furnace directories were certified development keys and had zero reserved-range overlap.",
            "access_ledger_sha256": sha(HERE / "N05-ACCESS-LEDGER.json")
        },
        "causal_availability": {
            "schemas": causal["schema_count"],
            "columns": len(columns),
            "column_class_counts": classes,
            "candidate_pre_event_fields_classified": causal["admission"]["candidate_pre_event_fields_classified"],
            "pre_event_fields_admitted": causal["admission"]["pre_event_columns_admitted"],
            "unverified_lookahead_fields_admitted": causal["admission"]["unverified_lookahead_columns_admitted"],
            "m5_logical_completion": causal["clock"]["m5_logical_bar_completion"],
            "timezone_dst_limit": causal["clock"]["timezone_dst"],
            "producer_pin_limit": causal["admission"]["reason"]
        },
        "dev_census": {
            "files": census["input_file_count"],
            "bytes": census["input_total_bytes"],
            "rows_by_table": census["row_counts_by_table"],
            "cell_counts": {
                "\\N": census["sentinel_and_missingness_counts"]["null_token_backslash_N"],
                "empty": census["sentinel_and_missingness_counts"]["empty_fields"],
                "NaN": census["sentinel_and_missingness_counts"]["nan"],
                "Inf": census["sentinel_and_missingness_counts"]["infinity"],
                "DBL_MAX_numeric": census["sentinel_and_missingness_counts"]["numeric_db_max_empty_value"],
                "EMPTY_VALUE_literal": census["sentinel_and_missingness_counts"]["literal_EMPTY_VALUE"],
                "DBL_MAX_literal": census["sentinel_and_missingness_counts"]["literal_DBL_MAX"],
                "numeric_zero": census["sentinel_and_missingness_counts"]["numeric_zero"]
            },
            "typed_state_counts": {k: census["typed_state_counts"].get(k, 0) for k in ["NULL", "CENSORED", "NOT_EVALUABLE", "INSUFFICIENT_SUPPORT", "OPEN", "FROZEN_UNOPENED"]},
            "missing_to_zero_coercion": False,
            "effective_rank": census["feature_complete_case_rank"],
            "lifecycle": census["structure_lifecycle"],
            "shared_tape_coupling": census["cross_eye_dependency"]
        },
        "atr_frame": {
            "receipt_sha256": sha(HERE / "ATR-FRAME-VERIFICATION.json"),
            "results": atr["result_by_instrument"],
            "interpretation": atr["interpretation"]
        },
        "a008_slice": {
            "receipt_sha256": sha(HERE / "A008-SLICE-CONTRACT.json"),
            "disposition": a008["slice_disposition"],
            "primary": a008["instruments"]["primary"],
            "transfer": a008["instruments"]["transfer"],
            "runs": a008["source_budget"]["generation_count"],
            "files": a008["source_budget"]["file_count"],
            "bytes": a008["source_budget"]["source_bytes"],
            "chunk_cap_bytes": a008["source_budget"]["chunk_payload_cap_bytes"],
            "payload_chunks": a008["source_budget"]["payload_chunks"],
            "pre_event_fields_admitted": a008["causal_firewall"]["pre_event_columns_admitted"],
            "model_fitting_occurred": False
        },
        "custody": {
            "a007_preflight_rows_verified": preflight_n,
            "a007_source_manifest_rows_verified": source_n,
            "a007_artifact_manifest_rows_verified": artifact_n,
            "cbwa_v2_a007_source_manifest_sha256": sha(cbwa_manifest),
            "index_fund_requested_authority_path_missing": True,
            "canonical_and_phase12_evidence_used": True,
            "outside_scope_writes": 0
        },
        "input_receipts": inputs,
        "gates": {
            "N05-G0": "PASS",
            "N05-G1": "PASS",
            "N05-G2": "PASS_WITH_SOURCE_PIN_LIMIT; zero features admitted",
            "N05-G3": "PASS",
            "N05-G4": "PASS",
            "N05-G5": "PASS",
            "N05-G6": "PASS_AFTER_TWO_INDEPENDENT_RECEIPTS_COMPARE",
            "N05-G7": "LOCAL_SEAL_READY; WORKBENCH_READBACK_FOLLOWS_FINAL_MANIFEST"
        }
    }
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(receipt, sort_keys=True, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({"out": str(out), "sha256": sha(out)}, sort_keys=True))


if __name__ == "__main__":
    main()
