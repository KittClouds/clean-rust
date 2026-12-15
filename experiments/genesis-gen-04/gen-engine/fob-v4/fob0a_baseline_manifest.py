"""FOB-0A baseline consolidation (read-only). Writes FOB_V4_BASELINE_MANIFEST_V01.json.

Binds recorded values to their source files; does not recompute retrieval. Metrics are never combined across
populations, denominators or metric families. Missing run keys are recorded as NOT_VERIFIED.
"""
import hashlib
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
ENG = HERE.parent
ROOT = HERE.parents[3]


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


pre = json.loads((HERE / "FOB_V4_CANONICAL_IDENTITY_PRE.json").read_text(encoding="utf-8"))
branch = json.loads((HERE / "branch_diff_stats.json").read_text(encoding="utf-8"))
r23 = json.loads((ENG / "gate4-v02" / "results" / "GATE4_V02_SCORES_R23.json").read_text(encoding="utf-8"))

# ---------------------------------------------------------------- 3.1 canonical identity
canonical = {
    "pre_manifest": "fob-v4/FOB_V4_CANONICAL_IDENTITY_PRE.json",
    "pre_manifest_sha256": sha(HERE / "FOB_V4_CANONICAL_IDENTITY_PRE.json"),
    "head": pre["repository"]["head"],
    "gen_engine_tracked_in_git": pre["repository"]["gen_engine_tracked"],
    "gen_engine_status": pre["repository"]["gen_engine_status"],
    "toolchain": pre["toolchain"],
    "cargo_profiles": pre["cargo_manifest"]["profile_sections"],
    "cargo_features": "none declared",
    "anchor_check": pre["anchor_check"],
    "lock_reconciliation_ACQ_v02": {k: v for k, v in pre["lock_reconciliation"]["GEN_ACQ_V02_ARM_LOCK_V01"].items() if not v["matches_current"]},
    "lock_reconciliation_V3_math_01": {k: v for k, v in pre["lock_reconciliation"]["GEN_V3_MATH_01_LOCK_V01"].items() if not v["matches_current"]},
    "historical_bytes": pre["historical_bytes_available"],
    "preserved_pre_change_copy": pre["preserved_g0_pre_change_copies"],
    "classification": {
        "current_source_vs_anchors": "VERIFIED (six of six anchors match)",
        "current_source_vs_ACQ_v02_lock": "NOT_RECONCILED: four lock entries diverge (direct_runtime.rs, pipeline.rs, lib.rs, bin/gen_acq_v01_bench.rs); no local copy reproduces the locked bytes; gen-engine is untracked",
        "behavioural_parity": "MEASURED in V4-02G and T2a: R23 GEN 60/60, GEN-ACQ v02 60/60 identical to registered raw run; golden 7,120/0",
        "source_identity_claim": "behavioural parity alone does not establish source identity; the locked bytes remain unrecovered",
    },
}

