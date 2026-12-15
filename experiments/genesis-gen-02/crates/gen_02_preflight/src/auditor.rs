//! PF1 Strict Competence-Preservation & Resource Auditor + PF4 Fractional CVaR 0.20.
//!
//! Enforces every applicable floor in `GEN_01_COMPETENCE_PRESERVATION_CONTRACT.md`
//! and `GEN_02_PHASE1_EXECUTION_LOCK_PROTOCOL.md` with strict fail-closed semantics:
//! any missing or non-finite required metric fails eligibility automatically.

use serde::Serialize;

pub const FROZEN_GEN00_ORD_INDEX_BYTES: usize = 266_200;
pub const FROZEN_GEN00_TX_INDEX_BYTES: usize = 656_940;
pub const FROZEN_GEN00_GE_INDEX_BYTES: usize = 1_120_847;
pub const FROZEN_GEN00_P95_US: f64 = 29.6;
pub const ABSOLUTE_P95_CEILING_US: f64 = 88.8; // 3.0 * 29.6 us; NEVER relaxed!

#[derive(Clone, Debug, Serialize)]
pub struct AncestorReference {
    pub g_a_comp: f64,
    pub g_a_ndcg10: f64,
    pub g4_foil_rate: f64,
    pub g5_len_foil_rate: f64,
    pub ord_index_bytes: usize,
    pub tx_index_bytes: usize,
    pub ge_index_bytes: usize,
    pub p95_ceiling_us: f64,
}

impl Default for AncestorReference {
    fn default() -> Self {
        Self {
            g_a_comp: 1.0000,
            g_a_ndcg10: 0.9416,
            g4_foil_rate: 0.1526,
            g5_len_foil_rate: 0.7500,
            ord_index_bytes: FROZEN_GEN00_ORD_INDEX_BYTES,
            tx_index_bytes: FROZEN_GEN00_TX_INDEX_BYTES,
            ge_index_bytes: FROZEN_GEN00_GE_INDEX_BYTES,
            p95_ceiling_us: ABSOLUTE_P95_CEILING_US,
        }
    }
}

#[derive(Clone, Debug, Default, Serialize)]
pub struct CompetenceAuditInputs {
    pub config_id: String,
    pub block: String,
    pub observability_bracket: String,
    // Structural G2 true_bag_identical sub-strata (both_top1 rate across pairs)
    pub g2_adjacent_both_top1: Option<f64>,
    pub g2_nonadj_both_top1: Option<f64>,
    pub g2_clause_cond_both_top1: Option<f64>,
    pub g2_negation_scope_both_top1: Option<f64>,
    // G1 Identifier Specificity (ORD)
    pub g1_ident_ord_comp: Option<f64>,
    pub g1_ident_ord_ndcg10: Option<f64>,
    // G4 Domain Homograph Disambiguation
    pub g4_comp: Option<f64>,
    pub g4_ndcg10: Option<f64>,
    pub g4_foil_rate: Option<f64>,
    // G5_BOILERPLATE_LENGTH_SHIFT
    pub g5_len_comp: Option<f64>,
    pub g5_len_ndcg10: Option<f64>,
    pub g5_len_foil_rate: Option<f64>,
    // Irrelevant Perturbation Invariance (28 pairs in ORD: 16 case_punct + 12 query_perm)
    pub invariance_flip_rate: Option<f64>,
    // G6_EXPLICIT_VERSION_OR_ASOF
    pub g6_explicit_comp: Option<f64>,
    pub g6_explicit_ndcg10: Option<f64>,
    // G-A Anchor / Non-Collapse
    pub g_a_comp: Option<f64>,
    pub g_a_ndcg10: Option<f64>,
    // Diagnostic / Integrity
    pub sentinels_hard_ok: Option<bool>,
    pub unobservable_comp_rate: Option<f64>,
    pub determinism_ok: Option<bool>,
    pub funnel_conservation_ok: Option<bool>,
    // Resource Ceilings
    pub warm_alloc_grew_count: Option<usize>,
    pub index_bytes_ord: Option<usize>,
    pub index_bytes_tx: Option<usize>,
    pub index_bytes_ge: Option<usize>,
    pub native_p95_us: Option<f64>,
}

#[derive(Clone, Debug, Serialize)]
pub struct EligibilityDecision {
    pub config_id: String,
    pub eligible: bool,
    pub structural_competence_ok: bool,
    pub semantic_competence_ok: bool,
    pub integrity_ok: bool,
    pub resource_ok: bool,
    pub failures: Vec<String>,
}

