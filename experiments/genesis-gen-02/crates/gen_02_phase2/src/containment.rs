//! Phase 2 Selection-Time Information Containment & Arm-Scoped Fail-Closed Auditor.
//!
//! Enforces strict physical split containment BEFORE Round 1:
//! - OPT-DEV-ORD sees ONLY `ordinary_dev_v02` (+ common non-selection sentinels/unobs).
//! - OPT-DEV-POOLED & OPT-GEN see ONLY `ordinary_dev_v02 U transfer_dev_v02` (+ common non-selection sentinels/unobs).
//! - Diagnostic `diagnostic_ge_v02` (`G-E`) is PHYSICALLY FORBIDDEN during all selection trajectories.
//! - Distinguishes `NotApplicableInArmScope` (valid only where arm spec declares inapplicable) from
//!   `Missing` (always fails closed).

use anyhow::{bail, ensure, Result};
use serde::Serialize;

use crate::pack_eval::AtlasPacket;

pub const FROZEN_GEN00_ORD_INDEX_BYTES: usize = 266_200;
pub const FROZEN_GEN00_TX_INDEX_BYTES: usize = 656_940;
pub const FROZEN_GEN00_GE_INDEX_BYTES: usize = 1_120_847;
pub const ABSOLUTE_P95_CEILING_US: f64 = 88.8;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
pub enum ArmKind {
    OptDevOrd,
    OptDevPooled,
    OptGen,
}

impl ArmKind {
    pub fn name(&self) -> &'static str {
        match self {
            ArmKind::OptDevOrd => "OPT-DEV-ORD",
            ArmKind::OptDevPooled => "OPT-DEV-POOLED",
            ArmKind::OptGen => "OPT-GEN",
        }
    }

    pub fn requires_tx_floors(&self) -> bool {
        matches!(self, ArmKind::OptDevPooled | ArmKind::OptGen)
    }
}

/// Strictly distinguishes missing required endpoints from endpoints legitimately inapplicable in an arm's authorized scope.
#[derive(Clone, Copy, Debug, PartialEq, Serialize)]
pub enum ScopedEndpoint<T> {
    Present(T),
    NotApplicableInArmScope,
    Missing,
}

