use crate::{EntityId, OccurrenceId, PredicateId};
use serde::{Deserialize, Serialize};
use smallvec::SmallVec;

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SourceRef {
    pub source_id: Box<str>,
    pub revision: Box<str>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SpanBytes {
    pub start: u32,
    pub end: u32,
}

impl SpanBytes {
    pub fn validate(self, source_len: usize) -> Result<Self, &'static str> {
        if self.start >= self.end {
            return Err("span must be nonempty and half-open");
        }
        if self.end as usize > source_len {
            return Err("span extends past source bytes");
        }
        Ok(self)
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ModelRef {
    pub family: Box<str>,
    pub revision: Box<str>,
    pub schema_revision: Box<str>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct TypeScore {
    pub label: Box<str>,
    pub score: f32,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Occurrence {
    pub id: OccurrenceId,
    pub source: SourceRef,
    pub span: SpanBytes,
    pub surface: Box<str>,
    pub type_hypotheses: SmallVec<[TypeScore; 4]>,
    pub model: ModelRef,
}

impl Occurrence {
    pub fn validate_against(&self, source: &str) -> Result<(), &'static str> {
        let span = self.span.validate(source.len())?;
        if !source.is_char_boundary(span.start as usize)
            || !source.is_char_boundary(span.end as usize)
        {
            return Err("span endpoints must be UTF-8 character boundaries");
        }
        if &source[span.start as usize..span.end as usize] != self.surface.as_ref() {
            return Err("surface text does not match the source span");
        }
        if self
            .type_hypotheses
            .iter()
            .any(|hypothesis| !hypothesis.score.is_finite())
        {
            return Err("type scores must be finite");
        }
        Ok(())
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub enum IdentityStatus {
    Registered,
    Provisional,
    Ambiguous,
    Unresolved,
    Rejected,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct IdentityCandidate {
    pub occurrence: OccurrenceId,
    pub entity: Option<EntityId>,
    pub score: Option<f32>,
    pub status: IdentityStatus,
    pub evidence: SmallVec<[EvidenceRef; 2]>,
}

impl IdentityCandidate {
    pub fn validate(&self) -> Result<(), &'static str> {
        if self.score.is_some_and(|score| !score.is_finite()) {
            return Err("identity score must be finite");
        }
        if self.status == IdentityStatus::Unresolved && self.entity.is_some() {
            return Err("unresolved identity cannot name a canonical entity");
        }
        if self.status == IdentityStatus::Registered && self.entity.is_none() {
            return Err("registered identity requires a canonical entity");
        }
        Ok(())
    }
}

/// A graph identity considered for one observed occurrence.
///
/// Scores remain raw observer outputs. Evidence records why the candidate was
/// proposed; they do not establish that the candidate is the correct identity.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct IdentityHypothesis {
    pub entity: EntityId,
    pub score: Option<f32>,
    pub evidence: SmallVec<[EvidenceRef; 2]>,
    pub model: ModelRef,
}

impl IdentityHypothesis {
    fn validate(&self) -> Result<(), &'static str> {
        if self.score.is_some_and(|score| !score.is_finite()) {
            return Err("identity hypothesis score must be finite");
        }
        Ok(())
    }
}

/// Decision state for the current hypothesis set.
///
/// `Resolved` records an explicit downstream choice while retaining all
/// alternatives in the set. Creating or validating this value does not itself
/// perform identity resolution.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum IdentityDisposition {
    Unresolved,
    Ambiguous,
    Resolved(EntityId),
}

/// Candidate identities for one occurrence, bound to the exact request and
/// graph snapshot that produced them. A set from an older request or graph
/// revision must not be composed into a new reasoning state.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct IdentityHypothesisSet {
    pub occurrence: OccurrenceId,
    pub request_id: Box<str>,
    pub graph_snapshot_id: [u8; 32],
    pub disposition: IdentityDisposition,
    pub hypotheses: SmallVec<[IdentityHypothesis; 4]>,
}

impl IdentityHypothesisSet {
    pub fn validate(&self) -> Result<(), &'static str> {
        if self.request_id.trim().is_empty() {
            return Err("identity hypothesis set requires a request id");
        }
        for (index, hypothesis) in self.hypotheses.iter().enumerate() {
            hypothesis.validate()?;
            if self.hypotheses[..index]
                .iter()
                .any(|prior| prior.entity == hypothesis.entity)
            {
                return Err("identity hypothesis entities must be unique");
            }
        }
        match &self.disposition {
            IdentityDisposition::Unresolved if self.hypotheses.len() > 1 => {
                Err("multiple identity hypotheses must be marked ambiguous or resolved")
            }
            IdentityDisposition::Ambiguous if self.hypotheses.len() < 2 => {
                Err("ambiguous identity requires at least two hypotheses")
            }
            IdentityDisposition::Resolved(entity)
                if !self
                    .hypotheses
                    .iter()
                    .any(|hypothesis| &hypothesis.entity == entity) =>
            {
                Err("resolved identity must be retained among the hypotheses")
            }
            _ => Ok(()),
        }
    }

    pub fn selected_entity(&self) -> Option<&EntityId> {
        match &self.disposition {
            IdentityDisposition::Resolved(entity) => Some(entity),
            IdentityDisposition::Unresolved | IdentityDisposition::Ambiguous => None,
        }
    }

    pub fn validate_binding(
        &self,
        request_id: &str,
        graph_snapshot_id: &[u8; 32],
    ) -> Result<(), &'static str> {
        self.validate()?;
        if self.request_id.as_ref() != request_id {
            return Err("identity hypotheses belong to a different request");
        }
        if &self.graph_snapshot_id != graph_snapshot_id {
            return Err("identity hypotheses belong to a different graph snapshot");
        }
        Ok(())
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct EvidenceRef {
    pub source: SourceRef,
    pub span: Option<SpanBytes>,
    pub occurrence: Option<OccurrenceId>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Polarity {
    Positive,
    Negative,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Modality {
    Asserted,
    Possible,
    Necessary,
    Reported,
    Unknown,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Admission {
    Proposed,
    Admitted,
    Verified,
    Rejected,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct RelationClaim {
    pub subject: EntityId,
    pub predicate: PredicateId,
    pub object: EntityId,
    pub polarity: Polarity,
    pub modality: Modality,
    pub admission: Admission,
    /// Raw observer score; it is not a calibrated probability.
    pub score: Option<f32>,
    pub evidence: SmallVec<[EvidenceRef; 2]>,
    pub model: ModelRef,
}

impl RelationClaim {
    pub fn score_is_finite(score: f32) -> bool {
        score.is_finite()
    }

    pub fn validate(&self) -> Result<(), &'static str> {
        if self.score.is_some_and(|score| !score.is_finite()) {
            return Err("relation score must be finite");
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use smallvec::smallvec;

    fn occurrence(surface: &str, span: SpanBytes) -> Occurrence {
        Occurrence {
            id: OccurrenceId(1),
            source: SourceRef {
                source_id: "doc".into(),
                revision: "r1".into(),
            },
            span,
            surface: surface.into(),
            type_hypotheses: smallvec![TypeScore {
                label: "Person".into(),
                score: 0.9,
            }],
            model: ModelRef {
                family: "fixture".into(),
                revision: "v1".into(),
                schema_revision: "s1".into(),
            },
        }
    }

    #[test]
    fn occurrence_span_uses_utf8_byte_coordinates() {
        let source = "Zoë works at Acme";
        let start = source.find("Zoë").unwrap() as u32;
        let end = start + "Zoë".len() as u32;
        assert!(
            occurrence("Zoë", SpanBytes { start, end })
                .validate_against(source)
                .is_ok()
        );
    }

    #[test]
    fn rejects_character_offsets_that_split_utf8() {
        let source = "Zoë";
        let invalid = SpanBytes { start: 0, end: 3 };
        assert_eq!(
            occurrence("Zo", invalid).validate_against(source),
            Err("span endpoints must be UTF-8 character boundaries")
        );
    }

    #[test]
    fn identity_state_cannot_hide_missing_or_present_identity() {
        let unresolved = IdentityCandidate {
            occurrence: OccurrenceId(1),
            entity: Some(EntityId::new("e1").unwrap()),
            score: Some(0.5),
            status: IdentityStatus::Unresolved,
            evidence: SmallVec::new(),
        };
        assert!(unresolved.validate().is_err());
        let registered = IdentityCandidate {
            entity: None,
            status: IdentityStatus::Registered,
            ..unresolved
        };
        assert!(registered.validate().is_err());
    }

    #[test]
    fn nonfinite_type_score_is_rejected() {
        let mut value = occurrence("Ada", SpanBytes { start: 0, end: 3 });
        value.type_hypotheses[0].score = f32::NAN;
        assert_eq!(
            value.validate_against("Ada"),
            Err("type scores must be finite")
        );
    }

    fn identity_hypothesis(entity: &str) -> IdentityHypothesis {
        IdentityHypothesis {
            entity: EntityId::new(entity).unwrap(),
            score: Some(0.7),
            evidence: SmallVec::new(),
            model: ModelRef {
                family: "identity-observer".into(),
                revision: "r1".into(),
                schema_revision: "identity-v1".into(),
            },
        }
    }

    fn identity_set(
        disposition: IdentityDisposition,
        hypotheses: SmallVec<[IdentityHypothesis; 4]>,
    ) -> IdentityHypothesisSet {
        IdentityHypothesisSet {
            occurrence: OccurrenceId(7),
            request_id: "request-9".into(),
            graph_snapshot_id: [3; 32],
            disposition,
            hypotheses,
        }
    }

    #[test]
    fn ambiguous_identity_retains_alternatives_without_selecting_one() {
        let set = identity_set(
            IdentityDisposition::Ambiguous,
            smallvec![identity_hypothesis("org-a"), identity_hypothesis("org-b")],
        );
        assert!(set.validate().is_ok());
        assert_eq!(set.selected_entity(), None);
        assert_eq!(set.hypotheses.len(), 2);
    }

    #[test]
    fn resolved_identity_must_be_one_of_the_retained_hypotheses() {
        let set = identity_set(
            IdentityDisposition::Resolved(EntityId::new("org-a").unwrap()),
            smallvec![identity_hypothesis("org-a"), identity_hypothesis("org-b")],
        );
        assert!(set.validate().is_ok());
        assert_eq!(set.selected_entity().unwrap().as_str(), "org-a");

        let invalid = identity_set(
            IdentityDisposition::Resolved(EntityId::new("org-c").unwrap()),
            smallvec![identity_hypothesis("org-a"), identity_hypothesis("org-b")],
        );
        assert!(invalid.validate().is_err());
    }

    #[test]
    fn identity_hypotheses_reject_stale_request_or_graph_binding() {
        let set = identity_set(
            IdentityDisposition::Ambiguous,
            smallvec![identity_hypothesis("org-a"), identity_hypothesis("org-b")],
        );
        assert!(set.validate_binding("request-9", &[3; 32]).is_ok());
        assert!(set.validate_binding("request-10", &[3; 32]).is_err());
        assert!(set.validate_binding("request-9", &[4; 32]).is_err());
    }

    #[test]
    fn identity_hypothesis_set_rejects_duplicate_candidates_and_false_ambiguity() {
        let duplicate = identity_set(
            IdentityDisposition::Ambiguous,
            smallvec![identity_hypothesis("org-a"), identity_hypothesis("org-a")],
        );
        assert_eq!(
            duplicate.validate(),
            Err("identity hypothesis entities must be unique")
        );

        let singleton = identity_set(
            IdentityDisposition::Ambiguous,
            smallvec![identity_hypothesis("org-a")],
        );
        assert_eq!(
            singleton.validate(),
            Err("ambiguous identity requires at least two hypotheses")
        );
    }
}
