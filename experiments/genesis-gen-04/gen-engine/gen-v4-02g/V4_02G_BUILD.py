"""V4-02G Step 0 deliverables (read-only). Builds the JSON deliverables from recorded inputs.

Reads: V4_02G_GEOMETRY_RAW_V01.json (from V4_02G_GEOMETRY_ANALYSIS.py), V4_02G_LABEL_VERIFICATION_V01.json,
G0 admission ledger, GEN-P1-DIAG-00B observation ledger, residual ledger, qrels, source files (hashes).
Writes: V4_02G_SOURCE_EQUATION_MANIFEST_V01.json, V4_02G_HISTORICAL_OPERATOR_MATRIX_V01.json,
        V4_02G_RESIDUAL_GEOMETRY_LEDGER_V01.json, V4_02G_STEP0_RECEIPT_V01.json.
No retrieval, no engine run.
"""
import hashlib
import json
import struct
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
GEN = HERE.parent
ROOT = HERE.parents[3]
RAW = HERE / "V4_02G_GEOMETRY_RAW_V01.json"
LABELS = HERE / "V4_02G_LABEL_VERIFICATION_V01.json"
G0 = GEN / "gate4-v02" / "results" / "G0_ADMISSION_LEDGER_R23.json"
OBS = GEN / "gen-p1-diag-00b" / "GEN_P1_DIAG_00B_OBSERVATION_LEDGER_V01.json"
RESID = GEN / "gen-p1-diag-00" / "GEN_P1_DIAG_00_V02_RESIDUAL_LEDGER_V01.json"
R23_Q = GEN / "gate4-v02" / "judgments_v02" / "FINAL_QRELS_R23.json"
HIST = GEN / "gate4-v02" / "results" / "GATE4_V02_RUN_R23_RAW.json"


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def f32(x):
    return struct.unpack("f", struct.pack("f", x))[0]


FLOOR32 = f32(0.2)
raw = json.loads(RAW.read_text(encoding="utf-8"))
labels = json.loads(LABELS.read_text(encoding="utf-8"))
g0 = json.loads(G0.read_text(encoding="utf-8"))
obs = json.loads(OBS.read_text(encoding="utf-8"))["rows"]
resid = json.loads(RESID.read_text(encoding="utf-8"))
qrel = {(j["query_id"], j["doc_id"]): j["grade"] for j in json.loads(R23_Q.read_text(encoding="utf-8"))["qrels"]}
hist = json.loads(HIST.read_text(encoding="utf-8"))["profiles"]


def band(g):
    return "strong" if g is not None and g >= 2 else ("contextual" if g == 1 else ("grade0" if g == 0 else "unjudged"))


# ---------------------------------------------------------------- gate populations (ACQ touched rows, R23)
gate_cls = Counter()
for r in obs:
    if r["population"] != "R23" or r["arm"] != "GEN-ACQ-v02":
        continue
    C, df = r["cov_admit"], r["min_winner_df"]
    if C is None or C <= 0 or df is None:
        continue
    dfr = df / 200.0
    if C >= FLOOR32:
        g = "tier1_floor_pass"
    elif dfr > 0.25:
        g = "df_gate_fail"
    elif r["cov_visible"] < 0.08:
        g = "quality_gate_fail"
    else:
        g = "tier2_eligible"
    gate_cls[(g, band(qrel.get((r["query_id"], f"G4V2-DOC-{r['ext_id'] + 1:03d}"), 0)))] += 1
gate_table = {}
for g in ["tier1_floor_pass", "tier2_eligible", "df_gate_fail", "quality_gate_fail"]:
    counts = {b: gate_cls.get((g, b), 0) for b in ["strong", "contextual", "grade0"]}
    total = sum(counts.values())
    gate_table[g] = {**counts, "total": total, "strong_rate": round(counts["strong"] / total, 5) if total else None}

# ---------------------------------------------------------------- strong-delivery swap: frozen vs ACQ (R23)
fr = {p["query_id"]: p for p in g0["profiles"]["GEN"]["per_query"]}
ac = {p["query_id"]: p for p in g0["profiles"]["GEN-ACQ v02"]["per_query"]}


def strong_deliv(per):
    s = set()
    for qid, p in per.items():
        for e in p.get("delivered") or []:
            if qrel.get((qid, f"G4V2-DOC-{e + 1:03d}"), 0) >= 2:
                s.add((qid, f"G4V2-DOC-{e + 1:03d}"))
    return s


sf, sa = strong_deliv(fr), strong_deliv(ac)
swap = {"frozen_strong_delivered": len(sf), "acq_strong_delivered": len(sa),
        "lost_by_acq": sorted(f"{a}/{b}" for a, b in sf - sa), "gained_by_acq": sorted(f"{a}/{b}" for a, b in sa - sf)}

