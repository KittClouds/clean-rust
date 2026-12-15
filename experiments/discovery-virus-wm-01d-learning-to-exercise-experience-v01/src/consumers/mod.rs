//! Consumer Binding Layer (`RV6`) and `WM-01A` W0.4–W2 Preparation (`RV7`).
//!
//! Binds `DV-RV-01` deterministic diagnostic outputs (`use_deferral=true` official policy AND
//! `OA10` `use_deferral=false` diagnostic comparator) into downstream `WM-01A` (`The Anatomy of
//! Discourse`) while strictly enforcing `LA-02` / `DV-BANKV2-00 V01.2` data firewalls:
//! - Zero access to `DA-FRESH`, `eval_fresh`, or `ag_natural_fresh.jsonl`.
//! - Restricted exclusively to `DA-REG` (`326` eligible / `327` raw; excludes `GUM_court_mental`)
//!   and `DA-SELECT` (`164` LA-02 canonical / `160` under strict `dv2:comp` fresh-component quarantine).
//! - Zero `SciER` (`LA2-X`) or `Re2-DocRED` (`M1_LLM_ASSISTED`) leakage.
//! - Strict separation of `CRAFT` grounded nominal concepts (`CL`/`SO`/`UBERON`), biomedical OOO
//!   concepts (`PR`/`CHEBI`/`NCBITaxon`/`MONDO`), and coreference-only mentions from `K=4` named entities.
//!
//! Computes `WM-01A W1` Discourse Opportunity Atlas metrics and `W2` Oracle Information Sufficiency
//! metrics (including privileged oracle hierarchy, enlarged local window comparator, partial-annotation
//! precision bounds, and grouped component bootstrap `B=2000` with `2.0 pp` precommitment).

use std::collections::{BTreeMap, BTreeSet};

use crate::candidates::CandidateSpan;
use crate::corpus_synth::EntityClass;
use crate::diagnostics::{AdmissionDecision, BoundaryDecision, DiagnosticCandidateRecord};
use crate::features::{emit_candidate_features, DocContext, LaneMask};
use crate::frontier_and_eval::RidgeSystem;
use crate::head_abi::{emit_rf3_inline, ComposedCapsule, HeadSpecificUniverse};
use crate::json::Json;
use crate::kernel_m2::{stable_log_softmax_4, stable_sigmoid, RecognitionDisposition};
use crate::normalize;
use crate::rendezvous_l_prep::AccessibilityResidual;
use crate::sha256;
use crate::stage_a::token_bounds_for_mention;
use crate::token::{tokenize_canonical_with_policy, SentencePolicy, TokenSpan};

pub const WM01A_CONSUMER_CONTRACT_VERSION: &str = "dv-rv01.wm01a-consumer-binding/v1";
pub const PRECOMMITTED_BOOTSTRAP_ITERS: usize = 2000;
pub const PRECOMMITTED_ORACLE_DELTA_PP: f64 = 2.0;

pub const GUM_COURT_MENTAL_EXCLUDED: &str = "atlas:document:gum:GUM_court_mental";

/// 19 CRAFT documents exposed in LA-02 non-fresh splits (`10 DA-ACQ`, `4 DA-CAL`, `5 DA-SELECT`)
/// that were promoted to `DA-FRESH` in `DV-BANKV2-00` and quarantined from `V2 DA-FRESH`.
pub const PROMOTED_TO_V2_FRESH_19: [&str; 19] = [
    "atlas:document:craft-v5:11532192",
    "atlas:document:craft-v5:11597317",
    "atlas:document:craft-v5:12546709",
    "atlas:document:craft-v5:12925238",
    "atlas:document:craft-v5:14611657",
    "atlas:document:craft-v5:14723793",
    "atlas:document:craft-v5:15040800",
    "atlas:document:craft-v5:15320950",
    "atlas:document:craft-v5:15550985",
    "atlas:document:craft-v5:15819996",
    "atlas:document:craft-v5:15836427",
    "atlas:document:craft-v5:16098226",
    "atlas:document:craft-v5:16103912",
    "atlas:document:craft-v5:16362077",
    "atlas:document:craft-v5:16433929",
    "atlas:document:craft-v5:16579849",
    "atlas:document:craft-v5:17022820",
    "atlas:document:craft-v5:17244351",
    "atlas:document:craft-v5:17425782",
];

/// 14 documents reserved in `LA-02 DA-FRESH` that landed in `DV-BANKV2-00` non-fresh splits.
pub const LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14: [&str; 14] = [
    "atlas:document:craft-v5:15314659",
    "atlas:document:craft-v5:15345036",
    "atlas:document:craft-v5:15588329",
    "atlas:document:craft-v5:15938754",
    "atlas:document:craft-v5:16221973",
    "atlas:document:craft-v5:16279840",
    "atlas:document:craft-v5:16870721",
    "atlas:document:craft-v5:17002498",
    "atlas:document:craft-v5:17020410",
    "atlas:document:craft-v5:17078885",
    "atlas:document:craft-v5:17194222",
    "atlas:document:craft-v5:17590087",
    "atlas:document:craft-v5:17696610",
    "atlas:document:re-docred:dev_revised:0135_Wayne_Gretzky_Drive",
];

/// 6 exact-match shared documents flagged as component-tainted in `WM-01A W0`.
pub const W0_COMPONENT_TAINTED_6: [&str; 6] = [
    "atlas:document:craft-v5:15328533",
    "atlas:document:craft-v5:16255782",
    "atlas:document:re-docred:train_revised:0659_Wigram_baronets",
    "atlas:document:re-docred:train_revised:1179_Exile_Casualty",
    "atlas:document:re-docred:train_revised:1897_Synn_ve_Svab",
    "atlas:document:re-docred:train_revised:2483_Groat_Road",
];

/// 4 `LA-02 DA-SELECT` CRAFT documents sharing a `DV-BANKV2-00` 6-gram component (`dv2:comp:0005`
/// or `dv2:comp:0011`) with an `LA-02 DA-FRESH` document.
pub const DV2_COMP_FRESH_TAINTED_DA_SELECT_4: [&str; 4] = [
    "atlas:document:craft-v5:15040800",
    "atlas:document:craft-v5:16110338",
    "atlas:document:craft-v5:16579849",
    "atlas:document:craft-v5:17022820",
];

/// Permitted consumer partitions for `WM-01A W1-W2`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum PermittedConsumerPartition {
    DaReg,
    DaSelect,
}

impl PermittedConsumerPartition {
    pub fn parse(raw: &str) -> Result<Self, String> {
        let norm = raw.trim().to_ascii_uppercase();
        if norm.contains("FRESH") || norm.contains("EVAL_FRESH") || norm.contains("AG_NATURAL_FRESH") {
            return Err(format!("FIREWALL_FORBIDDEN_FRESH_PARTITION: {raw}"));
        }
        match norm.as_str() {
            "DA-REG" => Ok(Self::DaReg),
            "DA-SELECT" => Ok(Self::DaSelect),
            "DA-ACQ" | "DA-CAL" => Err(format!(
                "PARTITION_RESERVED_NOT_PERMITTED_IN_WM01A_W1_W2: {raw}"
            )),
            _ => Err(format!("UNRECOGNIZED_OR_FORBIDDEN_PARTITION: {raw}")),
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::DaReg => "DA-REG",
            Self::DaSelect => "DA-SELECT",
        }
    }
}

/// Cross-bank component quarantine policy applied by the consumer adapter.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ConsumerQuarantinePolicy {
    /// Governing `LA-02` canonical split (`326 DA-REG`, `164 DA-SELECT`); blocks the 14 reverse
    /// `LA-02 DA-FRESH` roots, `GUM_court_mental`, `SciER`, and `M1_LLM_ASSISTED`.
    La02Canonical,
    /// Stricter cross-bank union: additionally quarantines the 4 `DA-SELECT` CRAFT docs sharing
    /// `dv2:comp:0005`/`dv2:comp:0011` with `LA-02 DA-FRESH` (`160 DA-SELECT` remaining).
    StrictCrossBankComponentQuarantine,
}

/// Explicit semantic separation for `CRAFT` ontologies (zero `K=4` named-entity admission).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum CraftSemanticRole {
    /// `CL`, `SO`, `UBERON`: grounded nominal biological/anatomical/sequence concepts.
    GroundedNominalConcept,
    /// `PR`, `CHEBI`, `NCBITaxon`, `MONDO`: domain biomedical OOO concepts.
    BiomedicalOooConcept,
    /// Ungrounded coreference-only mention (`common_nominal`, `pronominal_mention`, `discourse_referent`).
    CoreferenceOnly,
}

impl CraftSemanticRole {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::GroundedNominalConcept => "GROUNDED_NOMINAL_CONCEPT",
            Self::BiomedicalOooConcept => "BIOMEDICAL_OOO_CONCEPT",
            Self::CoreferenceOnly => "COREFERENCE_ONLY",
        }
    }
}

/// Classify a `CRAFT` observation into its non-`K=4` scientific role.
pub fn classify_craft_observation_role(
    native_label: &str,
    entity_supervision_available: bool,
) -> Result<CraftSemanticRole, String> {
    if !entity_supervision_available {
        return Ok(CraftSemanticRole::CoreferenceOnly);
    }
    let ont = native_label.split(':').next().unwrap_or("").trim();
    match ont {
        "CL" | "SO" | "UBERON" => Ok(CraftSemanticRole::GroundedNominalConcept),
        "PR" | "CHEBI" | "NCBITaxon" | "MONDO" => Ok(CraftSemanticRole::BiomedicalOooConcept),
        _ => Err(format!("UNRECOGNIZED_CRAFT_ONTOLOGY: {native_label}")),
    }
}

/// Policy comparator arm ingested by `WM-01A`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum RecognitionPolicyArm {
    /// Official `DV-RV-01` policy (`use_deferral = true`, `tau_defer = 0.40`).
    OfficialDeferralOn,
    /// Explicit `OA10` diagnostic comparator (`use_deferral = false`).
    DiagnosticOa10NoDeferral,
}

impl RecognitionPolicyArm {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::OfficialDeferralOn => "OFFICIAL_USE_DEFERRAL_TRUE",
            Self::DiagnosticOa10NoDeferral => "OA10_DIAGNOSTIC_USE_DEFERRAL_FALSE",
        }
    }
}

/// Normalized discourse relationship categories.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum DiscourseRelationType {
    Identity,
    Apposition,
    Copular,
    Bridging,
    Containment,
    SemanticRelation,
}

/// Relationship observability regime separating writer-gold from causal-at-t.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum ObservabilityRegime {
    StandardLocal,
    OmniscientWriterGold,
    CausalObservableAtT,
}

/// Raw diagnostic candidate output from `DV-RV-01` (`DiagnosticAllHeads` obligation).
#[derive(Clone, Debug)]
pub struct DvRv01DiagnosticCandidate {
    pub start_byte: u32,
    pub end_byte: u32,
    pub tok_start: u32,
    pub tok_end: u32,
    pub sentence_id: u32,
    pub z_e: f64,
    pub q: f64,
    pub admitted_pre_bc1: bool,
    pub bc1_pruned: bool,
    pub admitted_post_bc1: bool,
    pub z_t: [f64; 4],
    pub type_probs: [f64; 4],
    pub best_type: EntityClass,
    pub best_type_prob: f64,
    pub second_type_prob: f64,
    pub z_u: f64,
    pub u: f64,
    pub official_disposition: RecognitionDisposition,
    pub oa10_disposition: RecognitionDisposition,
    pub base_feat_count: usize,
    pub rf3_feat_count: usize,
    pub rf1_feat_count: usize,
}

impl DvRv01DiagnosticCandidate {
    pub fn disposition_for(&self, arm: RecognitionPolicyArm) -> RecognitionDisposition {
        match arm {
            RecognitionPolicyArm::OfficialDeferralOn => self.official_disposition,
            RecognitionPolicyArm::DiagnosticOa10NoDeferral => self.oa10_disposition,
        }
    }

    /// Construct directly from a pair of `DiagnosticAllHeads` records (`DeferralOn` + `DeferralOffOa10`).
    pub fn from_diagnostic_pair(
        official: &DiagnosticCandidateRecord,
        oa10: &DiagnosticCandidateRecord,
        sentence_id: u32,
    ) -> Self {
        let mut probs = official.conditional_type_probs;
        let (best_idx, best_tp) = official.best_type();
        probs.sort_by(|a, b| b.total_cmp(a));
        let second_tp = probs[1];
        let admitted_pre_bc1 = official.admission_decision == AdmissionDecision::Admitted;
        let bc1_pruned = official.boundary_decision == BoundaryDecision::SuppressedByBc1;
        let admitted_post_bc1 = admitted_pre_bc1 && !bc1_pruned;

        Self {
            start_byte: official.start_byte,
            end_byte: official.end_byte,
            tok_start: official.tok_start,
            tok_end: official.tok_end,
            sentence_id,
            z_e: official.admission_logit,
            q: official.calibrated_admission_prob,
            admitted_pre_bc1,
            bc1_pruned,
            admitted_post_bc1,
            z_t: official.conditional_type_logits,
            type_probs: official.conditional_type_probs,
            best_type: EntityClass::from_index(best_idx),
            best_type_prob: best_tp,
            second_type_prob: second_tp,
            z_u: official.ontology_support_logit,
            u: official.ontology_support_prob,
            official_disposition: official.final_recognition_decision,
            oa10_disposition: oa10.final_recognition_decision,
            base_feat_count: official.base_features.len(),
            rf3_feat_count: official.rf3_features.len(),
            rf1_feat_count: official.rf1_features.len(),
        }
    }