# ---------------------------------------------------------------- 3.2 branch registry
BRANCHES = {
    "gen-engine-g0-instr": {"run_context": "G0 admission diagnostic (R23); identity reproduction and T2 arm config diff",
                            "run_key": "NOT_VERIFIED", "parent": "canonical pre-G0 snapshot (direct_runtime sha e5a3a979... differs from canonical 51138eb...)",
                            "capabilities": ["read-only touched-candidate ledger", "G0 Tier-2 arm configuration diff", "R23 identity reproduction"],
                            "verification": "G0 identity check recorded (0 mismatches with and without ledger)", "disposition": "diagnostic only; not promoted"},
    "gen-engine-p1b-instr": {"run_context": "GEN-P1-DIAG-00B locality observation replay",
                             "run_key": "NOT_VERIFIED", "parent": "canonical + G0 accessors",
                             "capabilities": ["positional accessor (touched_positional_into)", "p1b_replay bin"],
                             "verification": "replay parity 0 mismatches (R23, S01, golden 7,120)", "disposition": "observation only; locality mixed; not promoted"},
    "gen-engine-v4-instr": {"run_context": "V4-01A capacity ascent (128 groups); V4-02D depth track B; V4-04A/C step 0 tooling",
                            "run_key": "research:run:gen-v4-02d:track-b:20261201T020707Z (as cited by V4-01A findings)", "parent": "canonical cap-32",
                            "capabilities": ["query_group_capacity field (default 32, V4 128)", "QueryCapacityExceeded diagnostic", "u128 group masks", "v4_capacity, v4_trackb, v4_step0_tokdump bins"],
                            "verification": "golden 7,120/0 and historical parity 7,200/7,200 recorded in V4-01A; historical_parity.rs present in tests", "disposition": "capacity extension VERIFIED in isolation; not merged to canonical"},
    "gen-engine-c-instr": {"run_context": "V4-04C-01 atomic closure isolation and beta probe",
                           "run_key": "research:run:genesis-v4-04c01:atomic-isolation:20261201T031004Z", "parent": "canonical",
                           "capabilities": ["atomic_objects density admission switch", "pack attachment id accessors", "beta score probe"],
                           "verification": "C0 reproduces 9 GEN-03 failures; mutation tests all equal", "disposition": "atomic integrity established; witness recovery not established; not merged"},
    "gen-engine-t2a": {"run_context": "V4-07R-T2a fragment observation",
                       "run_key": "research:run:genesis-v4-07r:t2a-accessibility:20261201T050320Z", "parent": "canonical",
                       "capabilities": ["observation-only fragment route", "observation pairs accessor", "T2a battery runner"],
                       "verification": "T2a menus/deliveries identical to T1 on 102 queries; golden 7,120/0", "disposition": "accessibility recovered; retrieval not improved; not merged"},
    "gen-engine-v4-07r": {"run_context": "V4-07R design audit only (no engine tree)", "run_key": "research:run:genesis-v4-07r:identity-transport:20261201T044828Z",
                          "parent": "n/a", "capabilities": [], "verification": "no tree exists (verified from filesystem)", "disposition": "design only"},
}
branch_block = {}
for name, meta in BRANCHES.items():
    d = branch.get(name, {})
    branch_block[name] = {**meta, "exists": d.get("exists", False),
                          "diff_vs_canonical_src": {k: d.get(k) for k in ["src_files", "added_files", "removed_files", "changed_files", "lines_added", "lines_removed", "direct_runtime_sha256"]}}

# ---------------------------------------------------------------- 3.3 reference profile ledger
r23_strata = {}
for prof in ["GEN", "GEN-ACQ v02", "V3-0", "V3-A", "V3-AB", "E3b ADD-MEAN", "Canonical Phoenix QPS V2.01"]:
    block = r23["descriptive"].get(prof)
    if block is None:
        continue
    r23_strata[prof] = {s: {k: v for k, v in block[s].items() if k in ("deliv_recall_strong", "ndcg10", "hit10_strong", "n_defined_recall")}
                        for s in ["answerable", "directional", "identifier_cross_notation", "complementary", "ambiguous"] if s in block}

