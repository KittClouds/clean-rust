use std::ops::ControlFlow;

use genesis_types::{EdgeId, NodeId, PinnedQueryEnvironment, RelationType};

use crate::{GraphEdge, GraphProviderError, ReadOnlyGraphProvider};

/// Portable flat-CSR edge record width: target u64, edge id u64, relation tag
/// u16, relation payload u16. All fields are little-endian; no Rust layout or
/// alignment assumptions are made.
pub const EDGE_RECORD_BYTES: usize = 20;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum CsrBuildError {
    TooManyNodes,
    TooManyEdges,
    MissingEndpoint,
    DuplicateEdgeKey,
}

/// Owned compact CSR used by offline builders, tests, and small pinned exports.
/// Serving is read-only and emits edges directly from contiguous arrays.
pub struct CsrGraph {
    nodes: Box<[NodeId]>,
    offsets: Box<[u32]>,
    edges: Box<[GraphEdge]>,
    query_environment: Option<PinnedQueryEnvironment>,
}

impl CsrGraph {
    pub fn from_edges(nodes: &[NodeId], edges: &[GraphEdge]) -> Result<Self, CsrBuildError> {
        Self::from_edges_bound(nodes, edges, None)
    }

    pub fn from_edges_bound(
        nodes: &[NodeId],
        edges: &[GraphEdge],
        query_environment: Option<PinnedQueryEnvironment>,
    ) -> Result<Self, CsrBuildError> {
        if nodes.len() > u32::MAX as usize {
            return Err(CsrBuildError::TooManyNodes);
        }
        if edges.len() > u32::MAX as usize {
            return Err(CsrBuildError::TooManyEdges);
        }
        let mut node_ids = nodes.to_vec();
        node_ids.sort_unstable();
        node_ids.dedup();

        let mut edge_records = edges.to_vec();
        if edge_records.iter().any(|edge| {
            node_ids.binary_search(&edge.from).is_err() || node_ids.binary_search(&edge.to).is_err()
        }) {
            return Err(CsrBuildError::MissingEndpoint);
        }
        edge_records.sort_unstable_by_key(|edge| (edge.from, edge.canonical_key()));
        if edge_records.windows(2).any(|pair| {
            pair[0].from == pair[1].from && pair[0].canonical_key() == pair[1].canonical_key()
        }) {
            return Err(CsrBuildError::DuplicateEdgeKey);
        }

        let mut offsets = vec![0u32; node_ids.len() + 1];
        let mut edge_index = 0usize;
        for (node_index, node) in node_ids.iter().enumerate() {
            offsets[node_index] = edge_index as u32;
            while edge_index < edge_records.len() && edge_records[edge_index].from == *node {
                edge_index += 1;
            }
        }
        offsets[node_ids.len()] = edge_index as u32;

        Ok(Self {
            nodes: node_ids.into_boxed_slice(),
            offsets: offsets.into_boxed_slice(),
            edges: edge_records.into_boxed_slice(),
            query_environment,
        })
    }

    pub fn node_count(&self) -> usize {
        self.nodes.len()
    }

    pub fn edge_count(&self) -> usize {
        self.edges.len()
    }
}

impl ReadOnlyGraphProvider for CsrGraph {
    fn for_each_outgoing<F>(&self, node: NodeId, mut visitor: F) -> Result<(), GraphProviderError>
    where
        F: FnMut(GraphEdge) -> ControlFlow<()>,
    {
        let Ok(index) = self.nodes.binary_search(&node) else {
            return Ok(());
        };
        let start = self.offsets[index] as usize;
        let end = self.offsets[index + 1] as usize;
        for edge in &self.edges[start..end] {
            if visitor(*edge).is_break() {
                break;
            }
        }
        Ok(())
    }

    fn query_environment(&self) -> Option<PinnedQueryEnvironment> {
        self.query_environment
    }

