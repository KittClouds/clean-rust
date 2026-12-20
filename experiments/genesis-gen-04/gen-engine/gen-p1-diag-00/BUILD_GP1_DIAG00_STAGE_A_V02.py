"""GEN-P1-DIAG-00 Stage A deliverables. Read-only over existing artifacts. Stdlib only.
Writes the directive deliverables into gen-p1-diag-00/. Retrieves nothing; no Stage B work."""
import hashlib
import json
from collections import Counter
from pathlib import Path

ENG = Path(__file__).resolve().parents[1]  # gen-engine
G4 = ENG / "gate4-v02"
RES = G4 / "results"
OUT = ENG / "gen-p1-diag-00"
RAW = RES / "GATE4_V02_RUN_R23_RAW.json"
VER = RES / "GP1_DIAG00_STAGE_A_VERIFICATION_R23.json"
QRELS = G4 / "judgments_v02" / "FINAL_QRELS_R23.json"


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def W(name, obj):
    (OUT / name).write_text(json.dumps(obj, indent=1, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")


ver = json.loads(VER.read_text(encoding="utf-8"))
raw = json.loads(RAW.read_text(encoding="utf-8"))
doc_ids = raw["doc_index_to_doc_id"]
grade = {}
for r in json.loads(QRELS.read_text(encoding="utf-8"))["qrels"]:
    grade.setdefault(r["query_id"], {})[r["doc_id"]] = r["grade"]


def v3_pairs(name):
    """Return first boundary per strong pair. Order follows the V02 finding that tier pools are depth-capped."""
    pairs = {}
    for rec in raw["profiles"][name]["per_query"]:
        if "refusal" in rec:
            continue
        q = rec["query_id"]
        touched = set(rec["touched"])
        admitted = {x[0] for x in rec["candidate_tiers"]}
        inv = set(rec["v3_inventory"]) if rec.get("v3_inventory") is not None else None
        sel = set(rec["v3_selected"]) if rec.get("v3_selected") is not None else None
        menu = set(rec["menu"])
        deliv = set(rec["delivered"])
        for d, g in grade[q].items():
            if g < 2:
                continue
            idx = doc_ids.index(d)
            # V02 order: inventory (acquisition/eligibility scope) is checked before the structural-depth pool.
            if idx in deliv:
                st = "B8_delivered_evidence"
            elif idx not in touched:
                st = "B1_posting_invisibility"
            elif inv is not None and idx not in inv:
                st = "B2_or_B3_acquisition_or_eligibility_UNSEPARATED"
            elif idx not in admitted:
                st = "B4_structural_depth_eviction"
            elif sel is not None and idx not in sel:
                st = "B6_evidence_selection_failure"
            elif idx not in menu:
                st = "B5_ranking_or_menu_eviction"
            else:
                st = "B7_physical_payload_delivery_failure"
            pairs[f"{q}|{d}"] = st
    return pairs


v3a = v3_pairs("V3-A")
v3ab = v3_pairs("V3-AB")
v3abc = v3_pairs("V3-ABC-RN")

# 1. Source manifest
sources = [
    ("G0 diagnostic receipt", "G0_ADMISSION_DIAG_RECEIPT_R23.json", RES),
    ("G0 findings", "G0_ADMISSION_FINDINGS_R23.md", RES),
    ("Admission loss table", "G0_ADMISSION_LOSS_TABLE_R23.json", RES),
    ("Admission ledger", "G0_ADMISSION_LEDGER_R23.json", RES),
    ("Gate 4 scores", "GATE4_V02_SCORES_R23.json", RES),
    ("Gate 4 reconciliation", "GATE4_V02_RECONCILIATION_ADDENDUM_R23.md", RES),
    ("Source identity", "G0_SOURCE_IDENTITY_FINDINGS_V01.md", RES),
    ("Flight 01", "ARMORFORGE_GEN_ACQ_V02_REPORT.md", ENG),
    ("Flight 02", "ARMORFORGE_GEN_V3_MATH_REPORT_V01.md", ENG),
    ("Flight 02 raw results", "GEN_V3_MATH_RESULTS_V01.json", ENG / "results"),
    ("Flight 03", "ARMORFORGE_GEN_V3_MATH_01_REPORT_V01.md", ENG),
    ("Flight 04", "ARMORFORGE_GEN_V3_ENTROPY_REPORT_V01.md", ENG),
    ("Gate 4 raw run (supporting)", "GATE4_V02_RUN_R23_RAW.json", RES),
    ("Gate 4 qrels (supporting)", "FINAL_QRELS_R23.json", G4 / "judgments_v02"),
    ("S01 qrels (supporting)", "s01_exhaustive_qrels_frozen.json", ENG.parents[1] / "neon-standalone" / "instrument"),
]
manifest_src = []
for label, name, d in sources:
    p = d / name
    manifest_src.append({"label": label, "filename": name,
                         "path": str(p.relative_to(ENG.parents[2])).replace("\\", "/"),
                         "resolved": p.exists(), "sha256": sha(p) if p.exists() else None})
graph = [
    {"key": "research:run:gate4-v02:scored-evaluation:20261130T171623Z", "resolved_via_graph_get_node": True,
     "graph_id": 811},
    {"key": "research:artifact:gate4-v02:scored-evaluation:20261130T171623Z:06", "resolved_via_graph_get_node": True,
     "graph_id": 817, "evidence_sha256": "33f8247b0ca6cf1c7f168d1f689214d67f0606075ab96922f1795644aff8b5ba",
     "file_sha256_now": sha(RES / "GATE4_V02_RECONCILIATION_ADDENDUM_R23.md")}]
art_ids = ["art_5c6fc380f68d80fd", "art_4962d99f6b11c592", "art_37216c8affa5fda3", "art_bd6d6194af9f1b96",
           "art_2c62105759a56941", "art_772cd98f9075d02b", "art_c71c331d3f511c80", "art_fcbb6a34b50aec96",
           "art_3b48a58703c18d5c"]
manifest = {"schema": "genesis.gp1_diag00.source_manifest/v1", "stage": "A (read-only)",
            "art_identifiers": {"status": "UNRESOLVED",
                                "reason": "library_read_artifact is not available in this session, and graph_get_node does not resolve art_ identifiers. Sources were resolved by filename instead.",
                                "identifiers": art_ids},
            "graph_keys": graph, "sources": manifest_src,
            "canonical_engine_sha256_at_verification": {
                "src/direct_runtime.rs": sha(ENG / "src/direct_runtime.rs"),
                "src/pipeline.rs": sha(ENG / "src/pipeline.rs"),
                "src/engine.rs": sha(ENG / "src/engine.rs"),
                "src/pack_eval.rs": sha(ENG / "src/pack_eval.rs")}}
W("GEN_P1_DIAG_00_V02_SOURCE_MANIFEST_V01.json", manifest)

# 2. Residual ledger
gen = ver["profiles"]["GEN"]["per_pair"]
v02 = ver["profiles"]["GEN-ACQ v02"]["per_pair"]
ledger = {"schema": "genesis.gp1_diag00.residual_ledger/v1",
          "unit": "query-document pair, strong relevance (grade >= 2), R23 population (60 questions; Q43 refused by engine profiles)",
          "R23_pairs": {"GEN": len(gen), "GEN-ACQ v02": len(v02), "V3-A": len(v3a), "V3-AB": len(v3ab)},
          "R23_first_boundary_counts": {
              "GEN": dict(Counter(x["stage"] for x in gen.values())),
              "GEN-ACQ v02": dict(Counter(x["stage"] for x in v02.values())),
              "V3-A": dict(Counter(v3a.values())), "V3-AB": dict(Counter(v3ab.values())), "V3-ABC-RN": dict(Counter(v3abc.values()))},
          "R23_pairs_detail": {"GEN": gen, "GEN-ACQ v02": v02, "V3-A": v3a, "V3-AB": v3ab},
          "S01": {"pair_level": "UNOBSERVABLE",
                  "relevance_definition_in_S01_records": "grade >= 1: 166 pairs; strong grade >= 2: 78 pairs",
                  "aggregate_per_system_of_166": {
                      "touched": {"SQLite FTS5": 146, "Canonical QPS": 95, "GEN": 158, "GEN-ACQ v02": 151,
                                  "V3-0": 151, "V3-A": 151, "V3-AB": 151},
                      "untouched": {"SQLite FTS5": 20, "Canonical QPS": 71, "GEN": 8, "GEN-ACQ v02": 15,
                                    "V3-0": 15, "V3-A": 15, "V3-AB": 15},
                      "pool_relevant_admitted_post_depth_for_V3": {"GEN": 95, "GEN-ACQ v02": 99, "V3-0": 99, "V3-A": 101, "V3-AB": 130},
                      "note": "S01 relevant_admitted is the candidate pool. For V3 arms the pool is depth-capped (K_R 10 or 24). The S01 records have no separate acquisition-admission or structural-inventory counter, so acquisition and depth cannot be separated in S01."},
                  "ineligible_16": "UNOBSERVABLE: the S01 records hold per-query counts, not pair identities or eligibility outcomes. The aggregates cannot identify the 16 pairs or confirm the count."}}
W("GEN_P1_DIAG_00_V02_RESIDUAL_LEDGER_V01.json", ledger)

# 3. Locality diagnostics
dom = ver["profiles"]["GEN-ACQ v02"]["collision_audit_v02_cap_losses"]
locality = {"schema": "genesis.gp1_diag00.locality_diagnostics/v1",
            "C1_max_local_group_coverage": {"status": "BLOCKED_BY_TELEMETRY",
                                            "reason": "The engine's dense index keeps per-occurrence positions internally (DensePos: field, pos, seg). No window or position summary is exported by the frozen ledger, the R23 raw run or the S01 records. Computing windows would need an additive read-only accessor, which is Stage B."},
            "C2_local_concentration": {"status": "BLOCKED_BY_TELEMETRY", "reason": "as C1"},
            "C3_minimum_covering_span": {"status": "BLOCKED_BY_TELEMETRY", "reason": "as C1"},
            "C4_local_anchor_configuration": {"status": "BLOCKED_BY_TELEMETRY", "reason": "as C1"},
            "windows_32_64_128": "not computed; no window size was selected",
            "existing_feature_collision_audit_R23_GEN-ACQ_v02_cap_losses": {
                "lost_strong_pairs_to_slot_cap": dom["lost_cap_pairs"],
                "exact_feature_collisions_with_admitted_tier2": dom["exact_feature_collision_with_admitted_tier2"],
                "dominated_on_all_four_existing_features_by_an_admitted_tier2_competitor": dom["dominated_by_some_admitted_tier2_competitor"],
                "features": ["cov_visible", "cov_uniform", "matched_groups", "min_winner_df"],
                "reading": "On every lost pair, some admitted Tier-2 competitor is at least as good on all four existing features. No collision exists. The existing features rank the competitor first. Whether local structure reverses that ordering is untested (n = 6)."},
            "null_hypothesis_status": "not tested: positional features are not exported in the frozen records"}
W("GEN_P1_DIAG_00_V02_LOCALITY_DIAGNOSTICS_V01.json", locality)

# 4. Oracle headroom
vs = ver["profiles"]["GEN-ACQ v02"]["pool_stats"]
oracle = {"schema": "genesis.gp1_diag00.oracle_headroom/v1", "diagnostic_only": True, "deployable": False,
          "population": "R23, GEN-ACQ v02, strong pairs (101 across 59 answered queries)",
          "visibility_oracle": {"strong_touched": 101, "strong_total": 101, "recoverable_now": 0,
                                "note": "No strong pair is invisible on R23."},
          "eligibility_oracle": {"strong_eligible_for_backfill": vs["strong_eligible_backfill"] + vs["strong_admitted_tier2"],
                                 "lost_to_cap": vs["strong_eligible_backfill"],
                                 "admitted": vs["strong_admitted_tier2"]},
          "fixed_cap_admission_oracle": {"recoverable_within_existing_free_slots": vs["oracle_fixed_cap_recoverable"],
                                         "actual_admitted": vs["strong_admitted_tier2"],
                                         "added_strong_if_selection_knew_relevance": vs["oracle_fixed_cap_recoverable"] - vs["strong_admitted_tier2"],
                                         "cost": "Displaces non-relevant Tier-2 admissions. G0 section 5 gives 82 to 223 non-relevant admissions per extra strong pair across caps 10 to 32."},
          "structural_inventory_oracle": {"status": "UNOBSERVABLE for GEN-ACQ v02; V3 arms have no tier ledger",
                                          "V3-A_B2_B3_unseparated": sum(1 for v in v3a.values() if v.startswith("B2_or_B3")),
                                          "V3-AB_B2_B3_unseparated": sum(1 for v in v3ab.values() if v.startswith("B2_or_B3")), "V3-A_B4_structural_depth": sum(1 for v in v3a.values() if v.startswith("B4")), "V3-AB_B4_structural_depth": sum(1 for v in v3ab.values() if v.startswith("B4"))},
          "physical_delivery_oracle": {"GEN-ACQ v02_strong_S2_S3_losses": 0,
                                       "V3-AB_B7_payload_failures": sum(1 for v in v3ab.values() if v.startswith("B7")),
                                       "V3-A_B7_payload_failures": sum(1 for v in v3a.values() if v.startswith("B7"))},
          "end_to_end_recovery": "UNVERIFIED: oracle admission is not successful delivery; no candidate recovery was executed."}
W("GEN_P1_DIAG_00_V02_ORACLE_HEADROOM_V01.json", oracle)

# 6. Receipt
outs = ["GEN_P1_DIAG_00_V02_SOURCE_MANIFEST_V01.json", "GEN_P1_DIAG_00_V02_RESIDUAL_LEDGER_V01.json",
        "GEN_P1_DIAG_00_V02_LOCALITY_DIAGNOSTICS_V01.json", "GEN_P1_DIAG_00_V02_ORACLE_HEADROOM_V01.json",
        "GEN_P1_DIAG_00_V02_FINDINGS_V01.md", "BUILD_GP1_DIAG00_STAGE_A_V02.py"]
receipt = {"schema": "genesis.gp1_diag00.receipt/v2",
           "status": "STAGE_A_COMPLETE_STAGE_B_NOT_AUTHORIZED", "supersedes": "GEN_P1_DIAG_00_RECEIPT_V01.json (receipt v01 bound four JSON outputs only)",
           "retrieval_executed": False, "canonical_source_modified": False, "gate4_original_opened": False,
           "inputs_sha256": {"raw_run": sha(RAW), "verification": sha(VER), "qrels": sha(QRELS)},
           "outputs_sha256": {n: sha(OUT / n) for n in outs}}
W("GEN_P1_DIAG_00_V02_RECEIPT_V01.json", receipt)
print(json.dumps({"V3-A": dict(Counter(v3a.values())), "V3-AB": dict(Counter(v3ab.values())),
                  "R23_counts": ledger["R23_first_boundary_counts"]}, indent=1))
