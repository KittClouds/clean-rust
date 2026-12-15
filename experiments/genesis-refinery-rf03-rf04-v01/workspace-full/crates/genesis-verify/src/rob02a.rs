use std::collections::BTreeMap;

use genesis_types::{
    AuthorityTier, EntityId, EvidenceSpanId, RelationType, RevisionId, SourceBinding,
};

use crate::authority::{validate_authority, AuthorityCheck, AuthorityOperand};

pub type PredicateId = RelationType;

#[derive(Clone, Copy, Debug, Default, Eq, Hash, Ord, PartialEq, PartialOrd)]
pub struct VariableId(pub u16);

#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
pub enum QuerySlot {
    Constant(EntityId),
    Variable(VariableId),
}

/// Scope v01 carries the frozen ROB-02A exact context, granularity, and revision checks.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct ScopeContext<'a> {
    pub context_key: Option<&'a str>,
    pub operand_granularity: [Option<&'a str>; 2],
    /// ROB-02A v01 compares exact revision identities. Range/window semantics require a new
    /// contract version; callers must not approximate a window as an exact revision.
    pub revision: Option<RevisionId>,
}

#[derive(Clone, Copy, Debug)]
pub struct QueryRelationContract<'a> {
    pub predicate: PredicateId,
    pub slots: [QuerySlot; 2],
    pub scope: ScopeContext<'a>,
    pub grounded_evidence: &'a [EvidenceSpanId],
}