    /// Derive both official (`use_deferral=true`) and `OA10` (`use_deferral=false`) decisions from a
    /// single `DiagnosticCandidateRecord` emitted under `DeferralOn`.
    pub fn from_official_record(official: &DiagnosticCandidateRecord, sentence_id: u32) -> Self {
        let (best_idx, _) = official.best_type();
        let best_type = EntityClass::from_index(best_idx);
        let admitted_pre_bc1 = official.admission_decision == AdmissionDecision::Admitted;
        let bc1_pruned = official.boundary_decision == BoundaryDecision::SuppressedByBc1;
        let admitted_post_bc1 = admitted_pre_bc1 && !bc1_pruned;
        let oa10_disp = match official.final_recognition_decision {
            RecognitionDisposition::EntityTypeUnknown if admitted_post_bc1 => {
                RecognitionDisposition::EntityTyped(best_type)
            }
            other => other,
        };
        let mut rec = Self::from_diagnostic_pair(official, official, sentence_id);
        rec.oa10_disposition = oa10_disp;
        rec
    }
}

/// Gold observation record from `LA-02` / `DV-BANKV2-00` non-fresh views.
#[derive(Clone, Debug)]
pub struct GoldObservationRecord {
    pub observation_id: String,
    pub start_byte: u32,
    pub end_byte: u32,
    pub surface_text: String,
    pub native_label: String,
    pub mention_kind: String,
    pub mapped_type: Option<EntityClass>,
    pub entity_target: Option<bool>,
    pub entity_supervision_available: bool,
    pub type_supervision_available: bool,
    pub identity_supervision_available: bool,
    pub ontology_supported: Option<bool>,
    pub annotation_authority: String,
    pub coverage_status: String,
    pub identity_cluster_id: Option<String>,
    pub nesting_depth: u16,
}

/// Raw discourse relationship edge (pre-firewall filtering).
#[derive(Clone, Debug)]
pub struct RawDiscourseEdge {
    pub relationship_id: String,
    pub source_occ_id: String,
    pub target_occ_id: String,
    pub rel_type: DiscourseRelationType,
    pub observability_regime: ObservabilityRegime,
    pub annotation_authority: String,
    pub sentence_distance: usize,
    pub paragraph_distance: usize,
    pub token_distance: usize,
    pub causal_lexical_support: bool,
    pub permitted_lanes: Vec<String>,
}

/// Verified discourse relationship edge retained after `M1_LLM_ASSISTED` & `LA2-X` firewall.
#[derive(Clone, Debug)]
pub struct DiscourseRelationEdge {
    pub relationship_id: String,
    pub source_occ_id: String,
    pub target_occ_id: String,
    pub rel_type: DiscourseRelationType,
    pub observability_regime: ObservabilityRegime,
    pub annotation_authority: String,
    pub sentence_distance: usize,
    pub paragraph_distance: usize,
    pub token_distance: usize,
    pub causal_lexical_support: bool,
}

/// Input payload passed into `DvRv01Consumer::bind_document`.
pub struct RawConsumerDocInput<'a> {
    pub document_id: &'a str,
    pub root_id: &'a str,
    pub component_root_id: &'a str,
    pub source_id: &'a str,
    pub partition: &'a str,
    pub text: &'a str,
    pub claimed_text_sha256: &'a str,
    pub sentence_spans: Vec<(u32, u32)>,
    pub paragraph_spans: Vec<(u32, u32)>,
    pub partially_annotated: bool,
    pub diagnostic_candidates: Vec<DvRv01DiagnosticCandidate>,
    pub raw_p6_spans: Vec<(u32, u32)>,
    pub token_spans: Vec<TokenSpan>,
    pub gold_observations: Vec<GoldObservationRecord>,
    pub raw_relations: Vec<RawDiscourseEdge>,
}

/// Outcome of a bound candidate/observation under a specific `RecognitionPolicyArm`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum CandidateEvalOutcome {
    HitExactTyped,
    HitExactOoo,
    MisTyped,
    DeferredUnknown,
    MisroutedToOoo,
    FalseNegativeUnproposed,
    FalseNegativeBelowTauExist,
    FalseNegativeBc1Pruned,
    FalsePositivePartialBoundary,
    FalsePositiveExpandedBoundary,
    FalsePositiveBackground,
    UnannotatedUnknownStatus,
    OutOfTaskOrNonEntityTrueNeg,
}

/// Unified bound observation combining `DV-RV-01` diagnostics + gold authority metadata.
#[derive(Clone, Debug)]
pub struct Wm01aCandidateObs {
    pub start_byte: u32,
    pub end_byte: u32,
    pub tok_start: u32,
    pub tok_end: u32,
    pub sentence_id: u32,
    pub paragraph_id: u32,
    pub surface_text: String,
    pub accessibility_residual: AccessibilityResidual,
    pub diag: Option<DvRv01DiagnosticCandidate>,
    pub gold_obs_id: Option<String>,
    pub gold_mapped_type: Option<EntityClass>,
    pub is_gold_entity: bool,
    pub is_gold_typed: bool,
    pub is_gold_ooo: bool,
    pub is_out_of_task: bool,
    pub craft_role: Option<CraftSemanticRole>,
    pub identity_cluster_id: Option<String>,
    pub nesting_depth: u16,
    pub overlaps_gold_entity: bool,
    pub expands_gold_entity: bool,
    pub official_outcome: CandidateEvalOutcome,
    pub oa10_outcome: CandidateEvalOutcome,
}

impl Wm01aCandidateObs {
    pub fn outcome_for(&self, arm: RecognitionPolicyArm) -> CandidateEvalOutcome {
        match arm {
            RecognitionPolicyArm::OfficialDeferralOn => self.official_outcome,
            RecognitionPolicyArm::DiagnosticOa10NoDeferral => self.oa10_outcome,
        }
    }

    pub fn disposition_for(&self, arm: RecognitionPolicyArm) -> RecognitionDisposition {
        self.diag
            .as_ref()
            .map_or(RecognitionDisposition::NonEntity, |d| d.disposition_for(arm))
    }
}

/// Bound, firewall-validated document consumed by `WM-01A W1` & `W2`.
#[derive(Clone, Debug)]
pub struct Wm01aRecognizedDoc {
    pub document_id: String,
    pub root_id: String,
    pub component_root_id: String,
    pub source_id: String,
    pub partition: PermittedConsumerPartition,
    pub text: String,
    pub text_sha256: String,
    pub sentence_spans: Vec<(u32, u32)>,
    pub paragraph_spans: Vec<(u32, u32)>,
    pub partially_annotated: bool,
    pub candidates: Vec<Wm01aCandidateObs>,
    pub gold_observations: Vec<GoldObservationRecord>,
    pub relations: Vec<DiscourseRelationEdge>,
    pub stripped_llm_edges: usize,
}

/// Core consumer trait binding downstream campaigns to `DV-RV-01` diagnostic outputs.
pub trait DvRv01Consumer {
    fn consumer_id(&self) -> &'static str;
    fn enforce_authority(&self, doc: &Wm01aRecognizedDoc) -> Result<(), String>;
    fn bind_document(&self, raw: RawConsumerDocInput<'_>) -> Result<Wm01aRecognizedDoc, String>;
}

/// Concrete `WM-01A` consumer adapter enforcing `LA-02` + `DV-BANKV2-00 V01.2` firewalls.
#[derive(Clone, Copy, Debug)]
pub struct Wm01aConsumer {
    pub quarantine_policy: ConsumerQuarantinePolicy,
}

impl Default for Wm01aConsumer {
    fn default() -> Self {
        Self {
            quarantine_policy: ConsumerQuarantinePolicy::StrictCrossBankComponentQuarantine,
        }
    }
}

fn find_container_index(spans: &[(u32, u32)], byte_pos: u32) -> u32 {
    for (idx, &(s, e)) in spans.iter().enumerate() {
        if s <= byte_pos && byte_pos < e {
            return idx as u32;
        }
    }
    for (idx, &(s, _)) in spans.iter().enumerate() {
        if byte_pos < s {
            return idx.saturating_sub(1) as u32;
        }
    }
    spans.len().saturating_sub(1) as u32
}

fn classify_eval_outcome(
    diag: Option<&DvRv01DiagnosticCandidate>,
    arm: RecognitionPolicyArm,
    gold_obs: Option<&GoldObservationRecord>,
    partially_annotated: bool,
    overlaps_gold: bool,
    expands_gold: bool,
) -> CandidateEvalOutcome {
    let disp = diag.map_or(RecognitionDisposition::NonEntity, |d| d.disposition_for(arm));
    let admitted = disp.is_admitted_entity();

    if let Some(g) = gold_obs {
        let is_ent = g.entity_supervision_available && g.entity_target == Some(true);
        let is_ooo = is_ent && !g.type_supervision_available && g.ontology_supported == Some(false);
        let is_typed = is_ent && g.type_supervision_available && g.mapped_type.is_some();
        if is_ent {
            if !admitted {
                return match diag {
                    None => CandidateEvalOutcome::FalseNegativeUnproposed,
                    Some(d) if d.admitted_pre_bc1 && d.bc1_pruned => {
                        CandidateEvalOutcome::FalseNegativeBc1Pruned
                    }
                    Some(_) => CandidateEvalOutcome::FalseNegativeBelowTauExist,
                };
            }
            if is_ooo {
                return match disp {
                    RecognitionDisposition::EntityOutOfOntology => CandidateEvalOutcome::HitExactOoo,
                    RecognitionDisposition::EntityTypeUnknown => CandidateEvalOutcome::DeferredUnknown,
                    _ => CandidateEvalOutcome::MisTyped,
                };
            }
            if is_typed {
                let gt = g.mapped_type.unwrap();
                return match disp {
                    RecognitionDisposition::EntityTyped(pred) if pred == gt => {
                        CandidateEvalOutcome::HitExactTyped
                    }
                    RecognitionDisposition::EntityTyped(_) => CandidateEvalOutcome::MisTyped,
                    RecognitionDisposition::EntityTypeUnknown => CandidateEvalOutcome::DeferredUnknown,
                    RecognitionDisposition::EntityOutOfOntology => CandidateEvalOutcome::MisroutedToOoo,
                    _ => CandidateEvalOutcome::MisTyped,
                };
            }
            return CandidateEvalOutcome::HitExactOoo;
        }
        // Known out-of-task / non-entity gold row
        if !admitted {
            return CandidateEvalOutcome::OutOfTaskOrNonEntityTrueNeg;
        }
        return if expands_gold {
            CandidateEvalOutcome::FalsePositiveExpandedBoundary
        } else if overlaps_gold {
            CandidateEvalOutcome::FalsePositivePartialBoundary
        } else {
            CandidateEvalOutcome::FalsePositiveBackground
        };
    }

    if !admitted {
        return CandidateEvalOutcome::OutOfTaskOrNonEntityTrueNeg;
    }
    if partially_annotated && !overlaps_gold {
        return CandidateEvalOutcome::UnannotatedUnknownStatus;
    }
    if expands_gold {
        CandidateEvalOutcome::FalsePositiveExpandedBoundary
    } else if overlaps_gold {
        CandidateEvalOutcome::FalsePositivePartialBoundary
    } else {
        CandidateEvalOutcome::FalsePositiveBackground
    }
}

impl Wm01aConsumer {
    /// Enforce document-level, source-level, and cross-bank quarantine rules.
    pub fn validate_doc_authority(
        &self,
        document_id: &str,
        source_id: &str,
        partition: &str,
    ) -> Result<PermittedConsumerPartition, String> {
        let part = PermittedConsumerPartition::parse(partition)?;
        let src_lower = source_id.to_ascii_lowercase();
        if src_lower.contains("scier") || src_lower.contains("re2") {
            return Err(format!("FORBIDDEN_SOURCE_IN_WM01A: {source_id} ({document_id})"));
        }
        if document_id == GUM_COURT_MENTAL_EXCLUDED {
            return Err(format!("EXCLUDED_DA_REG_DOCUMENT: {document_id}"));
        }
        if LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14.contains(&document_id) {
            return Err(format!(
                "QUARANTINED_LA02_FRESH_EXPOSED_IN_V2: {document_id}"
            ));
        }
        if matches!(
            self.quarantine_policy,
            ConsumerQuarantinePolicy::StrictCrossBankComponentQuarantine
        ) && part == PermittedConsumerPartition::DaSelect
            && DV2_COMP_FRESH_TAINTED_DA_SELECT_4.contains(&document_id)
        {
            return Err(format!(
                "QUARANTINED_DV2_COMP_FRESH_TAINT_IN_DA_SELECT: {document_id}"
            ));
        }
        Ok(part)
    }

