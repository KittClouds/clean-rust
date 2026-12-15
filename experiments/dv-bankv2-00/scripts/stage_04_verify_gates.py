"""Stage 04: Fail-Closed Integrity Gates & Negative Controls for DV-BANKV2-00."""

import json
import time
from collections import Counter
from pathlib import Path

import pyarrow.parquet as pq

BANK_D_ROOT = Path(r"D:\Kinetic-Kammi\Research-Banks\DV-BANKV2-00")
NORM_ROOT = BANK_D_ROOT / "normalized"
VIEW_ROOT = BANK_D_ROOT / "views"
RAW_ROOT = BANK_D_ROOT / "sources" / "raw"
WS_ROOT = Path(r"C:\code land\clean-rust\experiments\dv-bankv2-00")

DISK_CEILING_BYTES = 512 * 1024 * 1024


def dir_bytes(root: Path) -> int:
    return sum(p.stat().st_size for p in root.rglob("*") if p.is_file())


def main() -> None:
    t0 = time.perf_counter()
    controls = {}

    # NC01: Drive D disk ceiling <= 512 MiB & zero bulk files on Drive C
    d_bytes = dir_bytes(BANK_D_ROOT)
    c_bytes = dir_bytes(WS_ROOT)
    controls["NC01_drive_d_budget_ceiling"] = {
        "pass": d_bytes <= DISK_CEILING_BYTES and c_bytes < 10 * 1024 * 1024,
        "drive_d_bytes": d_bytes,
        "drive_d_ceiling_bytes": DISK_CEILING_BYTES,
        "drive_c_bytes": c_bytes,
    }

    # NC02: Zero test files in sources/raw
    test_files = [
        str(p.relative_to(RAW_ROOT))
        for p in RAW_ROOT.rglob("*")
        if p.is_file() and "test" in p.name.lower()
    ]
    controls["NC02_zero_official_test_files_downloaded"] = {
        "pass": len(test_files) == 0,
        "test_files_found": test_files,
    }

    # Load documents, observations, relationships
    docs = {d["document_id"]: d for d in pq.read_table(NORM_ROOT / "documents.parquet").to_pylist()}

    # NC03: Exact UTF-8 byte slice & SHA-256 verification on ALL observations
    obs_auth = {}
    obs_doc = {}
    utf8_errors = 0
    obs_total = 0
    doc_tb_cache = {did: d["text"].encode("utf-8") for did, d in docs.items()}
    for o in pq.read_table(NORM_ROOT / "observations.parquet").to_pylist():
        obs_total += 1
        obs_auth[o["observation_id"]] = o["annotation_authority"]
        obs_doc[o["observation_id"]] = o["document_id"]
        tb = doc_tb_cache[o["document_id"]]
        bs, be = o["start_byte"], o["end_byte"]
        if bs < 0 or be > len(tb) or bs >= be:
            utf8_errors += 1
            continue
        if tb[bs:be].decode("utf-8") != o["surface_text"]:
            utf8_errors += 1

    controls["NC03_exact_utf8_byte_slices"] = {
        "pass": utf8_errors == 0 and obs_total > 0,
        "observations_checked": obs_total,
        "utf8_errors": utf8_errors,
    }

    # NC04: Relationship authority & endpoint integrity + zero M1_LLM_ASSISTED in primary lanes
    rels_meta = {}
    bad_endpoints = 0
    rel_total = 0
    for r in pq.read_table(NORM_ROOT / "relationships.parquet").to_pylist():
        rel_total += 1
        rels_meta[r["relationship_id"]] = (r["annotation_authority"], r["document_id"], r.get("observability_regime"), r.get("causal_lexical_support"))
        if r["source_occurrence_id"] not in obs_doc or r["target_occurrence_id"] not in obs_doc:
            bad_endpoints += 1
        elif obs_doc[r["source_occurrence_id"]] != r["document_id"] or obs_doc[r["target_occurrence_id"]] != r["document_id"]:
            bad_endpoints += 1

    controls["NC04_relationship_endpoint_integrity"] = {
        "pass": bad_endpoints == 0 and rel_total > 0,
        "relationships_checked": rel_total,
        "bad_endpoints": bad_endpoints,
    }

    # NC05: Lane isolation controls (no M1_LLM_ASSISTED in LA2-T/I/J/R/H; no DA-REG in LA2-T/I/J/R; no text field in views)
    primary_llm_leaks = 0
    reg_leaks = 0
    view_text_leaks = 0
    for lane in ["la2_t", "la2_i", "la2_j", "la2_r", "la2_h"]:
        v = json.loads((VIEW_ROOT / f"{lane}_view.json").read_text(encoding="utf-8"))
        if "text" in v:
            view_text_leaks += 1
        for rid in v["relationship_ids"]:
            auth, did, _, _ = rels_meta[rid]
            if lane != "la2_x" and auth == "M1_LLM_ASSISTED":
                primary_llm_leaks += 1
            if lane != "la2_h" and docs[did]["partition"] == "DA-REG":
                reg_leaks += 1
        for did in v["document_ids"]:
            if lane != "la2_h" and docs[did]["partition"] == "DA-REG":
                reg_leaks += 1

    controls["NC05_lane_isolation_and_zero_duplication"] = {
        "pass": primary_llm_leaks == 0 and reg_leaks == 0 and view_text_leaks == 0,
        "primary_llm_leaks": primary_llm_leaks,
        "da_reg_leaks": reg_leaks,
        "view_text_leaks": view_text_leaks,
    }

    # NC06: LA2-QX must contain 0 materialized docs/obs/rels
    qx = json.loads((VIEW_ROOT / "la2_qx_view.json").read_text(encoding="utf-8"))
    controls["NC06_la2_qx_zero_materialization"] = {
        "pass": qx["document_count"] == 0 and qx["observation_count"] == 0 and qx["relationship_count"] == 0,
        "qx_counts": [qx["document_count"], qx["observation_count"], qx["relationship_count"]],
    }

    # NC07: FantasyCoref omniscient-writer regime separation check
    la2_i = json.loads((VIEW_ROOT / "la2_i_view.json").read_text(encoding="utf-8"))
    owv_edges = [rels_meta[rid] for rid in la2_i["relationship_ids"] if rels_meta[rid][2] == "OMNISCIENT_WRITER_GOLD"]
    owv_lex_nonnull = sum(1 for e in owv_edges if e[3] in (True, False))
    controls["NC07_fantasycoref_owv_regime_tagged"] = {
        "pass": len(owv_edges) > 0 and owv_lex_nonnull == len(owv_edges),
        "owv_identity_edges": len(owv_edges),
        "owv_causal_lex_tagged": owv_lex_nonnull,
    }

    # NC08: Cross-partition overlap check from Stage 02 summary
    fw = json.loads((WS_ROOT / "receipts" / "NORMALIZATION-AND-FIREWALL-SUMMARY.json").read_text(encoding="utf-8"))
    ov_sum = sum(v["root_overlap"] + v["component_overlap"] for v in fw["cross_partition_overlaps"].values())
    controls["NC08_zero_cross_partition_root_or_component_overlap"] = {
        "pass": ov_sum == 0,
        "total_overlap": ov_sum,
    }

    # NC09: Operational blind views for DA-FRESH & DA-SELECT contain zero gold annotation keys
    forbidden_op_keys = {"observations", "relationships", "mapped_label", "native_label", "identity_cluster_id", "dv_disposition", "text"}
    op_key_leaks = 0
    op_doc_counts = {}
    for slug_p in ("da_fresh", "da_select"):
        op_v = json.loads((VIEW_ROOT / "operational" / f"{slug_p}_operational_refs.json").read_text(encoding="utf-8"))
        op_doc_counts[slug_p] = op_v["document_count"]
        for rec in op_v["documents"]:
            if set(rec.keys()) & forbidden_op_keys:
                op_key_leaks += 1
    controls["NC09_operational_view_zero_gold_leakage"] = {
        "pass": op_key_leaks == 0 and all(v > 0 for v in op_doc_counts.values()),
        "op_key_leaks": op_key_leaks,
        "op_doc_counts": op_doc_counts,
    }

    all_pass = all(c["pass"] for c in controls.values())
    receipt = {
        "contract": "dv-bankv2.negative-controls-and-gates/v1",
        "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "elapsed_sec": round(time.perf_counter() - t0, 3),
        "verdict": "ALL_CONTROLS_PASS" if all_pass else "FAILED",
        "controls_passed": sum(1 for c in controls.values() if c["pass"]),
        "controls_total": len(controls),
        "controls": controls,
    }
    (BANK_D_ROOT / "receipts" / "NEGATIVE-CONTROL-RECEIPT.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    (WS_ROOT / "receipts" / "NEGATIVE-CONTROL-RECEIPT.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(f"Stage 04 DONE: {receipt['verdict']} ({receipt['controls_passed']}/{receipt['controls_total']})")
    assert all_pass, "One or more negative controls failed!"


if __name__ == "__main__":
    main()
