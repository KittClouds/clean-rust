//! CF-01: Common Computational Language — typed acquisition obligations, witness/hint/superset
//! contracts, evidence geometry, derivation provenance, and stopping conditions (`PH-05` sec 8-16).

use pharos_lexicon::{
    CanonicalResolution, ConservedOccurrence, DigestAlgorithm, DurableSourceBinding, IdentityRef,
    OccurrenceMechanismKind, ReadPolicy, StructuralWitness,
};
use serde::{Deserialize, Serialize};
use std::collections::BTreeSet;

/// Organ participating in Confluence cooperative execution (`PH-05` sec 31).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum OrganId {
    Bc1,
    PharosExact,
    PharosStructural,
    PharosApproximate,
    PharosReverse,
    GenesisLexical,
    MemoryAscentGraph,
    FirstBreathNumerical,
    ConfluenceCoordinator,
}

/// Explicitly declared acquisition responsibility (`PH-05` sec 8).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum ObligationKind {
    DirectLexical,
    RegisteredIdentity,
    IdentityConditionedSources,
    StructuralWitness,
    ApproximateLexical,
    NumericalNeighbor,
    RegisteredGraphTraversal,
    CompoundComposition,
}

/// Fulfillment state of one acquisition obligation (`PH-05` sec 11, 37).
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum ObligationStatus {
    Requested,
    Satisfied,
    PartiallySatisfied { detail: String },
    Refused { code: String, reason: String },
    NotAttempted,
    Remaining,
}

/// Clean separation of six distinct execution outcomes (`PH-05` sec 9).
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum MechanismOutcome {
    CompletedWithEvidence { items: usize },
    CompletedEmpty,
    Incomplete { reason: String },
    Refused { code: String, reason: String },
    Unavailable { organ: OrganId, detail: String },
    NotRequested,
    SkippedUnderPolicy { reason: String },
}

/// Mandatory distinction between sound restriction and heuristic recruitment (`PH-05` sec 10).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum RestrictionSoundness {
    SoundWithinDeclaredObligation,
    HeuristicRecruitment,
}

/// A declared obligation attached to a request (`PH-05` sec 8).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AcquisitionObligation {
    pub obligation_id: String,
    pub kind: ObligationKind,
    pub source_population_digest: [u8; 32],
    pub require_complete: bool,
    pub status: ObligationStatus,
}

/// Inter-organ hint returned by ranked lexical or approximate shortlist engines (`PH-05` sec 9).
/// Ranked hints NEVER prove exhaustive absence.
#[derive(Clone, Debug, PartialEq)]
pub struct RankedHint {
    pub organ: OrganId,
    pub resource_id: String,
    pub revision_id: String,
    pub rank: usize,
    pub score: Option<f32>,
    pub soundness: RestrictionSoundness,
    pub exhaustive: bool,
}

/// Proven candidate population restricting downstream work ONLY while prerequisites hold (`PH-05` sec 9-10).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CandidateSuperset {
    pub organ: OrganId,
    pub candidate_resources: BTreeSet<String>,
    pub soundness: RestrictionSoundness,
    pub prerequisites_digest: [u8; 32],
    pub complete_within_authorized_set: bool,
}

/// Typed source-coordinate relationship between two observations (`PH-05` sec 15).
/// Coordinate overlap NEVER implies identity equality; structural path NEVER implies entailment.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum CoordinateRelation {
    Equal,
    Contains,
    Overlaps,
    Adjacent { gap_bytes: usize },
    RegisteredPath { relation_tag: u16 },
    Distinct,
}

/// Computes the exact geometric relationship between two [`DurableSourceBinding`] intervals.
pub fn relate_coordinates(
    a: &DurableSourceBinding,
    b: &DurableSourceBinding,
) -> CoordinateRelation {
    if a.store_instance != b.store_instance
        || a.store_namespace != b.store_namespace
        || a.resource_id != b.resource_id
        || a.revision_id != b.revision_id
        || a.content_digest != b.content_digest
        || a.digest_algorithm != b.digest_algorithm
    {
        return CoordinateRelation::Distinct;
    }
    let (a0, a1) = a.interval;
    let (b0, b1) = b.interval;
    if a0 == b0 && a1 == b1 {
        CoordinateRelation::Equal
    } else if (a0 <= b0 && b1 <= a1) || (b0 <= a0 && a1 <= b1) {
        CoordinateRelation::Contains
    } else if a0 < b1 && b0 < a1 {
        CoordinateRelation::Overlaps
    } else if a1 <= b0 {
        CoordinateRelation::Adjacent { gap_bytes: b0 - a1 }
    } else {
        CoordinateRelation::Adjacent { gap_bytes: a0 - b1 }
    }
}