#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
pub enum Polarity {
    Positive,
    ExplicitDenial,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Modality {
    Established,
    Hypothetical,
    /// Quotation is not represented by the frozen ROB-02A contract and fails closed.
    Quoted,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum DomainAuthority {
    PypaNameNormalization,
    UnicodePropertyValueAliases,
    Rfc9562Representation,
    Unknown,
}

impl DomainAuthority {
    pub(crate) const fn label(self) -> &'static str {
        match self {
            Self::PypaNameNormalization => "pypa-name-normalization",
            Self::UnicodePropertyValueAliases => "unicode-PropertyValueAliases",
            Self::Rfc9562Representation => "rfc9562-representation",
            Self::Unknown => "<unknown>",
        }
    }
}

/// A supplied typed observation. These fields are inputs to the compatibility operator, not
/// independently established claims. Source span existence and entailment remain caller duties.
#[derive(Clone, Copy, Debug)]
pub struct TypedObservation<'a> {
    pub witness_id: u64,
    /// Primary source binding carried by this observation.
    pub binding: SourceBinding,
    /// Additional source spans that independently support its provenance identity. Each must be
    /// resolved separately by the caller; their existence still does not establish entailment.
    pub additional_bindings: &'a [SourceBinding],
    pub predicate: PredicateId,
    pub ordered_operands: [EntityId; 2],
    /// Source-level entity kinds are preserved separately from canonical registry IDs. They are
    /// descriptive inputs only in ROB-02A; equal IDs or equal kind labels do not prove referent
    /// equivalence.
    pub operand_kinds: [Option<&'a str>; 2],
    /// False represents ROB-02A's `order = unordered` input.
    pub order_known: bool,
    pub scope: ScopeContext<'a>,
    pub polarity: Polarity,
    pub modality: Modality,
    /// Preserved as metadata. ROB-02A's domain authority validator is separate from this tier.
    pub authority_tier: AuthorityTier,
    pub domain_authority: Option<DomainAuthority>,
    pub authority_operands: Option<[AuthorityOperand<'a>; 2]>,
    /// Source witness references (`rho` in the frozen instrument).
    pub provenance: &'a [EvidenceSpanId],
}

/// Backward-compatible name for code that already calls supplied observations witnesses.
pub type TypedWitness<'a> = TypedObservation<'a>;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum BearingState {
    Support,
    Oppose,
    Conflict,
    PredicateMismatch,
    BindingMismatch,
    Unresolved,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum DecisionReason {
    Applicable,
    UnsupportedPredicate,
    EntityAbsent,
    PredicateMismatch,
    OrderUnknown,
    RepeatedVariable,
    Reversed,
    BindingMismatch,
    ScopeUnknown,
    ScopeMismatch,
    GranularityMismatch,
    TimeUnknown,
    TimeMismatch,
    Hypothetical,
    Quoted,
    ProvenanceMissing,
    ProvenanceInvalid,
    AuthorityMissing,
    AuthorityUnknown,
    AuthorityRejects,
    AuthorityContradicts,
    ConflictSameBinding,
    RevisionAmbiguous,
}

#[derive(Clone, Copy, Debug, Default, Eq, Hash, Ord, PartialEq, PartialOrd)]
pub struct QueryBinding {
    assignments: [(VariableId, EntityId); 2],
    len: u8,
}

impl QueryBinding {
    pub fn assignments(&self) -> &[(VariableId, EntityId)] {
        &self.assignments[..usize::from(self.len)]
    }

    fn from_sorted(assignments: &[(VariableId, EntityId)]) -> Self {
        let mut value = Self::default();
        let len = assignments.len().min(value.assignments.len());
        value.assignments[..len].copy_from_slice(&assignments[..len]);
        value.len = len as u8;
        value
    }
}

/// The booleans are true only if that stage passed; the staged operator stops at its first
/// failure. `revision_conflict_conjunction` is populated by bundle evaluation, never per witness.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct ResponsibilityTrace {
    pub predicate_ok: bool,
    pub ordered_binding_ok: bool,
    pub scope_compatible: bool,
    pub evidence_admissible: bool,
    pub revision_conflict_conjunction: bool,
}

/// Local assessment of one supplied typed observation. Support and Oppose indicate compatibility
/// with the query contract; neither means the relationship is true or entailed by its source span.
pub fn evaluate_witness(
    query_claim: &QueryRelationContract<'_>,
    witness: &TypedWitness<'_>,
) -> LocalWitnessAssessment {
    let mut trace = ResponsibilityTrace::default();
    let signature = match signature(witness.predicate) {
        Some(signature) => signature,
        None => {
            return failed(
                witness,
                None,
                BearingState::Unresolved,
                DecisionReason::UnsupportedPredicate,
                trace,
            );
        }
    };

    let ids = witness.ordered_operands;
    if query_claim.slots.iter().any(|slot| match *slot {
        QuerySlot::Constant(id) => id != ids[0] && id != ids[1],
        QuerySlot::Variable(_) => false,
    }) {
        return failed(
            witness,
            None,
            BearingState::BindingMismatch,
            DecisionReason::EntityAbsent,
            trace,
        );
    }
    if witness.predicate != query_claim.predicate {
        return failed(
            witness,
            None,
            BearingState::PredicateMismatch,
            DecisionReason::PredicateMismatch,
            trace,
        );
    }
    trace.predicate_ok = true;

    let (orientation, query_binding) =
        match match_binding(query_claim.slots, ids, witness.order_known, signature.order) {
            Ok(binding) => (Orientation::Direct, binding),
            Err(MatchFailure::OrderUnknown) => {
                return failed(
                    witness,
                    None,
                    BearingState::Unresolved,
                    DecisionReason::OrderUnknown,
                    trace,
                );
            }
            Err(MatchFailure::RepeatedVariable) => {
                return failed(
                    witness,
                    None,
                    BearingState::BindingMismatch,
                    DecisionReason::RepeatedVariable,
                    trace,
                );
            }
            Err(MatchFailure::Reversed) => {
                return failed(
                    witness,
                    None,
                    BearingState::BindingMismatch,
                    DecisionReason::Reversed,
                    trace,
                );
            }
            Err(MatchFailure::BindingMismatch) => {
                return failed(
                    witness,
                    None,
                    BearingState::BindingMismatch,
                    DecisionReason::BindingMismatch,
                    trace,
                );
            }
            Err(MatchFailure::SymmetricSwapped(binding)) => (Orientation::Swapped, binding),
        };
    trace.ordered_binding_ok = true;

    if let Some(want) = query_claim.scope.context_key {
        let Some(found) = witness.scope.context_key else {
            return failed(
                witness,
                Some(query_binding),
                BearingState::Unresolved,
                DecisionReason::ScopeUnknown,
                trace,
            );
        };
        if found != want {
            return failed(
                witness,
                Some(query_binding),
                BearingState::Unresolved,
                DecisionReason::ScopeMismatch,
                trace,
            );
        }
    }

    for slot_index in 0..2 {
        let Some(want) = query_claim.scope.operand_granularity[slot_index] else {
            continue;
        };
        let operand_index = if orientation == Orientation::Direct {
            slot_index
        } else {
            1 - slot_index
        };
        if witness.scope.operand_granularity[operand_index] != Some(want) {
            return failed(
                witness,
                Some(query_binding),
                BearingState::Unresolved,
                DecisionReason::GranularityMismatch,
                trace,
            );
        }
    }

    if let Some(want) = query_claim.scope.revision {
        match witness.scope.revision {
            None => {
                return failed(
                    witness,
                    Some(query_binding),
                    BearingState::Unresolved,
                    DecisionReason::TimeUnknown,
                    trace,
                );
            }
            Some(found) if found != want => {
                return failed(
                    witness,
                    Some(query_binding),
                    BearingState::Unresolved,
                    DecisionReason::TimeMismatch,
                    trace,
                );
            }
            Some(_) => {}
        }
    }
    trace.scope_compatible = true;

    match witness.modality {
        Modality::Established => {}
        Modality::Hypothetical => {
            return failed(
                witness,
                Some(query_binding),
                BearingState::Unresolved,
                DecisionReason::Hypothetical,
                trace,
            );
        }
        Modality::Quoted => {
            return failed(
                witness,
                Some(query_binding),
                BearingState::Unresolved,
                DecisionReason::Quoted,
                trace,
            );
        }
    }
    if witness.provenance.is_empty() {
        return failed(
            witness,
            Some(query_binding),
            BearingState::Unresolved,
            DecisionReason::ProvenanceMissing,
            trace,
        );
    }
    if witness
        .provenance
        .iter()
        .any(|span| !query_claim.grounded_evidence.contains(span))
    {
        return failed(
            witness,
            Some(query_binding),
            BearingState::Unresolved,
            DecisionReason::ProvenanceInvalid,
            trace,
        );
    }

    if signature.requires_authority {
        let Some(authority) = witness.domain_authority else {
            return failed(
                witness,
                Some(query_binding),
                BearingState::Unresolved,
                DecisionReason::AuthorityMissing,
                trace,
            );
        };
        if authority == DomainAuthority::Unknown {
            return failed(
                witness,
                Some(query_binding),
                BearingState::Unresolved,
                DecisionReason::AuthorityUnknown,
                trace,
            );
        }
        if witness.predicate == RelationType::SameEntity {
            return failed(
                witness,
                Some(query_binding),
                BearingState::Unresolved,
                DecisionReason::AuthorityRejects,
                trace,
            );
        }
        let Some(authority_operands) = witness.authority_operands else {
            return failed(
                witness,
                Some(query_binding),
                BearingState::Unresolved,
                DecisionReason::AuthorityRejects,
                trace,
            );
        };
        let Some(granularity) = witness.scope.operand_granularity[0] else {
            return failed(
                witness,
                Some(query_binding),
                BearingState::Unresolved,
                DecisionReason::AuthorityRejects,
                trace,
            );
        };
        match validate_authority(
            authority,
            "canonical_key_equivalence",
            witness.polarity,
            granularity,
            authority_operands,
        ) {
            AuthorityCheck::Agrees => {}
            AuthorityCheck::Contradicts => {
                return failed(
                    witness,
                    Some(query_binding),
                    BearingState::Unresolved,
                    DecisionReason::AuthorityContradicts,
                    trace,
                );
            }
            AuthorityCheck::Rejects => {
                return failed(
                    witness,
                    Some(query_binding),
                    BearingState::Unresolved,
                    DecisionReason::AuthorityRejects,
                    trace,
                );
            }
        }
    }
    trace.evidence_admissible = true;

    LocalWitnessAssessment {
        witness_id: witness.witness_id,
        source_binding: witness.binding,
        query_binding: Some(query_binding),
        polarity: witness.polarity,
        revision: witness.scope.revision,
        state: match witness.polarity {
            Polarity::Positive => BearingState::Support,
            Polarity::ExplicitDenial => BearingState::Oppose,
        },
        reason: DecisionReason::Applicable,
        trace,
    }
}

/// Result of local compatibility checks for one supplied observation.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct LocalWitnessAssessment {
    pub witness_id: u64,
    pub source_binding: SourceBinding,
    pub query_binding: Option<QueryBinding>,
    pub polarity: Polarity,
    pub revision: Option<RevisionId>,
    pub state: BearingState,
    pub reason: DecisionReason,
    pub trace: ResponsibilityTrace,
}

/// Explicit bundle-level reduction over local assessments. Binding verdicts are compatibility
/// results for the supplied menu; they are not truth, entailment, or authority decisions.
#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct BundleAssessment {
    pub witness_assessments: Vec<LocalWitnessAssessment>,
    pub binding_verdicts: Vec<BindingVerdict>,
}