#[derive(Clone, Debug, Serialize)]
pub struct ArmAncestorReference {
    pub g_a_comp: f64,
    pub g_a_ndcg10: f64,
    pub g4_slot_foil_rate: Option<f64>,
    pub g5_len_slot_foil_rate: f64,
    pub ord_index_bytes: usize,
    pub tx_index_bytes: Option<usize>,
    pub p95_ceiling_us: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct ArmAuditInputs {
    pub arm: ArmKind,
    pub candidate_id: String,
    // TX-active (NotApplicableInArmScope for OPT-DEV-ORD ONLY; Required Present for POOLED & GEN)
    pub g2_adjacent_both_top1: ScopedEndpoint<f64>,
    pub g2_nonadj_both_top1: ScopedEndpoint<f64>,
    pub g2_clause_cond_both_top1: ScopedEndpoint<f64>,
    pub g2_negation_scope_both_top1: ScopedEndpoint<f64>,
    pub tx_sens_pairs_checked: ScopedEndpoint<usize>,
    pub g4_comp: ScopedEndpoint<f64>,
    pub g4_ndcg10: ScopedEndpoint<f64>,
    pub g4_slot_foil_rate: ScopedEndpoint<f64>,
    pub index_bytes_tx: ScopedEndpoint<usize>,
    // ORD-active (Required Present for ALL arms)
    pub g1_ident_ord_comp: ScopedEndpoint<f64>,
    pub g1_ident_ord_ndcg10: ScopedEndpoint<f64>,
    pub g5_len_comp: ScopedEndpoint<f64>,
    pub g5_len_ndcg10: ScopedEndpoint<f64>,
    pub g5_len_slot_foil_rate: ScopedEndpoint<f64>,
    pub invariance_flip_rate: ScopedEndpoint<f64>,
    pub g6_explicit_comp: ScopedEndpoint<f64>,
    pub g6_explicit_ndcg10: ScopedEndpoint<f64>,
    pub g_a_comp: ScopedEndpoint<f64>,
    pub g_a_ndcg10: ScopedEndpoint<f64>,
    pub index_bytes_ord: ScopedEndpoint<usize>,
    // Post-freeze G-E (MUST be NotApplicableInArmScope during ALL selection steps!)
    pub index_bytes_ge_selection: ScopedEndpoint<usize>,
    // Common non-selection integrity + runtime ceilings
    pub sentinels_hard_ok: ScopedEndpoint<bool>,
    pub unobservable_comp_rate: ScopedEndpoint<f64>,
    pub determinism_ok: ScopedEndpoint<bool>,
    pub funnel_conservation_ok: ScopedEndpoint<bool>,
    pub warm_alloc_grew_count: ScopedEndpoint<usize>,
    pub dense_p95_us: ScopedEndpoint<f64>,
}

#[derive(Clone, Debug, Serialize)]
pub struct ArmEligibilityDecision {
    pub eligible: bool,
    pub structural_ok: bool,
    pub semantic_ok: bool,
    pub integrity_ok: bool,
    pub resource_ok: bool,
    pub containment_ok: bool,
    pub failures: Vec<String>,
}

/// Validates packet slice isolation BEFORE evaluating a single query during selection.
pub fn validate_selection_packets(
    arm: ArmKind,
    selection_packets: &[(&str, &AtlasPacket)],
) -> Result<()> {
    let mut has_ord = false;
    let mut has_tx = false;
    let mut tx_sens_pairs = hashbrown::HashSet::new();

    for &(split_label, pkt) in selection_packets {
        if split_label == "diagnostic_ge_v02" || pkt.queries.iter().any(|q| q.novelty_tier == "G-E")
        {
            bail!(
                "ISOLATION_VIOLATION:diagnostic_ge_v02_leaked_into_selection({})",
                arm.name()
            );
        }
        match split_label {
            "ordinary_dev_v02" => has_ord = true,
            "transfer_dev_v02" => {
                if !arm.requires_tx_floors() {
                    bail!("ISOLATION_VIOLATION:transfer_dev_v02_leaked_into_OPT_DEV_ORD");
                }
                has_tx = true;
                for q in &pkt.queries {
                    if q.pair_contrast_type.as_deref() == Some("true_bag_identical") {
                        if let Some(pg) = &q.pair_group_id {
                            tx_sens_pairs.insert(pg.clone());
                        }
                    }
                }
            }
            other => bail!("UNEXPECTED_SELECTION_SPLIT:{other}"),
        }
    }

    ensure!(has_ord, "MISSING_AUTHORIZED_SPLIT:ordinary_dev_v02");
    if arm.requires_tx_floors() {
        ensure!(has_tx, "MISSING_AUTHORIZED_SPLIT:transfer_dev_v02");
        ensure!(
            tx_sens_pairs.len() == 20,
            "TX_SENSITIVITY_PAIR_COUNT_MISMATCH: expected 20 pairs (40 queries), got {}",
            tx_sens_pairs.len()
        );
    }
    Ok(())
}

fn require_present_f64(
    ep: ScopedEndpoint<f64>,
    name: &str,
    fails: &mut Vec<String>,
) -> Option<f64> {
    match ep {
        ScopedEndpoint::Present(v) if v.is_finite() => Some(v),
        ScopedEndpoint::Present(_) => {
            fails.push(format!("NONFINITE_METRIC:{name}"));
            None
        }
        ScopedEndpoint::NotApplicableInArmScope => {
            fails.push(format!("SCOPE_VIOLATION_UNEXPECTED_NA:{name}"));
            None
        }
        ScopedEndpoint::Missing => {
            fails.push(format!("MISSING_REQUIRED_METRIC:{name}"));
            None
        }
    }
}

fn require_tx_f64(
    arm: ArmKind,
    ep: ScopedEndpoint<f64>,
    name: &str,
    fails: &mut Vec<String>,
    cont_fails: &mut Vec<String>,
) -> Option<f64> {
    if !arm.requires_tx_floors() {
        match ep {
            ScopedEndpoint::NotApplicableInArmScope => None,
            ScopedEndpoint::Present(_) => {
                cont_fails.push(format!("CONTAINMENT_LEAK_TX_PRESENT_IN_ORD:{name}"));
                None
            }
            ScopedEndpoint::Missing => {
                cont_fails.push(format!("INVALID_MISSING_INSTEAD_OF_NA:{name}"));
                None
            }
        }
    } else {
        require_present_f64(ep, name, fails)
    }
}

pub fn audit_arm_scoped(
    inp: &ArmAuditInputs,
    anc: &ArmAncestorReference,
) -> ArmEligibilityDecision {
    let mut struct_fails = Vec::new();
    let mut sem_fails = Vec::new();
    let mut int_fails = Vec::new();
    let mut res_fails = Vec::new();
    let mut cont_fails = Vec::new();

    // Containment check: G-E MUST remain NotApplicableInArmScope during selection!
    if !matches!(
        inp.index_bytes_ge_selection,
        ScopedEndpoint::NotApplicableInArmScope
    ) {
        cont_fails.push("CONTAINMENT_LEAK_GE_ACTIVE_IN_SELECTION".to_string());
    }

    // TX-scoped structural + G4 floors (strictly NotApplicableInArmScope in OPT-DEV-ORD; strictly checked in POOLED & GEN)
    if let Some(v) = require_tx_f64(
        inp.arm,
        inp.g2_adjacent_both_top1,
        "g2_adjacent_both_top1",
        &mut struct_fails,
        &mut cont_fails,
    ) {
        if v < 1.0 - 1e-9 {
            struct_fails.push(format!("STRUCT_G2_ADJACENT:{v:.4}<1.0000"));
        }
    }
    if let Some(v) = require_tx_f64(
        inp.arm,
        inp.g2_nonadj_both_top1,
        "g2_nonadj_both_top1",
        &mut struct_fails,
        &mut cont_fails,
    ) {
        if v < 0.9375 - 1e-9 {
            struct_fails.push(format!("STRUCT_G2_NONADJ:{v:.4}<0.9375"));
        }
    }
    if let Some(v) = require_tx_f64(
        inp.arm,
        inp.g2_clause_cond_both_top1,
        "g2_clause_cond_both_top1",
        &mut struct_fails,
        &mut cont_fails,
    ) {
        if v < 1.0 - 1e-9 {
            struct_fails.push(format!("STRUCT_G2_CLAUSE_COND:{v:.4}<1.0000"));
        }
    }
    if let Some(v) = require_tx_f64(
        inp.arm,
        inp.g2_negation_scope_both_top1,
        "g2_negation_scope_both_top1",
        &mut struct_fails,
        &mut cont_fails,
    ) {
        if v < 1.0 - 1e-9 {
            struct_fails.push(format!("STRUCT_G2_NEGATION_SCOPE:{v:.4}<1.0000"));
        }
    }
    if inp.arm.requires_tx_floors() {
        match inp.tx_sens_pairs_checked {
            ScopedEndpoint::Present(20) => {}
            ScopedEndpoint::Present(n) => struct_fails.push(format!("TX_SENS_PAIRS:{n}!=20")),
            _ => struct_fails.push("MISSING_REQUIRED_METRIC:tx_sens_pairs_checked".to_string()),
        }
    } else if !matches!(
        inp.tx_sens_pairs_checked,
        ScopedEndpoint::NotApplicableInArmScope
    ) {
        cont_fails.push("CONTAINMENT_LEAK_TX_PAIRS_IN_ORD".to_string());
    }

    if let Some(v) = require_tx_f64(
        inp.arm,
        inp.g4_comp,
        "g4_comp",
        &mut sem_fails,
        &mut cont_fails,
    ) {
        if v < 0.975 - 1e-9 {
            sem_fails.push(format!("SEM_G4_COMP:{v:.4}<0.9750"));
        }
    }
    if let Some(v) = require_tx_f64(
        inp.arm,
        inp.g4_ndcg10,
        "g4_ndcg10",
        &mut sem_fails,
        &mut cont_fails,
    ) {
        if v < 0.975 - 1e-9 {
            sem_fails.push(format!("SEM_G4_NDCG10:{v:.4}<0.9750"));
        }
    }
    if let Some(v) = require_tx_f64(
        inp.arm,
        inp.g4_slot_foil_rate,
        "g4_slot_foil_rate",
        &mut sem_fails,
        &mut cont_fails,
    ) {
        if let Some(anc_g4) = anc.g4_slot_foil_rate {
            if v > anc_g4 + 0.05 + 1e-9 {
                sem_fails.push(format!("SEM_G4_FOIL_SPIKE:{v:.4}>{:.4}", anc_g4 + 0.05));
            }
        } else {
            cont_fails.push("MISSING_TX_ANCESTOR_G4_REF".to_string());
        }
    }
    if inp.arm.requires_tx_floors() {
        match inp.index_bytes_tx {
            ScopedEndpoint::Present(b) => {
                let cap = anc
                    .tx_index_bytes
                    .unwrap_or(FROZEN_GEN00_TX_INDEX_BYTES)
                    .saturating_mul(2);
                if b > cap {
                    res_fails.push(format!("RES_INDEX_TX:{b}>{cap}"));
                }
            }
            ScopedEndpoint::NotApplicableInArmScope => {
                res_fails.push("SCOPE_VIOLATION_UNEXPECTED_NA:index_bytes_tx".to_string())
            }
            ScopedEndpoint::Missing => {
                res_fails.push("MISSING_REQUIRED_METRIC:index_bytes_tx".to_string())
            }
        }
    } else if !matches!(inp.index_bytes_tx, ScopedEndpoint::NotApplicableInArmScope) {
        cont_fails.push("CONTAINMENT_LEAK_TX_BYTES_IN_ORD".to_string());
    }

    // ORD-active floors (required in ALL 3 arms)
    if let Some(v) = require_present_f64(
        inp.invariance_flip_rate,
        "invariance_flip_rate",
        &mut struct_fails,
    ) {
        if v > 1e-9 {
            struct_fails.push(format!("STRUCT_INVARIANCE_FLIP:{v:.4}>0.0000"));
        }
    }
    if let Some(v) = require_present_f64(inp.g1_ident_ord_comp, "g1_ident_ord_comp", &mut sem_fails)
    {
        if v < 1.0 - 1e-9 {
            sem_fails.push(format!("SEM_G1_IDENT_COMP:{v:.4}<1.0000"));
        }
    }
    if let Some(v) = require_present_f64(
        inp.g1_ident_ord_ndcg10,
        "g1_ident_ord_ndcg10",
        &mut sem_fails,
    ) {
        if v < 0.95 - 1e-9 {
            sem_fails.push(format!("SEM_G1_IDENT_NDCG10:{v:.4}<0.9500"));
        }
    }
    if let Some(v) = require_present_f64(inp.g5_len_comp, "g5_len_comp", &mut sem_fails) {
        if v < 0.9375 - 1e-9 {
            sem_fails.push(format!("SEM_G5_LEN_COMP:{v:.4}<0.9375"));
        }
    }
    if let Some(v) = require_present_f64(inp.g5_len_ndcg10, "g5_len_ndcg10", &mut sem_fails) {
        if v < 0.90 - 1e-9 {
            sem_fails.push(format!("SEM_G5_LEN_NDCG10:{v:.4}<0.9000"));
        }
    }
    if let Some(v) = require_present_f64(
        inp.g5_len_slot_foil_rate,
        "g5_len_slot_foil_rate",
        &mut sem_fails,
    ) {
        if v > anc.g5_len_slot_foil_rate + 0.05 + 1e-9 {
            sem_fails.push(format!(
                "SEM_G5_LEN_FOIL_SPIKE:{v:.4}>{:.4}",
                anc.g5_len_slot_foil_rate + 0.05
            ));
        }
    }
    if let Some(v) = require_present_f64(inp.g6_explicit_comp, "g6_explicit_comp", &mut sem_fails) {
        if v < 1.0 - 1e-9 {
            sem_fails.push(format!("SEM_G6_EXPLICIT_COMP:{v:.4}<1.0000"));
        }
    }
    if let Some(v) =
        require_present_f64(inp.g6_explicit_ndcg10, "g6_explicit_ndcg10", &mut sem_fails)
    {
        if v < 0.95 - 1e-9 {
            sem_fails.push(format!("SEM_G6_EXPLICIT_NDCG10:{v:.4}<0.9500"));
        }
    }
    if let Some(v) = require_present_f64(inp.g_a_comp, "g_a_comp", &mut sem_fails) {
        if v < anc.g_a_comp - 0.015 - 1e-9 {
            sem_fails.push(format!("SEM_G_A_COMP_REGRESS:{v:.4}"));
        }
    }
    if let Some(v) = require_present_f64(inp.g_a_ndcg10, "g_a_ndcg10", &mut sem_fails) {
        if v < anc.g_a_ndcg10 - 0.015 - 1e-9 {
            sem_fails.push(format!("SEM_G_A_NDCG10_REGRESS:{v:.4}"));
        }
    }

    // Integrity + Resources
    match inp.sentinels_hard_ok {
        ScopedEndpoint::Present(true) => {}
        ScopedEndpoint::Present(false) => int_fails.push("INT_HARD_SENTINEL_FAIL".to_string()),
        _ => int_fails.push("MISSING_REQUIRED_METRIC:sentinels_hard_ok".to_string()),
    }
    if let Some(v) = require_present_f64(
        inp.unobservable_comp_rate,
        "unobservable_comp_rate",
        &mut int_fails,
    ) {
        if v > 1e-9 {
            int_fails.push(format!("INT_UNOBSERVABLE_NONZERO:{v:.4}"));
        }
    }
    match inp.determinism_ok {
        ScopedEndpoint::Present(true) => {}
        ScopedEndpoint::Present(false) => int_fails.push("INT_NONDETERMINISTIC".to_string()),
        _ => int_fails.push("MISSING_REQUIRED_METRIC:determinism_ok".to_string()),
    }
    match inp.funnel_conservation_ok {
        ScopedEndpoint::Present(true) => {}
        ScopedEndpoint::Present(false) => {
            int_fails.push("INT_FUNNEL_CONSERVATION_FAIL".to_string())
        }
        _ => int_fails.push("MISSING_REQUIRED_METRIC:funnel_conservation_ok".to_string()),
    }
    match inp.warm_alloc_grew_count {
        ScopedEndpoint::Present(0) => {}
        ScopedEndpoint::Present(w) => res_fails.push(format!("RES_WARM_ALLOC_GREW:{w}>0")),
        _ => res_fails.push("MISSING_REQUIRED_METRIC:warm_alloc_grew_count".to_string()),
    }
    match inp.index_bytes_ord {
        ScopedEndpoint::Present(b) => {
            let cap = anc.ord_index_bytes.saturating_mul(2);
            if b > cap {
                res_fails.push(format!("RES_INDEX_ORD:{b}>{cap}"));
            }
        }
        _ => res_fails.push("MISSING_REQUIRED_METRIC:index_bytes_ord".to_string()),
    }
    if let Some(p95) = require_present_f64(inp.dense_p95_us, "dense_p95_us", &mut res_fails) {
        if p95 > anc.p95_ceiling_us + 1e-9 {
            res_fails.push(format!(
                "RES_P95_EXCEEDS_CEILING:{p95:.2}us>{:.2}us",
                anc.p95_ceiling_us
            ));
        }
    }

    let structural_ok = struct_fails.is_empty();
    let semantic_ok = sem_fails.is_empty();
    let integrity_ok = int_fails.is_empty();
    let resource_ok = res_fails.is_empty();
    let containment_ok = cont_fails.is_empty();
    let mut failures = Vec::new();
    failures.extend(cont_fails);
    failures.extend(struct_fails);
    failures.extend(sem_fails);
    failures.extend(int_fails);
    failures.extend(res_fails);

    ArmEligibilityDecision {
        eligible: failures.is_empty(),
        structural_ok,
        semantic_ok,
        integrity_ok,
        resource_ok,
        containment_ok,
        failures,
    }
}

#[derive(Clone, Debug, Serialize)]
pub struct ContainmentVerificationReport {
    pub total_checks: usize,
    pub passed_checks: usize,
    pub all_passed: bool,
    pub checks: Vec<(String, bool, String)>,
}

pub fn verify_split_containment_before_round_1(
    ord_pkt: &AtlasPacket,
    tx_pkt: &AtlasPacket,
    ge_pkt: &AtlasPacket,
) -> ContainmentVerificationReport {
    let mut checks = Vec::new();

    // 1. Packet split guards
    let c_ge_in_ord = validate_selection_packets(
        ArmKind::OptDevOrd,
        &[("ordinary_dev_v02", ord_pkt), ("diagnostic_ge_v02", ge_pkt)],
    );
    checks.push((
        "REJECT_GE_IN_OPT_DEV_ORD".to_string(),
        c_ge_in_ord.is_err(),
        format!("{:?}", c_ge_in_ord.err().map(|e| e.to_string())),
    ));
    let c_ge_in_pooled = validate_selection_packets(
        ArmKind::OptDevPooled,
        &[
            ("ordinary_dev_v02", ord_pkt),
            ("transfer_dev_v02", tx_pkt),
            ("diagnostic_ge_v02", ge_pkt),
        ],
    );
    checks.push((
        "REJECT_GE_IN_OPT_DEV_POOLED".to_string(),
        c_ge_in_pooled.is_err(),
        format!("{:?}", c_ge_in_pooled.err().map(|e| e.to_string())),
    ));
    let c_ge_in_gen = validate_selection_packets(
        ArmKind::OptGen,
        &[
            ("ordinary_dev_v02", ord_pkt),
            ("transfer_dev_v02", tx_pkt),
            ("diagnostic_ge_v02", ge_pkt),
        ],
    );
    checks.push((
        "REJECT_GE_IN_OPT_GEN".to_string(),
        c_ge_in_gen.is_err(),
        format!("{:?}", c_ge_in_gen.err().map(|e| e.to_string())),
    ));
    let c_tx_in_ord = validate_selection_packets(
        ArmKind::OptDevOrd,
        &[("ordinary_dev_v02", ord_pkt), ("transfer_dev_v02", tx_pkt)],
    );
    checks.push((
        "REJECT_TX_IN_OPT_DEV_ORD".to_string(),
        c_tx_in_ord.is_err(),
        format!("{:?}", c_tx_in_ord.err().map(|e| e.to_string())),
    ));
    let c_ord_clean =
        validate_selection_packets(ArmKind::OptDevOrd, &[("ordinary_dev_v02", ord_pkt)]);
    checks.push((
        "ALLOW_CLEAN_ORD_IN_OPT_DEV_ORD".to_string(),
        c_ord_clean.is_ok(),
        "OK".to_string(),
    ));
    let c_pooled_clean = validate_selection_packets(
        ArmKind::OptDevPooled,
        &[("ordinary_dev_v02", ord_pkt), ("transfer_dev_v02", tx_pkt)],
    );
    checks.push((
        "ALLOW_CLEAN_ORD_TX_IN_OPT_DEV_POOLED".to_string(),
        c_pooled_clean.is_ok(),
        "OK".to_string(),
    ));
    let c_gen_clean = validate_selection_packets(
        ArmKind::OptGen,
        &[("ordinary_dev_v02", ord_pkt), ("transfer_dev_v02", tx_pkt)],
    );
    checks.push((
        "ALLOW_CLEAN_ORD_TX_IN_OPT_GEN_20PAIRS".to_string(),
        c_gen_clean.is_ok(),
        "OK".to_string(),
    ));

    // 2. Endpoint Scope + Fail-Closed Missing Tests
    let anc_ord = ArmAncestorReference {
        g_a_comp: 1.0,
        g_a_ndcg10: 0.9416,
        g4_slot_foil_rate: None,
        g5_len_slot_foil_rate: 0.75,
        ord_index_bytes: FROZEN_GEN00_ORD_INDEX_BYTES,
        tx_index_bytes: None,
        p95_ceiling_us: ABSOLUTE_P95_CEILING_US,
    };
    let ord_valid_inp = ArmAuditInputs {
        arm: ArmKind::OptDevOrd,
        candidate_id: "A0".to_string(),
        g2_adjacent_both_top1: ScopedEndpoint::NotApplicableInArmScope,
        g2_nonadj_both_top1: ScopedEndpoint::NotApplicableInArmScope,
        g2_clause_cond_both_top1: ScopedEndpoint::NotApplicableInArmScope,
        g2_negation_scope_both_top1: ScopedEndpoint::NotApplicableInArmScope,
        tx_sens_pairs_checked: ScopedEndpoint::NotApplicableInArmScope,
        g4_comp: ScopedEndpoint::NotApplicableInArmScope,
        g4_ndcg10: ScopedEndpoint::NotApplicableInArmScope,
        g4_slot_foil_rate: ScopedEndpoint::NotApplicableInArmScope,
        index_bytes_tx: ScopedEndpoint::NotApplicableInArmScope,
        g1_ident_ord_comp: ScopedEndpoint::Present(1.0),
        g1_ident_ord_ndcg10: ScopedEndpoint::Present(1.0),
        g5_len_comp: ScopedEndpoint::Present(1.0),
        g5_len_ndcg10: ScopedEndpoint::Present(1.0),
        g5_len_slot_foil_rate: ScopedEndpoint::Present(0.75),
        invariance_flip_rate: ScopedEndpoint::Present(0.0),
        g6_explicit_comp: ScopedEndpoint::Present(1.0),
        g6_explicit_ndcg10: ScopedEndpoint::Present(1.0),
        g_a_comp: ScopedEndpoint::Present(1.0),
        g_a_ndcg10: ScopedEndpoint::Present(0.9416),
        index_bytes_ord: ScopedEndpoint::Present(FROZEN_GEN00_ORD_INDEX_BYTES),
        index_bytes_ge_selection: ScopedEndpoint::NotApplicableInArmScope,
        sentinels_hard_ok: ScopedEndpoint::Present(true),
        unobservable_comp_rate: ScopedEndpoint::Present(0.0),
        determinism_ok: ScopedEndpoint::Present(true),
        funnel_conservation_ok: ScopedEndpoint::Present(true),
        warm_alloc_grew_count: ScopedEndpoint::Present(0),
        dense_p95_us: ScopedEndpoint::Present(25.2),
    };
    let d_ord = audit_arm_scoped(&ord_valid_inp, &anc_ord);
    checks.push((
        "ORD_PASSES_WITH_TX_NOT_APPLICABLE".to_string(),
        d_ord.eligible,
        format!("{:?}", d_ord.failures),
    ));

    // Inject TX leak into ORD endpoint
    let mut ord_tx_leak = ord_valid_inp.clone();
    ord_tx_leak.g2_adjacent_both_top1 = ScopedEndpoint::Present(1.0);
    let d_leak = audit_arm_scoped(&ord_tx_leak, &anc_ord);
    checks.push((
        "REJECT_TX_ENDPOINT_LEAKED_INTO_ORD".to_string(),
        !d_leak.eligible && !d_leak.containment_ok,
        format!("{:?}", d_leak.failures),
    ));

    // Inject G-E leak into selection
    let mut ge_leak = ord_valid_inp.clone();
    ge_leak.index_bytes_ge_selection = ScopedEndpoint::Present(FROZEN_GEN00_GE_INDEX_BYTES);
    let d_ge = audit_arm_scoped(&ge_leak, &anc_ord);
    checks.push((
        "REJECT_GE_ENDPOINT_LEAKED_INTO_SELECTION".to_string(),
        !d_ge.eligible && !d_ge.containment_ok,
        format!("{:?}", d_ge.failures),
    ));

    // Inject NotApplicable into OPT-DEV-POOLED -> MUST FAIL SCOPE_VIOLATION!
    let mut pooled_na = ord_valid_inp.clone();
    pooled_na.arm = ArmKind::OptDevPooled;
    let anc_tx = ArmAncestorReference {
        g4_slot_foil_rate: Some(0.15),
        tx_index_bytes: Some(FROZEN_GEN00_TX_INDEX_BYTES),
        ..anc_ord
    };
    let d_pna = audit_arm_scoped(&pooled_na, &anc_tx);
    checks.push((
        "REJECT_NA_FOR_ACTIVE_TX_IN_POOLED".to_string(),
        !d_pna.eligible,
        format!("{:?}", d_pna.failures),
    ));

    // Inject Missing ORD required metric -> MUST FAIL CLOSED!
    let mut miss = ord_valid_inp.clone();
    miss.g5_len_comp = ScopedEndpoint::Missing;
    let d_miss = audit_arm_scoped(&miss, &anc_ord);
    checks.push((
        "REJECT_MISSING_ACTIVE_METRIC_FAIL_CLOSED".to_string(),
        !d_miss.eligible,
        format!("{:?}", d_miss.failures),
    ));

    let passed = checks.iter().filter(|c| c.1).count();
    let total = checks.len();
    ContainmentVerificationReport {
        total_checks: total,
        passed_checks: passed,
        all_passed: passed == total,
        checks,
    }
}
