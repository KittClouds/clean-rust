//! DV-RV-01 Scientific Diagnostic Execution (`DiagnosticAllHeads`).
//!
//! Evaluates ALL candidate occurrences (both admitted and rejected) with exact feature
//! identities (`Base`, `RF3`, `RF1`), scalar/vector logits (`z_e`, `z_t`, `z_u`),
//! calibrated probabilities (`q`, `r_probs`, `u`), and intermediate/final decisions
//! (`admission_decision`, `boundary_decision`, `deferral_decision`, `final_recognition_decision`).
//!
//! Supports bounded streaming callbacks (`stream_all_heads`) so dense corpora do not
//! force full materialization, and supports both `DeferralOn` (frozen DV VII policy)
//! and `DeferralOffOa10` (OA10 diagnostic comparator with identical weights).

use std::time::Instant;

use crate::candidates::CandidateSpan;
use crate::corpus_synth::EntityClass;
use crate::features::{emit_candidate_features, LaneMask};
use crate::frontier_and_eval::RidgeSystem;
use crate::head_abi::ComposedCapsule;
use crate::kernel::{
    emit_base_cached_fids, emit_rf1_stack, emit_rf3_diag, emit_rf3_zero_alloc, KernelTables,
    SharedDocBaseUnaryCache, EMPTY_FID,
};
use crate::kernel_m2::{stable_log_softmax_4, stable_sigmoid, RecognitionDisposition};
use crate::recognition::{DocContextScratch, ExactFrontendWorkspace};
use crate::token::SentencePolicy;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DeferralPolicy {
    /// Frozen DV VII official policy (`use_deferral = true`, `tau_defer = 0.40`).
    DeferralOn,
    /// `OA10` authorized diagnostic comparator (`use_deferral = false`, same weights).
    DeferralOffOa10,
}

