use genesis_types::EvidenceSpanId;
use genesis_verify::{BearingState, DecisionReason, TypedWitness};
use living_tms::{
    ArtifactState, ArtifactVersion, ClaimState, ClaimVersion, DerivedArtifact, DirectInputVersion,
    Justification, JustificationId, JustificationPolarity, LivingTms, UpdateReceipt,
};

use crate::{CompatibilityComposition, CompositionError};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct RetractionPlan {
    pub claim: ClaimVersion,
    pub artifact: ArtifactVersion,
    pub evidence_to_retract: EvidenceSpanId,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct RetractionResult {
    pub claim: ClaimVersion,
    pub before: ClaimState,
    pub after: ClaimState,
    pub artifact: ArtifactVersion,
    pub artifact_before: ArtifactState,
    pub artifact_after: ArtifactState,
    pub update: UpdateReceipt,
}

/// Build a fresh in-memory TMS from one already assessed proposition binding, then retract one
/// evidence input. No payload is persisted. Alternative support and direct-input invalidation are
/// kept distinct; this simulation never promotes the compatibility claim into canonical truth.
pub fn simulate_retraction(
    composition: &CompatibilityComposition,
    witnesses: &[TypedWitness<'_>],
    binding_verdict_index: usize,
    plan: RetractionPlan,
) -> Result<RetractionResult, CompositionError> {
    let verdict = composition
        .assessment
        .binding_verdicts
        .get(binding_verdict_index)
        .ok_or(CompositionError::InvalidBindingVerdictIndex)?;
    if !matches!(
        (verdict.state, verdict.reason),
        (
            BearingState::Support | BearingState::Oppose | BearingState::Conflict,
            _
        )
    ) || verdict.reason == DecisionReason::RevisionAmbiguous
    {
        return Err(CompositionError::UnresolvedBindingCannotBeRetracted);
    }

    let mut tms = LivingTms::new();
    let mut used_target_input = false;
    for witness_id in &verdict.witness_ids {
        let witness = witnesses
            .iter()
            .find(|witness| witness.witness_id == *witness_id)
            .ok_or(CompositionError::MissingWitness(*witness_id))?;
        let local = composition
            .assessment
            .witness_assessments
            .iter()
            .find(|assessment| assessment.witness_id == *witness_id)
            .ok_or(CompositionError::MissingWitness(*witness_id))?;
        if !matches!(
            (local.state, local.reason),
            (
                BearingState::Support | BearingState::Oppose | BearingState::Conflict,
                _
            )
        ) || local.reason == DecisionReason::RevisionAmbiguous
        {
            continue;
        }
        if witness.provenance.is_empty() {
            continue;
        }

        let inputs: Vec<_> = witness
            .provenance
            .iter()
            .copied()
            .map(to_input_version)
            .collect();
        used_target_input |= inputs.contains(&to_input_version(plan.evidence_to_retract));
        let polarity = match witness.polarity {
            genesis_verify::Polarity::Positive => JustificationPolarity::Supports,
            genesis_verify::Polarity::ExplicitDenial => JustificationPolarity::Defeats,
        };
        tms.add_justification(Justification::new(
            JustificationId(witness.witness_id),
            plan.claim,
            polarity,
            inputs,
            [],
        ))
        .map_err(CompositionError::Tms)?;
    }
    if !used_target_input {
        return Err(CompositionError::RetractionInputNotInBinding);
    }

    tms.add_artifact(DerivedArtifact::new(
        plan.artifact,
        [to_input_version(plan.evidence_to_retract)],
        [plan.claim],
    ))
    .map_err(CompositionError::Tms)?;
    let before = tms.full_recompute().map_err(CompositionError::Tms)?;
    let (after, update) = tms
        .set_input_active(to_input_version(plan.evidence_to_retract), false)
        .map_err(CompositionError::Tms)?;

    Ok(RetractionResult {
        claim: plan.claim,
        before: *before
            .claim_states
            .get(&plan.claim)
            .ok_or(CompositionError::TmsInvariantViolation)?,
        after: *after
            .claim_states
            .get(&plan.claim)
            .ok_or(CompositionError::TmsInvariantViolation)?,
        artifact: plan.artifact,
        artifact_before: *before
            .artifact_states
            .get(&plan.artifact)
            .ok_or(CompositionError::TmsInvariantViolation)?,
        artifact_after: *after
            .artifact_states
            .get(&plan.artifact)
            .ok_or(CompositionError::TmsInvariantViolation)?,
        update,
    })
}

fn to_input_version(evidence: EvidenceSpanId) -> DirectInputVersion {
    DirectInputVersion {
        input_id: evidence.0,
        version: 1,
    }
}