profile_ledger = {
    "R23_exposed_descriptive": {
        "source": "gen-engine/gate4-v02/results/GATE4_V02_SCORES_R23.json",
        "source_sha256": sha(ENG / "gate4-v02" / "results" / "GATE4_V02_SCORES_R23.json"),
        "population": "R23 exposed, 60 questions; Q43 refused under historical capacity",
        "denominator": "per stratum n_defined_recall (pair-level strong recall; per stratum, not pooled)",
        "metric_family": "deliv_recall_strong (pair-level), ndcg10 (query-level), hit10_strong (query-level)",
        "budgets": {"items": 24, "bytes": 32768, "tokens": 1500, "candidate_limit": 150},
        "values": r23_strata,
        "caveats": "exposed developmental population; not a qualification; pair-level and query-level families are not combined",
    },
    "S01_exposed_top10": {
        "source": "gen-engine/ARMORFORGE_GEN_V3_MATH_REPORT_V01.md section 3 (top-10 table)",
        "population": "S01 exposed, 150 documents, 40 queries",
        "metric_family": "R@10 (query-macro), nDCG@10 (query-macro), slots, relevant precision (pair-level), unrelated share",
        "budgets": "top-10 menu; S01 has no token budget",
        "values": {
            "GEN (frozen)": {"R@10": 0.594, "nDCG@10": 0.694, "slots": 273, "relevant_precision": 0.326, "unrelated": 161},
            "GEN-ACQ v02 native": {"R@10": 0.705, "nDCG@10": 0.808, "slots": 399, "relevant_precision": 0.248, "unrelated": 272},
            "V3-0 (tiered, K_R 10)": {"R@10": 0.705, "nDCG@10": 0.808, "slots": 399, "relevant_precision": 0.248, "unrelated": 272},
            "V3-A (continuous, K_R 10)": {"R@10": 0.715, "nDCG@10": 0.815, "slots": 399, "relevant_precision": 0.253, "unrelated": 268},
            "V3-B (tiered, K_R 24)": {"R@10": 0.710, "nDCG@10": 0.803, "slots": 399, "relevant_precision": 0.246, "unrelated": 273},
            "V3-AB (continuous, K_R 24)": {"R@10": 0.713, "nDCG@10": 0.810, "slots": 399, "relevant_precision": 0.246, "unrelated": 272},
        },
        "caveats": "values transcribed from the report table; run keys not bound; V3 rows share the ACQ v02 inventory",
    },
    "V02_and_G-E_complete_sets": {
        "source": "gen-engine/ARMORFORGE_GEN_ACQ_V02_REPORT.md section 3; ARMORFORGE_GEN_V3_MATH_01_REPORT_V01.md historical instruments",
        "metric_family": "complete-query delivery counts (query-level; not combined with pair-level metrics)",
        "values": {"V02 (1,200): GEN / V3-AB complete": "904 / 936",
                   "V02: GEN-ACQ v02 complete / regressions": "904 / 0",
                   "G-E (144): GEN / V3-AB complete": "135 / 135",
                   "G-E: V3-ABC-RN complete": "135 (0 regressions)"},
        "caveats": "complete-set counts are query-level; the V02 population is the frozen 1,200-item instrument",
    },
    "V4-01A_capacity_extension": {
        "source": "gen-engine/gen-v4-01a/GEN_V4_01A_FINDINGS_V01.md; gen-v4-01a/raw/V4_01A_CAPACITY_RAW.json",
        "population": "boundary battery plus R23 and S01 identity",
        "values": {"capacity": "cap 128 executes 33 to 128 groups; 129 raises QueryCapacityExceeded; historical cap 32 unchanged",
                   "historical_checks_reported": "7,120/7,120 golden; 7,200/7,200 historical parity (recorded in V4-01A, to be reproduced in FOB-0B)"},
        "caveats": "isolated tree; not merged; Q43 component definitions contain a duplicate (C1 and C2 both DOC-034)",
    },
    "Q43_separate_record": {
        "source": "gen-engine/gen-v4-01a/GEN_V4_01A_FINDINGS_V01.md section 5",
        "result": "executes at 33 groups under V4 capacity; V3-A and V3-AB deliver 4 of 4 strong witnesses",
        "unresolved": "component-completeness claim unresolved because of the duplicate component definition",
        "excluded_from": "historical R23 accepted-query strong-pair denominator (59 accepted queries, 101 strong pairs)",
    },
    "latency_and_allocation": {
        "source": "R23 descriptive latency block (single host, 3 timed sweeps) and V4-07R-T2a timing",
        "classification": "SINGLE_HOST_DESCRIPTIVE",
    },
}

# ---------------------------------------------------------------- 3.4 negative-result and information-boundary ledger
NEGATIVE = [
    {"experiment": "Flight 04 PCI / ResoRank (entropy)", "scope": "S01 exposed; E1 to E4", "disposition": "no benefit beyond scale-matched control",
     "unresolved": "historical entropy statistic did not beat its additive control on S01", "guard": "not a universal impossibility of entropy channels"},
    {"experiment": "GEN-P1-DIAG-00B locality", "scope": "S01 and R23 replay of recorded candidates", "disposition": "LOCALITY_SIGNAL_MIXED; no operator nominated",
     "unresolved": "coherence components not exported (BLOCKED_BY_TELEMETRY)", "guard": "mixed sign across populations, not proof of absence"},
    {"experiment": "V4-02D structural depth", "scope": "R23 and S01 track B", "disposition": "D2 does not earn development; D3 identical to D1",
     "unresolved": "allocation split not separated", "guard": "depth-16 truncation results are instrument-specific"},
    {"experiment": "V4-04A obligation signatures", "scope": "Step 0 audit", "disposition": "foil-level signal, no witness-necessity signal", "unresolved": "contradiction, revision and provenance representations not audited", "guard": "foil signal is not a witness detector"},
    {"experiment": "V4-04C-01 atomic closure", "scope": "GEN-00 packet, 144 queries", "disposition": "atomic integrity established; witness recovery not established",
     "unresolved": "identity binding beta to alpha unresolved", "guard": "atomic integrity is not witness recovery"},
    {"experiment": "V4-04C-01 beta reconciliation", "scope": "24 identical beta records", "disposition": "identity binding unresolved; ordering by ID tie", "unresolved": "tie-break order vs ID order not separated", "guard": "exact observation collisions are not ordinary ranking failures"},
    {"experiment": "V4-07 character discovery", "scope": "S01 and R23 residual ledger", "disposition": "no strong frontier on historical denominator; channel recommended against", "unresolved": "character channel not evaluated", "guard": "zero lexical overlap does not prove absent information"},
    {"experiment": "V4-07R and T2a identity transport", "scope": "Q29 six pairs; R23, S01, controls", "disposition": "accessibility recovered; retrieval improvement not established", "unresolved": "notation distinction post hoc on one family", "guard": "posting accessibility is not identity equivalence"},
    {"experiment": "V4-02G admission geometry", "scope": "R23 recorded features", "disposition": "NO_INCREMENTAL_GEOMETRY_OPPORTUNITY; zero mechanisms proposed", "unresolved": "coherence components, group weights, frozen OOV counts not exported", "guard": "parked scalar ranking does not establish mathematical saturation"},
]