impl DeferralPolicy {
    #[inline]
    pub fn use_deferral(self) -> bool {
        matches!(self, Self::DeferralOn)
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::DeferralOn => "DV7_DEFERRAL_ON",
            Self::DeferralOffOa10 => "OA10_DEFERRAL_OFF",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AdmissionDecision {
    Admitted,
    Rejected,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BoundaryDecision {
    NotApplicable,
    Kept,
    SuppressedByBc1,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DeferralDecision {
    NotApplicable,
    OutOfOntology,
    DeferredTypeUnknown,
    AcceptedTyped,
}

/// Complete per-candidate diagnostic record for `DiagnosticAllHeads`.
#[derive(Clone, Debug)]
pub struct DiagnosticCandidateRecord {
    pub candidate_occurrence_id: usize,
    pub document_revision: String,
    pub start_byte: u32,
    pub end_byte: u32,
    pub tok_start: u32,
    pub tok_end: u32,
    /// Matched `(feature_key_u64, feature_id_u32, value_f32)` in `Base` (`U_base`).
    pub base_features: Vec<(u64, u32, f32)>,
    /// Matched `(feature_key_u64, feature_id_u32, value_f32)` in `RF3` (`L_RF3`).
    pub rf3_features: Vec<(u64, u32, f32)>,
    /// Matched `(feature_key_u64, feature_id_u32, value_f32)` in `RF1` (`L_RF1`).
    pub rf1_features: Vec<(u64, u32, f32)>,
    pub admission_logit: f64,
    pub calibrated_admission_prob: f64,
    pub conditional_type_logits: [f64; 4],
    pub conditional_type_probs: [f64; 4],
    pub ontology_support_logit: f64,
    pub ontology_support_prob: f64,
    pub admission_decision: AdmissionDecision,
    pub boundary_decision: BoundaryDecision,
    pub deferral_decision: DeferralDecision,
    pub final_recognition_decision: RecognitionDisposition,
}

impl DiagnosticCandidateRecord {
    fn new(document_revision: &str) -> Self {
        Self {
            candidate_occurrence_id: 0,
            document_revision: document_revision.to_string(),
            start_byte: 0,
            end_byte: 0,
            tok_start: 0,
            tok_end: 0,
            base_features: Vec::with_capacity(64),
            rf3_features: Vec::with_capacity(8),
            rf1_features: Vec::with_capacity(8),
            admission_logit: 0.0,
            calibrated_admission_prob: 0.0,
            conditional_type_logits: [0.0; 4],
            conditional_type_probs: [0.25; 4],
            ontology_support_logit: 0.0,
            ontology_support_prob: 0.5,
            admission_decision: AdmissionDecision::Rejected,
            boundary_decision: BoundaryDecision::NotApplicable,
            deferral_decision: DeferralDecision::NotApplicable,
            final_recognition_decision: RecognitionDisposition::NonEntity,
        }
    }

    pub fn best_type(&self) -> (usize, f64) {
        (0..4)
            .map(|k| (k, self.conditional_type_probs[k]))
            .max_by(|a, b| a.1.total_cmp(&b.1))
            .unwrap_or((0, 0.25))
    }

    pub fn is_final_retained(&self) -> bool {
        self.final_recognition_decision.is_admitted_entity()
    }
}

#[derive(Clone, Debug, Default)]
pub struct DiagnosticSummary {
    pub document_revision: String,
    pub deferral_policy: &'static str,
    pub n_candidates: usize,
    pub n_admitted: usize,
    pub n_rejected: usize,
    pub n_suppressed_bc1: usize,
    pub n_kept_final: usize,
    pub n_out_of_ontology: usize,
    pub n_deferred_type_unknown: usize,
    pub n_typed: usize,
    pub fingerprint_u64: u64,
    pub elapsed_ms: f64,
}

#[derive(Clone, Copy)]
struct AdmittedSlot {
    cand_idx: usize,
    start_byte: u32,
    end_byte: u32,
    tok_len: u32,
    q: f64,
    active: bool,
}

/// Bounded streaming + collectable all-head diagnostic evaluator.
pub struct DiagnosticAllHeads;

impl DiagnosticAllHeads {
    /// Stream all candidate occurrences (admitted AND rejected) through `on_candidate`
    /// reusing a single bounded `DiagnosticCandidateRecord` buffer.
    #[allow(clippy::too_many_arguments)]
    pub fn stream_all_heads<F>(
        text: &str,
        document_revision: &str,
        sys: &RidgeSystem,
        cap: &ComposedCapsule,
        tables: &KernelTables,
        policy: DeferralPolicy,
        frontend: &mut ExactFrontendWorkspace,
        doc_cache: &mut SharedDocBaseUnaryCache,
        mut on_candidate: F,
    ) -> DiagnosticSummary
    where
        F: FnMut(&DiagnosticCandidateRecord),
    {
        let t0 = Instant::now();
        let sent_policy = SentencePolicy::UnicodeClosingQuotes;
        let p6_b02 = sys.p6_thresholds[1].1;
        frontend.prepare_document(text, sys, sent_policy, p6_b02);

        let mut ctx_scratch = DocContextScratch::default();
        let ctx = frontend.build_doc_context(text, sys, &mut ctx_scratch);
        let spans: &[CandidateSpan] = &frontend.spans;
        let n_cands = spans.len();

        doc_cache.prepare(text, ctx.tokens, ctx.base_vocab_len, ctx.idf, tables);

        // Compact Pass 1: evaluate exact scalar admission + BC1 suppression map so streaming Pass 2
        // knows exact `boundary_decision` & `final_recognition_decision` without retaining all records.
        let mut bc1_suppressed = vec![false; n_cands];
        if cap.cfg.use_bc1 {
            let mut admitted: Vec<AdmittedSlot> = Vec::with_capacity(n_cands / 8 + 16);
            for (ci, c) in spans.iter().enumerate() {
                let mut z_e = cap.b_e as f64;
                emit_base_cached_fids(&ctx, doc_cache, tables, c, |fid, v| {
                    z_e += cap.w_e[fid as usize] as f64 * (v as f64);
                });
                if cap.cfg.adm_rf3 {
                    emit_rf3_zero_alloc(doc_cache, tables, c, |fid, v| {
                        z_e += cap.w_e[fid as usize] as f64 * (v as f64);
                    });
                }
                let q = cap.apply_exist_prob(z_e);
                if q >= cap.tau_exist {
                    admitted.push(AdmittedSlot {
                        cand_idx: ci,
                        start_byte: c.start_byte,
                        end_byte: c.end_byte,
                        tok_len: c.tok_end.saturating_sub(c.tok_start),
                        q,
                        active: true,
                    });
                }
            }
            for i in 0..admitted.len() {
                if admitted[i].tok_len >= 4 {
                    for j in 0..admitted.len() {
                        if i == j || !admitted[j].active {
                            continue;
                        }
                        if admitted[i].start_byte <= admitted[j].start_byte
                            && admitted[j].end_byte <= admitted[i].end_byte
                            && admitted[j].q > admitted[i].q + 0.08
                        {
                            admitted[i].active = false;
                            bc1_suppressed[admitted[i].cand_idx] = true;
                            break;
                        }
                    }
                }
            }
        }

        // Pass 2: Evaluate ALL heads on ALL candidates in exact left-to-right IEEE-754 order.
        let mut rec = DiagnosticCandidateRecord::new(document_revision);
        let mut summary = DiagnosticSummary {
            document_revision: document_revision.to_string(),
            deferral_policy: policy.as_str(),
            n_candidates: n_cands,
            ..DiagnosticSummary::default()
        };

        for (ci, c) in spans.iter().enumerate() {
            rec.candidate_occurrence_id = ci;
            rec.start_byte = c.start_byte;
            rec.end_byte = c.end_byte;
            rec.tok_start = c.tok_start;
            rec.tok_end = c.tok_end;
            rec.base_features.clear();
            rec.rf3_features.clear();
            rec.rf1_features.clear();

            let mut z_e = cap.b_e as f64;
            let mut z_t = [
                cap.b_t[0] as f64,
                cap.b_t[1] as f64,
                cap.b_t[2] as f64,
                cap.b_t[3] as f64,
            ];
            let mut z_u = cap.b_u as f64;

            emit_candidate_features(&ctx, c, LaneMask::ALL, |k, v| {
                let fid = tables.get_base_fid(k);
                if fid != EMPTY_FID {
                    rec.base_features.push((k, fid, v));
                    let fv = v as f64;
                    z_e += cap.w_e[fid as usize] as f64 * fv;
                    let row = cap.w_t[fid as usize];
                    z_t[0] += row[0] as f64 * fv;
                    z_t[1] += row[1] as f64 * fv;
                    z_t[2] += row[2] as f64 * fv;
                    z_t[3] += row[3] as f64 * fv;
                    z_u += cap.w_u[fid as usize] as f64 * fv;
                }
            });

            emit_rf3_diag(doc_cache, tables, c, |k, fid, v| {
                rec.rf3_features.push((k, fid, v));
                if cap.cfg.adm_rf3 {
                    z_e += cap.w_e[fid as usize] as f64 * (v as f64);
                }
            });

            emit_rf1_stack(text, c, |k, v| {
                let fid = tables.get_rf1_fid(k);
                if fid != EMPTY_FID {
                    rec.rf1_features.push((k, fid, v));
                    let fv = v as f64;
                    if cap.cfg.typ_rf1 {
                        let row = cap.w_t[fid as usize];
                        z_t[0] += row[0] as f64 * fv;
                        z_t[1] += row[1] as f64 * fv;
                        z_t[2] += row[2] as f64 * fv;
                        z_t[3] += row[3] as f64 * fv;
                    }
                    if cap.cfg.onto_rf1 && cap.cfg.use_u4 {
                        z_u += cap.w_u[fid as usize] as f64 * fv;
                    }
                }
            });

            let q = cap.apply_exist_prob(z_e);
            let u = if cap.cfg.use_u4 {
                stable_sigmoid(z_u).unwrap_or(0.5)
            } else {
                1.0
            };
            let (r_probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
            let (bt, bp) = (0..4)
                .map(|k| (k, r_probs[k]))
                .max_by(|a, b| a.1.total_cmp(&b.1))
                .unwrap_or((0, 0.25));

            rec.admission_logit = z_e;
            rec.calibrated_admission_prob = q;
            rec.conditional_type_logits = z_t;
            rec.conditional_type_probs = r_probs;
            rec.ontology_support_logit = z_u;
            rec.ontology_support_prob = u;

            if q < cap.tau_exist {
                summary.n_rejected += 1;
                rec.admission_decision = AdmissionDecision::Rejected;
                rec.boundary_decision = BoundaryDecision::NotApplicable;
                rec.deferral_decision = DeferralDecision::NotApplicable;
                rec.final_recognition_decision = RecognitionDisposition::NonEntity;
            } else {
                summary.n_admitted += 1;
                rec.admission_decision = AdmissionDecision::Admitted;
                if bc1_suppressed[ci] {
                    summary.n_suppressed_bc1 += 1;
                    rec.boundary_decision = BoundaryDecision::SuppressedByBc1;
                    rec.deferral_decision = DeferralDecision::NotApplicable;
                    rec.final_recognition_decision = RecognitionDisposition::NonEntity;
                } else {
                    summary.n_kept_final += 1;
                    summary.fingerprint_u64 = summary
                        .fingerprint_u64
                        .wrapping_mul(131)
                        .wrapping_add(c.start_byte as u64);
                    rec.boundary_decision = BoundaryDecision::Kept;
                    if cap.cfg.use_u4 && u < cap.tau_u {
                        summary.n_out_of_ontology += 1;
                        rec.deferral_decision = DeferralDecision::OutOfOntology;
                        rec.final_recognition_decision =
                            RecognitionDisposition::EntityOutOfOntology;
                    } else if policy.use_deferral() && bp < cap.tau_defer {
                        summary.n_deferred_type_unknown += 1;
                        rec.deferral_decision = DeferralDecision::DeferredTypeUnknown;
                        rec.final_recognition_decision =
                            RecognitionDisposition::EntityTypeUnknown;
                    } else {
                        summary.n_typed += 1;
                        rec.deferral_decision = DeferralDecision::AcceptedTyped;
                        rec.final_recognition_decision =
                            RecognitionDisposition::EntityTyped(EntityClass::from_index(bt));
                    }
                }
            }

            on_candidate(&rec);
        }

        ExactFrontendWorkspace::reclaim_doc_context(ctx, &mut ctx_scratch);
        summary.elapsed_ms = t0.elapsed().as_secs_f64() * 1000.0;
        summary
    }

    /// Collect all candidate diagnostic records into a `Vec` (convenience wrapper over `stream_all_heads`).
    #[allow(clippy::too_many_arguments)]
    pub fn collect_all_heads(
        text: &str,
        document_revision: &str,
        sys: &RidgeSystem,
        cap: &ComposedCapsule,
        tables: &KernelTables,
        policy: DeferralPolicy,
        frontend: &mut ExactFrontendWorkspace,
        doc_cache: &mut SharedDocBaseUnaryCache,
    ) -> (Vec<DiagnosticCandidateRecord>, DiagnosticSummary) {
        let mut records = Vec::new();
        let summary = Self::stream_all_heads(
            text,
            document_revision,
            sys,
            cap,
            tables,
            policy,
            frontend,
            doc_cache,
            |rec| records.push(rec.clone()),
        );
        (records, summary)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashMap;
    use std::path::Path;

    use crate::consumer_l0::{NaturalDoc, NaturalObs};
    use crate::corpus_synth::{generate_population, SeedBudget};
    use crate::head_abi::HeadSpecificUniverse;
    use crate::kernel::LookupBackend;
    use crate::recognition::ExactRecognitionEngine;
    use crate::stage_l1_access::PrecomputedNaturalDoc;

    fn build_diag_fixture() -> (HeadSpecificUniverse, ComposedCapsule, RidgeSystem) {
        let pop = generate_population(101);
        let sys = RidgeSystem::build(&pop, SeedBudget::S32);

        let pre_docs: Vec<PrecomputedNaturalDoc> = pop
            .docs
            .iter()
            .take(12)
            .map(|doc| {
                let obs = doc
                    .mentions
                    .iter()
                    .enumerate()
                    .map(|(mi, m)| NaturalObs {
                        observation_id: format!("obs_{}_{}", doc.doc_id, mi),
                        start_byte: m.start_byte,
                        end_byte: m.end_byte,
                        native_label: m.label.as_str().to_string(),
                        mapped_type: if m.label.is_entity() {
                            Some(m.label)
                        } else {
                            None
                        },
                        entity_target: Some(m.label.is_entity()),
                        entity_supervision_available: true,
                        type_supervision_available: m.label.is_entity(),
                        ontology_supported: Some(m.label.is_entity()),
                        annotation_authority: "SYNTH".to_string(),
                        coverage_status: "EXACT".to_string(),
                        native_scope_status: "IN_TASK".to_string(),
                        mention_kind: "NAMED".to_string(),
                        nesting_depth: 0,
                    })
                    .collect();
                let nat = NaturalDoc {
                    document_id: doc.doc_id.clone(),
                    document_content_sha256: String::new(),
                    text: doc.text.clone(),
                    coordinate_origin: "UTF8".to_string(),
                    source_coordinate_origin: "UTF8".to_string(),
                    annotation_contract_id: "TEST".to_string(),
                    source_annotation_contract_id: "TEST".to_string(),
                    source_id: "SYNTH".to_string(),
                    genre: "SYNTH".to_string(),
                    reconciled_license: "CC0".to_string(),
                    license_use_tier: "DEV".to_string(),
                    partition: "acquisition".to_string(),
                    root_id: doc.root_id.clone(),
                    source_token_count: 0,
                    observations: obs,
                    boundary_relations: Vec::new(),
                };
                PrecomputedNaturalDoc::build(nat, &sys)
            })
            .collect();
        let univ = HeadSpecificUniverse::build_from_acq_docs(&pre_docs, &sys, 2);

        let mut w_e = vec![0.0f32; univ.dim_adm(true)];
        for (i, w) in w_e.iter_mut().enumerate() {
            *w = (((i as i32 * 31) % 103) - 51) as f32 * 0.015;
        }
        let mut w_t = vec![[0.0f32; 4]; univ.dim_typ(true)];
        for (i, row) in w_t.iter_mut().enumerate() {
            for (c, cell) in row.iter_mut().enumerate() {
                *cell = ((((i * 11 + c * 23) as i32) % 79) - 39) as f32 * 0.008;
            }
        }
        let mut w_u = vec![0.0f32; univ.dim_onto(false)];
        for (i, w) in w_u.iter_mut().enumerate() {
            *w = (((i as i32 * 19) % 67) - 33) as f32 * 0.012;
        }

        let cap = ComposedCapsule {
            name: "DIAG_PARITY".to_string(),
            cfg: crate::head_abi::HeadSpecificConfig::DV7_COMPOSED_DEFAULT,
            dim_base: univ.dim_base,
            dim_adm: univ.dim_adm(true),
            dim_typ: univ.dim_typ(true),
            dim_onto: univ.dim_onto(false),
            w_e,
            b_e: -0.25,
            w_t,
            b_t: [0.01, -0.02, 0.03, -0.02],
            w_u,
            b_u: 0.15,
            cal_scale: 1.1,
            cal_shift: -0.05,
            tau_exist: 0.24,
            tau_u: 0.50,
            tau_defer: 0.40,
        };
        (univ, cap, sys)
    }

    #[test]
    fn diagnostic_all_heads_streaming_and_deferral_modes_match_reference_zero_diff() {
        let (univ, cap, sys) = build_diag_fixture();
        let mut hm_base = HashMap::new();
        for (i, &k) in univ.base_keys.iter().enumerate() {
            hm_base.insert(k, i as u32);
        }
        let mut hm_rf3 = HashMap::new();
        for (i, &k) in univ.rf3_keys.iter().enumerate() {
            hm_rf3.insert(k, (univ.dim_base + i) as u32);
        }
        let mut hm_rf1 = HashMap::new();
        for (i, &k) in univ.rf1_keys.iter().enumerate() {
            hm_rf1.insert(k, (univ.dim_base + i) as u32);
        }

        let unicode_doc = concat!(
            "\u{201C}Inspector Elena Vance,\u{201D} said Dr. Marcus Chen at Northbridge Tower.\n\n",
            "Zurich Bank and Kyoto Observatory reviewed caf\u{00E9} r\u{00E9}sum\u{00E9} records ",
            "without never confusing Harbor Basin Authority or Sofia Alvarez in Geneva."
        );
        let shortrun_path = Path::new(r"C:\code land\clean-rust\docs\shortrun.md");
        let mut docs = vec![("unicode_rev1", unicode_doc.to_string())];
        if shortrun_path.exists() {
            docs.push(("shortrun_rev1", std::fs::read_to_string(shortrun_path).unwrap()));
        }

        let tables = KernelTables::build(&univ, LookupBackend::DenseHybrid);
        let mut frontend = ExactFrontendWorkspace::new();
        let mut doc_cache = SharedDocBaseUnaryCache::new();
        let mut engine = ExactRecognitionEngine::new(&univ, LookupBackend::DenseHybrid);

        for (rev, text) in &docs {
            for policy in [DeferralPolicy::DeferralOn, DeferralPolicy::DeferralOffOa10] {
                let mut cap_pol = cap.clone();
                cap_pol.cfg.use_deferral = policy.use_deferral();

                let (ref_outs, ref_cands, ref_fp, _) = cap_pol.execute_hashmap_undeferred_ref(
                    text,
                    &sys,
                    &hm_base,
                    &hm_rf3,
                    &hm_rf1,
                    30_000.0,
                );
                let op_out = engine.execute_operational(
                    text,
                    &sys,
                    &cap,
                    policy.use_deferral(),
                    30_000.0,
                );

                // Verify streaming callback sees all candidates (admitted + rejected)
                let mut streamed_count = 0usize;
                let mut streamed_kept = Vec::new();
                let stream_sum = DiagnosticAllHeads::stream_all_heads(
                    text,
                    rev,
                    &sys,
                    &cap,
                    &tables,
                    policy,
                    &mut frontend,
                    &mut doc_cache,
                    |rec| {
                        assert_eq!(rec.candidate_occurrence_id, streamed_count);
                        assert_eq!(rec.document_revision, *rev);
                        assert!(rec.admission_logit.is_finite());
                        assert!(rec.calibrated_admission_prob.is_finite());
                        let prob_sum: f64 = rec.conditional_type_probs.iter().sum();
                        assert!((prob_sum - 1.0).abs() < 1e-12);
                        if rec.is_final_retained() {
                            streamed_kept.push(rec.clone());
                        }
                        streamed_count += 1;
                    },
                );

                let (collected, collect_sum) = DiagnosticAllHeads::collect_all_heads(
                    text,
                    rev,
                    &sys,
                    &cap,
                    &tables,
                    policy,
                    &mut frontend,
                    &mut doc_cache,
                );

                assert_eq!(streamed_count, ref_cands);
                assert_eq!(collected.len(), ref_cands);
                assert_eq!(stream_sum.n_candidates, ref_cands);
                assert_eq!(collect_sum.n_candidates, ref_cands);
                assert_eq!(stream_sum.n_admitted + stream_sum.n_rejected, ref_cands);
                assert_eq!(stream_sum.fingerprint_u64, ref_fp);
                assert_eq!(op_out.fingerprint_u64, ref_fp);
                assert_eq!(streamed_kept.len(), ref_outs.len());
                assert_eq!(op_out.spans.len(), ref_outs.len());

                // Verify both rejected and admitted candidates have valid probabilities and decisions
                assert!(stream_sum.n_rejected > 0, "must exercise rejected candidates");
                for (diag_rec, ref_span) in streamed_kept.iter().zip(ref_outs.iter()) {
                    assert_eq!(diag_rec.start_byte, ref_span.start_byte);
                    assert_eq!(diag_rec.end_byte, ref_span.end_byte);
                    assert_eq!(diag_rec.final_recognition_decision, ref_span.disposition);
                    assert_eq!(diag_rec.calibrated_admission_prob.to_bits(), ref_span.q.to_bits());
                    assert_eq!(diag_rec.ontology_support_prob.to_bits(), ref_span.u.to_bits());
                    let (bt, bp) = diag_rec.best_type();
                    assert_eq!(bt, ref_span.best_t);
                    assert_eq!(bp.to_bits(), ref_span.best_tp.to_bits());
                }

                // Verify DeferralOffOa10 never produces EntityTypeUnknown
                if policy == DeferralPolicy::DeferralOffOa10 {
                    for rec in &collected {
                        assert_ne!(
                            rec.final_recognition_decision,
                            RecognitionDisposition::EntityTypeUnknown
                        );
                    }
                }
            }
        }
    }

    #[test]
    fn frozen_dv7_capsule_diagnostic_all_heads_parity_when_present() {
        let cap_path = Path::new(crate::DV7_FROZEN_CAP_PATH);
        let shortrun_path = Path::new(r"C:\code land\clean-rust\docs\shortrun.md");
        if !cap_path.exists() || !shortrun_path.exists() {
            return;
        }
        let cap_bytes = std::fs::read(cap_path).unwrap();
        let (univ, cap) = ComposedCapsule::deserialize_binary(&cap_bytes).unwrap();
        let pop = generate_population(101);
        let sys = RidgeSystem::build(&pop, SeedBudget::S32);
        let text = std::fs::read_to_string(shortrun_path).unwrap();

        let mut hm_base = HashMap::with_capacity(univ.base_keys.len() * 2);
        for (i, &k) in univ.base_keys.iter().enumerate() {
            hm_base.insert(k, i as u32);
        }
        let mut hm_rf3 = HashMap::with_capacity(univ.rf3_keys.len() * 2 + 1);
        for (i, &k) in univ.rf3_keys.iter().enumerate() {
            hm_rf3.insert(k, (univ.dim_base + i) as u32);
        }
        let mut hm_rf1 = HashMap::with_capacity(univ.rf1_keys.len() * 2 + 1);
        for (i, &k) in univ.rf1_keys.iter().enumerate() {
            hm_rf1.insert(k, (univ.dim_base + i) as u32);
        }

        let tables = KernelTables::build(&univ, LookupBackend::DenseHybrid);
        let mut frontend = ExactFrontendWorkspace::new();
        let mut doc_cache = SharedDocBaseUnaryCache::new();
        let mut engine = ExactRecognitionEngine::new(&univ, LookupBackend::DenseHybrid);

        for policy in [DeferralPolicy::DeferralOn, DeferralPolicy::DeferralOffOa10] {
            let mut cap_pol = cap.clone();
            cap_pol.cfg.use_deferral = policy.use_deferral();
            let (ref_outs, ref_cands, ref_fp, _) = cap_pol.execute_hashmap_undeferred_ref(
                &text,
                &sys,
                &hm_base,
                &hm_rf3,
                &hm_rf1,
                30_000.0,
            );
            let op_out = engine.execute_operational(
                &text,
                &sys,
                &cap,
                policy.use_deferral(),
                30_000.0,
            );
            let mut kept_diag = Vec::new();
            let summary = DiagnosticAllHeads::stream_all_heads(
                &text,
                "dv7_frozen_shortrun",
                &sys,
                &cap,
                &tables,
                policy,
                &mut frontend,
                &mut doc_cache,
                |rec| {
                    if rec.is_final_retained() {
                        kept_diag.push(rec.clone());
                    }
                },
            );
            assert_eq!(summary.n_candidates, ref_cands);
            assert_eq!(summary.fingerprint_u64, ref_fp);
            assert_eq!(op_out.fingerprint_u64, ref_fp);
            assert_eq!(kept_diag.len(), ref_outs.len());
            assert_eq!(op_out.spans.len(), ref_outs.len());
            for (d, r) in kept_diag.iter().zip(ref_outs.iter()) {
                assert_eq!(d.start_byte, r.start_byte);
                assert_eq!(d.end_byte, r.end_byte);
                assert_eq!(d.final_recognition_decision, r.disposition);
                assert_eq!(d.calibrated_admission_prob.to_bits(), r.q.to_bits());
                assert_eq!(d.ontology_support_prob.to_bits(), r.u.to_bits());
            }
        }
    }
}