# ---------------------------------------------------------------- denominator-only upper bound (frozen floor-missed rows)
a2 = raw["oov_reconstruction"]
dn = {"floor_missed_rows": Counter(), "crossing_upper_bound": Counter()}
for qid, p in fr.items():
    if not p.get("ledger") or qid not in a2:
        continue
    gc, oov = a2[qid]["raw_tokens"], len(a2[qid]["oov_tokens"])
    if gc - oov <= 0:
        continue
    for r in p["ledger"]:
        C = r[1]
        if not (0 < C < 0.2):
            continue
        b = band(qrel.get((qid, f"G4V2-DOC-{r[0] + 1:03d}"), 0))
        dn["floor_missed_rows"][b] += 1
        if C * gc / (gc - oov) >= 0.2:
            dn["crossing_upper_bound"][b] += 1
denominator_only = {"floor_missed_rows": dict(dn["floor_missed_rows"]), "crossing_upper_bound_reconstructed_OOV": dict(dn["crossing_upper_bound"]),
                    "oov_reconstruction_agreement_with_acq_counter": "32 of 59 queries (exact-token OOV overstates engine OOV)"}

# ---------------------------------------------------------------- named case chains
named = []
for c in raw["named_residual_cases"]:
    ev = c["eligibility"]
    f_, a_ = ev.get("frozen"), ev.get("acq")
    v3a, v3ab = c.get("V3-A"), c.get("V3-AB")

    def v3s(x):
        if isinstance(x, str) or x is None:
            return x
        return {k: x[k] for k in ("in_inventory", "tier", "menu", "delivered")}

    named.append({
        "query_id": c["query_id"], "doc_id": c["doc_id"], "grade_R23": c["grade_R23"],
        "stage_1_posting_visibility": {"frozen": "touched" if f_ else "not_touched", "acq_v02": "touched" if a_ else "not_touched",
                                        "V3_A_V3_AB": "touched" if v3a and not isinstance(v3a, str) else v3a},
        "stage_2_eligibility": {"frozen_floor_C_f32": (f_["C_uniform_over_all_groups"] if f_ else None),
                                 "frozen_tier1": (f_["C_uniform_over_all_groups"] >= FLOOR32 if f_ else None),
                                 "acq_gate": (a_["gate"] if a_ else None), "acq_C_visible": (a_["C_visible"] if a_ else None),
                                 "acq_min_df_ratio": (a_["min_df_ratio"] if a_ else None),
                                 "V3_A_in_inventory": (v3s(v3a) or {}).get("in_inventory") if v3a and not isinstance(v3a, str) else None,
                                 "V3_AB_in_inventory": (v3s(v3ab) or {}).get("in_inventory") if v3ab and not isinstance(v3ab, str) else None},
        "stage_3_K_A_acquisition_capacity": "not_binding (max eligible per query 104 < 150)",
        "stage_4_pre_structural_order": {"V3_A_tier": (v3s(v3a) or {}).get("tier") if v3a and not isinstance(v3a, str) else None},
        "stage_5_K_R_depth": {"V3_A_structurally_scored": (v3s(v3a) or {}).get("tier") is not None if v3a and not isinstance(v3a, str) else None,
                              "V3_AB_structurally_scored": (v3s(v3ab) or {}).get("tier") is not None if v3ab and not isinstance(v3ab, str) else None},
        "stage_6_menu": {"frozen": c["frozen_menu_delivered"]["menu"], "acq_v02": c["acq_menu_delivered"]["menu"],
                         "V3_A": (v3s(v3a) or {}).get("menu") if v3a and not isinstance(v3a, str) else None,
                         "V3_AB": (v3s(v3ab) or {}).get("menu") if v3ab and not isinstance(v3ab, str) else None},
        "stage_7_delivery": {"frozen": c["frozen_menu_delivered"]["delivered"], "acq_v02": c["acq_menu_delivered"]["delivered"],
                             "V3_A": (v3s(v3a) or {}).get("delivered") if v3a and not isinstance(v3a, str) else None,
                             "V3_AB": (v3s(v3ab) or {}).get("delivered") if v3ab and not isinstance(v3ab, str) else None},
    })

