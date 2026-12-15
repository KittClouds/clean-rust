//! Cross-organ graph exercise (G1-G4): Memory Ascent relations exposed as a
//! read-only GENESIS graph provider, with lexical and registered identity seeds.
//!
//! The provider streams outgoing edges from a pinned Memory Ascent database. It
//! never writes, never infers relations, and reports every boundary it cannot
//! serve as an explicit provider condition rather than silently dropping edges.

#![forbid(unsafe_code)]

use std::collections::{BTreeMap, BTreeSet};
use std::ops::ControlFlow;

use genesis_core::{
    CompiledQuery, GenerationSpec, NativeIndex, SearchBudget, SourceIdentity,
    SourcePermissionGate, SourceResolutionError, SourceRevisionInput, SourceRevisionProvider,
    SUPPORTED_CONFIGURATION_ID,
};
use genesis_graph::{
    traverse, BreadthFirst, GraphAutomaton, GraphEdge, GraphProviderError, GraphWorkspace,
    ReadOnlyGraphProvider, SearchStatus, TraversalBudget, TraversalError,
};
use genesis_types::{
    AuthoritySnapshotBinding, AutomatonState, Blake3Digest, EdgeId, GraphSnapshotBinding, NodeId,
    PinnedQueryEnvironment, RelationType, SourceBinding, SourceByteSpan,
};
use memory_ascent_bc1::{Database, Relation, RelationKind, RevisionRef};

pub mod exercise;

/// Memory Ascent `supports` has no shared-vocabulary tag. It is carried as an
/// explicit unknown tag so traversal rejects it instead of coercing it.
pub const MA_SUPPORTS_TAG: u16 = 0x0101;
/// Memory Ascent `contradicts`, same treatment as [`MA_SUPPORTS_TAG`].
pub const MA_CONTRADICTS_TAG: u16 = 0x0102;

type Key = (String, String);

fn key_of(reference: &RevisionRef) -> Key {
    (reference.resource_id.clone(), reference.revision_id.clone())
}

/// Deterministic edge identity derived from the Memory Ascent relation id.
pub fn edge_id_of(relation_id: &str) -> EdgeId {
    let digest = blake3::hash(relation_id.as_bytes());
    let mut eight = [0_u8; 8];
    eight.copy_from_slice(&digest.as_bytes()[..8]);
    EdgeId(u64::from_le_bytes(eight))
}

/// Maps a Memory Ascent relation kind onto the shared relation vocabulary.
pub fn relation_type_of(kind: RelationKind) -> RelationType {
    match kind {
        RelationKind::DependsOn => RelationType::DependsOn,
        RelationKind::Supersedes => RelationType::Supersedes,
        RelationKind::Supports => RelationType::Unknown(MA_SUPPORTS_TAG),
        RelationKind::Contradicts => RelationType::Unknown(MA_CONTRADICTS_TAG),
    }
}

fn put(hasher: &mut blake3::Hasher, text: &str) {
    hasher.update(&(text.len() as u64).to_le_bytes());
    hasher.update(text.as_bytes());
}

/// One Memory Ascent revision pinned into the graph universe.
#[derive(Clone, Debug)]
pub struct PinnedRevision {
    pub node: NodeId,
    pub reference: RevisionRef,
    pub payload: Vec<u8>,
    pub content_blake3: Blake3Digest,
}

/// The set of revisions a graph generation covers. Node ordinals are assigned in
/// sorted `(resource_id, revision_id)` order, so the ordinal table is a pure
/// function of the pinned set. Ordinals are generation-local; the stable identity
/// is the resource and revision pair they map to.
#[derive(Debug)]
pub struct Universe {
    revisions: Vec<PinnedRevision>,
    by_key: BTreeMap<Key, NodeId>,
}

impl Universe {
    pub fn build(db: &Database, references: &[RevisionRef]) -> Result<Self, String> {
        let mut sorted: Vec<RevisionRef> = references.to_vec();
        sorted.sort_by_key(key_of);
        for pair in sorted.windows(2) {
            if key_of(&pair[0]) == key_of(&pair[1]) {
                return Err(format!(
                    "duplicate pinned revision {}@{}",
                    pair[0].resource_id, pair[0].revision_id
                ));
            }
        }
        let mut revisions = Vec::with_capacity(sorted.len());
        let mut by_key = BTreeMap::new();
        for (ordinal, reference) in sorted.into_iter().enumerate() {
            let node = NodeId(ordinal as u64 + 1);
            let revision = db
                .get_revision(&reference)
                .map_err(|error| format!("{error:?}"))?;
            let content_blake3 = Blake3Digest(*blake3::hash(&revision.payload).as_bytes());
            by_key.insert(key_of(&reference), node);
            revisions.push(PinnedRevision {
                node,
                reference,
                payload: revision.payload,
                content_blake3,
            });
        }
        Ok(Self { revisions, by_key })
    }

