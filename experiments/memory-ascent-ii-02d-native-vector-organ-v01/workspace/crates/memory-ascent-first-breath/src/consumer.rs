//! The working consumer. It answers one evidence question from three organs and reports which
//! organ supplied each item.
//!
//! Permission is applied before exposure. Denied revisions are removed from lexical candidates
//! before any evidence line is read, handed to the numerical organ so no denied score is returned,
//! and excluded from the structural walk. Every evidence line is resolved through the organ that
//! supplied it. Structural neighbours carry lineage only and never carry evidence bytes.

use std::collections::{BTreeMap, BTreeSet, HashSet};

use genesis_graph::GraphEdge;
use genesis_types::NodeId;
use memory_ascent_bc1::{Database, RevisionRef};
use memory_ascent_graph::exercise::BUDGET;
use memory_ascent_graph::{
    first_line_span, walk, DbSource, DeniedResources, LexicalLayer, MaProvider, Universe,
};
use memory_ascent_vector::{
    AcquisitionMode, AcquisitionRequest, NativeVectorOrgan, NumericalSpaceId, ReadPolicy,
    ValidityState,
};
use serde::Serialize;
use sha2::{Digest, Sha256};

pub const LEXICAL_LIMIT: usize = 5;
pub const SHORTLIST_DEPTH: usize = 32;

#[derive(Clone, Debug, Serialize)]
pub struct AnswerItem {
    pub resource_id: String,
    pub revision_id: String,
    pub lexical: bool,
    pub structural_depth: Option<u32>,
    pub numerical_ordinal: Option<u32>,
    pub numerical_score: Option<f32>,
    pub evidence: Option<String>,
    pub evidence_sha256: Option<String>,
    pub evidence_resolved_by: Vec<&'static str>,
    /// Present only when both lexical and numerical organs returned evidence for this revision.
    pub lexical_and_numerical_bytes_agree: Option<bool>,
}

#[derive(Clone, Debug, Serialize)]
pub struct Answer {
    pub query_word: String,
    pub numerical_currentness: Option<ValidityState>,
    pub withheld_by_consumer: usize,
    pub items: Vec<AnswerItem>,
    pub limitations: Vec<String>,
}

pub struct EvidenceConsumer<'a> {
    pub organ: &'a NativeVectorOrgan,
    pub space: NumericalSpaceId,
    pub generation: &'a RevisionRef,
    pub universe: &'a Universe,
    pub lexical: &'a LexicalLayer,
}

fn blank(reference: &RevisionRef) -> AnswerItem {
    AnswerItem {
        resource_id: reference.resource_id.clone(),
        revision_id: reference.revision_id.clone(),
        lexical: false,
        structural_depth: None,
        numerical_ordinal: None,
        numerical_score: None,
        evidence: None,
        evidence_sha256: None,
        evidence_resolved_by: Vec::new(),
        lexical_and_numerical_bytes_agree: None,
    }
}

/// Ordering key for an answer item. `RevisionRef` carries no ordering of its own.
fn key(reference: &RevisionRef) -> (String, String) {
    (reference.resource_id.clone(), reference.revision_id.clone())
}

fn sha_hex(bytes: &[u8]) -> String {
    Sha256::digest(bytes)
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect()
}