    fn validate_gold_observations(
        &self,
        source_id: &str,
        observations: &[GoldObservationRecord],
    ) -> Result<(), String> {
        let is_craft = source_id.to_ascii_lowercase().contains("craft");
        for g in observations {
            if g.annotation_authority == "M1_LLM_ASSISTED"
                || g.annotation_authority == "M1"
                || g.annotation_authority == "synthetic_llm"
            {
                return Err(format!(
                    "FORBIDDEN_LLM_AUTHORITY_OBSERVATION: {}",
                    g.observation_id
                ));
            }
            if is_craft {
                if g.type_supervision_available || g.mapped_type.is_some() {
                    return Err(format!(
                        "CRAFT_K4_SUPERVISION_LEAKAGE: {} has type_sup={} mapped_type={:?}",
                        g.observation_id, g.type_supervision_available, g.mapped_type
                    ));
                }
                let _ = classify_craft_observation_role(
                    &g.native_label,
                    g.entity_supervision_available,
                )?;
            }
        }
        Ok(())
    }
}

impl DvRv01Consumer for Wm01aConsumer {
    fn consumer_id(&self) -> &'static str {
        WM01A_CONSUMER_CONTRACT_VERSION
    }

    fn enforce_authority(&self, doc: &Wm01aRecognizedDoc) -> Result<(), String> {
        let _ = self.validate_doc_authority(&doc.document_id, &doc.source_id, doc.partition.as_str())?;
        self.validate_gold_observations(&doc.source_id, &doc.gold_observations)?;
        for e in &doc.relations {
            if e.annotation_authority == "M1_LLM_ASSISTED" {
                return Err(format!("FORBIDDEN_M1_LLM_EDGE_RETAINED: {}", e.relationship_id));
            }
        }
        Ok(())
    }

    fn bind_document(&self, raw: RawConsumerDocInput<'_>) -> Result<Wm01aRecognizedDoc, String> {
        let part = self.validate_doc_authority(raw.document_id, raw.source_id, raw.partition)?;
        let actual_sha = sha256::hex(&sha256::digest(raw.text.as_bytes()));
        if !raw.claimed_text_sha256.is_empty() && raw.claimed_text_sha256 != actual_sha {
            return Err(format!(
                "TEXT_SHA256_MISMATCH on {}: claimed={} actual={}",
                raw.document_id, raw.claimed_text_sha256, actual_sha
            ));
        }
        self.validate_gold_observations(raw.source_id, &raw.gold_observations)?;

        let is_craft = raw.source_id.to_ascii_lowercase().contains("craft");
        let mut gold_by_span: BTreeMap<(u32, u32), &GoldObservationRecord> = BTreeMap::new();
        let mut gold_entity_spans: Vec<(u32, u32)> = Vec::new();
        for g in &raw.gold_observations {
            let key = (g.start_byte, g.end_byte);
            gold_by_span.entry(key).or_insert(g);
            if g.entity_supervision_available && g.entity_target == Some(true) {
                gold_entity_spans.push(key);
            }
        }

        let mut diag_by_span: BTreeMap<(u32, u32), &DvRv01DiagnosticCandidate> = BTreeMap::new();
        for d in &raw.diagnostic_candidates {
            diag_by_span.insert((d.start_byte, d.end_byte), d);
        }

        let raw_p6_set: BTreeSet<(u32, u32)> = raw.raw_p6_spans.iter().copied().collect();
        let p6_starts: BTreeSet<u32> = raw
            .diagnostic_candidates
            .iter()
            .map(|c| c.start_byte)
            .collect();
        let p6_ends: BTreeSet<u32> = raw
            .diagnostic_candidates
            .iter()
            .map(|c| c.end_byte)
            .collect();

        let mut all_spans: BTreeSet<(u32, u32)> = BTreeSet::new();
        for d in &raw.diagnostic_candidates {
            all_spans.insert((d.start_byte, d.end_byte));
        }
        for g in &raw.gold_observations {
            all_spans.insert((g.start_byte, g.end_byte));
        }

        let mut candidates = Vec::with_capacity(all_spans.len());
        for span in all_spans {
            let (sb, eb) = span;
            let diag = diag_by_span.get(&span).copied();
            let gold = gold_by_span.get(&span).copied();

            let (ts, te, sent_id) = if let Some(d) = diag {
                (d.tok_start, d.tok_end, d.sentence_id)
            } else if let Some((s_i, e_i)) = token_bounds_for_mention(&raw.token_spans, sb, eb) {
                (
                    s_i as u32,
                    e_i as u32,
                    raw.token_spans[s_i].sentence_id,
                )
            } else {
                (0, 0, find_container_index(&raw.sentence_spans, sb))
            };
            let par_id = find_container_index(&raw.paragraph_spans, sb);
            let surface_text = raw
                .text
                .get(sb as usize..eb as usize)
                .unwrap_or("")
                .to_string();

            let residual = if diag.is_some() {
                AccessibilityResidual::AccessibleExact
            } else if let Some((s_i, e_i)) = token_bounds_for_mention(&raw.token_spans, sb, eb) {
                let n_toks = e_i - s_i;
                if n_toks == 0 {
                    AccessibilityResidual::SourceCoordinateUnresolved
                } else if raw.token_spans[s_i].sentence_id != raw.token_spans[e_i - 1].sentence_id {
                    AccessibilityResidual::SentenceGeometryBlocked
                } else if n_toks > 6 {
                    AccessibilityResidual::NativeLengthUnsupported
                } else if raw_p6_set.contains(&span) {
                    AccessibilityResidual::ProposalBudgetExcluded
                } else {
                    let hs = p6_starts.contains(&sb);
                    let he = p6_ends.contains(&eb);
                    match (hs, he) {
                        (false, true) => AccessibilityResidual::BoundaryStartMissing,
                        (true, false) => AccessibilityResidual::BoundaryEndMissing,
                        (true, true) => AccessibilityResidual::EndpointCompatibilityRejected,
                        (false, false) => AccessibilityResidual::RepresentableNotProposed,
                    }
                }
            } else if sb >= eb || (eb as usize) > raw.text.len() {
                AccessibilityResidual::SourceCoordinateUnresolved
            } else {
                AccessibilityResidual::NativeTokenBoundaryMismatch
            };

            let mut overlaps_gold = false;
            let mut expands_gold = false;
            for &(gs, ge) in &gold_entity_spans {
                if (sb, eb) != (gs, ge) && sb < ge && gs < eb {
                    overlaps_gold = true;
                    if sb <= gs && eb >= ge {
                        expands_gold = true;
                    }
                }
            }

            let craft_role = if is_craft {
                gold.and_then(|g| {
                    classify_craft_observation_role(&g.native_label, g.entity_supervision_available).ok()
                })
            } else {
                None
            };

            let is_gold_entity = gold.is_some_and(|g| g.entity_supervision_available && g.entity_target == Some(true));
            let is_gold_typed = gold.is_some_and(|g| g.entity_supervision_available && g.entity_target == Some(true) && g.type_supervision_available && g.mapped_type.is_some());
            let is_gold_ooo = gold.is_some_and(|g| is_gold_entity && !g.type_supervision_available && g.ontology_supported == Some(false));
            let is_out_of_task = gold.is_some_and(|g| !g.entity_supervision_available || g.entity_target == Some(false));

            let official_outcome = classify_eval_outcome(
                diag,
                RecognitionPolicyArm::OfficialDeferralOn,
                gold,
                raw.partially_annotated,
                overlaps_gold,
                expands_gold,
            );
            let oa10_outcome = classify_eval_outcome(
                diag,
                RecognitionPolicyArm::DiagnosticOa10NoDeferral,
                gold,
                raw.partially_annotated,
                overlaps_gold,
                expands_gold,
            );

            candidates.push(Wm01aCandidateObs {
                start_byte: sb,
                end_byte: eb,
                tok_start: ts,
                tok_end: te,
                sentence_id: sent_id,
                paragraph_id: par_id,
                surface_text,
                accessibility_residual: residual,
                diag: diag.cloned(),
                gold_obs_id: gold.map(|g| g.observation_id.clone()),
                gold_mapped_type: gold.and_then(|g| g.mapped_type),
                is_gold_entity,
                is_gold_typed,
                is_gold_ooo,
                is_out_of_task,
                craft_role,
                identity_cluster_id: gold.and_then(|g| g.identity_cluster_id.clone()),
                nesting_depth: gold.map_or(0, |g| g.nesting_depth),
                overlaps_gold_entity: overlaps_gold,
                expands_gold_entity: expands_gold,
                official_outcome,
                oa10_outcome,
            });
        }

        // Filter out M1_LLM_ASSISTED & LA2-X edges cleanly
        let mut relations = Vec::with_capacity(raw.raw_relations.len());
        let mut stripped_llm_edges = 0usize;
        for r in raw.raw_relations {
            let is_llm = r.annotation_authority == "M1_LLM_ASSISTED"
                || r.annotation_authority == "M1"
                || (!r.permitted_lanes.is_empty()
                    && r.permitted_lanes.iter().all(|l| l == "LA2-X"));
            if is_llm {
                stripped_llm_edges += 1;
                continue;
            }
            relations.push(DiscourseRelationEdge {
                relationship_id: r.relationship_id,
                source_occ_id: r.source_occ_id,
                target_occ_id: r.target_occ_id,
                rel_type: r.rel_type,
                observability_regime: r.observability_regime,
                annotation_authority: r.annotation_authority,
                sentence_distance: r.sentence_distance,
                paragraph_distance: r.paragraph_distance,
                token_distance: r.token_distance,
                causal_lexical_support: r.causal_lexical_support,
            });
        }

        let doc = Wm01aRecognizedDoc {
            document_id: raw.document_id.to_string(),
            root_id: raw.root_id.to_string(),
            component_root_id: raw.component_root_id.to_string(),
            source_id: raw.source_id.to_string(),
            partition: part,
            text: raw.text.to_string(),
            text_sha256: actual_sha,
            sentence_spans: raw.sentence_spans,
            paragraph_spans: raw.paragraph_spans,
            partially_annotated: raw.partially_annotated,
            candidates,
            gold_observations: raw.gold_observations,
            relations,
            stripped_llm_edges,
        };
        self.enforce_authority(&doc)?;
        Ok(doc)
    }
}