    pub fn len(&self) -> usize {
        self.revisions.len()
    }

    pub fn is_empty(&self) -> bool {
        self.revisions.is_empty()
    }

    pub fn revisions(&self) -> &[PinnedRevision] {
        &self.revisions
    }

    pub fn node_of(&self, reference: &RevisionRef) -> Option<NodeId> {
        self.by_key.get(&key_of(reference)).copied()
    }

    pub fn revision(&self, node: NodeId) -> Option<&PinnedRevision> {
        let index = node.0.checked_sub(1)? as usize;
        self.revisions.get(index).filter(|rev| rev.node == node)
    }

    /// Digest over every pinned revision's identity and content, and every relation
    /// leaving a pinned revision. Any new revision, new relation or changed payload
    /// yields a different digest.
    pub fn topology_digest(&self, db: &Database) -> Result<Blake3Digest, String> {
        let mut hasher = blake3::Hasher::new();
        hasher.update(b"memory-ascent-graph/topology/v1\0");
        for revision in &self.revisions {
            put(&mut hasher, &revision.reference.resource_id);
            put(&mut hasher, &revision.reference.revision_id);
            hasher.update(&revision.content_blake3.0);
        }
        let mut rows: Vec<(String, String, String, String, String)> = Vec::new();
        for revision in &self.revisions {
            for relation in db
                .relations_from(&revision.reference)
                .map_err(|error| format!("{error:?}"))?
            {
                rows.push(relation_row(&relation));
            }
        }
        rows.sort();
        rows.dedup();
        put(&mut hasher, &format!("{}", rows.len()));
        for row in &rows {
            put(&mut hasher, &row.0);
            put(&mut hasher, &row.1);
            put(&mut hasher, &row.2);
            put(&mut hasher, &row.3);
            put(&mut hasher, &row.4);
        }
        Ok(Blake3Digest(*hasher.finalize().as_bytes()))
    }
}

fn relation_row(relation: &Relation) -> (String, String, String, String, String) {
    (
        format!("{:?}", relation.kind),
        relation.relation_id.clone(),
        format!("{}@{}", relation.from.resource_id, relation.from.revision_id),
        format!("{}@{}", relation.to.resource_id, relation.to.revision_id),
        relation.created_commit_id.clone(),
    )
}

/// Digest over the denied resource set and the registered identity overlay. A change
/// to either is an authority change and must be treated as a new pinned environment.
pub fn authority_digest(
    denied: &BTreeSet<String>,
    overlay: &BTreeMap<NodeId, Vec<GraphEdge>>,
) -> Blake3Digest {
    let mut hasher = blake3::Hasher::new();
    hasher.update(b"memory-ascent-graph/authority/v1\0");
    put(&mut hasher, &format!("{}", denied.len()));
    for resource in denied {
        put(&mut hasher, resource);
    }
    let mut edges: Vec<(u64, u64, u64, u64)> = overlay
        .values()
        .flatten()
        .map(|edge| (edge.from.0, edge.to.0, edge.edge_id.0, relation_rank(edge.relation)))
        .collect();
    edges.sort();
    put(&mut hasher, &format!("{}", edges.len()));
    for (from, to, edge_id, rank) in edges {
        hasher.update(&from.to_le_bytes());
        hasher.update(&to.to_le_bytes());
        hasher.update(&edge_id.to_le_bytes());
        hasher.update(&rank.to_le_bytes());
    }
    Blake3Digest(*hasher.finalize().as_bytes())
}

fn relation_rank(relation: RelationType) -> u64 {
    match relation {
        RelationType::DependsOn => 1,
        RelationType::Supersedes => 2,
        RelationType::SameEntity => 3,
        RelationType::Unknown(tag) => 0x1_0000 + u64::from(tag),
        _ => 0x2_0000,
    }
}

