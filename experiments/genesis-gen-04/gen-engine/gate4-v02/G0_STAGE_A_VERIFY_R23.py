"""GEN-P1-DIAG-00 Stage A: independent verification on existing artifacts. Read-only. Stdlib only.

Re-derives first losing stages for strong pairs (grade >= 2) from the frozen G0 ledger and the frozen
R23 raw run, using the stage rules of the G0 analysis, but implemented independently here. Also
computes the collision audit and descriptive oracle ceilings from the same observations, and records
which observations are absent (positions, scores). Writes one JSON; retrieves nothing.
"""
import hashlib
import json
import struct
from collections import Counter, defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
RES = HERE / "results"
LEDGER = RES / "G0_ADMISSION_LEDGER_R23.json"
RAW = RES / "GATE4_V02_RUN_R23_RAW.json"
QRELS = HERE / "judgments_v02" / "FINAL_QRELS_R23.json"
CLS = HERE / "judgments_v02" / "FINAL_CLASSIFICATION_R23.json"
OUT = RES / "GP1_DIAG00_STAGE_A_VERIFICATION_R23.json"
STRONG = 2
TIER_NOT_ADMITTED = None


def f32(x):
    return struct.unpack("f", struct.pack("f", float(x)))[0]


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def main():
    ledger = json.loads(LEDGER.read_text(encoding="utf-8"))
    raw = json.loads(RAW.read_text(encoding="utf-8"))
    doc_ids = raw["doc_index_to_doc_id"]
    grade = defaultdict(dict)
    for r in json.loads(QRELS.read_text(encoding="utf-8"))["qrels"]:
        grade[r["query_id"]][doc_ids.index(r["doc_id"])] = r["grade"]
    cls = {c["query_id"]: c["final_stratum"] for c in json.loads(CLS.read_text(encoding="utf-8"))["questions"]}
    n_docs = len(doc_ids)

    out = {"schema": "genesis.gp1_diag00.stage_a_verification/v1", "inputs": {
        "ledger_sha256": sha(LEDGER), "raw_run_sha256": sha(RAW),
        "qrels_sha256": sha(QRELS), "classification_sha256": sha(CLS)}, "profiles": {}}

    for label in ["GEN", "GEN-ACQ v02"]:
        prof = ledger["profiles"][label]
        cfg = prof["engine_config"]
        is_acq = cfg.get("tier2_theta_df") is not None
        floor = f32(cfg["coverage_floor"])
        theta = (f32(cfg["tier2_theta_df"]) if is_acq else None)
        mvc = f32(cfg["tier2_min_visible_coverage"]) if is_acq and cfg.get("tier2_min_visible_coverage") is not None else None
        k_target = min(150, max(24, cfg["tier2_k_target_min"])) if is_acq else None
        bound = min(cfg["tier2_slot_cap"], k_target) if is_acq else None
        stage_counts = Counter()
        per_pair = {}
        pool_stats = {"strong_eligible_backfill": 0, "strong_admitted_tier2": 0,
                      "oracle_fixed_cap_recoverable": 0, "strong_total": 0}
        collision = {"lost_cap_pairs": 0, "exact_feature_collision_with_admitted_tier2": 0,
                     "dominated_by_some_admitted_tier2_competitor": 0}
        for q in prof["per_query"]:
            qid = q["query_id"]
            if q.get("refusal"):
                continue
            rows = {r[0]: r for r in q["ledger"]}
            touched = set(q["touched"])
            admitted = {x[0]: x[1] for x in q["candidate_tiers"]}
            menu, delivered = set(q["menu"]), set(q["delivered"])
            k1 = sum(1 for r in rows.values() if f32(r[1]) >= floor)
            triggered = is_acq and k1 < bound
            slots = max(0, bound - k1) if is_acq else 0
            # Backfill-eligible: below floor, passes df gate and quality gate.
            eligible = {}
            for ext, r in rows.items():
                if f32(r[1]) >= floor or f32(r[1]) <= 0.0 or not is_acq:
                    continue
                if r[4] is None or r[4] == 4294967295 or (theta is not None and (r[4] / n_docs) > theta):
                    continue
                if mvc is not None and f32(r[3]) < mvc:
                    continue
                eligible[ext] = r
            admitted_t2 = [ext for ext, t in admitted.items() if t == 1]
            strong_all = {d for d, g in grade[qid].items() if g >= STRONG}
            if not strong_all:
                continue
            for d in strong_all:
                pool_stats["strong_total"] += 1
                if d not in rows:
                    st = "S0_posting_visibility"
                elif d in admitted:
                    st = "admitted_tier1" if admitted[d] == 0 else "admitted_tier2"
                    if st == "admitted_tier2":
                        pool_stats["strong_admitted_tier2"] += 1
                    if d not in menu:
                        st = "S2_menu_not_selected"
                    elif d not in delivered:
                        st = "S3_packing_budget"
                    else:
                        st = "delivered"
                else:
                    r = rows[d]
                    if f32(r[1]) >= floor:
                        st = "ERROR_tier1_not_pooled"
                    elif not is_acq:
                        st = "S1_coverage_floor"
                    elif f32(r[1]) <= 0.0:
                        st = "S1z_zero_coverage"
                    elif not triggered:
                        st = "S1a_floor_backfill_not_triggered"
                    elif r[4] is None or r[4] == 4294967295 or (theta is not None and (r[4] / n_docs) > theta):
                        st = "S1b_backfill_df_gate"
                    elif mvc is not None and f32(r[3]) < mvc:
                        st = "S1c_backfill_quality_gate"
                    else:
                        st = "S1d_backfill_slot_cap"
                        pool_stats["strong_eligible_backfill"] += 1
                        collision["lost_cap_pairs"] += 1
                        # Collision audit against admitted Tier-2 competitors in the same query.
                        lost = (f32(r[3]), f32(r[2]), r[5], r[4])
                        comp = [rows[x] for x in admitted_t2 if x in rows]
                        if any(c[4] == r[4] and c[5] == r[5] and f32(c[2]) == f32(r[2]) and f32(c[3]) == f32(r[3]) for c in comp):
                            collision["exact_feature_collision_with_admitted_tier2"] += 1
                        if any(f32(c[3]) >= f32(r[3]) and f32(c[2]) >= f32(r[2]) and c[5] >= r[5] and c[4] <= r[4] for c in comp):
                            collision["dominated_by_some_admitted_tier2_competitor"] += 1
                stage_counts[st] += 1
                per_pair[f"{qid}|{doc_ids[d]}"] = {"stage": st, "stratum": cls.get(qid)}
            # Oracle: strong eligible backfill pairs recoverable with the slots the cap leaves free.
            strong_elig = [d for d in eligible if grade[qid].get(d, 0) >= STRONG]
            pool_stats["oracle_fixed_cap_recoverable"] += min(slots, len(strong_elig))
        out["profiles"][label] = {
            "config": {"coverage_floor": floor, "tier2_theta_df": theta, "tier2_min_visible_coverage": mvc,
                       "tier2_slot_cap": cfg.get("tier2_slot_cap"), "bound": bound, "k_target": k_target},
            "strong_stage_counts": dict(stage_counts),
            "pool_stats": pool_stats,
            "collision_audit_v02_cap_losses": collision,
            "per_pair": per_pair,
        }

    # Q51 boundary in every profile that observes stages, and the R23 raw run for V3 arms.
    def pair_stage(label, qid, doc):
        return out["profiles"][label]["per_pair"].get(f"{qid}|{doc}")

    out["q51_doc009"] = {"GEN": pair_stage("GEN", "Q51", "G4V2-DOC-009"),
                         "GEN-ACQ v02": pair_stage("GEN-ACQ v02", "Q51", "G4V2-DOC-009")}

    raw_stage = {}
    for name in ["V3-A", "V3-AB"]:
        counts = Counter()
        for rec in raw["profiles"][name]["per_query"]:
            qid = rec["query_id"]
            if "refusal" in rec:
                continue
            strong = {d for d, g in grade[qid].items() if g >= STRONG}
            touched = set(rec["touched"])
            admitted = {x[0] for x in rec["candidate_tiers"]}
            inv = set(rec["v3_inventory"]) if rec.get("v3_inventory") is not None else None
            sel = set(rec["v3_selected"]) if rec.get("v3_selected") is not None else None
            menu, delivered = set(rec["menu"]), set(rec["delivered"])
            for d in strong - set(rec["delivered"]):
                if d not in touched:
                    counts["B1_posting_invisibility"] += 1
                elif d not in admitted:
                    counts["B2_or_B3_not_admitted_eligibility_or_capacity_not_separable"] += 1
                elif inv is not None and d not in inv:
                    counts["B4_structural_depth_eviction"] += 1
                elif sel is not None and d not in sel:
                    counts["B6_evidence_selection_failure"] += 1
                elif d not in menu:
                    counts["B5_ranking_or_menu_eviction"] += 1
                else:
                    counts["B7_physical_payload_delivery_failure"] += 1
        raw_stage[name] = dict(counts)
    out["v3_residual_boundaries_R23"] = raw_stage

    # Observation inventory: which deterministic observations exist in the frozen records.
    out["observation_inventory"] = {
        "ledger_row_fields": ["ext_id", "cov_admit", "cov_uniform", "cov_visible", "min_winner_df", "matched_groups", "tier", "pool_key"],
        "positions_or_offsets_recorded": False,
        "per_field_matches_recorded": False,
        "structural_scores_recorded": False,
        "v3_inventory_and_selection_recorded": True,
        "note": "No positional observation exists in the frozen G0 ledger or the R23 raw run. Locality features C1-C4 are BLOCKED_BY_TELEMETRY on R23 and on S01 (per-query aggregates only).",
    }
    OUT.write_text(json.dumps(out, indent=1, ensure_ascii=False), encoding="utf-8", newline="\n")
    summary = {label: {"strong_stage_counts": out["profiles"][label]["strong_stage_counts"],
                       "pool_stats": out["profiles"][label]["pool_stats"],
                       "collision": out["profiles"][label]["collision_audit_v02_cap_losses"]} for label in out["profiles"]}
    print(json.dumps({"summary": summary, "q51": out["q51_doc009"], "v3": raw_stage}, indent=1, default=str))


if __name__ == "__main__":
    main()