# ---------------------------------------------------------------- output: residual geometry ledger
ledger = {
    "schema": "genesis.v4_02g.residual_geometry_ledger/v1",
    "labels": raw["labels"],
    "constants": raw["constants"],
    "K_A_vs_K_R": {"K_A_binding_R23": raw["k_a_binding_check"],
                   "K_A_binding_S01_historical": "not binding (1,161 eligible, all admitted; V3 math report)",
                   "K_R_binding": {"V3_A_strong_depth_losses": ["Q10/G4V2-DOC-057", "Q44/G4V2-DOC-139", "Q51/G4V2-DOC-009", "Q56/G4V2-DOC-199"],
                                   "V3_AB_strong_depth_losses": ["Q51/G4V2-DOC-009", "Q56/G4V2-DOC-199"],
                                   "V3_AB_payload_loss": ["Q44/G4V2-DOC-139 (tier 0, menu, not delivered)"]}},
    "ELIGIBLE_NOT_ADMITTED_label_verification": labels,
    "strong_residual_accounting": {
        "frozen_R23_undelivered_strong_9": {"coverage_floor_S1": 7, "menu_S2": 2,
                                             "members": ["Q05/027", "Q10/168", "Q30/027", "Q30/028", "Q45/102", "Q45/196", "Q56/200", "Q10/057 (S2)", "Q22/060 (S2)"]},
        "acq_v02_undelivered_strong_9": {"tier2_slot_cap_6": ["Q05/027", "Q10/057", "Q30/027", "Q51/009", "Q55/037", "Q56/199"],
                                          "df_gate_2": ["Q22/060", "Q56/200"], "quality_gate_1": ["Q45/196"]},
        "V3_A_depth_strong_4": ["Q10/057", "Q44/139", "Q51/009", "Q56/199"]},
    "frozen_vs_acq_strong_swap_R23": swap,
    "eligibility_gate_populations_acq_touched_R23": gate_table,
    "denominator_only_counterfactual_frozen_floor_missed": denominator_only,
    "frozen_floor_missed_named_cases_and_chains": named,
    "named_case_coverage_by_arm": raw["named_residual_cases"],
    "denominator_counterfactual_named": raw["denominator_counterfactual"],
    "q30_028_boundary": raw["q30_028_boundary"],
    "offline_ordering_capture": raw["offline_ordering_capture"],
    "offline_relevance_oracle_ceiling": raw["offline_relevance_oracle_ceiling"],
    "eligible_inventory_relevance_R23": raw["eligible_inventory_relevance_R23"],
    "v3a_depth_competitors": raw["v3a_depth_loss_competitors"],
    "telemetry_blocked": {
        "frozen_per_pair_eligibility_and_admission": "not exported (frozen rows exist only for touched candidates in G0)",
        "per_group_weights_r_norm_r_vis": "not exported (BLOCKED_BY_TELEMETRY)",
        "frozen_exact_OOV_counts_per_query": "not exported; reconstructed with exact-token rule (32/59 agreement with engine ACQ counter)",
        "positional_coherence_components_prox_ord_phr_seg_and_f_cov": "not exported; G-P cannot test coherence components",
        "V3_structural_final_scores": "not exported in ledgers",
        "V3_acquisition_counters": "not exported for V3 arms (00B rows cover per-candidate features only)",
    },
}
(HERE / "V4_02G_RESIDUAL_GEOMETRY_LEDGER_V01.json").write_text(json.dumps(ledger, indent=1, default=str), encoding="utf-8", newline="\n")

# ---------------------------------------------------------------- source equation manifest
SRC = {
    "src/direct_runtime.rs": ROOT / "experiments" / "genesis-gen-04" / "gen-engine" / "src" / "direct_runtime.rs",
    "src/acq_v01.rs": ROOT / "experiments" / "genesis-gen-04" / "gen-engine" / "src" / "acq_v01.rs",
    "src/v3_math.rs": ROOT / "experiments" / "genesis-gen-04" / "gen-engine" / "src" / "v3_math.rs",
    "src/pipeline.rs": ROOT / "experiments" / "genesis-gen-04" / "gen-engine" / "src" / "pipeline.rs",
    "src/engine.rs": ROOT / "experiments" / "genesis-gen-04" / "gen-engine" / "src" / "engine.rs",
    "src/pack_eval.rs": ROOT / "experiments" / "genesis-gen-04" / "gen-engine" / "src" / "pack_eval.rs",
}
lock_v02 = json.loads((GEN / "results" / "GEN_ACQ_V02_ARM_LOCK_V01.json").read_text(encoding="utf-8"))["source_sha256_at_lock"]
lock_v3 = json.loads((GEN / "results" / "GEN_V3_MATH_01_LOCK_V01.json").read_text(encoding="utf-8"))["source_sha256_at_lock"]
src_status = {}
for k, p in SRC.items():
    cur = sha(p)
    src_status[k] = {"current_sha256": cur, "gen_acq_v02_lock_sha256": lock_v02.get(k), "v3_math_01_lock_sha256": lock_v3.get(k),
                     "matches_acq_v02_lock": cur == lock_v02.get(k), "matches_v3_lock": cur == lock_v3.get(k)}