/// Read-only provider over a pinned Memory Ascent database and universe.
///
/// `denied` resources are unreadable. A denied source node fails the query with
/// `AccessDenied`. A denied or out-of-universe target truncates the source's
/// adjacency, which the traversal reports as `ProviderTruncated`.
pub struct MaProvider<'a> {
    db: &'a Database,
    universe: &'a Universe,
    denied: &'a BTreeSet<String>,
    overlay: &'a BTreeMap<NodeId, Vec<GraphEdge>>,
    environment: PinnedQueryEnvironment,
}

impl<'a> MaProvider<'a> {
    pub fn new(
        db: &'a Database,
        universe: &'a Universe,
        denied: &'a BTreeSet<String>,
        overlay: &'a BTreeMap<NodeId, Vec<GraphEdge>>,
    ) -> Result<Self, String> {
        let topology = universe.topology_digest(db)?;
        let environment = PinnedQueryEnvironment {
            topology: GraphSnapshotBinding {
                revision: universe.len() as u64,
                generation_hash: topology,
            },
            authority: AuthoritySnapshotBinding {
                revision: denied.len() as u64,
                generation_hash: authority_digest(denied, overlay),
            },
        };
        Ok(Self {
            db,
            universe,
            denied,
            overlay,
            environment,
        })
    }

    pub fn environment(&self) -> PinnedQueryEnvironment {
        self.environment
    }
}

impl ReadOnlyGraphProvider for MaProvider<'_> {
    fn for_each_outgoing<F>(&self, node: NodeId, mut visitor: F) -> Result<(), GraphProviderError>
    where
        F: FnMut(GraphEdge) -> ControlFlow<()>,
    {
        let source = self
            .universe
            .revision(node)
            .ok_or(GraphProviderError::CorruptSnapshot)?;
        if self.denied.contains(&source.reference.resource_id) {
            return Err(GraphProviderError::AccessDenied);
        }
        let relations = self
            .db
            .relations_from(&source.reference)
            .map_err(|_| GraphProviderError::Io)?;
        let mut edges: Vec<GraphEdge> = Vec::with_capacity(relations.len());
        for relation in &relations {
            let target = self
                .universe
                .node_of(&relation.to)
                .ok_or(GraphProviderError::IncompleteAdjacency)?;
            if self.denied.contains(&relation.to.resource_id) {
                return Err(GraphProviderError::IncompleteAdjacency);
            }
            edges.push(GraphEdge {
                from: node,
                to: target,
                edge_id: edge_id_of(&relation.relation_id),
                relation: relation_type_of(relation.kind),
            });
        }
        if let Some(overlay_edges) = self.overlay.get(&node) {
            for edge in overlay_edges {
                if self.universe.revision(edge.to).is_none() {
                    return Err(GraphProviderError::IncompleteAdjacency);
                }
                let target = self.universe.revision(edge.to).map(|rev| &rev.reference);
                if target.is_some_and(|reference| self.denied.contains(&reference.resource_id)) {
                    return Err(GraphProviderError::IncompleteAdjacency);
                }
                edges.push(*edge);
            }
        }
        edges.sort_by_key(|edge| edge.canonical_key());
        if edges
            .windows(2)
            .any(|pair| pair[0].canonical_key() == pair[1].canonical_key())
        {
            return Err(GraphProviderError::CorruptSnapshot);
        }
        for edge in edges {
            if visitor(edge).is_break() {
                break;
            }
        }
        Ok(())
    }

    fn query_environment(&self) -> Option<PinnedQueryEnvironment> {
        Some(self.environment)
    }
}

/// Typed lineage automaton. It accepts `depends_on` and `supersedes` edges. It
/// accepts registered identity edges only when `allow_identity` is set. Every other
/// relation, including the unknown `supports` and `contradicts` tags, is rejected.
#[derive(Clone, Copy, Debug)]
pub struct LineageAutomaton {
    pub allow_identity: bool,
}

impl GraphAutomaton for LineageAutomaton {
    fn transition(&self, state: AutomatonState, edge: GraphEdge) -> Option<AutomatonState> {
        let accepted = match edge.relation {
            RelationType::DependsOn | RelationType::Supersedes => true,
            RelationType::SameEntity => self.allow_identity,
            _ => false,
        };
        accepted.then_some(state)
    }
}

/// Owned summary of one traversal, so results outlive the worker workspace.
#[derive(Clone, Debug)]
pub struct TraversalSummary {
    pub status: SearchStatus,
    /// Visited nodes with their traversal depth, in traversal order.
    pub visited: Vec<(NodeId, u32)>,
    pub edges_examined: u64,
    pub environment: Option<PinnedQueryEnvironment>,
}