impl EvidenceConsumer<'_> {
    pub fn answer(
        &self,
        word: &str,
        query: &[f32],
        top_k: usize,
        denied_resources: &BTreeSet<String>,
    ) -> Result<Answer, String> {
        let db: &Database = self.organ.database();
        let denied_revisions: HashSet<RevisionRef> = self
            .universe
            .revisions()
            .iter()
            .filter(|revision| denied_resources.contains(&revision.reference.resource_id))
            .map(|revision| revision.reference.clone())
            .collect();
        let mut withheld = 0_usize;
        let mut items: BTreeMap<(String, String), AnswerItem> = BTreeMap::new();

        // Lexical organ. Candidates are filtered before any evidence line is read.
        let gate = DeniedResources {
            denied: denied_resources,
        };
        let source = DbSource {
            db,
            universe: self.universe,
        };
        let mut seeds: Vec<NodeId> = Vec::new();
        for binding in self.lexical.search(word, LEXICAL_LIMIT)? {
            let node = NodeId(binding.doc_id);
            let revision = self
                .universe
                .revision(node)
                .ok_or_else(|| "lexical hit outside the pinned universe".to_string())?;
            if denied_resources.contains(&revision.reference.resource_id) {
                withheld += 1;
                continue;
            }
            let span =
                first_line_span(&revision.payload).ok_or_else(|| "no evidence line".to_string())?;
            let bytes = self
                .lexical
                .resolve(binding, span, &gate, &source)
                .map_err(|error| format!("lexical resolution refused: {error:?}"))?;
            seeds.push(node);
            let item = items
                .entry(key(&revision.reference))
                .or_insert_with(|| blank(&revision.reference));
            item.lexical = true;
            item.evidence = Some(String::from_utf8(bytes).map_err(|error| error.to_string())?);
            item.evidence_resolved_by.push("lexical");
        }

        // Numerical organ. Denied sources are removed inside the organ before any score leaves it.
        let (numerical_currentness, numerical_hits) = if top_k == 0 {
            (None, Vec::new())
        } else {
            let request = AcquisitionRequest {
                space: self.space,
                query: query.to_vec(),
                top_k,
                mode: AcquisitionMode::ShortlistExactRefined {
                    depth: SHORTLIST_DEPTH,
                },
                policy: ReadPolicy::RequireCurrent,
                denied_sources: denied_revisions.clone(),
            };
            let response = self
                .organ
                .acquire(&request)
                .map_err(|error| error.to_string())?;
            (Some(response.currentness.state), response.hits)
        };
        for hit in &numerical_hits {
            let resolved = self
                .organ
                .resolve(
                    self.generation,
                    hit.ordinal,
                    ReadPolicy::RequireCurrent,
                    &denied_revisions,
                )
                .map_err(|error| error.to_string())?;
            let item = items
                .entry(key(&hit.source))
                .or_insert_with(|| blank(&hit.source));
            item.numerical_ordinal = Some(hit.ordinal);
            item.numerical_score = Some(hit.score);
            if let Some(lexical_bytes) = item.evidence.clone() {
                item.lexical_and_numerical_bytes_agree = Some(lexical_bytes == resolved.evidence);
            } else {
                item.evidence = Some(resolved.evidence.clone());
            }
            item.evidence_resolved_by.push("numerical");
        }

        // Structural organ. Lineage neighbours of the lexical seeds, with no evidence bytes.
        if !seeds.is_empty() {
            let overlay: BTreeMap<NodeId, Vec<GraphEdge>> = BTreeMap::new();
            let provider = MaProvider::new(db, self.universe, denied_resources, &overlay)?;
            let summary =
                walk(&provider, &seeds, false, BUDGET).map_err(|error| format!("{error:?}"))?;
            for (node, depth) in summary.visited {
                let Some(revision) = self.universe.revision(node) else {
                    continue;
                };
                if denied_resources.contains(&revision.reference.resource_id) {
                    withheld += 1;
                    continue;
                }
                let item = items
                    .entry(key(&revision.reference))
                    .or_insert_with(|| blank(&revision.reference));
                item.structural_depth = Some(match item.structural_depth {
                    Some(existing) => existing.min(depth),
                    None => depth,
                });
            }
        }

        let mut ordered: Vec<AnswerItem> = items.into_values().collect();
        for item in &mut ordered {
            item.evidence_sha256 = item.evidence.as_ref().map(|text| sha_hex(text.as_bytes()));
        }
        Ok(Answer {
            query_word: word.to_string(),
            numerical_currentness,
            withheld_by_consumer: withheld,
            items: ordered,
            limitations: vec![
                "the lexical engine returns candidate bindings without a permission filter; the consumer filters them before reading evidence".into(),
                "numerical scores come from the synthetic geometry; refined scores are exact only over the approximate shortlist".into(),
                "structural neighbours carry lineage only and never carry evidence bytes".into(),
            ],
        })
    }
}

#[derive(Clone, Debug, Serialize)]
pub struct DependentEdge {
    pub relation_id: String,
    pub kind: String,
    pub from_resource: String,
    pub from_revision: String,
}

/// Relations that name `revision` as their target. After a supersession these are the consumers
/// that must be re-checked.
pub fn consumers_of(db: &Database, revision: &RevisionRef) -> Result<Vec<DependentEdge>, String> {
    let relations = db
        .relations_to(revision)
        .map_err(|error| format!("{error:?}"))?;
    Ok(relations
        .into_iter()
        .map(|relation| DependentEdge {
            relation_id: relation.relation_id,
            kind: format!("{:?}", relation.kind),
            from_resource: relation.from.resource_id,
            from_revision: relation.from.revision_id,
        })
        .collect())
}