/// Score all `P6_UNION_B02` candidates with a frozen `ComposedCapsule` (`DiagnosticAllHeads`),
/// preserving exact `f64` accumulation order from `ComposedCapsule::execute_flat_deferred` while
/// emitting BOTH `use_deferral=true` (official) and `OA10` (`use_deferral=false`) decisions.
pub fn diagnose_document_with_capsule(
    text: &str,
    sys: &RidgeSystem,
    univ: &HeadSpecificUniverse,
    cap: &ComposedCapsule,
) -> (Vec<DvRv01DiagnosticCandidate>, Vec<(u32, u32)>, Vec<TokenSpan>, Vec<(u32, u32)>) {
    let policy = SentencePolicy::UnicodeClosingQuotes;
    let p6_b02 = sys.p6_thresholds[1].1;
    let (canon, offsets) = normalize::canonicalize(text);
    let mut vocab = sys.proposer.vocab.fork();
    let (toks, sents) = tokenize_canonical_with_policy(text, &canon, &offsets, &mut vocab, policy);

    let raw = sys.propose_p6_raw(text, &toks, policy, -4.0, true, true, true);
    let raw_p6_spans: Vec<(u32, u32)> = raw
        .iter()
        .map(|c| (c.span.start_byte, c.span.end_byte))
        .collect();
    let (kept, _) = sys.apply_p0_preserving_cutoff(raw, p6_b02);
    let spans: Vec<CandidateSpan> = kept.into_iter().map(|c| c.span).collect();

    let ctx = DocContext::build(
        text,
        &toks,
        &sents,
        sys.proposer.vocab.base_len(),
        &sys.idf,
        &sys.proposer.vocab,
    );

    let mut out = Vec::with_capacity(spans.len());
    let mut scratch_base: Vec<(u32, f32)> = Vec::with_capacity(48);
    let mut tmp_rf1: Vec<(u64, f32)> = Vec::with_capacity(8);

    for c in &spans {
        scratch_base.clear();
        let mut z_e = cap.b_e as f64;
        let mut rf3_cnt = 0usize;
        emit_candidate_features(&ctx, c, LaneMask::ALL, |k, v| {
            if let Some(fid) = univ.map_base.get(k) {
                z_e += cap.w_e[fid as usize] as f64 * (v as f64);
                scratch_base.push((fid, v));
            }
        });
        if cap.cfg.adm_rf3 {
            emit_rf3_inline(text, &toks, c, |k, v| {
                if let Some(fid) = univ.map_rf3.get(k) {
                    z_e += cap.w_e[fid as usize] as f64 * (v as f64);
                    rf3_cnt += 1;
                }
            });
        }
        let q = cap.apply_exist_prob(z_e);
        let admitted_pre_bc1 = q >= cap.tau_exist;

        let mut z_t = [
            cap.b_t[0] as f64,
            cap.b_t[1] as f64,
            cap.b_t[2] as f64,
            cap.b_t[3] as f64,
        ];
        let mut z_u = cap.b_u as f64;
        for &(fid, v) in &scratch_base {
            let fv = v as f64;
            let row = cap.w_t[fid as usize];
            z_t[0] += row[0] as f64 * fv;
            z_t[1] += row[1] as f64 * fv;
            z_t[2] += row[2] as f64 * fv;
            z_t[3] += row[3] as f64 * fv;
            z_u += cap.w_u[fid as usize] as f64 * fv;
        }
        let mut rf1_cnt = 0usize;
        if cap.cfg.typ_rf1 || (cap.cfg.onto_rf1 && cap.cfg.use_u4) {
            tmp_rf1.clear();
            emit_rf1_diag(text, c, &mut tmp_rf1);
            for &(k, v) in &tmp_rf1 {
                if let Some(fid) = univ.map_rf1.get(k) {
                    rf1_cnt += 1;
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
            }
        }

        let u = if cap.cfg.use_u4 {
            stable_sigmoid(z_u).unwrap_or(0.5)
        } else {
            1.0
        };
        let (r_probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
        let mut best_t = 0usize;
        let mut second_t = 1usize;
        if r_probs[1] > r_probs[0] {
            best_t = 1;
            second_t = 0;
        }
        for k in 2..4 {
            if r_probs[k] > r_probs[best_t] {
                second_t = best_t;
                best_t = k;
            } else if r_probs[k] > r_probs[second_t] {
                second_t = k;
            }
        }
        let best_tp = r_probs[best_t];
        let second_tp = r_probs[second_t];
        let best_type = EntityClass::from_index(best_t);

        let (official_disp, oa10_disp) = if !admitted_pre_bc1 {
            (RecognitionDisposition::NonEntity, RecognitionDisposition::NonEntity)
        } else if cap.cfg.use_u4 && u < cap.tau_u {
            (
                RecognitionDisposition::EntityOutOfOntology,
                RecognitionDisposition::EntityOutOfOntology,
            )
        } else {
            let off = if best_tp < cap.tau_defer {
                RecognitionDisposition::EntityTypeUnknown
            } else {
                RecognitionDisposition::EntityTyped(best_type)
            };
            (off, RecognitionDisposition::EntityTyped(best_type))
        };

        out.push(DvRv01DiagnosticCandidate {
            start_byte: c.start_byte,
            end_byte: c.end_byte,
            tok_start: c.tok_start,
            tok_end: c.tok_end,
            sentence_id: c.sentence_id,
            z_e,
            q,
            admitted_pre_bc1,
            bc1_pruned: false,
            admitted_post_bc1: admitted_pre_bc1,
            z_t,
            type_probs: r_probs,
            best_type,
            best_type_prob: best_tp,
            second_type_prob: second_tp,
            z_u,
            u,
            official_disposition: official_disp,
            oa10_disposition: oa10_disp,
            base_feat_count: scratch_base.len(),
            rf3_feat_count: rf3_cnt,
            rf1_feat_count: rf1_cnt,
        });
    }

    if cap.cfg.use_bc1 && !out.is_empty() {
        let qs: Vec<f64> = out.iter().map(|c| c.q).collect();
        let pre: Vec<bool> = out.iter().map(|c| c.admitted_pre_bc1).collect();
        let bounds: Vec<(u32, u32, u32, u32)> = out
            .iter()
            .map(|c| (c.start_byte, c.end_byte, c.tok_start, c.tok_end))
            .collect();
        for i in 0..out.len() {
            if !pre[i] || bounds[i].3.saturating_sub(bounds[i].2) < 4 {
                continue;
            }
            for j in 0..out.len() {
                if i == j || !pre[j] {
                    continue;
                }
                if bounds[i].0 <= bounds[j].0
                    && bounds[j].1 <= bounds[i].1
                    && qs[j] > qs[i] + 0.08
                {
                    out[i].bc1_pruned = true;
                    out[i].admitted_post_bc1 = false;
                    out[i].official_disposition = RecognitionDisposition::NonEntity;
                    out[i].oa10_disposition = RecognitionDisposition::NonEntity;
                    break;
                }
            }
        }
    }

    (out, raw_p6_spans, toks, sents)
}

#[inline]
fn fnv1a_rf1_tag(tag: u64, bytes: &[u8]) -> u64 {
    let mut h = 0xcbf2_9ce4_8422_2325u64 ^ tag.wrapping_mul(0x9e37_79b9_7f4a_7c15);
    for &b in bytes {
        h ^= b as u64;
        h = h.wrapping_mul(0x1000_0000_01b3);
    }
    h
}

#[inline]
fn emit_rf1_diag(text: &str, cand: &CandidateSpan, out: &mut Vec<(u64, f32)>) {
    let slice = text
        .get(cand.start_byte as usize..cand.end_byte as usize)
        .unwrap_or("");
    if slice.len() < 3 {
        return;
    }
    let lower = slice.to_ascii_lowercase();
    if lower.len() >= 3 {
        let first_w = lower.split_whitespace().next().unwrap_or("");
        let last_w = lower.split_whitespace().last().unwrap_or("");
        let fb = first_w.as_bytes();
        let lwb = last_w.as_bytes();
        if fb.len() >= 3 {
            out.push((fnv1a_rf1_tag(0xA101, &fb[..2]), 0.7));
            out.push((fnv1a_rf1_tag(0xA102, &fb[..3]), 0.7));
        }
        if lwb.len() >= 3 {
            out.push((fnv1a_rf1_tag(0xA103, &lwb[lwb.len() - 2..]), 0.7));
            out.push((fnv1a_rf1_tag(0xA104, &lwb[lwb.len() - 3..]), 0.8));
        }
        if lwb.len() >= 5 {
            out.push((fnv1a_rf1_tag(0xA105, &lwb[lwb.len() - 4..]), 0.8));
        }
    }
}

// ============================================================================
// WM-01A W1: Discourse Opportunity Atlas
// ============================================================================

/// Witness reachability status for an unresolved/deferred/missed gold entity occurrence.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum WitnessReachabilityClass {
    NoWitness,
    PotentialGoldWitnessOnly,
    OperationalWitnessResolvedSameSentence,
    OperationalWitnessResolvedEnlargedWindow,
    OperationalWitnessResolvedLongRange,
    ContradictoryOperationalWitness,
}

impl WitnessReachabilityClass {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::NoWitness => "NO_WITNESS",
            Self::PotentialGoldWitnessOnly => "POTENTIAL_GOLD_WITNESS_ONLY",
            Self::OperationalWitnessResolvedSameSentence => "OPERATIONAL_WITNESS_SAME_SENTENCE",
            Self::OperationalWitnessResolvedEnlargedWindow => {
                "OPERATIONAL_WITNESS_ENLARGED_WINDOW_W3"
            }
            Self::OperationalWitnessResolvedLongRange => "OPERATIONAL_WITNESS_LONG_RANGE",
            Self::ContradictoryOperationalWitness => "CONTRADICTORY_OPERATIONAL_WITNESS",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum SurfaceMatchKind {
    ExactSurface,
    CaseVariant,
    DistinctAlias,
    PronominalOrNominal,
}

impl SurfaceMatchKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::ExactSurface => "EXACT_SURFACE",
            Self::CaseVariant => "CASE_VARIANT",
            Self::DistinctAlias => "DISTINCT_ALIAS",
            Self::PronominalOrNominal => "PRONOMINAL_OR_NOMINAL",
        }
    }
}

#[derive(Clone, Debug, Default)]
pub struct W1DiscourseOpportunityAtlas {
    pub arm_name: String,
    pub total_docs: usize,
    pub total_gold_entities: usize,
    pub total_gold_typed: usize,
    pub total_gold_ooo: usize,
    pub accessibility_residuals: BTreeMap<String, usize>,
    pub outcome_census: BTreeMap<String, usize>,
    pub residual_by_source: BTreeMap<String, BTreeMap<String, usize>>,
    pub craft_role_counts: BTreeMap<String, usize>,
    pub witness_reachability: BTreeMap<String, usize>,
    pub surface_match_counts: BTreeMap<String, usize>,
    pub sentence_distance_buckets: BTreeMap<String, usize>,
    pub paragraph_distance_buckets: BTreeMap<String, usize>,
    pub case_shape_breakdown: BTreeMap<String, usize>,
    pub containment_edges_count: usize,
    pub nested_gold_count: usize,
    pub flat_gold_count: usize,
    pub nested_bc1_pruned_count: usize,
    pub controlled_twin_surface_groups: usize,
    pub controlled_twin_ambiguous_occurrences: usize,
    pub controlled_twin_with_remote_witness: usize,
    pub contradictory_cluster_count: usize,
}

fn outcome_label(o: CandidateEvalOutcome) -> &'static str {
    match o {
        CandidateEvalOutcome::HitExactTyped => "HIT_EXACT_TYPED",
        CandidateEvalOutcome::HitExactOoo => "HIT_EXACT_OOO",
        CandidateEvalOutcome::MisTyped => "MIS_TYPED",
        CandidateEvalOutcome::DeferredUnknown => "DEFERRED_UNKNOWN",
        CandidateEvalOutcome::MisroutedToOoo => "MISROUTED_TO_OOO",
        CandidateEvalOutcome::FalseNegativeUnproposed => "FN_UNPROPOSED",
        CandidateEvalOutcome::FalseNegativeBelowTauExist => "FN_BELOW_TAU_EXIST",
        CandidateEvalOutcome::FalseNegativeBc1Pruned => "FN_BC1_PRUNED",
        CandidateEvalOutcome::FalsePositivePartialBoundary => "FP_PARTIAL_BOUNDARY",
        CandidateEvalOutcome::FalsePositiveExpandedBoundary => "FP_EXPANDED_BOUNDARY",
        CandidateEvalOutcome::FalsePositiveBackground => "FP_BACKGROUND",
        CandidateEvalOutcome::UnannotatedUnknownStatus => "UNANNOTATED_UNKNOWN_STATUS",
        CandidateEvalOutcome::OutOfTaskOrNonEntityTrueNeg => "TN_OUT_OF_TASK_OR_NON_ENTITY",
    }
}

fn classify_surface_relation(a: &str, b: &str) -> SurfaceMatchKind {
    if a == b {
        SurfaceMatchKind::ExactSurface
    } else if a.eq_ignore_ascii_case(b) {
        SurfaceMatchKind::CaseVariant
    } else {
        let lower = b.to_ascii_lowercase();
        if matches!(
            lower.as_str(),
            "he" | "him" | "his" | "she" | "her" | "it" | "its" | "they" | "them" | "their"
                | "this" | "that" | "these" | "those" | "who" | "which"
        ) {
            SurfaceMatchKind::PronominalOrNominal
        } else {
            SurfaceMatchKind::DistinctAlias
        }
    }
}

fn dist_bucket(sent_dist: usize) -> &'static str {
    match sent_dist {
        0 => "d0_same_sentence",
        1..=3 => "d1_3_local_window",
        4..=10 => "d4_10_mid_range",
        _ => "d_gt_10_long_range",
    }
}

fn is_target_opportunity(o: CandidateEvalOutcome) -> bool {
    matches!(
        o,
        CandidateEvalOutcome::MisTyped
            | CandidateEvalOutcome::DeferredUnknown
            | CandidateEvalOutcome::MisroutedToOoo
            | CandidateEvalOutcome::FalseNegativeUnproposed
            | CandidateEvalOutcome::FalseNegativeBelowTauExist
            | CandidateEvalOutcome::FalseNegativeBc1Pruned
    )
}

