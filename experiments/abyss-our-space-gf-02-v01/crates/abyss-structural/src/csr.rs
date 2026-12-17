use crate::resource::{admit_bytes, checked_bytes, ResourceError, MAX_GRAPH_BYTES};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CsrEdge {
    pub from: u32,
    pub to: u32,
    pub relation: u16,
    pub weight: u16,
    pub source_id: u32,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RelationComposition {
    allowed: Box<[u16]>,
}
impl RelationComposition {
    pub fn single(relation: u16) -> Self {
        Self {
            allowed: vec![relation].into_boxed_slice(),
        }
    }
    pub fn authorized(mut relations: Vec<u16>) -> Result<Self, GraphBuildError> {
        relations.sort_unstable();
        relations.dedup();
        if relations.is_empty() || relations.contains(&0) {
            return Err(GraphBuildError::EmptyComposition);
        }
        Ok(Self {
            allowed: relations.into_boxed_slice(),
        })
    }
    fn allows(&self, relation: u16) -> bool {
        self.allowed.binary_search(&relation).is_ok()
    }
    pub fn relation_ids(&self) -> &[u16] {
        &self.allowed
    }
}

#[derive(Clone, Debug)]
pub struct AdmittedScope {
    composition: RelationComposition,
}
impl AdmittedScope {
    pub fn new(composition: RelationComposition) -> Self {
        Self { composition }
    }
    pub fn composition(&self) -> &RelationComposition {
        &self.composition
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum GraphBuildError {
    EmptyComposition,
    EndpointOutOfRange,
    TooManyNodes,
    TooManyEdges,
    Resource(ResourceError),
    Allocation,
}
impl From<ResourceError> for GraphBuildError {
    fn from(value: ResourceError) -> Self {
        Self::Resource(value)
    }
}

#[derive(Clone, Debug)]
pub struct CsrGraph {
    node_count: usize,
    edges: Box<[CsrEdge]>,
    out_offsets: Box<[u32]>,
    out_edges: Box<[u32]>,
    in_offsets: Box<[u32]>,
    in_edges: Box<[u32]>,
    topological: Option<Box<[u32]>>,
    topological_position: Option<Box<[u32]>>,
}
impl CsrGraph {
    pub fn new(
        node_count: usize,
        edges: &[CsrEdge],
        scope: &AdmittedScope,
    ) -> Result<Self, GraphBuildError> {
        if node_count > u32::MAX as usize {
            return Err(GraphBuildError::TooManyNodes);
        }
        let selected = edges
            .iter()
            .filter(|e| scope.composition.allows(e.relation))
            .count();
        if selected > u32::MAX as usize {
            return Err(GraphBuildError::TooManyEdges);
        }
        let n1 = node_count
            .checked_add(1)
            .ok_or(GraphBuildError::TooManyNodes)?;
        let requested =
            checked_bytes::<u32>(n1.checked_mul(2).ok_or(ResourceError::SizeOverflow)?)?
                .checked_add(checked_bytes::<u32>(
                    selected.checked_mul(2).ok_or(ResourceError::SizeOverflow)?,
                )?)
                .and_then(|v| v.checked_add(checked_bytes::<CsrEdge>(selected).ok()?))
                .ok_or(ResourceError::SizeOverflow)?;
        admit_bytes(requested, MAX_GRAPH_BYTES)?;
        let mut kept = Vec::new();
        kept.try_reserve_exact(selected)
            .map_err(|_| GraphBuildError::Allocation)?;
        for &edge in edges {
            if edge.from as usize >= node_count || edge.to as usize >= node_count {
                return Err(GraphBuildError::EndpointOutOfRange);
            }
            if scope.composition.allows(edge.relation) {
                kept.push(edge);
            }
        }
        let mut out_offsets = vec![0u32; n1];
        let mut in_offsets = vec![0u32; n1];
        for e in &kept {
            out_offsets[e.from as usize + 1] = out_offsets[e.from as usize + 1]
                .checked_add(1)
                .ok_or(GraphBuildError::TooManyEdges)?;
            in_offsets[e.to as usize + 1] = in_offsets[e.to as usize + 1]
                .checked_add(1)
                .ok_or(GraphBuildError::TooManyEdges)?;
        }
        for i in 1..n1 {
            out_offsets[i] += out_offsets[i - 1];
            in_offsets[i] += in_offsets[i - 1];
        }
        let mut out_edges = vec![0u32; selected];
        let mut in_edges = vec![0u32; selected];
        let mut out_cursor = out_offsets[..node_count].to_vec();
        let mut in_cursor = in_offsets[..node_count].to_vec();
        for (i, e) in kept.iter().enumerate() {
            let oi = out_cursor[e.from as usize] as usize;
            out_edges[oi] = i as u32;
            out_cursor[e.from as usize] += 1;
            let ii = in_cursor[e.to as usize] as usize;
            in_edges[ii] = i as u32;
            in_cursor[e.to as usize] += 1;
        }
        let topological = Self::topological_sort(node_count, &out_offsets, &out_edges, &kept);
        let topological_position = topological.as_ref().map(|order| {
            let mut positions = vec![0u32; node_count];
            for (i, &node) in order.iter().enumerate() {
                positions[node as usize] = i as u32;
            }
            positions.into_boxed_slice()
        });
        Ok(Self {
            node_count,
            edges: kept.into_boxed_slice(),
            out_offsets: out_offsets.into_boxed_slice(),
            out_edges: out_edges.into_boxed_slice(),
            in_offsets: in_offsets.into_boxed_slice(),
            in_edges: in_edges.into_boxed_slice(),
            topological,
            topological_position,
        })
    }
    fn topological_sort(
        n: usize,
        offsets: &[u32],
        adj: &[u32],
        edges: &[CsrEdge],
    ) -> Option<Box<[u32]>> {
        let mut indegree = vec![0u32; n];
        for e in edges {
            indegree[e.to as usize] += 1;
        }
        let mut queue = Vec::with_capacity(n);
        for (i, &d) in indegree.iter().enumerate() {
            if d == 0 {
                queue.push(i as u32);
            }
        }
        let mut order = Vec::with_capacity(n);
        let mut head = 0;
        while head < queue.len() {
            let u = queue[head] as usize;
            head += 1;
            order.push(u as u32);
            for &ei in &adj[offsets[u] as usize..offsets[u + 1] as usize] {
                let v = edges[ei as usize].to as usize;
                indegree[v] -= 1;
                if indegree[v] == 0 {
                    queue.push(v as u32);
                }
            }
        }
        (order.len() == n).then(|| order.into_boxed_slice())
    }
    pub fn node_count(&self) -> usize {
        self.node_count
    }
    pub fn edge_count(&self) -> usize {
        self.edges.len()
    }
    pub fn edges(&self) -> &[CsrEdge] {
        &self.edges
    }
    pub fn topological_order(&self) -> Option<&[u32]> {
        self.topological.as_deref()
    }
    pub fn is_dag(&self) -> bool {
        self.topological.is_some()
    }
    pub fn outgoing(&self, node: usize) -> impl Iterator<Item = &CsrEdge> {
        self.out_edges[self.out_offsets[node] as usize..self.out_offsets[node + 1] as usize]
            .iter()
            .map(|&i| &self.edges[i as usize])
    }
    pub fn incoming(&self, node: usize) -> impl Iterator<Item = &CsrEdge> {
        self.in_edges[self.in_offsets[node] as usize..self.in_offsets[node + 1] as usize]
            .iter()
            .map(|&i| &self.edges[i as usize])
    }
    pub fn reachable_topological(&self, source: usize, target: usize, reflexive: bool) -> bool {
        if source >= self.node_count || target >= self.node_count {
            return false;
        }
        if reflexive && source == target {
            return true;
        }
        let Some(position) = &self.topological_position else {
            return self.reachable(source, target, reflexive);
        };
        if source == target || position[source] >= position[target] {
            return false;
        }
        let target_pos = position[target];
        let mut seen = vec![false; self.node_count];
        let mut queue = Vec::with_capacity(self.node_count);
        seen[source] = true;
        queue.push(source);
        let mut head = 0;
        while head < queue.len() {
            let u = queue[head];
            head += 1;
            for e in self.outgoing(u) {
                let v = e.to as usize;
                if position[v] > target_pos {
                    continue;
                }
                if v == target {
                    return true;
                }
                if !seen[v] {
                    seen[v] = true;
                    queue.push(v);
                }
            }
        }
        false
    }
    pub fn reachable(&self, source: usize, target: usize, reflexive: bool) -> bool {
        if source >= self.node_count || target >= self.node_count {
            return false;
        }
        if reflexive && source == target {
            return true;
        }
        let mut seen = vec![false; self.node_count];
        let mut queue = Vec::with_capacity(self.node_count);
        seen[source] = true;
        queue.push(source);
        let mut head = 0;
        while head < queue.len() {
            let u = queue[head];
            head += 1;
            for e in self.outgoing(u) {
                let v = e.to as usize;
                if v == target {
                    return true;
                }
                if !seen[v] {
                    seen[v] = true;
                    queue.push(v);
                }
            }
        }
        false
    }
    /// Returns source IDs for one exact path. Reflexive self reachability has an empty witness;
    /// nonempty self reachability searches for a directed cycle.
    pub fn witness(&self, source: usize, target: usize, reflexive: bool) -> Option<Vec<u32>> {
        if source >= self.node_count || target >= self.node_count {
            return None;
        }
        if source == target && reflexive {
            return Some(Vec::new());
        }
        let mut seen = vec![false; self.node_count];
        let mut parent_node = vec![usize::MAX; self.node_count];
        let mut parent_edge = vec![u32::MAX; self.node_count];
        let mut queue = Vec::with_capacity(self.node_count);
        seen[source] = true;
        queue.push(source);
        let mut head = 0;
        while head < queue.len() {
            let u = queue[head];
            head += 1;
            for &edge_index in
                &self.out_edges[self.out_offsets[u] as usize..self.out_offsets[u + 1] as usize]
            {
                let edge = &self.edges[edge_index as usize];
                let v = edge.to as usize;
                if v == target {
                    if source == target {
                        let mut path =
                            reconstruct_path(source, u, &parent_node, &parent_edge, &self.edges)?;
                        path.push(edge.source_id);
                        return Some(path);
                    }
                    parent_node[v] = u;
                    parent_edge[v] = edge_index;
                    return reconstruct_path(
                        source,
                        target,
                        &parent_node,
                        &parent_edge,
                        &self.edges,
                    );
                }
                if !seen[v] {
                    seen[v] = true;
                    parent_node[v] = u;
                    parent_edge[v] = edge_index;
                    queue.push(v);
                }
            }
        }
        None
    }
    pub fn reachable_many(&self, sources: &[usize]) -> Vec<Vec<u32>> {
        sources
            .iter()
            .map(|&s| {
                let mut seen = vec![false; self.node_count];
                let mut q = Vec::with_capacity(self.node_count);
                if s < self.node_count {
                    seen[s] = true;
                    q.push(s);
                }
                let mut h = 0;
                while h < q.len() {
                    let u = q[h];
                    h += 1;
                    for e in self.outgoing(u) {
                        let v = e.to as usize;
                        if !seen[v] {
                            seen[v] = true;
                            q.push(v);
                        }
                    }
                }
                q.into_iter().map(|x| x as u32).collect()
            })
            .collect()
    }
    pub fn estimated_bytes(&self) -> usize {
        self.edges.len() * std::mem::size_of::<CsrEdge>()
            + (self.node_count + 1) * 8
            + self.edges.len() * 8
    }
}

fn reconstruct_path(
    source: usize,
    target: usize,
    parent_node: &[usize],
    parent_edge: &[u32],
    edges: &[CsrEdge],
) -> Option<Vec<u32>> {
    if source == target {
        return Some(Vec::new());
    }
    let mut reversed = Vec::new();
    let mut node = target;
    while node != source {
        let edge_id = *parent_edge.get(node)?;
        if edge_id == u32::MAX {
            return None;
        }
        reversed.push(edges[edge_id as usize].source_id);
        node = *parent_node.get(node)?;
        if node == usize::MAX {
            return None;
        }
    }
    reversed.reverse();
    Some(reversed)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn csr_filters_to_explicit_relation_scope_and_finds_cycles() {
        let scope = AdmittedScope::new(RelationComposition::single(1));
        let es = [
            CsrEdge {
                from: 0,
                to: 1,
                relation: 1,
                weight: 1,
                source_id: 1,
            },
            CsrEdge {
                from: 1,
                to: 2,
                relation: 2,
                weight: 1,
                source_id: 2,
            },
        ];
        let g = CsrGraph::new(3, &es, &scope).unwrap();
        assert_eq!(g.edge_count(), 1);
        assert!(g.is_dag());
        let cycle = [
            CsrEdge {
                from: 0,
                to: 1,
                relation: 1,
                weight: 1,
                source_id: 1,
            },
            CsrEdge {
                from: 1,
                to: 0,
                relation: 1,
                weight: 1,
                source_id: 2,
            },
        ];
        assert!(!CsrGraph::new(2, &cycle, &scope).unwrap().is_dag());
    }
}