/// One deterministic proposition-binding reduction with identities of every contributor.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct BindingVerdict {
    pub query_binding: QueryBinding,
    pub state: BearingState,
    pub reason: DecisionReason,
    pub witness_ids: Vec<u64>,
    pub positive_witness_ids: Vec<u64>,
    pub denial_witness_ids: Vec<u64>,
    pub revision_witness_ids: Vec<u64>,
    pub revisions: Vec<RevisionId>,
}

/// Applies frozen same-binding polarity accumulation and the scope × evidence revision rule.
/// This is deliberately separate from local `evaluate_witness` and preserves witness identities.
pub fn reduce_witness_bundle(
    query_claim: &QueryRelationContract<'_>,
    mut output: Vec<LocalWitnessAssessment>,
) -> BundleAssessment {
    let mut by_binding: BTreeMap<QueryBinding, Vec<usize>> = BTreeMap::new();
    for (index, verdict) in output.iter().enumerate() {
        if matches!(verdict.state, BearingState::Support | BearingState::Oppose) {
            if let Some(binding) = verdict.query_binding.as_ref() {
                by_binding.entry(*binding).or_default().push(index);
            }
        }
    }

    let mut binding_verdicts = Vec::with_capacity(by_binding.len());
    for (binding, indices) in by_binding {
        let has_positive = indices
            .iter()
            .any(|&index| output[index].polarity == Polarity::Positive);
        let has_denial = indices
            .iter()
            .any(|&index| output[index].polarity == Polarity::ExplicitDenial);
        let witness_ids: Vec<_> = indices
            .iter()
            .map(|&index| output[index].witness_id)
            .collect();
        let positive_witness_ids: Vec<_> = indices
            .iter()
            .filter(|&&index| output[index].polarity == Polarity::Positive)
            .map(|&index| output[index].witness_id)
            .collect();
        let denial_witness_ids: Vec<_> = indices
            .iter()
            .filter(|&&index| output[index].polarity == Polarity::ExplicitDenial)
            .map(|&index| output[index].witness_id)
            .collect();

        if has_positive && has_denial {
            for &index in &indices {
                output[index].state = BearingState::Conflict;
                output[index].reason = DecisionReason::ConflictSameBinding;
            }
        }

        let mut revision_witness_ids = Vec::new();
        let mut revision_values = Vec::new();
        let mut revision_ambiguous = false;
        if query_claim.scope.revision.is_none() {
            let revision_indices: Vec<_> = indices
                .iter()
                .copied()
                .filter(|&index| output[index].revision.is_some())
                .collect();
            let revision_positive = revision_indices
                .iter()
                .any(|&index| output[index].polarity == Polarity::Positive);
            let revision_denial = revision_indices
                .iter()
                .any(|&index| output[index].polarity == Polarity::ExplicitDenial);
            revision_values = revision_indices
                .iter()
                .filter_map(|&index| output[index].revision)
                .collect();
            revision_values.sort_unstable();
            revision_values.dedup();
            let different_revisions = revision_values.len() > 1;
            if revision_positive && revision_denial && different_revisions {
                revision_ambiguous = true;
                for &index in &revision_indices {
                    revision_witness_ids.push(output[index].witness_id);
                    // The frozen contract reports revision ambiguity as UNRESOLVED with a
                    // specific reason. Keep that representation at both API stages.
                    output[index].state = BearingState::Unresolved;
                    output[index].reason = DecisionReason::RevisionAmbiguous;
                    output[index].trace.revision_conflict_conjunction =
                        output[index].trace.scope_compatible
                            && output[index].trace.evidence_admissible;
                }
            }
        }

        let (state, reason) = if revision_ambiguous {
            (BearingState::Unresolved, DecisionReason::RevisionAmbiguous)
        } else if has_positive && has_denial {
            (BearingState::Conflict, DecisionReason::ConflictSameBinding)
        } else if has_positive {
            (BearingState::Support, DecisionReason::Applicable)
        } else {
            (BearingState::Oppose, DecisionReason::Applicable)
        };
        binding_verdicts.push(BindingVerdict {
            query_binding: binding,
            state,
            reason,
            witness_ids,
            positive_witness_ids,
            denial_witness_ids,
            revision_witness_ids,
            revisions: revision_values,
        });
    }
    BundleAssessment {
        witness_assessments: output,
        binding_verdicts,
    }
}