/// Compute the full `WM-01A W1` Discourse Opportunity Atlas over bound non-fresh documents.
pub fn compute_w1_discourse_opportunity_atlas(
    docs: &[Wm01aRecognizedDoc],
    arm: RecognitionPolicyArm,
) -> W1DiscourseOpportunityAtlas {
    let mut atlas = W1DiscourseOpportunityAtlas {
        arm_name: arm.as_str().to_string(),
        total_docs: docs.len(),
        ..Default::default()
    };

    // Controlled twins tracker: normalized surface -> set of (doc_idx, cand_idx, gold_label, has_remote_witness)
    let mut surface_twins: BTreeMap<String, Vec<(Option<EntityClass>, bool)>> = BTreeMap::new();

    for doc in docs {
        // Index candidates by observation_id and cluster_id (excluding self-evidence)
        let mut obs_to_cand: BTreeMap<&str, usize> = BTreeMap::new();
        let mut cluster_members: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
        for (ci, c) in doc.candidates.iter().enumerate() {
            if let Some(oid) = c.gold_obs_id.as_deref() {
                obs_to_cand.insert(oid, ci);
            }
            if let Some(cid) = c.identity_cluster_id.as_deref() {
                cluster_members.entry(cid).or_default().push(ci);
            }
            if let Some(role) = c.craft_role {
                *atlas
                    .craft_role_counts
                    .entry(role.as_str().to_string())
                    .or_insert(0) += 1;
            }
            let out_k = outcome_label(c.outcome_for(arm)).to_string();
            *atlas.outcome_census.entry(out_k).or_insert(0) += 1;

            if c.is_gold_entity {
                atlas.total_gold_entities += 1;
                let case_k = if !c.surface_text.is_empty() && c.surface_text.chars().all(|ch| !ch.is_uppercase()) {
                    "lowercase"
                } else if !c.surface_text.is_empty() && c.surface_text.chars().all(|ch| !ch.is_lowercase()) {
                    "uppercase"
                } else {
                    "mixed_or_capitalized"
                };
                *atlas
                    .case_shape_breakdown
                    .entry(case_k.to_string())
                    .or_insert(0) += 1;
                if c.is_gold_typed {
                    atlas.total_gold_typed += 1;
                }
                if c.is_gold_ooo {
                    atlas.total_gold_ooo += 1;
                }
                if c.nesting_depth > 0 {
                    atlas.nested_gold_count += 1;
                    if c.outcome_for(arm) == CandidateEvalOutcome::FalseNegativeBc1Pruned {
                        atlas.nested_bc1_pruned_count += 1;
                    }
                } else {
                    atlas.flat_gold_count += 1;
                }
                let res_s = c.accessibility_residual.as_str().to_string();
                *atlas.accessibility_residuals.entry(res_s.clone()).or_insert(0) += 1;
                *atlas
                    .residual_by_source
                    .entry(doc.source_id.clone())
                    .or_default()
                    .entry(res_s)
                    .or_insert(0) += 1;
            }
        }

        // Adjacency list of discourse edges (`Identity`, `Apposition`, `Copular`, `Bridging`)
        let mut edge_adj: BTreeMap<usize, Vec<(usize, &DiscourseRelationEdge)>> = BTreeMap::new();
        for e in &doc.relations {
            if e.rel_type == DiscourseRelationType::Containment {
                atlas.containment_edges_count += 1;
            }
            if matches!(
                e.rel_type,
                DiscourseRelationType::Identity
                    | DiscourseRelationType::Apposition
                    | DiscourseRelationType::Copular
                    | DiscourseRelationType::Bridging
            ) {
                if let (Some(&si), Some(&ti)) = (
                    obs_to_cand.get(e.source_occ_id.as_str()),
                    obs_to_cand.get(e.target_occ_id.as_str()),
                ) {
                    if si != ti {
                        edge_adj.entry(si).or_default().push((ti, e));
                        edge_adj.entry(ti).or_default().push((si, e));
                    }
                }
            }
        }

        // Check contradictory operational clusters
        for members in cluster_members.values() {
            let mut pred_types = BTreeSet::new();
            for &mi in members {
                if let RecognitionDisposition::EntityTyped(cls) =
                    doc.candidates[mi].disposition_for(arm)
                {
                    pred_types.insert(cls);
                }
            }
            if pred_types.len() > 1 {
                atlas.contradictory_cluster_count += 1;
            }
        }

        for (ci, c) in doc.candidates.iter().enumerate() {
            if !c.is_gold_entity {
                continue;
            }

            // Collect all distinct witness candidates (strictly != ci: zero self-evidence!)
            let mut witness_indices: BTreeSet<usize> = BTreeSet::new();
            if let Some(cid) = c.identity_cluster_id.as_deref() {
                if let Some(ms) = cluster_members.get(cid) {
                    for &mi in ms {
                        if mi != ci {
                            witness_indices.insert(mi);
                        }
                    }
                }
            }
            if let Some(nbs) = edge_adj.get(&ci) {
                for &(nb, _) in nbs {
                    if nb != ci {
                        witness_indices.insert(nb);
                    }
                }
            }

            let has_remote_witness = witness_indices
                .iter()
                .any(|&wi| doc.candidates[wi].sentence_id != c.sentence_id);
            surface_twins
                .entry(c.surface_text.to_ascii_lowercase())
                .or_default()
                .push((c.gold_mapped_type, has_remote_witness));

            if !is_target_opportunity(c.outcome_for(arm)) {
                continue;
            }

            let mut op_witness_types: BTreeSet<EntityClass> = BTreeSet::new();
            let mut min_op_sent_dist: Option<usize> = None;
            let mut min_op_par_dist: Option<usize> = None;
            let mut best_op_surface: Option<SurfaceMatchKind> = None;
            let mut has_any_gold_witness = false;

            for &wi in &witness_indices {
                has_any_gold_witness = true;
                let w = &doc.candidates[wi];
                if let RecognitionDisposition::EntityTyped(pred_cls) = w.disposition_for(arm) {
                    op_witness_types.insert(pred_cls);
                    let sd = (c.sentence_id as isize - w.sentence_id as isize).unsigned_abs();
                    let pd = (c.paragraph_id as isize - w.paragraph_id as isize).unsigned_abs();
                    min_op_sent_dist = Some(min_op_sent_dist.map_or(sd, |m| m.min(sd)));
                    min_op_par_dist = Some(min_op_par_dist.map_or(pd, |m| m.min(pd)));
                    let sk = classify_surface_relation(&c.surface_text, &w.surface_text);
                    if best_op_surface.is_none() || sk == SurfaceMatchKind::ExactSurface {
                        best_op_surface = Some(sk);
                    }
                }
            }

            let reach = if op_witness_types.len() > 1 {
                WitnessReachabilityClass::ContradictoryOperationalWitness
            } else if let Some(sd) = min_op_sent_dist {
                if sd == 0 {
                    WitnessReachabilityClass::OperationalWitnessResolvedSameSentence
                } else if sd <= 3 {
                    WitnessReachabilityClass::OperationalWitnessResolvedEnlargedWindow
                } else {
                    WitnessReachabilityClass::OperationalWitnessResolvedLongRange
                }
            } else if has_any_gold_witness {
                WitnessReachabilityClass::PotentialGoldWitnessOnly
            } else {
                WitnessReachabilityClass::NoWitness
            };

            *atlas
                .witness_reachability
                .entry(reach.as_str().to_string())
                .or_insert(0) += 1;

            if let Some(sk) = best_op_surface {
                *atlas
                    .surface_match_counts
                    .entry(sk.as_str().to_string())
                    .or_insert(0) += 1;
            }
            if let Some(sd) = min_op_sent_dist {
                *atlas
                    .sentence_distance_buckets
                    .entry(dist_bucket(sd).to_string())
                    .or_insert(0) += 1;
            }
            if let Some(pd) = min_op_par_dist {
                let pb = if pd == 0 {
                    "p0_same_paragraph"
                } else {
                    "p_ge_1_cross_paragraph"
                };
                *atlas
                    .paragraph_distance_buckets
                    .entry(pb.to_string())
                    .or_insert(0) += 1;
            }
        }
    }

    for occs in surface_twins.values() {
        let distinct_labels: BTreeSet<Option<EntityClass>> = occs.iter().map(|&(l, _)| l).collect();
        if distinct_labels.len() > 1 {
            atlas.controlled_twin_surface_groups += 1;
            atlas.controlled_twin_ambiguous_occurrences += occs.len();
            atlas.controlled_twin_with_remote_witness +=
                occs.iter().filter(|&&(_, has_rem)| has_rem).count();
        }
    }

    atlas
}

impl W1DiscourseOpportunityAtlas {
    pub fn to_json(&self) -> Json {
        let map_to_json = |m: &BTreeMap<String, usize>| -> Json {
            let mut obj = Json::obj();
            for (k, v) in m {
                obj = obj.put(k, *v);
            }
            obj
        };
        let mut res_by_src_j = Json::obj();
        for (src, inner) in &self.residual_by_source {
            res_by_src_j = res_by_src_j.put(src, map_to_json(inner));
        }
        Json::obj()
            .put("contract", "wm01a.w1-discourse-opportunity-atlas/v1")
            .put("arm", self.arm_name.clone())
            .put("total_docs", self.total_docs)
            .put("total_gold_entities", self.total_gold_entities)
            .put("total_gold_typed", self.total_gold_typed)
            .put("total_gold_ooo", self.total_gold_ooo)
            .put("accessibility_residuals", map_to_json(&self.accessibility_residuals))
            .put("outcome_census", map_to_json(&self.outcome_census))
            .put("residual_by_source", res_by_src_j)
            .put("craft_role_counts", map_to_json(&self.craft_role_counts))
            .put("witness_reachability", map_to_json(&self.witness_reachability))
            .put("surface_match_counts", map_to_json(&self.surface_match_counts))
            .put("sentence_distance_buckets", map_to_json(&self.sentence_distance_buckets))
            .put("paragraph_distance_buckets", map_to_json(&self.paragraph_distance_buckets))
            .put("case_shape_breakdown", map_to_json(&self.case_shape_breakdown))
            .put("containment_edges_count", self.containment_edges_count)
            .put("nested_gold_count", self.nested_gold_count)
            .put("flat_gold_count", self.flat_gold_count)
            .put("nested_bc1_pruned_count", self.nested_bc1_pruned_count)
            .put("controlled_twin_surface_groups", self.controlled_twin_surface_groups)
            .put(
                "controlled_twin_ambiguous_occurrences",
                self.controlled_twin_ambiguous_occurrences,
            )
            .put(
                "controlled_twin_with_remote_witness",
                self.controlled_twin_with_remote_witness,
            )
            .put("contradictory_cluster_count", self.contradictory_cluster_count)
    }
}

// ============================================================================
// WM-01A W2: Oracle Information Sufficiency & Grouped Component Bootstrap
// ============================================================================

/// Privileged vs operational oracle sufficiency hierarchy (`WM-01A W2`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum OracleTier {
    /// Raw frozen `DV-RV-01` decisions without discourse repair.
    L0BaselineFrozen,
    /// Precommitted comparator: frozen recognition + enlarged local sentence window (`<= W` sents).
    L1EnlargedLocalWindow,
    /// Causal operational discourse (`antecedents strictly <= target` via `STANDARD_LOCAL` / `CAUSAL_OBSERVABLE_AT_T`).
    L2CausalOperationalDiscourse,
    /// Bidirectional operational discourse across full document (requires operational witness recognition).
    L3BidirectionalOperationalDiscourse,
    /// Privileged gold oracle upper bound (full gold identity clusters + gold labels over accessible spans).
    L4PrivilegedGoldOracleUpperBound,
}

impl OracleTier {
    pub const ALL: [Self; 5] = [
        Self::L0BaselineFrozen,
        Self::L1EnlargedLocalWindow,
        Self::L2CausalOperationalDiscourse,
        Self::L3BidirectionalOperationalDiscourse,
        Self::L4PrivilegedGoldOracleUpperBound,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::L0BaselineFrozen => "L0_BASELINE_FROZEN",
            Self::L1EnlargedLocalWindow => "L1_ENLARGED_LOCAL_WINDOW",
            Self::L2CausalOperationalDiscourse => "L2_CAUSAL_OPERATIONAL_DISCOURSE",
            Self::L3BidirectionalOperationalDiscourse => "L3_BIDIRECTIONAL_OPERATIONAL_DISCOURSE",
            Self::L4PrivilegedGoldOracleUpperBound => "L4_PRIVILEGED_GOLD_ORACLE_UPPER_BOUND",
        }
    }

    pub fn is_privileged_gold_oracle(self) -> bool {
        matches!(self, Self::L4PrivilegedGoldOracleUpperBound)
    }
}

#[derive(Clone, Copy, Debug, Default)]
struct DocTierCounts {
    gold_entities: usize,
    gold_typed: usize,
    pred_admitted: usize,
    pred_typed: usize,
    exact_tp: usize,
    joint_tp: usize,
    unannotated_pred: usize,
}

#[derive(Clone, Debug, Default)]
pub struct TierEvaluationSummary {
    pub tier_name: String,
    pub is_privileged_gold_oracle: bool,
    pub gold_entities: usize,
    pub gold_typed: usize,
    pub exact_tp: usize,
    pub joint_tp: usize,
    pub pred_admitted: usize,
    pub pred_typed: usize,
    pub unannotated_pred: usize,
    pub exact_span_precision_conservative: f64,
    pub exact_span_precision_verified_only: f64,
    pub exact_span_recall: f64,
    pub exact_span_f1: f64,
    pub joint_typed_precision_conservative: f64,
    pub joint_typed_precision_verified_only: f64,
    pub joint_typed_recall: f64,
    pub joint_typed_f1: f64,
}

#[derive(Clone, Debug, Default)]
pub struct BootstrapComparison {
    pub comparison_name: String,
    pub bootstrap_iters: usize,
    pub num_components: usize,
    pub delta_exact_f1_pp_mean: f64,
    pub delta_exact_f1_pp_ci95: (f64, f64),
    pub delta_joint_f1_pp_mean: f64,
    pub delta_joint_f1_pp_ci95: (f64, f64),
    pub prob_joint_delta_ge_2pp: f64,
    pub exceeds_precommitted_2pp_threshold: bool,
}