    fn out_degree_hint(&self, node: NodeId) -> Option<u32> {
        let index = self.nodes.binary_search(&node).ok()?;
        Some(self.offsets[index + 1] - self.offsets[index])
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum FlatCsrViewError {
    NodeBytesNotMultipleOfEight,
    OffsetCountMismatch,
    EdgeBytesNotMultipleOfRecord,
    NodesNotStrictlySorted,
    FirstOffsetNotZero,
    OffsetsNotMonotonic,
    LastOffsetMismatch,
    DegreeTooLarge,
    InvalidRelationTag,
    MissingTarget,
    NonCanonicalNeighbors,
}

/// Borrowed view over a portable flat-CSR byte export.
///
/// It performs no payload copy or per-query allocation. Its caller must retain
/// and pin the backing generation for the view's full lifetime. Construction
/// checks directory shape, endpoints, and canonical adjacency order. This is a
/// generic export adapter, not yet a direct `.pgg2` file parser.
pub struct FlatCsrView<'a> {
    node_bytes: &'a [u8],
    offset_bytes: &'a [u8],
    edge_bytes: &'a [u8],
    node_count: usize,
    edge_count: usize,
    query_environment: Option<PinnedQueryEnvironment>,
}

impl<'a> FlatCsrView<'a> {
    pub fn new(
        node_bytes: &'a [u8],
        offset_bytes: &'a [u8],
        edge_bytes: &'a [u8],
    ) -> Result<Self, FlatCsrViewError> {
        Self::new_bound(node_bytes, offset_bytes, edge_bytes, None)
    }

    pub fn new_bound(
        node_bytes: &'a [u8],
        offset_bytes: &'a [u8],
        edge_bytes: &'a [u8],
        query_environment: Option<PinnedQueryEnvironment>,
    ) -> Result<Self, FlatCsrViewError> {
        if node_bytes.len() % 8 != 0 {
            return Err(FlatCsrViewError::NodeBytesNotMultipleOfEight);
        }
        if edge_bytes.len() % EDGE_RECORD_BYTES != 0 {
            return Err(FlatCsrViewError::EdgeBytesNotMultipleOfRecord);
        }
        let node_count = node_bytes.len() / 8;
        let edge_count = edge_bytes.len() / EDGE_RECORD_BYTES;
        if offset_bytes.len() != (node_count + 1) * 8 {
            return Err(FlatCsrViewError::OffsetCountMismatch);
        }
        let view = Self {
            node_bytes,
            offset_bytes,
            edge_bytes,
            node_count,
            edge_count,
            query_environment,
        };
        if node_count > 1 && (1..node_count).any(|index| view.node(index - 1) >= view.node(index)) {
            return Err(FlatCsrViewError::NodesNotStrictlySorted);
        }
        if view.offset(0) != 0 {
            return Err(FlatCsrViewError::FirstOffsetNotZero);
        }
        let mut prior = 0u64;
        for index in 1..=node_count {
            let offset = view.offset(index);
            if offset < prior {
                return Err(FlatCsrViewError::OffsetsNotMonotonic);
            }
            if offset - prior > u32::MAX as u64 {
                return Err(FlatCsrViewError::DegreeTooLarge);
            }
            prior = offset;
        }
        if prior != edge_count as u64 {
            return Err(FlatCsrViewError::LastOffsetMismatch);
        }
        for node_index in 0..node_count {
            let mut previous = None;
            for edge_index in view.offset(node_index) as usize..view.offset(node_index + 1) as usize
            {
                let edge = view.edge(node_index, edge_index)?;
                if view.node_index(edge.to.0).is_none() {
                    return Err(FlatCsrViewError::MissingTarget);
                }
                let key = edge.canonical_key();
                if previous.is_some_and(|old| old >= key) {
                    return Err(FlatCsrViewError::NonCanonicalNeighbors);
                }
                previous = Some(key);
            }
        }
        Ok(view)
    }

    pub fn node_count(&self) -> usize {
        self.node_count
    }

    pub fn edge_count(&self) -> usize {
        self.edge_count
    }

    fn node(&self, index: usize) -> u64 {
        u64::from_le_bytes(
            self.node_bytes[index * 8..index * 8 + 8]
                .try_into()
                .expect("validated node directory"),
        )
    }