fn req_f64(val: Option<f64>, name: &str, failures: &mut Vec<String>) -> Option<f64> {
    match val {
        Some(v) if v.is_finite() => Some(v),
        Some(_) => {
            failures.push(format!("MISSING_OR_NONFINITE_METRIC:{name}"));
            None
        }
        None => {
            failures.push(format!("MISSING_REQUIRED_METRIC:{name}"));
            None
        }
    }
}

fn req_usize(val: Option<usize>, name: &str, failures: &mut Vec<String>) -> Option<usize> {
    if val.is_none() {
        failures.push(format!("MISSING_REQUIRED_METRIC:{name}"));
    }
    val
}

fn req_bool(val: Option<bool>, name: &str, failures: &mut Vec<String>) -> Option<bool> {
    if val.is_none() {
        failures.push(format!("MISSING_REQUIRED_METRIC:{name}"));
    }
    val
}

pub fn audit_candidate_eligibility(
    inp: &CompetenceAuditInputs,
    anc: &AncestorReference,
) -> EligibilityDecision {
    let mut struct_fails = Vec::new();
    let mut sem_fails = Vec::new();
    let mut int_fails = Vec::new();
    let mut res_fails = Vec::new();

    // 1. Structural G2 Competence (0 regressions on adjacent, clause_cond, negation_scope; >=0.9375 nonadj)
    if let Some(v) = req_f64(
        inp.g2_adjacent_both_top1,
        "g2_adjacent_both_top1",
        &mut struct_fails,
    ) {
        if v < 1.0 - 1e-9 {
            struct_fails.push(format!("STRUCT_G2_ADJACENT:{v:.4}<1.0000"));
        }
    }
    if let Some(v) = req_f64(
        inp.g2_nonadj_both_top1,
        "g2_nonadj_both_top1",
        &mut struct_fails,
    ) {
        if v < 0.9375 - 1e-9 {
            struct_fails.push(format!("STRUCT_G2_NONADJ:{v:.4}<0.9375"));
        }
    }
    if let Some(v) = req_f64(
        inp.g2_clause_cond_both_top1,
        "g2_clause_cond_both_top1",
        &mut struct_fails,
    ) {
        if v < 1.0 - 1e-9 {
            struct_fails.push(format!("STRUCT_G2_CLAUSE_COND:{v:.4}<1.0000"));
        }
    }
    if let Some(v) = req_f64(
        inp.g2_negation_scope_both_top1,
        "g2_negation_scope_both_top1",
        &mut struct_fails,
    ) {
        if v < 1.0 - 1e-9 {
            struct_fails.push(format!("STRUCT_G2_NEGATION_SCOPE:{v:.4}<1.0000"));
        }
    }
    if let Some(v) = req_f64(
        inp.invariance_flip_rate,
        "invariance_flip_rate",
        &mut struct_fails,
    ) {
        if v > 1e-9 {
            struct_fails.push(format!("STRUCT_INVARIANCE_FLIP:{v:.4}>0.0000"));
        }
    }

    // 2. Semantic Anchors (G1 IDs, G4 Homograph, G5_LEN, G6_EXPLICIT, G-A Anchor)
    if let Some(v) = req_f64(inp.g1_ident_ord_comp, "g1_ident_ord_comp", &mut sem_fails) {
        if v < 1.0 - 1e-9 {
            sem_fails.push(format!("SEM_G1_IDENT_COMP:{v:.4}<1.0000"));
        }
    }
    if let Some(v) = req_f64(
        inp.g1_ident_ord_ndcg10,
        "g1_ident_ord_ndcg10",
        &mut sem_fails,
    ) {
        if v < 0.95 - 1e-9 {
            sem_fails.push(format!("SEM_G1_IDENT_NDCG10:{v:.4}<0.9500"));
        }
    }
    if let Some(v) = req_f64(inp.g4_comp, "g4_comp", &mut sem_fails) {
        if v < 0.975 - 1e-9 {
            sem_fails.push(format!("SEM_G4_COMP:{v:.4}<0.9750"));
        }
    }
    if let Some(v) = req_f64(inp.g4_ndcg10, "g4_ndcg10", &mut sem_fails) {
        if v < 0.975 - 1e-9 {
            sem_fails.push(format!("SEM_G4_NDCG10:{v:.4}<0.9750"));
        }
    }
    if let Some(v) = req_f64(inp.g4_foil_rate, "g4_foil_rate", &mut sem_fails) {
        if v > anc.g4_foil_rate + 0.05 + 1e-9 {
            sem_fails.push(format!(
                "SEM_G4_FOIL_SPIKE:{v:.4}>{:.4}",
                anc.g4_foil_rate + 0.05
            ));
        }
    }
    if let Some(v) = req_f64(inp.g5_len_comp, "g5_len_comp", &mut sem_fails) {
        if v < 0.9375 - 1e-9 {
            sem_fails.push(format!("SEM_G5_LEN_COMP:{v:.4}<0.9375"));
        }
    }
    if let Some(v) = req_f64(inp.g5_len_ndcg10, "g5_len_ndcg10", &mut sem_fails) {
        if v < 0.90 - 1e-9 {
            sem_fails.push(format!("SEM_G5_LEN_NDCG10:{v:.4}<0.9000"));
        }
    }
    if let Some(v) = req_f64(inp.g5_len_foil_rate, "g5_len_foil_rate", &mut sem_fails) {
        if v > anc.g5_len_foil_rate + 0.05 + 1e-9 {
            sem_fails.push(format!(
                "SEM_G5_LEN_FOIL_SPIKE:{v:.4}>{:.4}",
                anc.g5_len_foil_rate + 0.05
            ));
        }
    }
    if let Some(v) = req_f64(inp.g6_explicit_comp, "g6_explicit_comp", &mut sem_fails) {
        if v < 1.0 - 1e-9 {
            sem_fails.push(format!("SEM_G6_EXPLICIT_COMP:{v:.4}<1.0000"));
        }
    }
    if let Some(v) = req_f64(inp.g6_explicit_ndcg10, "g6_explicit_ndcg10", &mut sem_fails) {
        if v < 0.95 - 1e-9 {
            sem_fails.push(format!("SEM_G6_EXPLICIT_NDCG10:{v:.4}<0.9500"));
        }
    }
    if let Some(v) = req_f64(inp.g_a_comp, "g_a_comp", &mut sem_fails) {
        if v < anc.g_a_comp - 0.015 - 1e-9 {
            sem_fails.push(format!(
                "SEM_G_A_COMP_REGRESS:{v:.4}<{:.4}",
                anc.g_a_comp - 0.015
            ));
        }
    }
    if let Some(v) = req_f64(inp.g_a_ndcg10, "g_a_ndcg10", &mut sem_fails) {
        if v < anc.g_a_ndcg10 - 0.015 - 1e-9 {
            sem_fails.push(format!(
                "SEM_G_A_NDCG10_REGRESS:{v:.4}<{:.4}",
                anc.g_a_ndcg10 - 0.015
            ));
        }
    }

    // 3. Diagnostic / Determinism / Conservation Integrity
    if let Some(b) = req_bool(inp.sentinels_hard_ok, "sentinels_hard_ok", &mut int_fails) {
        if !b {
            int_fails.push("INT_HARD_SENTINEL_FAIL".to_string());
        }
    }
    if let Some(v) = req_f64(
        inp.unobservable_comp_rate,
        "unobservable_comp_rate",
        &mut int_fails,
    ) {
        if v > 1e-9 {
            int_fails.push(format!("INT_UNOBSERVABLE_NONZERO:{v:.4}>0.0000"));
        }
    }
    if let Some(b) = req_bool(inp.determinism_ok, "determinism_ok", &mut int_fails) {
        if !b {
            int_fails.push("INT_NONDETERMINISTIC".to_string());
        }
    }
    if let Some(b) = req_bool(
        inp.funnel_conservation_ok,
        "funnel_conservation_ok",
        &mut int_fails,
    ) {
        if !b {
            int_fails.push("INT_FUNNEL_CONSERVATION_FAIL".to_string());
        }
    }

    // 4. Resource Ceilings (strictly vs frozen GEN-00 ancestor; absolute 88.8 us p95)
    if let Some(w) = req_usize(
        inp.warm_alloc_grew_count,
        "warm_alloc_grew_count",
        &mut res_fails,
    ) {
        if w > 0 {
            res_fails.push(format!("RES_WARM_ALLOC_GREW:{w}>0"));
        }
    }
    if let Some(b) = req_usize(inp.index_bytes_ord, "index_bytes_ord", &mut res_fails) {
        let cap = anc.ord_index_bytes.saturating_mul(2);
        if b > cap {
            res_fails.push(format!("RES_INDEX_ORD:{b}>{cap}"));
        }
    }
    if let Some(b) = req_usize(inp.index_bytes_tx, "index_bytes_tx", &mut res_fails) {
        let cap = anc.tx_index_bytes.saturating_mul(2);
        if b > cap {
            res_fails.push(format!("RES_INDEX_TX:{b}>{cap}"));
        }
    }
    if let Some(b) = req_usize(inp.index_bytes_ge, "index_bytes_ge", &mut res_fails) {
        let cap = anc.ge_index_bytes.saturating_mul(2);
        if b > cap {
            res_fails.push(format!("RES_INDEX_GE:{b}>{cap}"));
        }
    }
    if let Some(p95) = req_f64(inp.native_p95_us, "native_p95_us", &mut res_fails) {
        if p95 > anc.p95_ceiling_us + 1e-9 {
            res_fails.push(format!(
                "RES_P95_EXCEEDS_CEILING:{p95:.2}us>{:.2}us",
                anc.p95_ceiling_us
            ));
        }
    }

    let structural_competence_ok = struct_fails.is_empty();
    let semantic_competence_ok = sem_fails.is_empty();
    let integrity_ok = int_fails.is_empty();
    let resource_ok = res_fails.is_empty();

    let mut failures = Vec::new();
    failures.extend(struct_fails);
    failures.extend(sem_fails);
    failures.extend(int_fails);
    failures.extend(res_fails);

    EligibilityDecision {
        config_id: inp.config_id.clone(),
        eligible: failures.is_empty(),
        structural_competence_ok,
        semantic_competence_ok,
        integrity_ok,
        resource_ok,
        failures,
    }
}