#[derive(Clone, Copy)]
struct PredicateSignature {
    order: OperandOrder,
    requires_authority: bool,
}

#[derive(Clone, Copy, Eq, PartialEq)]
enum OperandOrder {
    Ordered,
    Symmetric,
}

fn signature(predicate: PredicateId) -> Option<PredicateSignature> {
    let (order, requires_authority) = match predicate {
        RelationType::DependsOn
        | RelationType::Implements
        | RelationType::Supersedes
        | RelationType::DerivedFrom
        | RelationType::MemberOf
        | RelationType::MergedInto => (OperandOrder::Ordered, false),
        RelationType::SameEntity | RelationType::CanonicalKeyEquivalence => {
            (OperandOrder::Symmetric, true)
        }
        RelationType::Unknown(_)
        | RelationType::DocumentContainsChapter
        | RelationType::ChapterContainsParagraph
        | RelationType::ParagraphContainsSentence
        | RelationType::DocumentContainsDynamicChunk => return None,
    };
    Some(PredicateSignature {
        order,
        requires_authority,
    })
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Orientation {
    Direct,
    Swapped,
}

enum MatchFailure {
    OrderUnknown,
    RepeatedVariable,
    Reversed,
    BindingMismatch,
    SymmetricSwapped(QueryBinding),
}

fn match_binding(
    slots: [QuerySlot; 2],
    operands: [EntityId; 2],
    order_known: bool,
    order: OperandOrder,
) -> Result<QueryBinding, MatchFailure> {
    if let (QuerySlot::Variable(left), QuerySlot::Variable(right)) = (slots[0], slots[1]) {
        if left == right && operands[0] != operands[1] {
            return Err(MatchFailure::RepeatedVariable);
        }
    }
    if order == OperandOrder::Ordered && !order_known {
        return Err(MatchFailure::OrderUnknown);
    }
    if let Some(binding) = match_pair(slots, operands) {
        return Ok(binding);
    }
    if order == OperandOrder::Symmetric {
        if let Some(binding) = match_pair(slots, [operands[1], operands[0]]) {
            return Err(MatchFailure::SymmetricSwapped(binding));
        }
        return Err(MatchFailure::BindingMismatch);
    }
    if let Some(_binding) = match_pair(slots, [operands[1], operands[0]]) {
        Err(MatchFailure::Reversed)
    } else {
        Err(MatchFailure::BindingMismatch)
    }
}

fn match_pair(slots: [QuerySlot; 2], operands: [EntityId; 2]) -> Option<QueryBinding> {
    let mut variables = [(VariableId(0), EntityId(0)); 2];
    let mut variable_count = 0;
    for index in 0..2 {
        match slots[index] {
            QuerySlot::Constant(expected) if expected != operands[index] => return None,
            QuerySlot::Constant(_) => {}
            QuerySlot::Variable(variable) => {
                if let Some((_, prior)) = variables[..variable_count]
                    .iter()
                    .find(|(id, _)| *id == variable)
                {
                    if *prior != operands[index] {
                        return None;
                    }
                } else {
                    variables[variable_count] = (variable, operands[index]);
                    variable_count += 1;
                }
            }
        }
    }
    variables[..variable_count].sort_unstable_by_key(|(variable, _)| *variable);
    Some(QueryBinding::from_sorted(&variables[..variable_count]))
}

fn failed(
    witness: &TypedWitness<'_>,
    query_binding: Option<QueryBinding>,
    state: BearingState,
    reason: DecisionReason,
    trace: ResponsibilityTrace,
) -> LocalWitnessAssessment {
    LocalWitnessAssessment {
        witness_id: witness.witness_id,
        source_binding: witness.binding,
        query_binding,
        polarity: witness.polarity,
        revision: witness.scope.revision,
        state,
        reason,
        trace,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use genesis_types::{Blake3Digest, SourceByteSpan};

    fn source(doc_id: u64, revision: u64) -> SourceBinding {
        SourceBinding {
            doc_id,
            revision_id: revision,
            content_blake3: Blake3Digest([revision as u8; 32]),
            span: SourceByteSpan::new(0, 1).unwrap(),
        }
    }

    fn witness<'a>(
        id: u64,
        predicate: PredicateId,
        operands: [EntityId; 2],
        polarity: Polarity,
        revision: Option<RevisionId>,
        evidence: &'a [EvidenceSpanId],
    ) -> TypedWitness<'a> {
        TypedWitness {
            witness_id: id,
            binding: source(id, revision.map_or(1, |revision| revision.0)),
            additional_bindings: &[],
            predicate,
            ordered_operands: operands,
            operand_kinds: [None, None],
            order_known: true,
            scope: ScopeContext {
                context_key: Some("ctx"),
                operand_granularity: [Some("node"), Some("node")],
                revision,
            },
            polarity,
            modality: Modality::Established,
            authority_tier: AuthorityTier::Proposed,
            domain_authority: None,
            authority_operands: None,
            provenance: evidence,
        }
    }

    #[test]
    fn ordered_reverse_is_context_not_negation() {
        let evidence = [EvidenceSpanId(1)];
        let query = QueryRelationContract {
            predicate: RelationType::DependsOn,
            slots: [
                QuerySlot::Constant(EntityId(2)),
                QuerySlot::Constant(EntityId(1)),
            ],
            scope: ScopeContext {
                context_key: Some("ctx"),
                operand_granularity: [Some("node"), Some("node")],
                revision: None,
            },
            grounded_evidence: &evidence,
        };
        let candidate = witness(
            1,
            RelationType::DependsOn,
            [EntityId(1), EntityId(2)],
            Polarity::Positive,
            None,
            &evidence,
        );
        let result = evaluate_witness(&query, &candidate);
        assert_eq!(result.state, BearingState::BindingMismatch);
        assert_eq!(result.reason, DecisionReason::Reversed);
    }

    #[test]
    fn revision_ambiguity_requires_scope_evidence_and_opposite_polarity() {
        let evidence = [EvidenceSpanId(1)];
        let query = QueryRelationContract {
            predicate: RelationType::DependsOn,
            slots: [
                QuerySlot::Constant(EntityId(1)),
                QuerySlot::Constant(EntityId(2)),
            ],
            scope: ScopeContext {
                context_key: Some("ctx"),
                operand_granularity: [Some("node"), Some("node")],
                revision: None,
            },
            grounded_evidence: &evidence,
        };
        let first = witness(
            1,
            RelationType::DependsOn,
            [EntityId(1), EntityId(2)],
            Polarity::Positive,
            Some(RevisionId(1)),
            &evidence,
        );
        let second = witness(
            2,
            RelationType::DependsOn,
            [EntityId(1), EntityId(2)],
            Polarity::ExplicitDenial,
            Some(RevisionId(2)),
            &evidence,
        );
        let results = reduce_witness_bundle(
            &query,
            [first, second]
                .iter()
                .map(|candidate| evaluate_witness(&query, candidate))
                .collect(),
        );
        assert!(results.witness_assessments.iter().all(|result| {
            result.state == BearingState::Unresolved
                && result.reason == DecisionReason::RevisionAmbiguous
        }));
        assert!(results
            .witness_assessments
            .iter()
            .all(|result| result.trace.revision_conflict_conjunction));
        assert_eq!(results.binding_verdicts.len(), 1);
        assert_eq!(results.binding_verdicts[0].state, BearingState::Unresolved);
        assert_eq!(
            results.binding_verdicts[0].reason,
            DecisionReason::RevisionAmbiguous
        );
        assert_eq!(
            results.binding_verdicts[0].revisions,
            [RevisionId(1), RevisionId(2)]
        );
    }

    #[test]
    fn invalid_evidence_prevents_revision_conjunction() {
        let grounded = [EvidenceSpanId(1)];
        let foreign = [EvidenceSpanId(2)];
        let query = QueryRelationContract {
            predicate: RelationType::DependsOn,
            slots: [
                QuerySlot::Constant(EntityId(1)),
                QuerySlot::Constant(EntityId(2)),
            ],
            scope: ScopeContext {
                revision: None,
                ..ScopeContext::default()
            },
            grounded_evidence: &grounded,
        };
        let first = witness(
            1,
            RelationType::DependsOn,
            [EntityId(1), EntityId(2)],
            Polarity::Positive,
            Some(RevisionId(1)),
            &grounded,
        );
        let second = witness(
            2,
            RelationType::DependsOn,
            [EntityId(1), EntityId(2)],
            Polarity::ExplicitDenial,
            Some(RevisionId(2)),
            &foreign,
        );
        let results = [first, second]
            .iter()
            .map(|candidate| evaluate_witness(&query, candidate))
            .collect::<Vec<_>>();
        assert_eq!(results[0].state, BearingState::Support);
        assert_eq!(results[1].reason, DecisionReason::ProvenanceInvalid);
        assert!(!results[1].trace.revision_conflict_conjunction);
    }
}