    fn offset(&self, index: usize) -> u64 {
        u64::from_le_bytes(
            self.offset_bytes[index * 8..index * 8 + 8]
                .try_into()
                .expect("validated offset directory"),
        )
    }

    fn node_index(&self, node: u64) -> Option<usize> {
        let mut low = 0usize;
        let mut high = self.node_count;
        while low < high {
            let middle = low + (high - low) / 2;
            match self.node(middle).cmp(&node) {
                std::cmp::Ordering::Less => low = middle + 1,
                std::cmp::Ordering::Greater => high = middle,
                std::cmp::Ordering::Equal => return Some(middle),
            }
        }
        None
    }

    fn edge(&self, node_index: usize, edge_index: usize) -> Result<GraphEdge, FlatCsrViewError> {
        let offset = edge_index * EDGE_RECORD_BYTES;
        let record = &self.edge_bytes[offset..offset + EDGE_RECORD_BYTES];
        let to = u64::from_le_bytes(record[0..8].try_into().expect("edge record width"));
        let edge_id = u64::from_le_bytes(record[8..16].try_into().expect("edge record width"));
        let tag = u16::from_le_bytes(record[16..18].try_into().expect("edge record width"));
        let payload = u16::from_le_bytes(record[18..20].try_into().expect("edge record width"));
        let relation = decode_relation(tag, payload)?;
        Ok(GraphEdge {
            from: NodeId(self.node(node_index)),
            to: NodeId(to),
            edge_id: EdgeId(edge_id),
            relation,
        })
    }
}

impl ReadOnlyGraphProvider for FlatCsrView<'_> {
    fn for_each_outgoing<F>(&self, node: NodeId, mut visitor: F) -> Result<(), GraphProviderError>
    where
        F: FnMut(GraphEdge) -> ControlFlow<()>,
    {
        let Some(index) = self.node_index(node.0) else {
            return Ok(());
        };
        for edge_index in self.offset(index) as usize..self.offset(index + 1) as usize {
            let edge = self
                .edge(index, edge_index)
                .map_err(|_| GraphProviderError::CorruptSnapshot)?;
            if visitor(edge).is_break() {
                break;
            }
        }
        Ok(())
    }

    fn query_environment(&self) -> Option<PinnedQueryEnvironment> {
        self.query_environment
    }

    fn out_degree_hint(&self, node: NodeId) -> Option<u32> {
        let index = self.node_index(node.0)?;
        Some((self.offset(index + 1) - self.offset(index)) as u32)
    }
}