/// PF4 Frozen Family Utility & Fractional CVaR_0.20 (fail-closed on missing/NaN endpoints).
#[derive(Clone, Debug)]
pub struct FamilyEndpoints {
    pub family_id: String,
    pub n_queries: usize,
    pub comp: f64,
    pub rank_ndcg10: f64,
    pub sens: Option<f64>,
    pub excl: f64,
}

pub fn family_active_utility(f: &FamilyEndpoints) -> Result<f64, String> {
    if f.n_queries == 0 {
        return Err(format!("EMPTY_FAMILY:{}", f.family_id));
    }
    for (name, v) in [("comp", f.comp), ("rank", f.rank_ndcg10), ("excl", f.excl)] {
        if !v.is_finite() {
            return Err(format!("NONFINITE_ENDPOINT:{}:{name}", f.family_id));
        }
    }
    let (mut num, mut den) = (
        0.40 * f.comp + 0.30 * f.rank_ndcg10 + 0.15 * f.excl,
        0.85_f64,
    );
    if let Some(s) = f.sens {
        if !s.is_finite() {
            return Err(format!("NONFINITE_ENDPOINT:{}:sens", f.family_id));
        }
        num += 0.15 * s;
        den += 0.15;
    }
    Ok(num / den)
}

/// Exact continuous lower-tail CVaR_alpha (alpha = 0.20) over discrete uniform family utilities.
/// Uses continuous quantile weights across fractional `m = alpha * F` families when `m >= 1`,
/// cleanly reducing to the worst family when `alpha * F < 1`.
pub fn fractional_cvar_0p20(families: &[FamilyEndpoints]) -> Result<f64, String> {
    if families.is_empty() {
        return Err("EMPTY_FAMILY_SET_FOR_CVAR".to_string());
    }
    let mut vals = Vec::with_capacity(families.len());
    for f in families {
        vals.push(family_active_utility(f)?);
    }
    vals.sort_by(|a, b| a.total_cmp(b));
    let n = vals.len();
    let alpha = 0.20_f64;
    let m = alpha * (n as f64);
    if m <= 1.0 {
        return Ok(vals[0]);
    }
    let whole = m.floor() as usize;
    let frac = m - (whole as f64);
    let mut acc = 0.0_f64;
    for &v in vals.iter().take(whole) {
        acc += v;
    }
    if whole < n && frac > 0.0 {
        acc += frac * vals[whole];
    }
    Ok(acc / m)
}

