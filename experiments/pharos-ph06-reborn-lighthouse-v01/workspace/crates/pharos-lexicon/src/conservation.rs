//! PH-04 Conservation of Identity: multi-dimensional currentness, pre-acquisition permissions,
//! durable occurrence identity, bidirectional forward/reverse acquisition, multi-source budgets,
//! dependency-aware invalidation, and bounded ephemeral occurrence caching (`PH-04B` through `PH-04H`).

use crate::authority::{CanonicalResolution, IdentityAuthority};
use crate::eyes::{
    compose_exact_structural, run_approximate, run_structural_over_regions, AccessPolicy,
    AccessState, ApproximateEvidence, ApproximateQuerySpec, CompoundWitness, CompoundWitnessKind,
    CooperationPolicy, Currentness, ExactToStructuralPolicy, MechanismDecision, RecruitmentReceipt,
    StructuralToApproxPolicy, ThreeEyesResult, WitnessProvenance,
};
use crate::generation::LexicalGeneration;
use crate::identity::IdentityRef;
use crate::lexicon::{LexiconError, PharosLexicon};
use crate::recognition::{
    self, AcquisitionBudget, Eligibility, Evidence, IncompleteReason, PreparedSource,
    SelectionOutcome,
};
use crate::source_provider::{
    AuthorizedSourcePopulation, DurableSourceBinding, PermissionCheckStage, SourceAccessContext,
    SourceProvider, SourceProviderError, VerifiedSourceRevision,
};
use dragonfly_alex::{ScopeKey, SurfaceSource};
use dragonfly_nfa::{ScanError as NfaScanError, Status as NfaStatus};
use memory_ascent_bc1_03::RevisionRef;
use std::collections::{BTreeMap, BTreeSet, VecDeque};
use std::fmt;
use std::sync::atomic::{AtomicBool, Ordering};

/// Explicit read policy governing staleness and historical reads (`PH-04D` sec 18).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum ReadPolicy {
    /// Fails closed unless source, identity, recognition, policy, and permission are all current.
    RequireCurrent,
    /// Permits reading immutable older revisions/generations, still subject to current permissions.
    AllowHistorical,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum DimensionCurrency {
    Current,
    Superseded { detail: String },
    Stale { detail: String },
    Changed { detail: String },
    Denied { detail: String },
    Unavailable { detail: String },
}

impl DimensionCurrency {
    pub fn is_current(&self) -> bool {
        matches!(self, Self::Current)
    }
}

/// Independent 5-dimension currentness verification report (`PH-04D` sec 17).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CurrentnessReport {
    pub source: DimensionCurrency,
    pub identity: DimensionCurrency,
    pub recognition: DimensionCurrency,
    pub policy: DimensionCurrency,
    pub permission: DimensionCurrency,
}

impl CurrentnessReport {
    pub fn all_current(&self) -> bool {
        self.source.is_current()
            && self.identity.is_current()
            && self.recognition.is_current()
            && self.policy.is_current()
            && self.permission.is_current()
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ConservationError {
    Source(SourceProviderError),
    Lexicon(String),
    PermissionDenied {
        stage: PermissionCheckStage,
        resource_id: String,
        reason: String,
    },
    NotCurrent(Box<CurrentnessReport>),
    InvalidPaginationPin(String),
}

impl fmt::Display for ConservationError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Source(e) => write!(f, "source provider: {e}"),
            Self::Lexicon(msg) => write!(f, "lexicon: {msg}"),
            Self::PermissionDenied {
                stage,
                resource_id,
                reason,
            } => write!(
                f,
                "permission denied at {stage:?} for {resource_id:?}: {reason}"
            ),
            Self::NotCurrent(report) => write!(f, "read rejected by RequireCurrent: {report:?}"),
            Self::InvalidPaginationPin(msg) => write!(f, "continuation pin mismatch: {msg}"),
        }
    }
}

impl std::error::Error for ConservationError {}

impl From<SourceProviderError> for ConservationError {
    fn from(value: SourceProviderError) -> Self {
        Self::Source(value)
    }
}

impl From<LexiconError> for ConservationError {
    fn from(value: LexiconError) -> Self {
        Self::Lexicon(value.to_string())
    }
}

impl From<NfaScanError> for ConservationError {
    fn from(value: NfaScanError) -> Self {
        Self::Lexicon(format!("structural scan: {value}"))
    }
}

/// Evaluates all 5 orthogonal currentness dimensions without scanning protected bytes (`PH-04D`).
pub fn evaluate_currentness(
    lexicon: &PharosLexicon,
    generation: &LexicalGeneration,
    provider: &dyn SourceProvider,
    reference: &RevisionRef,
    authorities: &[&dyn IdentityAuthority],
    access: &dyn SourceAccessContext,
    stage: PermissionCheckStage,
) -> CurrentnessReport {
    let permission =
        match access.authorize_source(provider.store_namespace(), &reference.resource_id, stage) {
            Ok(()) => DimensionCurrency::Current,
            Err(reason) => DimensionCurrency::Denied { detail: reason },
        };

    let source = match provider.inspect_head(&reference.resource_id) {
        Ok(Some(head)) => {
            if head.current_revision_id == reference.revision_id {
                DimensionCurrency::Current
            } else {
                DimensionCurrency::Superseded {
                    detail: format!(
                        "pinned {} superseded by head {}",
                        reference.revision_id, head.current_revision_id
                    ),
                }
            }
        }
        Ok(None) => DimensionCurrency::Unavailable {
            detail: format!("resource {:?} absent in provider", reference.resource_id),
        },
        Err(e) => DimensionCurrency::Unavailable {
            detail: e.to_string(),
        },
    };

    let recognition = match lexicon.current_generation() {
        Some(cur)
            if cur.digest() == generation.digest()
                && cur.publication() == generation.publication() =>
        {
            DimensionCurrency::Current
        }
        Some(_) => DimensionCurrency::Stale {
            detail: "generation is not the lexicon's latest published generation".into(),
        },
        None => DimensionCurrency::Stale {
            detail: "no current published generation".into(),
        },
    };

    let policy = if lexicon.profile().digest() == generation.profile_digest() {
        DimensionCurrency::Current
    } else {
        DimensionCurrency::Changed {
            detail: "active lexical profile digest changed since generation publication".into(),
        }
    };

    let identity = if lexicon.quarantined().is_empty() {
        let mut status = DimensionCurrency::Current;
        for auth in authorities {
            let id = &auth.instance().id;
            let Some(pinned_rev) = generation
                .pins()
                .iter()
                .find(|p| &p.authority == id)
                .map(|p| p.revision)
            else {
                status = DimensionCurrency::Stale {
                    detail: format!("authority {id:?} missing from generation pin"),
                };
                break;
            };
            match auth.changes_since(pinned_rev) {
                Ok(cs) => {
                    if cs.to_revision > pinned_rev {
                        status = DimensionCurrency::Superseded {
                            detail: format!(
                                "authority {id:?} advanced from r{pinned_rev} to r{}",
                                cs.to_revision
                            ),
                        };
                        break;
                    }
                }
                Err(e) => {
                    status = DimensionCurrency::Unavailable {
                        detail: format!("authority {id:?} unavailable: {e}"),
                    };
                    break;
                }
            }
        }
        status
    } else {
        DimensionCurrency::Stale {
            detail: format!("quarantined authorities: {:?}", lexicon.quarantined()),
        }
    };

    CurrentnessReport {
        source,
        identity,
        recognition,
        policy,
        permission,
    }
}