EQUATIONS = [
    {"id": "E01", "name": "Query groups, frozen", "where": "direct_runtime.rs search_into_impl raw-token loop (~1600-1645)",
     "equation": "one group per raw token t (tokenize_qps_exact); items: lit(t), alias(id:parts at position), morph(stem)", "version": "frozen Gen"},
    {"id": "E02", "name": "Query groups, GEN-ACQ v02", "where": "direct_runtime.rs build_acq_groups (1139-1281); acq_v01.rs COMPOUND_V02 (160-165)",
     "equation": "compound span (2-6 segments) -> one group; fragment_credit=false (fragments not items); items: cs key 1.00, cx key 0.95, alias 0.85", "version": "GEN-ACQ v02"},
    {"id": "E03", "name": "Rarity (IDF)", "where": "acq_v01.rs idf (573); direct_runtime.rs g_rarities (1622)",
     "equation": "idf(N,df) = ln(1 + (N - df + 0.5)/(df + 0.5)), N = 200", "version": "all"},
    {"id": "E04", "name": "Winner per (doc, group)", "where": "direct_runtime.rs posting traversal (1719-1808)",
     "equation": "winner_g(d) = argmax over matched items of impact x quality; updated when cand_sc > prev_sc", "version": "all"},
    {"id": "E05", "name": "Lexical score", "where": "direct_runtime.rs lexical[di] += cand_sc - prev_sc (1804)",
     "equation": "L(d) = sum_g impact(winner_g(d)) x quality(winner_g(d)); exported as total_credit", "version": "all"},
    {"id": "E06", "name": "Frozen group weight (denominator and weighting)", "where": "direct_runtime.rs g_rnorm (1660-1664)",
     "equation": "r_g = 1/gc if idf_blend = 0 (default), gc = number of groups including OOV; idf_blend>0: (1-b)/gc + b*rarity_g/sum(rarity)", "version": "frozen Gen (idf_blend=0)"},
    {"id": "E07", "name": "GEN-ACQ visible weight (VisibleOnly)", "where": "direct_runtime.rs acq_group_weights (1282-1358)",
     "equation": "raw_g = max_k q_k * idf(df_k) over visible groups; OOV raw = 0 (VisibleOnly); r_g = raw_g / sum_h raw_h", "version": "GEN-ACQ v02"},
    {"id": "E08", "name": "OOV demand (diagnostic, not in coverage)", "where": "direct_runtime.rs acq_group_weights (unmet, 1297-1307)",
     "equation": "U_OOV = oov_mass / (vis_sum + oov_mass), oov_mass = n_oov * ln(1 + 2N)", "version": "GEN-ACQ v02 counters"},
    {"id": "E09", "name": "Coverage numerator and accumulation", "where": "direct_runtime.rs (1756-1758, 1784-1785, 1802)",
     "equation": "C_raw(d) = sum_g winnerQuality_g(d) x r_g  (cov_weight); also cov_uniform (r_uni) and cov_visible (r_vis)", "version": "all"},
    {"id": "E10", "name": "Coverage clip", "where": "direct_runtime.rs (1824, 2606)", "equation": "C(d) = min(1, C_raw(d))", "version": "all"},
    {"id": "E11", "name": "Tier-1 eligibility", "where": "direct_runtime.rs (1825); v3_build_pool (2600-2606)",
     "equation": "C(d) >= f32(0.2) = 0.20000000298 (strict f32 comparison)", "version": "all"},
    {"id": "E12", "name": "Pool key, quadratic", "where": "direct_runtime.rs (1826-1830); v3_build_pool cf (2593-2599)",
     "equation": "key = L(d) x C(d)^2 (exponent 2.0, specialised to cov*cov)", "version": "all"},
    {"id": "E13", "name": "Continuous smoothing factor", "where": "v3_math.rs continuous_factor (276-279); direct_runtime.rs v3_build_pool (2620-2640)",
     "equation": "s(C) = gamma + (1 - gamma) C^2, gamma = 0.25 (v3_math GAMMA, line 22); key = L x s(C)", "version": "V3-A, V3-AB"},
    {"id": "E14", "name": "Tier-2 eligibility", "where": "direct_runtime.rs tier2_backfill (1360-1412)",
     "equation": "0 < C < floor; min_winner_df/N <= theta_df = 0.25; cov_visible >= 0.08 (TIER2_V02)", "version": "GEN-ACQ v02"},
    {"id": "E15", "name": "Tier-2 slot budget", "where": "direct_runtime.rs (1866-1876)",
     "equation": "bound = min(slot_cap = 10, min(limit, max(menu_depth, k_target_min = 24))); slots = bound - tier1_count", "version": "GEN-ACQ v02"},
    {"id": "E16", "name": "Acquisition capacity K_A", "where": "direct_runtime.rs (1880-1882); v3_build_pool (2669)",
     "equation": "limit = explicit_pool_limit = 150 (ExactLimit); truncation after eligibility", "version": "all"},
    {"id": "E17", "name": "V3 tiered pre-structural order", "where": "direct_runtime.rs v3_build_pool (2640-2655); scoring sort (2198-2210)",
     "equation": "order by (tier asc, key desc, doc asc)", "version": "V3-0, V3-B"},
    {"id": "E18", "name": "V3 continuous pre-structural order", "where": "direct_runtime.rs v3_build_pool (2640-2655); sort branch (2195-2200)",
     "equation": "order by (key desc, doc asc); tier kept as provenance only", "version": "V3-A, V3-AB"},
    {"id": "E19", "name": "Structural depth K_R", "where": "direct_runtime.rs (2674) pool_cands.truncate(structural_depth)",
     "equation": "keep first K_R of ordered inventory (K_R = 10 for V3-A, 24 for V3-AB)", "version": "V3"},
    {"id": "E20", "name": "Positional coherence fraction", "where": "direct_runtime.rs (1972)",
     "equation": "f_cov = |groups with positions| / matched_total (count-based, unweighted)", "version": "all"},
    {"id": "E21", "name": "Positional coherence multiplier", "where": "direct_runtime.rs (2118-2124); engine.rs defaults (77-80)",
     "equation": "coh = f_cov x (0.35 prox + 0.15 ord + 0.30 phr + 0.20 seg); best over fields", "version": "all"},
    {"id": "E22", "name": "Final structural score", "where": "direct_runtime.rs (2128)",
     "equation": "S(d) = key(d) x (1 + best_coh(d)); then optional metadata multipliers (M06, not in R23)", "version": "all"},
    {"id": "E23", "name": "Final ranking", "where": "direct_runtime.rs (2194-2216)",
     "equation": "ACQ tiered: (tier, S desc); V3 continuous: S desc; frozen: S desc", "version": "all"},
    {"id": "E24", "name": "Menu selection", "where": "direct_runtime.rs select_menu_from_scored (2237)",
     "equation": "top menu_depth of the final ranking", "version": "all"},
    {"id": "E25", "name": "Packing and delivery", "where": "direct_runtime.rs pack_direct_into (2391-2550)",
     "equation": "text-first density admission under items, bytes and tokens (24, 32,768, 1,500)", "version": "all"},
    {"id": "E26", "name": "Floor and exponent constants", "where": "engine.rs (74-76)",
     "equation": "coverage_floor = 0.2 (stored f32), coverage_exponent = 2.0, idf_blend = 0.0", "version": "all"},
]