#[derive(Clone, Debug, Serialize)]
pub struct FailureInjectionReport {
    pub total_checks: usize,
    pub passed_checks: usize,
    pub all_passed: bool,
    pub cases: Vec<(String, bool, Vec<String>)>,
}

pub fn passing_baseline_fixture() -> CompetenceAuditInputs {
    CompetenceAuditInputs {
        config_id: "FIXTURE_PASSING_A0".to_string(),
        block: "ANCHOR".to_string(),
        observability_bracket: "NAKED_LEXICAL_POS".to_string(),
        g2_adjacent_both_top1: Some(1.0),
        g2_nonadj_both_top1: Some(1.0),
        g2_clause_cond_both_top1: Some(1.0),
        g2_negation_scope_both_top1: Some(1.0),
        g1_ident_ord_comp: Some(1.0),
        g1_ident_ord_ndcg10: Some(1.0),
        g4_comp: Some(1.0),
        g4_ndcg10: Some(1.0),
        g4_foil_rate: Some(0.1526),
        g5_len_comp: Some(1.0),
        g5_len_ndcg10: Some(1.0),
        g5_len_foil_rate: Some(0.7500),
        invariance_flip_rate: Some(0.0),
        g6_explicit_comp: Some(1.0),
        g6_explicit_ndcg10: Some(1.0),
        g_a_comp: Some(1.0000),
        g_a_ndcg10: Some(0.9416),
        sentinels_hard_ok: Some(true),
        unobservable_comp_rate: Some(0.0),
        determinism_ok: Some(true),
        funnel_conservation_ok: Some(true),
        warm_alloc_grew_count: Some(0),
        index_bytes_ord: Some(FROZEN_GEN00_ORD_INDEX_BYTES),
        index_bytes_tx: Some(FROZEN_GEN00_TX_INDEX_BYTES),
        index_bytes_ge: Some(FROZEN_GEN00_GE_INDEX_BYTES),
        native_p95_us: Some(FROZEN_GEN00_P95_US),
    }
}

