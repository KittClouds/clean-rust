//! B2-B: Document-local situational memory lifecycle & target-blind firewall boundary.
//!
//! Enforces:
//! 1. `generation_id` + `generation_sha256` binding against frozen `DVRVGEN2`.
//! 2. Explicit 7-stage bounded lifecycle:
//!    `CREATE_DOCUMENT_STATE` -> `ACQUIRE_FROZEN_OBSERVATIONS` -> `READ_ELIGIBLE_WITNESSES` (`&self`) ->
//!    `EXERCISE_SITUATIONAL_CORRECTION` (`&self`) -> `WRITE_ELIGIBLE_FROZEN_WITNESS` (`&mut self`) ->
//!    `UPDATE_SCOPE` -> `RESET_OR_RELEASE`.
//! 3. Verified `&mut`-free / zero-mutation reads on `READ_ELIGIBLE_WITNESSES`.
//! 4. Mandatory anti-self-reinforcing invariant: ONLY frozen Pass-1 `OperationalCandidate`
//!    observations enter the witness register; corrected scores NEVER re-enter memory;
//!    target self & overlapping spans are strictly excluded from witness sets.
//! 5. Complete zero cross-document leakage via `RESET_OR_RELEASE`.

use std::fmt;

use crate::acquisition::{
    acquire_operational_relationships, acquire_witness_relationships_fast, AcquisitionReport,
    OperationalCandidate, OperationalDocument, OperationalRelationship,
};
use crate::corpus_synth::EntityClass;
use crate::diagnostics::{
    AdmissionDecision, BoundaryDecision, DeferralPolicy as DiagDeferralPolicy, DiagnosticAllHeads,
    DiagnosticCandidateRecord,
};
use crate::eligibility::{
    compute_candidate_delta, finalize_post_correction_decisions, CandidateCorrectionDelta,
    EligibilityConfig, PostCorrectionCandidate, SelectivePolicy,
};
use crate::exact_register::{
    ExactWitnessRegister, ExecutionMode, RegisterConfig, RegisterMemoryAccounting, WitnessReadBundle,
};
use crate::frontier_and_eval::RidgeSystem;
use crate::head_abi::ComposedCapsule;
use crate::kernel::{KernelTables, SharedDocBaseUnaryCache};
use crate::recognition::ExactFrontendWorkspace;
use crate::regime::{evaluate_regime_hook, ObservableRegimeTelemetry, RegimeModulation, RegimePolicy};

pub const PINNED_DVRVGEN2_GENERATION_ID: &str = "DVRVGEN2";
pub const PINNED_DVRVGEN2_SHA256: &str =
    "91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb";

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum MemoryLifecycleOp {
    CreateDocumentState,
    AcquireFrozenObservations,
    ReadEligibleWitnesses,
    ExerciseSituationalCorrection,
    WriteEligibleFrozenWitness,
    UpdateScope,
    ResetOrRelease,
}

impl MemoryLifecycleOp {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::CreateDocumentState => "CREATE_DOCUMENT_STATE",
            Self::AcquireFrozenObservations => "ACQUIRE_FROZEN_OBSERVATIONS",
            Self::ReadEligibleWitnesses => "READ_ELIGIBLE_WITNESSES",
            Self::ExerciseSituationalCorrection => "EXERCISE_SITUATIONAL_CORRECTION",
            Self::WriteEligibleFrozenWitness => "WRITE_ELIGIBLE_FROZEN_WITNESS",
            Self::UpdateScope => "UPDATE_SCOPE",
            Self::ResetOrRelease => "RESET_OR_RELEASE",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum LifecycleViolation {
    GenerationMismatch {
        expected_id: String,
        actual_id: String,
        expected_sha256: String,
        actual_sha256: String,
    },
    ZeroEvidenceInvariantViolated {
        cand_idx: usize,
    },
    SelfOrOverlapWitnessLeak {
        target_cand_idx: usize,
        witness_cand_idx: usize,
    },
    CausalOrderingViolation {
        target_cand_idx: usize,
        witness_cand_idx: usize,
    },
    CrossDocumentLeakageOnRelease {
        remaining_keys: usize,
        remaining_witnesses: usize,
    },
}

impl fmt::Display for LifecycleViolation {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::GenerationMismatch {
                expected_id,
                actual_id,
                expected_sha256,
                actual_sha256,
            } => write!(
                f,
                "DVRVGEN2 generation mismatch: expected ({expected_id}, {expected_sha256}), got ({actual_id}, {actual_sha256})"
            ),
            Self::ZeroEvidenceInvariantViolated { cand_idx } => {
                write!(f, "zero-evidence invariant violated at cand_idx={cand_idx}")
            }
            Self::SelfOrOverlapWitnessLeak {
                target_cand_idx,
                witness_cand_idx,
            } => write!(
                f,
                "anti-self-reinforcement violated: target={target_cand_idx} received witness={witness_cand_idx}"
            ),
            Self::CausalOrderingViolation {
                target_cand_idx,
                witness_cand_idx,
            } => write!(
                f,
                "causal ordering violated: target={target_cand_idx} read future witness={witness_cand_idx}"
            ),
            Self::CrossDocumentLeakageOnRelease {
                remaining_keys,
                remaining_witnesses,
            } => write!(
                f,
                "cross-document leakage after release: keys={remaining_keys}, witnesses={remaining_witnesses}"
            ),
        }
    }
}