/// Interpretation semantics for bidirectional identity/source occurrence queries (`PH-04F` sec 27).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum ReverseInterpretation {
    /// Matches occurrences directly attributed to the requested observed identity.
    ObservedIdentity,
    /// Matches occurrences whose current governed canonical resolution lands on the requested identity.
    CanonicalIdentity,
}

/// Whether occurrences represent all permission-eligible candidates or S-14 selected spans.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum PopulationMode {
    EvidencePopulation,
    SelectedPopulation,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum OccurrenceMechanismKind {
    Exact,
    StructuralWitness,
    Approximate,
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum OccurrenceMechanismProvenance {
    Exact {
        surface_role: SurfaceSource,
        surface_text: String,
    },
    StructuralWitness {
        rule_id: u32,
        rule_version: u32,
        rule_name: String,
    },
    Approximate {
        candidate_key: String,
        distance: u8,
    },
}

/// Durable, portable source-bound occurrence record (`PH-04C` sec 14-15).
/// Contains no generation-local ordinals, surface slots, or process activation counters.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ConservedOccurrence {
    pub source_binding: DurableSourceBinding,
    pub observed_identity: IdentityRef,
    pub canonical_identity: Option<IdentityRef>,
    pub canonical_status: CanonicalResolution,
    pub mechanism_kind: OccurrenceMechanismKind,
    pub mechanism_provenance: OccurrenceMechanismProvenance,
    pub profile_digest: [u8; 32],
    pub generation_digest: [u8; 32],
    pub generation_seal: [u8; 32],
    pub authority_revision: u64,
    pub selected: bool,
}

