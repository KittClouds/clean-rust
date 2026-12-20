#![forbid(unsafe_code)]

//! Minimal DAG-only evidence dependency maintenance.
//!
//! A claim's state is a deterministic consequence of active, versioned justifications. It is not
//! a claim of objective truth or authority. Justification polarity preserves explicit support and
//! defeat so compatible evidence can surface as `Contested` instead of being discarded.

use std::collections::{BTreeMap, BTreeSet, VecDeque};

#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
pub struct ClaimVersion {
    pub claim_id: u64,
    pub version: u64,
}

#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
pub struct DirectInputVersion {
    pub input_id: u64,
    pub version: u64,
}

#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
pub struct ArtifactVersion {
    pub artifact_id: u64,
    pub version: u64,
}

#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
pub struct JustificationId(pub u64);

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum JustificationPolarity {
    Supports,
    Defeats,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum ClaimState {
    Supported,
    Defeated,
    Contested,
    Unsupported,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum ArtifactState {
    Current,
    NeedsRefresh,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Justification {
    pub id: JustificationId,
    pub conclusion: ClaimVersion,
    pub polarity: JustificationPolarity,
    /// Versioned external evidence or other direct inputs to this justification.
    pub direct_input_versions: Box<[DirectInputVersion]>,
    /// Versioned claims cited as the conjunctive premises of this justification.
    pub cited_claim_versions: Box<[ClaimVersion]>,
}

impl Justification {
    pub fn new(
        id: JustificationId,
        conclusion: ClaimVersion,
        polarity: JustificationPolarity,
        direct_input_versions: impl IntoIterator<Item = DirectInputVersion>,
        cited_claim_versions: impl IntoIterator<Item = ClaimVersion>,
    ) -> Self {
        Self {
            id,
            conclusion,
            polarity,
            direct_input_versions: canonical(direct_input_versions),
            cited_claim_versions: canonical(cited_claim_versions),
        }
    }
}

/// A downstream generated artifact records both the raw inputs it directly consumed and the
/// claim versions it cited. These edges have different invalidation semantics.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct DerivedArtifact {
    pub version: ArtifactVersion,
    pub direct_input_versions: Box<[DirectInputVersion]>,
    pub cited_claim_versions: Box<[ClaimVersion]>,
}

impl DerivedArtifact {
    pub fn new(
        version: ArtifactVersion,
        direct_input_versions: impl IntoIterator<Item = DirectInputVersion>,
        cited_claim_versions: impl IntoIterator<Item = ClaimVersion>,
    ) -> Self {
        Self {
            version,
            direct_input_versions: canonical(direct_input_versions),
            cited_claim_versions: canonical(cited_claim_versions),
        }
    }
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum TmsError {
    ZeroIdentity,
    EmptyJustification(JustificationId),
    DuplicateJustification(JustificationId),
    DuplicateArtifact(ArtifactVersion),
    Cycle {
        premise: ClaimVersion,
        conclusion: ClaimVersion,
    },
}

#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Evaluation {
    pub claim_states: BTreeMap<ClaimVersion, ClaimState>,
    pub artifact_states: BTreeMap<ArtifactVersion, ArtifactState>,
}

#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct UpdateReceipt {
    /// Claims whose justification set was reevaluated after this input change.
    pub recomputed_claims: Box<[ClaimVersion]>,
    /// The full dependency closure that may have changed.
    pub dirty_claims: Box<[ClaimVersion]>,
    /// Artifacts whose direct inputs or cited claim outcomes need reassessment.
    pub dirty_artifacts: Box<[ArtifactVersion]>,
}

#[derive(Clone, Debug, Default)]
pub struct LivingTms {
    justifications: BTreeMap<JustificationId, Justification>,
    artifacts: BTreeMap<ArtifactVersion, DerivedArtifact>,
    inactive_inputs: BTreeSet<DirectInputVersion>,
    last_evaluation: Option<Evaluation>,
}

impl LivingTms {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn add_justification(&mut self, justification: Justification) -> Result<(), TmsError> {
        validate_justification(&justification)?;
        if self.justifications.contains_key(&justification.id) {
            return Err(TmsError::DuplicateJustification(justification.id));
        }
        if justification.direct_input_versions.is_empty()
            && justification.cited_claim_versions.is_empty()
        {
            return Err(TmsError::EmptyJustification(justification.id));
        }
        if let Some(premise) = justification
            .cited_claim_versions
            .iter()
            .copied()
            .find(|premise| self.reaches(justification.conclusion, *premise))
        {
            return Err(TmsError::Cycle {
                premise,
                conclusion: justification.conclusion,
            });
        }
        self.justifications.insert(justification.id, justification);
        self.last_evaluation = None;
        Ok(())
    }

    pub fn add_artifact(&mut self, artifact: DerivedArtifact) -> Result<(), TmsError> {
        if artifact.version.artifact_id == 0 || artifact.version.version == 0 {
            return Err(TmsError::ZeroIdentity);
        }
        if self.artifacts.contains_key(&artifact.version) {
            return Err(TmsError::DuplicateArtifact(artifact.version));
        }
        self.artifacts.insert(artifact.version, artifact);
        self.last_evaluation = None;
        Ok(())
    }

    pub fn set_input_active(
        &mut self,
        input: DirectInputVersion,
        active: bool,
    ) -> Result<(Evaluation, UpdateReceipt), TmsError> {
        if input.input_id == 0 || input.version == 0 {
            return Err(TmsError::ZeroIdentity);
        }
        let changed = if active {
            self.inactive_inputs.remove(&input)
        } else {
            self.inactive_inputs.insert(input)
        };
        if !changed {
            let evaluation = self.full_recompute()?;
            return Ok((evaluation, UpdateReceipt::default()));
        }

        let previous = match self.last_evaluation.take() {
            Some(evaluation) => evaluation,
            None => self.full_recompute()?,
        };
        let dirty = self.dependent_claim_closure(input);
        let order = self.topological_order()?;
        let mut next = previous;
        let mut recomputed = Vec::with_capacity(dirty.len());
        let mut changed_claims = BTreeSet::new();
        for claim in order.iter().copied().filter(|claim| dirty.contains(claim)) {
            let state = self.evaluate_claim(claim, &next.claim_states);
            if next.claim_states.get(&claim).copied() != Some(state) {
                changed_claims.insert(claim);
            }
            next.claim_states.insert(claim, state);
            recomputed.push(claim);
        }

        let dirty_artifacts: Vec<_> = self
            .artifacts
            .iter()
            .filter_map(|(version, artifact)| {
                let directly_uses_input = artifact.direct_input_versions.contains(&input);
                let cites_affected_claim = artifact
                    .cited_claim_versions
                    .iter()
                    .any(|claim| changed_claims.contains(claim));
                (directly_uses_input || cites_affected_claim).then_some(*version)
            })
            .collect();
        for (version, artifact) in &self.artifacts {
            let supported_citations = artifact
                .cited_claim_versions
                .iter()
                .all(|claim| next.claim_states.get(claim) == Some(&ClaimState::Supported));
            let active_inputs = artifact
                .direct_input_versions
                .iter()
                .all(|input| !self.inactive_inputs.contains(input));
            let state = if !supported_citations || !active_inputs {
                ArtifactState::NeedsRefresh
            } else {
                ArtifactState::Current
            };
            next.artifact_states.insert(*version, state);
        }

        let receipt = UpdateReceipt {
            recomputed_claims: recomputed.into_boxed_slice(),
            dirty_claims: dirty.into_iter().collect::<Vec<_>>().into_boxed_slice(),
            dirty_artifacts: dirty_artifacts.into_boxed_slice(),
        };
        self.last_evaluation = Some(next.clone());
        Ok((next, receipt))
    }

    /// Independent full recomputation reference. It is intentionally simple and deterministic.
    pub fn full_recompute(&mut self) -> Result<Evaluation, TmsError> {
        let order = self.topological_order()?;
        let mut evaluation = Evaluation::default();
        for claim in order {
            let state = self.evaluate_claim(claim, &evaluation.claim_states);
            evaluation.claim_states.insert(claim, state);
        }
        for (version, artifact) in &self.artifacts {
            let active_inputs = artifact
                .direct_input_versions
                .iter()
                .all(|input| !self.inactive_inputs.contains(input));
            let supported_citations = artifact
                .cited_claim_versions
                .iter()
                .all(|claim| evaluation.claim_states.get(claim) == Some(&ClaimState::Supported));
            evaluation.artifact_states.insert(
                *version,
                if active_inputs && supported_citations {
                    ArtifactState::Current
                } else {
                    ArtifactState::NeedsRefresh
                },
            );
        }
        self.last_evaluation = Some(evaluation.clone());
        Ok(evaluation)
    }

    pub fn justifications(&self) -> impl Iterator<Item = &Justification> {
        self.justifications.values()
    }

    pub fn artifacts(&self) -> impl Iterator<Item = &DerivedArtifact> {
        self.artifacts.values()
    }

    fn evaluate_claim(
        &self,
        claim: ClaimVersion,
        states: &BTreeMap<ClaimVersion, ClaimState>,
    ) -> ClaimState {
        let mut has_support = false;
        let mut has_defeat = false;
        for justification in self
            .justifications
            .values()
            .filter(|justification| justification.conclusion == claim)
        {
            let inputs_active = justification
                .direct_input_versions
                .iter()
                .all(|input| !self.inactive_inputs.contains(input));
            let citations_supported = justification
                .cited_claim_versions
                .iter()
                .all(|premise| states.get(premise) == Some(&ClaimState::Supported));
            if inputs_active && citations_supported {
                match justification.polarity {
                    JustificationPolarity::Supports => has_support = true,
                    JustificationPolarity::Defeats => has_defeat = true,
                }
            }
        }
        match (has_support, has_defeat) {
            (true, true) => ClaimState::Contested,
            (true, false) => ClaimState::Supported,
            (false, true) => ClaimState::Defeated,
            (false, false) => ClaimState::Unsupported,
        }
    }

    /// Existing edges point from cited premise to conclusion. Adding premise→conclusion cycles
    /// exactly when the conclusion can already reach that premise.
    fn reaches(&self, start: ClaimVersion, target: ClaimVersion) -> bool {
        let mut queue = VecDeque::from([start]);
        let mut seen = BTreeSet::from([start]);
        while let Some(current) = queue.pop_front() {
            if current == target {
                return true;
            }
            for dependent in self.dependents_of(current) {
                if seen.insert(dependent) {
                    queue.push_back(dependent);
                }
            }
        }
        false
    }

    fn dependents_of(&self, premise: ClaimVersion) -> impl Iterator<Item = ClaimVersion> + '_ {
        self.justifications
            .values()
            .filter(move |justification| justification.cited_claim_versions.contains(&premise))
            .map(|justification| justification.conclusion)
    }

    fn dependent_claim_closure(&self, input: DirectInputVersion) -> BTreeSet<ClaimVersion> {
        let mut dirty = BTreeSet::new();
        let mut queue = VecDeque::new();
        for justification in self.justifications.values() {
            if justification.direct_input_versions.contains(&input)
                && dirty.insert(justification.conclusion)
            {
                queue.push_back(justification.conclusion);
            }
        }
        while let Some(premise) = queue.pop_front() {
            for dependent in self.dependents_of(premise) {
                if dirty.insert(dependent) {
                    queue.push_back(dependent);
                }
            }
        }
        dirty
    }

    fn topological_order(&self) -> Result<Vec<ClaimVersion>, TmsError> {
        let mut nodes = BTreeSet::new();
        let mut indegree = BTreeMap::<ClaimVersion, usize>::new();
        let mut outgoing = BTreeMap::<ClaimVersion, BTreeSet<ClaimVersion>>::new();
        for justification in self.justifications.values() {
            nodes.insert(justification.conclusion);
            indegree.entry(justification.conclusion).or_default();
            for premise in justification.cited_claim_versions.iter().copied() {
                nodes.insert(premise);
                indegree.entry(premise).or_default();
                if outgoing
                    .entry(premise)
                    .or_default()
                    .insert(justification.conclusion)
                {
                    *indegree.entry(justification.conclusion).or_default() += 1;
                }
            }
        }
        let mut ready: BTreeSet<_> = indegree
            .iter()
            .filter_map(|(node, degree)| (*degree == 0).then_some(*node))
            .collect();
        let mut order = Vec::with_capacity(nodes.len());
        while let Some(node) = ready.pop_first() {
            order.push(node);
            if let Some(children) = outgoing.get(&node) {
                for child in children {
                    let degree = indegree.get_mut(child).expect("known dependency node");
                    *degree -= 1;
                    if *degree == 0 {
                        ready.insert(*child);
                    }
                }
            }
        }
        if order.len() != nodes.len() {
            let conclusion = *nodes.iter().next().expect("cyclic graph has a node");
            return Err(TmsError::Cycle {
                premise: conclusion,
                conclusion,
            });
        }
        Ok(order)
    }
}