impl std::error::Error for LifecycleViolation {}

#[derive(Clone, Debug, Default)]
pub struct LifecycleOpCounts {
    pub create_document_state: usize,
    pub acquire_frozen_observations: usize,
    pub read_eligible_witnesses: usize,
    pub exercise_situational_correction: usize,
    pub write_eligible_frozen_witness: usize,
    pub update_scope: usize,
    pub reset_or_release: usize,
}

#[derive(Clone, Debug)]
pub struct LifecycleSessionReceipt {
    pub doc_id: String,
    pub generation_id_verified: bool,
    pub read_zero_mutation_verified: bool,
    pub anti_self_reinforcing_verified: bool,
    pub zero_evidence_invariant_verified: bool,
    pub zero_cross_doc_leakage_verified: bool,
    pub op_counts: LifecycleOpCounts,
    pub peak_accounting: RegisterMemoryAccounting,
    pub post_release_accounting: RegisterMemoryAccounting,
    pub acq_report: AcquisitionReport,
    pub regime_telemetry: ObservableRegimeTelemetry,
    pub regime_modulation: RegimeModulation,
}

/// Complete execution output of one document through the bounded memory lifecycle.
#[derive(Clone, Debug)]
pub struct DocumentLifecycleOutput {
    pub doc_id: String,
    pub post_candidates: Vec<PostCorrectionCandidate>,
    pub relationships: Vec<OperationalRelationship>,
    pub receipt: LifecycleSessionReceipt,
}

/// Bounded document-local situational memory session (`Stage B2-B`).
pub struct DocumentMemorySession {
    doc_id: String,
    register: ExactWitnessRegister,
    relationships: Vec<OperationalRelationship>,
    acq_report: AcquisitionReport,
    current_sentence: u32,
    current_paragraph: u32,
    current_section: u32,
    op_counts: LifecycleOpCounts,
    anti_self_reinforcing_verified: bool,
    read_zero_mutation_verified: bool,
}

impl DocumentMemorySession {
    /// Step 1: `CREATE_DOCUMENT_STATE` with fail-closed `DVRVGEN2` generation binding check.
    pub fn create_document_state(
        doc: &OperationalDocument,
        reg_cfg: RegisterConfig,
        expected_gen_id: &str,
        expected_gen_sha256: &str,
    ) -> Result<Self, LifecycleViolation> {
        if doc.generation_id != expected_gen_id || doc.generation_sha256 != expected_gen_sha256 {
            return Err(LifecycleViolation::GenerationMismatch {
                expected_id: expected_gen_id.to_string(),
                actual_id: doc.generation_id.clone(),
                expected_sha256: expected_gen_sha256.to_string(),
                actual_sha256: doc.generation_sha256.clone(),
            });
        }
        let mut op_counts = LifecycleOpCounts::default();
        op_counts.create_document_state = 1;
        Ok(Self {
            doc_id: doc.doc_id.clone(),
            register: ExactWitnessRegister::new(reg_cfg),
            relationships: Vec::new(),
            acq_report: AcquisitionReport::default(),
            current_sentence: 0,
            current_paragraph: 0,
            current_section: 0,
            op_counts,
            anti_self_reinforcing_verified: true,
            read_zero_mutation_verified: true,
        })
    }

