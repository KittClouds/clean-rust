use genesis_coordinates::CoordinateError;
use genesis_graph::TraversalError;
use genesis_phoenix_adapter::SourceMapError;
use genesis_types::{EvidenceSpanId, SourceBinding};
use genesis_verify::{
    evaluate_witness, reduce_witness_bundle, BundleAssessment, PredicateId, QueryRelationContract,
    QuerySlot, ScopeContext, TypedWitness,
};

use crate::{
    GraphTrace, InspectedRetrieval, MAX_BINDINGS_PER_OBSERVATION,
    MAX_PROVENANCE_REFS_PER_OBSERVATION, MAX_TYPED_OBSERVATIONS,
};
use living_tms::TmsError;

/// Query fields licensed by the frozen compatibility contract. Grounded evidence is always
/// derived from the retrieved, coordinate-checked inspection; callers cannot inject evidence IDs.
#[derive(Clone, Copy, Debug)]
pub struct CompositionShape<'a> {
    pub predicate: PredicateId,
    pub slots: [QuerySlot; 2],
    pub scope: ScopeContext<'a>,
}

/// An inspectable composition product. `assessment` says only whether each supplied typed
/// observation is compatible with the query contract and grounded source bindings.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct CompatibilityComposition {
    pub retrieval: InspectedRetrieval,
    pub graph: GraphTrace,
    pub assessment: BundleAssessment,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum CompositionError {
    SourceContextCountMismatch,
    HitBudgetExceeded(usize),
    AnchorBudgetExceeded(usize),
    AnchorBudgetTooLarge(usize),
    ObservationBudgetExceeded(usize),
    ProvenanceBudgetExceeded {
        witness_id: u64,
        limit: usize,
    },
    BindingBudgetExceeded {
        witness_id: u64,
        limit: usize,
    },
    TooManyAnchors,
    Coordinates(CoordinateError),
    SourceMap(SourceMapError),
    UnpinnedGraphProvider,
    Traversal(TraversalError),
    DuplicateWitnessId(u64),
    DuplicateEvidenceReference {
        witness_id: u64,
        evidence_id: EvidenceSpanId,
    },
    UnknownEvidenceReference {
        witness_id: u64,
        evidence_id: EvidenceSpanId,
    },
    WitnessBindingNotGrounded(u64),
    InvalidBindingVerdictIndex,
    UnresolvedBindingCannotBeRetracted,
    MissingWitness(u64),
    RetractionInputNotInBinding,
    TmsInvariantViolation,
    Tms(TmsError),
}

impl std::fmt::Display for CompositionError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(formatter, "{self:?}")
    }
}

impl std::error::Error for CompositionError {}

/// Apply the frozen ROB-02A local operator and bundle reducer to explicitly supplied
/// observations. This function does not extract assertions and does not turn a compatible source
/// span into proof of entailment or authority.
pub fn compose_supplied_observations<'a>(
    retrieval: InspectedRetrieval,
    graph: GraphTrace,
    shape: CompositionShape<'a>,
    witnesses: &[TypedWitness<'a>],
) -> Result<CompatibilityComposition, CompositionError> {
    if witnesses.len() > MAX_TYPED_OBSERVATIONS {
        return Err(CompositionError::ObservationBudgetExceeded(
            MAX_TYPED_OBSERVATIONS,
        ));
    }
    let grounded: Vec<_> = retrieval.anchors.iter().map(|anchor| anchor.id).collect();
    let mut seen_witnesses = Vec::with_capacity(witnesses.len());
    let mut local = Vec::with_capacity(witnesses.len());

    for witness in witnesses {
        if witness.provenance.len() > MAX_PROVENANCE_REFS_PER_OBSERVATION {
            return Err(CompositionError::ProvenanceBudgetExceeded {
                witness_id: witness.witness_id,
                limit: MAX_PROVENANCE_REFS_PER_OBSERVATION,
            });
        }
        if witness.additional_bindings.len() >= MAX_BINDINGS_PER_OBSERVATION {
            return Err(CompositionError::BindingBudgetExceeded {
                witness_id: witness.witness_id,
                limit: MAX_BINDINGS_PER_OBSERVATION,
            });
        }
        if seen_witnesses.contains(&witness.witness_id) {
            return Err(CompositionError::DuplicateWitnessId(witness.witness_id));
        }
        seen_witnesses.push(witness.witness_id);

        for (index, evidence_id) in witness.provenance.iter().copied().enumerate() {
            if witness.provenance[..index].contains(&evidence_id) {
                return Err(CompositionError::DuplicateEvidenceReference {
                    witness_id: witness.witness_id,
                    evidence_id,
                });
            }
            let Some(anchor) = retrieval
                .anchors
                .iter()
                .find(|anchor| anchor.id == evidence_id)
            else {
                return Err(CompositionError::UnknownEvidenceReference {
                    witness_id: witness.witness_id,
                    evidence_id,
                });
            };
            if !witness_bindings(witness).any(|binding| binding == anchor.source) {
                return Err(CompositionError::WitnessBindingNotGrounded(
                    witness.witness_id,
                ));
            }
        }

        if !witness.provenance.is_empty()
            && witness_bindings(witness).any(|binding| {
                !witness.provenance.iter().any(|evidence_id| {
                    retrieval
                        .anchors
                        .iter()
                        .any(|anchor| anchor.id == *evidence_id && anchor.source == binding)
                })
            })
        {
            return Err(CompositionError::WitnessBindingNotGrounded(
                witness.witness_id,
            ));
        }

        let contract = QueryRelationContract {
            predicate: shape.predicate,
            slots: shape.slots,
            scope: shape.scope,
            grounded_evidence: &grounded,
        };
        local.push(evaluate_witness(&contract, witness));
    }

    let contract = QueryRelationContract {
        predicate: shape.predicate,
        slots: shape.slots,
        scope: shape.scope,
        grounded_evidence: &grounded,
    };
    let assessment = reduce_witness_bundle(&contract, local);
    Ok(CompatibilityComposition {
        retrieval,
        graph,
        assessment,
    })
}

fn witness_bindings<'a>(witness: &TypedWitness<'a>) -> impl Iterator<Item = SourceBinding> + 'a {
    std::iter::once(witness.binding).chain(witness.additional_bindings.iter().copied())
}