pub fn walk(
    provider: &MaProvider<'_>,
    starts: &[NodeId],
    allow_identity: bool,
    budget: TraversalBudget,
) -> Result<TraversalSummary, TraversalError> {
    let automaton = LineageAutomaton { allow_identity };
    let mut workspace = GraphWorkspace::default();
    let starts: Vec<(NodeId, AutomatonState)> = starts
        .iter()
        .map(|node| (*node, AutomatonState(0)))
        .collect();
    let result = traverse(
        provider,
        &automaton,
        &BreadthFirst,
        &starts,
        None,
        budget,
        &mut workspace,
    )?;
    Ok(TraversalSummary {
        status: result.status,
        visited: result
            .visits
            .iter()
            .map(|visit| (visit.node, visit.depth))
            .collect(),
        edges_examined: result.edges_examined,
        environment: result.query_environment,
    })
}

/// Lexical layer: the Confluence GENESIS core built over the pinned revisions.
pub struct LexicalLayer {
    index: NativeIndex,
}

impl LexicalLayer {
    pub fn build(universe: &Universe) -> Result<Self, String> {
        let spec = GenerationSpec {
            generation_id: "ma-graph-exercise-v01".into(),
            configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
            multi_field: false,
        };
        let mut revisions = Vec::with_capacity(universe.len());
        for revision in universe.revisions() {
            let text = String::from_utf8(revision.payload.clone())
                .map_err(|error| format!("non-UTF-8 revision payload: {error}"))?;
            revisions.push(SourceRevisionInput {
                namespace: "memory-ascent".into(),
                resource_id: revision.reference.resource_id.clone(),
                doc_id: revision.node.0,
                revision_id: revision.node.0,
                title: revision.reference.resource_id.clone(),
                text,
                attachment_bytes: 0,
                validity_from_ms: None,
                validity_to_ms: None,
                revision_group: None,
                is_stale_revision: false,
            });
        }
        let index = NativeIndex::build(spec, revisions).map_err(|error| format!("{error:?}"))?;
        Ok(Self { index })
    }

    /// Top-`limit` lexical hits as source bindings, in engine order.
    pub fn search(&self, query: &str, limit: usize) -> Result<Vec<SourceBinding>, String> {
        let mut workspace = self.index.workspace();
        let result = self
            .index
            .search(
                &mut workspace,
                &CompiledQuery::from_text(query),
                SearchBudget {
                    candidate_limit: limit,
                },
            )
            .map_err(|error| format!("{error:?}"))?;
        Ok(result.hits().map(|hit| hit.binding).collect())
    }

    pub fn resolve(
        &self,
        binding: SourceBinding,
        span: SourceByteSpan,
        permission: &dyn SourcePermissionGate,
        provider: &dyn SourceRevisionProvider,
    ) -> Result<Vec<u8>, SourceResolutionError> {
        self.index
            .resolve_source_slice(binding, span, permission, provider)
    }
}

/// Permission gate that denies a fixed set of resources.
pub struct DeniedResources<'a> {
    pub denied: &'a BTreeSet<String>,
}

impl SourcePermissionGate for DeniedResources<'_> {
    fn may_read(&self, source: &SourceIdentity) -> bool {
        !self.denied.contains(&source.resource_id)
    }
}

/// Reads revision bytes live from the Memory Ascent database, not from a copy.
pub struct DbSource<'a> {
    pub db: &'a Database,
    pub universe: &'a Universe,
}

impl SourceRevisionProvider for DbSource<'_> {
    fn read_revision(&self, source: &SourceIdentity) -> Result<Vec<u8>, String> {
        let revision = self
            .universe
            .revision(NodeId(source.doc_id))
            .ok_or_else(|| "revision outside pinned universe".to_string())?;
        let live = self
            .db
            .get_revision(&revision.reference)
            .map_err(|error| format!("{error:?}"))?;
        Ok(live.payload)
    }
}

/// Byte span of the first line of a revision. Fixture payloads start with
/// `Evidence:` and carry one evidence sentence per first line.
pub fn first_line_span(payload: &[u8]) -> Option<SourceByteSpan> {
    let end = payload.iter().position(|byte| *byte == b'\n')?;
    SourceByteSpan::new(0, end as u32)
}