    /// Step 2: `ACQUIRE_FROZEN_OBSERVATIONS` (target-blind `AQ0..AQ7` over frozen Pass-1 candidates).
    pub fn acquire_frozen_observations(&mut self, doc: &OperationalDocument) {
        let (rels, report) = acquire_operational_relationships(doc, &self.register.cfg.acq_cfg);
        self.register.load_relationships(&rels);
        self.relationships = rels;
        self.acq_report = report;
        self.op_counts.acquire_frozen_observations += 1;
    }

    /// Fast Step 2 for operational execution (prunes `AQ4` & ineligible `src` candidates identically, moves `rels` without double-cloning).
    pub fn acquire_frozen_observations_fast(
        &mut self,
        doc: &OperationalDocument,
        include_rejected_targets: bool,
    ) {
        let (rels, report) = acquire_witness_relationships_fast(
            doc,
            &self.register.cfg.acq_cfg,
            self.register.cfg.min_witness_q,
            include_rejected_targets,
        );
        self.register.load_relationships_move(rels);
        self.acq_report = report;
        self.op_counts.acquire_frozen_observations += 1;
    }

    /// Step 3: `READ_ELIGIBLE_WITNESSES` (`&self` immutable — verified zero mutation on reads!).
    pub fn read_eligible_witnesses(
        &self,
        target: &OperationalCandidate,
    ) -> Result<WitnessReadBundle, LifecycleViolation> {
        let bundle = self.register.read_eligible_witnesses(target);
        for rw in &bundle.witnesses {
            if rw.witness.cand_idx == target.cand_idx
                || rw.witness.overlaps_span(target.start_byte, target.end_byte)
            {
                return Err(LifecycleViolation::SelfOrOverlapWitnessLeak {
                    target_cand_idx: target.cand_idx,
                    witness_cand_idx: rw.witness.cand_idx,
                });
            }
            if self.register.cfg.mode == ExecutionMode::CausalPrefixOnly
                && rw.witness.end_byte > target.start_byte
            {
                return Err(LifecycleViolation::CausalOrderingViolation {
                    target_cand_idx: target.cand_idx,
                    witness_cand_idx: rw.witness.cand_idx,
                });
            }
        }
        Ok(bundle)
    }

    /// Step 4: `EXERCISE_SITUATIONAL_CORRECTION` (`&self` immutable wrt memory register).
    pub fn exercise_situational_correction(
        &self,
        target: &OperationalCandidate,
        bundle: &WitnessReadBundle,
        sel_cfg: &EligibilityConfig,
        regime: &RegimeModulation,
    ) -> Result<CandidateCorrectionDelta, LifecycleViolation> {
        let delta = compute_candidate_delta(target, bundle, sel_cfg, regime);
        if !delta.satisfies_zero_evidence_invariant() {
            return Err(LifecycleViolation::ZeroEvidenceInvariantViolated {
                cand_idx: target.cand_idx,
            });
        }
        Ok(delta)
    }

    /// Step 5: `WRITE_ELIGIBLE_FROZEN_WITNESS` (strictly frozen Pass-1 `OperationalCandidate` ONLY!).
    pub fn write_eligible_frozen_witness(&mut self, frozen_cand: &OperationalCandidate) -> bool {
        self.op_counts.write_eligible_frozen_witness += 1;
        self.register.write_frozen_witness(frozen_cand)
    }

    /// Step 6: `UPDATE_SCOPE` (tracks observable sentence/paragraph/section cursor).
    pub fn update_scope(&mut self, sentence_id: u32, paragraph_id: u32, section_id: u32) {
        self.current_sentence = sentence_id;
        self.current_paragraph = paragraph_id;
        self.current_section = section_id;
        self.op_counts.update_scope += 1;
    }

    /// Step 7: `RESET_OR_RELEASE` (clears document-local register and verifies zero leakage).
    pub fn reset_or_release(
        mut self,
        zero_evidence_ok: bool,
        regime_telemetry: ObservableRegimeTelemetry,
        regime_modulation: RegimeModulation,
    ) -> Result<(Vec<OperationalRelationship>, LifecycleSessionReceipt), LifecycleViolation> {
        let peak_accounting = self.register.memory_accounting();
        self.register.clear();
        self.op_counts.reset_or_release = 1;
        let post_release_accounting = self.register.memory_accounting();
        if post_release_accounting.active_keys != 0 || post_release_accounting.active_witnesses != 0 {
            return Err(LifecycleViolation::CrossDocumentLeakageOnRelease {
                remaining_keys: post_release_accounting.active_keys,
                remaining_witnesses: post_release_accounting.active_witnesses,
            });
        }
        let receipt = LifecycleSessionReceipt {
            doc_id: self.doc_id,
            generation_id_verified: true,
            read_zero_mutation_verified: self.read_zero_mutation_verified,
            anti_self_reinforcing_verified: self.anti_self_reinforcing_verified,
            zero_evidence_invariant_verified: zero_evidence_ok,
            zero_cross_doc_leakage_verified: true,
            op_counts: self.op_counts,
            peak_accounting,
            post_release_accounting,
            acq_report: self.acq_report,
            regime_telemetry,
            regime_modulation,
        };
        Ok((self.relationships, receipt))
    }