#[derive(Clone, Debug, Default)]
pub struct W2OracleSufficiencyReport {
    pub arm_name: String,
    pub local_window_sents: usize,
    pub precommitted_delta_pp_reference: f64,
    pub tiers: Vec<TierEvaluationSummary>,
    pub comparisons_vs_local_window: Vec<BootstrapComparison>,
}

fn score_doc_under_tier(
    doc: &Wm01aRecognizedDoc,
    arm: RecognitionPolicyArm,
    tier: OracleTier,
    local_window_sents: usize,
) -> DocTierCounts {
    let mut counts = DocTierCounts::default();
    let n = doc.candidates.len();
    let mut disps: Vec<RecognitionDisposition> = doc
        .candidates
        .iter()
        .map(|c| c.disposition_for(arm))
        .collect();

    if tier != OracleTier::L0BaselineFrozen {
        // Index identity clusters and discourse edges (excluding self-evidence)
        let mut cluster_members: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
        let mut obs_to_idx: BTreeMap<&str, usize> = BTreeMap::new();
        for (i, c) in doc.candidates.iter().enumerate() {
            if let Some(oid) = c.gold_obs_id.as_deref() {
                obs_to_idx.insert(oid, i);
            }
            if let Some(cid) = c.identity_cluster_id.as_deref() {
                cluster_members.entry(cid).or_default().push(i);
            }
        }

        let mut adj: BTreeMap<usize, Vec<(usize, ObservabilityRegime)>> = BTreeMap::new();
        for e in &doc.relations {
            if matches!(
                e.rel_type,
                DiscourseRelationType::Identity
                    | DiscourseRelationType::Apposition
                    | DiscourseRelationType::Copular
            ) {
                if let (Some(&si), Some(&ti)) = (
                    obs_to_idx.get(e.source_occ_id.as_str()),
                    obs_to_idx.get(e.target_occ_id.as_str()),
                ) {
                    if si != ti {
                        adj.entry(si).or_default().push((ti, e.observability_regime));
                        adj.entry(ti).or_default().push((si, e.observability_regime));
                    }
                }
            }
        }

        let orig_disps = disps.clone();
        for i in 0..n {
            let c = &doc.candidates[i];
            if !c.is_gold_entity {
                continue;
            }
            let needs_repair = matches!(
                orig_disps[i],
                RecognitionDisposition::NonEntity
                    | RecognitionDisposition::EntityTypeUnknown
                    | RecognitionDisposition::EntityOutOfOntology
            );
            if !needs_repair && tier != OracleTier::L4PrivilegedGoldOracleUpperBound {
                continue;
            }

            if tier == OracleTier::L4PrivilegedGoldOracleUpperBound {
                if c.accessibility_residual == AccessibilityResidual::AccessibleExact {
                    if let Some(gt) = c.gold_mapped_type {
                        disps[i] = RecognitionDisposition::EntityTyped(gt);
                    } else if c.is_gold_ooo {
                        disps[i] = RecognitionDisposition::EntityOutOfOntology;
                    }
                }
                continue;
            }

            // Collect eligible operational witnesses
            let mut witness_votes: BTreeMap<EntityClass, usize> = BTreeMap::new();
            let mut consider_witness = |wi: usize, causal_only: bool| {
                if wi == i {
                    return;
                }
                let w = &doc.candidates[wi];
                if causal_only && w.start_byte >= c.start_byte {
                    return;
                }
                if tier == OracleTier::L1EnlargedLocalWindow {
                    let sd = (c.sentence_id as isize - w.sentence_id as isize).unsigned_abs();
                    if sd > local_window_sents {
                        return;
                    }
                }
                if let RecognitionDisposition::EntityTyped(cls) = orig_disps[wi] {
                    *witness_votes.entry(cls).or_insert(0) += 1;
                }
            };

            let causal_only = tier == OracleTier::L2CausalOperationalDiscourse;
            if let Some(cid) = c.identity_cluster_id.as_deref() {
                if let Some(ms) = cluster_members.get(cid) {
                    for &mi in ms {
                        consider_witness(mi, causal_only);
                    }
                }
            }
            if let Some(nbs) = adj.get(&i) {
                for &(nb, regime) in nbs {
                    if causal_only && regime == ObservabilityRegime::OmniscientWriterGold {
                        continue;
                    }
                    consider_witness(nb, causal_only);
                }
            }

            if let Some((&best_cls, _)) = witness_votes
                .iter()
                .max_by(|a, b| a.1.cmp(b.1).then_with(|| a.0.cmp(b.0)))
            {
                if c.accessibility_residual == AccessibilityResidual::AccessibleExact {
                    disps[i] = RecognitionDisposition::EntityTyped(best_cls);
                }
            }
        }
    }

    for (i, c) in doc.candidates.iter().enumerate() {
        let d = disps[i];
        if c.is_gold_entity {
            counts.gold_entities += 1;
            if c.is_gold_typed {
                counts.gold_typed += 1;
            }
        }
        if d.is_admitted_entity() {
            counts.pred_admitted += 1;
            if c.is_gold_entity {
                counts.exact_tp += 1;
            } else if doc.partially_annotated && !c.overlaps_gold_entity {
                counts.unannotated_pred += 1;
            }
            if let RecognitionDisposition::EntityTyped(pred_t) = d {
                counts.pred_typed += 1;
                if c.is_gold_typed && c.gold_mapped_type == Some(pred_t) {
                    counts.joint_tp += 1;
                }
            }
        }
    }
    counts
}

fn summarize_counts(tier: OracleTier, doc_counts: &[DocTierCounts]) -> TierEvaluationSummary {
    let mut tot = DocTierCounts::default();
    for dc in doc_counts {
        tot.gold_entities += dc.gold_entities;
        tot.gold_typed += dc.gold_typed;
        tot.pred_admitted += dc.pred_admitted;
        tot.pred_typed += dc.pred_typed;
        tot.exact_tp += dc.exact_tp;
        tot.joint_tp += dc.joint_tp;
        tot.unannotated_pred += dc.unannotated_pred;
    }

    let ep_cons = tot.exact_tp as f64 / tot.pred_admitted.max(1) as f64;
    let ep_ver = tot.exact_tp as f64
        / tot.pred_admitted
            .saturating_sub(tot.unannotated_pred)
            .max(1) as f64;
    let er = tot.exact_tp as f64 / tot.gold_entities.max(1) as f64;
    let ef1 = if ep_cons + er > 0.0 {
        2.0 * ep_cons * er / (ep_cons + er)
    } else {
        0.0
    };

    let jp_cons = tot.joint_tp as f64 / tot.pred_typed.max(1) as f64;
    let jp_ver = tot.joint_tp as f64
        / tot.pred_typed
            .saturating_sub(tot.unannotated_pred)
            .max(1) as f64;
    let jr = tot.joint_tp as f64 / tot.gold_typed.max(1) as f64;
    let jf1 = if jp_cons + jr > 0.0 {
        2.0 * jp_cons * jr / (jp_cons + jr)
    } else {
        0.0
    };

    TierEvaluationSummary {
        tier_name: tier.as_str().to_string(),
        is_privileged_gold_oracle: tier.is_privileged_gold_oracle(),
        gold_entities: tot.gold_entities,
        gold_typed: tot.gold_typed,
        exact_tp: tot.exact_tp,
        joint_tp: tot.joint_tp,
        pred_admitted: tot.pred_admitted,
        pred_typed: tot.pred_typed,
        unannotated_pred: tot.unannotated_pred,
        exact_span_precision_conservative: ep_cons,
        exact_span_precision_verified_only: ep_ver,
        exact_span_recall: er,
        exact_span_f1: ef1,
        joint_typed_precision_conservative: jp_cons,
        joint_typed_precision_verified_only: jp_ver,
        joint_typed_recall: jr,
        joint_typed_f1: jf1,
    }
}