pub fn run_failure_injection_suite() -> FailureInjectionReport {
    let anc = AncestorReference::default();
    let base = passing_baseline_fixture();
    let mut cases = Vec::new();

    // Verify clean fixture passes
    let d_pass = audit_candidate_eligibility(&base, &anc);
    cases.push((
        "BASELINE_PASSING_FIXTURE".to_string(),
        d_pass.eligible,
        d_pass.failures,
    ));

    // Single-predicate failure injections covering EVERY hard floor
    let mut inject =
        |label: &str, mutator: &dyn Fn(&mut CompetenceAuditInputs), expect_substr: &str| {
            let mut x = base.clone();
            x.config_id = label.to_string();
            mutator(&mut x);
            let d = audit_candidate_eligibility(&x, &anc);
            let ok = !d.eligible && d.failures.iter().any(|f| f.contains(expect_substr));
            cases.push((label.to_string(), ok, d.failures));
        };

    inject(
        "INJECT_G2_ADJACENT",
        &|x| x.g2_adjacent_both_top1 = Some(0.875),
        "STRUCT_G2_ADJACENT",
    );
    inject(
        "INJECT_G2_NONADJ",
        &|x| x.g2_nonadj_both_top1 = Some(0.875),
        "STRUCT_G2_NONADJ",
    );
    inject(
        "INJECT_G2_CLAUSE_COND",
        &|x| x.g2_clause_cond_both_top1 = Some(0.75),
        "STRUCT_G2_CLAUSE_COND",
    );
    inject(
        "INJECT_G2_NEG_SCOPE",
        &|x| x.g2_negation_scope_both_top1 = Some(0.875),
        "STRUCT_G2_NEGATION_SCOPE",
    );
    inject(
        "INJECT_INVARIANCE_FLIP",
        &|x| x.invariance_flip_rate = Some(0.0357),
        "STRUCT_INVARIANCE_FLIP",
    );
    inject(
        "INJECT_G1_IDENT_COMP",
        &|x| x.g1_ident_ord_comp = Some(0.9375),
        "SEM_G1_IDENT_COMP",
    );
    inject(
        "INJECT_G1_IDENT_NDCG",
        &|x| x.g1_ident_ord_ndcg10 = Some(0.90),
        "SEM_G1_IDENT_NDCG10",
    );
    inject("INJECT_G4_COMP", &|x| x.g4_comp = Some(0.95), "SEM_G4_COMP");
    inject(
        "INJECT_G4_NDCG",
        &|x| x.g4_ndcg10 = Some(0.95),
        "SEM_G4_NDCG10",
    );
    inject(
        "INJECT_G4_FOIL_SPIKE",
        &|x| x.g4_foil_rate = Some(0.25),
        "SEM_G4_FOIL_SPIKE",
    );
    inject(
        "INJECT_G5_LEN_COMP",
        &|x| x.g5_len_comp = Some(0.875),
        "SEM_G5_LEN_COMP",
    );
    inject(
        "INJECT_G5_LEN_NDCG",
        &|x| x.g5_len_ndcg10 = Some(0.85),
        "SEM_G5_LEN_NDCG10",
    );
    inject(
        "INJECT_G5_LEN_FOIL",
        &|x| x.g5_len_foil_rate = Some(0.85),
        "SEM_G5_LEN_FOIL_SPIKE",
    );
    inject(
        "INJECT_G6_EXP_COMP",
        &|x| x.g6_explicit_comp = Some(0.9375),
        "SEM_G6_EXPLICIT_COMP",
    );
    inject(
        "INJECT_G6_EXP_NDCG",
        &|x| x.g6_explicit_ndcg10 = Some(0.90),
        "SEM_G6_EXPLICIT_NDCG10",
    );
    inject(
        "INJECT_G_A_COMP",
        &|x| x.g_a_comp = Some(0.95),
        "SEM_G_A_COMP_REGRESS",
    );
    inject(
        "INJECT_G_A_NDCG",
        &|x| x.g_a_ndcg10 = Some(0.90),
        "SEM_G_A_NDCG10_REGRESS",
    );
    inject(
        "INJECT_SENTINEL_FAIL",
        &|x| x.sentinels_hard_ok = Some(false),
        "INT_HARD_SENTINEL_FAIL",
    );
    inject(
        "INJECT_UNOBS_NONZERO",
        &|x| x.unobservable_comp_rate = Some(0.025),
        "INT_UNOBSERVABLE_NONZERO",
    );
    inject(
        "INJECT_NONDETERMINISTIC",
        &|x| x.determinism_ok = Some(false),
        "INT_NONDETERMINISTIC",
    );
    inject(
        "INJECT_FUNNEL_BROKEN",
        &|x| x.funnel_conservation_ok = Some(false),
        "INT_FUNNEL_CONSERVATION_FAIL",
    );
    inject(
        "INJECT_WARM_ALLOC",
        &|x| x.warm_alloc_grew_count = Some(1),
        "RES_WARM_ALLOC_GREW",
    );
    inject(
        "INJECT_INDEX_ORD_2X",
        &|x| x.index_bytes_ord = Some(FROZEN_GEN00_ORD_INDEX_BYTES * 2 + 1),
        "RES_INDEX_ORD",
    );
    inject(
        "INJECT_INDEX_TX_2X",
        &|x| x.index_bytes_tx = Some(FROZEN_GEN00_TX_INDEX_BYTES * 2 + 1),
        "RES_INDEX_TX",
    );
    inject(
        "INJECT_INDEX_GE_2X",
        &|x| x.index_bytes_ge = Some(FROZEN_GEN00_GE_INDEX_BYTES * 2 + 1),
        "RES_INDEX_GE",
    );
    inject(
        "INJECT_P95_88P8_CEIL",
        &|x| x.native_p95_us = Some(88.9),
        "RES_P95_EXCEEDS_CEILING",
    );
    inject(
        "INJECT_MISSING_G2_ADJ",
        &|x| x.g2_adjacent_both_top1 = None,
        "MISSING_REQUIRED_METRIC:g2_adjacent_both_top1",
    );
    inject(
        "INJECT_MISSING_P95",
        &|x| x.native_p95_us = None,
        "MISSING_REQUIRED_METRIC:native_p95_us",
    );
    inject(
        "INJECT_MISSING_INDEX_GE",
        &|x| x.index_bytes_ge = None,
        "MISSING_REQUIRED_METRIC:index_bytes_ge",
    );
    inject(
        "INJECT_NAN_G5_LEN",
        &|x| x.g5_len_ndcg10 = Some(f64::NAN),
        "MISSING_OR_NONFINITE_METRIC:g5_len_ndcg10",
    );

    let passed_checks = cases.iter().filter(|c| c.1).count();
    let total_checks = cases.len();
    FailureInjectionReport {
        total_checks,
        passed_checks,
        all_passed: passed_checks == total_checks,
        cases,
    }
}