    pub fn accounting(&self) -> RegisterMemoryAccounting {
        self.register.memory_accounting()
    }
}

/// Execute complete target-blind document lifecycle (`Stage B1 + B2 + B2-B + B3 + B5`)
/// for a single `OperationalDocument`.
#[allow(clippy::too_many_arguments)]
pub fn execute_document_lifecycle(
    doc: &OperationalDocument,
    cap: &ComposedCapsule,
    use_deferral: bool,
    reg_cfg: RegisterConfig,
    sel_cfg: EligibilityConfig,
    regime_policy: RegimePolicy,
    expected_gen_id: &str,
    expected_gen_sha256: &str,
) -> Result<DocumentLifecycleOutput, LifecycleViolation> {
    execute_document_lifecycle_impl(
        doc,
        cap,
        use_deferral,
        reg_cfg,
        sel_cfg,
        regime_policy,
        expected_gen_id,
        expected_gen_sha256,
        false,
    )
}

#[allow(clippy::too_many_arguments)]
pub fn execute_document_lifecycle_fast(
    doc: &OperationalDocument,
    cap: &ComposedCapsule,
    use_deferral: bool,
    reg_cfg: RegisterConfig,
    sel_cfg: EligibilityConfig,
    regime_policy: RegimePolicy,
    expected_gen_id: &str,
    expected_gen_sha256: &str,
) -> Result<DocumentLifecycleOutput, LifecycleViolation> {
    execute_document_lifecycle_impl(
        doc,
        cap,
        use_deferral,
        reg_cfg,
        sel_cfg,
        regime_policy,
        expected_gen_id,
        expected_gen_sha256,
        true,
    )
}

