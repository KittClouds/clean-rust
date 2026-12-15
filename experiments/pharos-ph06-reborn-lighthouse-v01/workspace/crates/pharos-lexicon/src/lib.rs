//! Pharos PH-03: The Three Eyes — coherent native recognition organ uniting exact
//! (`dragonfly-aho`), structural (`dragonfly-nfa`), and approximate (`dragonfly-lev` +
//! `dragonfly-lev-chrysalis`) recognition over shared authority generations and shared prepared
//! sources.

pub mod authority;
pub mod conservation;
pub mod eyes;
pub mod generalized;
pub mod generation;
pub mod identity;
pub mod lexicon;
pub mod profile;
pub mod recognition;
pub mod source_provider;
pub mod unicode;

pub use authority::{
    Assertion, AuthorityCapability, AuthorityChangeSet, AuthorityEntry, AuthorityError,
    AuthoritySnapshot, CanonicalHop, CanonicalResolution, Change, Claim, DanglingReason,
    IdentityAuthority, IdentityLifecycleState, Lifecycle, UnknownLifecycleReason,
};
pub use conservation::{
    acquire_conserved_in_source, acquire_conserved_three_eyes_in_source, evaluate_currentness,
    occurrences_for_identities, CacheKey, CacheStats, ConservationError,
    ConservedAcquisitionResult, ConservedOccurrence, ContinuationPin, CurrentnessReport,
    DimensionCurrency, EphemeralOccurrenceCache, MultiSourceBudget, MultiSourceIncompleteReason,
    OccurrenceEquivalenceKey, OccurrenceMechanismKind, OccurrenceMechanismProvenance,
    PopulationMode, ReadPolicy, ReverseInterpretation, ReverseOccurrencesResult,
};
pub use eyes::{
    analyze_mandatory_literals, AccessPolicy, AccessState, AcquisitionMode, ApproximateAccounting,
    ApproximateBuildMetrics, ApproximateCandidate, ApproximateEvidence, ApproximateIndex,
    ApproximatePopulation, ApproximateQuerySpec, CompoundWitness, CompoundWitnessKind,
    CooperationPolicy, Currentness, ExactToStructuralPolicy, MandatoryRequirement,
    MechanismDecision, PermissiveAccess, PreparedTokens, RecruitmentReceipt, StructuralCapture,
    StructuralEvidence, StructuralProgramSet, StructuralRuleSpec, StructuralToApproxPolicy,
    StructuralVocabulary, StructuralWitness, ThreeEyesResult, WitnessProvenance, CLASS_CAPITALIZED,
    CLASS_EXACT_ELIGIBLE, CLASS_EXACT_HIT, CLASS_HAS_DIGIT, UNKNOWN_TOKEN_ID,
};
pub use generalized::{GeneralizedBundle, PhraseExcludedSurface};
pub use generation::{AuthorityPin, LexicalGeneration, SurfaceRef};
pub use identity::{AuthorityInstance, IdentityError, IdentityRef};
pub use lexicon::{
    AcquiredMatch, AssertionRefusal, ChangeOutcome, ChangeReport, ClaimRecord, IntegrityCheck,
    IntegrityReport, LexiconError, LoadReport, PharosLexicon, Quarantine, ResolutionStatus,
    ResolutionView, ReuseMetrics,
};
pub use profile::{
    AdmissionPolicy, BoundaryPolicy, LexicalProfile, NormalizationPolicy, ProfileError,
};
pub use recognition::{
    AcquisitionBudget, Candidate, DigestAlgorithm, Eligibility, Evidence, IncompleteReason,
    PreparedSource, RecognitionError, SelectedSpan, Selection, SelectionOutcome, SourceBinding,
    Suppression,
};
pub use source_provider::{
    validate_utf8_interval, AuthorizedSourcePopulation, Bc1SourceProvider, ControlledAccessContext,
    DurableSourceBinding, PermissionCheckStage, PermissiveSourceAccess, PopulationCompleteness,
    ResourceHead, SourceAccessContext, SourceProvider, SourceProviderError, SourceRevisionMeta,
    VerifiedSourceRevision,
};
pub use unicode::{
    admit_generalized_surface, canonicalize_unicode_v3_with_offsets, GeneralizedAdmitted,
    PhraseEligibility,
};