manifest = {
    "schema": "genesis.v4_02g.source_equation_manifest/v1",
    "scope": "read-only binding of coverage, eligibility, ordering, depth and ranking equations to source",
    "source_files": src_status,
    "equations": EQUATIONS,
    "where_quadratic_factor_applied": ["direct_runtime.rs (1826-1830) frozen and ACQ tier-1 pool key",
                                       "direct_runtime.rs tier2_backfill cf (1396-1401)",
                                       "direct_runtime.rs v3_build_pool cf closure (2593-2599) for Tiered admission"],
    "where_continuous_smoothing_applied": ["v3_math.rs continuous_factor (276-279)",
                                           "direct_runtime.rs v3_build_pool Continuous admission (2620-2640) only"],
    "source_version_note": "Current direct_runtime.rs hash differs from the GEN-ACQ v02 and V3-math arm locks; behaviour verified against registered outputs (R23 GEN 60/60, GEN-ACQ v02 60/60; golden 7120/0). Source edits after the locks are not behavioural for the verified paths.",
    "historical_mathematical_description_vs_implementation": [
        "Historical description: C_vis = sum w_g m_g / sum_{g in V_q} w_g with V_q the visible groups. Implementation: frozen Gen uses uniform 1/gc over ALL groups (no visibility); GEN-ACQ v02 uses visible-only rarity weights.",
        "Historical description: S_pre = L C^2. Implementation: tiered arms use L C^2 as a within-tier key after tier-first ordering; continuous arms use L (gamma + (1-gamma) C^2).",
        "Coherence uses an unweighted count fraction f_cov, a second coverage representation distinct from weighted C.",
    ],
    "unavailable_observations": ledger["telemetry_blocked"],
}
(HERE / "V4_02G_SOURCE_EQUATION_MANIFEST_V01.json").write_text(json.dumps(manifest, indent=1), encoding="utf-8", newline="\n")