#[allow(clippy::too_many_arguments)]
fn execute_document_lifecycle_impl(
    doc: &OperationalDocument,
    cap: &ComposedCapsule,
    use_deferral: bool,
    reg_cfg: RegisterConfig,
    sel_cfg: EligibilityConfig,
    regime_policy: RegimePolicy,
    expected_gen_id: &str,
    expected_gen_sha256: &str,
    fast_mode: bool,
) -> Result<DocumentLifecycleOutput, LifecycleViolation> {
    let mut session = DocumentMemorySession::create_document_state(
        doc,
        reg_cfg,
        expected_gen_id,
        expected_gen_sha256,
    )?;

    let (regime_telemetry, regime_modulation) = evaluate_regime_hook(regime_policy, doc);
    if fast_mode {
        session.acquire_frozen_observations_fast(doc, sel_cfg.enable_admission_rescue);
    } else {
        session.acquire_frozen_observations(doc);
    }

    let n = doc.candidates.len();
    let mut deltas = Vec::with_capacity(n);

    match reg_cfg.mode {
        ExecutionMode::CausalPrefixOnly => {
            for (ci, cand) in doc.candidates.iter().enumerate() {
                session.update_scope(cand.sentence_id, cand.paragraph_id, cand.section_id);
                if fast_mode && !cand.admitted_post_bc1 && !sel_cfg.enable_admission_rescue {
                    session.op_counts.read_eligible_witnesses += 1;
                    session.op_counts.exercise_situational_correction += 1;
                    deltas.push(CandidateCorrectionDelta::zero(cand.cand_idx, 0, false, false));
                    continue;
                }
                let pre_acc = if ci == 0 || ci + 1 == n {
                    Some(session.accounting())
                } else {
                    None
                };
                let bundle = session.read_eligible_witnesses(cand)?;
                session.op_counts.read_eligible_witnesses += 1;
                if let Some(pre) = pre_acc {
                    let post = session.accounting();
                    if pre != post {
                        session.read_zero_mutation_verified = false;
                    }
                }
                let delta = session.exercise_situational_correction(
                    cand,
                    &bundle,
                    &sel_cfg,
                    &regime_modulation,
                )?;
                session.op_counts.exercise_situational_correction += 1;
                deltas.push(delta);

                // Anti-self-reinforcing: write ONLY frozen Pass-1 `cand` AFTER reading/correcting `cand`!
                session.write_eligible_frozen_witness(cand);
            }
        }
        ExecutionMode::OfflineSymmetric => {
            // Pass 1 complete: write all eligible frozen Pass-1 witnesses first
            for cand in &doc.candidates {
                session.update_scope(cand.sentence_id, cand.paragraph_id, cand.section_id);
                session.write_eligible_frozen_witness(cand);
            }
            // Pass 2: read immutable register (`&self`) excluding target self & overlaps
            let pre_acc = session.accounting();
            for cand in &doc.candidates {
                if fast_mode && !cand.admitted_post_bc1 && !sel_cfg.enable_admission_rescue {
                    session.op_counts.read_eligible_witnesses += 1;
                    session.op_counts.exercise_situational_correction += 1;
                    deltas.push(CandidateCorrectionDelta::zero(cand.cand_idx, 0, false, false));
                    continue;
                }
                let bundle = session.read_eligible_witnesses(cand)?;
                session.op_counts.read_eligible_witnesses += 1;
                let delta = session.exercise_situational_correction(
                    cand,
                    &bundle,
                    &sel_cfg,
                    &regime_modulation,
                )?;
                session.op_counts.exercise_situational_correction += 1;
                deltas.push(delta);
            }
            let post_acc = session.accounting();
            if pre_acc != post_acc {
                session.read_zero_mutation_verified = false;
            }
        }
    }

    let zero_ev_ok = deltas.iter().all(|d| d.satisfies_zero_evidence_invariant());
    let post_candidates = if sel_cfg.policy == SelectivePolicy::Sp0None {
        // Exact fast-path preserving bit-for-bit parity with DVRVGEN2
        finalize_post_correction_decisions(&doc.candidates, &deltas, cap, use_deferral)
    } else {
        finalize_post_correction_decisions(&doc.candidates, &deltas, cap, use_deferral)
    };

    let (relationships, receipt) =
        session.reset_or_release(zero_ev_ok, regime_telemetry, regime_modulation)?;

    Ok(DocumentLifecycleOutput {
        doc_id: doc.doc_id.clone(),
        post_candidates,
        relationships,
        receipt,
    })
}

#[inline]
fn find_container_u32(spans: &[(u32, u32)], byte_pos: u32) -> u32 {
    if spans.is_empty() {
        return 0;
    }
    let idx = spans.partition_point(|&(s, _)| s <= byte_pos);
    if idx == 0 {
        0
    } else {
        (idx - 1) as u32
    }
}

#[inline]
fn hash_feature_digest(rec: &DiagnosticCandidateRecord) -> u64 {
    let mut h = 0xcbf2_9ce4_8422_2325u64;
    for &(k, _, _) in &rec.base_features {
        h ^= k;
        h = h.wrapping_mul(0x1000_0000_01b3);
    }
    for &(k, _, _) in &rec.rf3_features {
        h ^= k.wrapping_mul(0x9e37_79b9_7f4a_7c15);
        h = h.wrapping_mul(0x1000_0000_01b3);
    }
    for &(k, _, _) in &rec.rf1_features {
        h ^= k.wrapping_mul(0xbf58_476d_1ce4_e5b9);
        h = h.wrapping_mul(0x1000_0000_01b3);
    }
    h
}