/// Origin contribution inside a derivation chain (`PH-05` sec 16).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct DerivationStep {
    pub organ: OrganId,
    pub circuit_label: String,
    pub recruited_by: Option<OrganId>,
    pub source_binding: Option<DurableSourceBinding>,
    pub authority_revision: Option<u64>,
    pub read_policy: ReadPolicy,
    pub complete: bool,
    pub note: String,
}

/// Normalized cross-organ observation witness (`PH-05` sec 9, 14, 16).
/// Never uses local ordinals or equal content bytes as cross-organ identity.
#[derive(Clone, Debug, PartialEq)]
pub struct ConfluenceWitness {
    pub witness_id: String,
    pub supplied_by: OrganId,
    pub source_binding: DurableSourceBinding,
    pub observed_identity: Option<IdentityRef>,
    pub canonical_identity: Option<IdentityRef>,
    pub canonical_status: Option<CanonicalResolution>,
    pub mechanism_kind: Option<OccurrenceMechanismKind>,
    pub structural_rule: Option<(u32, u32, String)>,
    pub numerical_score: Option<f32>,
    pub approximate_distance: Option<u8>,
    pub excerpt_preview: Option<String>,
    pub provenance: Vec<DerivationStep>,
}

impl ConfluenceWitness {
    pub fn from_pharos_occurrence(
        witness_id: impl Into<String>,
        circuit: &str,
        recruited_by: Option<OrganId>,
        read_policy: ReadPolicy,
        occ: &ConservedOccurrence,
    ) -> Self {
        let organ = if recruited_by == Some(OrganId::PharosReverse) {
            OrganId::PharosReverse
        } else {
            OrganId::PharosExact
        };
        Self {
            witness_id: witness_id.into(),
            supplied_by: organ,
            source_binding: occ.source_binding.clone(),
            observed_identity: Some(occ.observed_identity.clone()),
            canonical_identity: occ.canonical_identity.clone(),
            canonical_status: Some(occ.canonical_status.clone()),
            mechanism_kind: Some(occ.mechanism_kind),
            structural_rule: None,
            numerical_score: None,
            approximate_distance: None,
            excerpt_preview: None,
            provenance: vec![DerivationStep {
                organ,
                circuit_label: circuit.to_owned(),
                recruited_by,
                source_binding: Some(occ.source_binding.clone()),
                authority_revision: Some(occ.authority_revision),
                read_policy,
                complete: true,
                note: "pharos conserved occurrence".into(),
            }],
        }
    }

    pub fn from_structural(
        witness_id: impl Into<String>,
        binding: DurableSourceBinding,
        w: &StructuralWitness,
        read_policy: ReadPolicy,
        recruited_by: Option<OrganId>,
    ) -> Self {
        Self {
            witness_id: witness_id.into(),
            supplied_by: OrganId::PharosStructural,
            source_binding: binding.clone(),
            observed_identity: None,
            canonical_identity: None,
            canonical_status: None,
            mechanism_kind: Some(OccurrenceMechanismKind::StructuralWitness),
            structural_rule: Some((w.rule_id, w.rule_version, w.rule_name.clone())),
            numerical_score: None,
            approximate_distance: None,
            excerpt_preview: None,
            provenance: vec![DerivationStep {
                organ: OrganId::PharosStructural,
                circuit_label: "pharos-structural".into(),
                recruited_by,
                source_binding: Some(binding),
                authority_revision: None,
                read_policy,
                complete: true,
                note: format!("rule {} v{}", w.rule_name, w.rule_version),
            }],
        }
    }
}

/// Records clean omission of the optional Discovery Virus lane (`PH-05` sec 23).
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum DiscoveryVirusLane {
    Omitted { reason: String },
}

impl Default for DiscoveryVirusLane {
    fn default() -> Self {
        Self::Omitted {
            reason: "discovery-virus-dv-ek-01 remains HOLD without a native bc1-03 adapter; omitted per PH-05 sec 23".into(),
        }
    }
}

/// Composed cross-organ evidence item linking complementary witnesses (`PH-05` sec 15-16, 22).
/// Never inflates confidence by multiplying witness counts over the same source span.
#[derive(Clone, Debug, PartialEq)]
pub struct ComposedEvidenceItem {
    pub item_key: (String, String),
    pub witnesses: Vec<ConfluenceWitness>,
    pub relations: Vec<(usize, usize, CoordinateRelation)>,
    pub contributing_organs: BTreeSet<OrganId>,
    pub derivation_complete: bool,
    pub digest_algorithm_pins: BTreeSet<DigestAlgorithm>,
}