# ---------------------------------------------------------------- historical operator matrix
MATRIX = [
    {"id": "H01", "intervention": "OOV denominator policies MaxOov / CappedOov / VisibleOnly (M07.1a)", "source": "ARMORFORGE_GEN_ACQ_V01_REPORT.md section 4; ARMORFORGE_GEN_ACQ_V02_REPORT.md section 2",
     "population": "S01 (exposed)", "outcome": "R@10 0.521 / 0.535 / 0.607; VisibleOnly adopted in GEN-ACQ v02", "status": "adopted (VisibleOnly); others rejected",
     "interactions": "Coupled with rarity weights (E07): denominator and weighting are not separated in any tested arm. Denominator-only (uniform) not tested."},
    {"id": "H02", "intervention": "Existential rarity eligibility df/N <= 0.25 (amendment 2)", "source": "ARMORFORGE_GEN_ACQ_V01_REPORT.md section 2",
     "population": "S01; R23 residual", "outcome": "Gate precision: 2 strong of 4,234 df-fail touched rows (R23 ACQ)", "status": "adopted in v02 and V3 eligibility",
     "interactions": "Removes 2 strong (Q22/060, Q56/200); suppresses stopword-only evidence by design. Threshold 0.25 is frozen; no sweep permitted."},
    {"id": "H03", "intervention": "Tier-2 bounded backfill with slot cap 10 and visible quality floor 0.08", "source": "ARMORFORGE_GEN_ACQ_V02_REPORT.md section 2 (arms B and V02)",
     "population": "S01; R23 residual", "outcome": "B bounded backfill 0.691 R@10 / 0.739 nDCG; GEN-ACQ v02 0.705 / 0.808. Slot cap binds 6 strong R23 (ACQ)",
     "status": "adopted in v02; slot cap is the largest ACQ-only admission loss", "interactions": "Slot cap removed in V3 continuous arms (V3-A recovers 3 of the 6)."},
    {"id": "H04", "intervention": "Explicit tier-lexicographic order (tier, score)", "source": "ARMORFORGE_GEN_ACQ_V01_REPORT.md section 2 item 3; V3-0 in ARMORFORGE_GEN_V3_MATH_REPORT_V01.md",
     "population": "S01; R23", "outcome": "V3-0 equals GEN-ACQ v02 native (0.705 / 0.808); R23 depth-strong exclusion 7 (V3-0) vs 4 (V3-A)", "status": "tested; superseded by H05 in V3-A/AB",
     "interactions": "Couples eligibility to ordering: every Tier-2 candidate sits behind all Tier-1 candidates before score."},
    {"id": "H05", "intervention": "Continuous smoothing L x (gamma + (1-gamma) C^2), gamma = 0.25", "source": "ARMORFORGE_GEN_V3_MATH_REPORT_V01.md section 3 (V3-A, V3-AB)",
     "population": "S01 (exposed)", "outcome": "V3-A 0.715 / 0.815 (best R@10 and nDCG in table); V3-AB 0.713 / 0.810", "status": "tested; V3-A is the current V3 best on S01",
     "interactions": "Decouples eligibility from ordering; gamma frozen; the factor bounds the coverage effect to a 4x range while lexical mass varies about 10x."},
    {"id": "H06", "intervention": "Structural depth K_R 10 and 24 (V3-A/B, V3-AB)", "source": "ARMORFORGE_GEN_V3_MATH_REPORT_V01.md section 3",
     "population": "S01", "outcome": "V3-B R@10 0.710 precision 0.246 vs V3-AB 0.713; delivered relevant 129-130 but precision 0.147 at 880 items", "status": "tested; K_R 24 not adopted on precision grounds",
     "interactions": "K_R 24 recovers Q10/057 (V3-AB) but Q51/009 and Q56/199 stay excluded at every tested ordering."},
    {"id": "H07", "intervention": "Acquisition capacity K_A = 150", "source": "ARMORFORGE_GEN_V3_MATH_REPORT_V01.md line 83",
     "population": "S01 (1,161 eligible, all admitted); R23 (max 104 eligible per query)", "outcome": "K_A never binds", "status": "fixed; not a residual source",
     "interactions": "Capacity is not the constraint; depth (K_R) and the ACQ slot budget are."},
    {"id": "H08", "intervention": "Ratio cut / first-below-floor (V3-AB-Ratio)", "source": "ARMORFORGE_GEN_V3_MATH_REPORT_V01.md section 4",
     "population": "S01 (exposed)", "outcome": "29 items; precision 0.724 but evidence recall 0.205", "status": "rejected (recall collapse)",
     "interactions": "Trades recall for precision; not a fixed-budget mechanism."},
    {"id": "H09", "intervention": "Threshold ABC (V3-ABC at threshold 40) and adaptive utility R/N/RN", "source": "ARMORFORGE_GEN_V3_MATH_REPORT_V01.md section 4; ARMORFORGE_GEN_V3_MATH_01_REPORT_V01.md part B",
     "population": "S01; G-E 144; V02 1,200", "outcome": "V3-ABC precision 0.854 recall 0.393; V3-ABC-RN 98 relevant, G-E complete 135 (0 regressions)", "status": "reported; RN is the only utility arm with complete sets preserved",
     "interactions": "Delivery-stage mechanism; outside the admission geometry scope."},
    {"id": "H10", "intervention": "Entropy (PCI) channels E1, E2 and additive coverage E3a, E3b, E4", "source": "ARMORFORGE_GEN_V3_ENTROPY_REPORT_V01.md",
     "population": "S01", "outcome": "E3b R@10 0.721 vs E0 0.713, but identical to scale-matched E4; historical entropy does not beat its control", "status": "rejected (no benefit beyond scale-matched control)",
     "interactions": "Additive term too small to reorder structural scores."},
    {"id": "H11", "intervention": "Coverage floor removed (C1 floor = 0)", "source": "ARMORFORGE_GEN_ACQ_V01_REPORT.md section 4",
     "population": "S01", "outcome": "R@10 0.683 precision 0.247, unrelated 276 (vs GEN 0.594, 0.326, 161)", "status": "rejected",
     "interactions": "The floor is the strongest discriminator in the admission geometry: Tier-1 strong rate 18.6% (90 of 483) vs Tier-2 eligible 0.3% (8 of 2,785) on R23 ACQ touched rows."},
    {"id": "H12", "intervention": "Floor 0 and exponent p = 0 (C2)", "source": "ARMORFORGE_GEN_ACQ_V01_REPORT.md section 4",
     "population": "S01", "outcome": "R@10 0.697, precision 0.245, unrelated 273", "status": "rejected",
     "interactions": "Same as H11."},
    {"id": "H13", "intervention": "Whole-identifier transport alone (W)", "source": "ARMORFORGE_GEN_ACQ_V02_REPORT.md section 2",
     "population": "S01", "outcome": "R@10 0.559, <10 slots 28 (regression)", "status": "rejected alone; retained inside v02 with H01 and H03",
     "interactions": "Source of the Q29 posting regression (V4-07R)."},
    {"id": "H14", "intervention": "Compound fragment credit (M04.1b, v01)", "source": "ARMORFORGE_GEN_ACQ_V01_REPORT.md section 2 item 5",
     "population": "S01", "outcome": "v01 failed gates (ARMORFORGE_GEN_ACQ_V02_REPORT.md table: 0.721 / 0.784 with precision 0.253)", "status": "rejected in v02 (fragment credit off)",
     "interactions": "Fragment credit gave identity-like credit to partial matches."},
    {"id": "H15", "intervention": "Fragment observation without credit (T2a, this session)", "source": "gen-v4-07r/V4_07R_T2A_FINDINGS_V01.md",
     "population": "R23, S01, controls", "outcome": "accessibility recovered; no delivery change; retrieval not improved", "status": "measured (observation only)",
     "interactions": "Does not touch H01-H05."},
    {"id": "H16", "intervention": "Locality (L1) ordering of Tier-2 backfill (G-P shadow)", "source": "gen-p1-diag-00b/GEN_P1_DIAG_00B_FINDINGS_V01.md",
     "population": "S01 and R23", "outcome": "Net strong change 0 (S01), -8 (R23 at >=1); mixed sign", "status": "rejected (LOCALITY_SIGNAL_MIXED)",
     "interactions": "Separate from the V4-02G ordering keys tested here."},
    {"id": "H17", "intervention": "Raise Tier-2 slot cap (G0 capacity curve)", "source": "gen-p1-diag-00/GEN_P1_DIAG_00_V02_FINDINGS_V01.md section 2",
     "population": "R23", "outcome": "82-223 non-relevant admissions per extra strong witness", "status": "rejected (inefficient)",
     "interactions": "The slot-cap loss (6 strong) is real but a budget trade, not a geometry defect."},
    {"id": "H18", "intervention": "IDF blend (M02.1) idf_blend > 0", "source": "direct_runtime.rs (1660-1664); engine.rs default 0.0",
     "population": "not located in reviewed reports", "outcome": "UNVERIFIED (no registered result in reviewed records)", "status": "source-present; default 0; historical record not located",
     "interactions": "Would change the uniform denominator in E06; not tested in this step."},
    {"id": "H19", "intervention": "Denominator-only OOV exclusion with uniform visible weights", "source": "V4_02G_GEOMETRY_ANALYSIS.py (counterfactual, read-only)",
     "population": "R23 frozen floor-missed rows", "outcome": "Upper-bound crossings: 1,100 grade0, 10 contextual, 2 strong (0.18% strong precision vs 18.6% Tier-1)",
     "status": "not previously tested; rejected at pool precision", "interactions": "Denominator and weighting are separated here; the trade is a floor relaxation in disguise (same pattern as H11)."},
    {"id": "H20", "intervention": "Relevance oracle ordering (diagnostic only)", "source": "V4_02G_GEOMETRY_RAW_V01.json",
     "population": "R23 eligible inventory", "outcome": "Ceiling: 98 strong at K=10 and K=24 (vs 94 V3-A, 96 V3-AB)", "status": "diagnostic ceiling only, not a mechanism",
     "interactions": "Headroom above V3-A is 4 strong at K=10 and 2 at K=24."},
]
UNRESOLVED_ART = {
    "art_388140f20bd48176": "UNRESOLVED (graph_get_node and graph_search_nodes: not found; no local file contains the identifier)",
    "art_29c799a25a1045f9": "UNRESOLVED (as above)",
    "art_8fc69ef34ce3811e": "UNRESOLVED (as above)",
    "art_d2cc36f83ca982c0": "UNRESOLVED (as above)",
    "art_c71c331d3f511c80": "UNRESOLVED (also listed unresolved in gen-p1-diag-00 source manifest)",
}
matrix = {"schema": "genesis.v4_02g.historical_operator_matrix/v1", "art_identifiers": UNRESOLVED_ART,
          "art_identifier_note": "Historical content was reviewed by filename: ARMORFORGE_GEN_ACQ_V01_REPORT.md, ARMORFORGE_GEN_ACQ_V02_REPORT.md, ARMORFORGE_GEN_V3_MATH_REPORT_V01.md, ARMORFORGE_GEN_V3_MATH_01_REPORT_V01.md, ARMORFORGE_GEN_V3_ENTROPY_REPORT_V01.md, ARMORFORGE_ENGINE_FLIGHT_00_REPORT_V01.md. Mapping of art identifiers to these files is NOT verified.",
          "operators": MATRIX}
