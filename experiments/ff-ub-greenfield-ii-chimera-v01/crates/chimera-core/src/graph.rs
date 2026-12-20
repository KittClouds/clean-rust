use crate::state::{Admission, Modality, Polarity, RelationClaim};
use crate::{EntityId, NodeIndex, PredicateId, RelationIndex};
use hashbrown::{HashMap, HashSet};
use serde::{Deserialize, Serialize};
use thiserror::Error;

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct EntityDescriptor {
    pub id: EntityId,
    pub name: Box<str>,
    pub entity_type: Box<str>,
    pub description: Option<Box<str>>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct GraphNode {
    pub canonical_id: EntityId,
    pub name: Box<str>,
    pub entity_type: Box<str>,
    pub description: Option<Box<str>>,
    /// Text consumed by the inherited G-reasoner node encoder.
    pub embedding_text: Box<str>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct GraphRelation {
    pub predicate: PredicateId,
    pub inverse: bool,
    /// Matches the upstream graph-index convention: `inverse_<predicate>`.
    pub embedding_text: Box<str>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum EdgeOrigin {
    ExplicitClaim,
    SyntheticInverse,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct GraphEdge {
    pub source: NodeIndex,
    pub target: NodeIndex,
    pub relation: RelationIndex,
    pub claim_index: u32,
    pub origin: EdgeOrigin,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ProjectionDiagnostics {
    pub claims_seen: u64,
    pub proposed_or_rejected: u64,
    pub excluded_negative: u64,
    pub excluded_non_asserted: u64,
    pub projected_positive_assertions: u64,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct GraphProjection {
    pub snapshot_id: [u8; 32],
    pub nodes: Box<[GraphNode]>,
    /// Direct relations occupy [0, R); synthetic inverse relations [R, 2R).
    pub relations: Box<[GraphRelation]>,
    pub edges: Box<[GraphEdge]>,
    /// Claims remain outside the GNN tensor ABI and preserve their full provenance.
    pub claims: Box<[RelationClaim]>,
    pub diagnostics: ProjectionDiagnostics,
}

#[derive(Debug, Error, PartialEq, Eq)]
pub enum GraphBuildError {
    #[error("duplicate canonical entity id: {0}")]
    DuplicateEntity(Box<str>),
    #[error("admitted claim {claim_index} references missing {side} entity {entity}")]
    MissingEntity {
        claim_index: usize,
        side: &'static str,
        entity: Box<str>,
    },
    #[error("graph contains more nodes or relations than the u32 model ABI can index")]
    IndexOverflow,
    #[error("relation claim at index {claim_index} has a nonfinite observer score")]
    InvalidClaimScore { claim_index: usize },
    #[error("graph edge at index {edge_index} references a missing claim")]
    EdgeClaimOutOfRange { edge_index: usize },
}

impl GraphProjection {
    /// Project only admitted, positive, asserted claims into the initial GNN view.
    /// Other claims remain in the outer evidence state and are counted here.
    pub fn build(
        entities: &[EntityDescriptor],
        claims: &[RelationClaim],
    ) -> Result<Self, GraphBuildError> {
        if entities.len() > u32::MAX as usize || claims.len() > u32::MAX as usize {
            return Err(GraphBuildError::IndexOverflow);
        }
        for (claim_index, claim) in claims.iter().enumerate() {
            claim
                .validate()
                .map_err(|_| GraphBuildError::InvalidClaimScore { claim_index })?;
        }

        let mut sorted_entities: Vec<&EntityDescriptor> = entities.iter().collect();
        sorted_entities.sort_unstable_by(|a, b| a.id.cmp(&b.id));
        let mut node_by_id = HashMap::with_capacity(sorted_entities.len());
        let mut nodes = Vec::with_capacity(sorted_entities.len());
        for descriptor in sorted_entities {
            let node_index = NodeIndex(nodes.len() as u32);
            if node_by_id
                .insert(descriptor.id.clone(), node_index)
                .is_some()
            {
                return Err(GraphBuildError::DuplicateEntity(
                    descriptor.id.as_str().into(),
                ));
            }
            let mut embedding_text = format!(
                "name: {}\ntype: {}",
                descriptor.name, descriptor.entity_type
            );
            if let Some(description) = &descriptor.description {
                if !description.is_empty() {
                    embedding_text.push_str("\ndescription: ");
                    embedding_text.push_str(description);
                }
            }
            nodes.push(GraphNode {
                canonical_id: descriptor.id.clone(),
                name: descriptor.name.clone(),
                entity_type: descriptor.entity_type.clone(),
                description: descriptor.description.clone(),
                embedding_text: embedding_text.into_boxed_str(),
            });
        }

        let mut eligible: Vec<(usize, &RelationClaim)> = claims
            .iter()
            .enumerate()
            .filter(|(_, claim)| {
                matches!(claim.admission, Admission::Admitted | Admission::Verified)
            })
            .collect();
        eligible.sort_unstable_by(|(ia, a), (ib, b)| {
            a.predicate
                .cmp(&b.predicate)
                .then_with(|| a.subject.cmp(&b.subject))
                .then_with(|| a.object.cmp(&b.object))
                .then_with(|| ia.cmp(ib))
        });

        let mut predicates: Vec<PredicateId> = eligible
            .iter()
            .filter(|(_, claim)| {
                claim.polarity == Polarity::Positive && claim.modality == Modality::Asserted
            })
            .map(|(_, claim)| claim.predicate.clone())
            .collect();
        predicates.sort_unstable();
        predicates.dedup();
        if predicates.len() > (u32::MAX as usize / 2) {
            return Err(GraphBuildError::IndexOverflow);
        }

        let direct_relation_count = predicates.len() as u32;
        let relation_by_predicate: HashMap<PredicateId, RelationIndex> = predicates
            .iter()
            .enumerate()
            .map(|(i, predicate)| (predicate.clone(), RelationIndex(i as u32)))
            .collect();
        let mut relations = Vec::with_capacity(predicates.len() * 2);
        for predicate in &predicates {
            relations.push(GraphRelation {
                predicate: predicate.clone(),
                inverse: false,
                embedding_text: format!("name: {}", predicate.as_str()).into_boxed_str(),
            });
        }
        for predicate in &predicates {
            relations.push(GraphRelation {
                predicate: predicate.clone(),
                inverse: true,
                embedding_text: format!("name: inverse_{}", predicate.as_str()).into_boxed_str(),
            });
        }

        let mut diagnostics = ProjectionDiagnostics {
            claims_seen: claims.len() as u64,
            ..ProjectionDiagnostics::default()
        };
        let mut edges = Vec::with_capacity(eligible.len().saturating_mul(2));
        for (claim_index, claim) in eligible {
            if claim.polarity == Polarity::Negative {
                diagnostics.excluded_negative += 1;
                continue;
            }
            if claim.modality != Modality::Asserted {
                diagnostics.excluded_non_asserted += 1;
                continue;
            }
            let source = node_by_id.get(&claim.subject).copied().ok_or_else(|| {
                GraphBuildError::MissingEntity {
                    claim_index,
                    side: "subject",
                    entity: claim.subject.as_str().into(),
                }
            })?;
            let target = node_by_id.get(&claim.object).copied().ok_or_else(|| {
                GraphBuildError::MissingEntity {
                    claim_index,
                    side: "object",
                    entity: claim.object.as_str().into(),
                }
            })?;
            let relation = relation_by_predicate[&claim.predicate];
            let claim_index = claim_index as u32;
            edges.push(GraphEdge {
                source,
                target,
                relation,
                claim_index,
                origin: EdgeOrigin::ExplicitClaim,
            });
            edges.push(GraphEdge {
                source: target,
                target: source,
                relation: RelationIndex(relation.0 + direct_relation_count),
                claim_index,
                origin: EdgeOrigin::SyntheticInverse,
            });
            diagnostics.projected_positive_assertions += 1;
        }
        diagnostics.proposed_or_rejected = claims
            .iter()
            .filter(|claim| matches!(claim.admission, Admission::Proposed | Admission::Rejected))
            .count() as u64;
        edges.sort_unstable_by_key(|edge| {
            (edge.source, edge.target, edge.relation, edge.claim_index)
        });

        let snapshot_id = graph_digest(&nodes, &relations, &edges, claims);
        let result = Self {
            snapshot_id,
            nodes: nodes.into_boxed_slice(),
            relations: relations.into_boxed_slice(),
            edges: edges.into_boxed_slice(),
            claims: claims.to_vec().into_boxed_slice(),
            diagnostics,
        };
        result.validate()?;
        Ok(result)
    }

    pub fn validate(&self) -> Result<(), GraphBuildError> {
        if self.nodes.len() > u32::MAX as usize || self.relations.len() > u32::MAX as usize {
            return Err(GraphBuildError::IndexOverflow);
        }
        for (edge_index, edge) in self.edges.iter().enumerate() {
            if edge.source.0 as usize >= self.nodes.len()
                || edge.target.0 as usize >= self.nodes.len()
                || edge.relation.0 as usize >= self.relations.len()
            {
                return Err(GraphBuildError::IndexOverflow);
            }
            if edge.claim_index as usize >= self.claims.len() {
                return Err(GraphBuildError::EdgeClaimOutOfRange { edge_index });
            }
        }
        let mut ids = HashSet::with_capacity(self.nodes.len());
        if let Some(duplicate) = self
            .nodes
            .iter()
            .find_map(|node| (!ids.insert(&node.canonical_id)).then_some(&node.canonical_id))
        {
            return Err(GraphBuildError::DuplicateEntity(duplicate.as_str().into()));
        }
        Ok(())
    }
}

fn graph_digest(
    nodes: &[GraphNode],
    relations: &[GraphRelation],
    edges: &[GraphEdge],
    claims: &[RelationClaim],
) -> [u8; 32] {
    let mut hasher = blake3::Hasher::new();
    hasher.update(b"CHIMERA-GRAPH-PROJECTION-V1\0");
    for node in nodes {
        hash_part(&mut hasher, node.canonical_id.as_str().as_bytes());
        hash_part(&mut hasher, node.name.as_bytes());
        hash_part(&mut hasher, node.entity_type.as_bytes());
        hash_part(
            &mut hasher,
            node.description.as_deref().unwrap_or("").as_bytes(),
        );
    }
    for relation in relations {
        hash_part(&mut hasher, relation.predicate.as_str().as_bytes());
        hash_part(&mut hasher, relation.embedding_text.as_bytes());
        hasher.update(&[u8::from(relation.inverse)]);
    }
    let mut claim_digests: Vec<[u8; 32]> = claims.iter().map(claim_digest).collect();
    claim_digests.sort_unstable();
    for digest in claim_digests {
        hasher.update(&digest);
    }
    for edge in edges {
        hasher.update(&edge.source.0.to_le_bytes());
        hasher.update(&edge.target.0.to_le_bytes());
        hasher.update(&edge.relation.0.to_le_bytes());
        hasher.update(&[match edge.origin {
            EdgeOrigin::ExplicitClaim => 0,
            EdgeOrigin::SyntheticInverse => 1,
        }]);
    }
    *hasher.finalize().as_bytes()
}

fn claim_digest(claim: &RelationClaim) -> [u8; 32] {
    let mut hasher = blake3::Hasher::new();
    hash_part(&mut hasher, claim.subject.as_str().as_bytes());
    hash_part(&mut hasher, claim.predicate.as_str().as_bytes());
    hash_part(&mut hasher, claim.object.as_str().as_bytes());
    hasher.update(&[
        claim.polarity as u8,
        claim.modality as u8,
        claim.admission as u8,
    ]);
    hash_part(&mut hasher, claim.model.family.as_bytes());
    hash_part(&mut hasher, claim.model.revision.as_bytes());
    hash_part(&mut hasher, claim.model.schema_revision.as_bytes());
    if let Some(score) = claim.score {
        hasher.update(&[1]);
        hasher.update(&score.to_bits().to_le_bytes());
    } else {
        hasher.update(&[0]);
    }
    let mut evidence_digests = Vec::with_capacity(claim.evidence.len());
    for evidence in &claim.evidence {
        let mut evidence_hasher = blake3::Hasher::new();
        hash_part(&mut evidence_hasher, evidence.source.source_id.as_bytes());
        hash_part(&mut evidence_hasher, evidence.source.revision.as_bytes());
        if let Some(span) = evidence.span {
            evidence_hasher.update(&[1]);
            evidence_hasher.update(&span.start.to_le_bytes());
            evidence_hasher.update(&span.end.to_le_bytes());
        } else {
            evidence_hasher.update(&[0]);
        }
        if let Some(occurrence) = evidence.occurrence {
            evidence_hasher.update(&[1]);
            evidence_hasher.update(&occurrence.0.to_le_bytes());
        } else {
            evidence_hasher.update(&[0]);
        }
        evidence_digests.push(*evidence_hasher.finalize().as_bytes());
    }
    evidence_digests.sort_unstable();
    for digest in evidence_digests {
        hasher.update(&digest);
    }
    *hasher.finalize().as_bytes()
}

fn hash_part(hasher: &mut blake3::Hasher, bytes: &[u8]) {
    hasher.update(&(bytes.len() as u64).to_le_bytes());
    hasher.update(bytes);
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::state::{EvidenceRef, ModelRef, SourceRef};
    use smallvec::smallvec;

    fn entity(id: &str) -> EntityDescriptor {
        EntityDescriptor {
            id: EntityId::new(id).unwrap(),
            name: id.into(),
            entity_type: "Person".into(),
            description: None,
        }
    }

    fn claim(
        subject: &str,
        predicate: &str,
        object: &str,
        polarity: Polarity,
        admission: Admission,
    ) -> RelationClaim {
        RelationClaim {
            subject: EntityId::new(subject).unwrap(),
            predicate: PredicateId::new(predicate).unwrap(),
            object: EntityId::new(object).unwrap(),
            polarity,
            modality: Modality::Asserted,
            admission,
            score: Some(0.91),
            evidence: smallvec![EvidenceRef {
                source: SourceRef {
                    source_id: "doc-1".into(),
                    revision: "rev-1".into(),
                },
                span: None,
                occurrence: None,
            }],
            model: ModelRef {
                family: "fixture".into(),
                revision: "fixture-v1".into(),
                schema_revision: "schema-v1".into(),
            },
        }
    }

    #[test]
    fn keeps_explicit_direction_and_marks_synthetic_inverse() {
        let claims = [claim(
            "alice",
            "works_for",
            "acme",
            Polarity::Positive,
            Admission::Verified,
        )];
        let graph = GraphProjection::build(&[entity("acme"), entity("alice")], &claims).unwrap();
        assert_eq!(graph.nodes[0].canonical_id.as_str(), "acme");
        assert_eq!(graph.edges.len(), 2);
        assert_eq!(graph.edges[0].origin, EdgeOrigin::SyntheticInverse);
        assert_eq!(graph.edges[1].origin, EdgeOrigin::ExplicitClaim);
        assert_eq!(
            graph.relations[0].embedding_text.as_ref(),
            "name: works_for"
        );
        assert_eq!(
            graph.relations[1].embedding_text.as_ref(),
            "name: inverse_works_for"
        );
    }

    #[test]
    fn excludes_negative_and_unadmitted_claims_without_flattening_them() {
        let claims = [
            claim(
                "alice",
                "owns",
                "car",
                Polarity::Negative,
                Admission::Verified,
            ),
            claim(
                "alice",
                "owns",
                "car",
                Polarity::Positive,
                Admission::Proposed,
            ),
        ];
        let graph = GraphProjection::build(&[entity("alice"), entity("car")], &claims).unwrap();
        assert!(graph.edges.is_empty());
        assert_eq!(graph.diagnostics.excluded_negative, 1);
        assert_eq!(graph.diagnostics.proposed_or_rejected, 1);
    }

    #[test]
    fn stable_projection_is_independent_of_input_order() {
        let claims = [
            claim("z", "rel_b", "a", Polarity::Positive, Admission::Admitted),
            claim("a", "rel_a", "z", Polarity::Positive, Admission::Admitted),
        ];
        let left = GraphProjection::build(&[entity("z"), entity("a")], &claims).unwrap();
        let reversed = [claims[1].clone(), claims[0].clone()];
        let right = GraphProjection::build(&[entity("a"), entity("z")], &reversed).unwrap();
        assert_eq!(left.snapshot_id, right.snapshot_id);
        let topology = |graph: &GraphProjection| {
            graph
                .edges
                .iter()
                .map(|edge| (edge.source, edge.target, edge.relation, edge.origin))
                .collect::<Vec<_>>()
        };
        assert_eq!(topology(&left), topology(&right));
    }

    #[test]
    fn admitted_claim_with_missing_node_is_an_error() {
        let claims = [claim(
            "missing",
            "knows",
            "alice",
            Polarity::Positive,
            Admission::Admitted,
        )];
        assert!(matches!(
            GraphProjection::build(&[entity("alice")], &claims),
            Err(GraphBuildError::MissingEntity {
                side: "subject",
                ..
            })
        ));
    }
}
