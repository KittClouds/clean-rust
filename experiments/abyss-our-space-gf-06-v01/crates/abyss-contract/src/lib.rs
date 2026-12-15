//! Stable, geometry-neutral contracts for ABYSS Greenfield I.
//!
//! This crate contains identities and task obligations only. It deliberately
//! does not define one universal distance or admit a representation by score.

use core::cmp::Ordering;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct NamespaceId(pub u32);

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct ObjectId {
    pub namespace: NamespaceId,
    pub local: u64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct RevisionId {
    pub object: ObjectId,
    pub sequence: u64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Digest32(pub [u8; 32]);

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct SourceBinding {
    pub source: ObjectId,
    pub revision: RevisionId,
    pub content_digest: Digest32,
    pub byte_len: u64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct SourceByteSpan {
    pub start: u64,
    pub end: u64,
}

impl SourceByteSpan {
    pub fn new(start: u64, end: u64, byte_len: u64) -> Result<Self, ContractError> {
        if start > end || end > byte_len {
            return Err(ContractError::InvalidByteSpan);
        }
        Ok(Self { start, end })
    }

    pub const fn len(self) -> u64 {
        self.end - self.start
    }

    pub const fn is_empty(self) -> bool {
        self.start == self.end
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct RelationType(pub u16);

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum RelationDirection {
    Directed,
    Undirected,
}

/// A relationship is an attributed observation, not a numerical inference.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct TypedRelation {
    pub relation_id: u64,
    pub from: ObjectId,
    pub kind: RelationType,
    pub to: ObjectId,
    pub direction: RelationDirection,
    pub scope_id: u64,
    pub provenance: SourceBinding,
    pub span: SourceByteSpan,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum PermissionState {
    Granted,
    Denied,
    Unavailable,
}

/// A request scope is explicit and pinned. Missing authority is never upgraded.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AuthorizedScope {
    pub scope_id: u64,
    pub namespace: NamespaceId,
    pub source_snapshot: Digest32,
    pub authority_snapshot: Option<Digest32>,
    pub permission: PermissionState,
    pub allowed_relations: Vec<RelationType>,
}

impl AuthorizedScope {
    pub fn allows_relation(&self, relation: &TypedRelation) -> bool {
        self.permission == PermissionState::Granted
            && self.scope_id == relation.scope_id
            && self.allowed_relations.contains(&relation.kind)
            && relation.from.namespace == self.namespace
            && relation.to.namespace == self.namespace
    }

    pub fn allows_object(&self, object: ObjectId) -> bool {
        self.permission == PermissionState::Granted && object.namespace == self.namespace
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct BodyId(pub u32);

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct GenerationId(pub u64);

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct RepresentationGeneration {
    pub body: BodyId,
    pub generation: GenerationId,
    pub source_snapshot: Digest32,
    pub configuration: Digest32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum OperationKind {
    TypedReachability,
    RootedTreeAncestry,
    RootedTreePathLength,
    LowestCommonAncestor,
    ExhaustiveDotScore,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum InformationField {
    CanonicalIdentity,
    Revision,
    TypedRelation,
    SourceProvenance,
    Permission,
    NumericalPayload,
    NumericalScore,
    RepresentationGeneration,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum ArithmeticSemantics {
    /// Multiply and add are separately rounded binary64 operations, folded in
    /// input order. This is not an exact real-number dot product.
    Binary64SeparateMultiplyAddLeftFold,
    ExactDyadicProductSum,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum TieRule {
    CandidateIdentityAscending,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct PrecisionContract {
    pub arithmetic: ArithmeticSemantics,
    pub max_absolute_error: Option<f64>,
    pub finite_inputs_only: bool,
    pub tie_rule: TieRule,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum UnknownPolicy {
    PreserveUnknown,
    RefuseWhenIncomplete,
}

#[derive(Clone, Debug, PartialEq)]
pub struct TaskRequirement {
    pub operation: OperationKind,
    pub scope: AuthorizedScope,
    pub generation: RepresentationGeneration,
    pub required_fields: Vec<InformationField>,
    pub precision: PrecisionContract,
    pub unknown_policy: UnknownPolicy,
    pub max_work_units: u64,
}

#[derive(Clone, Debug, PartialEq)]
pub struct BodyCapability {
    pub operation: OperationKind,
    pub fields: Vec<InformationField>,
    pub arithmetic: Option<ArithmeticSemantics>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct BodyDescriptor {
    pub name: &'static str,
    pub generation: RepresentationGeneration,
    pub capabilities: Vec<BodyCapability>,
}

impl BodyDescriptor {
    pub fn admits(&self, requirement: &TaskRequirement) -> Admission {
        if self.generation != requirement.generation {
            return Admission::Unsupported(UnsupportedReason::GenerationMismatch);
        }
        if self.generation.source_snapshot != requirement.scope.source_snapshot {
            return Admission::Unsupported(UnsupportedReason::SourceSnapshotMismatch);
        }
        if requirement.scope.permission != PermissionState::Granted {
            return Admission::Refused(match requirement.scope.permission {
                PermissionState::Denied => RefusalReason::PermissionDenied,
                PermissionState::Unavailable => RefusalReason::PermissionUnavailable,
                PermissionState::Granted => unreachable!(),
            });
        }
        let Some(capability) = self
            .capabilities
            .iter()
            .find(|cap| cap.operation == requirement.operation)
        else {
            return Admission::Unsupported(UnsupportedReason::OperationUnsupported);
        };
        if requirement
            .required_fields
            .iter()
            .any(|field| !capability.fields.contains(field))
        {
            return Admission::Unsupported(UnsupportedReason::RequiredFieldUnavailable);
        }
        if let Some(arithmetic) = capability.arithmetic {
            if arithmetic != requirement.precision.arithmetic {
                return Admission::Unsupported(UnsupportedReason::ArithmeticMismatch);
            }
        }
        Admission::Admitted
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum UnsupportedReason {
    OperationUnsupported,
    RequiredFieldUnavailable,
    ArithmeticMismatch,
    GenerationMismatch,
    SourceSnapshotMismatch,
    RelationOutsideScope,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RefusalReason {
    PermissionDenied,
    PermissionUnavailable,
    AuthorityUnavailable,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum UnknownReason {
    SourceIncomplete,
    RevisionUnavailable,
    RequiredObservationMissing,
    BudgetExhausted,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Admission {
    Admitted,
    Unsupported(UnsupportedReason),
    Refused(RefusalReason),
}

#[derive(Clone, Debug, PartialEq)]
pub enum Evaluation<T> {
    Exact(T),
    Bounded { lower: T, upper: T },
    Approximate(T),
    Unknown(UnknownReason),
    Unsupported(UnsupportedReason),
    Refused(RefusalReason),
}

impl<T: Eq> Eq for Evaluation<T> {}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ContractError {
    InvalidByteSpan,
    SourceRevisionObjectMismatch,
    ProvenanceSpanOutsideSource,
    InvalidPrecisionContract,
}

impl SourceBinding {
    pub fn validate(self) -> Result<Self, ContractError> {
        if self.source != self.revision.object {
            return Err(ContractError::SourceRevisionObjectMismatch);
        }
        Ok(self)
    }

    pub fn validate_span(self, span: SourceByteSpan) -> Result<(), ContractError> {
        self.validate()?;
        if span.start > span.end || span.end > self.byte_len {
            return Err(ContractError::ProvenanceSpanOutsideSource);
        }
        Ok(())
    }
}

impl PrecisionContract {
    pub fn validate(self) -> Result<(), ContractError> {
        if self
            .max_absolute_error
            .is_some_and(|error| !error.is_finite() || error < 0.0)
        {
            return Err(ContractError::InvalidPrecisionContract);
        }
        Ok(())
    }
}

/// Deterministic finite-score ordering: descending score, then canonical ID.
pub fn compare_scores_descending(
    left_score: f64,
    left_id: ObjectId,
    right_score: f64,
    right_id: ObjectId,
) -> Ordering {
    if left_score > right_score {
        Ordering::Less
    } else if left_score < right_score {
        Ordering::Greater
    } else {
        left_id.cmp(&right_id)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn digest(byte: u8) -> Digest32 {
        Digest32([byte; 32])
    }

    fn requirement() -> TaskRequirement {
        let object = ObjectId {
            namespace: NamespaceId(7),
            local: 1,
        };
        let generation = RepresentationGeneration {
            body: BodyId(2),
            generation: GenerationId(9),
            source_snapshot: digest(3),
            configuration: digest(4),
        };
        TaskRequirement {
            operation: OperationKind::TypedReachability,
            scope: AuthorizedScope {
                scope_id: 5,
                namespace: object.namespace,
                source_snapshot: digest(3),
                authority_snapshot: Some(digest(8)),
                permission: PermissionState::Granted,
                allowed_relations: vec![RelationType(11)],
            },
            generation,
            required_fields: vec![
                InformationField::CanonicalIdentity,
                InformationField::TypedRelation,
            ],
            precision: PrecisionContract {
                arithmetic: ArithmeticSemantics::Binary64SeparateMultiplyAddLeftFold,
                max_absolute_error: Some(0.0),
                finite_inputs_only: true,
                tie_rule: TieRule::CandidateIdentityAscending,
            },
            unknown_policy: UnknownPolicy::PreserveUnknown,
            max_work_units: 100,
        }
    }

    #[test]
    fn identity_is_namespace_qualified() {
        let a = ObjectId {
            namespace: NamespaceId(1),
            local: 5,
        };
        let b = ObjectId {
            namespace: NamespaceId(2),
            local: 5,
        };
        assert_ne!(a, b);
    }

    #[test]
    fn source_spans_are_half_open_and_bounded() {
        assert_eq!(SourceByteSpan::new(2, 5, 5).unwrap().len(), 3);
        assert!(SourceByteSpan::new(6, 5, 8).is_err());
        assert!(SourceByteSpan::new(0, 9, 8).is_err());
    }

    #[test]
    fn source_binding_rejects_revision_identity_mismatch() {
        let source = ObjectId {
            namespace: NamespaceId(1),
            local: 10,
        };
        let other = ObjectId {
            namespace: NamespaceId(1),
            local: 11,
        };
        let binding = SourceBinding {
            source,
            revision: RevisionId {
                object: other,
                sequence: 1,
            },
            content_digest: Digest32([3; 32]),
            byte_len: 12,
        };
        assert_eq!(
            binding.validate(),
            Err(ContractError::SourceRevisionObjectMismatch)
        );
    }

    #[test]
    fn admission_preserves_generation_and_permission_failures() {
        let req = requirement();
        let descriptor = BodyDescriptor {
            name: "reference",
            generation: req.generation,
            capabilities: vec![BodyCapability {
                operation: OperationKind::TypedReachability,
                fields: req.required_fields.clone(),
                arithmetic: None,
            }],
        };
        assert_eq!(descriptor.admits(&req), Admission::Admitted);

        let mut denied = req.clone();
        denied.scope.permission = PermissionState::Denied;
        assert_eq!(
            descriptor.admits(&denied),
            Admission::Refused(RefusalReason::PermissionDenied)
        );

        let mut stale = req.clone();
        stale.generation.generation = GenerationId(10);
        assert_eq!(
            descriptor.admits(&stale),
            Admission::Unsupported(UnsupportedReason::GenerationMismatch)
        );
    }

    #[test]
    fn score_ties_use_canonical_namespaced_identity() {
        let a = ObjectId {
            namespace: NamespaceId(1),
            local: 2,
        };
        let b = ObjectId {
            namespace: NamespaceId(1),
            local: 3,
        };
        assert_eq!(compare_scores_descending(4.0, a, 4.0, b), Ordering::Less);
        assert_eq!(compare_scores_descending(5.0, b, 4.0, a), Ordering::Less);
    }
}