(HERE / "V4_02G_HISTORICAL_OPERATOR_MATRIX_V01.json").write_text(json.dumps(matrix, indent=1), encoding="utf-8", newline="\n")

# ---------------------------------------------------------------- receipt
files = [HERE / "V4_02G_SOURCE_EQUATION_MANIFEST_V01.json", HERE / "V4_02G_HISTORICAL_OPERATOR_MATRIX_V01.json",
         HERE / "V4_02G_RESIDUAL_GEOMETRY_LEDGER_V01.json", HERE / "V4_02G_GEOMETRY_RAW_V01.json",
         HERE / "V4_02G_LABEL_VERIFICATION_V01.json", HERE / "V4_02G_GEOMETRY_ANALYSIS.py", HERE / "V4_02G_BUILD.py",
         HERE / "V4_02G_FINDINGS_V01.md", HERE / "V4_02G_EXPERIMENT_PROPOSAL_V01.md"]
receipt = {"schema": "genesis.v4_02g.step0_receipt/v1", "step": "V4-02G Step 0 (read-only source verification and mathematical audit)",
           "implementation": "NOT AUTHORIZED; no operator implemented; no retrieval executed; no threshold fitted; no canonical change",
           "canonical_src_unchanged": {"file": "src/direct_runtime.rs", "sha256_now": sha(SRC["src/direct_runtime.rs"])},
           "outputs": {p.name: {"sha256": sha(p), "bytes": p.stat().st_size} for p in files},
           "terminal_dispositions": {"DENOMINATOR_OPPORTUNITY_IDENTIFIED": False,
                                     "WEIGHTING_OPPORTUNITY_IDENTIFIED": False,
                                     "ELIGIBILITY_OPPORTUNITY_IDENTIFIED": False,
                                     "INSPECTION_PRIORITY_OPPORTUNITY_IDENTIFIED": False,
                                     "EXISTING_CAPABILITY_IDENTIFIED": True,
                                     "NO_INCREMENTAL_GEOMETRY_OPPORTUNITY": True,
                                     "BLOCKED_BY_TELEMETRY": True},
           "headroom_summary": {"strong_ceiling_K10": 98, "V3_A_strong_K10": 94, "headroom_K10_strong": 4,
                                "strong_ceiling_K24": 98, "V3_AB_strong_K24": 96, "headroom_K24_strong": 2,
                                "K_A_binding": False},
           "primary_mechanisms_proposed": 0,
           "registration": "registered after build (see run record)"}
(HERE / "V4_02G_STEP0_RECEIPT_V01.json").write_text(json.dumps(receipt, indent=1), encoding="utf-8", newline="\n")
print("built:", [p.name for p in files])
print("gate_table", json.dumps(gate_table))
print("swap", json.dumps(swap))
print("denominator_only", json.dumps(denominator_only))
