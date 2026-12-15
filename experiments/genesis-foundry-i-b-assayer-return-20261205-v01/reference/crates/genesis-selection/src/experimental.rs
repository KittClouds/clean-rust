use std::collections::BTreeSet;

use genesis_core::ScoredCandidate;
use genesis_types::SourceBinding;

use genesis_verify::{
    BearingState, BindingVerdict, BundleAssessment, DecisionReason, LocalWitnessAssessment,
    Polarity, QueryBinding,
};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum SelectionDisposition {
    ReservedForCoverage,
    SelectedByRank,
    RejectedWithoutBearing,
    NotSelected,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct SelectionReceipt {
    pub candidate_index: usize,
    pub disposition: SelectionDisposition,
    pub new_binding_polarities: usize,
}

#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct ExperimentalSelectionCoverage {
    pub required_binding_polarities: usize,
    pub selected_binding_polarities: usize,
    pub missing_binding_polarities: usize,
    pub protected_polarity_pairs: usize,
    pub complete_protected_polarity_pairs: usize,
    pub reserve_slots_used: usize,
    pub reserve_slots_requested: usize,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct ExperimentalSelectionBundle {
    pub selected: Vec<ScoredCandidate>,
    /// Original positions in the caller's ranking, retained for traceable stable ordering.
    pub selected_candidate_indices: Vec<usize>,
    pub receipts: Vec<SelectionReceipt>,
    pub coverage: ExperimentalSelectionCoverage,
}

#[derive(Clone, Debug, Eq, Ord, PartialEq, PartialOrd)]
struct CoverageKey {
    binding: QueryBinding,
    polarity: Polarity,
}

/// Experimental reservation by marginal query-binding and polarity coverage. It does not
/// establish truth or evidence quality and has not been qualified against native retrieval.
pub fn select_binding_aware_bundle(
    ranked_candidates: &[ScoredCandidate],
    bundle: &BundleAssessment,
    k_total: usize,
    k_reserve: usize,
) -> ExperimentalSelectionBundle {
    let capacity = k_total.min(ranked_candidates.len());
    let reserve_limit = k_reserve.min(capacity);
    let mut candidate_coverage = Vec::with_capacity(ranked_candidates.len());
    let mut all_required = BTreeSet::new();
    let mut protected = BTreeSet::new();

    for candidate in ranked_candidates {
        let mut coverage = BTreeSet::new();
        for assessment in &bundle.witness_assessments {
            if is_reservable(assessment)
                && same_document_revision(candidate.source, assessment.source_binding)
            {
                if let Some(binding) = &assessment.query_binding {
                    let key = CoverageKey {
                        binding: *binding,
                        polarity: assessment.polarity,
                    };
                    all_required.insert(key.clone());
                    coverage.insert(key);
                }
            }
        }
        candidate_coverage.push(coverage);
    }

    for verdict in bundle
        .binding_verdicts
        .iter()
        .filter(|verdict| is_protected_bundle_verdict(verdict))
    {
        let binding = &verdict.query_binding;
        {
            protected.insert(CoverageKey {
                binding: *binding,
                polarity: Polarity::Positive,
            });
            protected.insert(CoverageKey {
                binding: *binding,
                polarity: Polarity::ExplicitDenial,
            });
        }
    }
    protected.retain(|key| all_required.contains(key));

    let mut selected = vec![false; ranked_candidates.len()];
    let mut disposition = vec![SelectionDisposition::NotSelected; ranked_candidates.len()];
    let mut marginal_by_index = vec![0; ranked_candidates.len()];
    for (index, coverage) in candidate_coverage.iter().enumerate() {
        if coverage.is_empty() {
            disposition[index] = SelectionDisposition::RejectedWithoutBearing;
        }
    }
    let mut covered = BTreeSet::new();
    let mut selected_indices = Vec::with_capacity(capacity);
    let mut reserve_used = 0;

    while reserve_used < reserve_limit {
        let best = (0..ranked_candidates.len())
            .filter(|&index| !selected[index] && !candidate_coverage[index].is_empty())
            .map(|index| {
                let marginal = candidate_coverage[index]
                    .iter()
                    .filter(|key| !covered.contains(*key))
                    .count();
                let protected_marginal = candidate_coverage[index]
                    .iter()
                    .filter(|key| protected.contains(*key) && !covered.contains(*key))
                    .count();
                (index, marginal, protected_marginal)
            })
            .filter(|(_, marginal, _)| *marginal > 0)
            .max_by(|left, right| {
                left.2
                    .cmp(&right.2)
                    .then_with(|| left.1.cmp(&right.1))
                    // Earlier input rank wins ties.
                    .then_with(|| right.0.cmp(&left.0))
            });
        let Some((index, marginal, _)) = best else {
            break;
        };
        selected[index] = true;
        disposition[index] = SelectionDisposition::ReservedForCoverage;
        marginal_by_index[index] = marginal;
        selected_indices.push(index);
        covered.extend(candidate_coverage[index].iter().cloned());
        reserve_used += 1;
        debug_assert!(marginal > 0);
    }

    while selected_indices.len() < capacity {
        // First use any remaining slot to retain the other polarity of a conflict or revision
        // ambiguity. Once those are covered (or unavailable), preserve the original rank order.
        let protected_candidate = (0..ranked_candidates.len())
            .filter(|&index| !selected[index] && !candidate_coverage[index].is_empty())
            .map(|index| {
                let gain = candidate_coverage[index]
                    .iter()
                    .filter(|key| protected.contains(*key) && !covered.contains(*key))
                    .count();
                (index, gain)
            })
            .filter(|(_, gain)| *gain > 0)
            .max_by(|left, right| left.1.cmp(&right.1).then_with(|| right.0.cmp(&left.0)));
        let index = protected_candidate.map(|(index, _)| index).or_else(|| {
            (0..ranked_candidates.len())
                .find(|&index| !selected[index] && !candidate_coverage[index].is_empty())
        });
        let Some(index) = index else { break };
        marginal_by_index[index] = candidate_coverage[index]
            .iter()
            .filter(|key| !covered.contains(*key))
            .count();
        selected[index] = true;
        disposition[index] = SelectionDisposition::SelectedByRank;
        selected_indices.push(index);
        covered.extend(candidate_coverage[index].iter().cloned());
    }

    let complete_protected_polarity_pairs = protected
        .iter()
        .map(|key| key.binding)
        .collect::<BTreeSet<_>>()
        .into_iter()
        .filter(|binding| {
            covered.contains(&CoverageKey {
                binding: *binding,
                polarity: Polarity::Positive,
            }) && covered.contains(&CoverageKey {
                binding: *binding,
                polarity: Polarity::ExplicitDenial,
            })
        })
        .count();
    let protected_polarity_pairs = protected
        .iter()
        .map(|key| key.binding)
        .collect::<BTreeSet<_>>()
        .len();

    let selected = selected_indices
        .iter()
        .map(|&index| ranked_candidates[index])
        .collect();
    let receipts = candidate_coverage
        .iter()
        .enumerate()
        .map(|(candidate_index, _coverage)| SelectionReceipt {
            candidate_index,
            disposition: disposition[candidate_index],
            new_binding_polarities: marginal_by_index[candidate_index],
        })
        .collect();

    ExperimentalSelectionBundle {
        selected,
        selected_candidate_indices: selected_indices,
        receipts,
        coverage: ExperimentalSelectionCoverage {
            required_binding_polarities: all_required.len(),
            selected_binding_polarities: covered.len(),
            missing_binding_polarities: all_required.len().saturating_sub(covered.len()),
            protected_polarity_pairs,
            complete_protected_polarity_pairs,
            reserve_slots_used: reserve_used,
            reserve_slots_requested: reserve_limit,
        },
    }
}

fn is_reservable(assessment: &LocalWitnessAssessment) -> bool {
    matches!(
        assessment.state,
        BearingState::Support | BearingState::Oppose | BearingState::Conflict
    ) || assessment.reason == DecisionReason::RevisionAmbiguous
}

fn is_protected_bundle_verdict(verdict: &BindingVerdict) -> bool {
    verdict.reason == DecisionReason::ConflictSameBinding
        || verdict.reason == DecisionReason::RevisionAmbiguous
}

fn same_document_revision(left: SourceBinding, right: SourceBinding) -> bool {
    left.doc_id == right.doc_id
        && left.revision_id == right.revision_id
        && left.content_blake3 == right.content_blake3
}

#[cfg(test)]
mod tests {
    use super::*;
    use genesis_types::{Blake3Digest, SourceByteSpan};

    fn candidate(doc_id: u64, score: f64) -> ScoredCandidate {
        ScoredCandidate {
            source: SourceBinding {
                doc_id,
                revision_id: 1,
                content_blake3: Blake3Digest([doc_id as u8; 32]),
                span: SourceByteSpan::new(0, 10).unwrap(),
            },
            score_bits: score.to_bits(),
        }
    }

    fn assessment(
        doc_id: u64,
        binding: QueryBinding,
        polarity: Polarity,
        state: BearingState,
        reason: DecisionReason,
    ) -> LocalWitnessAssessment {
        LocalWitnessAssessment {
            witness_id: doc_id,
            source_binding: candidate(doc_id, 0.0).source,
            query_binding: Some(binding),
            polarity,
            revision: None,
            state,
            reason,
            trace: Default::default(),
        }
    }

    #[test]
    fn reservation_adds_binding_coverage_and_keeps_both_conflict_polarities() {
        let binding = QueryBinding::default();
        let candidates = [candidate(1, 0.99), candidate(2, 0.98), candidate(3, 0.80)];
        let local = vec![
            assessment(
                1,
                binding,
                Polarity::Positive,
                BearingState::Conflict,
                DecisionReason::ConflictSameBinding,
            ),
            assessment(
                2,
                binding,
                Polarity::ExplicitDenial,
                BearingState::Conflict,
                DecisionReason::ConflictSameBinding,
            ),
            assessment(
                3,
                QueryBinding::default(),
                Polarity::Positive,
                BearingState::Support,
                DecisionReason::Applicable,
            ),
        ];
        let bundle = BundleAssessment {
            witness_assessments: local,
            binding_verdicts: vec![BindingVerdict {
                query_binding: binding,
                state: BearingState::Conflict,
                reason: DecisionReason::ConflictSameBinding,
                witness_ids: vec![1, 2],
                positive_witness_ids: vec![1],
                denial_witness_ids: vec![2],
                revision_witness_ids: Vec::new(),
                revisions: Vec::new(),
            }],
        };
        let result = select_binding_aware_bundle(&candidates, &bundle, 2, 1);
        assert_eq!(result.selected_candidate_indices, [0, 1]);
        assert_eq!(result.coverage.protected_polarity_pairs, 1);
        assert_eq!(result.coverage.complete_protected_polarity_pairs, 1);
        assert_eq!(result.coverage.selected_binding_polarities, 2);
    }

    #[test]
    fn invalid_and_unresolved_witnesses_cannot_be_selected() {
        let candidates = [candidate(7, 0.9)];
        let invalid = assessment(
            7,
            QueryBinding::default(),
            Polarity::Positive,
            BearingState::Unresolved,
            DecisionReason::ProvenanceInvalid,
        );
        let bundle = BundleAssessment {
            witness_assessments: vec![invalid],
            binding_verdicts: Vec::new(),
        };
        let result = select_binding_aware_bundle(&candidates, &bundle, 1, 1);
        assert!(result.selected.is_empty());
        assert_eq!(
            result.receipts[0].disposition,
            SelectionDisposition::RejectedWithoutBearing
        );
    }
}