/// Construct a purely target-blind `OperationalDocument` from raw document geometry +
/// frozen `DVRVGEN2` (`DiagnosticAllHeads` + `ExactFrontendWorkspace`) execution.
#[allow(clippy::too_many_arguments)]
pub fn build_operational_document_from_frozen(
    doc_id: String,
    generation_id: String,
    generation_sha256: String,
    text: String,
    external_sentence_spans: Vec<(u32, u32)>,
    external_paragraph_spans: Vec<(u32, u32)>,
    sys: &RidgeSystem,
    cap: &ComposedCapsule,
    tables: &KernelTables,
    use_deferral: bool,
    frontend: &mut ExactFrontendWorkspace,
    doc_cache: &mut SharedDocBaseUnaryCache,
) -> OperationalDocument {
    let diag_pol = if use_deferral {
        DiagDeferralPolicy::DeferralOn
    } else {
        DiagDeferralPolicy::DeferralOffOa10
    };

    let (records, _) = DiagnosticAllHeads::collect_all_heads(
        &text,
        &doc_id,
        sys,
        cap,
        tables,
        diag_pol,
        frontend,
        doc_cache,
    );

    let tokens = frontend.toks.clone();
    let p6_spans = &frontend.spans;
    let sentence_spans = if external_sentence_spans.is_empty() {
        frontend.sents.clone()
    } else {
        external_sentence_spans
    };
    let paragraph_spans = if external_paragraph_spans.is_empty() {
        vec![(0u32, text.len() as u32)]
    } else {
        external_paragraph_spans
    };

    // Derive observable section markers (sentence indices where paragraph or double-newline transitions occur)
    let mut section_markers = vec![0u32];
    let mut prev_par = 0u32;
    for (si, &(sb, _)) in sentence_spans.iter().enumerate() {
        let p = find_container_u32(&paragraph_spans, sb);
        if si > 0 && p != prev_par {
            section_markers.push(si as u32);
        }
        prev_par = p;
    }

    let mut candidates = Vec::with_capacity(records.len());
    for (ci, rec) in records.iter().enumerate() {
        let p6_c = &p6_spans[ci];
        let sent_id = if !tokens.is_empty() && (rec.tok_start as usize) < tokens.len() {
            tokens[rec.tok_start as usize].sentence_id
        } else {
            find_container_u32(&sentence_spans, rec.start_byte)
        };
        let par_id = find_container_u32(&paragraph_spans, rec.start_byte);
        let sec_id = section_markers
            .partition_point(|&m| m <= sent_id)
            .saturating_sub(1) as u32;

        let mut probs_sorted = rec.conditional_type_probs;
        probs_sorted.sort_by(|a, b| b.total_cmp(a));
        let (bt_idx, bt_prob) = rec.best_type();
        let admitted_pre_bc1 = rec.admission_decision == AdmissionDecision::Admitted;
        let bc1_suppressed = rec.boundary_decision == BoundaryDecision::SuppressedByBc1;
        let admitted_post_bc1 = admitted_pre_bc1 && !bc1_suppressed;
        let surface = text
            .get(rec.start_byte as usize..rec.end_byte as usize)
            .unwrap_or("")
            .to_string();

        candidates.push(OperationalCandidate {
            cand_idx: ci,
            start_byte: rec.start_byte,
            end_byte: rec.end_byte,
            tok_start: rec.tok_start,
            tok_end: rec.tok_end,
            sentence_id: sent_id,
            paragraph_id: par_id,
            section_id: sec_id,
            surface,
            p6_origin_mask: p6_c.origin as u16,
            p6_pattern_id: p6_c.pattern_id,
            z_e: rec.admission_logit,
            q: rec.calibrated_admission_prob,
            z_t: rec.conditional_type_logits,
            r_probs: rec.conditional_type_probs,
            z_u: rec.ontology_support_logit,
            u: rec.ontology_support_prob,
            best_type: EntityClass::from_index(bt_idx),
            best_type_prob: bt_prob,
            second_type_prob: probs_sorted[1],
            admitted_pre_bc1,
            bc1_suppressed,
            admitted_post_bc1,
            frozen_disposition: rec.final_recognition_decision,
            feature_digest_u64: hash_feature_digest(rec),
            base_feat_count: rec.base_features.len().min(u16::MAX as usize) as u16,
            rf3_feat_count: rec.rf3_features.len().min(u16::MAX as usize) as u16,
            rf1_feat_count: rec.rf1_features.len().min(u16::MAX as usize) as u16,
        });
    }

    OperationalDocument {
        doc_id,
        generation_id,
        generation_sha256,
        text,
        sentence_spans,
        paragraph_spans,
        section_markers,
        tokens,
        candidates,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::exact_register::RegisterComparator;
    use crate::head_abi::HeadSpecificConfig;
    use crate::kernel_m2::RecognitionDisposition;

    fn test_cap() -> ComposedCapsule {
        ComposedCapsule {
            name: "TEST".to_string(),
            cfg: HeadSpecificConfig::DV7_COMPOSED_DEFAULT,
            dim_base: 1,
            dim_adm: 1,
            dim_typ: 1,
            dim_onto: 1,
            w_e: vec![0.0],
            b_e: 0.0,
            w_t: vec![[0.0; 4]],
            b_t: [0.0; 4],
            w_u: vec![0.0],
            b_u: 0.0,
            cal_scale: 1.0,
            cal_shift: 0.0,
            tau_exist: 0.24,
            tau_u: 0.50,
            tau_defer: 0.40,
        }
    }

    #[test]
    fn rejects_generation_mismatch_and_verifies_full_lifecycle() {
        let text = "Dr. Vance arrived. Vance spoke.";
        let c0 = OperationalCandidate {
            cand_idx: 0,
            start_byte: 0,
            end_byte: 9,
            tok_start: 0,
            tok_end: 2,
            sentence_id: 0,
            paragraph_id: 0,
            section_id: 0,
            surface: "Dr. Vance".to_string(),
            p6_origin_mask: 1,
            p6_pattern_id: 0,
            z_e: 1.8,
            q: 0.88,
            z_t: [1.5, -0.4, -0.5, -0.6],
            r_probs: [0.80, 0.08, 0.06, 0.06],
            z_u: 2.0,
            u: 0.9,
            best_type: EntityClass::Person,
            best_type_prob: 0.80,
            second_type_prob: 0.08,
            admitted_pre_bc1: true,
            bc1_suppressed: false,
            admitted_post_bc1: true,
            frozen_disposition: RecognitionDisposition::EntityTyped(EntityClass::Person),
            feature_digest_u64: 10,
            base_feat_count: 5,
            rf3_feat_count: 1,
            rf1_feat_count: 1,
        };
        let c1 = OperationalCandidate {
            cand_idx: 1,
            start_byte: 19,
            end_byte: 24,
            tok_start: 4,
            tok_end: 5,
            sentence_id: 1,
            paragraph_id: 0,
            section_id: 0,
            surface: "Vance".to_string(),
            p6_origin_mask: 1,
            p6_pattern_id: 0,
            z_e: 1.2,
            q: 0.77,
            z_t: [0.2, 0.1, 0.0, -0.3],
            r_probs: [0.34, 0.30, 0.22, 0.14],
            z_u: 2.0,
            u: 0.9,
            best_type: EntityClass::Person,
            best_type_prob: 0.34,
            second_type_prob: 0.30,
            admitted_pre_bc1: true,
            bc1_suppressed: false,
            admitted_post_bc1: true,
            frozen_disposition: RecognitionDisposition::EntityTypeUnknown,
            feature_digest_u64: 20,
            base_feat_count: 5,
            rf3_feat_count: 1,
            rf1_feat_count: 1,
        };
        let bad_doc = OperationalDocument {
            doc_id: "d".to_string(),
            generation_id: "BAD_GEN".to_string(),
            generation_sha256: "wrong".to_string(),
            text: text.to_string(),
            sentence_spans: vec![(0, 18), (19, text.len() as u32)],
            paragraph_spans: vec![(0, text.len() as u32)],
            section_markers: vec![0],
            tokens: Vec::new(),
            candidates: vec![c0.clone(), c1.clone()],
        };
        let cap = test_cap();
        let reg_cfg = RegisterConfig::for_comparator(
            RegisterComparator::Dr7BoundedMultiWitness,
            ExecutionMode::CausalPrefixOnly,
        );
        let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
        assert!(execute_document_lifecycle(
            &bad_doc,
            &cap,
            true,
            reg_cfg,
            sel_cfg,
            RegimePolicy::Rg2DiscreteRegimeGated,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256
        )
        .is_err());

        let mut good_doc = bad_doc;
        good_doc.generation_id = PINNED_DVRVGEN2_GENERATION_ID.to_string();
        good_doc.generation_sha256 = PINNED_DVRVGEN2_SHA256.to_string();
        let out = execute_document_lifecycle(
            &good_doc,
            &cap,
            true,
            reg_cfg,
            sel_cfg,
            RegimePolicy::Rg2DiscreteRegimeGated,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
        )
        .expect("lifecycle succeeds");
        assert!(out.receipt.generation_id_verified);
        assert!(out.receipt.read_zero_mutation_verified);
        assert!(out.receipt.anti_self_reinforcing_verified);
        assert!(out.receipt.zero_evidence_invariant_verified);
        assert!(out.receipt.zero_cross_doc_leakage_verified);
        assert_eq!(
            out.post_candidates[1].post_disposition,
            RecognitionDisposition::EntityTyped(EntityClass::Person)
        );
    }
}