# ---------------------------------------------------------------- 3.5 six-axis capability ledger (supported only)
SIX_AXIS = {
    "Generalization": {"supported": False, "reason": "only two exposed populations (S01, R23) and synthetic controls; no cross-domain or cross-scale transfer measured", "status": "UNCOMPUTED"},
    "Discrimination": {"supported": True, "measurements": ["R23 per-stratum deliv_recall_strong and ndcg10 (recorded)", "S01 R@10 and nDCG@10 (recorded)", "V3-0 vs V3-A strong capture at K=10 (+3, offline)"], "class": "MEASURED, DEVELOPMENTAL_ONLY"},
    "Completeness": {"supported": True, "measurements": ["V02 complete sets 904 (GEN) vs 904 (GEN-ACQ v02)", "G-E complete 135 (GEN, V3-AB)", "Q43 four of four strong (V3 arms, V4 capacity)"], "class": "MEASURED, DEVELOPMENTAL_ONLY, Q43 component caveat"},
    "Efficiency": {"supported": True, "measurements": ["single-host p50/p95 on R23 and S01 (recorded)", "steady-state allocation counts (T2a)", "V4-04C-01 allocation counts"], "class": "SINGLE_HOST_DESCRIPTIVE"},
    "Robustness": {"supported": True, "measurements": ["golden 7,120 digests 0 mismatches", "historical parity claimed 7,200/7,200 (to reproduce in FOB-0B)", "mutation tests equal (V4-04C-01)"], "class": "VERIFIED on the verified paths"},
    "Uncertainty": {"supported": True, "measurements": ["telemetry-blocked list (V4-02G)", "oracle ceilings (98 strong at K=10)", "ELIGIBLE_NOT_ADMITTED label correction"], "class": "DERIVED and BLOCKED_BY_TELEMETRY"},
}

# ---------------------------------------------------------------- artifact handle resolution
ARTS = {
    "art_29c799a25a1045f9": {"resolution": "GEN_ACQ_V02_ARM_LOCK_V01.json", "basis": "owner-directed mapping (OWNER:GO FOB-0A instruction)",
                             "verified": False, "file": "gen-engine/results/GEN_ACQ_V02_ARM_LOCK_V01.json",
                             "file_sha256": sha(ENG / "results" / "GEN_ACQ_V02_ARM_LOCK_V01.json")},
    "art_388140f20bd48176": {"resolution": "UNRESOLVED", "basis": "no Library or local match (V4-02G)"},
    "art_8fc69ef34ce3811e": {"resolution": "UNRESOLVED", "basis": "no Library or local match (V4-02G)"},
    "art_d2cc36f83ca982c0": {"resolution": "UNRESOLVED", "basis": "no Library or local match (V4-02G)"},
    "art_c71c331d3f511c80": {"resolution": "UNRESOLVED", "basis": "no Library or local match (V4-02G)"},
}

manifest = {
    "schema": "fob_v4.baseline_manifest/v1",
    "expedition": "FOB-0A baseline consolidation (read-only)",
    "canonical_identity": canonical,
    "branch_registry": branch_block,
    "reference_profile_ledger": profile_ledger,
    "negative_result_ledger": NEGATIVE,
    "six_axis_capability_ledger": SIX_AXIS,
    "artifact_handles": ARTS,
    "limits": ["no retrieval executed in FOB-0A", "run keys marked NOT_VERIFIED were not found in the Library", "historical lock bytes unrecovered"],
}
(HERE / "FOB_V4_BASELINE_MANIFEST_V01.json").write_text(json.dumps(manifest, indent=1, ensure_ascii=False), encoding="utf-8", newline="\n")
print("written", len(json.dumps(manifest)))