fn validate_justification(justification: &Justification) -> Result<(), TmsError> {
    if justification.id.0 == 0
        || justification.conclusion.claim_id == 0
        || justification.conclusion.version == 0
        || justification
            .direct_input_versions
            .iter()
            .any(|input| input.input_id == 0 || input.version == 0)
        || justification
            .cited_claim_versions
            .iter()
            .any(|claim| claim.claim_id == 0 || claim.version == 0)
    {
        return Err(TmsError::ZeroIdentity);
    }
    Ok(())
}

fn canonical<T: Ord>(items: impl IntoIterator<Item = T>) -> Box<[T]> {
    let mut items: Vec<_> = items.into_iter().collect();
    items.sort_unstable();
    items.dedup();
    items.into_boxed_slice()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn claim(id: u64) -> ClaimVersion {
        ClaimVersion {
            claim_id: id,
            version: 1,
        }
    }

    fn input(id: u64) -> DirectInputVersion {
        DirectInputVersion {
            input_id: id,
            version: 1,
        }
    }

    fn support(id: u64, conclusion: ClaimVersion, input: u64) -> Justification {
        Justification::new(
            JustificationId(id),
            conclusion,
            JustificationPolarity::Supports,
            [self::input(input)],
            [],
        )
    }

    fn scenario() -> (LivingTms, ClaimVersion, ClaimVersion, ArtifactVersion) {
        let a = claim(1);
        let b = claim(2);
        let c = claim(3);
        let x = claim(4);
        let artifact = ArtifactVersion {
            artifact_id: 90,
            version: 1,
        };
        let mut tms = LivingTms::new();
        tms.add_justification(support(1, a, 11)).unwrap();
        tms.add_justification(support(2, b, 12)).unwrap();
        tms.add_justification(support(3, c, 13)).unwrap();
        tms.add_justification(Justification::new(
            JustificationId(4),
            x,
            JustificationPolarity::Supports,
            [],
            [a, b],
        ))
        .unwrap();
        tms.add_justification(Justification::new(
            JustificationId(5),
            x,
            JustificationPolarity::Supports,
            [],
            [c],
        ))
        .unwrap();
        tms.add_artifact(DerivedArtifact::new(artifact, [input(12)], [x]))
            .unwrap();
        tms.add_artifact(DerivedArtifact::new(
            ArtifactVersion {
                artifact_id: 91,
                version: 1,
            },
            [],
            [x],
        ))
        .unwrap();
        (tms, b, x, artifact)
    }

    #[test]
    fn alternative_justification_survives_retraction_and_direct_input_artifact_is_dirty() {
        let (mut tms, b, x, artifact) = scenario();
        let initial = tms.full_recompute().unwrap();
        assert_eq!(initial.claim_states[&x], ClaimState::Supported);
        assert_eq!(initial.artifact_states[&artifact], ArtifactState::Current);

        let (updated, receipt) = tms.set_input_active(input(12), false).unwrap();
        assert_eq!(updated.claim_states[&b], ClaimState::Unsupported);
        assert_eq!(updated.claim_states[&x], ClaimState::Supported);
        assert_eq!(
            updated.artifact_states[&artifact],
            ArtifactState::NeedsRefresh
        );
        let x_only_artifact = ArtifactVersion {
            artifact_id: 91,
            version: 1,
        };
        assert_eq!(
            updated.artifact_states[&x_only_artifact],
            ArtifactState::Current
        );
        assert!(receipt.dirty_claims.contains(&b));
        assert!(receipt.dirty_claims.contains(&x));
        assert!(receipt.dirty_artifacts.contains(&artifact));
        assert!(!receipt.dirty_artifacts.contains(&x_only_artifact));
    }

    #[test]
    fn opposite_live_justifications_surface_as_contested() {
        let claim = claim(1);
        let mut tms = LivingTms::new();
        tms.add_justification(support(1, claim, 11)).unwrap();
        tms.add_justification(Justification::new(
            JustificationId(2),
            claim,
            JustificationPolarity::Defeats,
            [input(12)],
            [],
        ))
        .unwrap();
        assert_eq!(
            tms.full_recompute().unwrap().claim_states[&claim],
            ClaimState::Contested
        );
        assert_eq!(
            tms.set_input_active(input(12), false)
                .unwrap()
                .0
                .claim_states[&claim],
            ClaimState::Supported
        );
    }

    #[test]
    fn cycle_is_rejected_when_a_new_cited_claim_closes_the_dag() {
        let a = claim(1);
        let b = claim(2);
        let mut tms = LivingTms::new();
        tms.add_justification(Justification::new(
            JustificationId(1),
            b,
            JustificationPolarity::Supports,
            [],
            [a],
        ))
        .unwrap();
        let error = tms
            .add_justification(Justification::new(
                JustificationId(2),
                a,
                JustificationPolarity::Supports,
                [],
                [b],
            ))
            .unwrap_err();
        assert!(matches!(error, TmsError::Cycle { .. }));
    }

    #[test]
    fn incremental_retractions_match_full_recomputation_for_all_input_masks() {
        for mask in 0u8..8 {
            let (mut incremental, _, _, _) = scenario();
            for bit in 0..3 {
                if mask & (1 << bit) == 0 {
                    incremental
                        .set_input_active(input(11 + bit as u64), false)
                        .unwrap();
                }
            }
            let incremental_result = match incremental.last_evaluation.clone() {
                Some(evaluation) => evaluation,
                None => incremental.full_recompute().unwrap(),
            };
            let mut reference = scenario().0;
            for bit in 0..3 {
                if mask & (1 << bit) == 0 {
                    reference.inactive_inputs.insert(input(11 + bit as u64));
                }
            }
            let full_result = reference.full_recompute().unwrap();
            assert_eq!(incremental_result, full_result, "input mask {mask:03b}");
        }
    }

    #[test]
    fn dependencies_are_canonical_and_empty_justifications_are_rejected() {
        let x = claim(1);
        let just = Justification::new(
            JustificationId(1),
            x,
            JustificationPolarity::Supports,
            [input(9), input(9)],
            [claim(2), claim(2)],
        );
        assert_eq!(just.direct_input_versions.len(), 1);
        assert_eq!(just.cited_claim_versions.len(), 1);
        let mut tms = LivingTms::new();
        assert_eq!(
            tms.add_justification(Justification::new(
                JustificationId(2),
                x,
                JustificationPolarity::Supports,
                [],
                [],
            )),
            Err(TmsError::EmptyJustification(JustificationId(2)))
        );
    }
}