#[inline]
fn splitmix64(state: &mut u64) -> u64 {
    *state = state.wrapping_add(0x9E37_79B9_7F4A_7C15);
    let mut z = *state;
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

fn grouped_component_bootstrap(
    name: &str,
    comp_base: &[DocTierCounts],
    comp_cand: &[DocTierCounts],
    iters: usize,
    seed: u64,
) -> BootstrapComparison {
    let k = comp_base.len().max(1);
    let mut rng = seed ^ 0xA5A5_5A5A_1234_5678;
    let mut exact_deltas = Vec::with_capacity(iters);
    let mut joint_deltas = Vec::with_capacity(iters);

    let f1_from = |c: &DocTierCounts| -> (f64, f64) {
        let ep = c.exact_tp as f64 / c.pred_admitted.max(1) as f64;
        let er = c.exact_tp as f64 / c.gold_entities.max(1) as f64;
        let ef1 = if ep + er > 0.0 {
            2.0 * ep * er / (ep + er)
        } else {
            0.0
        };
        let jp = c.joint_tp as f64 / c.pred_typed.max(1) as f64;
        let jr = c.joint_tp as f64 / c.gold_typed.max(1) as f64;
        let jf1 = if jp + jr > 0.0 {
            2.0 * jp * jr / (jp + jr)
        } else {
            0.0
        };
        (ef1, jf1)
    };

    for _ in 0..iters.max(1) {
        let mut sb = DocTierCounts::default();
        let mut sc = DocTierCounts::default();
        for _ in 0..k {
            let idx = (splitmix64(&mut rng) as usize) % k;
            let b = &comp_base[idx];
            let c = &comp_cand[idx];
            sb.gold_entities += b.gold_entities;
            sb.gold_typed += b.gold_typed;
            sb.pred_admitted += b.pred_admitted;
            sb.pred_typed += b.pred_typed;
            sb.exact_tp += b.exact_tp;
            sb.joint_tp += b.joint_tp;

            sc.gold_entities += c.gold_entities;
            sc.gold_typed += c.gold_typed;
            sc.pred_admitted += c.pred_admitted;
            sc.pred_typed += c.pred_typed;
            sc.exact_tp += c.exact_tp;
            sc.joint_tp += c.joint_tp;
        }
        let (be, bj) = f1_from(&sb);
        let (ce, cj) = f1_from(&sc);
        exact_deltas.push((ce - be) * 100.0);
        joint_deltas.push((cj - bj) * 100.0);
    }

    exact_deltas.sort_by(|a, b| a.total_cmp(b));
    joint_deltas.sort_by(|a, b| a.total_cmp(b));
    let mean = |xs: &[f64]| xs.iter().sum::<f64>() / xs.len().max(1) as f64;
    let pct = |xs: &[f64], p: f64| -> f64 {
        let idx = ((xs.len() as f64 - 1.0) * p).round() as usize;
        xs[idx.min(xs.len() - 1)]
    };

    let jm = mean(&joint_deltas);
    let ge_2 = joint_deltas
        .iter()
        .filter(|&&d| d >= PRECOMMITTED_ORACLE_DELTA_PP)
        .count() as f64
        / joint_deltas.len().max(1) as f64;

    BootstrapComparison {
        comparison_name: name.to_string(),
        bootstrap_iters: iters,
        num_components: comp_base.len(),
        delta_exact_f1_pp_mean: mean(&exact_deltas),
        delta_exact_f1_pp_ci95: (pct(&exact_deltas, 0.025), pct(&exact_deltas, 0.975)),
        delta_joint_f1_pp_mean: jm,
        delta_joint_f1_pp_ci95: (pct(&joint_deltas, 0.025), pct(&joint_deltas, 0.975)),
        prob_joint_delta_ge_2pp: ge_2,
        exceeds_precommitted_2pp_threshold: jm >= PRECOMMITTED_ORACLE_DELTA_PP,
    }
}

/// Compute `WM-01A W2` Oracle Information Sufficiency metrics with grouped component bootstrap (`B=2000`).
pub fn compute_w2_oracle_sufficiency(
    docs: &[Wm01aRecognizedDoc],
    arm: RecognitionPolicyArm,
    local_window_sents: usize,
    bootstrap_iters: usize,
    seed: u64,
) -> W2OracleSufficiencyReport {
    let mut tier_doc_counts: BTreeMap<OracleTier, Vec<DocTierCounts>> = BTreeMap::new();
    for &t in &OracleTier::ALL {
        let v: Vec<DocTierCounts> = docs
            .iter()
            .map(|d| score_doc_under_tier(d, arm, t, local_window_sents))
            .collect();
        tier_doc_counts.insert(t, v);
    }

    let tiers: Vec<TierEvaluationSummary> = OracleTier::ALL
        .iter()
        .map(|&t| summarize_counts(t, &tier_doc_counts[&t]))
        .collect();

    // Group document counts by independent `component_root_id`
    let mut comp_names: BTreeSet<&str> = BTreeSet::new();
    for d in docs {
        comp_names.insert(d.component_root_id.as_str());
    }
    let comp_index: BTreeMap<&str, usize> = comp_names
        .iter()
        .enumerate()
        .map(|(i, &name)| (name, i))
        .collect();
    let num_comps = comp_names.len();

    let agg_by_comp = |tier: OracleTier| -> Vec<DocTierCounts> {
        let mut out = vec![DocTierCounts::default(); num_comps];
        for (di, d) in docs.iter().enumerate() {
            let ci = comp_index[d.component_root_id.as_str()];
            let dc = &tier_doc_counts[&tier][di];
            out[ci].gold_entities += dc.gold_entities;
            out[ci].gold_typed += dc.gold_typed;
            out[ci].pred_admitted += dc.pred_admitted;
            out[ci].pred_typed += dc.pred_typed;
            out[ci].exact_tp += dc.exact_tp;
            out[ci].joint_tp += dc.joint_tp;
            out[ci].unannotated_pred += dc.unannotated_pred;
        }
        out
    };

    let base_l1 = agg_by_comp(OracleTier::L1EnlargedLocalWindow);
    let mut comparisons = Vec::new();
    for &(label, t) in &[
        ("L2_CAUSAL_DISCOURSE_VS_L1_LOCAL_WINDOW", OracleTier::L2CausalOperationalDiscourse),
        (
            "L3_BIDIR_DISCOURSE_VS_L1_LOCAL_WINDOW",
            OracleTier::L3BidirectionalOperationalDiscourse,
        ),
        (
            "L4_PRIVILEGED_ORACLE_VS_L1_LOCAL_WINDOW",
            OracleTier::L4PrivilegedGoldOracleUpperBound,
        ),
    ] {
        let cand_c = agg_by_comp(t);
        comparisons.push(grouped_component_bootstrap(
            label,
            &base_l1,
            &cand_c,
            bootstrap_iters,
            seed,
        ));
    }

    W2OracleSufficiencyReport {
        arm_name: arm.as_str().to_string(),
        local_window_sents,
        precommitted_delta_pp_reference: PRECOMMITTED_ORACLE_DELTA_PP,
        tiers,
        comparisons_vs_local_window: comparisons,
    }
}

impl W2OracleSufficiencyReport {
    pub fn to_json(&self) -> Json {
        let tiers_j: Vec<Json> = self
            .tiers
            .iter()
            .map(|t| {
                Json::obj()
                    .put("tier", t.tier_name.clone())
                    .put("is_privileged_gold_oracle", t.is_privileged_gold_oracle)
                    .put("gold_entities", t.gold_entities)
                    .put("gold_typed", t.gold_typed)
                    .put("exact_tp", t.exact_tp)
                    .put("joint_tp", t.joint_tp)
                    .put("pred_admitted", t.pred_admitted)
                    .put("pred_typed", t.pred_typed)
                    .put("unannotated_pred", t.unannotated_pred)
                    .put(
                        "exact_span_precision_conservative",
                        t.exact_span_precision_conservative,
                    )
                    .put(
                        "exact_span_precision_verified_only",
                        t.exact_span_precision_verified_only,
                    )
                    .put("exact_span_recall", t.exact_span_recall)
                    .put("exact_span_f1", t.exact_span_f1)
                    .put(
                        "joint_typed_precision_conservative",
                        t.joint_typed_precision_conservative,
                    )
                    .put(
                        "joint_typed_precision_verified_only",
                        t.joint_typed_precision_verified_only,
                    )
                    .put("joint_typed_recall", t.joint_typed_recall)
                    .put("joint_typed_f1", t.joint_typed_f1)
            })
            .collect();
        let comp_j: Vec<Json> = self
            .comparisons_vs_local_window
            .iter()
            .map(|c| {
                Json::obj()
                    .put("comparison", c.comparison_name.clone())
                    .put("bootstrap_iters", c.bootstrap_iters)
                    .put("num_components", c.num_components)
                    .put("delta_exact_f1_pp_mean", c.delta_exact_f1_pp_mean)
                    .put(
                        "delta_exact_f1_pp_ci95",
                        Json::Arr(vec![
                            c.delta_exact_f1_pp_ci95.0.into(),
                            c.delta_exact_f1_pp_ci95.1.into(),
                        ]),
                    )
                    .put("delta_joint_f1_pp_mean", c.delta_joint_f1_pp_mean)
                    .put(
                        "delta_joint_f1_pp_ci95",
                        Json::Arr(vec![
                            c.delta_joint_f1_pp_ci95.0.into(),
                            c.delta_joint_f1_pp_ci95.1.into(),
                        ]),
                    )
                    .put("prob_joint_delta_ge_2pp", c.prob_joint_delta_ge_2pp)
                    .put(
                        "exceeds_precommitted_2pp_threshold",
                        c.exceeds_precommitted_2pp_threshold,
                    )
            })
            .collect();
        Json::obj()
            .put("contract", "wm01a.w2-oracle-sufficiency/v1")
            .put("arm", self.arm_name.clone())
            .put("local_window_sents", self.local_window_sents)
            .put(
                "precommitted_delta_pp_reference",
                self.precommitted_delta_pp_reference,
            )
            .put("tiers", Json::Arr(tiers_j))
            .put("comparisons_vs_local_window", Json::Arr(comp_j))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::corpus_synth::{generate_population, SeedBudget};
    use crate::head_abi::HeadSpecificConfig;
    use std::collections::HashMap;
    use std::path::Path;

    fn mk_diag(
        sb: u32,
        eb: u32,
        sent_id: u32,
        q: f64,
        best_t: EntityClass,
        best_tp: f64,
        defer_thr: f64,
    ) -> DvRv01DiagnosticCandidate {
        let admitted = q >= 0.24;
        let off = if !admitted {
            RecognitionDisposition::NonEntity
        } else if best_tp < defer_thr {
            RecognitionDisposition::EntityTypeUnknown
        } else {
            RecognitionDisposition::EntityTyped(best_t)
        };
        let oa10 = if !admitted {
            RecognitionDisposition::NonEntity
        } else {
            RecognitionDisposition::EntityTyped(best_t)
        };
        DvRv01DiagnosticCandidate {
            start_byte: sb,
            end_byte: eb,
            tok_start: sb,
            tok_end: eb,
            sentence_id: sent_id,
            z_e: 0.0,
            q,
            admitted_pre_bc1: admitted,
            bc1_pruned: false,
            admitted_post_bc1: admitted,
            z_t: [0.0; 4],
            type_probs: [best_tp, (1.0 - best_tp) / 3.0, (1.0 - best_tp) / 3.0, (1.0 - best_tp) / 3.0],
            best_type: best_t,
            best_type_prob: best_tp,
            second_type_prob: (1.0 - best_tp) / 3.0,
            z_u: 2.0,
            u: 0.9,
            official_disposition: off,
            oa10_disposition: oa10,
            base_feat_count: 10,
            rf3_feat_count: 2,
            rf1_feat_count: 2,
        }
    }

    #[test]
    fn firewall_rejects_fresh_scier_quarantined_and_craft_k4_leakage() {
        let strict = Wm01aConsumer::default();
        assert!(strict.validate_doc_authority("d1", "atlas:source:re-docred:v1", "DA-FRESH").is_err());
        assert!(strict.validate_doc_authority("d1", "atlas:source:re-docred:v1", "eval_fresh").is_err());
        assert!(strict.validate_doc_authority("d1", "atlas:source:re-docred:v1", "DA-ACQ").is_err());
        assert!(strict.validate_doc_authority("d1", "atlas:source:re-docred:v1", "DA-CAL").is_err());
        assert!(strict.validate_doc_authority(GUM_COURT_MENTAL_EXCLUDED, "atlas:source:gum:v12.2.0", "DA-REG").is_err());
        assert!(strict.validate_doc_authority("d1", "atlas:source:scier:acl2024", "DA-SELECT").is_err());
        assert!(strict.validate_doc_authority(LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14[0], "atlas:source:craft:v5.0.2", "DA-SELECT").is_err());
        assert!(strict.validate_doc_authority(DV2_COMP_FRESH_TAINTED_DA_SELECT_4[0], "atlas:source:craft:v5.0.2", "DA-SELECT").is_err());

        let canonical = Wm01aConsumer {
            quarantine_policy: ConsumerQuarantinePolicy::La02Canonical,
        };
        assert!(canonical.validate_doc_authority(DV2_COMP_FRESH_TAINTED_DA_SELECT_4[0], "atlas:source:craft:v5.0.2", "DA-SELECT").is_ok());
        assert!(canonical.validate_doc_authority("atlas:document:gum:GUM_academic_art", "atlas:source:gum:v12.2.0", "DA-REG").is_ok());

        // Reject CRAFT K=4 positive leakage
        let text = "Cells express BRCA2.";
        let bad_craft = RawConsumerDocInput {
            document_id: "atlas:document:craft-v5:11897010",
            root_id: "root:craft:pmc:11897010",
            component_root_id: "la02:comp:0004",
            source_id: "atlas:source:craft:v5.0.2",
            partition: "DA-SELECT",
            text,
            claimed_text_sha256: "",
            sentence_spans: vec![(0, text.len() as u32)],
            paragraph_spans: vec![(0, text.len() as u32)],
            partially_annotated: false,
            diagnostic_candidates: vec![],
            raw_p6_spans: vec![],
            token_spans: vec![],
            gold_observations: vec![GoldObservationRecord {
                observation_id: "o1".to_string(),
                start_byte: 0,
                end_byte: 5,
                surface_text: "Cells".to_string(),
                native_label: "CL:cell".to_string(),
                mention_kind: "technical_identifier".to_string(),
                mapped_type: Some(EntityClass::Org),
                entity_target: Some(true),
                entity_supervision_available: true,
                type_supervision_available: true,
                identity_supervision_available: true,
                ontology_supported: Some(false),
                annotation_authority: "H1".to_string(),
                coverage_status: "COMPLETE_WITHIN_DECLARED_SCOPE".to_string(),
                identity_cluster_id: None,
                nesting_depth: 0,
            }],
            raw_relations: vec![],
        };
        assert!(strict.bind_document(bad_craft).is_err());
    }

    #[test]
    fn binds_m1_llm_stripping_and_w1_w2_atlas_sufficiency() {
        let consumer = Wm01aConsumer::default();
        // Doc 1: "Dr. Rivera" recognized in sentence 0; "Rivera" deferred in sentence 6 (beyond local window W=3);
        // plus an unproposed span and an M1_LLM_ASSISTED edge that must be stripped.
        let text = "Dr. Rivera visited. S1. S2. S3. S4. S5. Rivera spoke.";
        let dr_s = 0u32;
        let dr_e = 10u32;
        let riv_s = text.rfind("Rivera").unwrap() as u32;
        let riv_e = riv_s + 6;
        let raw_doc = RawConsumerDocInput {
            document_id: "atlas:document:re-docred:train_revised:0001_test",
            root_id: "root:wikipedia:0001_test",
            component_root_id: "la02:comp:9901",
            source_id: "atlas:source:re-docred:v1",
            partition: "DA-SELECT",
            text,
            claimed_text_sha256: &sha256::hex(&sha256::digest(text.as_bytes())),
            sentence_spans: vec![(0, 19), (20, 23), (24, 27), (28, 31), (32, 35), (36, 39), (40, text.len() as u32)],
            paragraph_spans: vec![(0, text.len() as u32)],
            partially_annotated: true,
            diagnostic_candidates: vec![
                mk_diag(dr_s, dr_e, 0, 0.90, EntityClass::Person, 0.85, 0.40),
                mk_diag(riv_s, riv_e, 6, 0.70, EntityClass::Place, 0.30, 0.40),
            ],
            raw_p6_spans: vec![(dr_s, dr_e), (riv_s, riv_e)],
            token_spans: vec![],
            gold_observations: vec![
                GoldObservationRecord {
                    observation_id: "g1".to_string(),
                    start_byte: dr_s,
                    end_byte: dr_e,
                    surface_text: "Dr. Rivera".to_string(),
                    native_label: "PER".to_string(),
                    mention_kind: "named_entity".to_string(),
                    mapped_type: Some(EntityClass::Person),
                    entity_target: Some(true),
                    entity_supervision_available: true,
                    type_supervision_available: true,
                    identity_supervision_available: true,
                    ontology_supported: Some(true),
                    annotation_authority: "H2".to_string(),
                    coverage_status: "PARTIALLY_ANNOTATED".to_string(),
                    identity_cluster_id: Some("c_rivera".to_string()),
                    nesting_depth: 0,
                },
                GoldObservationRecord {
                    observation_id: "g2".to_string(),
                    start_byte: riv_s,
                    end_byte: riv_e,
                    surface_text: "Rivera".to_string(),
                    native_label: "PER".to_string(),
                    mention_kind: "named_entity".to_string(),
                    mapped_type: Some(EntityClass::Person),
                    entity_target: Some(true),
                    entity_supervision_available: true,
                    type_supervision_available: true,
                    identity_supervision_available: true,
                    ontology_supported: Some(true),
                    annotation_authority: "H2".to_string(),
                    coverage_status: "PARTIALLY_ANNOTATED".to_string(),
                    identity_cluster_id: Some("c_rivera".to_string()),
                    nesting_depth: 0,
                },
            ],
            raw_relations: vec![
                RawDiscourseEdge {
                    relationship_id: "rel_id_1".to_string(),
                    source_occ_id: "g1".to_string(),
                    target_occ_id: "g2".to_string(),
                    rel_type: DiscourseRelationType::Identity,
                    observability_regime: ObservabilityRegime::StandardLocal,
                    annotation_authority: "H2".to_string(),
                    sentence_distance: 6,
                    paragraph_distance: 0,
                    token_distance: 10,
                    causal_lexical_support: true,
                    permitted_lanes: vec!["LA2-I".to_string()],
                },
                RawDiscourseEdge {
                    relationship_id: "rel_llm_bad".to_string(),
                    source_occ_id: "g1".to_string(),
                    target_occ_id: "g2".to_string(),
                    rel_type: DiscourseRelationType::SemanticRelation,
                    observability_regime: ObservabilityRegime::StandardLocal,
                    annotation_authority: "M1_LLM_ASSISTED".to_string(),
                    sentence_distance: 6,
                    paragraph_distance: 0,
                    token_distance: 10,
                    causal_lexical_support: false,
                    permitted_lanes: vec!["LA2-X".to_string()],
                },
            ],
        };

        let bound = consumer.bind_document(raw_doc).expect("valid bind");
        assert_eq!(bound.stripped_llm_edges, 1);
        assert_eq!(bound.relations.len(), 1);
        assert_eq!(bound.candidates[1].official_outcome, CandidateEvalOutcome::DeferredUnknown);
        assert_eq!(bound.candidates[1].oa10_outcome, CandidateEvalOutcome::MisTyped);

        let w1_off = compute_w1_discourse_opportunity_atlas(&[bound.clone()], RecognitionPolicyArm::OfficialDeferralOn);
        assert_eq!(w1_off.witness_reachability["OPERATIONAL_WITNESS_LONG_RANGE"], 1);
        assert_eq!(w1_off.sentence_distance_buckets["d4_10_mid_range"], 1);

        let w2_off = compute_w2_oracle_sufficiency(&[bound], RecognitionPolicyArm::OfficialDeferralOn, 3, 200, 42);
        // L1 local window (W=3) cannot reach sentence 6 -> joint_tp remains 1; L2 causal discourse reaches sentence 0 -> joint_tp = 2!
        let l1 = w2_off.tiers.iter().find(|t| t.tier_name == "L1_ENLARGED_LOCAL_WINDOW").unwrap();
        let l2 = w2_off.tiers.iter().find(|t| t.tier_name == "L2_CAUSAL_OPERATIONAL_DISCOURSE").unwrap();
        assert_eq!(l1.joint_tp, 1);
        assert_eq!(l2.joint_tp, 2);
        let cmp_l2 = &w2_off.comparisons_vs_local_window[0];
        assert!(cmp_l2.exceeds_precommitted_2pp_threshold);
    }

    #[test]
    fn diagnostic_capsule_matches_execute_flat_deferred_when_frozen_cap_present() {
        let cap_path = Path::new(crate::DV7_FROZEN_CAP_PATH);
        if !cap_path.exists() {
            return;
        }
        let bytes = std::fs::read(cap_path).expect("read dv7cap");
        let (univ, cap) = ComposedCapsule::deserialize_binary(&bytes).expect("deserialize dv7cap");
        let dev_pop = generate_population(1);
        let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
        let text = "Inspector Elena Vance met Dr. Marcus Holt at Northbridge University in Harbor Basin.";

        let mut scratch = Vec::new();
        let (exec_spans, _, _, _) = cap.execute_flat_deferred(text, &sys, &univ, &mut scratch, 1000.0);
        let (diag_cands, _, _, _) = diagnose_document_with_capsule(text, &sys, &univ, &cap);

        let diag_admitted: Vec<(u32, u32, RecognitionDisposition)> = diag_cands
            .iter()
            .filter(|c| c.admitted_post_bc1)
            .map(|c| (c.start_byte, c.end_byte, c.official_disposition))
            .collect();
        let exec_pairs: Vec<(u32, u32, RecognitionDisposition)> = exec_spans
            .iter()
            .map(|s| (s.start_byte, s.end_byte, s.disposition))
            .collect();
        assert_eq!(diag_admitted, exec_pairs);

        // Verify OA10 comparator never emits EntityTypeUnknown when admitted
        let mut oa10_cap = cap.clone();
        oa10_cap.cfg = HeadSpecificConfig {
            use_deferral: false,
            ..cap.cfg
        };
        let (oa10_exec, _, _, _) = oa10_cap.execute_flat_deferred(text, &sys, &univ, &mut scratch, 1000.0);
        let diag_oa10: Vec<(u32, u32, RecognitionDisposition)> = diag_cands
            .iter()
            .filter(|c| c.admitted_post_bc1)
            .map(|c| (c.start_byte, c.end_byte, c.oa10_disposition))
            .collect();
        let oa10_pairs: Vec<(u32, u32, RecognitionDisposition)> = oa10_exec
            .iter()
            .map(|s| (s.start_byte, s.end_byte, s.disposition))
            .collect();
        assert_eq!(diag_oa10, oa10_pairs);
        let _ = HashMap::<u64, u32>::new();
    }

    #[test]
    fn craft_roles_twins_nesting_and_diagnostic_record_conversion() {
        use crate::diagnostics::DeferralDecision;

        let consumer = Wm01aConsumer::default();
        // Verify CRAFT CL nominal concept vs PR biomedical OOO vs CoreferenceOnly separation
        let c_text = "Cells in brain express BRCA2. BRCA2 binds DNA.";
        let craft_doc = RawConsumerDocInput {
            document_id: "atlas:document:craft-v5:11897010",
            root_id: "root:craft:pmc:11897010",
            component_root_id: "la02:comp:0004",
            source_id: "atlas:source:craft:v5.0.2",
            partition: "DA-SELECT",
            text: c_text,
            claimed_text_sha256: "",
            sentence_spans: vec![(0, 29), (30, c_text.len() as u32)],
            paragraph_spans: vec![(0, c_text.len() as u32)],
            partially_annotated: false,
            diagnostic_candidates: vec![],
            raw_p6_spans: vec![],
            token_spans: vec![],
            gold_observations: vec![
                GoldObservationRecord {
                    observation_id: "c1".to_string(),
                    start_byte: 0,
                    end_byte: 5,
                    surface_text: "Cells".to_string(),
                    native_label: "CL:cell".to_string(),
                    mention_kind: "technical_identifier".to_string(),
                    mapped_type: None,
                    entity_target: Some(true),
                    entity_supervision_available: true,
                    type_supervision_available: false,
                    identity_supervision_available: true,
                    ontology_supported: Some(false),
                    annotation_authority: "H1".to_string(),
                    coverage_status: "COMPLETE_WITHIN_DECLARED_SCOPE".to_string(),
                    identity_cluster_id: None,
                    nesting_depth: 0,
                },
                GoldObservationRecord {
                    observation_id: "c2".to_string(),
                    start_byte: 23,
                    end_byte: 28,
                    surface_text: "BRCA2".to_string(),
                    native_label: "PR:BRCA2".to_string(),
                    mention_kind: "technical_identifier".to_string(),
                    mapped_type: None,
                    entity_target: Some(true),
                    entity_supervision_available: true,
                    type_supervision_available: false,
                    identity_supervision_available: true,
                    ontology_supported: Some(false),
                    annotation_authority: "H1".to_string(),
                    coverage_status: "COMPLETE_WITHIN_DECLARED_SCOPE".to_string(),
                    identity_cluster_id: Some("cl_brca2".to_string()),
                    nesting_depth: 1,
                },
            ],
            raw_relations: vec![],
        };
        let bound_craft = consumer.bind_document(craft_doc).expect("valid craft bind");
        assert_eq!(bound_craft.candidates[0].craft_role, Some(CraftSemanticRole::GroundedNominalConcept));
        assert_eq!(bound_craft.candidates[1].craft_role, Some(CraftSemanticRole::BiomedicalOooConcept));

        // Controlled twins across DA-REG: "Jordan" as Person vs Place
        let reg_text = "Jordan visited Washington. Jordan borders Syria.";
        let reg_doc = RawConsumerDocInput {
            document_id: "atlas:document:gum:GUM_academic_art",
            root_id: "root:gum:art",
            component_root_id: "reg:gum:art",
            source_id: "atlas:source:gum:v12.2.0",
            partition: "DA-REG",
            text: reg_text,
            claimed_text_sha256: "",
            sentence_spans: vec![(0, 26), (27, reg_text.len() as u32)],
            paragraph_spans: vec![(0, reg_text.len() as u32)],
            partially_annotated: false,
            diagnostic_candidates: vec![
                mk_diag(0, 6, 0, 0.9, EntityClass::Person, 0.85, 0.40),
                mk_diag(27, 33, 1, 0.9, EntityClass::Person, 0.35, 0.40),
            ],
            raw_p6_spans: vec![(0, 6), (27, 33)],
            token_spans: vec![],
            gold_observations: vec![
                GoldObservationRecord {
                    observation_id: "r1".to_string(),
                    start_byte: 0,
                    end_byte: 6,
                    surface_text: "Jordan".to_string(),
                    native_label: "person".to_string(),
                    mention_kind: "named_entity".to_string(),
                    mapped_type: Some(EntityClass::Person),
                    entity_target: Some(true),
                    entity_supervision_available: true,
                    type_supervision_available: true,
                    identity_supervision_available: true,
                    ontology_supported: Some(true),
                    annotation_authority: "H1".to_string(),
                    coverage_status: "COMPLETE_WITHIN_DECLARED_SCOPE".to_string(),
                    identity_cluster_id: Some("per_jordan".to_string()),
                    nesting_depth: 0,
                },
                GoldObservationRecord {
                    observation_id: "r2".to_string(),
                    start_byte: 27,
                    end_byte: 33,
                    surface_text: "Jordan".to_string(),
                    native_label: "place".to_string(),
                    mention_kind: "named_entity".to_string(),
                    mapped_type: Some(EntityClass::Place),
                    entity_target: Some(true),
                    entity_supervision_available: true,
                    type_supervision_available: true,
                    identity_supervision_available: true,
                    ontology_supported: Some(true),
                    annotation_authority: "H1".to_string(),
                    coverage_status: "COMPLETE_WITHIN_DECLARED_SCOPE".to_string(),
                    identity_cluster_id: Some("loc_jordan".to_string()),
                    nesting_depth: 0,
                },
            ],
            raw_relations: vec![],
        };
        let bound_reg = consumer.bind_document(reg_doc).expect("valid reg bind");
        let w1 = compute_w1_discourse_opportunity_atlas(&[bound_craft, bound_reg.clone()], RecognitionPolicyArm::OfficialDeferralOn);
        assert_eq!(w1.controlled_twin_surface_groups, 1);
        assert_eq!(w1.controlled_twin_ambiguous_occurrences, 2);
        assert_eq!(w1.nested_gold_count, 1);

        let w2_full = compute_w2_oracle_sufficiency(
            &[bound_reg],
            RecognitionPolicyArm::OfficialDeferralOn,
            3,
            PRECOMMITTED_BOOTSTRAP_ITERS,
            7,
        );
        assert_eq!(w2_full.comparisons_vs_local_window[0].bootstrap_iters, PRECOMMITTED_BOOTSTRAP_ITERS);
        let j = w2_full.to_json();
        assert_eq!(j.get("precommitted_delta_pp_reference").and_then(|v| v.as_f64()), Some(2.0));

        // Verify DiagnosticCandidateRecord conversion helper
        let rec = DiagnosticCandidateRecord {
            candidate_occurrence_id: 0,
            document_revision: "rev1".to_string(),
            start_byte: 0,
            end_byte: 6,
            tok_start: 0,
            tok_end: 1,
            base_features: vec![(1, 0, 1.0)],
            rf3_features: vec![],
            rf1_features: vec![],
            admission_logit: 1.5,
            calibrated_admission_prob: 0.85,
            conditional_type_logits: [0.2, 0.1, 0.0, -0.3],
            conditional_type_probs: [0.35, 0.30, 0.22, 0.13],
            ontology_support_logit: 2.0,
            ontology_support_prob: 0.88,
            admission_decision: AdmissionDecision::Admitted,
            boundary_decision: BoundaryDecision::Kept,
            deferral_decision: DeferralDecision::DeferredTypeUnknown,
            final_recognition_decision: RecognitionDisposition::EntityTypeUnknown,
        };
        let conv = DvRv01DiagnosticCandidate::from_official_record(&rec, 0);
        assert_eq!(conv.official_disposition, RecognitionDisposition::EntityTypeUnknown);
        assert_eq!(conv.oa10_disposition, RecognitionDisposition::EntityTyped(EntityClass::Person));
    }
}