fn decode_relation(tag: u16, payload: u16) -> Result<RelationType, FlatCsrViewError> {
    let relation = match tag {
        1 => RelationType::DependsOn,
        2 => RelationType::Implements,
        3 => RelationType::Supersedes,
        4 => RelationType::DerivedFrom,
        5 => RelationType::MemberOf,
        6 => RelationType::MergedInto,
        7 => RelationType::SameEntity,
        8 => RelationType::CanonicalKeyEquivalence,
        9 => RelationType::DocumentContainsChapter,
        10 => RelationType::ChapterContainsParagraph,
        11 => RelationType::ParagraphContainsSentence,
        12 => RelationType::DocumentContainsDynamicChunk,
        u16::MAX => RelationType::Unknown(payload),
        _ => return Err(FlatCsrViewError::InvalidRelationTag),
    };
    if tag != u16::MAX && payload != 0 {
        return Err(FlatCsrViewError::InvalidRelationTag);
    }
    Ok(relation)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn edge(from: u64, to: u64, id: u64, relation: RelationType) -> GraphEdge {
        GraphEdge {
            from: NodeId(from),
            to: NodeId(to),
            edge_id: EdgeId(id),
            relation,
        }
    }

    #[test]
    fn owned_csr_sorts_neighbors_canonically() {
        let nodes = [NodeId(1), NodeId(2), NodeId(3)];
        let graph = CsrGraph::from_edges(
            &nodes,
            &[
                edge(1, 3, 9, RelationType::MemberOf),
                edge(1, 2, 8, RelationType::DependsOn),
                edge(1, 2, 4, RelationType::DependsOn),
            ],
        )
        .unwrap();
        let mut ids = Vec::new();
        graph
            .for_each_outgoing(NodeId(1), |edge| {
                ids.push(edge.edge_id.0);
                ControlFlow::Continue(())
            })
            .unwrap();
        assert_eq!(ids, [4, 8, 9]);
    }

    #[test]
    fn flat_csr_view_decodes_without_owned_edge_conversion() {
        let node_bytes: Vec<u8> = [1u64, 2, 3]
            .into_iter()
            .flat_map(u64::to_le_bytes)
            .collect();
        let offset_bytes: Vec<u8> = [0u64, 1, 1, 1]
            .into_iter()
            .flat_map(u64::to_le_bytes)
            .collect();
        let mut edge_bytes = Vec::new();
        edge_bytes.extend_from_slice(&2u64.to_le_bytes());
        edge_bytes.extend_from_slice(&77u64.to_le_bytes());
        edge_bytes.extend_from_slice(&1u16.to_le_bytes());
        edge_bytes.extend_from_slice(&0u16.to_le_bytes());
        let view = FlatCsrView::new(&node_bytes, &offset_bytes, &edge_bytes).unwrap();
        let mut found = None;
        view.for_each_outgoing(NodeId(1), |edge| {
            found = Some(edge);
            ControlFlow::Continue(())
        })
        .unwrap();
        assert_eq!(found, Some(edge(1, 2, 77, RelationType::DependsOn)));
    }

    #[test]
    fn flat_csr_rejects_noncanonical_neighbors_at_open() {
        let nodes: Vec<u8> = [1u64, 2, 3]
            .into_iter()
            .flat_map(u64::to_le_bytes)
            .collect();
        let offsets: Vec<u8> = [0u64, 2, 2, 2]
            .into_iter()
            .flat_map(u64::to_le_bytes)
            .collect();
        let mut edges = Vec::new();
        for (target, edge_id) in [(3u64, 3u64), (2, 2)] {
            edges.extend_from_slice(&target.to_le_bytes());
            edges.extend_from_slice(&edge_id.to_le_bytes());
            edges.extend_from_slice(&1u16.to_le_bytes());
            edges.extend_from_slice(&0u16.to_le_bytes());
        }
        assert_eq!(
            FlatCsrView::new(&nodes, &offsets, &edges).err(),
            Some(FlatCsrViewError::NonCanonicalNeighbors)
        );
    }

    #[test]
    fn unknown_relation_tags_remain_unknown() {
        let nodes: Vec<u8> = [1u64, 2].into_iter().flat_map(u64::to_le_bytes).collect();
        let offsets: Vec<u8> = [0u64, 1, 1]
            .into_iter()
            .flat_map(u64::to_le_bytes)
            .collect();
        let mut edges = Vec::new();
        edges.extend_from_slice(&2u64.to_le_bytes());
        edges.extend_from_slice(&77u64.to_le_bytes());
        edges.extend_from_slice(&u16::MAX.to_le_bytes());
        edges.extend_from_slice(&61u16.to_le_bytes());
        let view = FlatCsrView::new(&nodes, &offsets, &edges).unwrap();
        let mut relation = None;
        view.for_each_outgoing(NodeId(1), |edge| {
            relation = Some(edge.relation);
            ControlFlow::Continue(())
        })
        .unwrap();
        assert_eq!(relation, Some(RelationType::Unknown(61)));
    }

    #[test]
    fn owned_csr_rejects_duplicate_edge_keys() {
        let nodes = [NodeId(1), NodeId(2)];
        let repeated = edge(1, 2, 7, RelationType::DependsOn);
        assert_eq!(
            CsrGraph::from_edges(&nodes, &[repeated, repeated]).err(),
            Some(CsrBuildError::DuplicateEdgeKey)
        );
    }
}