impl ConservedOccurrence {
    /// Comparable durable tuple key used for forward/reverse invariant verification (`PH-04F` sec 30).
    pub fn equivalence_key(&self) -> OccurrenceEquivalenceKey {
        OccurrenceEquivalenceKey {
            source_binding: self.source_binding.clone(),
            observed_identity: self.observed_identity.clone(),
            canonical_identity: self.canonical_identity.clone(),
            mechanism_kind: self.mechanism_kind,
            mechanism_provenance: self.mechanism_provenance.clone(),
            profile_digest: self.profile_digest,
            generation_digest: self.generation_digest,
            authority_revision: self.authority_revision,
            selected: self.selected,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct OccurrenceEquivalenceKey {
    pub source_binding: DurableSourceBinding,
    pub observed_identity: IdentityRef,
    pub canonical_identity: Option<IdentityRef>,
    pub mechanism_kind: OccurrenceMechanismKind,
    pub mechanism_provenance: OccurrenceMechanismProvenance,
    pub profile_digest: [u8; 32],
    pub generation_digest: [u8; 32],
    pub authority_revision: u64,
    pub selected: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum MultiSourceIncompleteReason {
    SourceCountLimit,
    TotalBytesLimit,
    TotalOccurrencesLimit,
    ExpandedAssociationsLimit,
    MaterializedBytesLimit,
    OversizedSource { resource_id: String, bytes: usize },
    PermissionDenied { resource_id: String },
    Cancelled,
    ScopedSourcePopulation(String),
    PerSourceRecognition(IncompleteReason),
}

/// Resource budgets for multi-source forward and reverse operations (`PH-04H` sec 34-35).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct MultiSourceBudget {
    pub max_sources: usize,
    pub max_total_bytes: usize,
    pub max_total_occurrences: usize,
    pub max_expanded_associations: usize,
    pub max_materialized_bytes: usize,
    pub per_source_budget: AcquisitionBudget,
}

impl MultiSourceBudget {
    pub const FROZEN: Self = Self {
        max_sources: 4_096,
        max_total_bytes: 16 * 1024 * 1024,
        max_total_occurrences: 65_536,
        max_expanded_associations: 131_072,
        max_materialized_bytes: 8 * 1024 * 1024,
        per_source_budget: AcquisitionBudget::FROZEN,
    };
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ConservedAcquisitionResult {
    pub source_revision: RevisionRef,
    pub currentness: CurrentnessReport,
    pub population_mode: PopulationMode,
    pub interpretation: ReverseInterpretation,
    pub occurrences: Vec<ConservedOccurrence>,
    pub complete: bool,
    pub incomplete_reason: Option<MultiSourceIncompleteReason>,
    pub visible_literal_occurrences: usize,
    pub source_bytes_read: usize,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ReverseOccurrencesResult {
    pub requested_identities: BTreeSet<IdentityRef>,
    pub interpretation: ReverseInterpretation,
    pub population_mode: PopulationMode,
    pub population_digest: [u8; 32],
    pub generation_digest: [u8; 32],
    pub generation_seal: [u8; 32],
    pub profile_digest: [u8; 32],
    pub access_context_digest: [u8; 32],
    pub scanned_revisions: Vec<RevisionRef>,
    pub occurrences: Vec<ConservedOccurrence>,
    pub complete_within_authorized_population: bool,
    pub incomplete_reasons: Vec<MultiSourceIncompleteReason>,
    pub total_source_bytes_read: usize,
    pub from_cache: bool,
}

/// Optional continuation pin validating page resumes against matching population/profile/access (`PH-04H` sec 36).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ContinuationPin {
    pub population_digest: [u8; 32],
    pub generation_digest: [u8; 32],
    pub profile_digest: [u8; 32],
    pub access_context_digest: [u8; 32],
    pub interpretation: ReverseInterpretation,
    pub population_mode: PopulationMode,
    pub next_source_index: usize,
}

impl ContinuationPin {
    pub fn validate_against(
        &self,
        population_digest: [u8; 32],
        generation_digest: [u8; 32],
        profile_digest: [u8; 32],
        access_context_digest: [u8; 32],
        interpretation: ReverseInterpretation,
        population_mode: PopulationMode,
    ) -> Result<(), ConservationError> {
        if self.population_digest != population_digest
            || self.generation_digest != generation_digest
            || self.profile_digest != profile_digest
            || self.access_context_digest != access_context_digest
            || self.interpretation != interpretation
            || self.population_mode != population_mode
        {
            return Err(ConservationError::InvalidPaginationPin(
                "population, generation, profile, access context, or interpretation changed".into(),
            ));
        }
        Ok(())
    }
}

/// Forward conserved source-to-identity acquisition (`PH-04A`, `PH-04D`, `PH-04E`, `PH-04F`).
#[allow(clippy::too_many_arguments)]
pub fn acquire_conserved_in_source(
    lexicon: &PharosLexicon,
    generation: &LexicalGeneration,
    provider: &dyn SourceProvider,
    reference: &RevisionRef,
    authorities: &[&dyn IdentityAuthority],
    access: &dyn SourceAccessContext,
    read_policy: ReadPolicy,
    population_mode: PopulationMode,
    interpretation: ReverseInterpretation,
    scope: &ScopeKey,
    budget: AcquisitionBudget,
) -> Result<ConservedAcquisitionResult, ConservationError> {
    let authority_map = build_authority_map(authorities);

    // Stage 1: Permission check BEFORE touching payload bytes or scanning.
    let currentness = evaluate_currentness(
        lexicon,
        generation,
        provider,
        reference,
        authorities,
        access,
        PermissionCheckStage::BeforeRead,
    );
    if matches!(currentness.permission, DimensionCurrency::Denied { .. }) {
        return Err(ConservationError::PermissionDenied {
            stage: PermissionCheckStage::BeforeRead,
            resource_id: reference.resource_id.clone(),
            reason: match &currentness.permission {
                DimensionCurrency::Denied { detail } => detail.clone(),
                _ => "denied".into(),
            },
        });
    }
    if read_policy == ReadPolicy::RequireCurrent && !currentness.all_current() {
        return Err(ConservationError::NotCurrent(Box::new(currentness)));
    }

    // Check metadata length BEFORE allocating full revision preparation if oversized.
    let meta = provider.revision_metadata(reference)?;
    if meta.payload_length as usize > budget.max_source_bytes {
        return Err(ConservationError::Source(
            SourceProviderError::SourceTooLarge {
                bytes: meta.payload_length as usize,
                max: budget.max_source_bytes,
            },
        ));
    }

    let verified = provider.read_verified_revision(reference, None)?;

    // Stage 2: Revalidate permission across acquisition transition.
    if let Err(reason) = access.authorize_source(
        provider.store_namespace(),
        &reference.resource_id,
        PermissionCheckStage::DuringAcquisition,
    ) {
        return Err(ConservationError::PermissionDenied {
            stage: PermissionCheckStage::DuringAcquisition,
            resource_id: reference.resource_id.clone(),
            reason,
        });
    }

    let (occurrences, visible_occurrences, complete, per_source_incomplete) =
        extract_exact_occurrences_from_verified(
            lexicon,
            generation,
            &verified,
            &authority_map,
            access,
            population_mode,
            interpretation,
            scope,
            budget,
        )?;

    // Stage 3: Final permission check BEFORE returning evidence.
    if let Err(reason) = access.authorize_source(
        provider.store_namespace(),
        &reference.resource_id,
        PermissionCheckStage::BeforeReturn,
    ) {
        return Err(ConservationError::PermissionDenied {
            stage: PermissionCheckStage::BeforeReturn,
            resource_id: reference.resource_id.clone(),
            reason,
        });
    }

    Ok(ConservedAcquisitionResult {
        source_revision: verified.meta.reference,
        currentness,
        population_mode,
        interpretation,
        occurrences,
        complete,
        incomplete_reason: per_source_incomplete
            .map(MultiSourceIncompleteReason::PerSourceRecognition),
        visible_literal_occurrences: visible_occurrences,
        source_bytes_read: verified.text.len(),
    })
}

struct ContextAccessBridge<'a> {
    inner: &'a dyn SourceAccessContext,
    store_namespace: &'a str,
    resource_id: &'a str,
}

impl AccessPolicy for ContextAccessBridge<'_> {
    fn allow_source(&self, _binding: &crate::recognition::SourceBinding) -> bool {
        self.inner
            .authorize_source(
                self.store_namespace,
                self.resource_id,
                PermissionCheckStage::DuringAcquisition,
            )
            .is_ok()
    }

    fn allow_identity(&self, identity: &IdentityRef, _scope: &ScopeKey) -> bool {
        self.inner.allow_identity(identity)
            && self.inner.allow_association(self.resource_id, identity)
    }
}

/// Runs permission-qualified Three Eyes composition over an isolated verified BC1 source
/// (`PH-04D`, `PH-04E` sec 20-23, `PH-04I` sec 42).
#[allow(clippy::too_many_arguments)]
pub fn acquire_conserved_three_eyes_in_source(
    lexicon: &PharosLexicon,
    generation: &LexicalGeneration,
    provider: &dyn SourceProvider,
    reference: &RevisionRef,
    authorities: &[&dyn IdentityAuthority],
    access: &dyn SourceAccessContext,
    read_policy: ReadPolicy,
    policy: &CooperationPolicy,
    scope: &ScopeKey,
) -> Result<(CurrentnessReport, ThreeEyesResult), ConservationError> {
    let currentness = evaluate_currentness(
        lexicon,
        generation,
        provider,
        reference,
        authorities,
        access,
        PermissionCheckStage::BeforeRead,
    );
    if matches!(currentness.permission, DimensionCurrency::Denied { .. }) {
        return Err(ConservationError::PermissionDenied {
            stage: PermissionCheckStage::BeforeRead,
            resource_id: reference.resource_id.clone(),
            reason: match &currentness.permission {
                DimensionCurrency::Denied { detail } => detail.clone(),
                _ => "denied".into(),
            },
        });
    }
    if read_policy == ReadPolicy::RequireCurrent && !currentness.all_current() {
        return Err(ConservationError::NotCurrent(Box::new(currentness)));
    }

    let meta = provider.revision_metadata(reference)?;
    if meta.payload_length as usize > policy.exact_budget.max_source_bytes {
        return Err(ConservationError::Source(
            SourceProviderError::SourceTooLarge {
                bytes: meta.payload_length as usize,
                max: policy.exact_budget.max_source_bytes,
            },
        ));
    }

    let verified = provider.read_verified_revision(reference, None)?;

    if let Err(reason) = access.authorize_source(
        provider.store_namespace(),
        &reference.resource_id,
        PermissionCheckStage::DuringAcquisition,
    ) {
        return Err(ConservationError::PermissionDenied {
            stage: PermissionCheckStage::DuringAcquisition,
            resource_id: reference.resource_id.clone(),
            reason,
        });
    }

    let rec_binding = verified.to_recognition_binding();
    let prepared = PreparedSource::prepare_checked(
        &verified.text,
        lexicon.profile(),
        rec_binding.clone(),
        policy.exact_budget,
    )
    .map_err(LexiconError::Recognition)?;

    let bridge = ContextAccessBridge {
        inner: access,
        store_namespace: provider.store_namespace(),
        resource_id: &reference.resource_id,
    };

    let mut exact_decision = MechanismDecision::NotRequested;
    let mut structural_decision = MechanismDecision::NotRequested;
    let mut approx_decision = MechanismDecision::NotRequested;
    let mut tokenized_freshly = false;
    let mut regions_considered = 0usize;
    let mut approx_queries_issued = 0usize;
    let mut approx_first_use = None;
    let mut complete_semantics = true;

    let (exact_ev, exact_sel) = if policy.enable_exact {
        let ev = recognition::recognise_prepared_filtered(
            generation,
            &prepared,
            scope,
            &rec_binding,
            generation.boundary_policy(),
            policy.exact_budget,
            |id| bridge.allow_identity(id, scope),
        )
        .map_err(LexiconError::Recognition)?;
        if !ev.is_complete() {
            complete_semantics = false;
        }
        let sel = if currentness.all_current() {
            Some(recognition::select(&ev, |id| lexicon.resolution_status(id)))
        } else {
            None
        };
        exact_decision = MechanismDecision::Activated {
            reason: "permission_filtered_exact".into(),
        };
        (Some(ev), sel)
    } else {
        (None, None)
    };

    let eye_currentness = if currentness.all_current() {
        Currentness::Current
    } else {
        Currentness::Historical
    };

    let structural_ev = if policy.enable_structural {
        let programs = generation
            .structural_programs()
            .ok_or(LexiconError::NoStructuralProgram)?;
        if policy.exact_to_structural == ExactToStructuralPolicy::MandatoryAnchorProofOrFallback
            && programs.can_skip_canonical(prepared.canonical()).is_some()
        {
            structural_decision = MechanismDecision::SkippedByPolicy {
                reason: "mandatory_literal_anchor_absent_canonical_skip".into(),
            };
            None
        } else {
            let (pt, fresh) =
                prepared.get_or_init_tokens_tracked(&programs.vocabulary, exact_ev.as_ref());
            tokenized_freshly |= fresh;
            if policy.exact_to_structural == ExactToStructuralPolicy::MandatoryAnchorProofOrFallback
                && programs.can_skip_safely(&pt.tokens).is_some()
            {
                structural_decision = MechanismDecision::SkippedByPolicy {
                    reason: "mandatory_literal_anchor_absent_proven_complete".into(),
                };
                None
            } else {
                regions_considered = pt.regions.len();
                let ev = run_structural_over_regions(
                    generation,
                    programs,
                    pt,
                    None,
                    &rec_binding,
                    &policy.structural_limits,
                    eye_currentness.clone(),
                )?;
                if ev.completion != NfaStatus::Complete {
                    complete_semantics = false;
                }
                structural_decision = MechanismDecision::Activated {
                    reason: "permission_filtered_structural_scan".into(),
                };
                Some(ev)
            }
        }
    } else {
        None
    };

    let mut approximate = Vec::new();
    let mut compound = Vec::new();
    if let (Some(ex), Some(st)) = (exact_ev.as_ref(), structural_ev.as_ref()) {
        compound.extend(compose_exact_structural(ex, st));
    }

    if policy.enable_approximate {
        if let StructuralToApproxPolicy::UnmatchedCaptures {
            policy: lev_policy,
            radius,
            limits,
        } = policy.structural_to_approx
        {
            if let (Some(st), Some(programs)) =
                (structural_ev.as_ref(), generation.structural_programs())
            {
                let mut queried = BTreeSet::new();
                for w in &st.witnesses {
                    let Some(&spec_idx) = programs.by_id.get(&w.rule_id) else {
                        continue;
                    };
                    let spec = &programs.specs[spec_idx];
                    for slot in &spec.approx_capture_slots {
                        let Some(Some(cap)) = w.captures.get(*slot as usize) else {
                            continue;
                        };
                        let covered_by_exact = exact_ev.as_ref().is_some_and(|ex| {
                            ex.candidates.iter().any(|c| {
                                c.eligibility == Eligibility::Eligible
                                    && c.source_span == cap.source_span
                            })
                        });
                        if covered_by_exact || !queried.insert(cap.source_span) {
                            continue;
                        }
                        if let Some(slice) = verified.text.get(cap.source_span.0..cap.source_span.1)
                        {
                            approx_queries_issued += 1;
                            let (mut aev, metrics, was_first): (ApproximateEvidence, _, bool) =
                                run_approximate(
                                    generation,
                                    &ApproximateQuerySpec {
                                        query_text: slice.to_owned(),
                                        source_span: Some(cap.source_span),
                                        policy: lev_policy,
                                        radius,
                                        limits,
                                        scope: scope.clone(),
                                    },
                                    policy.approx_population,
                                    &bridge,
                                )
                                .map_err(LexiconError::Approximate)?;
                            if was_first && approx_first_use.is_none() {
                                approx_first_use = Some(metrics);
                            }
                            aev.currentness = eye_currentness.clone();
                            for cand in &aev.candidates {
                                compound.push(CompoundWitness {
                                    kind: CompoundWitnessKind::StructureGuidedApproximate,
                                    primary_span: cap.source_span,
                                    provenance: vec![
                                        WitnessProvenance::Structural {
                                            rule_id: w.rule_id,
                                            rule_version: w.rule_version,
                                            rule_name: w.rule_name.clone(),
                                            token_span: w.token_span,
                                            source_span: w.source_span,
                                            captures: w.captures.clone(),
                                        },
                                        WitnessProvenance::Approximate {
                                            query_span: cap.source_span,
                                            candidate_key: cand.key.clone(),
                                            distance: cand.distance,
                                            policy: lev_policy,
                                            radius,
                                            identities: cand.identities.clone(),
                                        },
                                    ],
                                    completion_complete: complete_semantics,
                                });
                            }
                            approximate.push(aev);
                        }
                    }
                }
                approx_decision = MechanismDecision::Activated {
                    reason: "unmatched_capture_approximate_recruitment".into(),
                };
            }
        }
    }

    if let Err(reason) = access.authorize_source(
        provider.store_namespace(),
        &reference.resource_id,
        PermissionCheckStage::BeforeReturn,
    ) {
        return Err(ConservationError::PermissionDenied {
            stage: PermissionCheckStage::BeforeReturn,
            resource_id: reference.resource_id.clone(),
            reason,
        });
    }

    let receipt = policy.record_receipt.then_some(RecruitmentReceipt {
        exact: exact_decision,
        structural: structural_decision,
        approximate: approx_decision,
        structural_regions_considered: regions_considered,
        approximate_queries_issued: approx_queries_issued,
        approximate_first_use_build: approx_first_use,
        tokenized_freshly,
        generation_digest: generation.digest(),
        complete_semantics,
    });

    Ok((
        currentness,
        ThreeEyesResult {
            generation_digest: generation.digest(),
            profile_digest: generation.profile_digest(),
            access_state: AccessState::Authorized,
            currentness: eye_currentness,
            exact: exact_ev,
            exact_selection: exact_sel,
            structural: structural_ev,
            approximate,
            compound,
            receipt,
        },
    ))
}

/// Batched reverse identity-to-source acquisition over a pinned authorized source population
/// (`PH-04F` sec 26-30, `PH-04H` sec 34-36).
///
/// Scans each authorized source at most ONCE for all `requested_identities` rather than rebuilding
/// per-entity automata or rescanning per entity.
#[allow(clippy::too_many_arguments)]
pub fn occurrences_for_identities(
    lexicon: &PharosLexicon,
    generation: &LexicalGeneration,
    provider: &dyn SourceProvider,
    population: &AuthorizedSourcePopulation,
    requested_identities: &BTreeSet<IdentityRef>,
    authorities: &[&dyn IdentityAuthority],
    access: &dyn SourceAccessContext,
    read_policy: ReadPolicy,
    population_mode: PopulationMode,
    interpretation: ReverseInterpretation,
    scope: &ScopeKey,
    budget: MultiSourceBudget,
    cancel_flag: Option<&AtomicBool>,
    mut cache: Option<&mut EphemeralOccurrenceCache>,
) -> Result<ReverseOccurrencesResult, ConservationError> {
    if population.store_instance != provider.store_instance() {
        return Err(ConservationError::Source(
            SourceProviderError::InstanceMismatch {
                expected: provider.store_instance().to_owned(),
                got: population.store_instance.clone(),
            },
        ));
    }
    if population.store_namespace != provider.store_namespace() {
        return Err(ConservationError::Source(
            SourceProviderError::NamespaceMismatch {
                expected: provider.store_namespace().to_owned(),
                got: population.store_namespace.clone(),
            },
        ));
    }

    let authority_map = build_authority_map(authorities);
    let visible_targets: BTreeSet<IdentityRef> = requested_identities
        .iter()
        .filter(|id| access.allow_identity(id))
        .cloned()
        .collect();

    let population_digest = population.population_digest();
    let generation_seal = generation.canonical_seal();
    let generation_digest = generation.digest();
    let profile_digest = generation.profile_digest();
    let access_digest = access.context_digest();
    let auth_rev_digest = compute_authorities_digest(generation);

    // Filter Stage 1: BeforeEnumeration access check. Also resolve head revisions while checking cache key.
    let mut authorized_revs: Vec<RevisionRef> = Vec::new();
    let mut incomplete_reasons: Vec<MultiSourceIncompleteReason> = Vec::new();
    if let crate::source_provider::PopulationCompleteness::Scoped { reason } =
        &population.completeness
    {
        incomplete_reasons.push(MultiSourceIncompleteReason::ScopedSourcePopulation(
            reason.clone(),
        ));
    }

    for (idx, resource_id) in population.resources.iter().enumerate() {
        if cancel_flag.is_some_and(|c| c.load(Ordering::Relaxed)) {
            incomplete_reasons.push(MultiSourceIncompleteReason::Cancelled);
            break;
        }
        if idx >= budget.max_sources {
            incomplete_reasons.push(MultiSourceIncompleteReason::SourceCountLimit);
            break;
        }
        if access
            .authorize_source(
                provider.store_namespace(),
                resource_id,
                PermissionCheckStage::BeforeEnumeration,
            )
            .is_err()
        {
            incomplete_reasons.push(MultiSourceIncompleteReason::PermissionDenied {
                resource_id: resource_id.clone(),
            });
            continue;
        }
        match provider.inspect_head(resource_id)? {
            Some(head) => {
                authorized_revs.push(RevisionRef::new(head.resource_id, head.current_revision_id))
            }
            None => {
                return Err(ConservationError::Source(
                    SourceProviderError::ResourceNotFound(resource_id.clone()),
                ));
            }
        }
    }

    let revisions_digest = compute_revisions_digest(&authorized_revs);
    let cache_key = CacheKey {
        population_digest,
        revisions_digest,
        generation_digest,
        profile_digest,
        authority_revisions_digest: auth_rev_digest,
        access_context_digest: access_digest,
        interpretation,
        population_mode,
        requested_digest: compute_identities_digest(&visible_targets),
    };

    if let Some(cached) = cache.as_deref_mut().and_then(|c| c.get_counted(&cache_key)) {
        let mut res = cached;
        res.from_cache = true;
        return Ok(res);
    }

    let mut total_bytes_read = 0usize;
    let mut total_occurrences_seen = 0usize;
    let mut materialized_bytes = 0usize;
    let mut scanned_revisions = Vec::new();
    let mut matched_occurrences = Vec::new();

    for rev_ref in &authorized_revs {
        if cancel_flag.is_some_and(|c| c.load(Ordering::Relaxed)) {
            incomplete_reasons.push(MultiSourceIncompleteReason::Cancelled);
            break;
        }
        let currentness = evaluate_currentness(
            lexicon,
            generation,
            provider,
            rev_ref,
            authorities,
            access,
            PermissionCheckStage::BeforeRead,
        );
        if matches!(currentness.permission, DimensionCurrency::Denied { .. }) {
            incomplete_reasons.push(MultiSourceIncompleteReason::PermissionDenied {
                resource_id: rev_ref.resource_id.clone(),
            });
            continue;
        }
        if read_policy == ReadPolicy::RequireCurrent && !currentness.all_current() {
            return Err(ConservationError::NotCurrent(Box::new(currentness)));
        }

        let meta = provider.revision_metadata(rev_ref)?;
        let len_usize = meta.payload_length as usize;
        if len_usize > budget.per_source_budget.max_source_bytes {
            incomplete_reasons.push(MultiSourceIncompleteReason::OversizedSource {
                resource_id: rev_ref.resource_id.clone(),
                bytes: len_usize,
            });
            continue;
        }
        if total_bytes_read.saturating_add(len_usize) > budget.max_total_bytes {
            incomplete_reasons.push(MultiSourceIncompleteReason::TotalBytesLimit);
            break;
        }

        let verified = provider.read_verified_revision(rev_ref, None)?;
        total_bytes_read += verified.text.len();

        if access
            .authorize_source(
                provider.store_namespace(),
                &rev_ref.resource_id,
                PermissionCheckStage::DuringAcquisition,
            )
            .is_err()
        {
            incomplete_reasons.push(MultiSourceIncompleteReason::PermissionDenied {
                resource_id: rev_ref.resource_id.clone(),
            });
            continue;
        }

        let (occs, visible_lit, _src_complete, per_src_incomplete) =
            extract_exact_occurrences_from_verified(
                lexicon,
                generation,
                &verified,
                &authority_map,
                access,
                population_mode,
                interpretation,
                scope,
                budget.per_source_budget,
            )?;

        if let Some(reason) = per_src_incomplete {
            incomplete_reasons.push(MultiSourceIncompleteReason::PerSourceRecognition(reason));
        }

        if access
            .authorize_source(
                provider.store_namespace(),
                &rev_ref.resource_id,
                PermissionCheckStage::BeforeReturn,
            )
            .is_err()
        {
            incomplete_reasons.push(MultiSourceIncompleteReason::PermissionDenied {
                resource_id: rev_ref.resource_id.clone(),
            });
            continue;
        }

        scanned_revisions.push(rev_ref.clone());

        for occ in occs {
            let matches_requested = match interpretation {
                ReverseInterpretation::ObservedIdentity => {
                    visible_targets.contains(&occ.observed_identity)
                }
                ReverseInterpretation::CanonicalIdentity => occ
                    .canonical_identity
                    .as_ref()
                    .is_some_and(|canon| visible_targets.contains(canon)),
            };
            if !matches_requested {
                continue;
            }
            if matched_occurrences.len() >= budget.max_expanded_associations {
                incomplete_reasons.push(MultiSourceIncompleteReason::ExpandedAssociationsLimit);
                break;
            }
            let est_bytes = std::mem::size_of::<ConservedOccurrence>() + 128;
            if materialized_bytes.saturating_add(est_bytes) > budget.max_materialized_bytes {
                incomplete_reasons.push(MultiSourceIncompleteReason::MaterializedBytesLimit);
                break;
            }
            materialized_bytes += est_bytes;
            matched_occurrences.push(occ);
        }

        total_occurrences_seen += visible_lit;
        if total_occurrences_seen >= budget.max_total_occurrences {
            incomplete_reasons.push(MultiSourceIncompleteReason::TotalOccurrencesLimit);
            break;
        }
    }

    let complete_within_authorized_population = incomplete_reasons.is_empty();
    let result = ReverseOccurrencesResult {
        requested_identities: visible_targets,
        interpretation,
        population_mode,
        population_digest,
        generation_digest,
        generation_seal,
        profile_digest,
        access_context_digest: access_digest,
        scanned_revisions,
        occurrences: matched_occurrences,
        complete_within_authorized_population,
        incomplete_reasons,
        total_source_bytes_read: total_bytes_read,
        from_cache: false,
    };

    if result.complete_within_authorized_population {
        if let Some(c) = cache {
            c.insert(cache_key, result.clone());
        }
    }

    Ok(result)
}

#[allow(clippy::too_many_arguments)]
fn extract_exact_occurrences_from_verified(
    lexicon: &PharosLexicon,
    generation: &LexicalGeneration,
    verified: &VerifiedSourceRevision,
    authority_map: &BTreeMap<String, &dyn IdentityAuthority>,
    access: &dyn SourceAccessContext,
    population_mode: PopulationMode,
    _interpretation: ReverseInterpretation,
    scope: &ScopeKey,
    budget: AcquisitionBudget,
) -> Result<
    (
        Vec<ConservedOccurrence>,
        usize,
        bool,
        Option<IncompleteReason>,
    ),
    ConservationError,
> {
    let rec_binding = verified.to_recognition_binding();
    let prepared = PreparedSource::prepare_checked(
        &verified.text,
        lexicon.profile(),
        rec_binding.clone(),
        budget,
    )
    .map_err(LexiconError::Recognition)?;

    let res_id = &verified.meta.reference.resource_id;
    let ev: Evidence = recognition::recognise_prepared_filtered(
        generation,
        &prepared,
        scope,
        &rec_binding,
        generation.boundary_policy(),
        budget,
        |id| access.allow_identity(id) && access.allow_association(res_id, id),
    )
    .map_err(LexiconError::Recognition)?;

    let generation_seal = generation.canonical_seal();
    let mut out = Vec::new();
    let mut canonical_cache: BTreeMap<IdentityRef, CanonicalResolution> = BTreeMap::new();

    match population_mode {
        PopulationMode::EvidencePopulation => {
            for cand in &ev.candidates {
                if cand.eligibility != Eligibility::Eligible {
                    continue;
                }
                let canonical_status = canonical_cache
                    .entry(cand.identity.clone())
                    .or_insert_with(|| {
                        lexicon.resolve_canonical_identity(&cand.identity, 16, authority_map)
                    })
                    .clone();
                let canonical_identity = match &canonical_status {
                    CanonicalResolution::Resolved { canonical, .. } => Some(canonical.clone()),
                    _ => None,
                };
                let auth_rev = lexicon
                    .authority_revision(&cand.identity.authority)
                    .unwrap_or(0);
                let surface_text = verified.text[cand.source_span.0..cand.source_span.1].to_owned();
                let binding = verified.durable_binding_for_interval(cand.source_span)?;
                out.push(ConservedOccurrence {
                    source_binding: binding,
                    observed_identity: cand.identity.clone(),
                    canonical_identity,
                    canonical_status,
                    mechanism_kind: OccurrenceMechanismKind::Exact,
                    mechanism_provenance: OccurrenceMechanismProvenance::Exact {
                        surface_role: cand.role,
                        surface_text,
                    },
                    profile_digest: ev.profile_digest,
                    generation_digest: ev.generation_digest,
                    generation_seal,
                    authority_revision: auth_rev,
                    selected: false,
                });
            }
            Ok((out, ev.occurrences, ev.is_complete(), ev.completion))
        }
        PopulationMode::SelectedPopulation => {
            let sel = recognition::select(&ev, |id| lexicon.resolution_status(id));
            for span in &sel.spans {
                match &span.outcome {
                    SelectionOutcome::Unique { identity, role, .. } => {
                        push_selected_occurrence(
                            &mut out,
                            lexicon,
                            verified,
                            authority_map,
                            &mut canonical_cache,
                            identity,
                            *role,
                            span.source_span,
                            ev.profile_digest,
                            ev.generation_digest,
                            generation_seal,
                        )?;
                    }
                    SelectionOutcome::Ambiguous { identities, role } => {
                        for identity in identities {
                            push_selected_occurrence(
                                &mut out,
                                lexicon,
                                verified,
                                authority_map,
                                &mut canonical_cache,
                                identity,
                                *role,
                                span.source_span,
                                ev.profile_digest,
                                ev.generation_digest,
                                generation_seal,
                            )?;
                        }
                    }
                    SelectionOutcome::Blocked { .. } => {}
                }
            }
            Ok((
                out,
                ev.occurrences,
                ev.is_complete() && sel.complete,
                ev.completion,
            ))
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn push_selected_occurrence(
    out: &mut Vec<ConservedOccurrence>,
    lexicon: &PharosLexicon,
    verified: &VerifiedSourceRevision,
    authority_map: &BTreeMap<String, &dyn IdentityAuthority>,
    canonical_cache: &mut BTreeMap<IdentityRef, CanonicalResolution>,
    identity: &IdentityRef,
    role: SurfaceSource,
    source_span: (usize, usize),
    profile_digest: [u8; 32],
    generation_digest: [u8; 32],
    generation_seal: [u8; 32],
) -> Result<(), ConservationError> {
    let canonical_status = canonical_cache
        .entry(identity.clone())
        .or_insert_with(|| lexicon.resolve_canonical_identity(identity, 16, authority_map))
        .clone();
    let canonical_identity = match &canonical_status {
        CanonicalResolution::Resolved { canonical, .. } => Some(canonical.clone()),
        _ => None,
    };
    let auth_rev = lexicon.authority_revision(&identity.authority).unwrap_or(0);
    let surface_text = verified.text[source_span.0..source_span.1].to_owned();
    let binding = verified.durable_binding_for_interval(source_span)?;
    out.push(ConservedOccurrence {
        source_binding: binding,
        observed_identity: identity.clone(),
        canonical_identity,
        canonical_status,
        mechanism_kind: OccurrenceMechanismKind::Exact,
        mechanism_provenance: OccurrenceMechanismProvenance::Exact {
            surface_role: role,
            surface_text,
        },
        profile_digest,
        generation_digest,
        generation_seal,
        authority_revision: auth_rev,
        selected: true,
    });
    Ok(())
}

// ============================================================================
// Dependency-Aware Bounded Ephemeral Cache (PH-04F sec 28, PH-04G sec 31-32)
// ============================================================================

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct CacheKey {
    pub population_digest: [u8; 32],
    pub revisions_digest: [u8; 32],
    pub generation_digest: [u8; 32],
    pub profile_digest: [u8; 32],
    pub authority_revisions_digest: [u8; 32],
    pub access_context_digest: [u8; 32],
    pub interpretation: ReverseInterpretation,
    pub population_mode: PopulationMode,
    pub requested_digest: [u8; 32],
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct CacheStats {
    pub hits: u64,
    pub misses: u64,
    pub invalidations: u64,
    pub evictions: u64,
    pub entries: usize,
    pub estimated_bytes: usize,
}

/// Bounded ephemeral occurrence cache pinned to population, revisions, generation, profile,
/// authority revisions, and access context (`PH-04E` sec 24, `PH-04F` sec 28).
pub struct EphemeralOccurrenceCache {
    max_entries: usize,
    max_bytes: usize,
    order: VecDeque<CacheKey>,
    entries: BTreeMap<CacheKey, (usize, ReverseOccurrencesResult)>,
    stats: CacheStats,
}

impl EphemeralOccurrenceCache {
    pub fn new(max_entries: usize, max_bytes: usize) -> Self {
        Self {
            max_entries: max_entries.max(1),
            max_bytes: max_bytes.max(512),
            order: VecDeque::new(),
            entries: BTreeMap::new(),
            stats: CacheStats::default(),
        }
    }

    pub fn stats(&self) -> CacheStats {
        let mut s = self.stats;
        s.entries = self.entries.len();
        s
    }

    pub fn get(&self, key: &CacheKey) -> Option<&ReverseOccurrencesResult> {
        self.entries.get(key).map(|(_, v)| v)
    }

    pub fn get_counted(&mut self, key: &CacheKey) -> Option<ReverseOccurrencesResult> {
        if let Some((_, v)) = self.entries.get(key) {
            self.stats.hits += 1;
            Some(v.clone())
        } else {
            self.stats.misses += 1;
            None
        }
    }

    pub fn insert(&mut self, key: CacheKey, val: ReverseOccurrencesResult) {
        let est = std::mem::size_of::<ReverseOccurrencesResult>()
            + val.occurrences.len() * (std::mem::size_of::<ConservedOccurrence>() + 128)
            + 256;
        if est > self.max_bytes {
            return;
        }
        if let Some((old_bytes, _)) = self.entries.remove(&key) {
            self.stats.estimated_bytes = self.stats.estimated_bytes.saturating_sub(old_bytes);
            self.order.retain(|k| k != &key);
        }
        while self.entries.len() >= self.max_entries
            || self.stats.estimated_bytes.saturating_add(est) > self.max_bytes
        {
            let Some(evicted) = self.order.pop_front() else {
                break;
            };
            if let Some((b, _)) = self.entries.remove(&evicted) {
                self.stats.estimated_bytes = self.stats.estimated_bytes.saturating_sub(b);
                self.stats.evictions += 1;
            }
        }
        self.stats.estimated_bytes += est;
        self.order.push_back(key.clone());
        self.entries.insert(key, (est, val));
    }

    /// Invalidates any entry scanning `resource_id` (`SourceSupersession`).
    pub fn invalidate_resource(&mut self, resource_id: &str) {
        let doomed: Vec<CacheKey> = self
            .entries
            .iter()
            .filter(|(_, (_, res))| {
                res.scanned_revisions
                    .iter()
                    .any(|r| r.resource_id == resource_id)
            })
            .map(|(k, _)| k.clone())
            .collect();
        for k in doomed {
            if let Some((b, _)) = self.entries.remove(&k) {
                self.stats.estimated_bytes = self.stats.estimated_bytes.saturating_sub(b);
                self.stats.invalidations += 1;
            }
            self.order.retain(|item| item != &k);
        }
    }

    /// Surgical invalidation on alias add/remove (also clears previously empty sources!).
    pub fn invalidate_for_lexical_change(&mut self) {
        self.invalidate_all();
    }

    pub fn invalidate_all(&mut self) {
        self.stats.invalidations += self.entries.len() as u64;
        self.entries.clear();
        self.order.clear();
        self.stats.estimated_bytes = 0;
    }
}

fn build_authority_map<'a>(
    authorities: &[&'a dyn IdentityAuthority],
) -> BTreeMap<String, &'a dyn IdentityAuthority> {
    let mut map = BTreeMap::new();
    for &auth in authorities {
        map.insert(auth.instance().id.clone(), auth);
    }
    map
}

fn compute_revisions_digest(revs: &[RevisionRef]) -> [u8; 32] {
    let mut h = blake3::Hasher::new();
    h.update(b"pharos.revision-set/v1\0");
    h.update(&(revs.len() as u64).to_le_bytes());
    for r in revs {
        h.update(&(r.resource_id.len() as u64).to_le_bytes());
        h.update(r.resource_id.as_bytes());
        h.update(&(r.revision_id.len() as u64).to_le_bytes());
        h.update(r.revision_id.as_bytes());
    }
    *h.finalize().as_bytes()
}

fn compute_identities_digest(ids: &BTreeSet<IdentityRef>) -> [u8; 32] {
    let mut h = blake3::Hasher::new();
    h.update(b"pharos.identity-filter/v1\0");
    h.update(&(ids.len() as u64).to_le_bytes());
    for id in ids {
        let enc = id.encode();
        h.update(&(enc.len() as u64).to_le_bytes());
        h.update(enc.as_bytes());
    }
    *h.finalize().as_bytes()
}

fn compute_authorities_digest(generation: &LexicalGeneration) -> [u8; 32] {
    let mut h = blake3::Hasher::new();
    h.update(b"pharos.authority-pins/v1\0");
    h.update(&(generation.pins().len() as u64).to_le_bytes());
    for pin in generation.pins() {
        h.update(&(pin.authority.len() as u64).to_le_bytes());
        h.update(pin.authority.as_bytes());
        h.update(&pin.revision.to_le_bytes());
    }
    *h.finalize().as_bytes()
}
